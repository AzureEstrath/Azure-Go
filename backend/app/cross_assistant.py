"""另一位助手的近况（v4.8.0）：只读元数据、写进自己的记忆。

设计边界（不能回退）：
- **只读，不写对方的库**：sqlite 一律以 ``mode=ro`` 打开；对方正在写时最多读失败、降级为空。
- **只读允许的元数据**：对方 `profile.db` 的 persona 计数 / 情绪、`games.db` 的局数与手数、
  `life.db` 的陪伴时间线与文件处理次数。**绝不打开** `memory.db`，**绝不读取**聊天原文、
  `schedule_items` 明细、棋谱 summary 或逐手注记。
- **不重复写记忆**：把近况压成指纹；指纹不变直接返回；只有情绪变化而活动没变时，
  还要同时满足「情绪差 ≥ 阈值 + 冷却时间」才写。旧近况用 supersede 收口，只保留最新一条。
- **失败开放**：任何库缺失 / 损坏 / 锁住都只打日志并返回空，绝不影响对局与聊天。
"""
# 【跨文件】上游：main.py ｜ 下游：— ｜ 总览：docs/PROJECT_MAP.md



import asyncio
import datetime
import hashlib
import json
import math
import os
import sqlite3
import time
from urllib.parse import quote

ASSISTANT_NAMES = {"azure": "Azure", "bordeaux": "Bordeaux", "snowink": "Snowink"}
# 「另一位」的固定配对（v5.0.9）：Snowink 观察 Azure（默认那位）——
# 只读元数据，不因为多了一位就扩大读取范围。
OTHER_IDS = {"azure": "bordeaux", "bordeaux": "azure", "snowink": "azure"}


def other_id(current_id: str) -> str:
    """当前助手 → 「另一位」助手的 id（azure ⇄ bordeaux，snowink → azure）；
    空值 / 未知 id 一律当 ``"azure"``。"""
    s = str(current_id or "").strip().lower()
    return OTHER_IDS.get(s, "azure")


def other_name(current_id: str) -> str:
    """另一位助手的显示名（查 ``ASSISTANT_NAMES``）；查不到时退回 ``"Azure"``。"""
    return ASSISTANT_NAMES.get(other_id(current_id), "Azure")


def _backend_dir() -> str:
    """backend 目录的绝对路径（本文件位于 ``backend/app/``，取上级目录）。"""
    return os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def data_dir(backend_root: str, assistant: str) -> str:
    """某位助手的库目录：azure 用 ``<backend>/data``，其余用 ``<backend>/data/<assistant>``。

    输入：backend 根目录（空 → 本文件推算的 backend 目录）与助手 id（空 → azure）。
    输出：目录路径字符串；只拼路径，不建目录、不判断是否存在。
    """
    base = os.path.join(str(backend_root or _backend_dir()), "data")
    return base if str(assistant or "azure") == "azure" else os.path.join(base, str(assistant))


def _ro_connect(path: str):
    """只读连接；文件不存在返回 ``None``。路径里的空格 / 中文按 URL 规则转义。"""
    p = os.path.abspath(str(path or ""))
    if not os.path.isfile(p):
        return None
    try:
        uri = "file:%s?mode=ro" % quote(p.replace("\\", "/"), safe="/:")
        conn = sqlite3.connect(uri, uri=True, timeout=2.0)
        conn.row_factory = sqlite3.Row
        return conn
    except Exception:                       # noqa: BLE001 —— 读不到就降级
        return None


def _json_value(raw, default=None):
    """库里的值 → Python 对象：已是基本类型原样返回；字符串尝试 ``json.loads``，失败则原样返回。"""
    if raw is None:
        return default
    if isinstance(raw, (dict, list, int, float, bool)):
        return raw
    try:
        return json.loads(str(raw))
    except Exception:                       # noqa: BLE001 —— 脏值原样返回
        return raw


def _as_float(v, default=0.0) -> float:
    """安全转 float：``None`` / 脏值 / NaN / inf → ``default``（不抛）。"""
    try:
        f = float(v)
        return f if math.isfinite(f) else default
    except (TypeError, ValueError, OverflowError):
        return default


def _as_int(v, default=0) -> int:
    """安全转 int：``None`` / 脏值 / 溢出 → ``default``（不抛）。"""
    try:
        return int(v)
    except (TypeError, ValueError, OverflowError):
        return default


def _read_persona(path: str) -> dict:
    """只读对方 ``profile.db`` 的 persona 表，取陪伴 / 互动 / 情绪等元数据。

    输入：对方库文件路径（缺失时直接返回 ``{"_updated_ts": 0.0}``）。
    输出：``{key: value, "_updated_ts": 最大更新时间}``；``value`` 按 JSON 解析，脏值原样保留。
    跨文件：由 ``read_observation`` 调用，结果参与 ``format_summary`` 与 ``fingerprint``。
    **硬约束**：一律 ``mode=ro`` 只读打开，只 SELECT ``persona``；异常只打一行日志并返回已读部分。
    """
    out = {"_updated_ts": 0.0}
    conn = _ro_connect(path)
    if conn is None:
        return out
    try:
        rows = conn.execute("SELECT key, value, updated_ts FROM persona").fetchall()
        for row in rows:
            key = str(row["key"] or "")
            if key == "":
                continue
            out[key] = _json_value(row["value"])
            ts = _as_float(row["updated_ts"])
            if ts > float(out["_updated_ts"]):
                out["_updated_ts"] = ts
    except Exception as e:                  # noqa: BLE001
        print("[Cross] 读取对方 persona 失败（已忽略）：%s" % e)
    finally:
        try:
            conn.close()
        except Exception:                   # noqa: BLE001
            pass
    return out


def _read_games(path: str) -> dict:
    """只读对方 ``games.db`` 的**索引**：局数、总手数、最近一局的时间与手数。

    输入：对方库文件路径（缺失 / 打不开时返回全 0 结构）。
    输出：``{"count", "total_moves", "last_ts", "last_moves"}``。
    **硬约束**：一律 ``mode=ro``；只做聚合与时间戳查询，**不读** ``moves`` / ``summary`` / meta 原文。
    """
    out = {"count": 0, "total_moves": 0, "last_ts": 0.0, "last_moves": 0}
    conn = _ro_connect(path)
    if conn is None:
        return out
    try:
        row = conn.execute(
            "SELECT COUNT(*), COALESCE(SUM(move_count),0), COALESCE(MAX(ts),0) FROM games"
        ).fetchone()
        out["count"] = _as_int(row[0])
        out["total_moves"] = _as_int(row[1])
        out["last_ts"] = _as_float(row[2])
        last = conn.execute(
            "SELECT ts, move_count FROM games ORDER BY ts DESC, id DESC LIMIT 1"
        ).fetchone()
        if last is not None:
            out["last_ts"] = _as_float(last["ts"], out["last_ts"])
            out["last_moves"] = _as_int(last["move_count"])
    except Exception as e:                  # noqa: BLE001
        print("[Cross] 读取对方棋谱索引失败（已忽略）：%s" % e)
    finally:
        try:
            conn.close()
        except Exception:                   # noqa: BLE001
            pass
    return out


def _read_life(path: str) -> dict:
    """只读对方 ``life.db`` 的陪伴时间线与事件计数（含 ``kind="files"`` 的资料处理次数）。

    输入：对方库文件路径（缺失时返回全 0 的空结构）。
    输出：创建 / 更新时间、最近互动时间、情绪三维（钳到 0~1）、按 ``kind`` 的事件计数与最后时间。
    **硬约束**：一律 ``mode=ro``；只读 ``life_state`` / ``life_events`` 的计数与时间戳，
    **不读**事件正文，也绝不打开对方的 ``memory.db``。
    """
    out = {"created_ts": 0.0, "updated_ts": 0.0, "last_interaction_ts": 0.0,
           "mood": {}, "mood_ts": 0.0, "files_count": 0, "last_files_ts": 0.0,
           "event_counts": {}}
    conn = _ro_connect(path)
    if conn is None:
        return out
    try:
        row = conn.execute("SELECT updated_ts, state FROM life_state WHERE id = 1").fetchone()
        if row is not None:
            state = _json_value(row["state"], {})
            if isinstance(state, dict):
                out["created_ts"] = _as_float(state.get("created_ts"))
                out["updated_ts"] = _as_float(row["updated_ts"])
                out["last_interaction_ts"] = _as_float(state.get("last_interaction_ts"))
                out["mood_ts"] = _as_float(state.get("mood_ts"))
                mood = state.get("mood")
                if isinstance(mood, dict):
                    clean = {}
                    for k in ("v", "c", "a"):
                        if k in mood:
                            clean[k] = max(0.0, min(1.0, _as_float(mood.get(k), 0.5)))
                    out["mood"] = clean
        rows = conn.execute(
            "SELECT kind, COUNT(*), COALESCE(MAX(ts),0) FROM life_events GROUP BY kind"
        ).fetchall()
        for row in rows:
            kind = str(row["kind"] or "")
            count = _as_int(row[1])
            last_ts = _as_float(row[2])
            out["event_counts"][kind] = {"count": count, "last_ts": last_ts}
            if kind == "files":
                out["files_count"] = count
                out["last_files_ts"] = last_ts
    except Exception as e:                  # noqa: BLE001
        print("[Cross] 读取对方生命时间线失败（已忽略）：%s" % e)
    finally:
        try:
            conn.close()
        except Exception:                   # noqa: BLE001
            pass
    return out


def read_observation(current_id: str, backend_root: str = "", now=None) -> dict:
    """读取另一位助手的**允许元数据**；没有任何可写内容时返回 ``{}``。"""
    t = _as_float(now, time.time()) or time.time()
    oid = other_id(current_id)
    base = data_dir(backend_root, oid)
    profile = _read_persona(os.path.join(base, "profile.db"))
    games = _read_games(os.path.join(base, "games.db"))
    life = _read_life(os.path.join(base, "life.db"))

    persona_mood = profile.get("mood") if isinstance(profile.get("mood"), dict) else {}
    mood = life.get("mood") or persona_mood
    mood_ts = life.get("mood_ts") or profile.get("_updated_ts", 0.0)
    interactions = _as_int(profile.get("interactions_total"))
    games_total = max(_as_int(profile.get("games_total")), games["count"])
    created_ts = life.get("created_ts") or _as_float(profile.get("first_game_ts"))
    last_interaction = life.get("last_interaction_ts") or _as_float(profile.get("last_game_ts"))

    grew = [games["count"] > 0, interactions > 0, life.get("files_count", 0) > 0,
            created_ts > 0, bool(mood)]
    if not any(grew):
        return {}
    return {
        "other": oid,
        "other_name": ASSISTANT_NAMES.get(oid, "Azure"),
        "observed_ts": t,
        "games_count": games["count"],
        "games_total": games_total,
        "total_moves": games["total_moves"],
        "last_game_ts": games["last_ts"],
        "last_game_moves": games["last_moves"],
        "interactions_total": interactions,
        "created_ts": created_ts,
        "last_interaction_ts": last_interaction,
        "files_count": _as_int(life.get("files_count")),
        "last_files_ts": _as_float(life.get("last_files_ts")),
        "mood": mood if isinstance(mood, dict) else {},
        "mood_ts": _as_float(mood_ts),
        "event_counts": life.get("event_counts") or {},
    }


def _when(ts) -> str:
    """时间戳 → ``YYYY-MM-DD HH:MM`` 本地时间文本；``<=0`` / 越界 / 脏值返回空串。"""
    v = _as_float(ts)
    if v <= 0:
        return ""
    try:
        return datetime.datetime.fromtimestamp(v).strftime("%Y-%m-%d %H:%M")
    except (OverflowError, OSError, ValueError):
        return ""


def mood_label(mood) -> str:
    """情绪三维（v 愉悦 / c 好奇 / a 精神）→ 最多两个中文形容词。

    输入：``{"v","c","a"}`` 字典；非字典 / 空 / 脏值返回空串。输出：如「愉悦 · 好奇」。
    """
    if not isinstance(mood, dict) or not mood:
        return ""
    try:
        v, c, a = _as_float(mood.get("v"), 0.5), _as_float(mood.get("c"), 0.5), _as_float(mood.get("a"), 0.5)
    except (TypeError, ValueError):
        return ""
    words = []
    if v >= 0.62:
        words.append("愉悦")
    elif v <= 0.38:
        words.append("有点低落")
    else:
        words.append("平静")
    if c >= 0.62 and v >= 0.55:
        words.append("好奇")
    if a <= 0.28:
        words.append("偏疲惫")
    elif a >= 0.66:
        words.append("有精神")
    return " · ".join(words[:2])


def format_summary(obs: dict) -> str:
    """把近况压成一段第一人称记忆文本；只含元数据，不出现对方的聊天 / 日程明细。"""
    if not isinstance(obs, dict) or not obs:
        return ""
    name = str(obs.get("other_name") or "另一位助手")
    parts = []
    ctime = _when(obs.get("created_ts"))
    ltime = _when(obs.get("last_interaction_ts"))
    if ctime:
        days = max(1, int((_as_float(obs.get("observed_ts")) - _as_float(obs.get("created_ts"))) / 86400.0) + 1)
        line = "从 %s 起陪着你，已经 %d 天" % (ctime, days)
        if ltime:
            line += "，最近一次互动是 %s" % ltime
        parts.append(line)
    elif ltime:
        parts.append("最近一次互动是 %s" % ltime)
    if _as_int(obs.get("interactions_total")) > 0:
        parts.append("累计互动 %d 次" % _as_int(obs.get("interactions_total")))
    if _as_int(obs.get("games_count")) > 0:
        line = "下过 %d 局棋（合计 %d 手）" % (
            _as_int(obs.get("games_count")), _as_int(obs.get("total_moves")))
        gtime = _when(obs.get("last_game_ts"))
        if gtime:
            line += "，最近一局在 %s" % gtime
            if _as_int(obs.get("last_game_moves")) > 0:
                line += "（%d 手）" % _as_int(obs.get("last_game_moves"))
        parts.append(line)
    if _as_int(obs.get("files_count")) > 0:
        line = "帮你处理过 %d 次资料" % _as_int(obs.get("files_count"))
        ftime = _when(obs.get("last_files_ts"))
        if ftime:
            line += "，最近一次在 %s" % ftime
        parts.append(line)
    mood_text = mood_label(obs.get("mood"))
    if mood_text:
        mtime = _when(obs.get("mood_ts"))
        line = "最近心情 %s" % mood_text
        if mtime:
            line += "（%s）" % mtime
        parts.append(line)
    if not parts:
        return ""
    return ("%s 那边的近况：%s。这些只是大概，不包含对方的聊天、记忆或日程细节。"
            % (name, "；".join(parts)))


def _compact(obs: dict, include_mood: bool = True) -> dict:
    """把近况压成定长字典供指纹计算：时间戳取整、计数转 int；``include_mood=False`` 时不带情绪。

    输出：只含计数 / 时间戳 / 可选情绪三维的扁平字典（不含任何原文）。
    **硬约束**：``mood_ts`` 刻意不进这里——情绪时间戳每次 tick 都变，带上会让「没变化」也反复写记忆。
    """
    mood = obs.get("mood") if isinstance(obs.get("mood"), dict) else {}
    q = {k: round(_as_float(mood.get(k), 0.5), 1) for k in ("v", "c", "a")} if mood else {}
    data = {
        "other": str(obs.get("other") or ""),
        "games_count": _as_int(obs.get("games_count")),
        "total_moves": _as_int(obs.get("total_moves")),
        "last_game_ts": round(_as_float(obs.get("last_game_ts")), 0),
        "last_game_moves": _as_int(obs.get("last_game_moves")),
        "interactions_total": _as_int(obs.get("interactions_total")),
        "created_ts": round(_as_float(obs.get("created_ts")), 0),
        "last_interaction_ts": round(_as_float(obs.get("last_interaction_ts")), 0),
        "files_count": _as_int(obs.get("files_count")),
        "last_files_ts": round(_as_float(obs.get("last_files_ts")), 0),
    }
    if include_mood:
        data["mood"] = q
        # 注意：mood_ts 不进指纹。情绪时间戳每次 tick 都变，带上它会让「没变化」也反复写记忆。
    return data


def fingerprint(obs: dict, include_mood: bool = True) -> str:
    """近况指纹：``_compact`` 后按键排序序列化，取 sha1 十六进制前 16 位。

    输入：``read_observation`` 的结果；``include_mood=False`` 时只算活动指纹（局数 / 手数 / 资料次数 / 时间戳）。
    输出：短字符串，存进记忆 ``meta`` 用于「同一份近况不重复写」。
    **硬约束**：纯函数、不读库；同一份近况必须得到稳定同值（时间戳已取整、键已排序）。
    """
    raw = json.dumps(_compact(obs, include_mood), ensure_ascii=False, sort_keys=True)
    return hashlib.sha1(raw.encode("utf-8")).hexdigest()[:16]


def mood_distance(a, b) -> float:
    """两套情绪三维的最大分量差；任一侧缺失 / 非字典 / 脏值返回 ``1.0``（当作「变化很大」）。"""
    if not isinstance(a, dict) or not isinstance(b, dict) or not a or not b:
        return 1.0
    try:
        return max(abs(_as_float(a.get(k), 0.5) - _as_float(b.get(k), 0.5)) for k in ("v", "c", "a"))
    except (TypeError, ValueError):
        return 1.0


class CrossAssistantService:
    """空闲时读取另一位助手的近况并写进自己的记忆；失败只打日志。"""

    def __init__(self, cfg, memory, backend_root="", enabled=None, now_fn=None):
        """装配跨助手近况服务：从配置取开关、两个最小间隔与情绪阈值，并记住记忆服务。

        输入：配置、记忆服务（需带 ``store``）、可选 backend 根目录 / 启用覆盖 / 可注入时钟。
        输出：无；构造期**不读库、不建任务**。
        跨文件：``main.py`` 的 ``_schedule_cross`` 负责 ``create_task(maybe_observe(...))``。
        **硬约束**：``mood_interval_sec`` 不小于 ``interval_sec``；``mood_delta`` 夹到 ``0.02~0.50``。
        """
        self.cfg = cfg
        self.memory = memory
        self.backend_root = str(backend_root or _backend_dir())
        self.enabled = bool(getattr(cfg, "cross_assistant_enabled", True) if enabled is None else enabled)
        self.interval_sec = max(0, int(float(getattr(cfg, "cross_assistant_interval_min", 20) or 20)) * 60)
        self.mood_interval_sec = max(self.interval_sec, int(float(
            getattr(cfg, "cross_assistant_mood_interval_min", 45) or 45)) * 60)
        self.mood_delta = max(0.02, min(0.50, float(getattr(cfg, "cross_assistant_mood_delta", 0.12) or 0.12)))
        self._now = now_fn if callable(now_fn) else time.time
        self._lock = asyncio.Lock()
        self._last_check = 0.0
        self._last_result = None

    def set_enabled(self, on: bool) -> None:
        """运行期开关（``/api/config`` 推过来）：只改本对象，不清已写记忆、不碰对方的库。"""
        self.enabled = bool(on)

    def status(self) -> dict:
        """状态快照：开关、对方的 id 与名字、最小间隔（分钟）、最近一次观察的时间戳。"""
        return {
            "enabled": self.enabled,
            "other": other_id(getattr(self.cfg, "assistant_id", "azure")),
            "other_name": other_name(getattr(self.cfg, "assistant_id", "azure")),
            "interval_min": self.interval_sec // 60,
            "last_observation_ts": _as_float((self._last_result or {}).get("observed_ts")),
        }

    async def maybe_observe(self, trigger: str = "idle"):
        """读一次并写入自己的记忆；返回记忆 id / ``None``。"""
        if not self.enabled:
            return None
        store = getattr(self.memory, "store", None)
        if store is None:
            return None
        now = _as_float(self._now(), time.time()) or time.time()
        if now - self._last_check < 60.0:
            return None
        self._last_check = now
        async with self._lock:
            try:
                obs = await asyncio.to_thread(read_observation,
                                               getattr(self.cfg, "assistant_id", "azure"),
                                               self.backend_root, now)
                if not obs:
                    return None
                fp = fingerprint(obs)
                activity_fp = fingerprint(obs, include_mood=False)
                rows = await asyncio.to_thread(store.recent_by_kind, "other_assistant", 8)
                last = None
                for row in rows or []:
                    meta = row.get("meta") if isinstance(row.get("meta"), dict) else {}
                    if str(meta.get("other") or "") == str(obs.get("other") or ""):
                        last = row
                        break
                if last is not None:
                    meta = last.get("meta") if isinstance(last.get("meta"), dict) else {}
                    last_ts = _as_float(last.get("ts"))
                    if str(meta.get("fingerprint") or "") == fp:
                        return None
                    same_activity = str(meta.get("activity_fp") or "") == activity_fp
                    if same_activity and mood_distance(meta.get("mood"), obs.get("mood")) < self.mood_delta:
                        return None
                    need = self.mood_interval_sec if same_activity else self.interval_sec
                    if now - last_ts < need:
                        return None
                text = format_summary(obs)
                if not text:
                    return None
                meta = {
                    "other": str(obs.get("other") or ""),
                    "other_name": str(obs.get("other_name") or ""),
                    "fingerprint": fp,
                    "activity_fp": activity_fp,
                    "mood": obs.get("mood") if isinstance(obs.get("mood"), dict) else {},
                    "observed_ts": now,
                    "trigger": str(trigger or "")[:24],
                    "metadata_only": True,
                }
                mid = await asyncio.to_thread(
                    store.write, text, kind="other_assistant",
                    tag="other:%s" % str(obs.get("other") or ""), meta=meta)
                if mid:
                    old_ids = []
                    for row in rows or []:
                        m = row.get("meta") if isinstance(row.get("meta"), dict) else {}
                        if str(m.get("other") or "") == str(obs.get("other") or "") and int(row.get("id") or 0) != int(mid):
                            old_ids.append(int(row.get("id") or 0))
                    if old_ids:
                        await asyncio.to_thread(store.supersede, old_ids, int(mid), "other:updated")
                    self._last_result = obs
                return mid
            except Exception as e:          # noqa: BLE001 —— 近况读取绝不影响任何主流程
                print("[Cross] 近况观察失败（已忽略）：%s" % e)
                return None

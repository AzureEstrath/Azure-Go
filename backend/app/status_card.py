"""助手对外标签（v5.1.3）：最近情绪 + 一条自己挑的开心 / 感兴趣的事。

**产品语义**
- 每位助手有一张只读的「公开标签」，另外两位在聊天提示词里能看到；
- 标签只包含两样东西：最近情绪（由 mood 三维压成中文）与一条**自己挑的**记忆摘要；
- 只从 ``episodes``（已经压缩过的相处摘要）里挑，绝不暴露聊天原文 / 日程明细；
- 挑选偏好：最近 7 天、情绪偏正面或带「发现 / 喜欢 / 有趣」等兴趣线索、不与最近三条重复。

**效率与稳定**
- 每轮聊天后刷新一次，原子写（``.tmp`` → ``os.replace``），单文件 < 1KB；
- 读取按 60 秒 TTL 缓存，不让每次出话都碰磁盘；
- 任何异常只打一行日志并返回旧卡片 / 空串，绝不影响聊天。

**参考方法**
- Generative Agents（2023）的 recency × importance × relevance 打分；
- MemoryBank 的「情绪强度决定记忆权重」；
- Mem0（2025）的「先找相似、再决定新增 / 覆盖」思路（这里用于避免重复高亮）。
"""
# 【跨文件】上游：memory_service.remember_chat、agent._extra_note ｜ 下游：—
# 总览：docs/PROJECT_MAP.md


import datetime
import json
import os
import re
import time

# 兴趣线索：没有情绪数值时，用这些词判断「这件事她愿意拿出来说」。
_INTEREST_WORDS = (
    "发现", "喜欢", "有趣", "好玩", "第一次", "原来", "好奇", "开心", "惊喜",
    "学到", "想通", "好看", "好听", "好吃", "顺手", "得意", "小发现", "意外",
)
_MAX_HIGHLIGHT_CHARS = 60
_KEEP_HIGHLIGHTS = 3
_CACHE_TTL_SEC = 60.0
# 身份题 / 寒暄 / 纯提问不是「值得对外讲的记忆」。
_META_RE = re.compile(r"(你是AI|你是谁|你叫什么|自我介绍|主色调|什么颜色|在吗|你好|评价一下|怎么样|为什么)")
_GENERIC_RE = re.compile(r"^(是呀|好呀|收到|嗯|好|在的|我在|真的记好了|已经记|听起来不错|那就)[，。！!～~…\s]*")

_cache = {"ts": 0.0, "key": "", "text": ""}


def _assistant_ids():
    """三位助手的固定 id 顺序（与 AssistantProfiles / cross_assistant 对齐）。"""
    return ("azure", "bordeaux", "snowink")


def _names():
    return {"azure": "Azure", "bordeaux": "Bordeaux", "snowink": "Snowink"}


def shared_dir(memory_db_path: str) -> str:
    """记忆库路径 → 共享 ``data/public`` 目录。

    azure 的库在 ``backend/data/memory.db``；bordeaux / snowink 在
    ``backend/data/<id>/memory.db``。两种都归一到 ``backend/data/public``。
    """
    p = os.path.abspath(str(memory_db_path or ""))
    d = os.path.dirname(p) or os.getcwd()
    if os.path.basename(d).lower() in ("bordeaux", "snowink"):
        d = os.path.dirname(d)
    return os.path.join(d, "public")


def _card_path(data_root: str, assistant_id: str) -> str:
    return os.path.join(str(data_root or ""), "%s.json" % str(assistant_id or "azure"))


def _clean_text(text) -> str:
    """压成一行、去语气/动作标记、截断；空 / 太短返回空串。"""
    s = " ".join(str(text or "").split())
    for token in ("[[tone:sigh]]", "[[tone:cheer]]", "[[tone:proud]]"):
        s = s.replace(token, "")
    s = s.strip(" 　:：;；,，。")
    if len(s) < 8:
        return ""
    return s[:_MAX_HIGHLIGHT_CHARS]


def _recency(ts, now) -> float:
    """7 天半衰的 recency（0~1）；未来时间按 1 处理。"""
    try:
        age = max(0.0, float(now) - float(ts))
    except (TypeError, ValueError):
        return 0.0
    return 0.5 ** (age / (7.0 * 86400.0))


def _highlight_text(row) -> str:
    """把「玩家：…；助手：…」整理成一句可对外讲的第一人称记忆。

    优先取玩家侧的具体事件（不是身份题 / 寒暄 / 提问），其次取助手的实质回应；
    **不暴露原始问答格式**，统一加上「最近记着 / 最近在想」的框。
    """
    raw = _clean_text(row.get("summary") or row.get("text") or "")
    if raw == "":
        return ""
    left, right = raw, ""
    if "；" in raw:
        left, right = raw.split("；", 1)
        if "：" in right:
            right = right.split("：", 1)[1]
    left = re.sub(r"^\s*(玩家|用户)\s*[:：]\s*", "", left).strip()
    right = re.sub(r"^\s*(Azure|Bordeaux|Snowink|助手)\s*[:：]\s*", "", right).strip()

    def usable(s):
        return (len(s) >= 8 and not _META_RE.search(s)
                and not _GENERIC_RE.match(s) and not s.endswith(("吗", "呢", "？", "?")))

    if usable(left):
        return ("最近记着：%s" % left)[:_MAX_HIGHLIGHT_CHARS]
    if usable(right):
        return ("最近在想：%s" % right)[:_MAX_HIGHLIGHT_CHARS]
    return ""


def _highlight_score(row, now) -> float:
    """一条 episode → 0~1 的「值得拿出来说」分数；身份题 / 寒暄直接 0。"""
    text = _highlight_text(row)
    if text == "":
        return 0.0
    mood = row.get("mood") if isinstance(row.get("mood"), dict) else {}
    try:
        v = max(0.0, min(1.0, float(mood.get("v", 0.5))))
    except (TypeError, ValueError):
        v = 0.5
    interest = 1.0 if any(w in text for w in _INTEREST_WORDS) else 0.0
    # 没有兴趣线索时，心情必须真的偏正面才值得公开。
    if v < 0.62 and interest == 0.0:
        return 0.0
    length = min(1.0, len(text) / 48.0)
    return 0.45 * v + 0.25 * interest + 0.20 * _recency(row.get("ts"), now) + 0.10 * length


def pick_highlight(episodes, now=None, exclude=None) -> str:
    """从 episode 摘要里挑一条；没有合适的返回空串。纯函数、零 IO。"""
    moment = time.time() if now is None else float(now)
    # 排除项既可能是原始摘要，也可能是已经格式化好的标签：两种都归一。
    banned = set()
    for x in (exclude or []):
        raw = str(x or "").strip()
        if raw == "":
            continue
        banned.add(raw if raw.startswith(("最近记着：", "最近在想："))
                   else _highlight_text({"summary": raw}))
    best, best_score = "", 0.0
    for row in episodes or []:
        if not isinstance(row, dict):
            continue
        text = _highlight_text(row)
        if text == "" or text in banned:
            continue
        score = _highlight_score(row, moment)
        # 低于 0.55 的多半是平淡流水，不往标签里放。
        if score > best_score and score >= 0.55:
            best, best_score = text, score
    return best


def _read_json(path: str) -> dict:
    try:
        with open(path, "r", encoding="utf-8") as f:
            data = json.load(f)
        return data if isinstance(data, dict) else {}
    except Exception:                       # noqa: BLE001 —— 缺失 / 坏文件按空卡片
        return {}


def read_card(data_root: str, assistant_id: str) -> dict:
    """读一张公开标签；不存在 / 坏 JSON 返回 ``{}``。"""
    return _read_json(_card_path(data_root, assistant_id))


def refresh(data_root: str, assistant_id: str, assistant_name: str = "",
            mood=None, episodes=None, now=None) -> dict:
    """刷新并原子写入自己的公开标签；失败返回旧卡片 / 空字典，不上抛。"""
    moment = time.time() if now is None else float(now)
    try:
        path = _card_path(data_root, assistant_id)
        old = _read_json(path)
        history = old.get("recent_highlights") if isinstance(old.get("recent_highlights"), list) else []
        highlight = pick_highlight(episodes, now=moment, exclude=history)
        if highlight == "":
            highlight = str(old.get("highlight", {}).get("text", "") or "") \
                if isinstance(old.get("highlight"), dict) else ""
        try:
            v = max(0.0, min(1.0, float((mood or {}).get("v", 0.5))))
            c = max(0.0, min(1.0, float((mood or {}).get("c", 0.5))))
            a = max(0.0, min(1.0, float((mood or {}).get("a", 0.5))))
        except (TypeError, ValueError):
            v = c = a = 0.5
        try:
            from .cross_assistant import mood_label
            label = mood_label({"v": v, "c": c, "a": a}) or "平静"
        except Exception:                   # noqa: BLE001
            label = "平静"
        hist = [str(x) for x in history if str(x)]
        if highlight and highlight not in hist:
            hist.insert(0, highlight)
        card = {
            "assistant": str(assistant_id or "azure"),
            "name": str(assistant_name or _names().get(assistant_id, "助手")),
            "updated_ts": moment,
            "updated": datetime.datetime.fromtimestamp(moment).strftime("%Y-%m-%d %H:%M"),
            "mood": {"label": label, "v": round(v, 2), "c": round(c, 2), "a": round(a, 2)},
            "highlight": {"text": highlight, "ts": moment} if highlight else {},
            "recent_highlights": hist[:_KEEP_HIGHLIGHTS],
        }
        os.makedirs(os.path.dirname(path), exist_ok=True)
        tmp = path + ".tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(card, f, ensure_ascii=False, indent=2)
        os.replace(tmp, path)
        _cache["ts"] = 0.0                     # 自己刷新后让下次读取重新拉盘
        return card
    except Exception as e:                     # noqa: BLE001 —— 标签失败绝不影响聊天
        print("[StatusCard] 刷新失败（已忽略）：%s" % e)
        try:
            return read_card(data_root, assistant_id)
        except Exception:                      # noqa: BLE001
            return {}


def peers_note(current_id: str, data_root: str, now=None) -> str:
    """另外两位的公开标签 → 一段提示词；无卡片 / 无变化返回空串（带 60 秒缓存）。"""
    moment = time.time() if now is None else float(now)
    key = "%s|%s" % (str(current_id or ""), str(data_root or ""))
    if (moment - float(_cache["ts"]) < _CACHE_TTL_SEC
            and str(_cache["key"]) == key and str(_cache["text"])):
        return str(_cache["text"])
    lines = []
    for aid in _assistant_ids():
        if aid == str(current_id or "azure"):
            continue
        card = read_card(data_root, aid)
        if not card:
            continue
        name = str(card.get("name") or _names().get(aid, "助手"))
        mood = card.get("mood") if isinstance(card.get("mood"), dict) else {}
        label = str(mood.get("label") or "平静")
        line = "- %s：最近心情「%s」" % (name, label)
        hl = card.get("highlight") if isinstance(card.get("highlight"), dict) else {}
        text = _clean_text(hl.get("text") if isinstance(hl, dict) else "")
        if text:
            line += "；最近在意「%s」" % text
        when = str(card.get("updated") or "")
        if when:
            line += "（%s）" % when
        lines.append(line)
    if not lines:
        text = ""
    else:
        text = ("【同行公开标签 · 她们愿意让你看到的】\n" + "\n".join(lines)
                + "\n（这是对方主动公开的情绪与一件小事；可以接话，但不要追问细节或替对方发挥。）")
    _cache["ts"] = moment
    _cache["key"] = key
    _cache["text"] = text
    return text

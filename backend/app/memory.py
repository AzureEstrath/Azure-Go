"""长期记忆：跨局记得玩家这个人（与 ``state.py`` 的局内记忆互不替代）。

局内记忆（``GameState.memory_log``）管「这盘棋」，随快照回滚、上限 18 条；
长期记忆管「这个人」，落 SQLite 文件、跨局存活。

设计取舍：
- **只用标准库**（``sqlite3`` + ``json``）：向量以 JSON 文本存库，余弦在 Python 里算，
  不引入 numpy / chroma / faiss——记忆规模上限 2000 条，这点计算量不值得加依赖。
- **检索两级**：配了 ``embed_fn`` 就按余弦相似度排序；**向量命中不足 ``k`` 条时，余量用关键词
  从尚未命中的行里补齐**（混合库：写入时 embedding 失败或旧库遗留的无向量行，不会被有向量的
  行压掉）；没配 ``embed_fn``、或本地 / 云端 embedding 报错（401 / 超时）时整段降级为关键词匹配
  （score 固定 0.0，不伪造相似度）。v4.3.1 起向量带 ``model`` 指纹 + ``dim``，换模型后旧向量
  不会跨模型比较；v4.3.2 起关键词查询过滤通用词，多词查询至少命中两个不同词。
- **一切故障都不影响对局**：DB 打不开 / 不可写、embedding 抛异常都只打日志，
  写失败返回 ``None``、检索返回 ``[]``，绝不把异常抛回编排层。
- **写入有硬上限**：单条 ``MAX_TEXT_LEN`` 字、同 tag + 同 text 去重、
  库内总行数 ``MEMORY_MAX_ROWS``（超出按时间淘汰最旧，连同其向量）。
- **并发**：WS 与 REST 可能同时读写——连接 ``check_same_thread=False``，
  所有库操作走同一把锁；网络调用（embedding）放在锁外，别让慢接口卡住别的请求。
"""
# 【跨文件】上游：— ｜ 下游：association.py、memory_semantics.py ｜ 总览：docs/PROJECT_MAP.md



import json
import math
import os
import re
import sqlite3
import threading
import time

from . import memory_semantics as emo_sem
from . import association as association_mod

MEMORY_MAX_ROWS = 2000          # 库内记忆行数上限（超出按时间淘汰最旧）
CHAT_MAX_ROWS = 1000            # 聊天原文流水上限（超出按时间淘汰最旧；与 memories 解耦）
EPISODE_GAP_SEC = 900           # 一段 episode 的空档上限：超过 15 分钟就收束成摘要
EPISODE_MAX_TURNS = 6           # 一段 episode 最多几轮对话（MaiBot 式 episode，不无限长）
EPISODE_MAX_CHARS = 620         # 一段 episode 的摘要上限（超了先收束，另起一段）
EPISODE_VALENCE_JUMP = 0.30     # 情绪效价跳变边界：同一段聊天里大起大落时另起一段
# v4.4.0（参考 ZifaMem 的 session summary → episodic 提升）：
# 巩固分 = 情绪峰值 × 0.55 + 轮数占比 × 0.30 + 近因 × 0.15。
# 超过阈值才标成 episode_promoted（更强的长期记忆）；其余仍保留摘要，但召回吃很小的保留惩罚。
EPISODE_PROMOTE_SCORE = 0.55
EPISODE_SCORE_PEAK = 0.55
EPISODE_SCORE_TURNS = 0.30
EPISODE_SCORE_RECENCY = 0.15
MAX_TEXT_LEN = 200              # 单条记忆写入时的字数上限
MAX_CHAT_USER_LEN = 240          # 聊天流水：玩家单句上限
MAX_CHAT_REPLY_LEN = 360         # 聊天流水：Azure 单句上限
MAX_INJECT_ITEM_CHARS = 120     # 注入提示词时单条记忆的字数上限
ASSOC_MAX_TURNS = 300           # 关联挖掘只保留最近 N 轮聊天事务（再往前只留结果，不无限增长）
ASSOC_REFRESH_EVERY = 6         # 每 N 轮重挖一次；单轮只追加事务，不做全量扫描

# 关键词检索的切分：ASCII 按词、CJK 按二元组（中文没空格，整串匹配对不上自然问句）
_CJK_RE = re.compile(r"[\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff]+")
_WORD_RE = re.compile(r"[0-9a-z_]+")
# 查询侧通用词：几乎每条聊天记忆都有，留在关键词里会让“任何一句都命中所有记忆”。
# 只过滤**查询**的词，记忆原文不动；过滤后为空则不走关键词召回。
_QUERY_STOP_TERMS = {
    "玩家", "我们", "你们", "这个", "那个", "什么", "怎么", "就是", "还是",
    "可以", "现在", "时候", "今天", "明天", "昨天", "最近", "事情", "东西",
    "有点", "已经", "然后", "因为",
}

_SCHEMA = (
    """CREATE TABLE IF NOT EXISTS memories (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        ts REAL NOT NULL,
        kind TEXT NOT NULL DEFAULT 'fact',
        tag TEXT NOT NULL DEFAULT '',
        text TEXT NOT NULL,
        meta TEXT NOT NULL DEFAULT '{}',
        emo_v REAL NOT NULL DEFAULT -1,
        emo_a REAL NOT NULL DEFAULT -1,
        emo_tag TEXT NOT NULL DEFAULT '',
        status TEXT NOT NULL DEFAULT 'active',
        superseded_by INTEGER NOT NULL DEFAULT 0,
        superseded_ts REAL NOT NULL DEFAULT 0,
        superseded_reason TEXT NOT NULL DEFAULT ''
    )""",
    """CREATE TABLE IF NOT EXISTS vectors (
        mem_id INTEGER PRIMARY KEY,
        vec TEXT NOT NULL,
        model TEXT NOT NULL DEFAULT '',
        dim INTEGER NOT NULL DEFAULT 0
    )""",
    """CREATE TABLE IF NOT EXISTS games (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        ts REAL NOT NULL,
        result TEXT NOT NULL DEFAULT '',
        summary TEXT NOT NULL DEFAULT '',
        moves TEXT NOT NULL DEFAULT '[]',
        meta TEXT NOT NULL DEFAULT '{}'
    )""",
    """CREATE TABLE IF NOT EXISTS chat_history (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        ts REAL NOT NULL,
        mode TEXT NOT NULL DEFAULT '',
        user_text TEXT NOT NULL DEFAULT '',
        reply_text TEXT NOT NULL DEFAULT '',
        mood TEXT NOT NULL DEFAULT '{}'
    )""",
    """CREATE TABLE IF NOT EXISTS episodes (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        ts REAL NOT NULL,
        source TEXT NOT NULL DEFAULT '',
        started_ts REAL NOT NULL DEFAULT 0,
        ended_ts REAL NOT NULL DEFAULT 0,
        turns INTEGER NOT NULL DEFAULT 0,
        summary TEXT NOT NULL DEFAULT '',
        mood TEXT NOT NULL DEFAULT '{}',
        meta TEXT NOT NULL DEFAULT '{}'
    )""",
    # v4.7.0：关联挖掘的原始事务（每轮聊天的词元素）与结果（常一起出现的元素）。
    # 原始事务只保留最近 ASSOC_MAX_TURNS 轮；结果按 support / confidence / lift 门槛保存。
    """CREATE TABLE IF NOT EXISTS memory_assoc_turns (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        ts REAL NOT NULL DEFAULT 0,
        tokens TEXT NOT NULL DEFAULT '[]'
    )""",
    """CREATE TABLE IF NOT EXISTS memory_assoc_patterns (
        items TEXT PRIMARY KEY,
        support INTEGER NOT NULL DEFAULT 0,
        confidence REAL NOT NULL DEFAULT 0,
        lift REAL NOT NULL DEFAULT 0,
        updated_ts REAL NOT NULL DEFAULT 0
    )""",
)

# 旧库缺列时的补列（表 -> 列 -> 建列语句）；主键列不在此列，缺主键的库不认。
_COLUMNS = {
    "memories": {
        "ts": "REAL NOT NULL DEFAULT 0",
        "kind": "TEXT NOT NULL DEFAULT 'fact'",
        "tag": "TEXT NOT NULL DEFAULT ''",
        "text": "TEXT NOT NULL DEFAULT ''",
        "meta": "TEXT NOT NULL DEFAULT '{}'",
        # v4.3.0：二维情绪矩阵 + 标签 + supersede 状态（旧库自动补列）
        "emo_v": "REAL NOT NULL DEFAULT -1",
        "emo_a": "REAL NOT NULL DEFAULT -1",
        "emo_tag": "TEXT NOT NULL DEFAULT ''",
        "status": "TEXT NOT NULL DEFAULT 'active'",
        "superseded_by": "INTEGER NOT NULL DEFAULT 0",
        "superseded_ts": "REAL NOT NULL DEFAULT 0",
        "superseded_reason": "TEXT NOT NULL DEFAULT ''",
    },
    "vectors": {"vec": "TEXT NOT NULL DEFAULT '[]'",
                "model": "TEXT NOT NULL DEFAULT ''",
                "dim": "INTEGER NOT NULL DEFAULT 0"},
    "games": {
        "ts": "REAL NOT NULL DEFAULT 0",
        "result": "TEXT NOT NULL DEFAULT ''",
        "summary": "TEXT NOT NULL DEFAULT ''",
        "moves": "TEXT NOT NULL DEFAULT '[]'",
        "meta": "TEXT NOT NULL DEFAULT '{}'",
    },
    "chat_history": {
        "ts": "REAL NOT NULL DEFAULT 0",
        "mode": "TEXT NOT NULL DEFAULT ''",
        "user_text": "TEXT NOT NULL DEFAULT ''",
        "reply_text": "TEXT NOT NULL DEFAULT ''",
        "mood": "TEXT NOT NULL DEFAULT '{}'",
    },
    "episodes": {
        "ts": "REAL NOT NULL DEFAULT 0",
        "source": "TEXT NOT NULL DEFAULT ''",
        "started_ts": "REAL NOT NULL DEFAULT 0",
        "ended_ts": "REAL NOT NULL DEFAULT 0",
        "turns": "INTEGER NOT NULL DEFAULT 0",
        "summary": "TEXT NOT NULL DEFAULT ''",
        "mood": "TEXT NOT NULL DEFAULT '{}'",
        "meta": "TEXT NOT NULL DEFAULT '{}'",
    },
}


def _clip(text: str, limit: int) -> str:
    """截到 ``limit`` 字；真的截了才用「…」标记（不静默砍半句）。"""
    if limit <= 0:
        return ""
    if len(text) <= limit:
        return text
    if limit == 1:
        return "…"
    return text[:limit - 1] + "…"


def _json(v) -> str:
    """把 meta 之类的字典序列化成文本；不是字典或不可序列化时退回 ``'{}'``。"""
    try:
        return json.dumps(v if isinstance(v, dict) else {}, ensure_ascii=False)
    except Exception:                   # noqa: BLE001 —— 脏 meta 不值得丢一条记忆
        return "{}"


def _loads_meta(raw) -> dict:
    """把库里的 meta 文本解析成字典；脏值 / 非字典一律 ``{}``（不抛异常）。"""
    try:
        got = json.loads(str(raw or "{}"))
    except (TypeError, ValueError):
        return {}
    return got if isinstance(got, dict) else {}


def _keywords(query: str) -> list:
    """把查询切成关键词：ASCII 按词、CJK 按二元组（单字查询退化成单字）。

    整串匹配对不上自然问句（「讲讲定式」对不上「定式讲解」），二元组是纯标准库里
    最省事又够用的切法；命中的词越多越靠前不在关键词模式里体现（score 固定 0.0）。
    v4.3.2：过滤「玩家 / 喜欢 / 最近」这类每条记忆都有的通用词，避免一句“玩家最近……”
    把整个库都关键词命中。过滤后没有有效词 ⇒ 返回空列表（没把握就不召回）。
    """
    q = str(query or "").strip().lower()
    if q == "":
        return []
    terms = [w for w in _WORD_RE.findall(q) if len(w) >= 2]
    for run in _CJK_RE.findall(q):
        if len(run) == 1:
            terms.append(run)
        else:
            terms.extend(run[i:i + 2] for i in range(len(run) - 1))
    terms = [t for t in terms if t not in _QUERY_STOP_TERMS]
    return terms


def cosine(a: list, b: list) -> float:
    """纯 Python 余弦相似度；空向量 / 维度不一致返回 0.0（不抛异常）。"""
    if not a or not b or len(a) != len(b):
        return 0.0
    dot = na = nb = 0.0
    for x, y in zip(a, b):
        dot += float(x) * float(y)
        na += float(x) * float(x)
        nb += float(y) * float(y)
    if na <= 0.0 or nb <= 0.0:
        return 0.0
    return float(dot / math.sqrt(na * nb))


def inject_text(items: list, max_chars: int) -> str:
    """把召回结果拼成给提示词用的一段文字（逐条截到 ``MAX_INJECT_ITEM_CHARS``）。

    只管「拼」和「截」：标题、免责措辞由 ``prompts.long_term_note`` 负责；
    分隔符也算进 ``max_chars``，返回值不会超预算。
    """
    out = []
    used = 0
    limit = max(0, int(max_chars or 0))
    for it in items or []:
        text = " ".join(str((it or {}).get("text", "")).split())
        if text == "":
            continue
        piece = _clip(text, MAX_INJECT_ITEM_CHARS)
        sep = 1 if out else 0           # 「；」分隔符也占预算
        room = limit - used - sep
        if room <= 1:                   # 只剩放不下一个字的位置：不如不加
            break
        if len(piece) > room:
            piece = _clip(piece, room)
        out.append(piece)
        used += sep + len(piece)
    return "；".join(out)


def _valence(mood):
    """从 episode 的 mood 列 / 当前 mood 里取愉悦度；取不到返回 ``None``（不猜）。"""
    src = mood
    if isinstance(src, str):
        try:
            src = json.loads(src or "{}")
        except (TypeError, ValueError):
            return None
    if not isinstance(src, dict):
        return None
    try:
        v = float(src.get("v"))
    except (TypeError, ValueError, OverflowError):
        return None
    if not math.isfinite(v) or v < 0.0 or v > 1.0:
        return None
    return v


def _valence_jump(prev_mood, mood) -> bool:
    """情绪边界：一段 episode 内效价跳变超过阈值 ⇒ 上一段收束。

    这是规则层的**事件分割**信号之一（话题 / 时间 / 情绪三路里先落情绪），
    不调用 LLM；取不到两边的效价时一律不切（宁可少切，不把普通聊天切碎）。
    """
    a = _valence(prev_mood)
    b = _valence(mood)
    if a is None or b is None:
        return False
    return abs(a - b) >= EPISODE_VALENCE_JUMP


def _mood_charge(mood) -> float:
    """当前一轮聊天的情感电荷（0~1）；情绪未知返回 0.0（不知道就不算重）。"""
    emo = emo_sem.emotion_of_mood(mood)
    if emo is None:
        return 0.0
    return emo_sem.somatic_charge(emo["v"], emo["a"])


def _episode_salience(turns, peak_charge, recency=1.0) -> float:
    """episode 的巩固分（0~1）：情绪峰值为主，轮数为辅，近因为弱信号。

    纯函数、零 LLM；轮数取「本段轮数 / 上限」，避免长聊天把普通闲聊也抬成高显著。
    """
    try:
        n = max(1.0, float(turns))
    except (TypeError, ValueError):
        n = 1.0
    try:
        peak = max(0.0, min(1.0, float(peak_charge)))
    except (TypeError, ValueError):
        peak = 0.0
    try:
        recent = max(0.0, min(1.0, float(recency)))
    except (TypeError, ValueError):
        recent = 1.0
    turns_part = min(1.0, n / float(EPISODE_MAX_TURNS))
    return max(0.0, min(1.0,
                         EPISODE_SCORE_PEAK * peak
                         + EPISODE_SCORE_TURNS * turns_part
                         + EPISODE_SCORE_RECENCY * recent))


def _episode_meta(prev_meta, mood, turns):
    """把本轮的电荷并进 episode meta；只保留峰值与巩固分，不堆每轮明细。"""
    meta = dict(prev_meta) if isinstance(prev_meta, dict) else {}
    charge = _mood_charge(mood)
    try:
        peak = max(float(meta.get("peak_charge", 0.0) or 0.0), charge)
    except (TypeError, ValueError):
        peak = charge
    meta["peak_charge"] = round(peak, 4)
    meta["somatic_charge"] = round(peak, 4)
    meta["salience"] = round(_episode_salience(turns, peak), 4)
    meta["promoted"] = bool(float(meta["salience"]) >= EPISODE_PROMOTE_SCORE)
    return meta


class MemoryStore:
    """长期记忆库：一条 sqlite 连接 + 一把锁，所有操作都失败安全。"""

    def __init__(self, db_path: str, embed_fn=None, now_fn=None, embed_model: str = "",
                 assistant_name: str = "Azure"):
        """``embed_fn(text, query=False) -> list[float]`` 与 ``now_fn() -> float`` 都可注入（测试用假实现）。

        ``embed_model``（v4.3.1）是向量指纹：写入时连同向量一起落库，召回只认同一模型的向量；
        换模型后旧向量不会被误用（后台回填由 ``MemoryService`` 触发）。
        """
        self._db_path = str(db_path or "")
        self.assistant_name = str(assistant_name or "Azure")
        self._embed_fn = embed_fn
        self._embed_model = str(embed_model or "")
        self._now_fn = now_fn if callable(now_fn) else time.time
        self._max_rows = MEMORY_MAX_ROWS     # 测试可临时收紧，验证淘汰
        self._lock = threading.Lock()
        self._conn = None
        self._embed_warned = False
        if self._db_path == "":
            print("[Memory] 未给数据库路径，长期记忆本次运行内关闭。")
            return
        try:
            d = os.path.dirname(os.path.abspath(self._db_path))
            if d and not os.path.isdir(d):
                os.makedirs(d, exist_ok=True)
            conn = sqlite3.connect(self._db_path, check_same_thread=False)
            conn.row_factory = sqlite3.Row
            conn.execute("PRAGMA journal_mode=WAL")
            self._ensure_schema(conn)
            self._conn = conn
        except Exception as e:              # noqa: BLE001 —— 库开不了就当记忆功能不存在
            print("[Memory] 数据库不可用（%s），长期记忆本次运行内关闭：%s" % (self._db_path, e))
            self._conn = None

    # —— 建库 / 迁移 ——

    @staticmethod
    def _ensure_schema(conn):
        """建表 + 补列：旧库缺表、缺列都自动补齐，绝不因为库形状不对而崩。"""
        for ddl in _SCHEMA:
            conn.execute(ddl)
        for table, cols in _COLUMNS.items():
            have = {r[1] for r in conn.execute("PRAGMA table_info(%s)" % table)}
            for name, ddl in cols.items():
                if name not in have:
                    conn.execute("ALTER TABLE %s ADD COLUMN %s %s" % (table, name, ddl))
        try:
            # 唯一索引兜住并发下同 tag+text 的重复写入；旧库里已有重复行时建不起来，
            # 那种库去重退回写入前的查重（不因此判库不可用）。
            conn.execute("CREATE UNIQUE INDEX IF NOT EXISTS idx_memories_tag_text ON memories(tag, text)")
        except Exception:                   # noqa: BLE001
            pass
        conn.commit()

    def _now(self) -> float:
        """当前墙钟秒；``now_fn`` 可注入（测试要固定时间，生产就是 ``time.time``）。"""
        return float(self._now_fn())

    def _embed(self, text: str, query: bool = False):
        """算向量；没配 embedding、或本地 / 云端报错（401/超时）时返回 ``None``。

        失败只影响检索质量（降级为关键词），不影响写入；日志只在**首次**失败时打一行，
        避免每个回合刷屏。``query=True`` 时若提供者支持查询前缀（Qwen3-Embedding 等），
        由 ``EmbedProvider`` 自己加前缀；旧的一参替身直接退化为普通调用。
        """
        if not callable(self._embed_fn):
            return None
        try:
            try:
                vec = self._embed_fn(text, query=query)
            except TypeError:               # 旧替身只收一个参数
                vec = self._embed_fn(text)
            vec = [float(x) for x in vec]
            return vec if vec else None
        except Exception as e:              # noqa: BLE001
            if not self._embed_warned:
                self._embed_warned = True
                print("[Memory] embedding 不可用（本次运行内降级为关键词检索）：%s" % e)
            return None

    def _count(self, table: str) -> int:
        """表行数（``memories`` / ``vectors`` 等）；``table`` 只由本模块内部常量传入，不接受外部输入。"""
        return int(self._conn.execute("SELECT COUNT(*) FROM %s" % table).fetchone()[0])

    def _evict(self):
        """超过行数上限时按时间淘汰最旧（连同其向量）。调用方必须持锁。"""
        excess = self._count("memories") - int(self._max_rows)
        if excess <= 0:
            return
        rows = self._conn.execute(
            "SELECT id FROM memories ORDER BY ts ASC, id ASC LIMIT ?", (excess,)).fetchall()
        ids = [int(r[0]) for r in rows]
        if not ids:
            return
        q = ",".join("?" * len(ids))
        self._conn.execute("DELETE FROM memories WHERE id IN (%s)" % q, ids)
        self._conn.execute("DELETE FROM vectors WHERE mem_id IN (%s)" % q, ids)

    # —— 对外接口 ——

    def write(self, text: str, *, kind: str = "fact", tag: str = "", meta: dict | None = None,
              mood=None) -> int | None:
        """写一条长期记忆，返回 id；失败返回 ``None``。

        规则：单条截到 ``MAX_TEXT_LEN``；同 tag + 同 text 视为重复（返回既有 id，
        不重复入库）；写入后超过 ``_max_rows`` 就淘汰最旧的。

        ``mood``（或 ``meta["mood"]``）里的三维情绪会转成**二维情绪矩阵**
        （``emo_v`` / ``emo_a`` + 九格标签）一起落库（v4.3.0）。情绪缺失时两列写 -1、
        标签空串——「不知道当时心情」不伪造成 0。
        """
        t = _clip(str(text or "").strip(), MAX_TEXT_LEN)
        if t == "":
            return None
        tag = str(tag or "")
        kind = str(kind or "fact")
        m = dict(meta) if isinstance(meta, dict) else {}
        emo = emo_sem.emotion_of_mood(mood if mood is not None else m.get("mood"))
        emo_v = float(emo["v"]) if emo else -1.0
        emo_a = float(emo["a"]) if emo else -1.0
        emo_tag = str(emo["tag"]) if emo else ""
        if emo is not None and "somatic_charge" not in m:
            # v4.4.0：情感电荷跟着记忆一起落库（旧行没有时由召回时按二维情绪补算）。
            m["somatic_charge"] = round(emo_sem.somatic_charge(emo_v, emo_a), 4)
        if self._conn is None:
            return None
        vec = self._embed(t)                # 网络调用放锁外，别卡住并发请求
        with self._lock:
            if self._conn is None:          # close() 可能刚好发生
                return None
            try:
                row = self._conn.execute(
                    "SELECT id, status FROM memories WHERE tag = ? AND text = ? "
                    "ORDER BY id ASC LIMIT 1", (tag, t)).fetchone()
                if row is not None:
                    # 重复写入：复用同一行，必要时重新激活并更新 meta / 情绪标签。
                    reactivated = str(row[1] or "active") != "active"
                    changed = False
                    if reactivated:
                        # 同一条事实被重新写回（例如取消后又重新安排）：旧行重新生效，
                        # 否则会一直以「已失效」的身份存在，召回永远看不到。
                        self._conn.execute(
                            "UPDATE memories SET status = 'active', superseded_by = 0, "
                            "superseded_ts = 0, superseded_reason = '', meta = ?, ts = ? WHERE id = ?",
                            (_json(m), self._now(), int(row[0])))
                        changed = True
                    elif m:
                        # 仍有效的旧行：把结构化 meta 更新为这次写入的值（日程 id 在重扫后会变，
                        # 不更新的话取消日程按 id 就找不到它，只能靠标题+时刻兜底）。
                        self._conn.execute("UPDATE memories SET meta = ? WHERE id = ?",
                                           (_json(m), int(row[0])))
                        changed = True
                    if emo is not None:
                        # 与 meta 里的 mood 保持一致：重复写入带了新情绪时，标签跟着更新。
                        self._conn.execute(
                            "UPDATE memories SET emo_v = ?, emo_a = ?, emo_tag = ? WHERE id = ?",
                            (emo_v, emo_a, emo_tag, int(row[0])))
                        changed = True
                    if changed:
                        self._conn.commit()
                    return int(row[0])
                cur = self._conn.execute(
                    "INSERT INTO memories(ts, kind, tag, text, meta, emo_v, emo_a, emo_tag) "
                    "VALUES(?,?,?,?,?,?,?,?)",
                    (self._now(), kind, tag, t, _json(m), emo_v, emo_a, emo_tag))
                mem_id = int(cur.lastrowid)
                if vec:
                    self._conn.execute(
                        "INSERT OR REPLACE INTO vectors(mem_id, vec, model, dim) VALUES(?,?,?,?)",
                        (mem_id, json.dumps(vec), self._embed_model, len(vec)))
                self._evict()
                self._conn.commit()
                return mem_id
            except sqlite3.IntegrityError:
                # 并发下撞上唯一索引：按重复处理，返回既有 id
                try:
                    self._conn.rollback()
                    row = self._conn.execute(
                        "SELECT id FROM memories WHERE tag = ? AND text = ? ORDER BY id ASC LIMIT 1",
                        (tag, t)).fetchone()
                except Exception:           # noqa: BLE001
                    return None
                return int(row[0]) if row is not None else None
            except Exception as e:          # noqa: BLE001 —— 写失败只打日志，不影响对局
                print("[Memory] 写入失败（已忽略，不影响对局）：%s" % e)
                try:
                    self._conn.rollback()
                except Exception:           # noqa: BLE001
                    pass
                return None

    def recent_by_kind(self, kind: str, limit: int = 20) -> list:
        """按 kind 取最近的有效记忆（含 meta）；知识查证 / 管理面使用。

        与 recall 不同，这里不做向量排序，只按时间倒序；返回字段含 ``meta``，
        供「她查过的资料」结构化注入。库不可用 / 脏 kind 返回 ``[]``。
        """
        k = max(1, min(int(limit or 20), 200))
        kd = str(kind or "").strip()
        if kd == "" or self._conn is None:
            return []
        try:
            with self._lock:
                rows = [dict(r) for r in self._conn.execute(
                    "SELECT id, ts, kind, tag, text, meta, emo_v, emo_a, emo_tag "
                    "FROM memories WHERE status = 'active' AND kind = ? "
                    "ORDER BY ts DESC, id DESC LIMIT ?", (kd, k))]
        except Exception as e:              # noqa: BLE001
            print("[Memory] 按 kind 读取失败（已忽略）：%s" % e)
            return []
        for row in rows:
            row["meta"] = _loads_meta(row.get("meta"))
        return rows

    # —— 关联挖掘（v4.7.0）：每轮追加词元素事务，定期用 FP-Growth 重挖结果 ——

    def observe_association_turn(self, tokens, now=None) -> int:
        """追加一轮聊天事务；到刷新点时重挖关联，返回本次写入的关联条数。

        不足两个元素不写（没有共现）；库不可用 / 失败返回 0，绝不影响聊天。
        """
        items = []
        for token in tokens or []:
            s = str(token or "").strip().lower()
            if s and s not in items:
                items.append(s)
        if self._conn is None or len(items) < 2:
            return 0
        t = float(now if now is not None else time.time())
        count = 0
        try:
            with self._lock:
                self._conn.execute(
                    "INSERT INTO memory_assoc_turns(ts, tokens) VALUES(?,?)",
                    (t, json.dumps(items, ensure_ascii=False)))
                self._conn.commit()
                row = self._conn.execute(
                    "SELECT COUNT(*), MAX(id) FROM memory_assoc_turns").fetchone()
                count = int(row[0] or 0)
                max_id = int(row[1] or 0)
                if max_id > ASSOC_MAX_TURNS:
                    self._conn.execute(
                        "DELETE FROM memory_assoc_turns WHERE id <= ?",
                        (max_id - ASSOC_MAX_TURNS,))
                    self._conn.commit()
        except Exception as e:              # noqa: BLE001
            print("[Memory] 关联事务写入失败（已忽略）：%s" % e)
            return 0
        if count <= 2 or count % ASSOC_REFRESH_EVERY == 0:
            return self.refresh_associations()
        return 0

    def refresh_associations(self, min_support=3, min_confidence=0.65,
                             limit=12) -> int:
        """用最近的事务重挖关联，结果 upsert 进 ``memory_assoc_patterns``；返回条数。"""
        if self._conn is None:
            return 0
        try:
            with self._lock:
                rows = self._conn.execute(
                    "SELECT tokens FROM memory_assoc_turns ORDER BY id DESC LIMIT 200"
                ).fetchall()
        except Exception as e:              # noqa: BLE001
            print("[Memory] 关联事务读取失败（已忽略）：%s" % e)
            return 0
        transactions = []
        for row in rows:
            try:
                items = json.loads(str(row[0] or "[]"))
            except (TypeError, ValueError):
                continue
            if isinstance(items, list):
                transactions.append([str(x) for x in items if str(x).strip()])
        try:
            got = association_mod.patterns(
                transactions, min_support=max(2, int(min_support)),
                min_confidence=max(0.0, min(1.0, float(min_confidence))),
                min_lift=1.05, max_len=3, limit=max(1, int(limit or 12)))
        except Exception as e:              # noqa: BLE001
            print("[Memory] 关联挖掘失败（已忽略）：%s" % e)
            return 0
        try:
            with self._lock:
                self._conn.execute("DELETE FROM memory_assoc_patterns")
                for row in got:
                    items = ",".join(str(x) for x in row.get("items") or [])
                    self._conn.execute(
                        "INSERT OR REPLACE INTO memory_assoc_patterns"
                        "(items, support, confidence, lift, updated_ts) VALUES(?,?,?,?,?)",
                        (items, int(row.get("support", 0)),
                         float(row.get("confidence", 0.0)),
                         float(row.get("lift", 0.0)), time.time()))
                self._conn.commit()
        except Exception as e:              # noqa: BLE001
            print("[Memory] 关联结果写入失败（已忽略）：%s" % e)
            return 0
        return len(got)

    def association_patterns(self, limit=12) -> list:
        """已保存的关联（按支持度 / 置信度），库不可用返回 ``[]``。"""
        if self._conn is None:
            return []
        try:
            with self._lock:
                rows = self._conn.execute(
                    "SELECT items, support, confidence, lift, updated_ts "
                    "FROM memory_assoc_patterns ORDER BY support DESC, confidence DESC LIMIT ?",
                    (max(1, min(int(limit or 12), 50)),)).fetchall()
        except Exception as e:              # noqa: BLE001
            print("[Memory] 关联结果读取失败（已忽略）：%s" % e)
            return []
        out = []
        for row in rows:
            out.append({
                "items": [x for x in str(row[0] or "").split(",") if x],
                "support": int(row[1] or 0),
                "confidence": float(row[2] or 0.0),
                "lift": float(row[3] or 0.0),
                "updated_ts": float(row[4] or 0.0),
            })
        return out

    def recall(self, query: str, k: int = 3, mood=None, min_score: float = 0.0) -> list:
        """召回最相关的 ``k`` 条记忆，按 score 降序；任何故障返回 ``[]``。

        返回 ``[{"id","ts","kind","tag","text","score","emo_v","emo_a","emo_tag","emo_affinity"}]``：
        有向量时 score 是余弦相似度，关键词命中固定 0.0。两级检索：向量先按余弦排序；**不足 ``k`` 条时**再
        用关键词从尚未命中的行里补齐——混合库里没向量的行（写入时 embedding 失败 / 旧库遗留）
        不会被有向量的行压掉。

        ``mood``（v4.3.0）：给出当前情绪时，排序分 = 语义分 + **二维情绪相似度 × 动态权重**
        （基线附近 0.25，情绪越偏离基线越靠近 0.40，上限 0.40）。语义仍是主项，情绪只做
        加性偏置；不给 mood 时排序与旧版逐字一致。被 supersede 的行不参与召回。

        ``min_score``（v4.3.1）：向量余弦低于它的行不进入结果（防止「每句话都翻出一条
        无关旧事」）；关键词命中仍可补齐，``0.0`` 保持旧行为（测试与旧调用方）。
        """
        q = str(query or "").strip()
        k = max(0, int(k or 0))
        if q == "" or k == 0:
            return []
        try:
            floor = max(0.0, min(1.0, float(min_score or 0.0)))
        except (TypeError, ValueError):
            floor = 0.0
        with self._lock:
            if self._conn is None:
                return []
            try:
                rows = [dict(r) for r in self._conn.execute(
                    "SELECT id, ts, kind, tag, text, meta, emo_v, emo_a, emo_tag FROM memories "
                    "WHERE status = 'active' ORDER BY ts DESC, id DESC")]
                for row in rows:
                    row["meta"] = _loads_meta(row.get("meta"))
                    charge = row["meta"].get("somatic_charge")
                    if charge is None:
                        charge = emo_sem.somatic_charge(row.get("emo_v"), row.get("emo_a"))
                    row["somatic_charge"] = float(charge or 0.0)
                if self._embed_model:
                    vecs = {int(r[0]): r[1] for r in self._conn.execute(
                        "SELECT mem_id, vec FROM vectors WHERE model = ?", (self._embed_model,))}
                else:
                    vecs = {int(r[0]): r[1] for r in self._conn.execute(
                        "SELECT mem_id, vec FROM vectors")}
            except Exception as e:          # noqa: BLE001
                print("[Memory] 读取失败（已忽略）：%s" % e)
                return []
        hits = []
        qv = self._embed(q, query=True)     # 网络 / 本地模型调用放锁外；查询可带指令前缀

        def rank_of(row, base):
            """把「语义分 ``base``」换成**最终排序分**，并带上情绪亲和度。

            两步：``blended_rank`` 做「语义 + 二维情绪相似度 × 动态权重」的加性偏置；
            ``retention_penalty`` 再给低巩固分的旧摘要扣一点（v4.4.0，只降权不删除）。
            """
            rank, aff = emo_sem.blended_rank(
                base, mood, row.get("emo_v"), row.get("emo_a"),
                somatic=row.get("somatic_charge"))
            # v4.4.0：低巩固分的旧摘要仍可召回，但比高显著记忆轻一点（不删除）。
            return rank + emo_sem.retention_penalty(row.get("meta")), aff

        def hit_of(row, base, aff):
            """对外只保留既有字段（API 契约不变）；meta / 电荷 / priority 只在内部排序用。"""
            return {
                "id": row.get("id"), "ts": row.get("ts"), "kind": row.get("kind"),
                "tag": row.get("tag"), "text": row.get("text"),
                "emo_v": row.get("emo_v"), "emo_a": row.get("emo_a"),
                "emo_tag": row.get("emo_tag"), "score": float(base),
                "emo_affinity": aff,
            }

        if qv:
            try:
                scored = []
                for row in rows:
                    raw = vecs.get(int(row["id"]))
                    if not raw:
                        continue
                    vec = json.loads(raw)
                    if len(vec) != len(qv):         # 换模型后维度不一致：不跨模型比较
                        continue
                    base = cosine(qv, vec)
                    if base < floor:                 # 语义无关：不占用召回名额
                        continue
                    rank, aff = rank_of(row, base)
                    scored.append((rank, row, base, aff))
                scored.sort(key=lambda x: (-x[0], -x[1]["id"]))
                hits = [hit_of(row, base, aff) for _rank, row, base, aff in scored[:k]]
            except Exception as e:          # noqa: BLE001 —— 检索绝不把异常抛回编排层
                print("[Memory] 向量检索失败（已忽略）：%s" % e)
                hits = []
        if len(hits) < k:                   # 没向量 / 命中不够 k 条：余量退关键词补齐
            seen = {int(h["id"]) for h in hits}
            terms = _keywords(q)
            term_set = set(terms)
            # 有 embedding 时关键词只作补齐：查询词多时至少命中两个不同词，
            # 防止「玩家 / 喜欢 / 最近」这类通用词或单个偶然词把无关记忆带进来。
            need = 2 if (callable(self._embed_fn) and floor > 0.0 and len(term_set) >= 3) else 1
            extra = []
            for row in rows:                # rows 已按时间倒序：关键词命中给最新的
                if int(row["id"]) in seen:  # 向量已命中的不重复计入
                    continue
                body = str(row["text"]).lower()
                matched = sum(1 for t in term_set if t in body)
                if matched >= need:
                    rank, aff = rank_of(row, 0.0)
                    extra.append((rank, hit_of(row, 0.0, aff)))
            if extra:
                if mood is not None:        # 有当前情绪：情绪相近的关键词命中先上
                    extra.sort(key=lambda x: (-x[0], -x[1]["id"]))
                hits.extend(row for _rank, row in extra)
        if mood is not None and len(hits) > 1:
            # 向量命中与关键词补齐放在一起重排（只在给了 mood 时；旧路径逐字不变）
            def _rank(h):
                """给已收敛的命中行重算排序键：分数降序、同分取 id 大的（新的在前）。"""
                r, _a = rank_of(h, h.get("score", 0.0))
                return (-r, -int(h.get("id", 0)))
            hits.sort(key=_rank)
        return hits[:k]

    def backfill_vectors(self, batch_size=16, limit=5000) -> int:
        """补齐当前 embedding 模型的向量（v4.3.1，参考 MaiBot 的向量一致性 / 回填）。

        - 只补 ``status='active'`` 且**当前模型还没有向量**的记忆；旧模型向量不覆盖、
          也不参与召回（由 ``model`` 指纹隔离）。
        - embedding 在锁外做，写回时再拿锁；任何失败返回已补条数，不抛异常。
        - 批量优先用 ``embed_fn.batch``（本地 llama.cpp 一次编码多条）；没有就逐条。
        """
        if self._conn is None or not callable(self._embed_fn):
            return 0
        batch = max(1, int(batch_size or 16))
        cap = max(1, int(limit or 5000))
        with self._lock:
            if self._conn is None:
                return 0
            try:
                rows = [dict(r) for r in self._conn.execute(
                    "SELECT m.id, m.text FROM memories m WHERE m.status = 'active' "
                    "AND NOT EXISTS (SELECT 1 FROM vectors v WHERE v.mem_id = m.id "
                    "AND v.model = ? AND v.dim > 0) ORDER BY m.id ASC LIMIT ?",
                    (self._embed_model, cap))]
            except Exception as e:              # noqa: BLE001
                print("[Memory] 回填读取失败（已忽略）：%s" % e)
                return 0
        done = 0
        for i in range(0, len(rows), batch):
            chunk = rows[i:i + batch]
            texts = [str(r["text"]) for r in chunk]
            vecs = None
            try:
                fn = getattr(self._embed_fn, "batch", None)
                if callable(fn):
                    try:
                        vecs = fn(texts, query=False)
                    except TypeError:
                        vecs = fn(texts)
            except Exception as e:              # noqa: BLE001
                print("[Memory] 批量 embedding 失败（改逐条）：%s" % e)
            if not isinstance(vecs, list) or len(vecs) != len(texts):
                vecs = [self._embed(t) for t in texts]
            with self._lock:
                if self._conn is None:
                    break
                try:
                    for row, vec in zip(chunk, vecs):
                        if not vec:
                            continue
                        arr = [float(x) for x in vec]
                        self._conn.execute(
                            "INSERT OR REPLACE INTO vectors(mem_id, vec, model, dim) VALUES(?,?,?,?)",
                            (int(row["id"]), json.dumps(arr), self._embed_model, len(arr)))
                        done += 1
                    self._conn.commit()
                except Exception as e:          # noqa: BLE001
                    print("[Memory] 回填写入失败（已忽略）：%s" % e)
                    try:
                        self._conn.rollback()
                    except Exception:           # noqa: BLE001
                        pass
                    break
        return done

    # —— supersede（v4.3.0）：旧事实失效，但不删除（保留审计与“当时知道什么”） ——

    def supersede(self, ids, by_id=0, reason="") -> int:
        """把指定记忆标记为失效；返回实际改动条数。已失效的行不会重复计数。"""
        sel = [int(i) for i in (ids or [])]
        if not sel:
            return 0
        with self._lock:
            if self._conn is None:
                return 0
            try:
                q = ",".join("?" * len(sel))
                cur = self._conn.execute(
                    "UPDATE memories SET status = 'superseded', superseded_by = ?, "
                    "superseded_ts = ?, superseded_reason = ? "
                    "WHERE id IN (%s) AND status = 'active'" % q,
                    [int(by_id or 0), self._now(), str(reason or "")[:80]] + sel)
                self._conn.commit()
                return int(cur.rowcount or 0)
            except Exception as e:          # noqa: BLE001
                print("[Memory] supersede 失败（已忽略）：%s" % e)
                try:
                    self._conn.rollback()
                except Exception:           # noqa: BLE001
                    pass
                return 0

    def _active_schedule_rows(self):
        """当前有效的 ``tag='schedule'`` 行（含解析后的 meta）；不可用时返回 ``[]``。"""
        rows = []
        try:
            for r in self._conn.execute(
                    "SELECT id, ts, text, meta FROM memories "
                    "WHERE tag = 'schedule' AND status = 'active' ORDER BY id ASC"):
                item = dict(r)
                item["meta"] = _loads_meta(item.get("meta"))
                rows.append(item)
        except Exception as e:              # noqa: BLE001
            print("[Memory] 日程记忆读取失败（已忽略）：%s" % e)
        return rows

    def supersede_schedule_item(self, item) -> int:
        """日程被取消时，把对应的旧记忆标记失效（v4.3.0，F）。

        两条判据，按可靠度从高到低：
        1. ``meta.schedule_id`` 相同（新写入的日程记忆）；
        2. 旧记忆没有 meta 时，退化为「标题 + 开始时刻」都出现在原文里（旧库兼容）。
        只动 ``tag='schedule'`` 且仍 active 的行；课程取消不走这条（上层已挡）。
        """
        it = item if isinstance(item, dict) else {}
        try:
            sid = int(it.get("id", 0) or 0)
        except (TypeError, ValueError):
            sid = 0
        title = str(it.get("title", "") or "").strip()
        clock = str(it.get("start_time", "") or "").strip()
        with self._lock:
            if self._conn is None:
                return 0
            try:
                rows = self._active_schedule_rows()
            except Exception:               # noqa: BLE001
                return 0
        ids = []
        for row in rows:
            meta = row.get("meta") or {}
            if sid > 0 and int(meta.get("schedule_id", 0) or 0) == sid:
                ids.append(int(row["id"]))
                continue
            text = str(row.get("text", ""))
            if title and title in text and (not clock or clock in text):
                ids.append(int(row["id"]))
        return self.supersede(ids, by_id=0, reason="schedule:cancelled")

    def supersede_schedule_conflicts(self, meta, keep_id=0) -> int:
        """同一天、同一标题的新日程写入后，让旧的同名条目失效（改时间 / 重排场景）。

        只在 ``tag='schedule'``、同一天、同标题时生效；不同日期的同名课程不受影响。
        新行本身由 ``keep_id`` 排除。
        """
        m = meta if isinstance(meta, dict) else {}
        title = str(m.get("title", "") or "").strip()
        day = emo_sem.day_key(m.get("start_ts"))
        if title == "" or day == "":
            return 0
        with self._lock:
            if self._conn is None:
                return 0
            rows = self._active_schedule_rows()
        ids = []
        for row in rows:
            if int(row.get("id", 0)) == int(keep_id or 0):
                continue
            old = row.get("meta") or {}
            if str(old.get("title", "") or "").strip() != title:
                continue
            if emo_sem.day_key(old.get("start_ts")) != day:
                continue
            ids.append(int(row["id"]))
        return self.supersede(ids, by_id=int(keep_id or 0), reason="schedule:updated")

    # —— 聊天流水（共享记忆的「最近发生了什么」；与可召回 memories 分开） ——

    def append_chat(self, user_text: str, reply_text: str, mode: str = "", mood=None) -> int | None:
        """追加一轮完整聊天（玩家+ Azure），返回行 id；失败返回 ``None``。

        这是**原文流水**：桌宠 / 围棋共用，用于启动时恢复“最近在聊什么”的连续性，
        同时给 memories 写一条可召回的摘要由 ``MemoryService`` 负责。
        """
        u = _clip(" ".join(str(user_text or "").split()), MAX_CHAT_USER_LEN)
        r = _clip(" ".join(str(reply_text or "").split()), MAX_CHAT_REPLY_LEN)
        if u == "" and r == "":
            return None
        m = str(mode or "")[:16]
        if self._conn is None:
            return None
        with self._lock:
            if self._conn is None:
                return None
            try:
                cur = self._conn.execute(
                    "INSERT INTO chat_history(ts, mode, user_text, reply_text, mood) VALUES(?,?,?,?,?)",
                    (self._now(), m, u, r, _json(mood if isinstance(mood, dict) else {})))
                row_id = int(cur.lastrowid)
                excess = self._count("chat_history") - int(CHAT_MAX_ROWS)
                if excess > 0:
                    rows = self._conn.execute(
                        "SELECT id FROM chat_history ORDER BY ts ASC, id ASC LIMIT ?",
                        (excess,)).fetchall()
                    ids = [int(x[0]) for x in rows]
                    if ids:
                        q = ",".join("?" * len(ids))
                        self._conn.execute("DELETE FROM chat_history WHERE id IN (%s)" % q, ids)
                self._conn.commit()
                return row_id
            except Exception as e:              # noqa: BLE001
                print("[Memory] 聊天流水写入失败（已忽略）：%s" % e)
                try:
                    self._conn.rollback()
                except Exception:               # noqa: BLE001
                    pass
                return None

    def recent_chats(self, limit: int = 50) -> list:
        """最近 ``limit`` 轮聊天（按时间正序返回，方便聊天面板直接渲染）。"""
        n = max(1, min(int(limit or 50), 200))
        with self._lock:
            if self._conn is None:
                return []
            try:
                rows = [dict(r) for r in self._conn.execute(
                    "SELECT id, ts, mode, user_text, reply_text, mood FROM chat_history "
                    "ORDER BY ts DESC, id DESC LIMIT ?", (n,))]
            except Exception as e:              # noqa: BLE001
                print("[Memory] 聊天流水读取失败（已忽略）：%s" % e)
                return []
        rows.reverse()
        for r in rows:
            try:
                m = json.loads(str(r.get("mood", "") or "{}"))
                r["mood"] = m if isinstance(m, dict) else {}
            except Exception:                   # noqa: BLE001
                r["mood"] = {}
        return rows

    # —— Episode：把一段连续聊天收束成可召回摘要（参考 MaiBot 的 episode 思路） ——

    def _write_episode_summary(self, src, summary, meta, mood, turns):
        """把收束的 episode 写成长期记忆：高巩固分提升为 ``episode_promoted``。"""
        if not str(summary or "").strip():
            return
        m = dict(meta) if isinstance(meta, dict) else {}
        score = _episode_salience(turns, m.get("peak_charge", 0.0))
        promoted = score >= EPISODE_PROMOTE_SCORE
        m["salience"] = round(score, 4)
        m["promoted"] = bool(promoted)
        m["source"] = str(src or "")
        text = str(summary or "")
        warm = str(m.get("warm", "") or "").strip()
        if warm:
            # v6.0.0：高好感时只在**摘要末尾**加一句温暖注脚，不改写任何原始对话。
            text = text + "\n" + warm
        self.write("最近聊天摘要（%s）：%s" % (src or "共享", text),
                   kind="episode_promoted" if promoted else "episode",
                   tag="episode:%s" % src, meta=m, mood=mood)

    def append_episode_turn(self, source: str, user_text: str, reply_text: str,
                            mood=None, warm: str = "") -> int | None:
        """把一轮聊天并进当前 episode；满 6 轮 / 超 620 字 / 空档 15 分钟就收束。

        收束时按 v4.4.0 的巩固分写一条可召回摘要：情绪峰值高 / 轮数多 → ``episode_promoted``；
        普通闲聊仍是 ``episode``，保留但召回时吃一个很小的保留惩罚。
        ``warm``（v6.0.0）：高好感时的一句温暖注脚，只在收束摘要末尾追加，**不改写原文**。
        """
        src = str(source or "")[:16]
        u = _clip(" ".join(str(user_text or "").split()), MAX_CHAT_USER_LEN)
        r = _clip(" ".join(str(reply_text or "").split()), MAX_CHAT_REPLY_LEN)
        if u == "" and r == "":
            return None
        piece = "玩家：%s；%s：%s" % (u[:90], self.assistant_name, r[:110])
        warm = " ".join(str(warm or "").split())[:80]
        now = self._now()
        closed: list = []
        new_id = None
        with self._lock:
            if self._conn is None:
                return None
            try:
                row = self._conn.execute(
                    "SELECT id, ts, turns, summary, mood, meta FROM episodes "
                    "WHERE source = ? AND ended_ts = 0 ORDER BY id DESC LIMIT 1", (src,)).fetchone()
                prev_meta = _loads_meta(row["meta"]) if row is not None else {}
                if row is not None:
                    summary = str(row["summary"] or "")
                    full = (now - float(row["ts"])) > EPISODE_GAP_SEC \
                        or int(row["turns"]) >= EPISODE_MAX_TURNS \
                        or len(summary) + len(piece) + 1 > EPISODE_MAX_CHARS \
                        or _valence_jump(row["mood"], mood)
                    if full:
                        self._conn.execute(
                            "UPDATE episodes SET ended_ts = ?, ts = ? WHERE id = ?",
                            (float(row["ts"]), now, int(row["id"])))
                        closed.append((src, summary, prev_meta, row["mood"], int(row["turns"])))
                        row = None
                        prev_meta = {}
                if row is None:
                    meta = _episode_meta({}, mood, 1)
                    if warm:
                        meta["warm"] = warm
                    cur = self._conn.execute(
                        "INSERT INTO episodes(ts, source, started_ts, ended_ts, turns, summary, mood, meta) "
                        "VALUES(?,?,?,0,1,?,?,?)",
                        (now, src, now, piece, _json(mood if isinstance(mood, dict) else {}),
                         _json(meta)))
                    new_id = int(cur.lastrowid)
                else:
                    turns2 = int(row["turns"]) + 1
                    summary2 = summary + ("\n" if summary else "") + piece
                    meta2 = _episode_meta(prev_meta, mood, turns2)
                    if warm:
                        meta2["warm"] = warm
                    self._conn.execute(
                        "UPDATE episodes SET ts = ?, turns = turns + 1, summary = ?, mood = ?, meta = ? "
                        "WHERE id = ?",
                        (now, summary2, _json(mood if isinstance(mood, dict) else {}),
                         _json(meta2), int(row["id"])))
                    new_id = int(row["id"])
                self._conn.commit()
            except Exception as e:          # noqa: BLE001
                print("[Memory] episode 写入失败（已忽略）：%s" % e)
                try:
                    self._conn.rollback()
                except Exception:           # noqa: BLE001
                    pass
                return None
        # 收束后的摘要写成可召回记忆（锁外 write，避免嵌套锁 / 慢 embedding）
        for src2, summary, meta2, mood2, turns2 in closed:
            self._write_episode_summary(src2, summary, meta2, mood2, turns2)
        return new_id

    def close_episode(self, source: str = "") -> None:
        """手动收束当前 episode（模式切换 / 退出前）；失败安全。"""
        src = str(source or "")[:16]
        closed: list = []
        with self._lock:
            if self._conn is None:
                return
            try:
                q = "SELECT id, ts, source, summary, mood, meta, turns FROM episodes WHERE ended_ts = 0"
                args = ()
                if src:
                    q += " AND source = ?"
                    args = (src,)
                rows = self._conn.execute(q + " ORDER BY id DESC LIMIT 8", args).fetchall()
                for row in rows:
                    self._conn.execute(
                        "UPDATE episodes SET ended_ts = ?, ts = ? WHERE id = ?",
                        (float(row["ts"]), self._now(), int(row["id"])))
                    if str(row["summary"] or "").strip():
                        closed.append((str(row["source"] or src or ""), str(row["summary"]),
                                       _loads_meta(row["meta"]), row["mood"], int(row["turns"])))
                self._conn.commit()
            except Exception as e:          # noqa: BLE001
                print("[Memory] episode 收束失败（已忽略）：%s" % e)
        for src2, summary, meta2, mood2, turns2 in closed:
            self._write_episode_summary(src2, summary, meta2, mood2, turns2)

    def recent_episodes(self, limit: int = 3) -> list:
        """最近收束 / 进行中的 episode 摘要（启动 continuity 用）。"""
        n = max(1, min(int(limit or 3), 20))
        with self._lock:
            if self._conn is None:
                return []
            try:
                return [dict(r) for r in self._conn.execute(
                    "SELECT id, ts, source, started_ts, ended_ts, turns, summary, mood "
                    "FROM episodes ORDER BY ts DESC, id DESC LIMIT ?", (n,))]
            except Exception as e:          # noqa: BLE001
                print("[Memory] episode 读取失败（已忽略）：%s" % e)
                return []

    def stats(self) -> dict:
        """库的体量：``{"rows","games","episodes","has_vectors","db"}``（库不可用时全 0）。"""
        rows = games = hasv = episodes = 0
        with self._lock:
            if self._conn is not None:
                try:
                    rows = self._count("memories")
                    games = self._count("games")
                    hasv = self._count("vectors")
                    episodes = self._count("episodes")
                except Exception as e:      # noqa: BLE001
                    print("[Memory] 统计失败（已忽略）：%s" % e)
        return {"rows": rows, "games": games, "episodes": episodes,
                "has_vectors": hasv, "db": self._db_path}

    def forget(self, ids: list | None = None, all: bool = False) -> int:
        """删记忆（含向量），返回删除条数；``ids`` 与 ``all`` 都没给时什么都不做。

        只清记忆，不动 ``games`` 归档——归档不可召回，不参与提示词注入。
        """
        with self._lock:
            if self._conn is None:
                return 0
            try:
                if all:
                    n = self._count("memories")
                    self._conn.execute("DELETE FROM memories")
                    self._conn.execute("DELETE FROM vectors")
                    self._conn.execute("DELETE FROM chat_history")
                    self._conn.execute("DELETE FROM episodes")
                elif ids:
                    sel = [int(i) for i in ids]
                    q = ",".join("?" * len(sel))
                    n = int(self._conn.execute(
                        "SELECT COUNT(*) FROM memories WHERE id IN (%s)" % q, sel).fetchone()[0])
                    self._conn.execute("DELETE FROM memories WHERE id IN (%s)" % q, sel)
                    self._conn.execute("DELETE FROM vectors WHERE mem_id IN (%s)" % q, sel)
                else:
                    return 0
                self._conn.commit()
                return n
            except Exception as e:          # noqa: BLE001
                print("[Memory] 删除失败（已忽略）：%s" % e)
                return 0

    def save_game(self, moves: list, result: str, summary: str, meta: dict | None = None) -> int | None:
        """落一条对局归档（棋谱 + 结果 + 总结），返回归档 id；失败返回 ``None``。

        只写 ``games`` 归档，**不**自动写 ``memories``：要让这盘的总结能被召回，
        由调用方（``memory_service.remember_game``）另外 ``write()`` 一条 ``kind="game"`` 的记忆。
        """
        with self._lock:
            if self._conn is None:
                return None
            try:
                cur = self._conn.execute(
                    "INSERT INTO games(ts, result, summary, moves, meta) VALUES(?,?,?,?,?)",
                    (self._now(), str(result or ""), str(summary or ""),
                     json.dumps(list(moves or []), ensure_ascii=False), _json(meta)))
                self._conn.commit()
                return int(cur.lastrowid)
            except Exception as e:          # noqa: BLE001
                print("[Memory] 对局归档失败（已忽略）：%s" % e)
                return None

    def close(self) -> None:
        """关闭连接；可重复调用（测试 tearDown 与进程退出都会走到）。"""
        with self._lock:
            conn, self._conn = self._conn, None
        if conn is not None:
            try:
                conn.close()
            except Exception:               # noqa: BLE001
                pass

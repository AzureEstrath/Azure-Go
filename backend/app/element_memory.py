"""情景记忆 + 记忆簇（v5.1.4，替换 v5.1.3 的「事件合并」做法）。

**为什么改**
v5.1.3 把 15 分钟内、主题相近的两轮对话直接合并成一条事件摘要——这会把「聊晚饭」和
「聊明天的课」揉成一段，越聊越像一锅粥，正是记忆混乱的来源。v5.1.4 改成两层：

1. **情景记忆（episode）**：一轮对话就是一条情景，摘要**写入后永不改写**；
   字段包含时间、参与者、主题关键词、情绪、重要性、细节元素。它回答「那天具体发生了什么」。
2. **记忆簇（cluster）**：只做**索引**，把相关但彼此独立的情景串在一起（例如「有机化学」
   下的一次作业、一次实验、一次吐槽）。簇有自己的标题 / 关键词 / 质心 / 成员数，
   **绝不改写成员摘要，也绝不把多条情景拼成一段话**。

检索时先按簇收窄，再回到**原始情景**逐条返回；对外标签也只从情景里挑，不拿簇摘要冒充记忆。

**算法参考（可落地的部分）**
- Generative Agents（2023）：recency × importance × relevance 的混合排序；
- Mem0（2025）：完全重复的回合 NOOP（``episodes.source_hash`` 唯一）；
- A-MEM（2025）：情景 → 簇的分层索引，成员保留原文；
- Graphiti / Zep（2025）：时间窗只用于理解「这次和上次是不是同一类事」，不用于改写原文；
- MemoryBank：情绪强度参与重要性，但负面长句不会因此被高估；
- 情绪矩阵轻度聚类：最近 120 条情景的 ``(v, a)`` 上跑标准 DBSCAN
  （``eps=0.10``、``min_samples=2``，允许噪声），只用于「情绪记忆链」，
  不参与话题簇、不改写任何情景原文。

**效率与稳定**
- 独立 SQLite（``elements.db``），WAL + NORMAL + busy_timeout；
- 每轮最多 6 个元素、1 次 embedding（情景摘要），不额外调用 LLM；
- 候选只扫最近 200 条情景 / 300 个簇；超上限按最旧淘汰；
- 任何异常只打日志并返回空串，旧 ``memory.db`` 召回完全不受影响。
"""
# 【跨文件】上游：memory_service.remember_chat / recall_for / _refresh_status_card
# 下游：status_card（recent_highlights 提供对外标签素材）


import hashlib
import json
import math
import os
import re
import sqlite3
import threading
import time

MAX_ELEMENTS_PER_TURN = 6
MAX_EPISODES = 2000
MAX_CLUSTERS = 400
MAX_ELEMENTS = 8000
CANDIDATE_EPISODES = 200
CANDIDATE_CLUSTERS = 300
RECALL_MIN_SCORE = 0.46
# 遗忘衰减（参考分享里的 重要性 × e^(-天数/30)）：前 7 天宽限，之后缓慢衰减；
# 低于 0.2 只标记 dormant（不物理删除），保留可追溯性。
GRACE_DAYS = 7.0
DECAY_DAYS = 30.0
DORMANT_BELOW = 0.20
# 轻量图谱：向量/关键词先取前 20，再沿情景-实体图最多走 4 步，最多 30 个事件节点。
VECTOR_TOP = 20
GRAPH_MAX_DEPTH = 4
ENTITY_GRAPH_MAX = 30
# 图谱游走时不展开「枢纽实体」：出现在太多情景里的词（如自己的名字）会把整张图连成一片。
# 门槛 = max(GRAPH_HUB_MIN, 情景总数 × GRAPH_HUB_SHARE)，超过就不当桥。
GRAPH_HUB_MIN = 10
GRAPH_HUB_SHARE = 0.25
# 检索打分：0.65 相关 + 0.20 新鲜 + 0.15 重要（与分享公式一致）。
# 情绪不单独占权重，而是并入「相关」：rel = 0.90 语义/关键词 + 0.10 情绪一致。
SCORE_REL = 0.65
SCORE_FRESH = 0.20
SCORE_IMPORTANCE = 0.15
REL_MOOD_SHARE = 0.10
# 注入预算：最多 5 条事件记忆，带相对时间，总字数不超过 520。
INJECT_LIMIT = 5
INJECT_MAX_CHARS = 520
# 情绪聚类是**轻度**的：只在最近 120 条情景的 (v, a) 二维矩阵上跑 DBSCAN，
# eps 很小、允许噪声，不强行把所有记忆分完。每 4 条重算一次，成本可忽略。
EMOTION_EPS = 0.10
EMOTION_MIN_SAMPLES = 2
EMOTION_WINDOW = 120
EMOTION_RECLUSTER_EVERY = 4
# 没有进入任何情绪簇时的轻量近邻链接（最多 3 条）；阈值跟 DBSCAN 的 eps 对齐。
EMOTION_LINK_MAX_DIST = 0.10
EMOTION_LINK_MAX_PER_EP = 3
# 簇的门槛刻意保守：宁可多建一个簇，也不把两件不同的事硬塞进同一簇。
CLUSTER_EMB_MIN = 0.80
CLUSTER_EMB_WITH_KEYWORDS = 0.65
CLUSTER_SHARED_KEYWORDS = 2
CLUSTER_KW_OVERLAP_MIN = 0.25

_STOP_GRAMS = {
    "我们", "你们", "他们", "这个", "那个", "什么", "怎么", "就是", "还是", "可以",
    "现在", "今天", "明天", "昨天", "最近", "时候", "事情", "东西", "有点", "已经",
    "然后", "因为", "所以", "但是", "如果", "觉得", "知道", "一个", "一下", "自己",
    "这里", "那里", "真的", "其实", "应该", "可能", "没有", "不是", "这样", "那样",
}
_PLAN_RE = re.compile(r"(要|打算|准备|计划|约|提醒|记得|别忘|下周|明天|后天|周[一二三四五六日天])")
_PREF_RE = re.compile(r"(喜欢|讨厌|不喜欢|最爱|偏好|想吃|想玩|想看|想听|爱看|爱吃)")
_FEEL_RE = re.compile(r"(开心|高兴|难过|低落|累|烦|担心|期待|紧张|舒服|无聊|委屈|生气|兴奋)")
_INTEREST_RE = re.compile(r"(发现|有趣|好玩|第一次|原来|好奇|惊喜|学到|想通|好看|好听|好吃|得意)")
_POSITIVE_RE = re.compile(r"(开心|高兴|喜欢|惊喜|有趣|好玩|顺利|舒服|得意|期待|好吃|好看|好听)")
_NEGATIVE_RE = re.compile(r"(难过|低落|累|烦|担心|紧张|委屈|生气|失败|糟糕|无聊)")
# 重要性分档（参考分享）：0.85+ 承诺 / 关键转折，0.6+ 偏好 / 计划 / 强情绪，0.4+ 日常。
_COMMIT_RE = re.compile(r"(答应|承诺|一定|必须|截止|deadline|ddl|面试|考试|报名|签约|"
                        r"交报告|交作业|搬家|手术|复查|重要)")
_STRONG_FEEL_RE = re.compile(r"(特别|非常|超级|太|崩溃|撑不住|激动|害怕|失望|孤独)")
_CLAUSE_RE = re.compile(r"[^。！？!?；;\n]+")
# 轻量图谱实体：固定词表 + 书名号 + 助手名 + 英文专名。
# 不追求通用 NER，只抽能稳定复用的实体；泛化概念交给话题簇。
_ENTITY_WORDS = (
    "图书馆", "书店", "咖啡店", "小店", "医院", "学校", "公司", "公园", "教室",
    "实验室", "食堂", "宿舍", "超市", "车站", "机场", "组会", "考试", "面试",
    "电影", "火锅", "作业", "实验报告", "有机化学", "高等数学", "围棋",
)
_ENTITY_RE = re.compile("|".join(re.escape(w) for w in _ENTITY_WORDS))
_TITLE_RE = re.compile(r"《([^》]{1,20})》")
_EN_NAME_RE = re.compile(r"\b[A-Z][A-Za-z0-9_.-]{2,}\b")


def _entities_from_text(text):
    """从情景摘要里抽轻量实体：``[(name, kind), ...]``，最多 8 个。"""
    s = clean_text(text)
    out = []
    for word in _ENTITY_WORDS:
        if word in s:
            out.append((word, "entity"))
    for title in _TITLE_RE.findall(s):
        out.append((title.strip(), "title"))
    for name in ("Azure", "Bordeaux", "Snowink"):
        if name.lower() in s.lower():
            out.append((name, "person"))
    for name in _EN_NAME_RE.findall(s):
        if name not in ("Azure", "Bordeaux", "Snowink"):
            out.append((name, "entity"))
    seen = set()
    rows = []
    for name, kind in out:
        key = name.lower()
        if key in seen:
            continue
        seen.add(key)
        rows.append((name, kind))
    return rows[:8]


def _now(ts=None) -> float:
    try:
        return float(ts) if ts is not None else time.time()
    except (TypeError, ValueError):
        return time.time()


def clean_text(text) -> str:
    """去语气/动作标记、压成一行；空文本返回空串。"""
    s = str(text or "")
    s = re.sub(r"\[\[?tone\s*[:：]\s*[a-zA-Z]+\]\]?", "", s)
    s = re.sub(r"\[\[[^\[\]]*\]\]", "", s)
    s = re.sub(r"\{[^{}\"\n]{1,16}\}", "", s)
    s = re.sub(r"<tool_call>.*?</tool_call>", "", s, flags=re.S)
    return " ".join(s.split()).strip()


def keywords(text, limit=24):
    """中文二元组 + 英文词的轻量关键词集；不依赖分词器。"""
    s = clean_text(text).lower()
    out = set()
    for run in re.findall(r"[\u4e00-\u9fff]+", s):
        for i in range(len(run) - 1):
            g = run[i:i + 2]
            if g not in _STOP_GRAMS:
                out.add(g)
    for w in re.findall(r"[a-z]{3,}", s):
        out.add(w)
    return list(out)[:limit]


def _jaccard(a, b) -> float:
    sa, sb = set(a or []), set(b or [])
    if not sa or not sb:
        return 0.0
    return len(sa & sb) / float(len(sa | sb))


def _overlap(a, b) -> float:
    sa, sb = set(a or []), set(b or [])
    if not sa or not sb:
        return 0.0
    return len(sa & sb) / float(min(len(sa), len(sb)))


def _cosine(a, b) -> float:
    if not a or not b or len(a) != len(b):
        return 0.0
    dot = sum(float(x) * float(y) for x, y in zip(a, b))
    na = math.sqrt(sum(float(x) * float(x) for x in a))
    nb = math.sqrt(sum(float(y) * float(y) for y in b))
    if na <= 0.0 or nb <= 0.0:
        return 0.0
    return max(0.0, min(1.0, dot / (na * nb)))


def _clauses(text):
    """按中文标点切句，只要 6~80 字的实质短句。"""
    out = []
    for m in _CLAUSE_RE.finditer(clean_text(text)):
        s = m.group(0).strip(" ，,：:、")
        if 6 <= len(s) <= 80:
            out.append(s)
    return out


def classify_clause(text: str) -> str:
    """短句 → preference / plan / feeling / fact。"""
    if _PREF_RE.search(text):
        return "preference"
    if _PLAN_RE.search(text):
        return "plan"
    if _FEEL_RE.search(text):
        return "feeling"
    return "fact"


def _importance(text, kind, mood=None) -> float:
    """重要性分档：日常 0.4 / 偏好·计划 0.6 / 承诺·关键转折 0.85+。"""
    score = 0.40
    if kind in ("preference", "plan"):
        score = 0.60
    elif kind == "feeling":
        score = 0.55
    if _COMMIT_RE.search(text):
        score = max(score, 0.85)
    elif kind == "feeling" and _STRONG_FEEL_RE.search(text):
        score = max(score, 0.62)
    if _INTEREST_RE.search(text):
        score += 0.05
    try:
        a = float((mood or {}).get("a", 0.5))
    except (TypeError, ValueError):
        a = 0.5
    score += 0.05 * max(0.0, min(1.0, a))
    return round(max(0.2, min(1.0, score)), 3)


def relative_time(ts, now=None) -> str:
    """时间戳 → 相对时间：今天 / 昨天 / 21天前 / 3个月前 / 2年前。"""
    try:
        moment = float(now) if now is not None else time.time()
        days = int(max(0.0, (moment - float(ts)) / 86400.0))
    except (TypeError, ValueError):
        return "某天"
    if days <= 0:
        return "今天"
    if days == 1:
        return "昨天"
    if days < 30:
        return "%d天前" % days
    if days < 365:
        return "%d个月前" % max(1, days // 30)
    return "%d年前" % max(1, days // 365)


def _freshness(ts, now) -> float:
    """新鲜度：前 7 天 1.0，之后按 e^(-(天数-7)/30) 衰减（分享里的遗忘曲线）。"""
    try:
        days = max(0.0, (float(now) - float(ts)) / 86400.0)
    except (TypeError, ValueError):
        return 1.0
    if days <= GRACE_DAYS:
        return 1.0
    return math.exp(-(days - GRACE_DAYS) / DECAY_DAYS)


def _dbscan_2d(points, eps, min_samples):
    """标准 DBSCAN（二维，欧氏距离）；返回 ``{id: label}``，-1 为噪声。

    ``points`` 是 ``[(id, v, a), ...]``。用纯 Python 实现，避免为一个 120 点的小矩阵
    引入 sklearn；复杂度 O(n²)，n<=120 足够快。
    """
    if not points:
        return {}
    coords = {pid: (v, a) for pid, v, a in points}
    ids = list(coords.keys())

    def neighbors(pid):
        pv, pa = coords[pid]
        out = []
        for q in ids:
            qv, qa = coords[q]
            if math.hypot(pv - qv, pa - qa) <= eps:
                out.append(q)
        return out

    labels = {pid: None for pid in ids}       # None=未访问，-1=噪声，>0=簇
    cluster = 0
    for pid in ids:
        if labels[pid] is not None:
            continue
        neigh = neighbors(pid)
        if len(neigh) < min_samples:
            labels[pid] = -1
            continue
        cluster += 1
        labels[pid] = cluster
        seeds = [q for q in neigh if q != pid]
        i = 0
        while i < len(seeds):
            q = seeds[i]
            i += 1
            if labels[q] == -1:
                labels[q] = cluster
            if labels[q] is not None:
                continue
            labels[q] = cluster
            qn = neighbors(q)
            if len(qn) >= min_samples:
                for x in qn:
                    if x not in seeds:
                        seeds.append(x)
    return {pid: int(lbl if lbl is not None else -1) for pid, lbl in labels.items()}


def extract_elements(user_text, reply_text="", mood=None, assistant_name="助手"):
    """一轮对话 → 元素列表（最多 6 条，玩家优先）。纯函数、零 IO。"""
    mood = mood if isinstance(mood, dict) else {}
    try:
        base_v = max(0.0, min(1.0, float(mood.get("v", 0.5))))
    except (TypeError, ValueError):
        base_v = 0.5
    rows = []
    for role, text in (("玩家", user_text), (assistant_name or "助手", reply_text)):
        for clause in _clauses(text)[:4]:
            kind = classify_clause(clause)
            emotion = ""
            m = _FEEL_RE.search(clause) or _PREF_RE.search(clause)
            if m:
                emotion = m.group(1)
            valence = base_v
            if _POSITIVE_RE.search(clause):
                valence = max(valence, 0.68)
            elif _NEGATIVE_RE.search(clause):
                valence = min(valence, 0.32)
            try:
                arousal = max(0.0, min(1.0, float(mood.get("a", 0.5))))
            except (TypeError, ValueError):
                arousal = 0.5
            if re.search(r"(兴奋|生气|惊喜|紧张|激动)", clause):
                arousal = max(arousal, 0.72)
            elif re.search(r"(累|无聊|低落|疲惫)", clause):
                arousal = min(arousal, 0.32)
            rows.append({
                "text": clause,
                "kind": kind,
                "subject": role,
                "emotion": emotion,
                "valence": round(valence, 3),
                "arousal": round(arousal, 3),
                "importance": _importance(clause, kind, mood),
                "keywords": keywords(clause, 16),
            })
            if len(rows) >= MAX_ELEMENTS_PER_TURN:
                return rows
    return rows


class ElementMemory:
    """情景记忆 / 记忆簇存储与检索；失败开放。"""

    def __init__(self, db_path: str, embed_fn=None, assistant_name="助手",
                 enabled=True, now_fn=None):
        self.path = str(db_path or "")
        self._embed_fn = embed_fn
        self.assistant_name = str(assistant_name or "助手")
        self._now = now_fn if callable(now_fn) else time.time
        self._lock = threading.Lock()
        self._db = None
        self.available = False
        if not enabled or self.path == "":
            return
        try:
            d = os.path.dirname(os.path.abspath(self.path))
            if d and not os.path.isdir(d):
                os.makedirs(d, exist_ok=True)
            self._db = sqlite3.connect(self.path, timeout=3.0, check_same_thread=False)
            self._db.row_factory = sqlite3.Row
            self._db.execute("PRAGMA journal_mode=WAL")
            self._db.execute("PRAGMA synchronous=NORMAL")
            self._db.execute("PRAGMA busy_timeout=3000")
            for stmt in _SCHEMA:
                self._db.execute(stmt)
            # 旧库补列：CREATE IF NOT EXISTS 不会给已存在的表加列。
            cols = {str(r[1]) for r in self._db.execute("PRAGMA table_info(episodes)")}
            if "emo_cluster" not in cols:
                self._db.execute(
                    "ALTER TABLE episodes ADD COLUMN emo_cluster INTEGER NOT NULL DEFAULT -1")
            ecols = {str(r[1]) for r in self._db.execute("PRAGMA table_info(episode_elements)")}
            if "arousal" not in ecols:
                self._db.execute(
                    "ALTER TABLE episode_elements ADD COLUMN arousal REAL NOT NULL DEFAULT 0.5")
            self._db.commit()
            self.available = True
            # 旧情景补实体边：v5.1.7 之前写入的情景没有 episode_entities，图谱游走无从展开。
            with self._lock:
                self._backfill_entities_locked()
        except Exception as e:                  # noqa: BLE001 —— 失败时整层关闭，旧记忆照常
            print("[Episodes] 初始化失败（降级为不启用）：%s" % e)
            try:
                if self._db is not None:
                    self._db.close()
            except Exception:                   # noqa: BLE001
                pass
            self._db = None
            self.available = False

    # —— 写入 ——

    def _embed(self, text, query=False):
        if not callable(self._embed_fn):
            return []
        try:
            try:
                vec = self._embed_fn(text, query=query)
            except TypeError:
                vec = self._embed_fn(text)
            return [float(x) for x in vec] if vec else []
        except Exception:                       # noqa: BLE001 —— 检索降级为关键词
            return []

    def _hash(self, *parts) -> str:
        raw = "\x1f".join(str(p or "") for p in parts)
        return hashlib.sha1(raw.encode("utf-8")).hexdigest()[:20]

    def remember_turn(self, user_text, reply_text="", mood=None, ts=None,
                      force=False, importance=0.7, min_importance=None) -> int:
        """写入一条**不可改写**的情景；重复回合 NOOP。返回 episode id（0 = 未写入）。

        ``force=True`` 时即使规则抽不出元素也写一条「事件」元素（桌游对局记录等
        结构化事件用），``importance`` 只在这条兜底元素上生效；
        ``min_importance`` 用来给已抽取出元素的情景抬一个下限（对局结果等）。
        """
        if not self.available or self._db is None:
            return 0
        u = clean_text(user_text)
        r = clean_text(reply_text)
        if u == "" and r == "":
            return 0
        moment = _now(ts)
        mood = mood if isinstance(mood, dict) else {}
        source_hash = self._hash(u, r)
        try:
            with self._lock:
                if self._db.execute(
                        "SELECT 1 FROM episodes WHERE source_hash = ? LIMIT 1",
                        (source_hash,)).fetchone() is not None:
                    return 0
                summary = self._summary(u, r)
                try:
                    v = max(0.0, min(1.0, float(mood.get("v", 0.5))))
                    a = max(0.0, min(1.0, float(mood.get("a", 0.5))))
                except (TypeError, ValueError):
                    v = a = 0.5
                elements = extract_elements(u, r, mood, self.assistant_name)
                if not elements:
                    if not force:
                        return 0
                    try:
                        force_imp = max(0.4, min(1.0, float(importance)))
                    except (TypeError, ValueError):
                        force_imp = 0.7
                    elements = [{
                        "text": summary[:120], "kind": "event", "subject": "玩家",
                        "emotion": "", "valence": v, "arousal": a,
                        "importance": force_imp, "keywords": keywords(summary, 16),
                    }]
                kw = keywords(summary, 30)
                emb = self._embed(summary)
                # 情景情绪矩阵 = 元素自带情绪 70% + 对话心情 30%：
                # 用户明确说出的「难过 / 开心」是主信号，助理的全局心情只做底色；
                # 否则情绪惯性会把相反情绪的记忆抹平成同一团。
                try:
                    elem_v = sum(float(it.get("valence", v)) for it in elements) / len(elements)
                    v = round(0.7 * elem_v + 0.3 * v, 3)
                except (TypeError, ValueError, ZeroDivisionError):
                    pass
                importance = max(it["importance"] for it in elements)
                if min_importance is not None:
                    try:
                        importance = max(importance, float(min_importance))
                    except (TypeError, ValueError):
                        pass
                cur = self._db.execute(
                    "INSERT INTO episodes (ts, title, summary, keywords, participants,"
                    " valence, arousal, importance, embedding, model, source_hash,"
                    " element_count, last_access_ts, access_count)"
                    " VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,0)",
                    (moment, self._title(summary), summary,
                     json.dumps(kw, ensure_ascii=False), "玩家,%s" % self.assistant_name,
                     v, a, importance, json.dumps(emb),
                     str(getattr(self._embed_fn, "model_id", "") or ""),
                     source_hash, len(elements), moment))
                episode_id = int(cur.lastrowid or 0)
                if not episode_id:
                    return 0
                for it in elements:
                    self._db.execute(
                        "INSERT INTO episode_elements (episode_id, ts, kind, subject, text,"
                        " keywords, importance, emotion, valence, arousal, last_access_ts)"
                        " VALUES (?,?,?,?,?,?,?,?,?,?,?)",
                        (episode_id, moment, it["kind"], it["subject"], it["text"],
                         json.dumps(it["keywords"], ensure_ascii=False), it["importance"],
                         it["emotion"], it["valence"], it.get("arousal", 0.5), moment))
                self._link_entities_locked(episode_id, summary, moment)
                self._attach_cluster(episode_id, summary, kw, emb, v, a, importance, moment)
                self._link_emotion_locked(episode_id, v, a, moment)
                self._recluster_emotions_locked(moment)
                self._db.commit()
                self._evict_locked()
                return episode_id
        except Exception as e:                  # noqa: BLE001 —— 情景层失败绝不影响聊天
            print("[Episodes] 写入失败（已忽略）：%s" % e)
            try:
                self._db.rollback()
            except Exception:                   # noqa: BLE001
                pass
            return 0

    def _summary(self, u, r) -> str:
        left = (_clauses(u)[:1] or [u[:40]])[0]
        right = (_clauses(r)[:1] or [r[:40]])[0]
        return ("%s；%s：%s" % (left, self.assistant_name, right)).strip("；: ")[:160]

    def _title(self, summary) -> str:
        left = str(summary or "").split("；", 1)[0]
        left = re.sub(r"^\s*(玩家|用户)\s*[:：]\s*", "", left).strip()
        return (left or "一次对话")[:20]

    def _attach_cluster(self, episode_id, summary, kw, emb, v, a, importance, moment):
        """把情景挂到**已存在**的相似簇；没有就新建。只建索引，不改成员摘要。"""
        best_id, best_score = 0, 0.0
        rows = self._db.execute(
            "SELECT * FROM clusters WHERE status='active' ORDER BY updated_ts DESC LIMIT ?",
            (CANDIDATE_CLUSTERS,)).fetchall()
        for row in rows:
            score = 0.0
            try:
                cemb = json.loads(row["centroid"] or "[]")
                ckw = json.loads(row["keywords"] or "[]")
            except (TypeError, ValueError, json.JSONDecodeError):
                continue
            if emb and cemb:
                sim = _cosine(emb, cemb)
                shared = len(set(kw) & set(ckw))
                if sim >= CLUSTER_EMB_MIN or (
                        sim >= CLUSTER_EMB_WITH_KEYWORDS and shared >= CLUSTER_SHARED_KEYWORDS):
                    score = sim
            else:
                shared = len(set(kw) & set(ckw))
                ov = _overlap(kw, ckw)
                if shared >= CLUSTER_SHARED_KEYWORDS and ov >= CLUSTER_KW_OVERLAP_MIN:
                    score = 0.5 + 0.5 * ov
            if score > best_score:
                best_id, best_score = int(row["id"]), score
        if best_id:
            row = self._db.execute("SELECT * FROM clusters WHERE id = ?", (best_id,)).fetchone()
            try:
                count = int(row["episode_count"] or 0)
                old_cent = json.loads(row["centroid"] or "[]")
                old_kw = json.loads(row["keywords"] or "[]")
                old_imp = float(row["importance"] or 0.5)
                old_v = float(row["valence"] or 0.5)
            except (TypeError, ValueError, json.JSONDecodeError):
                count, old_cent, old_kw, old_imp, old_v = 0, [], [], 0.5, 0.5
            if emb and old_cent and len(emb) == len(old_cent):
                merged_cent = [round((old_cent[i] * count + emb[i]) / (count + 1), 6)
                               for i in range(len(emb))]
            else:
                merged_cent = old_cent or emb
            merged_kw = list(dict.fromkeys(list(old_kw) + list(kw)))[:40]
            self._db.execute(
                "UPDATE clusters SET keywords=?, centroid=?, importance=?, valence=?,"
                " episode_count=episode_count+1, updated_ts=? WHERE id=?",
                (json.dumps(merged_kw, ensure_ascii=False), json.dumps(merged_cent),
                 max(old_imp, importance), round((old_v + v) / 2.0, 3), moment, best_id))
        else:
            cur = self._db.execute(
                "INSERT INTO clusters (title, keywords, centroid, valence, importance,"
                " episode_count, created_ts, updated_ts) VALUES (?,?,?,?,?,1,?,?)",
                (self._title(summary), json.dumps(kw, ensure_ascii=False),
                 json.dumps(emb), v, importance, moment, moment))
            best_id = int(cur.lastrowid or 0)
        if best_id:
            self._db.execute(
                "INSERT OR REPLACE INTO cluster_members (cluster_id, episode_id, weight, ts)"
                " VALUES (?,?,?,?)", (best_id, episode_id, 1.0, moment))

    def _link_entities_locked(self, episode_id, summary, moment):
        """把情景挂到轻量实体节点上（图谱的边：episode → entity）。"""
        for name, kind in _entities_from_text(summary):
            row = self._db.execute("SELECT id FROM entities WHERE name = ?", (name,)).fetchone()
            if row is None:
                cur = self._db.execute(
                    "INSERT INTO entities (name, kind, mention_count, last_ts)"
                    " VALUES (?,?,1,?)", (name, kind, moment))
                entity_id = int(cur.lastrowid or 0)
            else:
                entity_id = int(row["id"] or 0)
                self._db.execute(
                    "UPDATE entities SET mention_count=mention_count+1, last_ts=? WHERE id=?",
                    (moment, entity_id))
            if entity_id > 0:
                self._db.execute(
                    "INSERT OR REPLACE INTO episode_entities (episode_id, entity_id, weight, ts)"
                    " VALUES (?,?,?,?)", (episode_id, entity_id, 1.0, moment))

    def _backfill_entities_locked(self, limit=500):
        """给没有实体边的旧情景补边（最多 ``limit`` 条）；失败只打日志，不影响记忆层。"""
        try:
            rows = self._db.execute(
                "SELECT ep.id, ep.summary, ep.ts FROM episodes ep"
                " LEFT JOIN episode_entities ee ON ee.episode_id = ep.id"
                " WHERE ee.episode_id IS NULL AND ep.status='active'"
                " ORDER BY ep.ts DESC LIMIT ?", (max(1, int(limit)),)).fetchall()
            for row in rows:
                eid = int(row["id"] or 0)
                if eid <= 0:
                    continue
                try:
                    moment = float(row["ts"] or 0.0) or self._now()
                except (TypeError, ValueError):
                    moment = self._now()
                self._link_entities_locked(eid, str(row["summary"] or ""), moment)
            if rows:
                self._db.commit()
        except Exception as e:                  # noqa: BLE001 —— 补边失败只影响图谱召回
            print("[Episodes] 实体边回填失败（已忽略）：%s" % e)

    def _graph_walk(self, seed_ids, exclude_ids):
        """情景-实体图 BFS：最多 4 步、最多 30 个事件节点（只返回情景，不返回实体）。"""
        if not seed_ids:
            return []
        visited = {int(x) for x in (exclude_ids or []) if int(x or 0) > 0}
        frontier = [int(x) for x in seed_ids if int(x or 0) > 0]
        visited.update(frontier)
        out = []
        try:
            total = int(self._db.execute(
                "SELECT COUNT(*) FROM episodes WHERE status='active'").fetchone()[0] or 0)
            hub_cap = max(GRAPH_HUB_MIN, int(total * GRAPH_HUB_SHARE))
            for _depth in range(GRAPH_MAX_DEPTH):
                if not frontier or len(out) >= ENTITY_GRAPH_MAX:
                    break
                fq = ",".join("?" * len(frontier))
                ent_rows = self._db.execute(
                    "SELECT DISTINCT ee.entity_id FROM episode_entities ee"
                    " JOIN entities e ON e.id = ee.entity_id"
                    " WHERE ee.episode_id IN (%s) AND e.mention_count >= 2"
                    " AND e.mention_count <= ? AND e.kind != 'person'" % fq,
                    tuple(frontier) + (hub_cap,)).fetchall()
                ent_ids = [int(r["entity_id"] or 0) for r in ent_rows
                           if int(r["entity_id"] or 0) > 0]
                if not ent_ids:
                    break
                eq = ",".join("?" * len(ent_ids))
                ex = list(visited)
                ex_q = ""
                if ex:
                    ex_q = " AND ep.id NOT IN (%s)" % ",".join("?" * len(ex))
                remain = max(1, ENTITY_GRAPH_MAX - len(out))
                rows = self._db.execute(
                    "SELECT DISTINCT ep.id FROM episode_entities ee"
                    " JOIN episodes ep ON ep.id = ee.episode_id"
                    " WHERE ee.entity_id IN (%s) AND ep.status='active'%s"
                    " ORDER BY ep.ts DESC LIMIT ?" % (eq, ex_q),
                    tuple(ent_ids) + tuple(ex) + (remain,)).fetchall()
                frontier = []
                for r in rows:
                    eid = int(r["id"] or 0)
                    if eid <= 0 or eid in visited:
                        continue
                    visited.add(eid)
                    out.append(eid)
                    frontier.append(eid)
                    if len(out) >= ENTITY_GRAPH_MAX:
                        break
            return out
        except Exception as e:                  # noqa: BLE001 —— 图谱失败只是少召回
            print("[Episodes] 实体图游走失败（已忽略）：%s" % e)
            return []

    def _recluster_emotions_locked(self, moment):
        """在最近情景的 (v, a) 上跑一次轻量 DBSCAN；允许噪声，不强行分完。"""
        n = int(self._db.execute("SELECT COUNT(*) FROM episodes").fetchone()[0])
        if n < 2:
            return
        # 前 8 条每轮都重算（数据少、很快）；之后每 8 条一次。
        if n > 8 and n % EMOTION_RECLUSTER_EVERY != 0:
            return
        rows = self._db.execute(
            "SELECT id, valence, arousal FROM episodes WHERE status='active'"
            " ORDER BY ts DESC LIMIT ?", (EMOTION_WINDOW,)).fetchall()
        points = []
        for row in rows:
            try:
                points.append((int(row["id"]),
                               max(0.0, min(1.0, float(row["valence"] or 0.5))),
                               max(0.0, min(1.0, float(row["arousal"] or 0.5)))))
            except (TypeError, ValueError):
                continue
        if not points:
            return
        labels = _dbscan_2d(points, EMOTION_EPS, EMOTION_MIN_SAMPLES)
        members = {}
        for pid, v, a in points:
            label = int(labels.get(pid, -1))
            if label > 0:
                members.setdefault(label, []).append((pid, v, a))
        self._db.execute("DELETE FROM emotion_clusters")
        for label, pts in members.items():
            mv = sum(p[1] for p in pts) / len(pts)
            ma = sum(p[2] for p in pts) / len(pts)
            self._db.execute(
                "INSERT INTO emotion_clusters (id, valence, arousal, episode_count, updated_ts)"
                " VALUES (?,?,?,?,?)",
                (int(label), round(mv, 3), round(ma, 3), len(pts), moment))
        for pid, label in labels.items():
            self._db.execute("UPDATE episodes SET emo_cluster=? WHERE id=?",
                             (int(label), int(pid)))

    def _link_emotion_locked(self, episode_id, v, a, moment):
        """按情绪矩阵做**轻度**链接：只连最近、情绪距离很近的几条，不硬聚类。"""
        rows = self._db.execute(
            "SELECT id, valence, arousal FROM episodes WHERE id != ?"
            " ORDER BY ts DESC LIMIT 30", (episode_id,)).fetchall()
        cands = []
        for row in rows:
            try:
                d = (abs(v - float(row["valence"] or 0.5))
                     + abs(a - float(row["arousal"] or 0.5))) / 2.0
            except (TypeError, ValueError):
                continue
            if d <= EMOTION_LINK_MAX_DIST:
                cands.append((d, int(row["id"])))
        cands.sort()
        for d, other in cands[:EMOTION_LINK_MAX_PER_EP]:
            weight = round(max(0.0, 1.0 - d), 3)
            self._db.execute(
                "INSERT OR REPLACE INTO emotion_links (src_id, dst_id, weight, ts)"
                " VALUES (?,?,?,?)", (episode_id, other, weight, moment))
            self._db.execute(
                "INSERT OR REPLACE INTO emotion_links (src_id, dst_id, weight, ts)"
                " VALUES (?,?,?,?)", (other, episode_id, weight, moment))

    def emotional_chain(self, query, mood=None, limit=3, now=None) -> list:
        """沿情绪链接把最相关的情景串成一条**短链**；没有链接就只返回种子。"""
        seed = self.recall_items(query, mood=mood, limit=1, now=now)
        if not seed:
            return []
        out = [seed[0]]
        visited = {int(seed[0].get("id") or 0)}
        # ① 优先沿 DBSCAN 情绪簇取同伴：同簇 = 情绪矩阵接近的一小撮情景。
        cluster_id = int(seed[0].get("emo_cluster") or -1)
        if cluster_id > 0 and len(out) < max(1, int(limit)):
            try:
                sv = float(seed[0].get("valence") or 0.5)
                sa = float(seed[0].get("arousal") or 0.5)
            except (TypeError, ValueError):
                sv = sa = 0.5
            seed_id = int(seed[0].get("id") or 0)
            rows = self._db.execute(
                "SELECT * FROM episodes WHERE emo_cluster=? AND id != ? AND status='active'"
                " ORDER BY ts DESC LIMIT 20", (cluster_id, seed_id)).fetchall()
            ranked = []
            for row in rows:
                did = int(row["id"] or 0)
                if did <= 0 or did in visited:
                    continue
                try:
                    d = (abs(sv - float(row["valence"] or 0.5))
                         + abs(sa - float(row["arousal"] or 0.5))) / 2.0
                except (TypeError, ValueError):
                    d = 1.0
                ranked.append((d, did, row))
            ranked.sort(key=lambda x: x[0])
            for d, did, row in ranked:
                if len(out) >= max(1, int(limit)):
                    break
                visited.add(did)
                out.append({
                    "id": did,
                    "summary": str(row["summary"] or ""),
                    "title": str(row["title"] or ""),
                    "date": time.strftime("%m-%d", time.localtime(float(row["ts"] or 0))),
                    "ts": float(row["ts"] or 0),
                    "valence": float(row["valence"] or 0.5),
                    "arousal": float(row["arousal"] or 0.5),
                    "emo_cluster": cluster_id,
                    "link_weight": round(max(0.0, 1.0 - d), 3),
                    "elements": [],
                })
        # ② 只有种子是噪声（不在任何情绪簇）时，才退回轻量近邻链接；
        #    有簇就只走簇，避免链跨到情绪不同的情景。
        while cluster_id <= 0 and len(out) < max(1, int(limit)):
            src = int(out[-1].get("id") or 0)
            if src <= 0:
                break
            links = self._db.execute(
                "SELECT dst_id, weight FROM emotion_links WHERE src_id = ?"
                " ORDER BY weight DESC LIMIT 5", (src,)).fetchall()
            nxt = None
            for link in links:
                did = int(link["dst_id"] or 0)
                if did <= 0 or did in visited:
                    continue
                row = self._db.execute(
                    "SELECT * FROM episodes WHERE id = ? AND status='active'", (did,)).fetchone()
                if row is None:
                    continue
                visited.add(did)
                nxt = {
                    "id": did,
                    "summary": str(row["summary"] or ""),
                    "title": str(row["title"] or ""),
                    "date": time.strftime("%m-%d", time.localtime(float(row["ts"] or 0))),
                    "ts": float(row["ts"] or 0),
                    "valence": float(row["valence"] or 0.5),
                    "arousal": float(row["arousal"] or 0.5),
                    "link_weight": float(link["weight"] or 0.0),
                    "elements": [],
                }
                break
            if nxt is None:
                break
            out.append(nxt)
        return out

    def _evict_locked(self):
        """超上限时淘汰最旧的情景 / 最久未更新的簇；调用方持锁。"""
        n = int(self._db.execute("SELECT COUNT(*) FROM episodes").fetchone()[0])
        if n > MAX_EPISODES:
            self._db.execute(
                "DELETE FROM episodes WHERE id IN"
                " (SELECT id FROM episodes ORDER BY ts ASC LIMIT ?)", (n - MAX_EPISODES,))
            self._db.execute(
                "DELETE FROM episode_elements WHERE episode_id NOT IN (SELECT id FROM episodes)")
            self._db.execute(
                "DELETE FROM cluster_members WHERE episode_id NOT IN (SELECT id FROM episodes)")
            self._db.execute(
                "DELETE FROM emotion_links WHERE src_id NOT IN (SELECT id FROM episodes)"
                " OR dst_id NOT IN (SELECT id FROM episodes)")
        c = int(self._db.execute("SELECT COUNT(*) FROM clusters").fetchone()[0])
        if c > MAX_CLUSTERS:
            self._db.execute(
                "DELETE FROM clusters WHERE id IN"
                " (SELECT id FROM clusters ORDER BY updated_ts ASC LIMIT ?)", (c - MAX_CLUSTERS,))
            self._db.execute(
                "DELETE FROM cluster_members WHERE cluster_id NOT IN (SELECT id FROM clusters)")
        m = int(self._db.execute("SELECT COUNT(*) FROM episode_elements").fetchone()[0])
        if m > MAX_ELEMENTS:
            self._db.execute(
                "DELETE FROM episode_elements WHERE id IN"
                " (SELECT id FROM episode_elements ORDER BY ts ASC LIMIT ?)", (m - MAX_ELEMENTS,))
        self._db.commit()

    # —— 检索 ——

    def _mood_congruence(self, row, mood) -> float:
        if not isinstance(mood, dict):
            return 0.5
        try:
            v = float(mood.get("v", 0.5))
            a = float(mood.get("a", 0.5))
            ev = float(row["valence"] or 0.5)
            ea = float(row["arousal"] or 0.5)
        except (TypeError, ValueError):
            return 0.5
        return max(0.0, 1.0 - (abs(v - ev) + abs(a - ea)) / 2.0)

    def recall(self, query, mood=None, limit=INJECT_LIMIT, now=None,
               max_chars=INJECT_MAX_CHARS) -> str:
        """按「情景优先」召回最多 5 条，带相对时间；无命中返回空串。"""
        rows = self.recall_items(query, mood=mood, limit=limit, now=now)
        if not rows:
            return ""
        lines = []
        for it in rows[:max(1, int(limit))]:
            line = "- %s：%s" % (it.get("relative") or "某天",
                                 str(it.get("summary") or "")[:80])
            lines.append(line)
        text = ("【情景记忆 · 按相关 / 新鲜 / 重要挑出的旧事】\n" + "\n".join(lines)
                + "\n（只是参考；不要主动说“我记得 / 根据记忆”，只在自然相关时带一句，最多一条。）")
        return text[:max(0, int(max_chars or 0))]

    def recall_items(self, query, mood=None, limit=2, now=None) -> list:
        """返回**原始情景**列表（摘要不改写）；失败返回 ``[]``。"""
        if not self.available or self._db is None:
            return []
        q = clean_text(query)
        if q == "" or limit <= 0:
            return []
        moment = _now(now)
        try:
            qkw = keywords(q, 20)
            qemb = self._embed(q, query=True)
            # ① 先找相似簇，拿成员情景作为额外候选（只做索引，不拿簇摘要当答案）。
            cluster_rows = self._db.execute(
                "SELECT * FROM clusters WHERE status='active'"
                " ORDER BY updated_ts DESC LIMIT ?", (CANDIDATE_CLUSTERS,)).fetchall()
            cluster_scores = []
            for row in cluster_rows:
                try:
                    cemb = json.loads(row["centroid"] or "[]")
                    ckw = json.loads(row["keywords"] or "[]")
                except (TypeError, ValueError, json.JSONDecodeError):
                    continue
                # 关键词兜底用 overlap 而不是 Jaccard：情景的关键词有 30 个，
                # 查询只有 2~3 个，Jaccard 会把「有机化学」这种强命中稀释成 0.06。
                rel = (_cosine(qemb, cemb) if qemb and cemb
                       else max(_jaccard(qkw, ckw), _overlap(qkw, ckw) * 0.9))
                if rel >= 0.35:
                    cluster_scores.append((rel, int(row["id"])))
            cluster_scores.sort(reverse=True)
            member_ids = []
            for _rel, cid in cluster_scores[:3]:
                for r in self._db.execute(
                        "SELECT episode_id FROM cluster_members WHERE cluster_id = ?"
                        " ORDER BY ts DESC LIMIT 40", (cid,)).fetchall():
                    member_ids.append(int(r["episode_id"]))
            # ② 候选 = 最近 200 条情景 + 相似簇成员。
            rows = list(self._db.execute(
                "SELECT * FROM episodes WHERE status='active'"
                " ORDER BY ts DESC LIMIT ?", (CANDIDATE_EPISODES,)).fetchall())
            seen = {int(r["id"]) for r in rows}
            for eid in dict.fromkeys(member_ids):
                if eid in seen:
                    continue
                r = self._db.execute("SELECT * FROM episodes WHERE id = ?", (eid,)).fetchone()
                if r is not None:
                    rows.append(r)
                    seen.add(eid)
            def _rel(row):
                try:
                    eemb = json.loads(row["embedding"] or "[]")
                    ekw = json.loads(row["keywords"] or "[]")
                except (TypeError, ValueError, json.JSONDecodeError):
                    return 0.0
                return (_cosine(qemb, eemb) if qemb and eemb
                        else max(_jaccard(qkw, ekw), _overlap(qkw, ekw) * 0.9))

            # ① 向量 / 关键词先取前 20（分享里的「前 20 个节点」）。
            pre = sorted(((_rel(row), row) for row in rows),
                         key=lambda x: x[0], reverse=True)
            seeds = [int(r["id"]) for _rel_v, r in pre[:VECTOR_TOP] if int(r["id"] or 0) > 0]
            # ② 沿情景-实体图最多走 4 步，最多补 30 个事件节点。
            for eid in self._graph_walk(seeds, list(seen)):
                if eid in seen:
                    continue
                r = self._db.execute(
                    "SELECT * FROM episodes WHERE id = ? AND status='active'", (eid,)).fetchone()
                if r is not None:
                    rows.append(r)
                    seen.add(eid)
            scored = []
            for row in rows:
                try:
                    imp = float(row["importance"] or 0.5)
                    ts_end = float(row["ts"] or 0)
                except (TypeError, ValueError):
                    continue
                rel = _rel(row)
                fresh = _freshness(ts_end, moment)
                rel_eff = ((1.0 - REL_MOOD_SHARE) * rel
                           + REL_MOOD_SHARE * self._mood_congruence(row, mood))
                score = (SCORE_REL * rel_eff + SCORE_FRESH * fresh
                         + SCORE_IMPORTANCE * imp)
                if score >= RECALL_MIN_SCORE:
                    scored.append((score, int(row["id"]), row))
            scored.sort(key=lambda x: x[0], reverse=True)
            out = []
            for score, eid, row in scored[:max(1, int(limit))]:
                els = self._db.execute(
                    "SELECT text FROM episode_elements WHERE episode_id = ?"
                    " ORDER BY importance DESC, id DESC LIMIT 2", (eid,)).fetchall()
                out.append({
                    "id": eid,
                    "summary": str(row["summary"] or ""),
                    "title": str(row["title"] or ""),
                    "date": time.strftime("%m-%d", time.localtime(float(row["ts"] or 0))),
                    "relative": relative_time(row["ts"], moment),
                    "ts": float(row["ts"] or 0),
                    "valence": float(row["valence"] or 0.5),
                    "arousal": float(row["arousal"] or 0.5),
                    "emo_cluster": int(row["emo_cluster"] or -1),
                    "score": round(score, 3),
                    "elements": [str(e["text"]) for e in els],
                })
                self._db.execute(
                    "UPDATE episodes SET access_count=access_count+1, last_access_ts=?"
                    " WHERE id=?", (moment, eid))
            if out:
                self._db.commit()
            return out
        except Exception as e:                  # noqa: BLE001
            print("[Episodes] 召回失败（已忽略）：%s" % e)
            return []

    def recent_highlights(self, limit=8, days=7, now=None) -> list:
        """最近 N 天、情绪偏正面或带兴趣线索的**情景** → 对外标签素材。"""
        if not self.available or self._db is None:
            return []
        moment = _now(now)
        try:
            rows = self._db.execute(
                "SELECT * FROM episodes WHERE status='active' AND ts >= ?"
                " ORDER BY ts DESC LIMIT 200",
                (moment - max(1, int(days)) * 86400.0,)).fetchall()
            out = []
            for row in rows:
                summary = str(row["summary"] or "")
                if summary == "":
                    continue
                try:
                    v = float(row["valence"] or 0.5)
                except (TypeError, ValueError):
                    v = 0.5
                if v < 0.55 and not _INTEREST_RE.search(summary):
                    continue
                out.append({
                    "summary": summary,
                    "title": str(row["title"] or ""),
                    "ts": float(row["ts"] or 0),
                    "text": summary,
                    "mood": {"v": v, "c": 0.5,
                             "a": float(row["arousal"] or 0.5)},
                })
                if len(out) >= max(1, int(limit)):
                    break
            return out
        except Exception as e:                  # noqa: BLE001
            print("[Episodes] 高亮读取失败（已忽略）：%s" % e)
            return []

    def maintain(self, now=None) -> dict:
        """Dream 维护：按遗忘曲线把低留存情景标为 dormant（不物理删除）。

        ``retention = importance × e^(-(天数-7)/30)``；低于 0.2 才休眠。
        这样日常琐事会自然退场，承诺 / 关键转折能留更久；需要时仍可从库里找回。
        """
        if not self.available or self._db is None:
            return {}
        moment = _now(now)
        try:
            rows = self._db.execute(
                "SELECT id, importance, ts FROM episodes"
                " WHERE status='active' AND ts < ?",
                (moment - GRACE_DAYS * 86400.0,)).fetchall()
            dormant = []
            for row in rows:
                try:
                    imp = float(row["importance"] or 0.5)
                    ts = float(row["ts"] or 0)
                except (TypeError, ValueError):
                    continue
                if imp * _freshness(ts, moment) < DORMANT_BELOW:
                    dormant.append(int(row["id"] or 0))
            dormant = [x for x in dormant if x > 0]
            for start in range(0, len(dormant), 500):
                chunk = dormant[start:start + 500]
                q = ",".join("?" * len(chunk))
                self._db.execute("UPDATE episodes SET status='dormant' WHERE id IN (%s)" % q,
                                 tuple(chunk))
                self._db.execute(
                    "DELETE FROM cluster_members WHERE episode_id IN (%s)" % q, tuple(chunk))
                self._db.execute(
                    "DELETE FROM emotion_links WHERE src_id IN (%s) OR dst_id IN (%s)"
                    % (q, q), tuple(chunk) + tuple(chunk))
            self._db.execute(
                "UPDATE clusters SET episode_count ="
                " (SELECT COUNT(*) FROM cluster_members WHERE cluster_id = clusters.id)")
            self._db.commit()
            return {"checked": len(rows), "dormant": len(dormant)}
        except Exception as e:                  # noqa: BLE001 —— 维护失败不影响聊天
            print("[Episodes] Dream 维护失败（已忽略）：%s" % e)
            return {}

    def stats(self) -> dict:
        """行数快照（健康检查 / 调试用）；未启用返回零。"""
        if not self.available or self._db is None:
            return {"enabled": False, "episodes": 0, "clusters": 0, "elements": 0}
        try:
            return {
                "enabled": True,
                "episodes": int(self._db.execute("SELECT COUNT(*) FROM episodes").fetchone()[0]),
                "clusters": int(self._db.execute("SELECT COUNT(*) FROM clusters").fetchone()[0]),
                "elements": int(self._db.execute(
                    "SELECT COUNT(*) FROM episode_elements").fetchone()[0]),
            }
        except Exception:                       # noqa: BLE001
            return {"enabled": False, "episodes": 0, "clusters": 0, "elements": 0}

    def close(self):
        if self._db is not None:
            try:
                self._db.close()
            except Exception:                   # noqa: BLE001
                pass
            self._db = None
            self.available = False


_SCHEMA = (
    """CREATE TABLE IF NOT EXISTS episodes (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        ts REAL NOT NULL DEFAULT 0,
        title TEXT NOT NULL DEFAULT '',
        summary TEXT NOT NULL DEFAULT '',
        keywords TEXT NOT NULL DEFAULT '[]',
        participants TEXT NOT NULL DEFAULT '',
        valence REAL NOT NULL DEFAULT 0.5,
        arousal REAL NOT NULL DEFAULT 0.5,
        importance REAL NOT NULL DEFAULT 0.5,
        embedding TEXT NOT NULL DEFAULT '',
        model TEXT NOT NULL DEFAULT '',
        source_hash TEXT NOT NULL DEFAULT '',
        element_count INTEGER NOT NULL DEFAULT 0,
        last_access_ts REAL NOT NULL DEFAULT 0,
        access_count INTEGER NOT NULL DEFAULT 0,
        emo_cluster INTEGER NOT NULL DEFAULT -1,
        status TEXT NOT NULL DEFAULT 'active'
    )""",
    """CREATE TABLE IF NOT EXISTS episode_elements (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        episode_id INTEGER NOT NULL DEFAULT 0,
        ts REAL NOT NULL DEFAULT 0,
        kind TEXT NOT NULL DEFAULT 'fact',
        subject TEXT NOT NULL DEFAULT '',
        text TEXT NOT NULL DEFAULT '',
        keywords TEXT NOT NULL DEFAULT '[]',
        importance REAL NOT NULL DEFAULT 0.5,
        emotion TEXT NOT NULL DEFAULT '',
        valence REAL NOT NULL DEFAULT 0.5,
        arousal REAL NOT NULL DEFAULT 0.5,
        last_access_ts REAL NOT NULL DEFAULT 0,
        access_count INTEGER NOT NULL DEFAULT 0
    )""",
    """CREATE TABLE IF NOT EXISTS clusters (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title TEXT NOT NULL DEFAULT '',
        keywords TEXT NOT NULL DEFAULT '[]',
        centroid TEXT NOT NULL DEFAULT '',
        valence REAL NOT NULL DEFAULT 0.5,
        importance REAL NOT NULL DEFAULT 0.5,
        episode_count INTEGER NOT NULL DEFAULT 0,
        created_ts REAL NOT NULL DEFAULT 0,
        updated_ts REAL NOT NULL DEFAULT 0,
        last_access_ts REAL NOT NULL DEFAULT 0,
        access_count INTEGER NOT NULL DEFAULT 0,
        status TEXT NOT NULL DEFAULT 'active'
    )""",
    """CREATE TABLE IF NOT EXISTS cluster_members (
        cluster_id INTEGER NOT NULL DEFAULT 0,
        episode_id INTEGER NOT NULL DEFAULT 0,
        weight REAL NOT NULL DEFAULT 1.0,
        ts REAL NOT NULL DEFAULT 0,
        PRIMARY KEY (cluster_id, episode_id)
    )""",
    """CREATE TABLE IF NOT EXISTS emotion_links (
        src_id INTEGER NOT NULL DEFAULT 0,
        dst_id INTEGER NOT NULL DEFAULT 0,
        weight REAL NOT NULL DEFAULT 0.0,
        ts REAL NOT NULL DEFAULT 0,
        PRIMARY KEY (src_id, dst_id)
    )""",
    """CREATE TABLE IF NOT EXISTS emotion_clusters (
        id INTEGER PRIMARY KEY,
        valence REAL NOT NULL DEFAULT 0.5,
        arousal REAL NOT NULL DEFAULT 0.5,
        episode_count INTEGER NOT NULL DEFAULT 0,
        updated_ts REAL NOT NULL DEFAULT 0
    )""",
    """CREATE TABLE IF NOT EXISTS entities (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE,
        kind TEXT NOT NULL DEFAULT 'entity',
        mention_count INTEGER NOT NULL DEFAULT 0,
        last_ts REAL NOT NULL DEFAULT 0
    )""",
    """CREATE TABLE IF NOT EXISTS episode_entities (
        episode_id INTEGER NOT NULL DEFAULT 0,
        entity_id INTEGER NOT NULL DEFAULT 0,
        weight REAL NOT NULL DEFAULT 1.0,
        ts REAL NOT NULL DEFAULT 0,
        PRIMARY KEY (episode_id, entity_id)
    )""",
    "CREATE UNIQUE INDEX IF NOT EXISTS idx_episodes_hash ON episodes(source_hash)",
    "CREATE INDEX IF NOT EXISTS idx_episodes_ts ON episodes(ts)",
    "CREATE INDEX IF NOT EXISTS idx_elements_episode ON episode_elements(episode_id)",
    "CREATE INDEX IF NOT EXISTS idx_members_episode ON cluster_members(episode_id)",
    "CREATE INDEX IF NOT EXISTS idx_emolink_src ON emotion_links(src_id)",
    "CREATE INDEX IF NOT EXISTS idx_ep_entities_entity ON episode_entities(entity_id)",
    "CREATE INDEX IF NOT EXISTS idx_ep_entities_episode ON episode_entities(episode_id)",
)

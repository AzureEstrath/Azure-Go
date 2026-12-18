"""语言欲望分层（v5.1.5）：让聊天「接得住、聊得开、不跑偏」。

**四层欲望（按用户设定）**
1. **留白层**：随机应变、短句、停顿、允许不推进话题——防止被一个话题困住；
2. **当前话题层**：把话扣在对方刚说的这件事上——防止跑偏；
3. **当天情绪层**：心情只做语气底色，不抢话题；
4. **相关记忆层**：只在相关时带一条旧事，不硬翻旧账。

四层**同时给模型**，但不是平均用力：本模块用对话状态快速算出一组「这一轮的分寸」，
作为一段短提示注入系统消息。它是纯规则、零 LLM、零 IO，单次 < 1ms。

**成熟方法的落点**
- Dialogue State Tracking：跟踪当前话题、连续轮数、信息增量（关键词新颖度）；
- Hierarchical Context（MemGPT / Generative Agents）：留白 / 话题 / 情绪 / 记忆分层，
  每层有预算，记忆只作可选素材；
- Mixture-of-Experts 路由：按状态给四层加权（规则路由，不训练模型）；
- Conversational Grounding / Turn-taking：用户短句就短回、情绪句先接住、问句先回答；
- Appraisal 情绪观：情绪是调制信号（语气 / 长度 / 是否推进），不是新话题；
- 信息瓶颈：记忆最多一条、问句有预算，避免「信息倾倒」和连环追问。

**硬约束**
- 不读库、不发事件、不改情绪；
- 任何异常返回空提示（聊天提示词逐字符不变）；
- 提示里不放可照抄的例句，只说分寸。
"""
# 【跨文件】上游：agent_graph._prepare_chat ｜ 下游：—


import re

_QUESTION_RE = re.compile(r"(\?|？|吗|呢|什么|怎么|为什么|哪|谁|多少|是不是|能不能|可不可以|要不要)")
_EMOTION_RE = re.compile(r"(开心|高兴|难过|低落|累|烦|担心|期待|紧张|舒服|无聊|委屈|生气|兴奋|害怕|失望)")
_ACK_RE = re.compile(r"^(嗯+|哦+|噢+|好+|行+|可以|收到|哈哈+|是的|对|没错|知道了|好吧)"
                     r"[。！!～~…\s]*$")
_GREETING_RE = re.compile(r"^(你好|早安|早安呀|早上好|晚安|在吗|在不在|嗨|hi|hello)")
# 短句里带「请求 / 邀请」的，不算纯语气词：不能因为短就压成一句话。
_REQUEST_RE = re.compile(r"(陪|说说|聊聊|讲讲|和我说|帮我|告诉我|来一|一起|能不能|可不可以)")
_MEMORY_CUE_RE = re.compile(r"(记得|还记得|上次|以前|之前|那时候|曾经|上次说|你说过|我说过)")
_STOP_GRAMS = {
    "我们", "你们", "他们", "这个", "那个", "什么", "怎么", "就是", "还是", "可以",
    "现在", "今天", "明天", "昨天", "最近", "时候", "事情", "东西", "有点", "已经",
    "然后", "因为", "所以", "但是", "如果", "觉得", "知道", "一个", "一下", "自己",
    "这里", "那里", "真的", "其实", "应该", "可能", "没有", "不是", "这样", "那样",
    "你好", "在吗", "哈哈",
}


def _clean(text) -> str:
    return " ".join(str(text or "").split())


def _keywords(text, limit=20):
    """中文二元组 + 英文词；只用于话题重合度，不追求分词准确。"""
    s = _clean(text).lower()
    out = set()
    for run in re.findall(r"[\u4e00-\u9fff]+", s):
        for i in range(len(run) - 1):
            g = run[i:i + 2]
            if g not in _STOP_GRAMS:
                out.add(g)
    for w in re.findall(r"[a-z]{3,}", s):
        out.add(w)
    return set(list(out)[:limit])


def _overlap(a, b) -> float:
    if not a or not b:
        return 0.0
    return len(a & b) / float(min(len(a), len(b)))


def _clamp01(v) -> float:
    try:
        return max(0.0, min(1.0, float(v)))
    except (TypeError, ValueError):
        return 0.5


def _user_texts(history, limit=8):
    """历史里最近的玩家原话（按时间正序）。"""
    out = []
    for m in history or []:
        if isinstance(m, dict) and str(m.get("role", "")) == "user":
            t = _clean(m.get("content"))
            if t:
                out.append(t)
    return out[-limit:]


def _assistant_questions(history, limit=6) -> int:
    """最近助手消息里以问句结尾的条数（防止连环追问）。"""
    count = 0
    for m in list(history or [])[-limit:]:
        if not isinstance(m, dict) or str(m.get("role", "")) != "assistant":
            continue
        t = _clean(m.get("content"))
        if t and (t.endswith(("?", "？")) or re.search(r"(吗|呢)[。！!～~…\s]*$", t)):
            count += 1
    return count


def analyze(history, user_text, mood=None, memory_text="", now=None) -> dict:
    """算出这一轮的四层权重与分寸；纯函数、零 IO。

    返回字段：``act`` / ``topic_turns`` / ``novelty`` / ``saturated`` / ``ask_budget`` /
    ``mood_intensity`` / ``weights``（empty/topic/emotion/memory，归一化到 1）。
    """
    text = _clean(user_text)
    mood = mood if isinstance(mood, dict) else {}
    prev_users = _user_texts(history)
    cur_kw = _keywords(text)
    prev_kw = set()
    for t in prev_users:
        prev_kw |= _keywords(t)
    novelty = 1.0 if not prev_kw else max(0.0, 1.0 - _overlap(cur_kw, prev_kw))

    # 连续同一话题的轮数：从最近一条玩家原话往回数，话题重合度持续 >= 0.18。
    topic_turns = 0
    acc = set(cur_kw)
    for t in reversed(prev_users):
        kw = _keywords(t)
        if not kw:
            continue
        if _overlap(kw, acc) >= 0.18:
            topic_turns += 1
            acc |= kw
        else:
            break
        if topic_turns >= 8:
            break
    saturated = topic_turns >= 3 and novelty <= 0.35

    if _QUESTION_RE.search(text):
        act = "question"
    elif _ACK_RE.match(text):
        act = "ack"
    elif _GREETING_RE.match(text):
        act = "greeting"
    elif _EMOTION_RE.search(text):
        act = "emotional"
    elif len(text) <= 8 and not _REQUEST_RE.search(text):
        act = "short"
    else:
        act = "statement"

    try:
        v = _clamp01(mood.get("v", 0.5))
        c = _clamp01(mood.get("c", 0.5))
        a = _clamp01(mood.get("a", 0.5))
    except (TypeError, ValueError):
        v = c = a = 0.5
    mood_intensity = max(abs(v - 0.5), abs(c - 0.5), abs(a - 0.5)) * 2.0
    memory_available = _clean(memory_text) != ""
    memory_cue = bool(_MEMORY_CUE_RE.search(text))
    asked = _assistant_questions(history)
    ask_budget = 0 if saturated else max(0, 1 - asked)
    # v5.1.6：好奇度不高就别追问；极端情绪允许短暂抢话题。
    curiosity = c
    if curiosity <= 0.40:
        ask_budget = 0
    elif curiosity <= 0.55:
        ask_budget = min(ask_budget, 1)
    extreme_emotion = mood_intensity >= 0.75 and (
        v <= 0.20 or v >= 0.80 or a <= 0.15 or a >= 0.85)

    # —— 四层权重（只用于生成「分寸」提示，不把数字交给模型）——
    w = {"empty": 0.25, "topic": 0.45, "emotion": 0.18, "memory": 0.12}
    if act == "question":
        w["topic"] += 0.22
        w["empty"] -= 0.12
    elif act in ("ack", "short"):
        w["empty"] += 0.32
        w["topic"] -= 0.26
    elif act == "emotional":
        w["emotion"] += 0.30
        w["topic"] -= 0.10
    elif act == "greeting":
        w["empty"] += 0.16
        w["emotion"] += 0.04
    if saturated:
        w["empty"] += 0.22
        w["memory"] += 0.16
        w["topic"] -= 0.32
    if memory_cue and memory_available:
        w["memory"] += 0.26
        w["topic"] += 0.04
    if mood_intensity >= 0.45:
        w["emotion"] += 0.12
        w["topic"] -= 0.06
    if extreme_emotion:
        # 极端情绪不是「抢一辈子话题」：允许先说自己，但提示里限定一两句后还回去。
        w["emotion"] += 0.45
        w["topic"] -= 0.24
        w["empty"] += 0.04
    if asked >= 1:
        w["empty"] += 0.04
    for k in w:
        w[k] = max(0.0, w[k])
    total = sum(w.values()) or 1.0
    weights = {k: round(v / total, 3) for k, v in w.items()}

    return {
        "act": act,
        "topic_turns": topic_turns,
        "novelty": round(novelty, 3),
        "saturated": saturated,
        "ask_budget": ask_budget,
        "curiosity": round(curiosity, 3),
        "extreme_emotion": extreme_emotion,
        "mood_intensity": round(mood_intensity, 3),
        "memory_cue": memory_cue,
        "memory_available": memory_available,
        "weights": weights,
        "mood_label": ("偏明亮" if v >= 0.62 else ("偏低落" if v <= 0.38 else "平静")),
    }


def adjust_budget(budget, analysis) -> int:
    """按分寸收放回复预算（tokens）：短句/聊尽时收，问句时保持。"""
    try:
        b = int(budget or 0)
    except (TypeError, ValueError):
        b = 400
    if b <= 0:
        return b
    if not isinstance(analysis, dict):
        return b
    act = str(analysis.get("act") or "")
    if act in ("ack", "short", "greeting"):
        b = min(b, 180)
    elif analysis.get("saturated"):
        b = min(b, 260)
    return max(120, b)


def note(analysis) -> str:
    """把分析压成一段短提示；没有分析返回空串。"""
    if not isinstance(analysis, dict) or not analysis:
        return ""
    act = str(analysis.get("act") or "statement")
    saturated = bool(analysis.get("saturated"))
    turns = int(analysis.get("topic_turns") or 0)
    ask_budget = int(analysis.get("ask_budget") or 0)
    cue = bool(analysis.get("memory_cue"))
    mem_ok = bool(analysis.get("memory_available"))
    mood_label = str(analysis.get("mood_label") or "平静")
    mood_high = float(analysis.get("mood_intensity") or 0.0) >= 0.45
    extreme = bool(analysis.get("extreme_emotion"))
    curiosity = float(analysis.get("curiosity") or 0.5)

    parts = ["【这一轮的分寸 · 四层欲望只影响怎么接，不要念出来】",
             "· 留白层（随机应变 / 短句 / 允许不推进）：先保证自然接话，不用每句都填满。"]
    if act in ("ack", "short", "greeting"):
        parts.append("· 对方这句很短：回一句、点个头就够；不要借机展开长篇，也不要硬找话题。")
    elif act == "question":
        parts.append("· 对方在等你回答：先把问题答清楚，再决定要不要多补半句。")
    elif act == "emotional":
        parts.append("· 对方带着情绪：先接住这份感受，别急着讲道理、列建议或换话题。")
    else:
        parts.append("· 对方在说一件事：先接住这件事，再决定要不要往前推。")

    if saturated:
        parts.append("· 当前话题已经聊了 %d 轮、信息增量低：别再复述或总结同一件事；"
                     "可以换一个小角度，或自然收住。" % max(turns, 3))
    else:
        parts.append("· 当前话题还能接：把话扣在这件事上，但别把同一句翻来覆去说。")

    if extreme:
        parts.append("· 你此刻情绪很强（%s）：可以先说自己这一下的感受，允许短暂抢话题；"
                     "一两句之后把话头还给对方，别一直沉浸在自己的情绪里。" % mood_label)
    elif mood_high:
        parts.append("· 你今天心情%s：它会自然影响语气；但对方的话题优先，别把情绪变成主题。" % mood_label)
    else:
        parts.append("· 情绪只做底色，不用刻意提。")

    if cue and mem_ok:
        parts.append("· 对方提到了旧事：可以自然带一条相关记忆，最多一条。")
    elif saturated and mem_ok:
        parts.append("· 话题聊尽时，可以从记忆里轻轻带一件相关的小事换口气；不相关就别硬塞。")
    elif mem_ok:
        parts.append("· 记忆只在真的相关时用；这轮不必主动翻旧账。")
    else:
        parts.append("· 这轮没有合适的旧事，不用硬想。")

    if curiosity <= 0.40:
        parts.append("· 你现在好奇心不高：这一轮不要追问，接住对方就好。")
    elif ask_budget <= 0:
        parts.append("· 这一轮不要追问；对方不接就收住。")
    else:
        parts.append("· 这一轮最多问 1 个问题，问完就停。")
    return "\n".join(parts)

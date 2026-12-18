"""语音文本清洗与分句：按前端 ``game/scripts/services/TTSClient.gd`` 的既有行为移植。

计划 05 把「她说什么、怎么切句、什么语气」收归后端，前端只负责取回音频并播放；
本模块是这条链路最底层的纯函数：不触网、只用标准库，emoji / 颜文字判定走 Unicode
区间 + 已知符号表，不引入第三方依赖。

行为基准（行号可逐条对照）：
- ``clean_for_speech``    ↔ ``TTSClient.gd:323-336``（``_DROP_RE`` 见 ``:24``、``MAX_CHARS`` 见 ``:14``）
- ``split_sentences``     ↔ ``TTSClient.gd:339-365``（``_split_sentences``）
- ``chunk_for_synthesis`` ↔ ``TTSClient.gd:377-393``（``_chunk_for_slow``，另按 T1 补超长句硬切）
- ``extract_tone``        ↔ ``Main.gd:796-806``（``_strip_tone``）
"""
# 【跨文件】上游：agent.py、main.py ｜ 下游：— ｜ 总览：docs/PROJECT_MAP.md



import re

# 清洗后朗读文本的字数上限；超出截断并补省略号（前端 TTSClient.gd:14）。
MAX_CHARS = 300

# 语气标记：``[[tone:xxx]]``；方括号可少一个、冒号可全角、标记内前后可有空白（前端 Main.gd:798）。
TONE_RE = re.compile(r"\[\[?\s*tone\s*[:：]\s*([a-zA-Z]+)\s*\]\]?")

# 需剔除的符号：emoji、箭头/杂项符号、变体选择符、半角片假名、中点、不可见空白/控制符、希腊字母。
# Unicode 区间逐段沿用前端 ``TTSClient.gd:24`` 的 ``_DROP_RE``。
SYMBOL_RE = re.compile(
    "["
    "\U0001F000-\U0001FAFF"   # emoji / 象形符号
    "\u2190-\u2BFF"           # 箭头、数学与杂项符号
    "\uFE00-\uFE0F"           # 变体选择符（emoji 修饰）
    "\u2600-\u27BF"           # 杂项符号与装饰
    "\uFF61-\uFF9F"           # 半角片假名（颜文字常用）
    "\u30FB\uFF65"            # 片假名中点 / 半角中点
    "\u2000-\u200F"           # 各类空格与方向控制符
    "\u0370-\u03FF"           # 希腊字母（ω 等颜文字）
    "]"
)

# ``[[...]]`` 双中括号标记：这是语气标记（``[[tone:...]]`` / ``[[mood:...]]``）的形态，
# 整段丢弃，绝不能念出来——Review Focus 的「语气标记泄漏」正指这条（T8①）。
_MARKER_RE = re.compile(r"\[\[[^\[\]]*\]\]")
_TONE_PREFIX_RE = re.compile(r"\[\[\s*tone\s*[:：]", re.IGNORECASE)
# v5.0.5：情绪小调用偶尔写成**单**中括号（实机见过气泡里只有 ``[mood:+0.15,+0.25,-0.10]``）。
# 旧实现只认双中括号，标记就原样显示给玩家。单括号只认 mood——别的单括号内容可能就是正文。
_SINGLE_MOOD_RE = re.compile(r"\[\s*mood\s*[:：][^\[\]]*\]", re.IGNORECASE)

# 工具调用原文（v5.0.3）：本地模型偶发把 ``<tool_call><function=MoodDelta>…`` 写进 content，
# 旧聊天记录里也已经存进去过。显示与朗读都必须整段丢掉，不能让 XML 进气泡。
_TOOL_CALL_RE = re.compile(r"<tool_call>.*?</tool_call>", re.S | re.I)
_TOOL_FUNC_RE = re.compile(r"<function\s*=[^>]*>.*?</function>", re.S | re.I)
_TOOL_TAG_RE = re.compile(r"</?(?:tool_call|function|parameter)(?:\s*=[^>]*)?>", re.I)


def _strip_tool_calls(text: str) -> str:
    """剥掉模型误吐的工具调用残形（三层里的第二层）。

    本地 llama-server 在单槽位复用强制语法后，会把上一轮的结构化输出原样带出来，
    形如 ``<tool_call><function=MoodDelta><parameter=dv>…``。这里依次删：
    整段 ``<tool_call>…</tool_call>`` → 孤立的 ``<function=…>`` → 所有工具标签。
    第三层在 `PetView._clean_chat_text`（前端显示前再兜一次）。
    """
    text = _TOOL_CALL_RE.sub("", str(text))
    text = _TOOL_FUNC_RE.sub("", text)
    return _TOOL_TAG_RE.sub("", text)

# 超长句软切用的断点集合：标点 / 空格 / 换行（句末终止符与 Interfaces 清单一致，另含前端
# TTSClient.gd:348 里的 ``…``，并补充逗号以便把长句切得更自然）。
_SOFT_BREAKS = "，,、。！？；…!?;. \n"

# 纯标点/空白的字符集（与前端 TTSClient.gd:371 的 ``_has_word`` 同一份清单）。
_PUNCT_ONLY = "。！？；…!?;.\n，,、~ "

# 在句末终止符处切分；连续终止符（如「。。」）不切开，避免产生纯标点碎片。
_SPLIT_RE = re.compile(r"(?<=[。！？；…!?;.\n])(?![。！？；…!?;.\n])")


def clean_for_speech(text: str) -> str:
    """文本 → 适合朗读的句子：去装饰/表情/方括号标记，合并空白，限长。"""
    if not text:
        return ""
    s = text.replace("**", "").replace("📊", "").replace("📋", "")
    s = SYMBOL_RE.sub("", s)
    s = _MARKER_RE.sub("", s)                         # [[...]] 标记整段丢弃（T8①）
    s = s.replace("[", "，").replace("]", "，")       # 半角单方括号：镜像全角规则、保内容（T8②）
    s = s.replace("【", "，").replace("】", "，")      # 全角括号标题 → 逗号
    s = s.replace("()", "").replace("（）", "")       # 颜文字被清空后剩下的空括号
    s = " ".join(part for part in s.split("\n") if part)
    while "  " in s:
        s = s.replace("  ", " ")
    s = s.strip()
    if len(s) > MAX_CHARS:
        s = s[:MAX_CHARS] + "…"
    return s


def strip_markers(text: str) -> str:
    """剥离 **所有** ``[[...]]`` 舞台标记（tone / mood / 未知标记），只留正文。

    显示层统一用它：情绪小调用的 ``[[mood:+0.1,+0.2,+0.1]]`` 绝不能混进聊天气泡，
    旧记忆里已经写进去的标记也要在出口擦掉。
    """
    if not text:
        return ""
    return _strip_tool_calls(_SINGLE_MOOD_RE.sub("", _MARKER_RE.sub("", str(text)))).strip()


def strip_non_tone_markers(text: str) -> str:
    """剥离 mood / 未知 ``[[...]]`` 标记，但**保留** ``[[tone:...]]`` 给 TTS / 语气词层。

    ``Agent.clean_reply`` 必须走这条：台词展示前由前端 / TTS 各自处理 tone，
    直接把 tone 也删掉会让语音语气标记失效。
    """
    if not text:
        return ""

    def _keep_tone(m):
        """``re.sub`` 的替换函数：是 ``[[tone:…]]`` 就原样留下，其余标记替换成空串。"""
        marker = m.group(0)
        return marker if _TONE_PREFIX_RE.match(marker) else ""

    return _strip_tool_calls(_SINGLE_MOOD_RE.sub("", _MARKER_RE.sub(_keep_tone, str(text)))).strip()


def extract_tone(text: str) -> tuple[str, str]:
    """剥离 ``[[tone:xxx]]`` → ``(tone, rest)``。

    只取**第一个**标记作为 tone；不在 ``sigh/cheer/proud`` 之内一律返回空串；但**所有**
    标记都要从正文里剥掉（未知标记也照删，防止被系统语音念出来）。
    """
    if not text:
        return "", ""
    m = TONE_RE.search(text)
    tone = m.group(1).lower() if m else ""
    rest = TONE_RE.sub("", text).strip()
    if tone not in ("sigh", "cheer", "proud"):
        tone = ""
    return tone, rest


def _has_word(s: str) -> bool:
    """这段文本里是否含「实字」（非标点/空白）；纯标点碎片不值得单独送去合成。"""
    for ch in s:
        if ch not in _PUNCT_ONLY:
            return True
    return False


def split_sentences(text: str) -> list[str]:
    """按句末终止符切分并过滤空句；纯标点碎片并回上一句（如「。。。」），不单独成句。"""
    out: list[str] = []
    for part in _SPLIT_RE.split(text or ""):
        s = part.strip()
        if s:
            out.append(s)
    # 纯标点碎片并回上一句（前端 TTSClient.gd:356-373 的同一规则）；
    # 前导碎片没有「上一句」可并，按前端语义丢弃——它本就不含可念内容。
    merged: list[str] = []
    for p in out:
        if _has_word(p):
            merged.append(p)
        elif merged:
            merged[-1] += p
    if not merged:
        return out                       # 整段皆纯标点：保留原样，交由上层决定
    return merged


def chunk_for_synthesis(text: str, max_chars: int = 100) -> list[str]:
    """把文本合并成适合单次合成的块：相邻短句拼到 ``max_chars`` 为止。

    超过 ``max_chars`` 的长句先按标点软切、再按长度硬切，保证**任何输入下**
    ``len(chunk) <= max_chars``（T1）。
    """
    limit = int(max_chars)
    if limit < 1:
        limit = 1        # max_chars<=0 时「每块 <= max_chars」对非空文本不可满足，钳到 1（T9⑤）
    sents = split_sentences(text)
    if not sents and text:
        sents = [text]                    # 全是空白/纯空句：按原文兜底，但仍守住长度上限
    chunks: list[str] = []
    cur = ""
    for sent in sents:
        pieces = _hard_split(sent, limit) if len(sent) > limit else [sent]
        for p in pieces:
            if cur == "":
                cur = p
            elif len(cur) + len(p) <= limit:
                cur += p
            else:
                chunks.append(cur)
                cur = p
    if cur:
        chunks.append(cur)
    if not chunks:
        chunks.append("")
    return chunks


def _last_break(buf: str):
    """返回 ``buf`` 中最后一个标点之后的位置（标点归左段）；找不到返回 ``None``。"""
    for i in range(len(buf) - 1, -1, -1):
        if buf[i] in _SOFT_BREAKS:
            return i + 1
    return None


def _hard_split(s: str, limit: int) -> list[str]:
    """把超过 ``limit`` 的长句切成每段 <= ``limit``：优先在标点处断，断不了就硬断。"""
    out: list[str] = []
    buf = ""
    for ch in s:
        buf += ch
        if len(buf) >= limit:
            cut = _last_break(buf)
            if cut is None:
                cut = len(buf)
            out.append(buf[:cut])
            buf = buf[cut:]
    if buf:
        out.append(buf)
    return out

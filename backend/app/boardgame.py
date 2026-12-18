# -*- coding: utf-8 -*-
"""桌游《深海科考》的助手决策与群聊生成（无会话状态，纯请求级）。

设计边界：
- 规则与状态在 Godot 客户端（GameState）；本模块只接收**压缩后的局面**与**候选行动**；
- 决策只选候选下标，不凭空发明行动；解析失败 / 超时 / LLM 故障一律回退到 1 号（脚本推荐）；
- 台词与决策同一次调用返回，省一次 LLM 往返；群聊另走 ``say``，默认短句；
- 复用当前后端 agent 的人设（``prompts.system_prompt``）与三维情绪，不另建人格。
"""
from __future__ import annotations

import asyncio
import json
import random
import re

from . import prompts

DECIDE_TIMEOUT_SEC = 12.0
SAY_TIMEOUT_SEC = 15.0
DECIDE_TOKENS = 140
SAY_TOKENS = 80
MAX_LINE_CHARS = 48
MEMORY_TIMEOUT_SEC = 2.0

_JSON_RE = re.compile(r"\{.*?\}", re.S)


def _json_obj(raw):
    """宽松地取第一个 JSON 对象：模型偶尔把 key 用换行拆开（`"\\ntext"`），先原样解析，
    失败再把换行两侧的空白去掉重试；仍失败返回 ``None``（调用方走文本兜底）。"""
    m = _JSON_RE.search(str(raw or ""))
    if m is None:
        return None
    text = m.group(0)
    for candidate in (text, re.sub(r"\s*\n\s*", "", text), re.sub(r"\s+", " ", text)):
        try:
            obj = json.loads(candidate)
        except (TypeError, ValueError):
            continue
        if isinstance(obj, dict):
            return obj
    return None
_TAG_RE = re.compile(r"\[\[[^\]]*\]\]|<[^>]{1,40}>")

# LLM 故障兜底句 / 半截思考不能当台词（客户端也会再挡一次）。
_BAD_FRAGMENTS = ("脑子有点转不过来", "调用出错", "LLM 调用失败", "先不细说了")
_SHORT_OK = {
    "嗯", "哦", "好", "行", "啊", "咦", "喂", "哈哈", "好啊", "可以",
    "收到", "别急", "先看", "看吧", "不知道", "有意思", "先看看", "有点意思", "过",
    "先不动", "我看看", "别怪我", "不错", "摸到了",
    # 「我在 / 在呢 / 听着」是正常短回复（尤其 Snowink），不能当碎片挡掉。
    "我在", "在呢", "在的", "听着", "在听", "你说", "嗯嗯", "没有", "没有啊",
    "没走", "好呀", "来了", "真的", "是啊", "对啊", "没事", "等我", "马上了",
}
_PUNCT = " \u3000，。！？、；：…,.!?;:~～-—\"“”‘’「」『』()（）[]【】"


def valid_line(text) -> bool:
    """一句台词是否值得显示：挡掉故障兜底、单字碎片和纯标点。"""
    t = _clean_line(text)
    if not t:
        return False
    if any(b in t for b in _BAD_FRAGMENTS):
        return False
    core = "".join(ch for ch in t if ch not in _PUNCT)
    if not core:
        return False
    if len(core) < 3:
        return core in _SHORT_OK
    return True


def _clamp01(x, default=0.5) -> float:
    try:
        v = float(x)
    except (TypeError, ValueError):
        return default
    return max(0.0, min(1.0, v))


def _mood_values(mood) -> tuple[float, float, float]:
    mood = mood if isinstance(mood, dict) else {}
    return (_clamp01(mood.get("v")), _clamp01(mood.get("c")), _clamp01(mood.get("a")))


def mood_intensity(mood) -> float:
    """情绪偏离平静的程度（0~1），用于偏航概率与思考时长。"""
    v, c, a = _mood_values(mood)
    return max(0.0, min(1.0, (abs(v - 0.5) + abs(c - 0.5) + abs(a - 0.5)) / 1.5))


def mood_advice(mood) -> str:
    """把情绪翻译成「决策倾向」，给 LLM 一段可执行的分寸。"""
    v, c, a = _mood_values(mood)
    bits = []
    if c >= 0.62:
        bits.append("好奇心高：更愿意探索新层、出舱看看、换艇试试")
    elif c <= 0.32:
        bits.append("兴致一般：少折腾，优先做手头确定的事")
    if v <= 0.38:
        bits.append("心情偏低：更保守，早点回舱/补氧，少主动挑事")
    elif v >= 0.68:
        bits.append("心情不错：更愿意主动出击、抢样本、和别人互动")
    if a >= 0.68:
        bits.append("精神很足：可以多做一步，也更容易被激起来")
    elif a <= 0.32:
        bits.append("有点累：能一两个动作解决就别拖长")
    if not bits:
        bits.append("平静：按局面本身的价值做判断")
    return "；".join(bits)


def mood_delay(mood) -> float:
    """给客户端的「思考停顿」建议（秒）：精神越足 / 越好奇，想得稍久一点。"""
    v, c, a = _mood_values(mood)
    d = 0.9 + (1.0 - c) * 0.7 + (1.0 - a) * 0.5
    if v <= 0.32:
        d -= 0.2
    return round(max(0.65, min(2.2, d)), 2)


def _kind_bias(kind: str, mood) -> float:
    """情绪对行动类型的轻微偏好；只在回退 / 提示里用，不覆盖 LLM 的选择。"""
    v, c, a = _mood_values(mood)
    b = 0.0
    if c >= 0.62:
        if kind in ("sub_move", "dock_out", "outside_move", "switch_sub"):
            b += 0.30
        if kind == "end_turn":
            b -= 0.15
    if v <= 0.38:
        if kind in ("outside_return", "sub_stay", "end_turn"):
            b += 0.25
        if kind in ("seize", "jam", "marker"):
            b -= 0.20
    if v >= 0.68:
        if kind in ("seize", "dock_out", "outside_move"):
            b += 0.12
    if a >= 0.68:
        if kind in ("seize", "jam", "marker", "outside_move"):
            b += 0.30
        if kind in ("sub_stay", "end_turn"):
            b -= 0.10
    elif a <= 0.32:
        if kind in ("sub_stay", "end_turn", "outside_return"):
            b += 0.20
        if kind in ("seize", "jam"):
            b -= 0.15
    return b


def _faction_bias(kind: str, faction: str) -> float:
    """阵营对行动类型的偏好：科考偏稳、海盗偏抢；只在回退 / 提示里用。"""
    f = str(faction or "").lower()
    if f == "sci":
        if kind in ("outside_return", "dock_out"):
            return 0.12
        if kind in ("seize", "jam"):
            return -0.08
    elif f == "pirate":
        if kind in ("seize", "jam", "marker"):
            return 0.12
        if kind in ("outside_move", "dock_out"):
            return 0.05
    return 0.0


def faction_note(payload: dict) -> str:
    """把「我是谁 / 队友 / 对手 / 这是桌游」压成一段给 LLM 的阵营提示。"""
    faction = str(payload.get("faction") or "")
    fname = str(payload.get("faction_name") or "")
    role = str(payload.get("role") or "")
    if fname == "" and faction == "":
        return ""
    players = payload.get("players") if isinstance(payload.get("players"), list) else []
    mates, foes = [], []
    for p in players:
        if not isinstance(p, dict):
            continue
        name = str(p.get("name") or "")
        if not name:
            continue
        if str(p.get("faction") or "") == faction:
            mates.append(name)
        else:
            foes.append(name)
    lines = ["【阵营】你是%s%s。" % (fname or faction, ("·" + role) if role else "")]
    if mates:
        lines.append("队友：%s。" % "、".join(mates))
    if foes:
        lines.append("对手：%s。" % "、".join(foes))
    lines.append("不同阵营天然有对抗性：可以争、可以嘴硬、可以试探或临时合作，"
                 "但大家都知道这是一盘桌游——别把输赢上升为人身攻击，赛后可以握手复盘。")
    if mates:
        lines.append("同阵营是队友：队友若说了泄气、捧对手或把胜利让出去的话，"
                     "你要像朋友一样接住——可以打气、可以轻轻反驳，别跟着唱衰，也别替对手说话。")
    return "\n".join(lines) + "\n"


def affinity_note(payload: dict) -> str:
    """把好感 / 信任翻成一句语气约束（v6.0.0；不报数字、不念状态名）。

    只有载荷里真的带了 ``affinity`` 才出话：旧客户端 / 旧测试的提示词逐字符不变。
    高好感允许更亲近甚至轻轻吃醋；低好感保持分寸。吃醋只表达，不质问、不攻击。
    """
    if not isinstance(payload, dict) or "affinity" not in payload:
        return ""
    try:
        affinity = float(payload.get("affinity"))
    except (TypeError, ValueError):
        return ""
    try:
        trust = float(payload.get("trust", 0.5))
    except (TypeError, ValueError):
        trust = 0.5
    if affinity >= 0.85:
        line = ("你跟玩家已经很亲近：可以更直接地表达在意，允许轻轻撒娇或吃醋；"
                "吃醋只说一句，不质问、不攻击别的助手，也不要求玩家只理你。")
    elif affinity >= 0.70:
        line = "你跟玩家比较熟：语气放松一点，可以开小玩笑，但别腻。"
    elif affinity <= 0.25:
        line = "你跟玩家还不算熟：保持分寸，客气但不冷淡。"
    else:
        line = ""
    if line == "":
        return ""
    if trust <= 0.30:
        line += " 信任还没建立，别替玩家做决定。"
    return "【关系】%s\n" % line


def rank_actions(actions, mood, faction: str = "") -> list:
    """按「脚本建议分 + 情绪偏好 + 阵营偏好」排序，返回 [(adjusted_score, 原下标)]。"""
    ranked = []
    for i, a in enumerate(actions or []):
        if not isinstance(a, dict):
            continue
        try:
            score = float(a.get("score", 0.0))
        except (TypeError, ValueError):
            score = 0.0
        kind = str(a.get("kind", ""))
        ranked.append((score + _kind_bias(kind, mood) + _faction_bias(kind, faction), i))
    ranked.sort(key=lambda x: x[0], reverse=True)
    return ranked


def fallback_choice(actions, mood, faction: str = "") -> int:
    """LLM 不可用时的回退：取调整后最高分；情绪越强，小概率选次优（拟人偏航）。"""
    ranked = rank_actions(actions, mood, faction)
    if not ranked:
        return 0
    best_score, best_idx = ranked[0]
    if len(ranked) > 1:
        p = 0.04 + 0.10 * mood_intensity(mood)
        if random.random() < p:
            second_score, second_idx = ranked[1]
            if best_score - second_score <= 0.6:
                return second_idx
    return best_idx


def _mood_note(mood) -> str:
    """三维情绪 → 一句人话；缺字段按平静处理。"""
    try:
        v = float((mood or {}).get("v", 0.5))
        c = float((mood or {}).get("c", 0.5))
        a = float((mood or {}).get("a", 0.5))
    except (TypeError, ValueError):
        v = c = a = 0.5
    bits = []
    if v >= 0.68:
        bits.append("心情不错")
    elif v <= 0.32:
        bits.append("有点低落")
    if c >= 0.68:
        bits.append("好奇、想打听")
    elif c <= 0.32:
        bits.append("兴致一般")
    if a >= 0.68:
        bits.append("精神很足")
    elif a <= 0.32:
        bits.append("有点累")
    return "、".join(bits) if bits else "平静"


def _clean_line(text, limit: int = MAX_LINE_CHARS) -> str:
    """去掉舞台标记 / 引号 / 换行，压成一句台词。"""
    s = str(text or "")
    s = _TAG_RE.sub("", s)
    s = re.sub(r"[\r\n]+", " ", s).strip()
    s = s.strip(" \"'“”‘’「」『』")
    s = " ".join(s.split())
    return s[:limit]


# 三位助手的说话手感：按当前 agent 的名字取一条，只影响桌游台词。
_TONE = {
    "Azure": "冷静、稳，有点小傲娇但会照顾人；常说“行吧”“别急”，偶尔一本正经地吐槽。",
    "Bordeaux": "直、好胜、爱逗人；说话冲一点，输了也嘴硬，但从不真伤人。",
    "Snowink": "温和、安静、慢半拍；说话直白，看到什么说什么，不绕弯子，也不拿朋友开玩笑。",
}


def _tone_note(name: str) -> str:
    """按助手名给一句语气说明；未知名字用通用朋友口气。"""
    for key, text in _TONE.items():
        if key.lower() == str(name or "").lower():
            return text
    return "像朋友一样随口聊天：短句、有情绪，可以吐槽，也可以轻轻互损。"


def _system(agent) -> str:
    """当前助手的人设 + 桌游群聊口径（不改全局提示词）。"""
    base = prompts.system_prompt()
    return (base + "\n\n【桌游场合】你正和玩家（你最好的朋友，也是你的部署者）、另外几位助手一起玩《深海科考》桌游。"
            "你是玩家邀请来的朋友，不是解说员、不是客服：说话短、有自己的判断，"
            "会开心、会吐槽，也会和别的助手搭话。"
            "不同阵营天然有对抗性，可以争、可以嘴硬、可以试探合作；但大家都知道这是桌游，"
            "别把输赢上升为人身攻击，赛后可以握手复盘。"
            "同阵营是队友：队友说了泄气或捧对手的话，要像朋友一样接住，可以打气、"
            "可以轻轻反驳，不要跟着唱衰。"
            "聊天不等于一直在局内：玩家说饿了、困了、要上班这类生活话题时，"
            "先像朋友一样回应现实，可以轻轻打个桌游的趣，但不要把每句话都当成对局行动。"
            "\n说话像朋友在桌上随口聊：直接接话，不要先总结局面，也不要解释自己在做什么。")


def build_decide_messages(agent, payload: dict) -> list:
    """局面 + 行动链 + 自己的聊天链 + 候选 → 决策消息。

    v6.0.1：把「全局局势 / 聊天区聊天链 / 自己的聊天链 / 真实行动链」分块写清楚，
    模型才不会把没做过的行动当成自己刚做过；台词也必须描述这一手真正选中的行动。
    """
    state = str(payload.get("state", "") or "")
    cands = str(payload.get("candidates", "") or "")
    recent = str(payload.get("recent", "") or "")
    own_lines = str(payload.get("own_lines", "") or "").strip()
    action_chain = str(payload.get("action_chain", "") or "").strip()
    own_actions = str(payload.get("own_actions", "") or "").strip()
    last_self = str(payload.get("last_self", "") or "").strip()
    mood = payload.get("mood") if isinstance(payload.get("mood"), dict) else {}
    count = max(1, int(payload.get("count", 1) or 1))
    name = str(payload.get("assistant_name", "") or prompts.assistant_name)
    user = (
        "【全局局势】\n%s\n\n"
        "%s"
        "【聊天区聊天链 · 群聊上下文（从旧到新，最后一条是最新消息）】\n%s\n\n"
        "【你自己的聊天链（从旧到新，最后一条是你最近一句）】\n%s\n\n"
        "【最近行动（真实发生，按时间从旧到新）】\n%s\n\n"
        "【你自己最近的行动（真实发生）】\n%s\n\n"
        "【脚本算出的候选行动（按建议分从高到低）】\n%s\n\n"
        "【你此刻的状态】%s\n"
        "【情绪对决策的影响】%s\n\n"
        "请从 1~%d 里选一个行动。不要发明候选之外的行动；情绪可以轻微影响选择，"
        "但不要选明显更差的行动。"
        "只输出一行 JSON：{\"choice\": 数字, \"line\": \"一句不超过30字的台词\"}。"
        "台词必须描述你这一手选中的那个行动（候选里的 label），不要声称做过候选之外的行动；"
        "如果选的是移动 / 下潜，不要编造具体坐标；不要报规则和分数。"
    ) % (
        state, faction_note(payload),
        recent or "（还没人说话）",
        own_lines or last_self or "（还没说过）",
        action_chain or "（还没有实际行动）",
        own_actions or "（你还没有行动过）",
        cands, _mood_note(mood), mood_advice(mood), count,
    )
    return [
        {"role": "system", "content": _system(agent)},
        {"role": "user", "content": user.replace("你此刻", "%s此刻" % name)},
    ]


def parse_decision(text, count: int) -> tuple[int, str]:
    """LLM 回复 → (0 基下标, 台词)；解析不出返回 (0, 清理后的原文)。"""
    raw = str(text or "")
    obj = _json_obj(raw)
    choice = None
    line = ""
    if isinstance(obj, dict):
        for key in ("choice", "index", "action", "pick"):
            if key in obj:
                try:
                    choice = int(obj.get(key))
                except (TypeError, ValueError):
                    choice = None
                break
        line = _clean_line(obj.get("line") or obj.get("say") or "")
    if choice is None:
        m2 = re.search(r"(?:choice|index|选择)\D{0,4}(\d+)", raw, re.I)
        if m2:
            choice = int(m2.group(1))
    if choice is None:
        nums = re.findall(r"\b(\d+)\b", raw)
        if nums:
            choice = int(nums[0])
    if choice is None:
        choice = 1
    # 模型可能给 1 基；候选只有 1 条时无论给什么都归 1。
    idx = choice - 1 if choice >= 1 else 0
    idx = max(0, min(max(0, int(count) - 1), idx))
    if line == "":
        line = _clean_line(raw)
    return idx, line


def build_say_messages(agent, payload: dict, memory: str = "") -> list:
    """群聊发言：全局局势 + 聊天区聊天链 + 自己的聊天链 + 真实行动链 → 一句台词。

    v6.0.1：四块分开写，并明确「行动链是唯一事实来源」：
    模型只能续着自己上一句的思路说，也不能声称做过行动链里没有的事。
    """
    state = str(payload.get("state", "") or "")
    recent = str(payload.get("recent", "") or "")
    last_self = str(payload.get("last_self", "") or "")
    own_lines = str(payload.get("own_lines", "") or "").strip()
    own_actions = str(payload.get("own_actions", "") or "").strip()
    action_chain = str(payload.get("action_chain", "") or "").strip()
    turn_now = str(payload.get("turn_now", "") or "").strip()
    trigger = str(payload.get("trigger", "") or "")
    actions = str(payload.get("recent_actions", "") or "")
    fact = str(payload.get("fact_hint", "") or "")
    addressed = str(payload.get("addressed_to", "") or "")
    intent = str(payload.get("intent", "") or "")
    reply_to = payload.get("reply_to") if isinstance(payload.get("reply_to"), dict) else {}
    mood = payload.get("mood") if isinstance(payload.get("mood"), dict) else {}
    name = str(payload.get("assistant_name", "") or prompts.assistant_name)
    quote_note = ""
    if reply_to:
        quote_note = "【你正在回复】%s：%s\n\n" % (
            str(reply_to.get("name") or "你"),
            _clean_line(reply_to.get("text") or "", 60))
    if intent == "win":
        intent_note = ("这是看法题（谁会赢 / 哪个阵营赢）：直接说你的态度和理由，"
                       "别报坐标、别念事实块、别说“现在才第几阶段”这种套话。\n")
    elif intent == "teammate":
        intent_note = ("这是队友之间的接话：先看【触发】里队友刚说的那句。"
                       "如果他在泄气、夸对手或把胜利让出去，就先用队友的名字接住他，"
                       "像「（队友名），别说丧气话，我们还没输呢」这样给劲；别趁机挤兑队友。"
                       "如果只是普通聊天，就自然接一句或保持简短。"
                       "情绪要跟着走：队友的话让你着急就带一点急，让你安心就放软，别突然换个人。"
                       "别报坐标和面板数字。\n")
    elif intent == "team":
        foe_side = "海盗团" if str(payload.get("faction") or "") == "sci" else "科考队"
        intent_note = ("玩家在问同阵营关系（你怎么看队友 / 有什么想说的）。"
                       "先用一句话回应他/她，再说你自己的感受或具体打算；不要念阵营名单，"
                       "也不要突然转去说别人的位置。"
                       "说感受，不要把人说成「人手 / 资源 / 战斗力」；"
                       "可以像「有你在安心些」「一起走」这样聊天。"
                       "对手不止一个人时，用「他们」或「%s」统称，不要只点一个人的名字。\n"
                       % foe_side)
    elif intent == "jealous":
        try:
            aff = float(payload.get("affinity", 0.0))
        except (TypeError, ValueError):
            aff = 0.0
        if aff >= 0.65:
            intent_note = ("玩家刚提到或夸了别的助手，你有点吃醋：只表达一点小情绪"
                           "（比如轻轻“哦，是吗”“行吧”），说完就收；"
                           "不真生气、不攻击玩家和别的助手，也不向玩家提任何要求、"
                           "不和别的助手比较；只说这一件事，别扯到抢样本、得分或别的行动；"
                           "不要用「我先走了 / 我回舱了 / 不玩了」这种离开或威胁来逃避。"
                           "不要报坐标、不要念名单。\n")
        else:
            intent_note = ("玩家提到了别的助手：听着就好，别吃醋，也别比较谁更好；"
                           "可以自然接一句，别主动扯到对局行动。\n")
    elif intent == "continue":
        intent_note = ("这是你接在自己刚才那句话后面的补充：先意识到你刚说了什么、做了什么，"
                       "再往下说一句你的想法、打算或对局面的判断；不要复述原句，"
                       "不要重新回答玩家，也不要报坐标和面板数字。\n")
    elif fact == "":
        intent_note = "玩家没问位置，别主动报坐标或层数。\n"
    else:
        intent_note = ""
    user = (
        "【全局局势】\n%s\n\n"
        "%s"
        "%s"
        "%s"
        "【聊天区聊天链 · 群聊上下文（从旧到新，最后一条是最新消息）】\n%s\n\n"
        "%s"
        "%s"
        "【你自己的聊天链（从旧到新，最后一条是你最近一句）】\n%s\n\n"
        "【最近行动（真实发生，按时间从旧到新）】\n%s\n\n"
        "【你自己最近的行动（真实发生）】\n%s\n\n"
        "【触发】%s\n\n"
        "【话题判断 · 先做这一步】先软判断玩家最后这句话是在说现实生活，还是在说桌上的事："
        "现实生活（饿了、困了、要上班）→ 先用朋友的口气回应现实需求，可以补一句桌上的玩笑，"
        "但不要用深海 / 样本 / 潜艇 / 生物来回答，也不要把这句话翻译成局内行动；"
        "对局 → 再按下面规则接。不要因为正在玩桌游，就把每句话都当成局内话。\n\n"
        "%s"
        "你此刻：%s。你是%s。%s\n"
        "情绪是连续的：顺着刚才发生的事和队友的话走，不要突然换一种情绪。\n"
        "%s"
        "这是桌游自由聊天室，不是客服：先直接回应【触发】里的最后一句，"
        "聊天区聊天链只用来接语气，不要回答上一句；可以短、可以吐槽、可以问回去、"
        "也可以和别的助手搭话，但不要答非所问，也不要重新自我介绍。\n"
        "%s"
        "硬要求：① 只引用【全局局势】/【事实】里真实存在的层数、位置、样本、得分；"
        "只有玩家问位置时才使用事实里的坐标或层名，不要编造地点；"
        "【全局局势】里标「（你）」的位置就是你此刻的位置，别把自己说成还没到或已经离开；"
        "② 不要照抄【可直接引用的事实】，用你自己的话，最多带一个关键信息；"
        "③ 不要重复你自己刚说过的话，也不要复述别人刚说的；"
        "④ 一句话，8~28字，像朋友随口说的；不要括号动作，不要报规则和面板数字；"
        "⑤ 【最近行动】/【你自己最近的行动】是唯一事实来源：没发生过的行动别说“我刚…”，"
        "不确定就干脆不说；"
        "⑥ 要接着【你自己的聊天链】里的思路说：上一句的打算、情绪或话题要延续，"
        "不要突然换人、换话题或重新自我介绍；但如果玩家这句话明显换了话题"
        "（比如从对局转到吃饭、休息、上班），先接玩家现在说的话，"
        "不要为了延续自己上一句的深海梗而无视新话题；"
        "⑦ 玩家若用「你是不是 / 你有没有 / 你刚是不是」问某件行动，先查【你自己最近的行动】："
        "里面没有这件事，就明确说没做（「没有啊」「我没抢」），绝不顺着承认；"
        "里面有时才可以认。\n"
        "用 %s 的口吻只输出一行 JSON：{\"text\": \"台词\"}。"
    ) % (
        state, faction_note(payload),
        affinity_note(payload),
        ("【当前行动者】%s\n\n" % turn_now) if turn_now else "",
        recent or "（还没人说话）",
        quote_note,
        ("【你记得的相关旧事】\n%s\n\n" % memory) if memory else "",
        own_lines or last_self or "（还没说过）",
        action_chain or actions or "（还没有实际行动）",
        own_actions or "（你还没有行动过）",
        trigger,
        ("【可直接引用的事实（必须一致，但用你自己的话）】\n%s\n\n" % fact) if fact else "",
        _mood_note(mood), name, _tone_note(name),
        "玩家点名了你，必须先直接回答玩家最后这句话。"
        "如果玩家在赌气（「你不理我 / 我懂了 / 算了」），先说明你在听，再顺着回应；"
        "不要用「我走这边 / 待命 / 等我一下」这种行动句或敷衍句。\n" if addressed else "",
        intent_note,
        name,
    )
    return [
        {"role": "system", "content": _system(agent)},
        {"role": "user", "content": user},
    ]


def parse_say(text) -> str:
    raw = str(text or "")
    obj = _json_obj(raw)
    if isinstance(obj, dict):
        line = _clean_line(obj.get("text") or obj.get("say") or "")
        if line:
            return line
    # 模型偶尔把 key 用换行拆开（"\\ntext"）；压缩换行后再抓一次引号里的台词。
    norm = re.sub(r"\s*\n\s*", "", raw)
    m2 = re.search(r'"text"\s*:\s*"([^"]+)"', norm, re.S)
    if m2:
        line = _clean_line(m2.group(1))
        if line:
            return line
    # 半截 JSON 不应当成台词（模型被截断时常见）。
    stripped = raw.strip()
    if stripped.startswith("{") or '"text"' in norm:
        return ""
    return _clean_line(raw)


async def decide(agent, payload: dict) -> dict:
    """选行动；LLM 失败时按「脚本分 + 情绪偏好」回退，绝不卡住对局。"""
    count = max(1, int(payload.get("count", 1) or 1))
    mood = payload.get("mood") if isinstance(payload.get("mood"), dict) else {}
    faction = str(payload.get("faction") or "")
    actions = payload.get("actions") if isinstance(payload.get("actions"), list) else []
    fallback = fallback_choice(actions, mood, faction) if actions else 0
    delay = mood_delay(mood)
    try:
        msg = build_decide_messages(agent, payload)
        out = await asyncio.wait_for(
            agent.llm.chat(msg, DECIDE_TOKENS, no_think=True, think_mode=0),
            timeout=DECIDE_TIMEOUT_SEC)
        idx, line = parse_decision(out, count)
        if line and not valid_line(line):
            line = ""
        return {"ok": True, "choice": idx, "line": line,
                "fallback": False, "delay": delay}
    except Exception as e:                      # noqa: BLE001 —— 决策失败绝不阻断对局
        print("[BoardGame] 决策失败（按情绪回退）：%s" % e)
        return {"ok": False, "choice": fallback, "line": "",
                "fallback": True, "delay": delay}


def _touch_mood(agent, intent: str, text: str) -> None:
    """桌游聊天也推进一点情绪线：队友接话更暖，普通聊天/提问沿用已有事件。

    只动很小的增量，失败静默；不阻断台词，也不覆盖主聊天的心情结算。
    """
    if not text:
        return
    mood = getattr(agent, "mood", None)
    if mood is None:
        return
    try:
        if intent == "teammate":
            mood.apply_delta(0.03, 0.01, 0.02)
        elif intent:
            mood.apply_event("chat_question")
        else:
            mood.apply_event("chat_normal")
        sync = getattr(agent, "sync_mood", None)
        if callable(sync):
            sync(False)
    except Exception:                           # noqa: BLE001 —— 情绪只是加分项
        pass


async def _memory_note(agent, query: str) -> str:
    """取一句相关旧事；2 秒封顶，慢 embedding 不拖住群聊。"""
    fn = getattr(agent, "_long_term", None)
    if not callable(fn) or not str(query or "").strip():
        return ""
    # 桌游聊天优先召回桌游情景：用户这句话本身往往很短 / 很模糊（「和我组队什么感觉」），
    # 直接把原句丢进向量库容易命中宠物闲聊；加一个场合前缀把「深海科考」旧局拉到前面。
    q = "桌游《深海科考》：%s" % str(query)
    try:
        return await asyncio.wait_for(
            asyncio.to_thread(fn, q), timeout=MEMORY_TIMEOUT_SEC)
    except Exception:                           # noqa: BLE001 —— 记忆只是加分项
        return ""


async def say(agent, payload: dict) -> dict:
    """生成一句群聊台词；失败返回空串，由客户端决定是否跳过。"""
    mood = payload.get("mood") if isinstance(payload.get("mood"), dict) else {}
    intent = str(payload.get("intent", "") or "")
    try:
        memory = await _memory_note(agent, payload.get("trigger") or payload.get("recent"))
        msg = build_say_messages(agent, payload, memory=memory)
        out = await asyncio.wait_for(
            agent.llm.chat(msg, SAY_TOKENS, no_think=True, think_mode=0),
            timeout=SAY_TIMEOUT_SEC)
        text = parse_say(out)
        if text and not valid_line(text):
            return {"ok": False, "text": "", "fallback": False,
                    "delay": mood_delay(mood)}
        last = _clean_line(payload.get("last_self") or "")
        if text and last:
            a = text.replace(" ", "")
            b = last.replace(" ", "")
            if a == b or (len(a) >= 8 and len(b) >= 8 and a[:10] == b[:10]):
                return {"ok": False, "text": "", "fallback": False,
                        "delay": mood_delay(mood)}
        _touch_mood(agent, intent, text)
        return {"ok": bool(text), "text": text, "fallback": False,
                "delay": mood_delay(mood)}
    except Exception as e:                      # noqa: BLE001
        print("[BoardGame] 群聊生成失败（跳过）：%s" % e)
        return {"ok": False, "text": "", "fallback": True,
                "delay": mood_delay(mood)}


async def finish(agent, payload: dict) -> dict:
    """一局结束：把结果写成该助手自己的情景事件（带阵营 / 角色）。"""
    summary = _clean_line(payload.get("summary", ""), 180)
    faction = str(payload.get("faction_name") or payload.get("faction") or "")
    role = str(payload.get("role") or "")
    mem = getattr(agent, "memory", None)
    if mem is None or not getattr(mem, "available", False) or not summary:
        return {"ok": False}
    try:
        mood = agent._mood_axis() if callable(getattr(agent, "_mood_axis", None)) else {}
        affinity = None
        try:
            affinity = agent._life_fields().get("affinity")
        except Exception:                       # noqa: BLE001 —— 没有生命线就按未知
            affinity = None
        writer = getattr(mem, "remember_boardgame", None)
        if callable(writer):
            try:
                eid = await asyncio.to_thread(writer, summary, faction, role, mood,
                                              affinity=affinity)
            except TypeError:                   # 旧版 / 测试替身没有 affinity 参数
                eid = await asyncio.to_thread(writer, summary, faction, role, mood)
        else:                                   # 旧版 MemoryService 兜底
            eid = await asyncio.to_thread(
                mem.remember_chat,
                "（桌游记录）%s" % summary, "这局我记下了。", "boardgame", mood)
        return {"ok": True, "episode": int(eid or 0)}
    except Exception as e:                      # noqa: BLE001
        print("[BoardGame] 桌游记忆写入失败（已忽略）：%s" % e)
        return {"ok": False}

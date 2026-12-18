"""记忆的情绪语义（v4.3.0）：二维情绪矩阵、标签、相似度与"事实变更"线索。

这一层是**纯逻辑**：不读库、不碰时钟、不调用模型。存储（``memory.py``）只负责把
``(valence, arousal)`` 两列与标签写进去，召回时再用这里的相似度做排序；人格化语言
（``persona.py``）与日程事实（``schedule_facts.py``）各自复用同一套阈值，避免三处
各写一份数字。

二维矩阵取 **愉悦度 valence × 唤醒度 arousal**（都 0~1，3×3 九格）：
它是情绪记忆最稳定、也最容易和语言语速/句长对应起来的两轴。三维情绪里的
好奇心仍留在 ``mood`` 元数据里，但不参与「记忆当时的情绪」标签。
"""
# 【跨文件】上游：memory.py ｜ 下游：— ｜ 总览：docs/PROJECT_MAP.md



import json
import math

BAND_LO = 1.0 / 3.0
BAND_HI = 2.0 / 3.0

# 3×3 标签：行 = 愉悦度 低/中/高，列 = 唤醒度 低/中/高
MOOD_2D_LABELS = (
    ("低落", "不安", "焦躁"),
    ("淡然", "平静", "振奋"),
    ("惬意", "开心", "兴奋"),
)

# 召回排序时情绪相似度的权重：语义相似度仍是主项（0.75），情绪只做偏置。
# v4.3.1：权重不再是固定 0.25，而是随「当前情绪偏离基线」放大（上限 0.40）——
# 心境一致性效应在情绪越强时越明显，但绝不让情绪盖过语义。
EMOTION_RANK_BASE = 0.25
EMOTION_RANK_MAX = 0.40
EMOTION_RANK_GAIN = 0.20          # 每 1.0 的基线偏离（两轴平均绝对差）增加的权重
# 与 emotion.BASELINE 同一组「平静」数值（这里不 import emotion，避免纯逻辑层反向依赖）
MOOD_BASELINE_2D = (0.58, 0.30)

# v4.4.0（参考 MATE 的 somatic marker）：编码时的情感电荷是记忆自身的属性，
# 与「当前情绪是否相似」分开。它只作为第三项弱信号，权重远小于语义与情绪。
SOMATIC_RANK_WEIGHT = 0.10
SOMATIC_WEIGHT_MAX = 0.12
SOMATIC_BASE = (0.50, 0.50)       # 电荷零点：二维情绪中点的「无标记」状态
# 巩固分低于该阈值的记忆仍可召回，但会吃一个很小的保留惩罚（不删除）。
RETENTION_LOW = 0.35
RETENTION_PENALTY = 0.05

# 「事实变更」线索：出现这些词时，旧记忆可能与新事实冲突（供上层决定是否 supersede）
_CHANGE_WORDS = (
    "取消", "撤掉", "删掉", "去掉", "退掉", "退了", "不去了", "不吃了", "不做了",
    "不开了", "不参加了", "改成", "改到", "换成", "搬到", "搬家", "不再", "以后不",
    "现在住", "现在用", "已经结束", "已经退",
)


def _clamp01(x):
    """``0..1`` 内的有限浮点，否则 ``None``——与 ``persona._clamp01`` 的差别是这里**报「不知道」**
    而不是退 0：情绪维度缺失时上层要能区分「中性」和「没数据」（见 ``band`` 返回 -1）。

    **跨文件**：``band`` / ``somatic_charge`` / ``blended_rank`` 共用；``memory.py`` 的
    ``recall`` 依赖这个语义判断「这条旧记忆有没有情绪信息」。
    """
    try:
        v = float(x)
    except (TypeError, ValueError, OverflowError):
        return None
    if not math.isfinite(v) or v < 0.0 or v > 1.0:
        return None
    return v


def _as_dict(mood):
    """情绪载荷 → dict：直接给 dict 就用它，给 JSON 文本就解析，其它一律 ``{}``（不抛）。

    ``mood`` 在库里可能以 JSON 文本存（旧行），在内存里是 dict（``EmotionModel.info``）——
    本函数让上层不必关心来源形态。
    """
    if isinstance(mood, dict):
        return mood
    if isinstance(mood, str):
        try:
            got = json.loads(mood or "{}")
        except (TypeError, ValueError):
            return {}
        return got if isinstance(got, dict) else {}
    return {}


def band(x) -> int:
    """情绪值 → 低/中/高带（0/1/2）；脏值返回 -1（不猜）。"""
    v = _clamp01(x)
    if v is None:
        return -1
    if v < BAND_LO:
        return 0
    if v < BAND_HI:
        return 1
    return 2


def label_of(valence, arousal) -> str:
    """二维情绪矩阵 → 中文标签；任一维脏值返回空串。"""
    vb = band(valence)
    ab = band(arousal)
    if vb < 0 or ab < 0:
        return ""
    return MOOD_2D_LABELS[vb][ab]


def emotion_of_mood(mood):
    """从三维 mood 字典 / JSON 里提取二维情绪；缺维或脏值返回 ``None``。

    只认 ``v`` / ``a``：好奇心（``c``）不进入记忆标签，但仍会作为 meta 原样保留。
    """
    src = _as_dict(mood)
    v = _clamp01(src.get("v"))
    a = _clamp01(src.get("a"))
    if v is None or a is None:
        return None
    return {"v": v, "a": a, "tag": label_of(v, a)}


def emotion_affinity(mood, emo_v, emo_a):
    """当前情绪与记忆当时情绪的相似度（0~1）；任一未知返回 ``None``。

    距离用二维欧氏距离除以最大距离 ``sqrt(2)``，再取反：同格 ≈ 1，对角 ≈ 0。
    """
    cur = emotion_of_mood(mood)
    if cur is None:
        return None
    v = _clamp01(emo_v)
    a = _clamp01(emo_a)
    if v is None or a is None or v < 0.0 or a < 0.0:
        return None
    d = math.sqrt((cur["v"] - v) ** 2 + (cur["a"] - a) ** 2) / math.sqrt(2.0)
    return max(0.0, min(1.0, 1.0 - d))


def state_emotion_weight(mood, baseline=MOOD_BASELINE_2D, max_weight=EMOTION_RANK_MAX):
    """当前情绪偏离基线越远，情绪相似度在召回排序里的权重越大（0.25 → 上限 0.40）。

    基线附近仍是保守的 0.25；大起大落时最多 0.40，保证语义相关性不会被情绪吃掉。
    脏值 / 缺维一律退回基线权重。
    """
    cur = emotion_of_mood(mood)
    if cur is None:
        return EMOTION_RANK_BASE
    try:
        bv, ba = float(baseline[0]), float(baseline[1])
    except (TypeError, ValueError, IndexError):
        bv, ba = MOOD_BASELINE_2D
    deviation = (abs(cur["v"] - bv) + abs(cur["a"] - ba)) / 2.0
    w = EMOTION_RANK_BASE + EMOTION_RANK_GAIN * deviation
    try:
        cap = max(EMOTION_RANK_BASE, min(EMOTION_RANK_MAX, float(max_weight)))
    except (TypeError, ValueError):
        cap = EMOTION_RANK_MAX
    return max(EMOTION_RANK_BASE, min(cap, w))


def somatic_charge(emo_v, emo_a, base=SOMATIC_BASE):
    """编码时的情感电荷（0~1）：二维情绪离「无标记中点」越远，记忆越重。

    MATE / Damasio 的 somatic marker 思路：这是记忆**自身**的属性，不依赖当前心情。
    未知情绪（``-1`` / 脏值）返回 0.0——「不知道当时感受」不伪造成强烈电荷。
    """
    v = _clamp01(emo_v)
    a = _clamp01(emo_a)
    if v is None or a is None or v < 0.0 or a < 0.0:
        return 0.0
    try:
        bv, ba = float(base[0]), float(base[1])
    except (TypeError, ValueError, IndexError):
        bv, ba = SOMATIC_BASE
    return max(0.0, min(1.0, abs(v - bv) + abs(a - ba)))


def retention_penalty(meta):
    """低巩固分记忆的召回惩罚（加性、很小）；没有 ``salience`` 的旧记忆不罚。"""
    if not isinstance(meta, dict) or "salience" not in meta:
        return 0.0
    try:
        s = float(meta.get("salience"))
    except (TypeError, ValueError, OverflowError):
        return 0.0
    if not math.isfinite(s) or s < 0.0 or s > 1.0:
        return 0.0
    return -RETENTION_PENALTY if s < RETENTION_LOW else 0.0


def blended_rank(base_score, mood, emo_v, emo_a, weight=None, somatic=None,
                 somatic_weight=None):
    """召回排序分：语义分 + 情绪相似度 × w + 情感电荷 × w_s。

    - ``w`` 缺省由 :func:`state_emotion_weight` 按当前情绪动态给出（v4.3.1）；
      没有当前情绪时情绪项为 0，但**情感电荷仍然生效**（v4.4.0）；
    - ``somatic`` 缺省由 :func:`somatic_charge` 从记忆自身的二维情绪算；
    - 电荷权重是小项（默认 0.10，上限 0.12），保证语义差距远大于它时语义仍主导。
    返回 ``(rank, affinity_or_None)``。
    """
    try:
        base = float(base_score)
    except (TypeError, ValueError, OverflowError):
        base = 0.0
    aff = emotion_affinity(mood, emo_v, emo_a)
    if aff is None:
        emotion_part = 0.0
    else:
        try:
            w = float(weight) if weight is not None else state_emotion_weight(mood)
        except (TypeError, ValueError):
            w = EMOTION_RANK_BASE
        w = max(0.0, min(EMOTION_RANK_MAX, w))
        emotion_part = aff * w
    charge = somatic_charge(emo_v, emo_a) if somatic is None else _clamp01(somatic)
    if charge is None:
        charge = 0.0
    try:
        sw = float(somatic_weight) if somatic_weight is not None else SOMATIC_RANK_WEIGHT
    except (TypeError, ValueError):
        sw = SOMATIC_RANK_WEIGHT
    sw = max(0.0, min(SOMATIC_WEIGHT_MAX, sw))
    return base + emotion_part + charge * sw, aff


def has_change_cue(text) -> bool:
    """文本是否带「这件事变了 / 取消了」的语义线索（纯规则，不判断具体对象）。"""
    t = str(text or "")
    return any(w in t for w in _CHANGE_WORDS)


def day_key(ts):
    """本地日期键（YYYY-MM-DD）；脏值返回空串。给日程记忆做「同一天」比较用。"""
    import datetime
    try:
        return datetime.datetime.fromtimestamp(float(ts)).strftime("%Y-%m-%d")
    except (TypeError, ValueError, OverflowError, OSError):
        return ""

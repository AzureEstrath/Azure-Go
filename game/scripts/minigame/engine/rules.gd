class_name Rules
extends RefCounted
## HeartOfMariana 规则常量与牌面数据（v1.1.0 内容扩充版，便于日后集中调整）

# ---------- 基础常量 ----------
const LAYERS := ["透光层", "弱光层", "深海层", "深渊层", "超深渊层"]
const LAYER_DEPTH := {"透光层": 1, "弱光层": 2, "深海层": 3, "深渊层": 4, "超深渊层": 5}
## 各层生态速览（纯文案，供卡面／教学提示使用，不含任何数值或规则）
const LAYER_GUIDE := {
	"透光层": "阳光可及，浮游植物与小型鱼群密集；样本易得、分析最快，但分值偏低。",
	"弱光层": "微光带，垂直洄游与发光动物的大本营；往返成本低，是性价比很高的取样层。",
	"深海层": "无光、低温、高压；热液与冷泉周边生命密集，★ 热液管虫就住在这一层。",
	"深渊层": "压力巨大、食物稀少；生长缓慢的长寿生物，样本值钱、分析也更久。",
	"超深渊层": "万米海沟的极端生命带；★ 稀有样本集中，但需要最强压力舱与充足氧气。",
}
const FACTION_NAME := {"sci": "科考队", "pirate": "海盗团"}
const BASE_SCORE := {"sci": 32, "pirate": 32}

const PHASES := 5
const ROUNDS_PER_PHASE := 6
const AP_PER_TURN := 3
# ---------- 舱外牌区（2026-11-05 定案：个人牌区 · 同层成环 · 每回合补牌 · 空格免氧）----------
## ① 每位玩家各有一条个人牌区（中央泊位＋左右各 3 格），各自从所在层牌堆发牌。
##    同层玩家的个人牌区首尾相接成一个环：右端→下一位玩家牌区左端，左端→上一位玩家牌区右端，
##    可走进他人的牌区抢牌；该层只有一条牌区时，两端就是尽头。
## 中央泊位：出舱先泊入自己的中央泊位（1 AP，不扣氧），下一步再驶入选定一翼的第 1 格（首步免氧）；
## 中央泊位只作本人的回舱点，访客可以穿过（1 AP＋1 氧，不可收舱）。
const SHARED_AREA_WING := 3                                  # 每翼牌位数
const SHARED_AREA_LEN := SHARED_AREA_WING * 2 + 1            # 槽位总数（含中央泊位）
const SHARED_AREA_CENTER := SHARED_AREA_WING                 # 中央泊位槽位索引
## ② 手区改为「每回合开始补满空格」，取消「经过即补」
const AREA_REFILL_EACH_ROUND := true
## ③ 进入空格（该格无牌）的舱外移动不耗氧；进入有牌格仍 1 氧
const EMPTY_CELL_FREE_O2 := true
const COPIES_PER_SPECIES := 6
const EVENT_POOL_SIZE := 10
const QUESTION_POOL_SIZE := 2
const SAFE_ACTION_LIMIT := 30  # 单人单回合行动上限（防死循环）
const BIG := 1073741824

## ★ 样本：除 B07／B09 外，新增 B33（异生虫）
const STAR_SPECIES := ["B07", "B09", "B33"]

# ---------- 接舷遭遇（潜艇同格／相邻，双方阵营完全对称）----------
const SEIZE_AP := 2              # 接舷掠夺的单次 AP 消耗（2026-10-19 定案 1→2：掠夺收益高，提价抑制频率）
const JAM_AP := 1                # 声呐干扰的单次 AP 消耗
const JAM_SPEED_PENALTY := 1     # 声呐干扰：受害者下一回合推进值 −1（保底 1 格）

# ---------- 水下博弈标记：海盗「布雷」／科考「检查点」（互为镜像，双方专属）----------
## 布雷（海盗）：花 MARKER_AP 在自己潜艇所在格或四邻格放置 1 枚水雷。
## 检查点（科考）：同规则放置 1 个检查点——科考专属、海盗没有的能力，用于反制海盗封锁。
##   限制：每格最多 1 个；同阵营同时在场最多 MARKER_LIMIT 个；
##   不可放在海表格、泊靠区／母船框、礁石或任何潜艇所在格。
##   效果（可进入但有代价，2026-10-19 定案）：
##     科考进入水雷格   → 本回合禁止出舱；
##     海盗进入检查点格 → 随机弃置 1 件随身样本。
##   放置方自身的标记对己方无影响。
## 阶段结束：所有标记收回（不跨阶段累积）。
## 注：科考的「扫雷」已于 2026-10-18 停用——科考不再与水雷互动（标记不拆除）。
const MARKER_AP := 1             # 布雷／设检查点的单次 AP 消耗
const MARKER_LIMIT := 3          # 同阵营同时在场的标记上限
const MINE_PENALTY_NO_OUT := true    # 水雷代价：科考进入 → 本回合禁止出舱
const CHECKPOINT_PENALTY_SAMPLES := 1 # 检查点代价：海盗进入 → 随机弃 1 件随身样本

# ---------- 海盗出售奖励（定案 A′＋B，仅海盗口径）----------
const BATCH_SALE_BONUS := 2       # 成批出售：同回合完成 ≥2 件并一起出售 → 额外 ＋2 经济分（A′）
const SAME_LAYER_SALE_BONUS := 1  # 同层连售：与上一件完成样本同层 → 该件 ＋1 经济分（B）

# ---------- 生物卡（双值：科考分／经济分）----------
const CREATURES := [
	# —— 透光层 ——
	{"id": "B01", "kind": "creature", "name": "太平洋磷虾", "layer": "透光层", "size": 1, "analysis": 1, "sci": 4, "eco": 3, "star": false,
		"trivia": "磷虾是南极食物链的基石，鲸、企鹅、鱼都直接或间接依赖它。"},
	{"id": "B02", "kind": "creature", "name": "夜光藻", "layer": "透光层", "size": 1, "analysis": 1, "sci": 5, "eco": 1, "star": false,
		"trivia": "单细胞甲藻，受扰动会发出蓝光；大量繁殖会形成赤潮。"},
	{"id": "B13", "kind": "creature", "name": "硅藻", "layer": "透光层", "size": 1, "analysis": 1, "sci": 4, "eco": 1, "star": false,
		"trivia": "单细胞藻类，贡献了海洋中相当比例的光合作用；化石形成的硅藻土可作过滤与保温材料。"},
	{"id": "B14", "kind": "creature", "name": "海月水母", "layer": "透光层", "size": 1, "analysis": 1, "sci": 5, "eco": 1, "star": false,
		"trivia": "伞体透明如满月，是神经生物学的经典模式生物；水母胶原在医疗与美容上有应用。"},
	{"id": "B22", "kind": "creature", "name": "飞鱼", "layer": "透光层", "size": 1, "analysis": 1, "sci": 4, "eco": 3, "star": false,
		"trivia": "张开胸鳍在水面滑翔以躲避捕食者，一次可滑行数十米，是远洋渔业的常见兼捕对象。"},
	{"id": "B23", "kind": "creature", "name": "蓝鲸", "layer": "透光层", "size": 2, "analysis": 2, "sci": 6, "eco": 2, "star": false,
		"trivia": "地球上体型最大的动物，靠滤食磷虾为生；其迁徙与粪便把养分从表层带到深海，被誉为「移动的营养泵」。"},
	{"id": "B35", "kind": "creature", "name": "蝠鲼", "layer": "透光层", "size": 1, "analysis": 2, "sci": 5, "eco": 3, "star": false,
		"trivia": "俗称魔鬼鱼，翼展可达数米，靠滤食浮游生物为生；性情温和，是珊瑚礁生态旅游的旗舰物种。"},
	# —— 弱光层 ——
	{"id": "B03", "kind": "creature", "name": "灯笼鱼", "layer": "弱光层", "size": 1, "analysis": 1, "sci": 5, "eco": 4, "star": false,
		"trivia": "身体两侧有发光器，是海洋里数量最多的脊椎动物之一，每天垂直洄游。"},
	{"id": "B04", "kind": "creature", "name": "栉水母", "layer": "弱光层", "size": 1, "analysis": 2, "sci": 4, "eco": 2, "star": false,
		"trivia": "身体几乎透明，靠纤毛梳板游动，多数能自身发光。"},
	{"id": "B15", "kind": "creature", "name": "樱虾", "layer": "弱光层", "size": 1, "analysis": 1, "sci": 4, "eco": 3, "star": false,
		"trivia": "体长约数厘米，白天潜伏、夜间上浮滤食；「樱虾」渔业的高价目标，干制后是名贵食材。"},
	{"id": "B16", "kind": "creature", "name": "樽海鞘", "layer": "弱光层", "size": 1, "analysis": 2, "sci": 5, "eco": 2, "star": false,
		"trivia": "桶状透明的小型被囊动物，靠泵水滤食；其粪便颗粒沉降，是海洋「生物碳泵」的重要一环。"},
	{"id": "B24", "kind": "creature", "name": "灯眼鱼", "layer": "弱光层", "size": 1, "analysis": 2, "sci": 5, "eco": 4, "star": false,
		"trivia": "眼下有大型发光器官，可向下投射「探照灯」寻找猎物，是垂直洄游群的重要成员。"},
	{"id": "B25", "kind": "creature", "name": "帆水母", "layer": "弱光层", "size": 1, "analysis": 2, "sci": 4, "eco": 2, "star": false,
		"trivia": "漂浮在海面的群体生物，靠风帆状结构随波逐流；它并非单一水母，而是许多个体协作的集合体。"},
	{"id": "B36", "kind": "creature", "name": "玻璃乌贼", "layer": "弱光层", "size": 1, "analysis": 2, "sci": 5, "eco": 2, "star": false,
		"trivia": "身体近乎完全透明，仅有眼睛与内脏可见；透明外表是昏暗水域里最有效的伪装术。"},
	# —— 深海层 ——
	{"id": "B05", "kind": "creature", "name": "深海鮟鱇", "layer": "深海层", "size": 1, "analysis": 3, "sci": 5, "eco": 4, "star": false,
		"trivia": "雌鱼头顶发光钓竿吸引猎物；科研与黑市都想抢的对象。"},
	{"id": "B06", "kind": "creature", "name": "管水母", "layer": "深海层", "size": 2, "analysis": 4, "sci": 8, "eco": 5, "star": false,
		"trivia": "看似一只水母，其实是许多分工个体组成的超个体，有的能长到几十米。"},
	{"id": "B07", "kind": "creature", "name": "热液管虫", "layer": "深海层", "size": 2, "analysis": 3, "sci": 7, "eco": 4, "star": true,
		"trivia": "生活在热液喷口，体内共生细菌靠化能合成供能，完全不需要阳光。"},
	{"id": "B17", "kind": "creature", "name": "热液盲虾", "layer": "深海层", "size": 1, "analysis": 3, "sci": 5, "eco": 3, "star": false,
		"trivia": "背部的感光器官能感知喷口热辐射，与化能合成细菌共生，成群聚集在热液喷口边缘。"},
	{"id": "B26", "kind": "creature", "name": "皱鳃鲨", "layer": "深海层", "size": 2, "analysis": 4, "sci": 7, "eco": 4, "star": false,
		"trivia": "被称为「活化石」的原始鲨类，鳃部褶皱、颌部结构保留大量远古特征，栖息于数百米深处。"},
	{"id": "B27", "kind": "creature", "name": "小飞象章鱼", "layer": "深海层", "size": 1, "analysis": 3, "sci": 6, "eco": 4, "star": false,
		"trivia": "腕间的两片「耳朵」其实是鳍，靠摆动在深海中缓缓「飞行」，是深海软体动物的明星物种。"},
	{"id": "B28", "kind": "creature", "name": "皇带鱼", "layer": "深海层", "size": 2, "analysis": 4, "sci": 6, "eco": 3, "star": false,
		"trivia": "已知最长的硬骨鱼，可达 8 米以上；常年栖于弱光与深海，风暴后偶被冲上浅海，被水手传为「海怪」。"},
	{"id": "B37", "kind": "creature", "name": "抹香鲸", "layer": "深海层", "size": 2, "analysis": 4, "sci": 7, "eco": 4, "star": false,
		"trivia": "可潜至千米以下捕食大王乌贼，是深潜能力最强的哺乳动物；头部储存的鲸脑油曾引发大规模捕鲸。"},
	# —— 深渊层 ——
	{"id": "B08", "kind": "creature", "name": "深渊狮子鱼", "layer": "深渊层", "size": 1, "analysis": 4, "sci": 6, "eco": 3, "star": false,
		"trivia": "没有鱼鳔、骨骼和肌肉柔软，能在巨大水压下生存。"},
	{"id": "B09", "kind": "creature", "name": "冷泉贻贝", "layer": "深渊层", "size": 1, "analysis": 5, "sci": 7, "eco": 5, "star": true,
		"trivia": "生活在冷泉，靠甲烷的化能合成细菌供养，是深海绿洲居民。"},
	{"id": "B18", "kind": "creature", "name": "深渊海猪", "layer": "深渊层", "size": 1, "analysis": 4, "sci": 5, "eco": 3, "star": false,
		"trivia": "深海海参的一种，靠管足在沉积物上缓行，以沉降的「海雪」有机碎屑为食。"},
	{"id": "B19", "kind": "creature", "name": "竹珊瑚", "layer": "深渊层", "size": 2, "analysis": 5, "sci": 6, "eco": 3, "star": false,
		"trivia": "群体骨骼一节一节如竹，生长缓慢、寿命可达数百年，是记录深海环境变化的「档案」。"},
	{"id": "B29", "kind": "creature", "name": "深海铠甲虾", "layer": "深渊层", "size": 1, "analysis": 4, "sci": 5, "eco": 3, "star": false,
		"trivia": "外形介于虾与蟹之间，常成群聚集在热液或冷泉附近，以细菌席与有机碎屑为食。"},
	{"id": "B30", "kind": "creature", "name": "盲鳗", "layer": "深渊层", "size": 1, "analysis": 5, "sci": 5, "eco": 4, "star": false,
		"trivia": "无颌的原始鱼类，钻进大型动物尸体内部取食，遇到危险会分泌大量黏液自保。"},
	{"id": "B31", "kind": "creature", "name": "冷水珊瑚", "layer": "深渊层", "size": 2, "analysis": 5, "sci": 6, "eco": 3, "star": false,
		"trivia": "不依赖阳光，在暗冷深海中缓慢生长；其群落为鱼类提供育幼场，也是碳循环的长期储库。"},
	{"id": "B38", "kind": "creature", "name": "深海海绵", "layer": "深渊层", "size": 1, "analysis": 5, "sci": 5, "eco": 3, "star": false,
		"trivia": "最古老的多细胞动物之一，靠滤水获取营养；近年在其体内发现多种具有药用潜力的化合物。"},
	# —— 超深渊层 ——
	{"id": "B10", "kind": "creature", "name": "超深渊钩虾", "layer": "超深渊层", "size": 1, "analysis": 5, "sci": 8, "eco": 5, "star": false,
		"trivia": "体内积累三甲胺氧化物（TMAO）抵抗超高水压。"},
	{"id": "B11", "kind": "creature", "name": "短脚双眼钩虾", "layer": "超深渊层", "size": 1, "analysis": 6, "sci": 7, "eco": 5, "star": false,
		"trivia": "在马里亚纳海沟样本中检出塑料微粒，是深海污染的直观证据。"},
	{"id": "B20", "kind": "creature", "name": "马里亚纳狮子鱼", "layer": "超深渊层", "size": 1, "analysis": 6, "sci": 7, "eco": 3, "star": false,
		"trivia": "已知栖息最深的鱼类之一，可在 8000 米以下活动；身体半透明、无鱼鳔，靠 TMAO 抵抗水压。"},
	{"id": "B21", "kind": "creature", "name": "巨型等足目", "layer": "超深渊层", "size": 1, "analysis": 5, "sci": 6, "eco": 4, "star": false,
		"trivia": "深海「大虱」，体长可达 50 厘米，食腐为生，能在低氧、低温环境中长期存活。"},
	{"id": "B32", "kind": "creature", "name": "马里亚纳端足类", "layer": "超深渊层", "size": 1, "analysis": 5, "sci": 7, "eco": 4, "star": false,
		"trivia": "栖息于万米海沟的小型甲壳动物，体内 TMAO 含量极高，是研究极端生命耐受力的模式生物。"},
	{"id": "B33", "kind": "creature", "name": "异生虫", "layer": "超深渊层", "size": 1, "analysis": 6, "sci": 9, "eco": 4, "star": true,
		"trivia": "直径可达数十厘米的巨型单细胞生物，靠沉降有机碎屑为生，是超深渊「大生物」谜题的代表。"},
	{"id": "B34", "kind": "creature", "name": "超深渊海葵", "layer": "超深渊层", "size": 1, "analysis": 5, "sci": 6, "eco": 4, "star": false,
		"trivia": "在万米深渊的沉积物上缓慢生长，触手可捕获沉降食物；其分布记录着深渊洋流的走向。"},
]

# ---------- 海域事件卡（公共池，每层随机取 10 张）----------
## effect 字段为机器可读效果，逻辑统一按字段执行（新增事件无需改代码）
const EVENTS := [
	{"id": "E1", "kind": "event", "name": "洋流助力", "text": "本次移动免费多走 1 步。", "effect": {"type": "move_bonus", "n": 1}},
	{"id": "E2", "kind": "event", "name": "设备故障", "text": "潜艇下一回合推进值 −2 格（保底 1 格）。", "effect": {"type": "speed", "n": -2}},
	{"id": "E3", "kind": "event", "name": "鲸群出现", "text": "立即 ＋1 分（按你的阵营）。", "effect": {"type": "score", "n": 1}},
	{"id": "E4", "kind": "event", "name": "样品滑落", "text": "弃置 1 件随身样本。", "effect": {"type": "discard_carry", "n": 1}},
	{"id": "E5", "kind": "event", "name": "海况转差", "text": "下一回合的下一次移动额外 −1 氧。", "effect": {"type": "o2_extra", "n": 1}},
	{"id": "E6", "kind": "event", "name": "意外发现", "text": "从本层牌堆取 1 张，若为生物且载位未满则必须采集。", "effect": {"type": "draw_creature"}},
	{"id": "E7", "kind": "event", "name": "洋流逆转", "text": "下一回合潜艇无法使用海底隧道。", "effect": {"type": "no_tunnel"}},
	{"id": "E8", "kind": "event", "name": "样品污染", "text": "弃置 1 件正在分析的样本（无则弃 1 件随身）。", "effect": {"type": "discard_track", "n": 1}},
	{"id": "E9", "kind": "event", "name": "装备受潮", "text": "本回合无法使用任何道具。", "effect": {"type": "no_item"}},
	{"id": "E10", "kind": "event", "name": "巡航声呐", "text": "公开本层公共牌堆顶 1 张（仅查看）。", "effect": {"type": "peek", "n": 1}},
	{"id": "E11", "kind": "event", "name": "冷泉喷涌", "text": "冷泉上涌带来甲烷与养分——立即 ＋2 分（按你的阵营）。", "effect": {"type": "score", "n": 2}},
	{"id": "E12", "kind": "event", "name": "热液喷发", "text": "若你位于深海层及以下：下一回合压力舱视为深一档；否则下一回合潜艇推进值 ＋2 格。", "effect": {"type": "pressure_or_speed"}},
	{"id": "E13", "kind": "event", "name": "风暴前锋", "text": "海面风暴压境——下一回合你的潜艇推进值 −1 格（保底 1 格）。", "effect": {"type": "speed", "n": -1}},
	{"id": "E14", "kind": "event", "name": "探测脉冲", "text": "科考船发出探测脉冲——公开本层公共牌堆顶 2 张（仅查看）。", "effect": {"type": "peek", "n": 2}},
	{"id": "E15", "kind": "event", "name": "浮标补给", "text": "回收一枚悬浮补给浮标——立即 ＋2 氧（不超过氧上限）。", "effect": {"type": "o2", "n": 2}},
	{"id": "E16", "kind": "event", "name": "漂流浮标", "text": "捞起一枚漂流浮标——获得 1 件随机道具。", "effect": {"type": "random_item"}},
	{"id": "E17", "kind": "event", "name": "顺流而下", "text": "暖流助推——本次移动免费多走 2 步。", "effect": {"type": "move_bonus", "n": 2}},
	{"id": "E18", "kind": "event", "name": "海豚护航", "text": "海豚群伴游，士气大振——立即 ＋1 分（按你的阵营）。", "effect": {"type": "score", "n": 1}},
	{"id": "E19", "kind": "event", "name": "鲸落绿洲", "text": "发现一处鲸落——立即 ＋3 分（按你的阵营）。", "effect": {"type": "score", "n": 3}},
	{"id": "E20", "kind": "event", "name": "装备检修", "text": "就地检修气瓶——立即 ＋2 氧（不超过氧上限）。", "effect": {"type": "o2", "n": 2}},
	{"id": "E21", "kind": "event", "name": "洋流紊乱", "text": "乱流拖慢航速——下一回合潜艇推进值 −1 格（保底 1 格）。", "effect": {"type": "speed", "n": -1}},
	{"id": "E22", "kind": "event", "name": "探测信号", "text": "声呐捕获异常回波——公开本层公共牌堆顶 2 张（仅查看）。", "effect": {"type": "peek", "n": 2}},
	{"id": "E23", "kind": "event", "name": "样本逸失", "text": "固定架松动——弃置 1 件随身样本。", "effect": {"type": "discard_carry", "n": 1}},
	{"id": "E24", "kind": "event", "name": "分析仪校准", "text": "校准分析仪——你分析轨上的样本本回合各推进 1 格。", "effect": {"type": "track_advance", "n": 1}},
	{"id": "E25", "kind": "event", "name": "补给箱", "text": "打捞到一只补给箱——获得 1 件随机道具。", "effect": {"type": "random_item"}},
	{"id": "E26", "kind": "event", "name": "峡谷浓雾", "text": "能见度骤降——下一回合潜艇无法使用海底隧道。", "effect": {"type": "no_tunnel"}},
	{"id": "E27", "kind": "event", "name": "冷泉再涌", "text": "冷泉二次喷涌——立即 ＋2 分（按你的阵营）。", "effect": {"type": "score", "n": 2}},
	{"id": "E28", "kind": "event", "name": "海龟路过", "text": "一只海龟从舷窗游过——立即 ＋1 分（按你的阵营）。", "effect": {"type": "score", "n": 1}},
	{"id": "E29", "kind": "event", "name": "仪器过热", "text": "设备过热保护——本回合无法使用任何道具。", "effect": {"type": "no_item"}},
	{"id": "E30", "kind": "event", "name": "深海雪暴", "text": "「海雪」骤密、搅浑水体——下一回合的下一次移动额外 −1 氧。", "effect": {"type": "o2_extra", "n": 1}},
]

# ---------- 答题卡（公共池，每层随机取 2 张）----------
const QUESTIONS := [
	{"id": "Q1", "kind": "question", "q": "地球海洋最深处叫什么？", "right": "挑战者深渊（马里亚纳海沟）", "wrong": "波多黎各海沟",
		"trivia": "深约 11,000 米，压力约为海平面的 1,100 倍。", "reward": "I4"},
	{"id": "Q2", "kind": "question", "q": "深海生物发光最常见的用途？", "right": "诱饵、求偶或警告", "wrong": "给同伴照明取暖",
		"trivia": "超过四分之三的深海生物能发光，是最普遍的语言。", "reward": "I1"},
	{"id": "Q3", "kind": "question", "q": "珊瑚白化的最主要原因？", "right": "海水温度升高，共生藻离开", "wrong": "海水盐度突然降低",
		"trivia": "珊瑚依赖虫黄藻供能，失去藻类就变白、挨饿。", "reward": "I2"},
	{"id": "Q4", "kind": "question", "q": "热液喷口生态系统的能量来自？", "right": "化能合成，而非光合作用", "wrong": "海底火山的热辐射",
		"trivia": "细菌氧化硫化氢获取能量，支撑整套喷口食物网。", "reward": "I3"},
	{"id": "Q5", "kind": "question", "q": "海洋塑料垃圾最主要的来源？", "right": "陆源垃圾与河流输入", "wrong": "远洋渔船的倾倒",
		"trivia": "全球每年数百万吨塑料入海，深海沟也未能幸免。", "reward": "I5"},
	{"id": "Q6", "kind": "question", "q": "为什么过度捕捞会伤害科学研究？", "right": "目标物种减少，样本与生态基线都难获取", "wrong": "渔网会破坏海底电缆",
		"trivia": "这正是本作双值设计想讲的道理。", "reward": "I4"},
	{"id": "Q7", "kind": "question", "q": "深海鱼类靠什么抵抗巨大的水压？", "right": "体内积累 TMAO 等小分子，帮助蛋白质稳定", "wrong": "体内充满空气，内外压力互相抵消",
		"trivia": "TMAO 含量随栖息深度增加，是深渊鱼类的「防压剂」。", "reward": "I7"},
	{"id": "Q8", "kind": "question", "q": "海底「黑烟囱」喷出的热液主要含什么？", "right": "富含硫化物与金属的热水", "wrong": "滚烫的火山岩浆",
		"trivia": "喷口水温可达 300–400℃，支撑着化能合成的「深海绿洲」。", "reward": "I3"},
	{"id": "Q9", "kind": "question", "q": "珊瑚礁为何被称为「海洋中的热带雨林」？", "right": "用极小面积养育了极高的生物多样性", "wrong": "因为它的颜色比其它海域更鲜艳",
		"trivia": "珊瑚礁覆盖海底不足 0.1%，却养育约四分之一的海洋物种。", "reward": "I2"},
	{"id": "Q10", "kind": "question", "q": "深海里的「海雪」是什么？", "right": "从上层海域沉降下来的有机碎屑", "wrong": "极地洋流漂来的浮冰碎块",
		"trivia": "海雪把上层的能量带到海底，是深渊生物的主要口粮。", "reward": "I4"},
	{"id": "Q11", "kind": "question", "q": "冷泉甲烷为什么值得科学家长期监测？", "right": "冷泉细菌「吃」甲烷，影响全球甲烷收支与气候", "wrong": "可以直接把冷泉甲烷全部收集起来烧掉",
		"trivia": "冷泉生态系统是天然的甲烷过滤器，也是气候研究的前哨。", "reward": "I5"},
	{"id": "Q12", "kind": "question", "q": "海洋浮游植物对地球最重要的贡献是？", "right": "通过光合作用产出大量氧气并吸收二氧化碳", "wrong": "只为大型鲸类提供食物",
		"trivia": "我们每呼吸两口氧气，大约就有一口来自海洋浮游植物。", "reward": "I1"},
	{"id": "Q13", "kind": "question", "q": "「生物碳泵」指的是什么过程？", "right": "表层生物把碳固定后随沉降带到深海封存", "wrong": "海水蒸发把碳带到大气中",
		"trivia": "浮游生物、粪粒与沉降颗粒把碳「泵」进深海，是海洋调节气候的关键。", "reward": "I6"},
	{"id": "Q14", "kind": "question", "q": "为什么深海生物普遍生长缓慢、寿命很长？", "right": "低温、少食、能量稀缺，代谢极慢", "wrong": "深海没有天敌，所以无需快速生长",
		"trivia": "深渊珊瑚、海绵可活数百年甚至上千年，是环境的长期记录者。", "reward": "I4"},
	{"id": "Q15", "kind": "question", "q": "磷虾为什么被称为南极生态的基石？", "right": "它是鲸、企鹅、鱼类共同的直接或间接食物", "wrong": "它能净化南极海水中的污染物",
		"trivia": "磷虾一旦衰退，整条南极食物链都会连锁受挫。", "reward": "I1"},
	{"id": "Q16", "kind": "question", "q": "海底隧道式的「海山」为何生物特别丰富？", "right": "上升流把深层营养带到浅处，供养大量生物", "wrong": "海山是海底火山，岩浆提供了食物",
		"trivia": "海山像海底的「绿洲」，也是许多深海鱼类的产卵场。", "reward": "I2"},
	{"id": "Q17", "kind": "question", "q": "深海采矿最受争议的环境风险是？", "right": "搅动沉积物、破坏极缓慢恢复的底栖生态", "wrong": "会让海水温度立刻升高",
		"trivia": "结核矿生长需数百万年，一旦破坏几乎无法恢复。", "reward": "I8"},
	{"id": "Q18", "kind": "question", "q": "「海斗」「奋斗者」这类载人/无人潜航器的核心作用是？", "right": "把科学家与仪器送到深海现场取样与观测", "wrong": "为深海鱼类投喂食物",
		"trivia": "不同潜航器分工协作，是深海科考的「眼睛」。", "reward": "I5"},
	{"id": "Q19", "kind": "question", "q": "为什么海底电缆与深海生态也会互相影响？", "right": "敷设与维修会扰动底栖，而生态变化也威胁线路安全", "wrong": "电缆会吸引鲨鱼定居海底",
		"trivia": "人类设施与深海生态之间存在双向的相互影响。", "reward": "I4"},
	{"id": "Q20", "kind": "question", "q": "保护深海生态，普通人最能做的是？", "right": "减少一次性塑料、选择可持续海产、支持海洋保护", "wrong": "多往海里投放人工鱼礁",
		"trivia": "陆地上的每个选择，最终都会抵达海洋。", "reward": "I1"},
	{"id": "Q21", "kind": "question", "q": "深海生物体内的微塑料主要来自哪里？", "right": "塑料垃圾破碎后随沉降与食物链进入深海", "wrong": "深海生物自己合成的颗粒",
		"trivia": "微塑料已出现在万米海沟的端足类体内，是深海污染最直接的证据。", "reward": "I7"},
	{"id": "Q22", "kind": "question", "q": "海洋酸化最主要的原因是？", "right": "大气中的二氧化碳溶入海水形成碳酸", "wrong": "海底火山喷发释放大量硫化物",
		"trivia": "酸化会削弱珊瑚、贝类造壳的能力，进而影响整个食物网。", "reward": "I2"},
	{"id": "Q23", "kind": "question", "q": "「鲸落」对深海生态最重要的意义是？", "right": "一具鲸尸能供养深海群落数十年", "wrong": "鲸鱼死后会立即变成海底矿物",
		"trivia": "鲸落是深海「绿洲」之一，从食腐到化能合成，群落会演替数十年。", "reward": "I6"},
	{"id": "Q24", "kind": "question", "q": "深海生物发光最常见的用途是？", "right": "诱捕猎物、求偶与迷惑天敌", "wrong": "为人类照亮海底",
		"trivia": "深海中约四分之三的生物会发光，是黑暗世界里最通用的「语言」。", "reward": "I3"},
]

# ---------- 道具卡 ----------
const ITEMS := {
	"I1": {"id": "I1", "name": "备用氧气瓶", "timing": "任意时刻", "text": "立即 ＋2 氧。",
		"tip": "留到氧量见底再用：＋2 氧常能多走两格，避免一次氧耗尽落水。"},
	"I2": {"id": "I2", "name": "强化外壳", "timing": "潜艇移动前", "text": "本回合潜艇压力舱视为深一档。",
		"tip": "只在下一步就要进入更深一层时用，本回合结束即失效。"},
	"I3": {"id": "I3", "name": "助推器", "timing": "潜艇移动前", "text": "本回合潜艇推进值 ＋2 格。",
		"tip": "适合一口气冲过两层水层，或抢在对手前抵达目标层。"},
	"I4": {"id": "I4", "name": "声呐浮标", "timing": "自己回合内", "text": "公开自己牌区 2 张背面牌。",
		"tip": "先看清自己牌区，再决定往哪一翼走；站在别人牌区时不会泄露别人的牌。"},
	"I5": {"id": "I5", "name": "样本固定架", "timing": "采集前", "text": "本局载容量 ＋1。",
		"tip": "到手即生效、永久 ＋1 载位；海盗做「成批出售」尤其需要。"},
	"I6": {"id": "I6", "name": "快速分析盒", "timing": "回舱后", "text": "本回合你分析轨上的样本各推进 1 格。",
		"tip": "回舱当回合就用，等于让整条分析轨提前 1 回合完成。"},
	"I7": {"id": "I7", "name": "深海照明弹", "timing": "自己回合内", "text": "公开本层公共牌堆顶 2 张（仅查看）。",
		"tip": "先看牌堆顶，再决定这一趟值不值得下潜或继续留在本层。"},
	"I8": {"id": "I8", "name": "应急浮力袋", "timing": "氧将尽时", "text": "立即 ＋1 氧，且本回合回舱不计格。",
		"tip": "氧量只差 1 点时的保命牌：回舱 0 AP、0 氧。"},
}

# ---------- 任务卡（每阶段从 3 张备选中随机抽 1；双口径竞速）----------
## 规则：sci_text／pirate_text 为显示文案；sci_spec／pirate_spec 为机器可读判据
## 判据类型：layers／layer_any／distinct／same_species／deep_total／econ／total／batch／star／star_or_same
const TASKS := {
	"M1": [
		{"id": "M1a", "name": "浅海采样", "theme": "浮游生物、光合作用",
			"sci_text": "完成 2 件透光层与 1 件弱光层样本的分析", "pirate_text": "出售 2 件透光层与 1 件弱光层样本",
			"hint": "先在透光层凑够 2 件，再下潜弱光层补 1 件；这两层的样本分析最快。",
			"sci_spec": {"type": "layers", "layers": {"透光层": 2, "弱光层": 1}},
			"pirate_spec": {"type": "layers", "layers": {"透光层": 2, "弱光层": 1}}},
		{"id": "M1b", "name": "光合带普查", "theme": "浮游植物、海洋产氧",
			"sci_text": "完成 3 件透光层样本的分析", "pirate_text": "出售 3 件透光层样本",
			"hint": "透光层样本最容易刷出，3 件一起带回舱最省往返。",
			"sci_spec": {"type": "layers", "layers": {"透光层": 3}},
			"pirate_spec": {"type": "layers", "layers": {"透光层": 3}}},
		{"id": "M1c", "name": "温跃层调查", "theme": "水层结构、垂直洄游",
			"sci_text": "完成 1 件透光层与 2 件弱光层样本的分析", "pirate_text": "出售 1 件透光层与 2 件弱光层样本",
			"hint": "只需在透光层停留一趟取 1 件，主力时间放在弱光层。",
			"sci_spec": {"type": "layers", "layers": {"透光层": 1, "弱光层": 2}},
			"pirate_spec": {"type": "layers", "layers": {"透光层": 1, "弱光层": 2}}},
	],
	"M2": [
		{"id": "M2a", "name": "物种分析", "theme": "海洋生物多样性",
			"sci_text": "完成 2 种不同生物的分析", "pirate_text": "出售 2 种不同生物",
			"hint": "只要两种不同生物；不要在同一物种上反复采集，先换格再取。",
			"sci_spec": {"type": "distinct", "n": 2}, "pirate_spec": {"type": "distinct", "n": 2}},
		{"id": "M2b", "name": "多样性清单", "theme": "物种编目、生态调查",
			"sci_text": "完成 3 种不同生物的分析", "pirate_text": "出售 3 种不同生物",
			"hint": "三种不同生物：深层物种更集中，一趟凑齐的机会更大。",
			"sci_spec": {"type": "distinct", "n": 3}, "pirate_spec": {"type": "distinct", "n": 3}},
		{"id": "M2c", "name": "同类成对", "theme": "种群结构、繁殖生态",
			"sci_text": "完成同层同种 2 件样本的分析", "pirate_text": "出售同层同种 2 件样本",
			"hint": "同层同种＝同一层、同一物种的两件；盯住该层数量最多的常见种反复取。",
			"sci_spec": {"type": "same_species", "n": 2}, "pirate_spec": {"type": "same_species", "n": 2}},
	],
	"M3": [
		{"id": "M3a", "name": "深海探索", "theme": "深海压力、生物发光",
			"sci_text": "完成 1 件深海层及以下样本 或 3 件任意层", "pirate_text": "单阶段获得 ≥6 经济分",
			"hint": "深海层需要压力舱 3；嫌麻烦就走「3 件任意层」的备选。",
			"sci_spec": {"type": "deep_total", "deep": 1, "total": 3}, "pirate_spec": {"type": "econ", "n": 6}},
		{"id": "M3b", "name": "深渊取样", "theme": "深渊环境、极端生命",
			"sci_text": "完成 1 件深渊层或超深渊层样本的分析", "pirate_text": "单阶段获得 ≥8 经济分",
			"hint": "深渊/超深渊要压力舱 4–5：先回海表换「海斗一号」或「奋斗者」。",
			"sci_spec": {"type": "layer_any", "layers": ["深渊层", "超深渊层"], "n": 1},
			"pirate_spec": {"type": "econ", "n": 8}},
		{"id": "M3c", "name": "规模采集", "theme": "调查规模、数据量",
			"sci_text": "完成 3 件任意层样本的分析", "pirate_text": "单阶段获得 ≥8 经济分",
			"hint": "三件任意层最灵活；浅层快周转，注意别让浅层牌堆被抽空。",
			"sci_spec": {"type": "total", "n": 3}, "pirate_spec": {"type": "econ", "n": 8}},
	],
	"M4": [
		{"id": "M4a", "name": "数据交付", "theme": "海洋数据与监测",
			"sci_text": "完成 2 件分析", "pirate_text": "单次出售 ≥2 件（成批）",
			"hint": "两件一起带回舱成批交付，比单件往返快得多。",
			"sci_spec": {"type": "total", "n": 2}, "pirate_spec": {"type": "batch", "n": 2}},
		{"id": "M4b", "name": "批量交付", "theme": "数据汇交、监测网络",
			"sci_text": "完成 3 件分析", "pirate_text": "单次出售 ≥3 件（成批）",
			"hint": "三件成批：先确认载位够，悟空号 6 格最稳。",
			"sci_spec": {"type": "total", "n": 3}, "pirate_spec": {"type": "batch", "n": 3}},
		{"id": "M4c", "name": "重点样本", "theme": "优先成果、快速产出",
			"sci_text": "完成 3 件分析", "pirate_text": "单次出售 ≥2 件（成批）",
			"hint": "海盗侧只要两件成批，比科考侧的三件更轻松。",
			"sci_spec": {"type": "total", "n": 3}, "pirate_spec": {"type": "batch", "n": 2}},
	],
	"M5": [
		{"id": "M5a", "name": "稀缺标本", "theme": "深海采矿、热液喷口",
			"sci_text": "完成 1 件 ★ 样本 或 同层同种 2 件", "pirate_text": "出售 1 件 ★ 样本 或 同层同种 2 件",
			"hint": "★ 只有 B07 热液管虫、B09 冷泉贻贝、B33 异生虫；碰不到就走同层同种。",
			"sci_spec": {"type": "star_or_same"}, "pirate_spec": {"type": "star_or_same"}},
		{"id": "M5b", "name": "星级样本", "theme": "珍稀物种、旗舰保护",
			"sci_text": "完成 1 件 ★ 样本的分析", "pirate_text": "出售 1 件 ★ 样本",
			"hint": "只为 ★：深海层 B07 最近；深渊 B09、超深渊 B33 更稀有也更难。",
			"sci_spec": {"type": "star", "n": 1}, "pirate_spec": {"type": "star", "n": 1}},
		{"id": "M5c", "name": "同层成对", "theme": "群落结构、栖息地",
			"sci_text": "完成同层同种 2 件样本的分析", "pirate_text": "出售同层同种 2 件样本",
			"hint": "同层同种两件：优先在物种数量少而单种牌多的层反复取。",
			"sci_spec": {"type": "same_species", "n": 2}, "pirate_spec": {"type": "same_species", "n": 2}},
	],
}

## 按任务 id 反查任务卡（供 UI／结算使用）
static func task_by_id(id: String) -> Dictionary:
	for phase_key in TASKS.keys():
		for t in TASKS[phase_key]:
			if String(t["id"]) == id:
				return t
	return {}

# ---------- 潜水器（6 型）----------
const SUB_ORDER := ["shenhai", "jiaolong", "fendouzhe", "haidou", "wukong", "haiyan"]
const SUBMERSIBLES := {
	"shenhai": {"id": "shenhai", "name": "深海勇士", "speed": 2, "pressure": 3, "tool": 2, "capacity": 4,
		"desc": "探索型：航速最快，适合频繁往返、抢上三层经济明星。"},
	"jiaolong": {"id": "jiaolong", "name": "蛟龙", "speed": 1, "pressure": 3, "tool": 2, "capacity": 4,
		"desc": "均衡型：航速与载容兼顾，稳定的万金油。"},
	"fendouzhe": {"id": "fendouzhe", "name": "奋斗者", "speed": 1, "pressure": 5, "tool": 3, "capacity": 5,
		"desc": "重装型：可下探超深渊，载容最大，适合深层科研明星。"},
	"haidou": {"id": "haidou", "name": "海斗一号", "speed": 2, "pressure": 4, "tool": 2, "capacity": 3,
		"desc": "无人潜航器：速度快、可下探深渊，但载位少、取不了太多样本。"},
	"wukong": {"id": "wukong", "name": "悟空号", "speed": 1, "pressure": 3, "tool": 3, "capacity": 6,
		"desc": "遥控潜水器：载容最大、工具最强，但航速最慢，靠一趟多采取胜。"},
	"haiyan": {"id": "haiyan", "name": "海燕滑翔机", "speed": 2, "pressure": 2, "tool": 1, "capacity": 4,
		"desc": "水下滑翔机：浅层巡航高效、续航好，但压力舱只到弱光层。"},
}

# ---------- 人物（氧容量 4–6；序号 0/1/2 → 5/6/4）----------
const CHARACTERS := {
	"sci": [
		{"name": "首席科学家", "o2": 5},
		{"name": "深潜工程师", "o2": 6},
		{"name": "实习研究员", "o2": 4},
	],
	"pirate": [
		{"name": "船长", "o2": 5},
		{"name": "打捞长", "o2": 6},
		{"name": "新入伙", "o2": 4},
	],
}

# 人数配置（均分、正义方多 1）
const SEATING := {
	2: ["sci", "pirate"],
	3: ["sci", "sci", "pirate"],
	4: ["sci", "sci", "pirate", "pirate"],
	5: ["sci", "sci", "sci", "pirate", "pirate"],
	6: ["sci", "sci", "sci", "pirate", "pirate", "pirate"],
}

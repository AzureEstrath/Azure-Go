class_name BoardGameTalk
extends RefCounted
## 桌游行动台词与局面事实的本地兜底（v6.0.3）。
##
## 聊天回复不再有通用句：玩家消息只认 LLM 原话，生成失败就安静，
## 不再用「我走这边 / 待命」这类预制话敷衍。这里只保留两类内容：
##   1. 与真实行动类型绑定的短句（LLM 没给行动台词时补位）；
##   2. 直接读 GameState 的局面事实（位置 / 氧 / 任务 / 下一步），保证答得准。

const BEFORE := {
	"azure": [
		"轮到我了，我先看看。", "我先捋一下路线。", "这一层我先探探。",
		"别急，我算算值不值。",
	],
	"bordeaux": [
		"到我了，别催。", "我先占个好位置。", "这回合看我的。",
		"你们先让让，我要动手了。",
	],
	"snowink": [
		"嗯，轮到我了。", "我先想一下。", "慢慢来，我看看。",
		"我跟着走就好。",
	],
	"": ["轮到我，我先看看。", "我先想想。", "这回合我来。"],
}

const DURING := {
	"sub_move": ["往这边靠一点。", "先摸到透光层。", "这条线看起来有东西。", "我换个位置。"],
	"sub_stay": ["我原地看看。", "先不动。", "这格先守着。"],
	"dock_out": ["我出舱看看。", "这层牌不错，我下去。", "出舱，摸一张。", "我下去看看有什么。"],
	"outside_move": ["再往前一格。", "我顺着舷边走。", "这里还有牌。", "我往泊位靠。"],
	"outside_stay": ["我把牌洗一下。", "这格先洗洗。"],
	"outside_return": ["收舱，先把样本带回去。", "够了，回舱。", "我回去补氧。", "这趟先收到这儿。"],
	"seize": ["这件归我了。", "别挡我，我拿一件。", "接舷，抢一件。", "嘿，我拿了。"],
	"jam": ["给你添点噪音。", "这回合你别想安生。", "声呐给你开一下。", "别怪我。"],
	"marker": ["这里留个记号。", "布个东西，别乱走。", "这格我盯上了。"],
	"switch_sub": ["换艘艇试试。", "这艇更适合这层。", "我换一艘。"],
	"use_item": ["用个道具。", "这东西现在正好。", "我开个工具。"],
	"answer": ["这题我会。", "让我答答看。"],
	"end_turn": ["先到这儿。", "过。", "我结束了。"],
	"": ["我走这一步。", "先这样。", "我看看。"],
}

const AFTER := ["嗯，继续。", "这步还行。", "我看看下一步。", "先这样。", "有点意思。"]
const AFTER_SCORE := ["分数到手。", "这件归我了。", "不错。", "记上一笔。", "这趟不亏。"]
const AFTER_CARD := ["这格有东西。", "收到一件。", "样本到手。", "摸到了。", "这张有点意思。"]


## 按阶段 / 助手 / 行动类型挑一句行动台词；避开最近一句，挑不到返回空串。
static func pick(phase: String, aid: String, kind: String, last: String,
		rng: RandomNumberGenerator) -> String:
	var pool: Array = []
	match phase:
		"before":
			pool = _merge(BEFORE.get(aid, []) as Array, BEFORE.get("", []) as Array)
		"during":
			pool = DURING.get(kind, DURING.get("", []) as Array) as Array
		"after":
			pool = AFTER
		"after_score":
			pool = AFTER_SCORE
		"after_card":
			pool = AFTER_CARD
	var usable: Array = []
	for s in pool:
		if not _too_close(String(s), last):
			usable.append(String(s))
	if usable.is_empty():
		return ""
	return String(usable[rng.randi_range(0, usable.size() - 1)])


## 玩家这句话想要哪类事实：where / stats / next / task / team / win / ""。
## 只认明确说法：「哪个阵营会赢」是意见题，不能按「哪」当成位置题。
static func intent(text: String) -> String:
	var t := String(text)
	var win := ("赢" in t or "胜" in t or "输" in t) and (
		"谁" in t or "哪" in t or "会" in t or "觉得" in t or "看" in t)
	if win:
		return "win"
	if _asks_where(t):
		return "where"
	if "氧" in t or "步数" in t or "ap" in t.to_lower():
		return "stats"
	if "任务" in t or "目标" in t:
		return "task"
	if "下一步" in t or "怎么走" in t or "建议" in t or "该干嘛" in t or "干什么" in t:
		return "next"
	if "队友" in t or "阵营" in t or "同队" in t or "一队" in t:
		return "team"
	return ""


static func _asks_where(t: String) -> bool:
	for key in ["在哪", "在哪里", "在哪儿", "哪儿", "哪里", "什么位置",
			"哪个位置", "位置", "坐标", "哪层", "哪格", "到哪", "去哪"]:
		if key in t:
			return true
	return false


## 局面问答：直接读 GameState，回答「我在哪 / 下一步怎么走 / 任务是什么 / 还剩多少氧」。
## 这类问题必须答得准，所以不交给 LLM；返回空串时才由调用方走普通聊天。
## 意见题（谁会赢）不返回事实块：没有标准答案，交给助手用自己的语气说态度。
static func answer(st: GameState, text: String, me_id: int,
		rng: RandomNumberGenerator = null) -> String:
	if st == null:
		return ""
	var r := rng if rng != null else RandomNumberGenerator.new()
	var me := st.player(me_id)
	var player := st.player(0)
	var t := String(text)
	var where := _asks_where(t)
	var self_where := "我在" in t
	var you_where := "你在" in t or "你哪" in t
	var next := "下一步" in t or "怎么走" in t or "建议" in t or "该干嘛" in t
	var stats := "氧" in t or "步数" in t or "ap" in t.to_lower()
	var task := "任务" in t or "目标" in t
	var team := "队友" in t or "阵营" in t or "同队" in t or "一队" in t
	var win := intent(t) == "win"
	# 只问「谁会赢 / 哪个阵营会赢」时是看法题：不塞任何事实（阵营名单也不例外）。
	if win:
		if not (where or next or stats or task):
			return ""
		team = false
	if not (where or next or stats or task or team):
		return ""
	var parts: Array = []
	if where:
		var mine := _pos_text(st, player)
		var my_pos := _pos_text(st, me)
		if self_where or not you_where:
			parts.append(["你在%s", "你现在在%s", "看读数：你在%s"][r.randi_range(0, 2)] % mine)
		if you_where:
			parts.append("我也在这儿" if my_pos == mine else "我在" + my_pos)
		if not self_where and not you_where:
			parts.append("我也在这儿" if my_pos == mine else "我在" + my_pos)
	if stats and not player.is_empty():
		parts.append("你 AP %d、氧 %d/%d" % [
			int(player.get("ap", 0)), int(player.get("o2", 0)), int(player.get("o2_max", 0))])
	if next:
		var actor := st.current_actor()
		if not actor.is_empty() and not bool(actor.get("is_ai", false)):
			var rec := BoardGameBrain.recommended(st)
			var label := String(rec.get("label", "先看看")).replace("潜艇移动到", "潜航到")
			parts.append("我看可以先%s" % label)
		elif not actor.is_empty():
			parts.append("现在轮到%s，等这一步走完我再看" % String(actor.get("name", "别人")))
	if task:
		var ti := st.task_info()
		if not ti.is_empty():
			var side := "sci" if String(player.get("faction", "")) == "sci" else "pirate"
			parts.append("本阶段任务【%s】：%s" % [
				String(ti.get("name", "")), st.task_text(side)])
	if team:
		var sci: Array = []
		var pirate: Array = []
		for q in st.players:
			if String(q.get("faction", "")) == "sci":
				sci.append(String(q.get("name", "?")))
			else:
				pirate.append(String(q.get("name", "?")))
		parts.append("科考队 %s；海盗团 %s" % ["、".join(sci), "、".join(pirate)])
	if parts.is_empty():
		return ""
	return "；".join(parts) + "。"


static func _pos_text(st: GameState, p: Dictionary) -> String:
	if p.is_empty():
		return "场上"
	if bool(p.get("outside", false)):
		return "%s · %s" % [st.outside_pos_text(p), String(p.get("area_layer", ""))]
	var cell: Vector2i = p.get("pos", Vector2i.ZERO)
	if MapModel.is_sea(cell):
		return MapModel.sea_label(cell)
	return "舱内 · %s R%d·C%d" % [MapModel.layer_of(cell), cell.x, cell.y]


## 同一阶段的冷却：行动前的「轮到我」可以很快接行动中的短句；行动后要拉开。
static func cooldown_ms(phase: String) -> int:
	match phase:
		"before":
			return 2200
		"during":
			return 4800
		"after":
			return 3600
		"after_score", "after_card":
			return 1800
	return 4000


static func _merge(a: Array, b: Array) -> Array:
	var out: Array = []
	for s in a:
		out.append(s)
	for s in b:
		out.append(s)
	return out


static func _too_close(a: String, b: String) -> bool:
	var na := _norm(a)
	var nb := _norm(b)
	if na == "" or nb == "":
		return false
	if na == nb:
		return true
	if na.length() < 6 or nb.length() < 6:
		return false
	return na.substr(0, 6) == nb.substr(0, 6)


static func _norm(s: String) -> String:
	var out := ""
	for ch in s:
		if ch in " \u3000，。！？、；：…,.!?;:~～-—\"“”‘’「」『』()（）[]【】":
			continue
		out += ch
	return out

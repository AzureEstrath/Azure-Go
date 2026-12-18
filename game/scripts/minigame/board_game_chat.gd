class_name BoardGameChat
extends RefCounted
## 桌游群聊的轻量调度（Maibot 群聊思路的本地版）：
## - 消息总线：玩家 / 助手都写进同一个 messages；
## - 谁回复：@ 必答 → 否则按「兴趣 + 问句 + 长度 - 冷却」掷概率，最多 2 人；
## - 助手之间：上一位说完后，另一位有小概率接话，最多 1 次；
## - 不刷屏：每个助手有冷却，且同一轮不重复抢话。

const COOLDOWN_MS := 12000
const MAX_REPLIES := 2

## LLM 故障兜底句 / 半截思考不应当成台词：宁可这一轮不说话。
const BAD_FRAGMENTS := [
	"脑子有点转不过来", "调用出错", "LLM 调用失败", "先不细说了",
]
## 允许的极短反应；除此之外少于一行的碎片一律丢弃（截图里的「棋」「还是」「这」）。
## 「我在 / 在呢 / 听着」是正常的短回复（尤其 Snowink），不能当碎片挡掉。
const SHORT_OK := [
	"嗯", "哦", "好", "行", "啊", "咦", "喂", "哈哈", "好啊", "可以",
	"收到", "别急", "先看", "看吧", "不知道", "有意思", "先看看", "有点意思", "过",
	"先不动", "我看看", "别怪我", "不错", "摸到了",
	"我在", "在呢", "在的", "听着", "在听", "你说", "嗯嗯", "没有", "没有啊",
	"没走", "好呀", "来了", "真的", "是啊", "对啊", "没事", "等我", "马上了",
]

var messages: Array = []          # {role, id, name, text, ts}
var _cooldown: Dictionary = {}    # assistant_id -> 解禁时间（ms）
var _spoke_at: Dictionary = {}    # assistant_id -> 上次说话时间（ms）；用于轮换
var _last_text: Dictionary = {}   # assistant_id -> 上一句（去重，避免复读）


## 台词是否值得显示：挡掉故障兜底、单字碎片、纯标点。
static func is_meaningful(text: String) -> bool:
	var t := String(text).strip_edges()
	if t == "":
		return false
	for bad in BAD_FRAGMENTS:
		if bad in t:
			return false
	var core := ""
	for ch in t:
		if ch in " \u3000，。！？、；：…,.!?;:~～-—\"“”‘’「」『』()（）[]【】":
			continue
		core += ch
	if core == "":
		return false
	if core.length() < 3:
		return SHORT_OK.has(core)
	return true


func add(role: String, id: String, name: String, text: String,
		reply_to: Dictionary = {}) -> bool:
	var t := str(text).strip_edges()
	if t == "":
		return false
	if role == "assistant":
		if not is_meaningful(t):
			return false
		# 同一个助手短时间内说几乎一样的话：直接丢弃，不让它刷屏。
		var prev := String(_last_text.get(id, ""))
		if prev != "" and _too_similar(t, prev):
			return false
		# 别人刚说过的同一句 / 同一个开头也别说（截图里两位助手都说「人齐了，开局吧」）。
		for i in range(maxi(0, messages.size() - 8), messages.size()):
			var m: Dictionary = messages[i]
			var other := String(m.get("text", "")).strip_edges()
			if other == "":
				continue
			if other == t:
				return false
			if String(m.get("role", "")) == "assistant" and _same_head(t, other):
				return false
		_last_text[id] = t
	messages.append({"role": role, "id": id, "name": name, "text": t,
		"reply_to": reply_to if typeof(reply_to) == TYPE_DICTIONARY else {},
		"ts": Time.get_ticks_msec()})
	if messages.size() > 80:
		messages = messages.slice(messages.size() - 80)
	return true


## 复读判断：完全一样，或前 10 个字高度重合，都算重复。
func _too_similar(a: String, b: String) -> bool:
	var na := a.replace(" ", "").strip_edges()
	var nb := b.replace(" ", "").strip_edges()
	if na == nb:
		return true
	if na.length() < 8 or nb.length() < 8:
		return false
	var head := 10
	return na.substr(0, head) == nb.substr(0, head)


## 两位助手开了同一个头（「人齐了，开局吧…」）时只留先说的那位。
static func _same_head(a: String, b: String) -> bool:
	var na := a.replace(" ", "").replace("\u3000", "").strip_edges()
	var nb := b.replace(" ", "").replace("\u3000", "").strip_edges()
	if na.length() < 6 or nb.length() < 6:
		return false
	return na.substr(0, 6) == nb.substr(0, 6)


func recent(limit: int = 10) -> String:
	var lines: Array = []
	var start := maxi(0, messages.size() - limit)
	for i in range(start, messages.size()):
		var m: Dictionary = messages[i]
		var speaker := String(m.get("name", "?"))
		var body := String(m.get("text", ""))
		var quoted: Dictionary = m.get("reply_to", {})
		if not quoted.is_empty():
			# QQ 式引用：让后续 LLM 也看得出这句在回复谁、回复了什么。
			lines.append("%s（回复 %s：%s）：%s" % [
				speaker, String(quoted.get("name", "你")),
				_clip(String(quoted.get("text", "")), 36), body])
		else:
			lines.append("%s：%s" % [speaker, body])
	return "\n".join(lines)


static func _clip(s: String, n: int) -> String:
	return s if s.length() <= n else s.substr(0, n) + "…"


## 某位助手自己的聊天链（只取她说过的，旧→新）：让她接得上自己上一句的思路，
## 而不是每轮都像第一次开口。
func recent_by(id: String, limit: int = 3) -> String:
	var lines: Array = []
	var aid := String(id)
	for i in range(messages.size() - 1, -1, -1):
		if lines.size() >= maxi(1, int(limit)):
			break
		var m: Dictionary = messages[i]
		if String(m.get("role", "")) != "assistant":
			continue
		if String(m.get("id", "")) != aid:
			continue
		lines.append(String(m.get("text", "")))
	lines.reverse()
	return "\n".join(lines)


## 最近一条助手发言者；用于避免同一位连续自说自话。
func last_speaker() -> String:
	for i in range(messages.size() - 1, -1, -1):
		var m: Dictionary = messages[i]
		if String(m.get("role", "")) == "player":
			return ""
		if String(m.get("role", "")) == "assistant":
			return String(m.get("id", ""))
	return ""


func _cooling(id: String) -> bool:
	return Time.get_ticks_msec() < int(_cooldown.get(id, 0))


func mark_spoke(id: String, ms: int = COOLDOWN_MS) -> void:
	var now := Time.get_ticks_msec()
	# 同一毫秒内连续记录时也保持严格递增，轮换排序才不会退化成固定顺序。
	_spoke_at[id] = maxi(now, int(_spoke_at.get(id, 0)) + 1)
	_cooldown[id] = now + maxi(1000, ms)


## 上次说话时间（ms）；没说过返回 0。队友接话时用它挑最久没开口的那位。
func last_spoke_ms(id: String) -> int:
	return int(_spoke_at.get(id, 0))


func mention_targets(text: String, ids: Array) -> Array:
	var out: Array = []
	var lower := text.to_lower()
	for id in ids:
		var prof := AssistantProfiles.profile(String(id))
		var name := String(prof.get("name", id))
		if ("@" + name).to_lower() in lower or name.to_lower() in lower:
			out.append(String(id))
	return out


## 玩家说完一句后，选谁回复（1~2 位）。
## v5.5.0：@ 必回；普通消息至少一位，问句/长句更容易两个人接；
## 全在冷却时也会让最久没说话的那位在 2.5 秒后接住，不再出现「没人理」。
func choose_responders(text: String, ids: Array, rng: RandomNumberGenerator = null) -> Array:
	if ids.is_empty():
		return []
	var r := rng if rng != null else RandomNumberGenerator.new()
	var mentioned := mention_targets(text, ids)
	if not mentioned.is_empty():
		return mentioned.slice(0, MAX_REPLIES)
	var last := last_speaker()
	var pool: Array = []
	for id in ids:
		var aid := String(id)
		if not _cooling(aid):
			pool.append(aid)
	var forced := false
	if pool.is_empty():
		# 全在冷却：至少让最久没说话的那位接一句；刚说过的不重复。
		pool = ids.duplicate()
		pool.sort_custom(func(a, b):
			return last_spoke_ms(String(a)) < last_spoke_ms(String(b)))
		if Time.get_ticks_msec() - last_spoke_ms(String(pool[0])) < 2500:
			return []
		forced = true
	else:
		# 越久没说话越靠前；从没说过话的排最前（初始 0）。
		pool.sort_custom(func(a, b):
			return last_spoke_ms(String(a)) < last_spoke_ms(String(b)))
	# 刚说过的那位如果还有别人能接，就排到最后，避免同一个人连着说。
	if pool.size() > 1 and String(pool[0]) == last:
		pool.append(pool.pop_front())
	var picks: Array = [String(pool[0])]
	# 第二位：问句、长句更容易多一个人接；全冷却时只保证一位。
	var second_p := 0.0
	if not forced:
		if "?" in text or "？" in text or "吗" in text or text.length() >= 18:
			second_p = 0.55
		else:
			second_p = 0.28
	if pool.size() > 1 and r.randf() < second_p:
		picks.append(String(pool[1]))
	return picks


## 助手说完一句后，另一位是否接话（最多 1 个，概率低）。
func pick_reactor(last_id: String, ids: Array, rng: RandomNumberGenerator = null) -> String:
	var r := rng if rng != null else RandomNumberGenerator.new()
	if r.randf() > 0.12:
		return ""
	var pool: Array = []
	for id in ids:
		var aid := String(id)
		if aid != last_id and not _cooling(aid):
			pool.append(aid)
	if pool.is_empty():
		return ""
	return String(pool[r.randi_range(0, pool.size() - 1)])

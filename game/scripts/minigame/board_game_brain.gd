class_name BoardGameBrain
extends RefCounted
## 桌游「参考层」：把 GameState 压成可读局面 + 枚举候选行动 + 规则评分。
##
## 设计边界：
## - 本文件是**纯逻辑**（零 IO、零 LLM、零 UI），供前端和助手决策共用；
## - 它只给「候选 + 建议分」，不替助手做最终决定——真实行动由助手按人设/情绪选；
## - 所有方法读 GameState 的公开字段，不修改规则引擎；执行动作统一走 `apply()`。

const DIRS := [Vector2i(0, 1), Vector2i(1, 0), Vector2i(0, -1), Vector2i(-1, 0)]


static func _actor(st: GameState) -> Dictionary:
	if st == null:
		return {}
	return st.current_actor()


static func _c(kind: String, label: String, score: float, reason: String, extra: Dictionary = {}) -> Dictionary:
	var d := {"kind": kind, "label": label, "score": round(score * 100.0) / 100.0, "reason": reason}
	for k in extra:
		d[k] = extra[k]
	return d


static func _layer_name(cell: Vector2i) -> String:
	if MapModel.is_dock(cell):
		return "泊靠区"
	if MapModel.is_sea(cell):
		return MapModel.sea_label(cell)
	var l := MapModel.layer_of(cell)
	return l if l != "" else "未知海域"


static func _cell_text(cell: Vector2i) -> String:
	if MapModel.is_dock(cell):
		return "海表泊靠区"
	if MapModel.is_sea(cell):
		return MapModel.sea_label(cell)
	return "(%d,%d)·%s" % [cell.x, cell.y, _layer_name(cell)]


static func _task_layers(st: GameState, faction: String) -> Array:
	var info: Dictionary = st.task_info()
	var spec: Dictionary = info.get(faction + "_spec", {})
	if typeof(spec) != TYPE_DICTIONARY:
		return []
	var layers = spec.get("layers", {})
	# layers 有两种写法：{"透光层":2}（计件）与 ["深渊层","超深渊层"]（layer_any）。
	if typeof(layers) == TYPE_ARRAY:
		return layers
	if typeof(layers) == TYPE_DICTIONARY:
		return (layers as Dictionary).keys()
	return []


static func _task_depth(st: GameState, faction: String) -> int:
	var best := 0
	for l in _task_layers(st, faction):
		best = maxi(best, int(Rules.LAYER_DEPTH.get(String(l), 0)))
	return best


static func _card_names(cards: Array, limit: int = 3) -> String:
	var names: Array = []
	for c in cards:
		if typeof(c) == TYPE_DICTIONARY:
			names.append(String(c.get("name", "?")))
		if names.size() >= limit:
			break
	return "、".join(names) if not names.is_empty() else "无"


## 给 LLM / 玩家看的局面摘要（中文，控制在 600 字内）。
static func state_summary(st: GameState) -> String:
	if st == null or st.players.is_empty():
		return "对局尚未开始。"
	var p := _actor(st)
	if p.is_empty():
		return "对局已结束。"
	var faction := String(p.get("faction", "sci"))
	var lines: Array = []
	lines.append("【第%d阶段 · 第%d回合】当前行动：%s（%s·%s）" % [
		st.phase, st.round_num, String(p.get("name", "?")),
		Rules.FACTION_NAME.get(faction, faction), String(p.get("role", ""))])
	var task := st.task_text(faction)
	if task != "":
		lines.append("本阶段任务：%s" % task)
	var pos: Vector2i = p.get("pos", Vector2i.ZERO)
	var where := _cell_text(pos)
	if bool(p.get("outside", false)):
		where = "舱外·%s" % st.outside_pos_text(p)
	lines.append("位置：%s ｜ AP：%d ｜ 氧：%d/%d ｜ 载位：%d/%d ｜ 得分：%d" % [
		where, int(p.get("ap", 0)), int(p.get("o2", 0)), int(p.get("o2_max", 0)),
		st.occupied(p), st.capacity(p), int(p.get("score", 0))])
	lines.append("随身样本：%s；分析轨：%s" % [
		_card_names(p.get("carried", [])), _card_names(p.get("track", []))])
	var others: Array = []
	for q in st.players:
		if int(q.get("id", -1)) == int(p.get("id", -1)):
			continue
		var qpos: Vector2i = q.get("pos", Vector2i.ZERO)
		others.append("%s（%s）在%s，得分%d，氧%d" % [
			String(q.get("name", "?")), Rules.FACTION_NAME.get(String(q.get("faction", "")), ""),
			"舱外" if bool(q.get("outside", false)) else _cell_text(qpos),
			int(q.get("score", 0)), int(q.get("o2", 0))])
	if not others.is_empty():
		lines.append("其他玩家：" + "；".join(others))
	if not st.question_pending.is_empty():
		lines.append("当前有一道答题卡待回答（答对得道具）。")
	return "\n".join(lines)


## 全局局势（v6.0.1）：从某位助手视角列出**所有人**的位置 / 状态，而不是把「当前行动者」
## 当成说话者。群聊发言必须用这份，否则不是当前行动者的助手会把自己的位置说成别人的。
static func table_summary(st: GameState, viewer_pid: int = -1) -> String:
	if st == null or st.players.is_empty():
		return "对局尚未开始。"
	var cur := st.current_actor()
	var lines: Array = []
	lines.append("【第%d阶段 · 第%d回合】当前行动：%s" % [
		st.phase, st.round_num, String(cur.get("name", "?")) if not cur.is_empty() else "无"])
	var viewer := st.player(viewer_pid) if viewer_pid >= 0 else {}
	if not viewer.is_empty():
		var task := st.task_text(String(viewer.get("faction", "sci")))
		if task != "":
			lines.append("我的阵营任务：%s" % task)
	var all: Array[String] = []
	for q in st.players:
		var where := _cell_text(q.get("pos", Vector2i.ZERO))
		if bool(q.get("outside", false)):
			where = "舱外·%s" % st.outside_pos_text(q)
		var mark := "（你）" if int(q.get("id", -1)) == viewer_pid else ""
		all.append("%s%s（%s·%s）在%s｜AP %d｜氧 %d｜载位 %d/%d｜得分 %d" % [
			String(q.get("name", "?")), mark,
			Rules.FACTION_NAME.get(String(q.get("faction", "")), ""),
			String(q.get("role", "")), where,
			int(q.get("ap", 0)), int(q.get("o2", 0)),
			st.occupied(q), st.capacity(q), int(q.get("score", 0))])
	lines.append("所有玩家：\n" + "\n".join(all))
	if not viewer.is_empty():
		lines.append("我的随身样本：%s；分析轨：%s" % [
			_card_names(viewer.get("carried", [])), _card_names(viewer.get("track", []))])
	if not st.question_pending.is_empty():
		lines.append("当前有一道答题卡待回答（答对得道具）。")
	return "\n".join(lines)


## 枚举当前行动者的候选行动；按建议分从高到低排序。
static func candidates(st: GameState) -> Array:
	var out: Array = []
	var p := _actor(st)
	if p.is_empty():
		return out
	if not st.question_pending.is_empty():
		out.append(_c("answer", "答对这道题（拿道具）", 12.0, "答对可获道具，答错无惩罚",
			{"correct": true}))
		out.append(_c("answer", "随便选一个（当作答错）", 2.0, "无惩罚，但拿不到道具",
			{"correct": false}))
		return out
	if bool(p.get("outside", false)):
		_add_outside(st, p, out)
	else:
		_add_inside(st, p, out)
	out.sort_custom(func(a, b): return float(a["score"]) > float(b["score"]))
	return out


static func _add_inside(st: GameState, p: Dictionary, out: Array) -> void:
	var faction := String(p.get("faction", "sci"))
	var task_layers := _task_layers(st, faction)
	var pressure := st.pressure_depth(p)
	var free_cap := st.free_capacity(p)
	# 移动
	for cell in st.step_options(p):
		var layer := MapModel.layer_of(cell)
		var depth := MapModel.depth_of(cell)
		var score := 5.0
		var reason := "靠近目标层/大场"
		if task_layers.has(layer):
			score += 4.5
			reason = "任务需要「%s」的样本" % layer
		if MapModel.is_sea(cell):
			score += 1.0
			reason = "回海表/换艇/补给"
		if st.has_hostile_marker(p, cell):
			score -= 1.8
			reason += "（该格有敌方标记，进入要付代价）"
		if depth > 0 and depth + 1 > pressure:
			score -= 1.2
			reason += "（接近压力舱上限）"
		for q in st.players:
			if int(q.get("id", -1)) == int(p.get("id", -1)):
				continue
			if String(q.get("faction", "")) != faction and q.get("pos", Vector2i.ZERO) == cell:
				score -= 0.8
		out.append(_c("sub_move", "潜艇移动到 %s" % _cell_text(cell), score, reason, {"cell": cell}))
	if int(p.get("ap", 0)) > 0:
		out.append(_c("sub_stay", "原地待命（放弃本段步数）", 1.0, "保留 AP 观察"))
	# 出舱
	if int(p.get("ap", 0)) > 0 and not MapModel.is_sea(p.get("pos", Vector2i.ZERO)) \
			and not bool(p.get("no_out_this_turn", false)):
		var area: Dictionary = st.areas.get(int(p.get("id", -1)), {})
		if not area.is_empty() and st.area_has_cards(area):
			var depth_bonus := 2.0 if task_layers.has(MapModel.layer_of(p.get("pos", Vector2i.ZERO))) else 0.0
			for side in [-1, 1]:
				var n := st.wing_card_count(p, side)
				if n <= 0:
					continue
				var score2 := 6.0 + float(n) + float(free_cap) * 0.6 + depth_bonus
				if int(p.get("o2", 0)) <= 2:
					score2 -= 2.0
				out.append(_c("dock_out", "出舱（%s舷，%d 张牌）" % ["左" if side < 0 else "右", n],
					score2, "舱外牌区可采集；载位余 %d" % free_cap, {"side": side}))
	# 接舷 / 干扰
	for foe_id in st.board_targets("seize"):
		out.append(_c("seize", "接舷掠夺 %s" % String(st.player(int(foe_id)).get("name", "?")),
			9.0, "同格抢夺 1 件样本（2 AP）", {"foe_id": int(foe_id)}))
	for foe_id in st.board_targets("jam"):
		out.append(_c("jam", "声呐干扰 %s" % String(st.player(int(foe_id)).get("name", "?")),
			5.0, "让对方下一回合推进 −1、禁用隧道", {"foe_id": int(foe_id)}))
	# 标记
	for cell in st.marker_targets(p):
		out.append(_c("marker", "在 %s 放置%s" % [
			_cell_text(cell), "水雷" if faction == "pirate" else "检查点"],
			4.0, "限制对手路线", {"cell": cell}))
	# 换艇
	if MapModel.is_dock(p.get("pos", Vector2i.ZERO)):
		var need_depth := _task_depth(st, faction)
		for sid in Rules.SUBMERSIBLES.keys():
			if String(sid) == String(p.get("sub", "")):
				continue
			var sub: Dictionary = Rules.SUBMERSIBLES[sid]
			var score3 := 3.5
			if int(sub.get("pressure", 0)) >= need_depth:
				score3 += 3.0
			if int(sub.get("capacity", 0)) >= 5:
				score3 += 1.5
			if int(sub.get("speed", 0)) >= 2:
				score3 += 1.0
			out.append(_c("switch_sub", "换乘 %s" % String(sub.get("name", sid)),
				score3, "推进%d/压力%d/载位%d" % [int(sub.get("speed", 0)),
				int(sub.get("pressure", 0)), int(sub.get("capacity", 0))], {"sub_id": String(sid)}))
	# 道具
	for item_id in p.get("items", []):
		var item: Dictionary = Rules.ITEMS.get(String(item_id), {})
		var score4 := 2.5
		var why := String(item.get("text", "使用道具"))
		match String(item_id):
			"I1":
				if int(p.get("o2", 0)) <= 2:
					score4 = 8.0
				why = "补 2 氧，保命"
			"I5":
				if free_cap <= 0:
					score4 = 7.0
				why = "永久 +1 载位"
			"I6":
				if not (p.get("track", []) as Array).is_empty():
					score4 = 7.0
				why = "分析轨提前 1 回合"
			"I2":
				if int(p.get("ap", 0)) > 0:
					score4 = 5.5
				why = "本回合压力舱深一档"
			"I3":
				score4 = 5.0
				why = "本回合推进 +2"
			"I8":
				if int(p.get("o2", 0)) <= 1:
					score4 = 8.5
				why = "回 1 氧且回舱不计格"
			_:
				pass
		out.append(_c("use_item", "使用道具「%s」" % String(item.get("name", item_id)),
			score4, why, {"item_id": String(item_id)}))
	out.append(_c("end_turn", "结束回合", 0.4, "放弃剩余 AP"))


static func _add_outside(st: GameState, p: Dictionary, out: Array) -> void:
	var o2 := int(p.get("o2", 0))
	var carried: Array = p.get("carried", [])
	var area: Dictionary = st.area_of(p)
	var center := int(area.get("center", 3)) if not area.is_empty() else 3
	var pos := int(p.get("out_pos", 0))
	var own := int(p.get("area_owner", int(p.get("id", -1)))) == int(p.get("id", -1))
	for side in [-1, 1]:
		var n := st.wing_card_count(p, side)
		var score := 5.5 if n > 0 else 1.5
		var why := "这一舷还有 %d 张牌" % n if n > 0 else "这一舷空了"
		if o2 <= 2 and n > 0:
			score -= 1.5
			why += "；氧量偏低"
		out.append(_c("outside_move", "舱外%s移一格（耗 1 氧）" % ["左" if side < 0 else "右"],
			score, why, {"dir": side}))
	# 回舱：只有站在**自己的中央泊位**才能直接收舱；在翼侧要先往泊位方向走。
	if own and pos == center:
		var score2 := 8.0 + float((carried as Array).size()) * 0.6
		out.append(_c("outside_return", "收舱（回舱补满氧，样本进分析轨）", score2,
			"随身 %d 件，回舱后开始计时" % (carried as Array).size()))
	else:
		var dir := -1 if pos < center else 1
		var score3 := 7.0 + float((carried as Array).size()) * 0.5
		if o2 <= 2:
			score3 += 1.0
		out.append(_c("outside_move", "向泊位方向移一格（耗 1 氧）", score3,
			"回舱要先回到自己的中央泊位", {"dir": dir}))
	if st.wing_card_count(p, -1) + st.wing_card_count(p, 1) > 0:
		out.append(_c("outside_stay", "原地洗混当前牌区背面牌（耗 1 氧）", 2.5,
			"把未知牌重新洗一遍"))
	out.append(_c("end_turn", "结束回合", 0.4, "放弃剩余 AP"))


## 执行候选行动；失败返回 false（调用方应回退到 recommended）。
static func apply(st: GameState, a: Dictionary) -> bool:
	if st == null or a.is_empty():
		return false
	match String(a.get("kind", "")):
		"sub_move":
			return st.act_sub_move(a.get("cell", Vector2i.ZERO))
		"sub_stay":
			return st.act_sub_stay()
		"dock_out":
			return st.act_dock_out(int(a.get("side", 0)))
		"outside_move":
			return st.act_outside_move(int(a.get("dir", 1)))
		"outside_stay":
			return st.act_outside_stay()
		"outside_return":
			return st.act_outside_return()
		"seize":
			return st.act_board_seize(int(a.get("foe_id", -1)))
		"jam":
			return st.act_board_jam(int(a.get("foe_id", -1)))
		"marker":
			return st.act_place_marker(_actor(st), a.get("cell", Vector2i.ZERO))
		"switch_sub":
			return st.act_switch_sub(String(a.get("sub_id", "")))
		"use_item":
			return st.act_use_item(String(a.get("item_id", "")))
		"answer":
			st.answer_question(bool(a.get("correct", true)))
			return true
		"end_turn":
			return st.act_end_turn()
	return false


## 推荐行动（评分最高）；没有候选时直接结束回合。
static func recommended(st: GameState) -> Dictionary:
	var list := candidates(st)
	if list.is_empty():
		return {"kind": "end_turn", "label": "结束回合", "score": 0.0, "reason": "无可用行动"}
	return list[0]


## 把候选压成给 LLM 的短列表（最多 8 条，避免上下文过长）。
static func candidates_text(st: GameState, limit: int = 8) -> String:
	var list := candidates(st)
	var lines: Array = []
	for i in mini(limit, list.size()):
		var a: Dictionary = list[i]
		lines.append("%d. %s（建议分 %.1f，%s）" % [
			i + 1, String(a.get("label", "")), float(a.get("score", 0.0)), String(a.get("reason", ""))])
	return "\n".join(lines)

class_name OceanLightAI
extends RefCounted
## 启发式 AI：选层 → 下潜 → 出舱 → 走位采集 → 回舱 → 分析／出售 → （必要时）换艇。
## 每次调用执行 1 个动作，由主循环按节奏驱动。

static func take_action(st: GameState) -> bool:
	if st.finished or st.phase_over or st.current_player_id < 0:
		return false
	var p := st.player(st.current_player_id)
	if p.is_empty():
		return false
	if not st.question_pending.is_empty():
		# AI 会「读题」：约 3/4 答对；答错无惩罚且仍会读到解析，因此比随机更接近真人水平
		st.answer_question(st.rng.randf() < 0.75)
		return true
	if bool(p["outside"]):
		return _act_outside(st, p)
	return _act_inside(st, p)


static func _act_outside(st: GameState, p: Dictionary) -> bool:
	var area := st.area_of(p)
	if area.is_empty():
		return st.act_outside_stay()
	var cells: Array = area["cells"]
	var center := int(area["center"])
	var pos := int(p["out_pos"])
	var carried := _pending_samples(p)
	# 回舱氧气按「沿同层牌区环回到自己泊位的实际步数」预留（空格免氧，实际只会更省）
	var need := _home_steps(st, p)
	# 氧量已不足以回程：先用应急道具续命（免费），再考虑返航
	if need >= 0 and int(p["o2"]) <= need:
		if _has_item(p, "I1"):
			return st.act_use_item("I1")
		if _has_item(p, "I8"):
			return st.act_use_item("I8")
		return _back_to_cabin(st, p, pos, center)
	if need >= 0 and int(p["o2"]) <= need + 1:
		return _back_to_cabin(st, p, pos, center)
	# 声呐浮标：只在自己牌区还有背面牌时用（空放等于浪费一件道具）
	if _has_item(p, "I4") and _own_unrevealed(st, p) > 0:
		return st.act_use_item("I4")
	if st.free_capacity(p) <= 0:
		return _back_to_cabin(st, p, pos, center)
	# 停在自己的中央泊位：带着样本且已到交付时机时直接收舱（0 AP／0 氧），
	# 否则会「出舱→再驶入翼侧」，样本永远进不了分析轨（此前科考完成率低的根因）。
	if pos == center and int(p.get("area_owner", int(p["id"]))) == int(p["id"]):
		if carried > 0 and _should_bank(st, p, carried):
			return st.act_outside_return()
		var side := 1 if st.wing_card_count(p, 1) >= st.wing_card_count(p, -1) else -1
		return st.act_outside_move(side)
	var dir := -1 if pos < center else 1
	# 任务感知回舱：layers／layer_any 判据下「分析轨计时」才是瓶颈，
	# 随身样本只要够推进当前优先层，就立刻回舱启动计时，别再多采。
	if carried > 0 and _should_bank(st, p, carried):
		return _back_to_cabin(st, p, pos, center)
	# 离泊位已超出一次 AP 额度：先带着样本回程，别在阶段结束前回不到舱
	if carried > 0 and need > Rules.AP_PER_TURN:
		return _back_to_cabin(st, p, pos, center)
	# 随身有样本时不跨进他人牌区：跨区后回程要绕整圈，几乎必然赶不上阶段结算。
	if _has_card_ahead_ring(st, p, cells, pos + dir, dir, center, carried == 0):
		return st.act_outside_move(dir)
	# 本方向没牌：若反方向（回程方向）还有牌，绕回时自然会采到，无需原地洗混
	return _back_to_cabin(st, p, pos, center)


## 自己牌区里尚未公开的背面牌数量（I4 声呐浮标的价值判断）
static func _own_unrevealed(st: GameState, p: Dictionary) -> int:
	var a: Dictionary = st.areas.get(int(p["id"]), {})
	var n := 0
	for cell in (a.get("cells", []) as Array):
		if cell != null and not bool(cell.get("revealed", false)):
			n += 1
	return n


## 回到自己中央泊位的最短步数（同层牌区环上左右两侧取小）；无路返回 -1
static func _home_steps(st: GameState, p: Dictionary) -> int:
	var r := st.steps_home(p, 1)
	var l := st.steps_home(p, -1)
	if r < 0:
		return l
	if l < 0:
		return r
	return mini(r, l)


static func _back_to_cabin(st: GameState, p: Dictionary, pos: int, center: int) -> bool:
	var area := st.area_of(p)
	if area.is_empty():
		return st.act_outside_stay()
	if int(p.get("area_owner", int(p["id"]))) == int(p["id"]) and pos == center:
		# 已在自己中央泊位：直接收舱（0 AP／0 氧），避免在泊位反复洗混空耗回合。
		return st.act_outside_return()
	var r := st.steps_home(p, 1)
	var l := st.steps_home(p, -1)
	if r < 0 and l < 0:
		return st.act_outside_stay()
	var dir := 1
	if l >= 0 and (r < 0 or l < r):
		dir = -1
	return st.act_outside_move(dir)


static func _act_inside(st: GameState, p: Dictionary) -> bool:
	# 0) 接舷遭遇（对立方）：能夺样本就夺；相邻时按概率干扰，避免骚扰过频
	if _try_encounter(st, p):
		return true
	# 0.5) 水下博弈：双方均可放置「代价标记」——海盗布雷／科考设检查点（不在海表、非舱外；受 AP 与 MARKER_LIMIT 限制）
	if _try_place_marker(st, p):
		return true
	# 0.8) 快速分析盒（免费、不耗 AP）：轨上有可推进样本就用掉，等于提前 1 回合完成
	if _has_item(p, "I6") and _has_advanceable_track(p):
		return st.act_use_item("I6")
	# 1) 海表（泊靠区／两浅水角）：换艇评估
	if MapModel.is_sea(p["pos"]):
		if _should_switch_sub(st, p):
			var want := _best_sub_for(st, p)
			if want != "" and want != String(p["sub"]):
				return st.act_switch_sub(want)
		return _move_toward(st, p, _desired_layer(st, p))
	var target_layer := _desired_layer(st, p)
	var cur_layer := MapModel.layer_of(p["pos"])
	var pending := _pending_samples(p)
	# 载位已满且没有待交付样本：再出舱也采不到任何东西，直接结束回合（避免出舱→立刻返航的空转）
	if st.free_capacity(p) <= 0 and pending == 0:
		return st.act_end_turn()
	# 压力舱只差一档时用强化外壳破限：下一步就是更深层，别把整回合耗在压力限制上
	if _has_item(p, "I2") and target_layer != "" \
			and int(Rules.LAYER_DEPTH.get(target_layer, 1)) == st.pressure_depth(p) + 1:
		var cur_depth := MapModel.depth_of(p["pos"])
		for nb in MapModel.neighbors(p["pos"]):
			var nc: Vector2i = nb
			if MapModel.depth_of(nc) > cur_depth and MapModel.passable(nc, st.pressure_depth(p) + 1) \
					and not MapModel.passable(nc, st.pressure_depth(p)):
				return st.act_use_item("I2")
	# 2) 长距离下潜前用助推器
	if _has_item(p, "I3") and _depth_gap(cur_layer, target_layer) >= 2:
		return st.act_use_item("I3")
	# 3) 携带样本且需要归档（载位将满／成批）：就近出舱，舱外逻辑会走回舱把样本送入分析轨
	if pending > 0 and _should_bank(st, p, pending):
		if st.act_dock_out():
			return true
		# 出舱受 AP 限制而失败时，剩余步数只用于「继续朝目标层前进」——
		# 不能退往更浅的层（那会白白浪费下潜进度并造成上下震荡）
		return _move_toward(st, p, target_layer)
	# 4) 已到目标层 → 出舱
	if cur_layer == target_layer and int(p["o2"]) > 1:
		if st.act_dock_out():
			return true
		# 已在目标层但 AP 不足以出舱：原地待命（保留所在层），不要向浅层回退
		return _move_toward(st, p, target_layer)
	# 5) 前往目标层；目标层超出当前压力舱且水下无法换艇 → 先返航海表换艇（避免卡死）
	if target_layer != "" and int(Rules.LAYER_DEPTH.get(target_layer, 1)) > st.pressure_depth(p) \
			and _can_upgrade_pressure(st, p):
		return _move_toward(st, p, "")
	return _move_toward(st, p, target_layer)


# 是否存在能覆盖目标层深度的现成艇型（海表换艇后可达）
static func _can_upgrade_pressure(st: GameState, p: Dictionary) -> bool:
	var need := int(Rules.LAYER_DEPTH.get(_desired_layer(st, p), 1))
	for sid in Rules.SUB_ORDER:
		if int(Rules.SUBMERSIBLES[sid]["pressure"]) >= need:
			return true
	return false


# 放置代价标记（海盗＝布雷／科考＝检查点）：邻接对方潜艇／隧道口／狭道处有战术价值时才放，且不每回合都放
static func _try_place_marker(st: GameState, p: Dictionary) -> bool:
	if int(p["ap"]) < Rules.MARKER_AP or bool(p["outside"]) or MapModel.is_sea(p["pos"]):
		return false
	if int(p["actions_this_turn"]) != 0:      # 每回合只在首个动作前考虑一次，避免频繁放置
		return false
	var targets := st.marker_targets(p)
	if targets.is_empty():
		return false
	var foe := "sci" if String(p["faction"]) == "pirate" else "pirate"
	var best := Vector2i(-1, -1)
	var best_score := 0
	for t in targets:
		var cell: Vector2i = t
		var score := 0
		var nbs := MapModel.neighbors(cell)
		for q in st.players:
			if String(q["faction"]) != foe or bool(q["outside"]):
				continue
			if nbs.has(q["pos"]):
				score += 3
		if MapModel.tunnel_partner(cell).x >= 0:
			score += 2
		# 狭道：可通行的正交邻格 ≤2（角落或被礁石/边界挤压形成的走廊）
		var open_n := 0
		for nb in MapModel.neighbors(cell):
			if not MapModel.is_rock(nb):
				open_n += 1
		if open_n <= 2:
			score += 1
		if score > best_score:
			best_score = score
			best = cell
	if best_score <= 0:
		return false
	if st.rng.randf() >= 0.35:
		return false
	return st.act_place_marker(p, best)


static func _try_encounter(st: GameState, p: Dictionary) -> bool:
	# 机会式遭遇：留至少 1 AP 给自己赶路；掠夺／干扰按概率触发，避免变成互啄消耗战
	if MapModel.is_sea(p["pos"]) or int(p["ap"]) < 2:
		return false
	var seize_ids := st.board_targets("seize")
	if not seize_ids.is_empty():
		# AP 充裕时更愿意出手；目标越「肥」（随身＋分析轨样本多）越值得抢
		var chance := 0.2 if int(p["ap"]) < 3 else 0.45
		if st.rng.randf() < chance:
			var best_id := int(seize_ids[0])
			var best_n := -1
			for id in seize_ids:
				var foe := st.player(int(id))
				var n := (foe["carried"] as Array).size() + (foe["track"] as Array).size()
				if n > best_n:
					best_n = n
					best_id = int(id)
			return st.act_board_seize(best_id)
	var jam_ids := st.board_targets("jam")
	if not jam_ids.is_empty() and st.rng.randf() < 0.08:
		return st.act_board_jam(int(jam_ids[st.rng.randi_range(0, jam_ids.size() - 1)]))
	return false


static func _move_toward(st: GameState, p: Dictionary, layer: String) -> bool:
	var opts := st.step_options(p)
	if opts.is_empty():
		return st.act_sub_stay()
	var pd := st.pressure_depth(p)
	var goals: Array = []
	if layer == "":
		goals = [MapModel.DOCK]
	else:
		var td := int(Rules.LAYER_DEPTH.get(layer, 1))
		for c in MapModel.all_cells():
			if MapModel.depth_of(c) == td:
				goals.append(c)
	var dm := _marker_aware_dist(st, p, goals, pd)
	# 已身处目标格（例如已停在目标层、或已回到泊靠区）→ 不再横向漂移，
	# 否则会在「上浮↔下潜」这类免费移动上无限震荡、回合永不结束。
	if int(dm.get(p["pos"], Rules.BIG)) == 0:
		return st.act_sub_stay()
	var best: Vector2i = p["pos"]
	var best_score := Rules.BIG
	for k in opts:
		var cell: Vector2i = k
		var score := int(dm.get(cell, Rules.BIG))
		if score < best_score:
			best_score = score
			best = cell
	if best_score == Rules.BIG:
		# 目标层因压力舱不可达 → 退化为「尽量靠近目标深度」
		var td2 := 0 if layer == "" else int(Rules.LAYER_DEPTH.get(layer, 1))
		best_score = Rules.BIG
		for k2 in opts:
			var c2: Vector2i = k2
			var s2 := absi(MapModel.depth_of(c2) - td2)
			if s2 < best_score:
				best_score = s2
				best = c2
	if best == p["pos"]:
		return st.act_sub_stay()
	return st.act_sub_move(best)


# 标记感知多源「代价」BFS：敌对标记格**可通行但有额外代价**（科考踩水雷本回合禁出舱／
# 海盗闯检查点丢 1 件随身），故以代价权重近似「能绕则绕、值得才闯」，而非视作墙体。
# 小棋盘（≤60 格）：朴素 Dijkstra（每轮取未收敛的最小代价点）。
static func _marker_aware_dist(st: GameState, p: Dictionary, goals: Array, pd: int) -> Dictionary:
	var pen := 4                      # 踩一次敌对标记的等效额外步数（越大越倾向绕行）
	var dist := {}
	for g in goals:
		var gc: Vector2i = g
		if not MapModel.passable(gc, pd):
			continue
		var c0 := (pen if st.has_hostile_marker(p, gc) else 0)
		if not dist.has(gc) or c0 < int(dist[gc]):
			dist[gc] = c0
	var done := {}
	while true:
		var best := Vector2i(-9999, -9999)
		var best_d := Rules.BIG
		for c_v in dist.keys():
			var c: Vector2i = c_v
			if done.has(c):
				continue
			var d := int(dist[c])
			if d < best_d:
				best_d = d
				best = c
		if best.x == -9999:
			break
		done[best] = true
		for nb_v in MapModel.step_targets(best, pd):
			var nb: Vector2i = nb_v
			var nd := best_d + 1 + (pen if st.has_hostile_marker(p, nb) else 0)
			if not dist.has(nb) or nd < int(dist[nb]):
				dist[nb] = nd
	return dist


static func _desired_layer(st: GameState, p: Dictionary) -> String:
	var side := String(p["faction"])
	var pd := st.pressure_depth(p)
	var req := _required_layers(st, p, side)
	if not req.is_empty():
		# 任务判据指向具体层：在该方「未满足的层」里，优先挑压力舱可达且有牌的
		for l in req:
			if int(Rules.LAYER_DEPTH.get(String(l), 1)) <= pd and _deck_size(st, String(l)) > 0:
				return String(l)
		# 所需层全部超出压力舱 → 仍返回首个所需层，让海表换艇逻辑升级潜艇（而非永远困在浅层）
		return String(req[0])
	# 通用启发式（distinct／same_species／deep_total／econ／total／batch／star／star_or_same）
	var order := _generic_layer_order(st, p, side)
	for l in order:
		if int(Rules.LAYER_DEPTH.get(String(l), 1)) <= pd and _deck_size(st, String(l)) >= 3:
			return String(l)
	for l in order:
		if int(Rules.LAYER_DEPTH.get(String(l), 1)) <= pd and _deck_size(st, String(l)) > 0:
			return String(l)
	for l in order:
		if int(Rules.LAYER_DEPTH.get(String(l), 1)) <= pd:
			return String(l)
	return String(order[0]) if not order.is_empty() else "透光层"


# 从任务卡 spec 反推所需层：按「未满足配额的层在前」返回层名数组
#   layers   → 仅返回尚未满足配额者（按 spec 顺序＝优先次序）；如 M1c 先透光 1、再弱光 2
#   layer_any→ 返回 spec.layers 数组（任一即可）
#   其余类型 → 返回 []（走 _generic_layer_order 通用启发式）
static func _required_layers(st: GameState, p: Dictionary, side: String) -> Array:
	var t: Dictionary = Rules.task_by_id(st.task_id)
	if t.is_empty():
		return []
	var spec = t.get("sci_spec" if side == "sci" else "pirate_spec", {})
	if not (spec is Dictionary) or (spec as Dictionary).is_empty():
		return []
	var sp := spec as Dictionary
	var done_layers: Dictionary = (st.phase_stats[side] as Dictionary)["layers"]
	var out: Array = []
	match String(sp.get("type", "")):
		"layers":
			var req: Dictionary = sp["layers"]
			for k in req.keys():
				if int(done_layers.get(k, 0)) < int(req[k]):
					out.append(String(k))
		"layer_any":
			for l in (sp["layers"] as Array):
				out.append(String(l))
	return out


# 通用层优先序（任务判据不指向具体层时的兜底启发式）
static func _generic_layer_order(st: GameState, p: Dictionary, side: String) -> Array:
	var task := st.task_id
	if task.begins_with("M1"):
		var done_layers: Dictionary = (st.phase_stats[side] as Dictionary)["layers"]
		if int(done_layers.get("透光层", 0)) >= 2:
			return ["弱光层", "透光层", "深海层"]
		return ["透光层", "弱光层", "深海层"]
	if task.begins_with("M5"):
		return ["深海层", "深渊层", "超深渊层", "透光层"]
	if side == "sci":
		# 分析等待＝牌面原值后，深层的长等待＋远距离往返在短阶段内难以回本；
		# 科考优先中浅层的快速完成率（弱光 1–2 回合、透光 1 回合）
		if task.begins_with("M3"):
			return ["弱光层", "深海层", "透光层", "深渊层", "超深渊层"]
		return ["弱光层", "透光层", "深海层", "深渊层", "超深渊层"]
	return ["透光层", "弱光层", "深海层", "深渊层"]


static func _should_bank(st: GameState, p: Dictionary, pending: int) -> bool:
	if st.free_capacity(p) <= 1:
		return true
	# 任务感知：layers／layer_any 判据只需极少量样本即可推进任务，
	# 分析轨的「等待计时」才是瓶颈 → 攒够当前优先层的缺口就回舱（提前 1–2 回合完成）
	var need := _priority_need(st, p)
	if need > 0 and pending >= mini(need, st.capacity(p)):
		return true
	if String(p["faction"]) == "pirate":
		return pending >= 2
	if st.task_id.begins_with("M4"):
		return pending >= 1
	# 科考：阶段可能被对手「抢先达成」提前结束，分析轨必须尽早开始计时，
	# 因此攒到 2 件就回舱交付（此前等到 3 件，常来不及在阶段结束前完成分析）。
	return pending >= 2


# 当前「优先层」还差几件完成（仅 layers／layer_any 判据；其余类型返回 0＝沿用原有阈值）
static func _priority_need(st: GameState, p: Dictionary) -> int:
	var t := Rules.task_by_id(st.task_id)
	if t.is_empty():
		return 0
	var side := String(p["faction"])
	var spec = t.get("sci_spec" if side == "sci" else "pirate_spec", {})
	if not (spec is Dictionary):
		return 0
	var sp := spec as Dictionary
	var done: Dictionary = (st.phase_stats[side] as Dictionary)["layers"]
	match String(sp.get("type", "")):
		"layers":
			var req: Dictionary = sp["layers"]
			for k in req.keys():          # 字典顺序＝任务卡给出的层优先次序
				var gap := int(req[k]) - int(done.get(k, 0))
				if gap > 0:
					return gap
			return 0
		"layer_any":
			var have := 0
			for l in (sp["layers"] as Array):
				have += int(done.get(String(l), 0))
			return maxi(0, int(sp.get("n", 1)) - have)
	return 0


# 分析轨上是否有「非当回合入轨」的样本（fresh 样本同回合不可推进，用 I6 也是白费）
static func _has_advanceable_track(p: Dictionary) -> bool:
	for s in (p["track"] as Array):
		if not bool(s.get("fresh", false)):
			return true
	return false


static func _pending_samples(p: Dictionary) -> int:
	return (p["carried"] as Array).size()   # 仅「随身未交付」；分析轨样本已在处理中


static func _should_switch_sub(st: GameState, p: Dictionary) -> bool:
	var want := _best_sub_for(st, p)
	if want == "" or want == String(p["sub"]):
		return false
	var cur_pressure := int(Rules.SUBMERSIBLES[String(p["sub"])]["pressure"])
	var depth := int(Rules.LAYER_DEPTH.get(_desired_layer(st, p), 1))
	if depth > cur_pressure:
		var want_pressure := int(Rules.SUBMERSIBLES[want]["pressure"])
		return want_pressure >= depth
	# 目标深度当前艇可覆盖时：若换艇更快（如蛟龙 → 深海勇士），仍值得一换
	return int(Rules.SUBMERSIBLES[want]["speed"]) > int(Rules.SUBMERSIBLES[String(p["sub"])]["speed"])


static func _best_sub_for(st: GameState, p: Dictionary) -> String:
	var depth := int(Rules.LAYER_DEPTH.get(_desired_layer(st, p), 1))
	if depth >= 4:
		return "fendouzhe"
	# 深度 ≤3：深海勇士（推进 2）压力覆盖同为 3 且更快；蛟龙的工具值当前不参与结算
	return "shenhai"


static func _depth_gap(cur_layer: String, target_layer: String) -> int:
	if cur_layer == "" or target_layer == "":
		return 1
	return absi(int(Rules.LAYER_DEPTH.get(cur_layer, 1)) - int(Rules.LAYER_DEPTH.get(target_layer, 1)))


static func _has_item(p: Dictionary, item_id: String) -> bool:
	return (p["items"] as Array).has(item_id)


## 从 from_idx 沿 dir 方向（离开中央泊位）查找本翼是否还有牌
static func _has_card_ahead(cells: Array, from_idx: int, dir: int, center: int) -> bool:
	var i := from_idx
	while i >= 0 and i < cells.size() and i != center:
		if cells[i] != null:
			return true
		i += dir
	return false


## 本翼前方是否还有牌；已到端头时再看同层环上下一条牌区是否有牌（可跨区抢牌）
## allow_cross＝false 时只在本人牌区内寻找，不驶入他人牌区（携带样本时避免回程绕远）
static func _has_card_ahead_ring(st: GameState, p: Dictionary, cells: Array, from_idx: int,
		dir: int, center: int, allow_cross: bool = true) -> bool:
	if _has_card_ahead(cells, from_idx, dir, center):
		return true
	if not allow_cross:
		return false
	var pos := int(p["out_pos"])
	var last_idx := cells.size() - 1
	var at_end := (dir < 0 and pos == 0) or (dir > 0 and pos == last_idx)
	if not at_end:
		return false
	var nb := st.area_neighbor(int(p.get("area_owner", int(p["id"]))),
		String(p["area_layer"]), dir)
	if nb < 0:
		return false
	var nb_area: Dictionary = st.areas.get(nb, {})
	if nb_area.is_empty():
		return false
	var nb_cells: Array = nb_area["cells"]
	var nb_center := int(nb_area["center"])
	var i := last_idx if dir < 0 else 0
	while i >= 0 and i < nb_cells.size() and i != nb_center:
		if nb_cells[i] != null:
			return true
		i += dir
	return false


static func _deck_size(st: GameState, layer: String) -> int:
	var d = st.decks.get(layer, [])
	if d is Array:
		return (d as Array).size()
	return 0
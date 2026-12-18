class_name GameState
extends RefCounted
## 对局状态机：玩家／牌堆／个人牌区／回合与阶段／分析轨／计分／动作 API／日志。
## 与界面解耦：可被 AI 自测直接驱动。

const SIDES := ["sci", "pirate"]

var rng := RandomNumberGenerator.new()
var phases_total := Rules.PHASES
var real_players := 1

var players: Array = []
var decks: Dictionary = {}          # 层 → Array[卡牌]

var phase := 0                      # 1 起；0＝未开始
var round_num := 0
var phase_over := true
var phase_winner := ""
var task_id := ""
var finished := false

var phase_first_side := "sci"       # 本阶段先手方（阶段级判定，阶段内所有回合沿用）
var turn_queue: Array = []
var turn_index := -1
var current_player_id := -1
var current_side := ""
var waiting_for_input := false

var question_pending: Dictionary = {}
var phase_stats: Dictionary = {}
var events: Array = []              # 供界面消费的事件队列

# 水下博弈标记（海盗布雷／科考检查点）：元素 {"cell": Vector2i, "owner": 玩家索引, "kind": "mine"|"checkpoint"}
# 效果：「可进入但有代价」——科考进水雷格→本回合禁出舱；海盗闯检查点→随机弃 1 件随身样本；阶段结束全部收回
var markers: Array = []
var markers_placed := 0             # 本局放置标记次数（回归统计用）

# 舱外个人牌区（2026-11-05 定案）：每位玩家各 1 条「中央泊位＋左右各 3 格」，各自从所在层牌堆发牌。
# 结构：{玩家 id: {"owner": int, "layer": 层名, "len": int, "center": int, "cells": Array}}
# cells[center]＝中央泊位（始终 null），左翼 cells[0..center-1]、右翼 cells[center+1..len]。
# 同层玩家的牌区首尾相接成一个环：右端→下一位左端／左端→上一位右端，可走进他人牌区抢牌；
# 中央泊位只作本人的回舱点，访客可穿过。
var areas: Dictionary = {}


func _init(total_players: int = 4, real_players_arg: int = 1, phases_arg: int = 5, seed_value: int = 0,
		human_faction: String = "", seat_factions: Array = []) -> void:
	real_players = clampi(real_players_arg, 0, total_players)
	phases_total = maxi(1, phases_arg)
	if seed_value == 0:
		rng.randomize()
	else:
		rng.seed = seed_value
	_setup_players(total_players, human_faction, seat_factions)
	_build_decks()
	start_phase()


# ==================== 初始化 ====================

## seating 可由大厅「自由组队」直接传入：按座位顺序给出每人的阵营，
## 允许 1v3 / 2v2 / 3v1；只要两边都有人、字符合法就采用，否则回退到规则默认分座。
func _setup_players(total_players: int, human_faction: String = "", seat_factions: Array = []) -> void:
	total_players = clampi(total_players, 2, 4)
	var seating: Array = (Rules.SEATING.get(total_players, ["sci", "pirate"]) as Array).duplicate()
	var custom: Array = []
	if seat_factions.size() == total_players:
		var valid := true
		for f in seat_factions:
			var sf := String(f)
			if sf != "sci" and sf != "pirate":
				valid = false
				break
			custom.append(sf)
		if valid and custom.has("sci") and custom.has("pirate"):
			seating = custom
		else:
			custom.clear()
	# 未自定义时沿用旧行为：玩家固定坐在 0 号位，可按 human_faction 旋转座位。
	if custom.is_empty() and human_faction == "pirate":
		var pidx := seating.find("pirate")
		if pidx > 0:
			seating = seating.slice(pidx) + seating.slice(0, pidx)
	var faction_slot := {"sci": 0, "pirate": 0}
	players = []
	for i in range(seating.size()):
		var faction := String(seating[i])
		var slot := int(faction_slot[faction])
		faction_slot[faction] = slot + 1
		var chars: Array = Rules.CHARACTERS[faction]
		var ch: Dictionary = chars[slot % chars.size()]
		# 起始艇按【全局玩家序号】分配，两阵营不再复用同一批艇型（4 人局四艇各异）
		var sub_id := String(Rules.SUB_ORDER[i % Rules.SUB_ORDER.size()])
		var p := {
			"id": i,
			"name": "%s%d" % [Rules.FACTION_NAME[faction], slot + 1],
			"faction": faction,
			"role": String(ch["name"]),
			"is_ai": i >= real_players,
			"o2_max": int(ch["o2"]),
			"o2": int(ch["o2"]),
			"ap": 0,
			"steps_left": 0,     # 当前 1 AP 剩余的潜艇步数（推进值额度）
			"tunnel_used": false, # 本次 AP 步数额度内是否已用过海底隧道（规则：每次移动 AP 至多 1 次）
			"sub": sub_id,
			# 生成位置：海表副对角线两角（AI 按阵营；真人随后在开局弹窗中自选）
			"pos": MapModel.SEA_CORNER_BY_FACTION.get(faction, MapModel.DOCK),
			"dock_anchor": "right" if faction == "sci" else "left",   # 回港显示在对应一侧的母船框
			"carried": [],
			"track": [],
			"cap_bonus": 0,
			"items": [],
			"area_layer": "",      # 当前所在牌区的层（舱内为空）
			"area_owner": i,       # 当前所在牌区的归属玩家（舱内／待在自己牌区＝本人）
			"out_pos": 0,
			"outside": false,
			"berth_free_step": false,  # 中央泊位→任一舷第 1 格的首步不计氧
			"score": 0,
			"temp_speed": 0,
			"temp_pressure": 0,
			"pending_speed_mod": 0,
			"pending_o2_extra": 0,
			# 事件「下一回合生效」修正：在玩家自己的回合开始时结算，随后清零
			"next_speed_mod": 0,     # 下一回合推进值修正（speed／move_bonus／热液速度分支）
			"next_no_tunnel": false, # 下一回合禁用隧道
			"next_o2_extra": 0,      # 下一回合下一次移动额外耗氧
			"next_pressure_mod": 0,  # 下一回合压力舱深一档
			"no_tunnel": false,         # 本回合禁用隧道（E7 洋流逆转／遭声呐干扰）
			"no_item_this_turn": false, # 本回合禁用道具（E9 装备受潮）
			"no_out_this_turn": false,  # 本回合禁止出舱（进入敌对方水雷格的代价）
			"free_return_cabin": false, # 本回合回舱不计格（I8 应急浮力袋）
			"jam_turns": 0,             # 待生效的声呐干扰回合数（对方施放，下一回合起效）
			"jammed": false,            # 本回合是否处于被干扰状态（推进 −1、禁用隧道）
			"actions_this_turn": 0,
			"last_sold_layer": "",      # 同层连售（B 奖励）判定：上一件完成样本的层
		}
		players.append(p)


func _build_decks() -> void:
	decks = {}
	for layer in Rules.LAYERS:
		var deck: Array = []
		for c in Rules.CREATURES:
			if String(c["layer"]) == layer:
				for i in range(Rules.COPIES_PER_SPECIES):
					deck.append((c as Dictionary).duplicate(true))
		var ev_pool: Array = []
		for e in Rules.EVENTS:
			ev_pool.append((e as Dictionary).duplicate(true))
		_shuffle(ev_pool)
		for i in range(mini(Rules.EVENT_POOL_SIZE, ev_pool.size())):
			deck.append(ev_pool[i])
		var q_pool: Array = []
		for q in Rules.QUESTIONS:
			q_pool.append((q as Dictionary).duplicate(true))
		_shuffle(q_pool)
		for i in range(mini(Rules.QUESTION_POOL_SIZE, q_pool.size())):
			deck.append(q_pool[i])
		_shuffle(deck)
		decks[layer] = deck


func _shuffle(arr: Array) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t = arr[i]
		arr[i] = arr[j]
		arr[j] = t


# ==================== 查询 ====================

func player(id: int) -> Dictionary:
	if id < 0 or id >= players.size():
		return {}
	return players[id]


func sub_of(p: Dictionary) -> Dictionary:
	return Rules.SUBMERSIBLES.get(String(p["sub"]), {})


func capacity(p: Dictionary) -> int:
	return int(sub_of(p)["capacity"]) + int(p["cap_bonus"])


func occupied(p: Dictionary) -> int:
	var n := 0
	for s in p["carried"]:
		n += int(s["size"])
	for s in p["track"]:
		n += int(s["size"])
	return n


func free_capacity(p: Dictionary) -> int:
	return capacity(p) - occupied(p)


func speed_of(p: Dictionary) -> int:
	var s := int(sub_of(p)["speed"]) + int(p["temp_speed"]) + int(p["pending_speed_mod"])
	if bool(p["jammed"]):
		s -= Rules.JAM_SPEED_PENALTY
	return maxi(1, s)


func pressure_depth(p: Dictionary) -> int:
	return int(sub_of(p)["pressure"]) + int(p["temp_pressure"])


func count_side(side: String) -> int:
	var n := 0
	for p in players:
		if String(p["faction"]) == side:
			n += 1
	return n


func _side_player_ids(side: String) -> Array:
	var out: Array = []
	for p in players:
		if String(p["faction"]) == side:
			out.append(int(p["id"]))
	return out


func side_total(side: String) -> int:
	var n := 0
	for p in players:
		if String(p["faction"]) == side:
			n += int(p["score"])
	return n


func completion_rate(side: String) -> float:
	var base := int(Rules.BASE_SCORE[side]) * count_side(side)
	if base <= 0:
		return 0.0
	return float(side_total(side)) / float(base)


func results() -> Array:
	var out: Array = []
	for side in SIDES:
		var n := count_side(side)
		var total := side_total(side)
		var base := int(Rules.BASE_SCORE[side]) * n
		out.append({
			"side": side, "name": Rules.FACTION_NAME[side], "players": n,
			"total": total, "base": base,
			"rate": (float(total) / float(base) if base > 0 else 0.0),
		})
	out.sort_custom(func(a, b): return float(a["rate"]) > float(b["rate"]))
	return out


func can_act() -> bool:
	if finished or phase_over or current_player_id < 0:
		return false
	# 答题卡必须先作答：未结算的答题卡不允许继续行动，避免绕过答题直接消耗 AP，
	# 也避免回合结束时问题被静默丢弃（答题本身不是 AP 动作，见 answer_question）。
	if not question_pending.is_empty():
		return false
	var p := player(current_player_id)
	return int(p["ap"]) > 0 or int(p["steps_left"]) > 0


func current_actor() -> Dictionary:
	return player(current_player_id)


func task_info() -> Dictionary:
	return Rules.task_by_id(task_id)


func task_text(side: String) -> String:
	var t := task_info()
	if t.is_empty():
		return ""
	return String(t.get(side + "_text", ""))


# 潜艇当前可走的「单步」相邻格（逐格移动；含免费的海表进出）
func step_options(p: Dictionary) -> Array:
	if bool(p["outside"]):
		return []
	if int(p["ap"]) <= 0 and int(p["steps_left"]) <= 0:
		return []
	var opts := MapModel.step_targets(p["pos"], pressure_depth(p))
	if bool(p["no_tunnel"]):
		var tp := MapModel.tunnel_partner(p["pos"])
		if tp.x >= 0:
			opts.erase(tp)
	# 规则：每次移动 AP 至多使用 1 次海底隧道。steps_left>0 表示当前 AP 额度尚未用尽，
	# 此时若已用过隧道，隧道目标不再可选；steps_left==0 时下一格移动会开启新额度，故仍允许。
	if bool(p.get("tunnel_used", false)) and int(p["steps_left"]) > 0:
		var tp2 := MapModel.tunnel_partner(p["pos"])
		if tp2.x >= 0:
			opts.erase(tp2)
	# 标记「可进入但有代价」：不阻断移动，代价在进入后结算（见 _apply_marker_penalty）
	return opts


## 玩家当前所在的牌区（舱内＝自己的牌区；出舱后可能站在他人牌区里）
func area_of(p: Dictionary) -> Dictionary:
	var owner_id := int(p.get("area_owner", int(p["id"])))
	if not areas.has(owner_id):
		owner_id = int(p["id"])
	if not areas.has(owner_id):
		return {}
	return areas[owner_id]


## 同层牌区环：该层所有个人牌区按玩家 id 顺时针排序（与四边牌区的位序一致）
func ring_ids(layer: String) -> Array:
	var ids: Array = []
	for owner_v in areas.keys():
		var a: Dictionary = areas[owner_v]
		if String(a["layer"]) == layer:
			ids.append(int(owner_v))
	ids.sort()
	return ids


## 环上的相邻牌区主人：dir=-1 上一位／+1 下一位；该层只有这一条牌区时返回 -1（尽头）
func area_neighbor(owner_id: int, layer: String, dir: int) -> int:
	var ids := ring_ids(layer)
	if ids.size() <= 1:
		return -1
	var idx := ids.find(owner_id)
	if idx < 0:
		return -1
	return int(ids[(idx + (1 if dir > 0 else -1) + ids.size()) % ids.size()])


## 舱外沿环走回自己中央泊位的步数（dir=-1 向左／+1 向右）；无路时返回 -1。供 AI 预留氧气。
func steps_home(p: Dictionary, dir: int) -> int:
	var ids := ring_ids(String(p["area_layer"]))
	var owner_id := int(p.get("area_owner", int(p["id"])))
	var a := ids.find(owner_id)
	var b := ids.find(int(p["id"]))
	if a < 0 or b < 0:
		return -1
	var n := ids.size()
	var last_idx := Rules.SHARED_AREA_LEN - 1
	var center := Rules.SHARED_AREA_CENTER
	var pos := int(p["out_pos"])
	if dir > 0:
		# 待在自己牌区：向右还没越过泊位时会先到泊位直接回舱
		if a == b and pos <= center:
			return center - pos
		if n <= 1:
			return -1
		if a == b:
			return (last_idx - pos) + 1 + (n - 1) * (last_idx + 1) + center
		return (last_idx - pos) + 1 + ((b - a - 1 + n) % n) * (last_idx + 1) + center
	if a == b and pos >= center:
		return pos - center
	if n <= 1:
		return -1
	if a == b:
		return pos + 1 + (n - 1) * (last_idx + 1) + center
	return pos + 1 + ((a - b - 1 + n) % n) * (last_idx + 1) + center


# ==================== 事件队列 ====================

func push_event(d: Dictionary) -> void:
	events.append(d)
	if events.size() > 400:
		events = events.slice(events.size() - 200)


func drain_events() -> Array:
	var out := events
	events = []
	return out


func _log(text: String) -> void:
	push_event({"type": "log", "text": text})


# ==================== 阶段与回合 ====================

func start_phase() -> void:
	phase += 1
	if phase > phases_total:
		finished = true
		push_event({"type": "game_over"})
		return
	round_num = 0
	phase_over = false
	phase_winner = ""
	# 每阶段从 3 张备选中随机抽 1 张（用类内 rng，保证固定种子可复现）
	var variants = Rules.TASKS.get("M%d" % phase, [])
	if variants is Array and not (variants as Array).is_empty():
		var pick: Dictionary = (variants as Array)[rng.randi_range(0, (variants as Array).size() - 1)]
		task_id = String(pick["id"])
	else:
		task_id = "M%d" % phase
	# 先手为阶段级判定：阶段 1 科考先手；其后由上一阶段完成率低方（败方）先手，平局保持上一阶段先手方
	if phase == 1:
		phase_first_side = "sci"
	else:
		var rs_p := completion_rate("sci")
		var rp_p := completion_rate("pirate")
		if absf(rs_p - rp_p) >= 0.0001:
			phase_first_side = "sci" if rs_p < rp_p else "pirate"
	_reset_phase_stats()
	_phase_reset_players()
	_prepare_all_areas()
	push_event({"type": "phase_start", "task": task_id})
	_begin_round()


# 阶段切换：角色强制回舱；随身＋分析轨的样本全部放回原层公共牌堆（道具类保留）
func _phase_reset_players() -> void:
	var touched := {}
	for p in players:
		var all: Array = []
		all.append_array(p["carried"])
		all.append_array(p["track"])
		for s in all:
			var layer := String(s["layer"])
			if decks.has(layer):
				decks[layer].append(_sample_to_card(s))
				touched[layer] = true
		p["outside"] = false
		p["out_pos"] = 0
		p["area_layer"] = ""
		p["area_owner"] = int(p["id"])
		p["steps_left"] = 0
		p["tunnel_used"] = false
		p["berth_free_step"] = false
		p["o2"] = p["o2_max"]
		p["carried"] = []
		p["track"] = []
		p["jam_turns"] = 0
		p["jammed"] = false
		p["free_return_cabin"] = false
		p["last_sold_layer"] = ""
		p["temp_speed"] = 0
		p["temp_pressure"] = 0
		# 移动类临时修正与「下一回合」修正一律在阶段末清零，避免跨阶段滞留
		p["pending_speed_mod"] = 0
		p["pending_o2_extra"] = 0
		p["next_speed_mod"] = 0
		p["next_no_tunnel"] = false
		p["next_o2_extra"] = 0
		p["next_pressure_mod"] = 0
		if not all.is_empty():
			_log("%s 阶段切换：强制回舱，%d 件未完成样本放回牌堆" % [String(p["name"]), all.size()])
	for layer in touched.keys():
		_shuffle(decks[layer])
	# 阶段结束：所有标记收回（不跨阶段累积）
	if not markers.is_empty():
		_log("阶段切换：收回全场 %d 个标记（水雷／检查点）" % markers.size())
	markers = []
	# 阶段结束：个人牌区清空，牌全部归还各自层公共牌堆
	_reset_areas()


# 样本字典还原为可入堆的完整生物卡（补 kind 字段，防止后续翻出时崩溃）
func _sample_to_card(s: Dictionary) -> Dictionary:
	return {
		"id": String(s["id"]), "kind": "creature", "name": String(s["name"]), "layer": String(s["layer"]),
		"size": int(s["size"]), "analysis": int(s["analysis"]), "sci": int(s["sci"]), "eco": int(s["eco"]),
		"star": bool(s["star"]), "trivia": String(s.get("trivia", "")),
	}


func _begin_round() -> void:
	round_num += 1
	if round_num > Rules.ROUNDS_PER_PHASE:
		_end_phase("回合用尽")
		return
	# 先手为阶段级判定：同一阶段内所有回合沿用同一先手方（见 start_phase），不再每回合重算
	var first := phase_first_side
	var second := "pirate" if first == "sci" else "sci"
	turn_queue = []
	for id in _side_player_ids(first):
		turn_queue.append(id)
	for id in _side_player_ids(second):
		turn_queue.append(id)
	turn_index = -1
	# 每回合开始：各玩家个人牌区补满空格（取消「经过即补」）
	if Rules.AREA_REFILL_EACH_ROUND:
		refill_areas()
	push_event({"type": "round_start", "round": round_num, "first": first})
	_advance_turn()


func _advance_turn() -> void:
	if finished or phase_over:
		return
	# 上一行动者的回合到此结束：结算其分析轨（完整回合语义；回舱当回合不推进）
	if turn_index >= 0 and turn_index < turn_queue.size():
		_advance_tracks(player(int(turn_queue[turn_index])), 1, true)
		if finished or phase_over:
			return
	turn_index += 1
	if turn_index >= turn_queue.size():
		_begin_round()
		return
	current_player_id = int(turn_queue[turn_index])
	var p := player(current_player_id)
	current_side = String(p["faction"])
	p["ap"] = Rules.AP_PER_TURN
	p["steps_left"] = 0
	# 回合开始：本回合的移动类临时修正重置后，再结算「下一回合生效」的事件修正
	# （temp_*／pending_o2_extra 只在本回合内有效，避免跨回合滞留累积）
	p["temp_speed"] = int(p["next_speed_mod"])
	p["temp_pressure"] = int(p["next_pressure_mod"])
	p["pending_o2_extra"] = int(p["next_o2_extra"])
	p["no_tunnel"] = bool(p["next_no_tunnel"])
	p["pending_speed_mod"] = 0        # 免费步/推进修正为「一次性」，每回合重新累积
	p["next_speed_mod"] = 0
	p["next_no_tunnel"] = false
	p["next_o2_extra"] = 0
	p["next_pressure_mod"] = 0
	p["no_item_this_turn"] = false
	p["no_out_this_turn"] = false
	p["free_return_cabin"] = false
	p["actions_this_turn"] = 0
	p["tunnel_used"] = false
	# 声呐干扰结算：被干扰方在紧接着的下一个自己回合承受推进 −1 与隧道禁用
	p["jammed"] = false
	if int(p["jam_turns"]) > 0:
		p["jam_turns"] = int(p["jam_turns"]) - 1
		p["jammed"] = true
		p["no_tunnel"] = true
		_log("%s 遭声呐干扰：本回合推进 −%d 格、无法使用海底隧道" % [String(p["name"]), Rules.JAM_SPEED_PENALTY])
	question_pending = {}
	check_phase_task()
	if finished or phase_over:
		return
	waiting_for_input = not bool(p["is_ai"])
	push_event({"type": "turn_start", "player": current_player_id})


func end_phase_and_continue() -> void:
	if finished or not phase_over:
		return
	if phase >= phases_total:
		finished = true
		push_event({"type": "game_over"})
		return
	start_phase()


func _end_phase(reason: String) -> void:
	phase_over = true
	phase_winner = ""
	question_pending = {}
	waiting_for_input = false
	_log("阶段 %d 结束（%s）：双方均未达成任务" % [phase, reason])
	push_event({"type": "phase_end", "side": ""})


func _reset_phase_stats() -> void:
	phase_stats = {}
	for side in SIDES:
		phase_stats[side] = {
			"total": 0, "layers": {}, "species": {}, "species_layer": {},
			"star": 0, "eco_gained": 0, "max_batch": 0,
		}


func check_phase_task() -> void:
	if phase_over or finished:
		return
	for side in SIDES:
		if _task_achieved(side):
			_award_phase(side)
			return


func _task_achieved(side: String) -> bool:
	var t := task_info()
	if t.is_empty():
		return false
	var key := "sci_spec" if side == "sci" else "pirate_spec"
	var spec = t.get(key, {})
	if not (spec is Dictionary) or (spec as Dictionary).is_empty():
		return false
	return _spec_met(phase_stats[side], spec as Dictionary)


# 通用任务判据求值：按 spec["type"] 分派（新增任务只需在 rules.gd 里加数据）
func _spec_met(st: Dictionary, spec: Dictionary) -> bool:
	var layers: Dictionary = st["layers"]
	var species: Dictionary = st["species"]
	var species_layer: Dictionary = st["species_layer"]
	match String(spec.get("type", "")):
		"layers":
			var req: Dictionary = spec["layers"]
			for k in req.keys():
				if int(layers.get(k, 0)) < int(req[k]):
					return false
			return true
		"layer_any":
			var sum_n := 0
			for l in (spec["layers"] as Array):
				sum_n += int(layers.get(l, 0))
			return sum_n >= int(spec.get("n", 1))
		"distinct":
			return species.size() >= int(spec.get("n", 1))
		"same_species":
			for k in species_layer:
				if int(species_layer[k]) >= int(spec.get("n", 2)):
					return true
			return false
		"deep_total":
			var deep := int(layers.get("深海层", 0)) + int(layers.get("深渊层", 0)) + int(layers.get("超深渊层", 0))
			return deep >= int(spec.get("deep", 1)) or int(st["total"]) >= int(spec.get("total", 3))
		"econ":
			return int(st["eco_gained"]) >= int(spec.get("n", 1))
		"total":
			return int(st["total"]) >= int(spec.get("n", 1))
		"batch":
			return int(st["max_batch"]) >= int(spec.get("n", 2))
		"star":
			return int(st["star"]) >= int(spec.get("n", 1))
		"star_or_same":
			if int(st["star"]) >= 1:
				return true
			for k in species_layer:
				if int(species_layer[k]) >= 2:
					return true
			return false
	return false


func _award_phase(side: String) -> void:
	phase_over = true
	phase_winner = side
	question_pending = {}
	waiting_for_input = false
	var p := _trigger_player(side)
	var t := task_info()
	if not p.is_empty():
		p["score"] += 6
		_log("%s 率先达成【%s】→ %s ＋6，阶段 %d 立即结束" % [
			Rules.FACTION_NAME[side], String(t.get("name", "")), String(p["name"]), phase])
	push_event({"type": "phase_end", "side": side})


func _trigger_player(side: String) -> Dictionary:
	var cur := player(current_player_id)
	if not cur.is_empty() and String(cur["faction"]) == side:
		return cur
	var ids := _side_player_ids(side)
	if ids.is_empty():
		return {}
	return player(int(ids[0]))


# ==================== 牌堆与个人牌区 ====================

func _draw_card(layer: String) -> Dictionary:
	if not decks.has(layer):
		return {}
	var deck: Array = decks[layer]
	if deck.is_empty():
		return {}
	var c = deck.pop_back()
	if c is Dictionary:
		return c
	return {}


## 出舱前确保本人在这一层拥有自己的牌区；原牌区在别的层时，先把旧牌退回旧层牌堆再重建
func _ensure_area(owner_id: int, layer: String) -> void:
	if layer == "":
		return
	if areas.has(owner_id):
		var old: Dictionary = areas[owner_id]
		if String(old["layer"]) == layer:
			_normalize_area(old)
			return
		_relocate_guests(owner_id)
		_return_area_cards(old)
	var area := {
		"owner": owner_id,
		"layer": layer,
		"len": Rules.SHARED_AREA_LEN - 1,
		"center": Rules.SHARED_AREA_CENTER,
		"cells": [],
	}
	areas[owner_id] = area
	_normalize_area(area)
	_refill_area(area)      # 首次建立即补满；此后仅在每回合开始补牌


func _normalize_area(area: Dictionary) -> void:
	area["len"] = Rules.SHARED_AREA_LEN - 1
	area["center"] = Rules.SHARED_AREA_CENTER
	var cells: Array = area["cells"]
	while cells.size() < Rules.SHARED_AREA_LEN:
		cells.append(null)


## 牌区迁移前：把还站在该牌区里的其他玩家送回自己的中央泊位（同层每人都有牌区）
func _relocate_guests(owner_id: int) -> void:
	var host_name := String(player(owner_id).get("name", ""))
	for q in players:
		if int(q["id"]) == owner_id or not bool(q["outside"]):
			continue
		if int(q.get("area_owner", -1)) != owner_id:
			continue
		var own: Dictionary = areas.get(int(q["id"]), {})
		if own.is_empty():
			continue
		q["area_owner"] = int(q["id"])
		q["area_layer"] = String(own["layer"])
		q["out_pos"] = int(own["center"])
		q["berth_free_step"] = true
		_log("%s 的牌区迁往别层，%s 回到自己的中央泊位" % [host_name, String(q["name"])])


## 阶段开始：每位玩家在自己的所在层建立个人牌区（海表玩家落在最浅层），四个牌区常显
func _prepare_all_areas() -> void:
	for p in players:
		var layer := MapModel.layer_of(p["pos"])
		if layer == "":
			layer = Rules.LAYERS[0]
		_ensure_area(int(p["id"]), layer)


# 每回合开始：把各玩家个人牌区的空格补满（取消「经过即补」）
func refill_areas() -> void:
	for owner_v in areas.keys():
		_refill_area(areas[owner_v])


func _refill_area(area: Dictionary) -> void:
	var cells: Array = area["cells"]
	var center := int(area["center"])
	var layer := String(area["layer"])
	var owner_id := int(area.get("owner", -1))
	while cells.size() < Rules.SHARED_AREA_LEN:
		cells.append(null)
	# 有玩家站立的格不补牌：否则牌会「刷在人物脚下」，必须离开再回来才能结算，规则上说不通
	var blocked := {}
	for q in players:
		if bool(q["outside"]) and int(q.get("area_owner", -1)) == owner_id:
			blocked[int(q["out_pos"])] = true
	for i in range(cells.size()):
		if i == center or blocked.has(i):
			continue            # 中央泊位不放牌
		if cells[i] == null:
			var card := _draw_card(layer)
			if card.is_empty():
				return
			cells[i] = {"card": card, "face_up": false, "revealed": false}


# 阶段切换：个人牌区的牌全部归还各自层的公共牌堆
func _reset_areas() -> void:
	for owner_v in areas.keys():
		_return_area_cards(areas[owner_v])
	areas.clear()


func _return_area_cards(area: Dictionary) -> void:
	var deck: Array = decks.get(String(area["layer"]), [])
	for cell in (area["cells"] as Array):
		if cell != null:
			deck.append(cell["card"])
	_shuffle(deck)


func area_has_cards(area: Dictionary) -> bool:
	if area.is_empty():
		return false
	for cell in (area["cells"] as Array):
		if cell != null:
			return true
	return false


# ==================== 动作：舱外（个人牌区 · 同层成环）====================

## 出舱：side = -1 左舷／+1 右舷／0 自动（选有牌且牌更多的一翼，平手取右舷）
func act_dock_out(side: int = 0) -> bool:
	if not can_act():
		return false
	var p := current_actor()
	if bool(p["outside"]):
		return false
	if int(p["ap"]) <= 0:
		return false
	if MapModel.is_sea(p["pos"]):
		return false
	if bool(p["no_out_this_turn"]):
		_log("【水雷】%s 本回合禁止出舱（进入敌对方水雷格的代价）" % String(p["name"]))
		return false
	var layer := MapModel.layer_of(p["pos"])
	if layer == "":
		return false
	_ensure_area(int(p["id"]), layer)
	var area: Dictionary = areas[int(p["id"])]
	if not area_has_cards(area):
		_log("【%s】%s 的个人牌区两舷均已无牌，无法出舱" % [layer, String(p["name"])])
		return false
	var cells: Array = area["cells"]
	var center := int(area["center"])
	if side == 0:
		side = _choose_docking_side(cells, center)
	if side == 0 or _wing_card_count(cells, center, side) == 0:
		_log("【%s】%s 所选一舷已无牌，无法出舱" % [layer, String(p["name"])])
		return false
	p["outside"] = true
	p["area_owner"] = int(p["id"])
	p["area_layer"] = layer
	# 2026-11-02 起：出舱先泊入中央泊位，再由玩家选择左舷或右舷驶入第 1 格。
	# 这样人物始终从牌区正中开始，而不是直接跳到我方选定的翼端。
	p["out_pos"] = center
	p["berth_free_step"] = true
	p["steps_left"] = 0
	_spend(p, 1)
	_log("%s 从个人牌区中央泊位出舱：左舷 %d 张／右舷 %d 张，下一步驶入任一舷" % [
		String(p["name"]), _wing_card_count(cells, center, -1), _wing_card_count(cells, center, 1)])
	_after_action(p)
	return true


## 自动选舷：优先有牌的一翼；两翼都有牌时选牌更多者；平手取右舷（+1）
func _choose_docking_side(cells: Array, center: int) -> int:
	var left := _wing_card_count(cells, center, -1)
	var right := _wing_card_count(cells, center, 1)
	if left <= 0 and right <= 0:
		return 0
	if left > right:
		return -1
	return 1


## 舱外位置文案：中央泊位／左舷第 N 格／右舷第 N 格；站在他人牌区时附上主人名（供 UI 日志使用）
func outside_pos_text(p: Dictionary) -> String:
	var pos := int(p["out_pos"])
	var area := area_of(p)
	if area.is_empty():
		return "第 %d 格" % pos
	var center := int(area["center"])
	var text := "中央泊位" if pos == center else (
		"左舷第 %d 格" % (center - pos) if pos < center else "右舷第 %d 格" % (pos - center))
	var owner_id := int(p.get("area_owner", int(p["id"])))
	if owner_id != int(p["id"]):
		return "%s · %s 牌区" % [text, String(player(owner_id).get("name", ""))]
	return text


## 查询：当前所在牌区某一翼（-1 左舷／+1 右舷）剩余牌数（供 UI 与 AI 使用）
func wing_card_count(p: Dictionary, side: int) -> int:
	var area := area_of(p)
	if area.is_empty():
		return 0
	return _wing_card_count(area["cells"], int(area["center"]), side)


## 统计某一翼剩余牌数（从中央泊位向外数）
func _wing_card_count(cells: Array, center: int, side: int) -> int:
	var n := 0
	var i := center + side
	while i >= 0 and i < cells.size() and i != center:
		if cells[i] != null:
			n += 1
		i += side
	return n


func act_outside_move(dir: int) -> bool:
	if not can_act():
		return false
	var p := current_actor()
	if not bool(p["outside"]):
		return false
	dir = 1 if dir > 0 else -1
	var area := area_of(p)
	if area.is_empty():
		return false
	var owner_id := int(p.get("area_owner", int(p["id"])))
	var len_area := int(area["len"])
	var center := int(area["center"])
	var pos := int(p["out_pos"])
	var target := pos + dir
	var crossed := false
	# 牌区两端与同层下一位／上一位玩家的牌区相接（不是自己首尾循环）：
	# 右端继续向右＝下一位玩家牌区的左端，左端继续向左＝上一位玩家牌区的右端；
	# 该层只有这一条牌区时，两端就是尽头。
	if target < 0 or target > len_area:
		var next_id := area_neighbor(owner_id, String(area["layer"]), dir)
		if next_id < 0:
			_log("%s 已到牌区尽头：%s 目前只有这一条牌区" % [String(p["name"]), String(area["layer"])])
			return false
		area = areas[next_id]
		owner_id = next_id
		target = len_area if dir < 0 else 0
		crossed = true
	if target == center:
		if owner_id != int(p["id"]):
			# 访客穿过他人的中央泊位：停留但不可收舱，按普通一格结算（1 AP＋1 氧，不免氧）
			var cost_guest := 1 + int(p["pending_o2_extra"])
			p["pending_o2_extra"] = 0
			p["berth_free_step"] = false
			_spend(p, 1)
			p["o2"] = maxi(0, int(p["o2"]) - cost_guest)
			p["out_pos"] = target
			p["area_owner"] = owner_id
			p["area_layer"] = String(area["layer"])
			_log("%s 穿过 %s 的中央泊位（访客通行，不收舱）" % [
				String(p["name"]), String(player(owner_id).get("name", ""))])
			if int(p["o2"]) <= 0 and bool(p["outside"]):
				_forced_return(p)
			_after_action(p)
			return true
		# 回到自己的中央泊位：回舱（泊位只作回舱点，不作为两翼之间的通行点）
		var free_return := bool(p["free_return_cabin"])
		var cost := 0 if free_return else 1 + int(p["pending_o2_extra"])
		p["pending_o2_extra"] = 0
		p["berth_free_step"] = false
		if not free_return:
			_spend(p, 1)
		p["o2"] = maxi(0, int(p["o2"]) - cost)
		p["free_return_cabin"] = false
		p["out_pos"] = 0
		_return_cabin(p)
		_after_action(p)
		return true
	# 进入空格（该格无牌）：不耗氧（2026-11-02 定案）；进入有牌格仍 1 氧。
	# 从中央泊位驶入任一舷第 1 格是出舱首步：不扣氧（仍花 1 AP）。
	var cells_t: Array = area["cells"]
	var target_empty := target < cells_t.size() and cells_t[target] == null
	var free_berth_step := pos == center and bool(p["berth_free_step"]) and owner_id == int(p["id"])
	var cost2 := 0 if free_berth_step else (0 if target_empty and Rules.EMPTY_CELL_FREE_O2 else 1)
	cost2 += int(p["pending_o2_extra"])
	p["pending_o2_extra"] = 0
	p["berth_free_step"] = false
	_spend(p, 1)
	p["o2"] = maxi(0, int(p["o2"]) - cost2)
	p["out_pos"] = target
	p["area_owner"] = owner_id
	p["area_layer"] = String(area["layer"])
	if crossed:
		_log("%s 越过牌区边界：驶入 %s 的牌区%s" % [
			String(p["name"]), String(player(owner_id).get("name", "")), "右端" if dir < 0 else "左端"])
	_settle_outside_cell(p, target)
	if int(p["o2"]) <= 0 and bool(p["outside"]):
		_forced_return(p)
	_after_action(p)
	return true


func act_outside_stay() -> bool:
	if not can_act():
		return false
	var p := current_actor()
	if not bool(p["outside"]):
		return false
	var area := area_of(p)
	# 停在自己牌区的中央泊位时人物尚未下水，洗混不扣氧，且保留出舱首步免氧资格。
	var in_berth := not area.is_empty() and int(p.get("area_owner", int(p["id"]))) == int(p["id"]) \
		and int(p["out_pos"]) == int(area["center"])
	var cost := 0 if in_berth else 1
	cost += int(p["pending_o2_extra"])
	p["pending_o2_extra"] = 0
	_spend(p, 1)
	p["o2"] = maxi(0, int(p["o2"]) - cost)
	_shuffle_area_face_down(p)
	_log("%s 原地不动：洗混所在牌区的背面牌（剩 %d 氧）" % [String(p["name"]), int(p["o2"])])
	if int(p["o2"]) <= 0 and bool(p["outside"]):
		_forced_return(p)
	_after_action(p)
	return true


## 中央泊位直接收舱：0 AP／0 氧（取消出舱）。从翼侧走回泊位仍按「1 AP＋1 氧」回舱。
func act_outside_return() -> bool:
	if not can_act():
		return false
	var p := current_actor()
	if not bool(p["outside"]):
		return false
	var area := area_of(p)
	if area.is_empty():
		return false
	if int(p.get("area_owner", int(p["id"]))) != int(p["id"]):
		return false             # 站在他人牌区的泊位：只能穿行，不能收舱
	if int(p["out_pos"]) != int(area["center"]):
		return false
	p["pending_o2_extra"] = 0
	p["free_return_cabin"] = false
	p["berth_free_step"] = false
	p["out_pos"] = 0
	_log("%s 在中央泊位取消出舱，直接收舱（0 AP／0 氧）" % String(p["name"]))
	_return_cabin(p)
	_after_action(p)
	return true


func _shuffle_area_face_down(p: Dictionary) -> void:
	var area := area_of(p)
	if area.is_empty():
		return
	var cells: Array = area["cells"]
	var idxs: Array = []
	var cards: Array = []
	for i in range(cells.size()):
		var cell = cells[i]
		if cell != null and not bool(cell["face_up"]):
			idxs.append(i)
			cards.append(cell)
	_shuffle(cards)
	for i in range(idxs.size()):
		cells[int(idxs[i])] = cards[i]


func _settle_outside_cell(p: Dictionary, idx: int) -> void:
	var area := area_of(p)
	if area.is_empty():
		return
	var cells: Array = area["cells"]
	if idx < 0 or idx >= cells.size():
		return
	var cell = cells[idx]
	if cell == null:
		# 空格：牌堆枯竭或已被取走——本回合不补牌（下回合开始时统一补满）
		_log("%s 的牌位 %d 是空格（下回合补牌）" % [String(p["name"]), idx])
		return
	var card: Dictionary = cell["card"]
	if String(card["kind"]) == "creature":
		if free_capacity(p) >= int(card["size"]):
			_collect(p, card)
			cells[idx] = null
			push_event({"type": "card", "card": card,
				"text": "%s 采集【%s · %s】（载位 %d/%d）" % [String(p["name"]), String(card["name"]),
					String(card["layer"]), occupied(p), capacity(p)]})
		else:
			cell["face_up"] = true
			cell["revealed"] = true
			push_event({"type": "card", "card": card,
				"text": "载位不足（%d/%d），【%s】留在格上" % [occupied(p), capacity(p), String(card["name"])]})
	else:
		cells[idx] = null
		_resolve_noncreature(p, card)


func _resolve_noncreature(p: Dictionary, card: Dictionary) -> void:
	var kind := String(card["kind"])
	if kind == "event":
		_apply_event(p, card)
	elif kind == "question":
		if bool(p["is_ai"]):
			# AI 答题水平：约 3/4 答对（与 OceanLightAI 的待答处理保持一致）
			if rng.randf() < 0.75:
				var rid := String(card["reward"])
				_grant_item(p, rid)
				push_event({"type": "card", "card": card,
					"text": "AI 答对：%s → 获得【%s】" % [String(card["q"]), String(Rules.ITEMS[rid]["name"])]})
			else:
				push_event({"type": "card", "card": card,
					"text": "AI 答错（无惩罚）：%s" % String(card["trivia"])})
		else:
			question_pending = (card as Dictionary).duplicate(true)
			question_pending["owner"] = int(p["id"])
			push_event({"type": "question", "card": card})
	_return_used_card(p, card)


# 已结算的事件／答题牌随机插回本层公共牌堆（样本被采走则从牌堆移除）
func _return_used_card(p: Dictionary, card: Dictionary) -> void:
	var layer := String(p["area_layer"])
	if layer == "":
		return
	var deck: Array = decks.get(layer, [])
	deck.insert(rng.randi_range(0, deck.size()), card)


func _apply_event(p: Dictionary, card: Dictionary) -> void:
	push_event({"type": "card", "card": card,
		"text": "%s 遇到事件【%s】：%s" % [String(p["name"]), String(card["name"]), String(card["text"])]})
	var eff = card.get("effect", {})
	if not (eff is Dictionary) or (eff as Dictionary).is_empty():
		return
	_apply_effect(p, eff as Dictionary)


# 数据驱动效果分发：按 card["effect"]["type"] 执行，事件增删无需改代码
func _apply_effect(p: Dictionary, eff: Dictionary) -> void:
	var n := int(eff.get("n", 0))
	match String(eff.get("type", "")):
		"move_bonus":
			# 免费步改为「下一回合」生效：事件在舱外结算，同回合已无棋盘移动
			p["next_speed_mod"] = int(p["next_speed_mod"]) + n
			_log("%s 下一回合的移动可免费多走 %d 步" % [String(p["name"]), n])
		"speed":
			p["next_speed_mod"] = int(p["next_speed_mod"]) + n
			_log("%s 下一回合推进值 %+d 格（保底 1 格）" % [String(p["name"]), n])
		"score":
			p["score"] = int(p["score"]) + n
			_record_flat_score(p, n)
			_log("%s 立即获得 %d 分" % [String(p["name"]), n])
		"discard_carry":
			for i in range(maxi(1, n)):
				_discard_one(p)
		"discard_track":
			for i in range(maxi(1, n)):
				_discard_track_first(p)
		"o2":
			p["o2"] = mini(int(p["o2_max"]), int(p["o2"]) + n)
			_log("%s 氧补充至 %d" % [String(p["name"]), int(p["o2"])])
		"o2_extra":
			p["next_o2_extra"] = int(p["next_o2_extra"]) + n
			_log("%s 下一回合的下一次移动额外 −%d 氧" % [String(p["name"]), n])
		"no_tunnel":
			p["next_no_tunnel"] = true
			_log("%s 下一回合无法使用海底隧道" % String(p["name"]))
		"no_item":
			p["no_item_this_turn"] = true
			_log("%s 本回合无法使用道具" % String(p["name"]))
		"peek":
			_peek_deck(p, n)
		"draw_creature":
			_event_extra_draw(p)
		"random_item":
			var pool := Rules.ITEMS.keys()
			var rid := String(pool[rng.randi_range(0, pool.size() - 1)])
			_grant_item(p, rid)
			_log("%s 获得随机道具【%s】" % [String(p["name"]), String(Rules.ITEMS[rid]["name"])])
		"pressure_or_speed":
			if MapModel.depth_of(p["pos"]) >= 3:
				p["next_pressure_mod"] = int(p["next_pressure_mod"]) + 1
				_log("%s 下一回合压力舱视为深一档" % String(p["name"]))
			else:
				p["next_speed_mod"] = int(p["next_speed_mod"]) + 2
				_log("%s 下一回合推进 ＋2 格" % String(p["name"]))
		"track_advance":
			_advance_tracks(p, maxi(1, n))
			_log("%s 分析轨样本各推进 %d 格" % [String(p["name"]), maxi(1, n)])


func _discard_track_first(p: Dictionary) -> void:
	var track: Array = p["track"]
	if not track.is_empty():
		var s = track[0]
		track.remove_at(0)
		_log("%s 弃置分析轨样本【%s】" % [String(p["name"]), String(s["name"])])
		return
	_discard_one(p)


func _peek_deck(p: Dictionary, count: int = 1) -> void:
	var layer := String(p["area_layer"])
	if layer == "":
		layer = MapModel.layer_of(p["pos"])
	if layer == "":
		return
	var deck: Array = decks.get(layer, [])
	if deck.is_empty():
		_log("%s 的声呐：本层牌堆已空" % String(p["name"]))
		return
	if count <= 1:
		var c: Dictionary = deck[deck.size() - 1]
		_log("%s 的声呐探到：【%s】%s" % [String(p["name"]),
			String(c.get("name", c.get("q", "?"))), String(c.get("trivia", c.get("text", "")))])
		return
	var names: Array = []
	for i in range(mini(count, deck.size())):
		var c2: Dictionary = deck[deck.size() - 1 - i]
		names.append(String(c2.get("name", c2.get("q", "?"))))
	_log("%s 的探测脉冲：本层牌堆顶 %d 张——%s" % [String(p["name"]), names.size(), "、".join(names)])


func _record_flat_score(p: Dictionary, val: int) -> void:
	var side := String(p["faction"])
	if side == "pirate":
		var st: Dictionary = phase_stats[side]
		st["eco_gained"] = int(st["eco_gained"]) + val


func _discard_one(p: Dictionary) -> void:
	var carried: Array = p["carried"]
	if not carried.is_empty():
		var s = carried[0]
		carried.remove_at(0)
		_log("%s 弃置样本【%s】" % [String(p["name"]), String(s["name"])])
		return
	var track: Array = p["track"]
	if not track.is_empty():
		var s2 = track[0]
		track.remove_at(0)
		_log("%s 弃置样本【%s】" % [String(p["name"]), String(s2["name"])])
		return
	_log("%s 无样本可弃" % String(p["name"]))


func _event_extra_draw(p: Dictionary) -> void:
	var layer := String(p["area_layer"])
	if layer == "":
		layer = MapModel.layer_of(p["pos"])
	if layer == "":
		return
	var c := _draw_card(layer)
	if c.is_empty():
		_log("本层牌堆已空，无额外收获")
		return
	if String(c["kind"]) == "creature" and free_capacity(p) >= int(c["size"]):
		_collect(p, c)
		push_event({"type": "card", "card": c, "text": "意外发现并采集【%s】" % String(c["name"])})
	else:
		_return_used_card(p, c)
		_log("意外发现【%s】但载位不足／非生物，已放回牌堆" % String(c.get("name", "?")))


func _collect(p: Dictionary, card: Dictionary) -> void:
	var sample := {
		"id": String(card["id"]), "name": String(card["name"]), "layer": String(card["layer"]),
		"size": int(card["size"]), "analysis": int(card["analysis"]),
		"sci": int(card["sci"]), "eco": int(card["eco"]), "star": bool(card["star"]),
		"remaining": 0, "status": "carried", "trivia": String(card.get("trivia", "")),
	}
	p["carried"].append(sample)


func _return_cabin(p: Dictionary) -> void:
	p["outside"] = false
	p["out_pos"] = 0
	p["steps_left"] = 0
	# 等待回合数＝牌面〔分析回合〕原值（不再减采集工具，工具留作后续另定用途）
	for s in p["carried"]:
		s["status"] = "track"
		s["remaining"] = int(s["analysis"])
		s["fresh"] = true            # 回舱当回合不推进，从下一个完整己方回合起计
		p["track"].append(s)
	p["carried"] = []
	p["o2"] = p["o2_max"]
	p["berth_free_step"] = false
	p["area_owner"] = int(p["id"])
	p["area_layer"] = ""       # 个人牌区不随个人返航清空（牌留在该层，供他人竞争）
	_log("%s 回舱：补满氧（%d），样本进入分析轨" % [String(p["name"]), int(p["o2_max"])])


func _forced_return(p: Dictionary) -> void:
	# 氧耗尽惩罚：丢失全部持有样本、随舱返回海表、扣 1 分、本回合作废
	var lost_names: Array = []
	for s in p["carried"]:
		lost_names.append(String(s["name"]))
	p["carried"].clear()
	for s2 in p["track"]:
		lost_names.append(String(s2["name"]))
	p["track"].clear()
	p["area_owner"] = int(p["id"])
	p["area_layer"] = ""       # 个人牌区不随个人返航清空（牌留在该层牌区）
	p["outside"] = false
	p["out_pos"] = 0
	p["steps_left"] = 0
	p["berth_free_step"] = false
	p["pos"] = MapModel.DOCK
	p["dock_anchor"] = "right" if String(p["faction"]) == "sci" else "left"   # 强制返航：画在本阵营一侧的母船框
	p["o2"] = p["o2_max"]
	p["score"] = int(p["score"]) - 1
	p["ap"] = 0
	if lost_names.is_empty():
		_log("%s 氧耗尽：丢失全部持有（无）、随舱返回海表，扣 1 分（现 %d）" % [String(p["name"]), int(p["score"])])
	else:
		_log("%s 氧耗尽：丢失全部持有【%s】、随舱返回海表，扣 1 分（现 %d）" % [String(p["name"]), "、".join(lost_names), int(p["score"])])
	push_event({"type": "score", "player": int(p["id"]),
		"text": "%s 氧耗尽惩罚 −1" % String(p["name"])})


# ==================== 动作：潜艇（大棋盘）====================

func act_sub_move(target: Vector2i) -> bool:
	if finished or phase_over or current_player_id < 0:
		return false
	var p := current_actor()
	if bool(p["outside"]):
		return false
	var from: Vector2i = p["pos"]
	if not MapModel.step_targets(from, pressure_depth(p)).has(target):
		return false
	# 海表（泊靠区／副对角线两浅水角）与棋盘之间：下潜／上浮免费（不耗 AP、不耗步数）
	var free_step := MapModel.is_sea(from) or MapModel.is_sea(target)
	var via_tunnel := MapModel.tunnel_partner(from) == target
	if via_tunnel:
		# 隧道禁用的两种来源都必须在这里兜底（UI 隐藏按钮、AI 走的是另一条寻路）
		if bool(p["no_tunnel"]):
			_log("%s 本回合无法使用海底隧道" % String(p["name"]))
			return false
		if bool(p.get("tunnel_used", false)) and int(p["steps_left"]) > 0:
			_log("%s 本次 AP 已用过海底隧道（每次移动 AP 至多 1 次）" % String(p["name"]))
			return false
	if not free_step:
		if int(p["steps_left"]) <= 0:
			if int(p["ap"]) <= 0:
				return false
			p["ap"] = int(p["ap"]) - 1          # 开启 1 AP 的步数额度
			p["steps_left"] = speed_of(p)
			p["tunnel_used"] = false            # 新额度：隧道额度重置
		p["steps_left"] = int(p["steps_left"]) - 1
		if via_tunnel:
			p["tunnel_used"] = true
	# 免费步也计入本回合动作数：否则可以在海表↔棋盘之间无限免费往返，回合永不结束
	p["actions_this_turn"] = int(p["actions_this_turn"]) + 1
	p["pos"] = target
	if MapModel.is_dock(target):
		# 回港记录来向角：从左下浅水角（行10·列1）入港画在左下母船框，否则画右上框
		p["dock_anchor"] = "left" if from == Vector2i(10, 1) else "right"
	var new_layer := MapModel.layer_of(target)
	# 2026-11-05 个人牌区：潜艇换层时牌区随之迁到新层（旧牌退回原层牌堆，再按新层发牌）
	if new_layer != "":
		_ensure_area(int(p["id"]), new_layer)
	p["pending_speed_mod"] = 0
	var target_sea := MapModel.is_sea(target)
	var pos_text := MapModel.sea_label(target) if target_sea else "行%d·列%d（%s）" % [target.x, target.y, new_layer]
	if free_step:
		if target_sea:
			var verb := "海表移动至" if MapModel.is_sea(from) else "上浮至"
			_log("%s 潜艇%s %s（免费）" % [String(p["name"]), verb, pos_text])
		else:
			_log("%s 潜艇下潜进入 %s（免费）" % [String(p["name"]), pos_text])
	else:
		_log("%s 潜艇移动至 %s（本 AP 剩 %d 步）" % [String(p["name"]), pos_text, int(p["steps_left"])])
	# 进入敌对标记格的代价（标记可进入，代价在进入后结算）
	_apply_marker_penalty(p, target)
	_after_action(p)
	return true


# 敌对标记格的进入代价（「可进入但有代价」）：
#   科考进入海盗水雷格 → 本回合禁止出舱；海盗闯过科考检查点格 → 随机弃 1 件随身样本。
func _apply_marker_penalty(p: Dictionary, cell: Vector2i) -> void:
	for m in markers_at(cell):
		var owner := player(int(m["owner"]))
		if owner.is_empty() or String(owner["faction"]) == String(p["faction"]):
			continue
		if String(p["faction"]) == "sci":
			p["no_out_this_turn"] = true
			_log("【水雷】%s 进入 %s 的水雷格：本回合禁止出舱" % [String(p["name"]), _cell_label(cell)])
		else:
			var carried: Array = p["carried"]
			if carried.is_empty():
				_log("【检查点】%s 闯过 %s 的检查点，随身无样本可失" % [String(p["name"]), _cell_label(cell)])
			else:
				var idx := rng.randi_range(0, carried.size() - 1)
				var lost: Dictionary = carried[idx]
				carried.remove_at(idx)
				_log("【检查点】%s 闯过 %s 的检查点，被迫弃置随身样本「%s」" % [
					String(p["name"]), _cell_label(cell), String(lost["name"])])
		break


func act_sub_stay() -> bool:
	if not can_act():
		return false
	var p := current_actor()
	if bool(p["outside"]):
		return false
	p["steps_left"] = 0
	if int(p["ap"]) <= 0:
		return false
	_spend(p, 1)
	_log("%s 潜艇原地待命" % String(p["name"]))
	_after_action(p)
	return true


# ==================== 动作：水下标记（海盗「布雷」／科考「检查点」）====================

# 某格的标记列表（元素 {"cell": Vector2i, "owner": 玩家索引, "kind": "mine"|"checkpoint"}）
func markers_at(cell: Vector2i) -> Array:
	var out: Array = []
	for m in markers:
		if (m["cell"] as Vector2i) == cell:
			out.append(m)
	return out


# 该格是否有敌对阵营（非本方阵营）的标记：放置方自身的标记不阻挡己方
func has_hostile_marker(p: Dictionary, cell: Vector2i) -> bool:
	var side := String(p["faction"])
	for m in markers:
		if (m["cell"] as Vector2i) != cell:
			continue
		var owner := player(int(m["owner"]))
		if owner.is_empty() or String(owner["faction"]) != side:
			return true
	return false


func _faction_marker_count(side: String) -> int:
	var n := 0
	for m in markers:
		var owner := player(int(m["owner"]))
		if not owner.is_empty() and String(owner["faction"]) == side:
			n += 1
	return n


# 该格是否允许放置：棋盘内、非海表/泊靠区、非礁石、无既有标记、无任何潜艇停留
func _can_place_marker_at(cell: Vector2i) -> bool:
	if not MapModel.in_bounds(cell) or MapModel.is_sea(cell) or MapModel.is_rock(cell):
		return false
	if not markers_at(cell).is_empty():
		return false
	for q in players:
		if not bool(q["outside"]) and (q["pos"] as Vector2i) == cell:
			return false
	return true


# 可放置标记的格（双方通用）：自身所在格或四邻（不含对角、不含隧道），未达同阵营上限时
func marker_targets(p: Dictionary) -> Array:
	var out: Array = []
	if p.is_empty() or bool(p["outside"]):
		return out
	if _faction_marker_count(String(p["faction"])) >= Rules.MARKER_LIMIT:
		return out
	var pos: Vector2i = p["pos"]
	if MapModel.is_sea(pos):
		return out
	var cand: Array = [pos]
	cand.append_array(MapModel.neighbors(pos))
	for c in cand:
		var cell: Vector2i = c
		if _can_place_marker_at(cell):
			out.append(cell)
	return out


# 放置标记：海盗＝布雷，科考＝设检查点（科考专属博弈技能，海盗没有）
func act_place_marker(p: Dictionary, cell: Vector2i) -> bool:
	if not can_act() or p.is_empty() or int(p["id"]) != current_player_id:
		return false
	if int(p["ap"]) < Rules.MARKER_AP:
		return false
	var is_pirate := String(p["faction"]) == "pirate"
	var verb := "布雷" if is_pirate else "设检查点"
	var noun := "水雷" if is_pirate else "检查点"
	var kind := "mine" if is_pirate else "checkpoint"
	if not marker_targets(p).has(cell):
		_log("%s 无法在 %s %s（须为自身格或四邻、非海表/泊靠区/礁石、无潜艇停留、该格无标记，且同阵营标记未达 %d 个上限）" % [
			String(p["name"]), _cell_label(cell), verb, Rules.MARKER_LIMIT])
		return false
	markers.append({"cell": cell, "owner": int(p["id"]), "kind": kind})
	markers_placed += 1
	_spend(p, Rules.MARKER_AP)
	_log("【%s】%s 于 %s 布置 1 个%s（敌对阵营进入需付代价）" % [verb, String(p["name"]), _cell_label(cell), noun])
	push_event({"type": "state_changed"})
	_after_action(p)
	return true


func _cell_label(cell: Vector2i) -> String:
	if MapModel.is_sea(cell):
		return MapModel.sea_label(cell)
	return "行%d·列%d（%s）" % [cell.x, cell.y, MapModel.layer_of(cell)]


# ==================== 动作：接舷遭遇（对立方；双方阵营完全对称）====================

# 可选目标：仅对立方；双方均须在棋盘内（未出舱、不在海表）。same_cell 为真＝须同格（掠夺），否则同格或相邻（干扰）
func _board_foe_ids(same_cell: bool) -> Array:
	var p := current_actor()
	if p.is_empty():
		return []
	if bool(p["outside"]) or MapModel.is_sea(p["pos"]):
		return []
	var out: Array = []
	for q in players:
		if int(q["id"]) == int(p["id"]):
			continue
		if String(q["faction"]) == String(p["faction"]):
			continue
		if bool(q["outside"]) or MapModel.is_sea(q["pos"]):
			continue
		var a: Vector2i = p["pos"]
		var b: Vector2i = q["pos"]
		if a == b or (not same_cell and MapModel.neighbors(a).has(b)):
			out.append(int(q["id"]))
	return out


# 掠夺目标身上的 1 件「自己载位装得下」的样本：优先随身（按持有顺序），其后分析轨
func seizeable_sample(actor: Dictionary, foe: Dictionary) -> Dictionary:
	for s in foe["carried"]:
		if int(s["size"]) <= free_capacity(actor):
			return s
	for s in foe["track"]:
		if int(s["size"]) <= free_capacity(actor):
			return s
	return {}


# 界面／AI 查询：掠夺可选项（需有装得下的样本）
func board_targets(kind: String) -> Array:
	var out: Array = []
	var same_cell := kind == "seize"
	for id in _board_foe_ids(same_cell):
		if same_cell and seizeable_sample(current_actor(), player(int(id))).is_empty():
			continue
		# 已处于待结算干扰的目标不再列为可用：避免按钮点了却没效果
		if not same_cell and int(player(int(id)).get("jam_turns", 0)) > 0:
			continue
		out.append(id)
	return out


# 接舷掠夺：同格 2 AP，夺对方 1 件样本（优先随身；载位需装得下）
func act_board_seize(foe_id: int) -> bool:
	if not can_act():
		return false
	var p := current_actor()
	# 掠夺固定 2 AP：AP 不足时必须直接失败，不能把 AP 扣成负数后「透支」行动
	if int(p["ap"]) < Rules.SEIZE_AP:
		_log("%s 掠夺需要 %d AP（当前 %d）" % [String(p["name"]), Rules.SEIZE_AP, int(p["ap"])])
		return false
	if not _board_foe_ids(true).has(foe_id):
		return false
	var foe := player(foe_id)
	var s := seizeable_sample(p, foe)
	if s.is_empty():
		_log("%s 无法掠夺 %s：对方无可夺样本或自身载位不足" % [String(p["name"]), String(foe["name"])])
		return false
	_spend(p, Rules.SEIZE_AP)
	(foe["carried"] as Array).erase(s)
	(foe["track"] as Array).erase(s)
	var sample: Dictionary = (s as Dictionary).duplicate(true)
	sample["status"] = "carried"
	sample["remaining"] = 0
	sample["fresh"] = false
	p["carried"].append(sample)
	_log("⚔ 接舷掠夺：%s 夺得 %s 的样本【%s · %s】（载位 %d/%d）" % [
		String(p["name"]), String(foe["name"]), String(sample["name"]), String(sample["layer"]),
		occupied(p), capacity(p)])
	push_event({"type": "card", "card": sample,
		"text": "%s 的【%s】被 %s 夺走" % [String(foe["name"]), String(sample["name"]), String(p["name"])]})
	_after_action(p)
	return true


# 声呐干扰：同格或相邻 1 AP，对方下一回合推进 −1（保底 1）且无法使用海底隧道
func act_board_jam(foe_id: int) -> bool:
	if not can_act():
		return false
	var p := current_actor()
	if not _board_foe_ids(false).has(foe_id):
		return false
	var foe := player(foe_id)
	if int(foe["jam_turns"]) > 0:
		# 干扰为「下一次自己回合」的延迟效果，不叠加：已锁定则不消耗 AP，直接提示
		_log("⚡ 声呐干扰：%s 已处于待结算干扰，无需重复锁定（未消耗 AP）" % String(foe["name"]))
		return false
	# 关键结算：把干扰写入受害者，下一次自己的回合开始时扣 1 推进并禁用隧道
	foe["jam_turns"] = 1
	_spend(p, Rules.JAM_AP)
	_log("⚡ 声呐干扰：%s 锁定 %s，其下一次回合推进 −%d 格且无法使用海底隧道" % [
		String(p["name"]), String(foe["name"]), Rules.JAM_SPEED_PENALTY])
	_after_action(p)
	return true


func act_switch_sub(new_id: String) -> bool:
	if not can_act():
		return false
	var p := current_actor()
	if bool(p["outside"]) or not MapModel.is_sea(p["pos"]):
		return false
	if not Rules.SUBMERSIBLES.has(new_id) or String(p["sub"]) == new_id:
		return false
	p["sub"] = new_id
	var cap := capacity(p)
	var dropped_names: Array = []
	while occupied(p) > cap:
		var dropped := false
		var carried: Array = p["carried"]
		if not carried.is_empty():
			dropped_names.append(String(carried[carried.size() - 1]["name"]))
			carried.remove_at(carried.size() - 1)
			dropped = true
		else:
			var track: Array = p["track"]
			if not track.is_empty():
				dropped_names.append(String(track[track.size() - 1]["name"]))
				track.remove_at(track.size() - 1)
				dropped = true
		if not dropped:
			break
	_spend(p, 1)
	var msg := "%s 在海表换艇为【%s】（载位 %d/%d）" % [
		String(p["name"]), String(Rules.SUBMERSIBLES[new_id]["name"]), occupied(p), cap]
	if not dropped_names.is_empty():
		msg += "；载位不足，弃置 %d 件样本：%s" % [dropped_names.size(), ", ".join(PackedStringArray(dropped_names))]
	_log(msg)
	_after_action(p)
	return true


# ==================== 动作：道具与答题 ====================

func act_use_item(item_id: String) -> bool:
	if not can_act():
		return false
	var p := current_actor()
	if bool(p["no_item_this_turn"]):
		_log("%s 本回合装备受潮，无法使用道具" % String(p["name"]))
		return false
	if not p["items"].has(item_id):
		return false
	match item_id:
		"I1":
			p["o2"] = mini(int(p["o2_max"]), int(p["o2"]) + 2)
			_log("%s 使用【备用氧气瓶】→ 氧 %d" % [String(p["name"]), int(p["o2"])])
		"I2":
			p["temp_pressure"] = int(p["temp_pressure"]) + 1
			_log("%s 使用【强化外壳】→ 本回合压力舱深一档" % String(p["name"]))
		"I3":
			p["temp_speed"] = int(p["temp_speed"]) + 2
			_log("%s 使用【助推器】→ 本回合推进 ＋2 格" % String(p["name"]))
		"I4":
			_reveal_two(p)
		"I5":
			p["cap_bonus"] = int(p["cap_bonus"]) + 1
			_log("%s 使用【样本固定架】→ 载容量 ＋1（%d）" % [String(p["name"]), capacity(p)])
		"I6":
			_advance_tracks(p, 1)
			_log("%s 使用【快速分析盒】→ 分析轨样本各推进 1 格" % String(p["name"]))
		"I7":
			_peek_deck(p, 2)
		"I8":
			p["o2"] = mini(int(p["o2_max"]), int(p["o2"]) + 1)
			p["free_return_cabin"] = true
			_log("%s 使用【应急浮力袋】→ 氧 %d，本回合回舱不计格" % [String(p["name"]), int(p["o2"])])
	p["items"].erase(item_id)
	push_event({"type": "state_changed"})
	return true


func _reveal_two(p: Dictionary) -> void:
	# 声呐浮标只揭示「自己的个人牌区」——即使人物正站在他人牌区里，也不能借道具白看别人的牌
	var area: Dictionary = areas.get(int(p["id"]), {})
	if area.is_empty():
		area = area_of(p)
	if area.is_empty():
		return
	var cells: Array = area["cells"]
	var idxs: Array = []
	for i in range(cells.size()):
		var cell = cells[i]
		if cell != null and not bool(cell["revealed"]):
			idxs.append(i)
	_shuffle(idxs)
	var shown := 0
	for i in idxs:
		if shown >= 2:
			break
		cells[int(i)]["revealed"] = true
		shown += 1
	_log("%s 使用【声呐浮标】：公开 %d 张背面牌" % [String(p["name"]), shown])


func _grant_item(p: Dictionary, item_id: String) -> void:
	if item_id == "I5":
		p["cap_bonus"] = int(p["cap_bonus"]) + 1
		_log("%s 获得【样本固定架】→ 载容量 ＋1（%d）" % [String(p["name"]), capacity(p)])
		return
	p["items"].append(item_id)


func answer_question(correct: bool) -> void:
	if question_pending.is_empty():
		return
	var card := question_pending
	question_pending = {}
	var p := player(int(card.get("owner", current_player_id)))
	if p.is_empty():
		return
	if correct:
		var rid := String(card["reward"])
		_grant_item(p, rid)
		push_event({"type": "card", "card": card,
			"text": "答题正确，获得道具【%s】" % String(Rules.ITEMS[rid]["name"])})
	else:
		push_event({"type": "card", "card": card, "text": "答题错误（无惩罚）：%s" % String(card["trivia"])})
	waiting_for_input = not bool(p["is_ai"])
	_after_action(p)


func act_end_turn() -> bool:
	# 只要求「存在当前行动者」，不再要求 can_act()：否则当 AP／步数都已耗尽时
	# 该动作会失败，AI／自动结束流程拿不到推进点，回合将永久卡死（棋盘上表现为
	# 免费移动反复上浮下潜、而回合永不结束）。
	if finished or phase_over or current_player_id < 0:
		return false
	# 答题卡未结算时不允许结束回合（否则会丢失奖励／问题无提示地消失）
	if not question_pending.is_empty():
		return false
	var p := current_actor()
	if p.is_empty():
		return false
	p["ap"] = 0
	p["steps_left"] = 0
	_after_action(p)
	return true


# ==================== 分析轨与计分 ====================

# 分析轨推进：在该玩家【自己的回合结束时】调用（end_of_turn＝true）——回舱当回合不推进（fresh），
# 此后每过一个完整己方回合推进 1 格，归零即完成分析（「剩N」＝还要经过 N 个完整回合）。
# 非回合末推进（I6 快速分析盒／E24 分析仪校准）只跳过 fresh 样本、不消耗 fresh 标记，
# 避免把「当回合刚回舱入轨」的样本在同回合提前推进。
func _advance_tracks(p: Dictionary, steps: int = 1, end_of_turn: bool = false) -> void:
	var track: Array = p["track"]
	if track.is_empty():
		return
	var done: Array = []
	for s in track:
		if bool(s.get("fresh", false)):
			if end_of_turn:
				s["fresh"] = false
			continue
		s["remaining"] = int(s["remaining"]) - steps
		if int(s["remaining"]) <= 0:
			done.append(s)
	if not done.is_empty():
		_complete_batch(p, done)


func _complete_batch(p: Dictionary, done: Array) -> void:
	var side := String(p["faction"])
	var batch := done.size()
	var total := 0
	for s in done:
		p["track"].erase(s)
		var val := int(s["sci"]) if side == "sci" else int(s["eco"])
		var gained := val
		total += gained
		_record_completion(p, s, gained, batch)
		push_event({"type": "score", "player": int(p["id"]),
			"text": "%s %s【%s · %s】＋%d" % [String(p["name"]),
				("出售" if side == "pirate" else "完成分析"), String(s["name"]), String(s["layer"]), gained]})
	if side == "pirate":
		# 出售奖励（定案 A′＋B）：同层连售（与上一件完成样本同层）＋2；成批出售（≥2 件）＋2
		var bonus := 0
		var last_layer := String(p["last_sold_layer"])
		for s in done:
			var lyr := String(s["layer"])
			if last_layer == lyr:
				bonus += Rules.SAME_LAYER_SALE_BONUS
				_log("同层连售【%s · %s】→ 额外 ＋%d" % [String(p["name"]), lyr, Rules.SAME_LAYER_SALE_BONUS])
			last_layer = lyr
		p["last_sold_layer"] = last_layer
		if batch >= 2:
			bonus += Rules.BATCH_SALE_BONUS
			_log("成批出售 %d 件 → 额外 ＋%d" % [batch, Rules.BATCH_SALE_BONUS])
		total += bonus
		var st: Dictionary = phase_stats["pirate"]
		st["eco_gained"] = int(st["eco_gained"]) + bonus
	p["score"] += total
	if batch > 1:
		_log("%s 本批共 ＋%d" % [String(p["name"]), total])
	check_phase_task()


func _record_completion(p: Dictionary, s: Dictionary, gained: int, batch: int) -> void:
	var side := String(p["faction"])
	var st: Dictionary = phase_stats[side]
	st["total"] = int(st["total"]) + 1
	var layers: Dictionary = st["layers"]
	layers[String(s["layer"])] = int(layers.get(String(s["layer"]), 0)) + 1
	var species: Dictionary = st["species"]
	species[String(s["id"])] = int(species.get(String(s["id"]), 0)) + 1
	var sl: Dictionary = st["species_layer"]
	var key := String(s["id"]) + "@" + String(s["layer"])
	sl[key] = int(sl.get(key, 0)) + 1
	if bool(s["star"]):
		st["star"] = int(st["star"]) + 1
	if side == "pirate":
		st["eco_gained"] = int(st["eco_gained"]) + gained
		st["max_batch"] = maxi(int(st["max_batch"]), batch)


# ==================== 行动收尾 ====================

func _spend(p: Dictionary, n: int) -> void:
	p["ap"] = int(p["ap"]) - n
	p["steps_left"] = 0        # 消耗 AP 的其它动作会放弃当前步数额度
	p["actions_this_turn"] = int(p["actions_this_turn"]) + 1


func _after_action(p: Dictionary) -> void:
	push_event({"type": "state_changed"})
	if finished or phase_over:
		waiting_for_input = false
		return
	if not question_pending.is_empty():
		waiting_for_input = false
		return
	var exhausted := int(p["ap"]) <= 0 and int(p["steps_left"]) <= 0
	if exhausted or int(p["actions_this_turn"]) >= Rules.SAFE_ACTION_LIMIT:
		_advance_turn()
	else:
		waiting_for_input = not bool(p["is_ai"])


# ==================== 文本摘要（自测用）====================

func result_text() -> String:
	var r := results()
	var s := "对局结果（%d 阶段）：\n" % phases_total
	for e in r:
		s += "  %s：总积分 %d / 基准 %d = 完成率 %.1f%%（%d 人）\n" % [
			String(e["name"]), int(e["total"]), int(e["base"]), float(e["rate"]) * 100.0, int(e["players"])]
	if r.size() >= 2:
		var d := float(r[0]["rate"]) - float(r[1]["rate"])
		if absf(d) < 0.001:
			s += "  → 平局\n"
		else:
			s += "  → %s 获胜（领先 %.1f 个百分点）\n" % [String(r[0]["name"]), d * 100.0]
	return s
class_name ActionBar
extends PanelContainer
## 底部指挥台：船员读数带＋当前行动者读数＋分组行动按钮。
## 视觉语言：发丝线、分段氧位、琥珀/冰蓝阵营色；按钮分 ghost / primary / amber / danger。

signal action_requested(action: String, arg: Variant)
signal card_inspect_requested(kind: String, card: Dictionary)

var state: GameState = null

var players_box: HBoxContainer
var action_box: HFlowContainer
var command_view: RichTextLabel
var _panel_views: Array = []
var _panel_boxes: Array = []


func _ready() -> void:
	_build()


func _build() -> void:
	var bar_style := UITheme.panel_style(Color(1, 1, 1, 0.55), UITheme.HAIR, 1)
	bar_style.content_margin_top = 4.0
	bar_style.content_margin_bottom = 4.0
	add_theme_stylebox_override("panel", bar_style)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	add_child(vb)

	# 顶部：船员读数带 + 日志按钮
	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 6)
	vb.add_child(top_row)
	players_box = HBoxContainer.new()
	players_box.add_theme_constant_override("separation", 6)
	players_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_row.add_child(players_box)
	var dbg_btn := Button.new()
	dbg_btn.text = "日志 / DEBUG"
	dbg_btn.custom_minimum_size = Vector2(104, 0)
	UITheme.style_button(dbg_btn, "ghost")
	dbg_btn.add_theme_font_size_override("font_size", 10)
	dbg_btn.tooltip_text = "打开独立测试窗口：日志流、分析轨、随身样本、牌堆余量。"
	dbg_btn.pressed.connect(func(): action_requested.emit("toggle_debug", null))
	top_row.add_child(dbg_btn)

	var rule := UITheme.hline(Color(UITheme.HAIR, 0.7), 1.0)
	vb.add_child(rule)

	# 底部：当前行动读数 + 行动按钮
	var cmd_row := HBoxContainer.new()
	cmd_row.add_theme_constant_override("separation", 10)
	vb.add_child(cmd_row)
	var cmd_wrap := HBoxContainer.new()
	cmd_wrap.custom_minimum_size = Vector2(206, 0)
	cmd_wrap.add_theme_constant_override("separation", 7)
	cmd_row.add_child(cmd_wrap)
	var cmd_rail := ColorRect.new()
	cmd_rail.color = Color(UITheme.AMBER, 0.7)
	cmd_rail.custom_minimum_size = Vector2(2, 0)
	cmd_rail.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cmd_wrap.add_child(cmd_rail)
	command_view = RichTextLabel.new()
	command_view.bbcode_enabled = true
	command_view.fit_content = true
	command_view.scroll_active = false
	command_view.add_theme_font_override("normal_font", UITheme.body_font())
	command_view.add_theme_font_size_override("normal_font_size", 10)
	command_view.add_theme_color_override("default_color", UITheme.INK)
	command_view.custom_minimum_size = Vector2(190, 40)
	cmd_wrap.add_child(command_view)
	cmd_row.add_child(UITheme.vline(UITheme.HAIR, 1.0))

	action_box = HFlowContainer.new()
	action_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	action_box.add_theme_constant_override("h_separation", 6)
	action_box.add_theme_constant_override("v_separation", 4)
	cmd_row.add_child(action_box)


func setup(st: GameState) -> void:
	state = st
	_build_player_panels()
	refresh()


func _build_player_panels() -> void:
	for c in players_box.get_children():
		players_box.remove_child(c)
		c.queue_free()
	_panel_views = []
	_panel_boxes = []
	for p in state.players:
		var pc := PanelContainer.new()
		pc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		players_box.add_child(pc)
		var r := RichTextLabel.new()
		r.bbcode_enabled = true
		r.fit_content = true
		r.scroll_active = false
		r.custom_minimum_size = Vector2(0, 44)
		r.add_theme_font_override("normal_font", UITheme.body_font())
		r.add_theme_font_size_override("normal_font_size", 8)
		r.add_theme_constant_override("line_separation", 0)
		# 纸感主题下 RichTextLabel 默认色仍是旧的浅色，名字／AP／O2 会看不见。
		r.add_theme_color_override("default_color", UITheme.INK)
		var pid := int(p["id"])
		r.meta_clicked.connect(func(meta): _on_meta_clicked(meta, pid))
		pc.add_child(r)
		_panel_views.append(r)
		_panel_boxes.append(pc)


func refresh() -> void:
	if state == null:
		return
	_update_players()
	_update_command()
	_rebuild_actions()


# ==================== 船员读数 ====================

func _update_players() -> void:
	for i in range(state.players.size()):
		if i >= _panel_views.size():
			break
		var p: Dictionary = state.players[i]
		var sci := String(p["faction"]) == "sci"
		var col := UITheme.SCI if sci else UITheme.PIRATE
		var active := int(p["id"]) == state.current_player_id and not state.phase_over
		var box: PanelContainer = _panel_boxes[i]
		var box_style := UITheme.panel_style(
			Color(1, 1, 1, 0.85) if active else Color(1, 1, 1, 0.45),
			Color(UITheme.CYAN, 0.55) if active else UITheme.HAIR, 1, col, 3)
		box_style.content_margin_top = 2.0
		box_style.content_margin_bottom = 2.0
		box.add_theme_stylebox_override("panel", box_style)
		var mark := "[color=#1f6b64]◀ ACTIVE[/color]" if active else ""
		var lines: Array = []
		lines.append("[color=#%s][font_size=9]%02d %s[/font_size][/color]  [b]%s[/b] [color=#5c6663]· %s[/color]  %s" % [
			col.to_html(false), i + 1, "SCI" if sci else "PIR",
			String(p["name"]), "AI" if bool(p["is_ai"]) else "真人", mark])
		lines.append("[color=#5c6663]%s · %s[/color]  [color=#5c6663]位置[/color] %s" % [
			String(p["role"]), String(Rules.SUBMERSIBLES[String(p["sub"])]["name"]), _pos_text(p)])
		lines.append("[color=#5c6663]O2[/color] [color=#1f6b64]%s[/color] [color=#5c6663]AP[/color] [color=#a86a2c]%s[/color]  [color=#5c6663]积分[/color] [b]%d[/b]  [color=#5c6663]载[/color] %d/%d" % [
			UITheme.pips(int(p["o2_max"]), int(p["o2"])),
			UITheme.pips(3, int(p["ap"])), int(p["score"]), state.occupied(p), state.capacity(p)])
		lines.append("[color=#8c948f]随身[/color] %s  [color=#8c948f]轨[/color] %s" % [
			_specs_text(p["carried"], false), _specs_text(p["track"], true)])
		_panel_views[i].text = "\n".join(lines)


func _update_command() -> void:
	var p := state.current_actor()
	if p.is_empty() or state.finished:
		command_view.text = ""
		return
	var tag := "AI" if bool(p["is_ai"]) else "真人"
	# 状态标签：把本回合生效的临时限制/增益直接写在指挥区，避免玩家靠记忆或翻日志
	var flags: Array = []
	if bool(p.get("jammed", false)):
		flags.append("声呐干扰")
	if int(p.get("jam_turns", 0)) > 0 and not bool(p.get("jammed", false)):
		flags.append("将被干扰")
	if bool(p.get("no_out_this_turn", false)):
		flags.append("禁出舱")
	if bool(p.get("no_tunnel", false)):
		flags.append("禁隧道")
	if bool(p.get("no_item_this_turn", false)):
		flags.append("禁道具")
	if bool(p.get("free_return_cabin", false)):
		flags.append("回舱免费")
	var extra := ""
	if not flags.is_empty():
		extra = "\n[color=#b84033][font_size=9]%s[/font_size][/color]" % "　".join(PackedStringArray(flags))
	command_view.text = "[color=#a86a2c][font_size=9]COMMAND / 指挥[/font_size][/color]\n[b]%s[/b] [color=#5c6663]· %s[/color]\n[color=#a86a2c]AP[/color] [color=#a86a2c]%s[/color]   [color=#1f6b64]O2[/color] [color=#1f6b64]%s[/color]%s" % [
		String(p["name"]), tag,
		UITheme.pips(3, int(p["ap"])), UITheme.pips(int(p["o2_max"]), int(p["o2"])), extra]


func _specs_text(arr: Array, with_remain: bool) -> String:
	if arr.is_empty():
		return "—"
	var parts: Array = []
	for i in range(mini(arr.size(), 2)):
		var s: Dictionary = arr[i]
		var nm := _short(String(s["name"]), 5)
		var link := "[url=%s:%d]%s[/url]" % ["track" if with_remain else "carry", i, nm]
		if with_remain:
			parts.append("%s(%d)" % [link, int(s["remaining"])])
		else:
			parts.append(link)
	if arr.size() > 2:
		parts.append("…")
	return "、".join(parts)


func _short(text: String, n: int) -> String:
	return text if text.length() <= n else text.substr(0, n - 1) + "…"


func _on_meta_clicked(meta: Variant, pid: int) -> void:
	var s := String(meta)
	var parts := s.split(":")
	if parts.size() != 2:
		return
	var p := state.player(pid)
	if p.is_empty():
		return
	var arr: Array = p["track"] if parts[0] == "track" else p["carried"]
	var idx := int(parts[1])
	if idx >= 0 and idx < arr.size():
		card_inspect_requested.emit("creature", (arr[idx] as Dictionary).duplicate(true))


func _pos_text(p: Dictionary) -> String:
	if bool(p["outside"]):
		return "%s·%s" % [state.outside_pos_text(p), String(p["area_layer"])]
	var cell: Vector2i = p["pos"]
	if MapModel.is_sea(cell):
		return MapModel.sea_label(cell)
	return "%s R%d·C%d" % [MapModel.layer_of(cell), cell.x, cell.y]


## 舱外单向按钮：起点（两舷／两翼）、翼内推进、端头跨区、抵达泊位（自己＝回舱／他人＝穿行）
func _out_dir_button(p: Dictionary, dir: int) -> Dictionary:
	var area := state.area_of(p)
	var center := int(area.get("center", Rules.SHARED_AREA_CENTER))
	var len_area := int(area.get("len", Rules.SHARED_AREA_LEN - 1))
	var pos := int(p["out_pos"])
	var host_id := int(p.get("area_owner", int(p["id"])))
	var host_name := String(state.player(host_id).get("name", ""))
	var left := dir < 0
	var own_berth := host_id == int(p["id"])
	var head := "← " if left else ""
	var tail := "" if left else " →"
	var target := pos + dir
	# 落点正好是中央泊位：自己的＝回舱收尾，他人的＝访客穿行
	if target == center:
		if own_berth:
			return {"label": head + "回舱" + tail, "ok": true,
				"tip": "1 AP · −1 氧｜走回自己的中央泊位并收舱，补满氧；样本进入分析轨。"}
		return {"label": head + "穿行泊位" + tail, "ok": true,
			"tip": "1 AP · −1 氧｜穿过 %s 的中央泊位；访客不可在此收舱。" % host_name}
	# 起点：自己的泊位＝驶入左／右舷；他人的泊位＝驶入左／右翼
	if pos == center:
		if own_berth:
			var n := state.wing_card_count(p, dir)
			return {"label": head + ("左舷 %d" if left else "右舷 %d") % n + tail, "ok": true,
				"tip": "1 AP · 首步免氧｜驶入%s第 1 格并结算该格（空格免氧）。" % ("左舷" if left else "右舷")}
		return {"label": head + ("左翼" if left else "右翼") + tail, "ok": true,
			"tip": "1 AP · −1 氧｜从 %s 的中央泊位驶入%s并结算该格；空格免氧。" % [
				host_name, "左翼" if left else "右翼"]}
	# 翼内端头：接同层邻位玩家的牌区；无邻位＝尽头
	if (left and pos == 0) or (not left and pos == len_area):
		var next_id := state.area_neighbor(host_id, String(p["area_layer"]), dir)
		if next_id < 0:
			return {"label": head + "尽头" + tail, "ok": false,
				"tip": "该深度目前只有这一条牌区，两端都是尽头；等同一深度有别的玩家出舱后即可互通。"}
		var nb_name := String(state.player(next_id).get("name", ""))
		return {"label": head + nb_name + " 牌区" + tail, "ok": true,
			"tip": "1 AP · −1 氧｜跨过端头驶入 %s 的牌区并结算该格（可抢牌）；空格免氧。" % nb_name}
	return {"label": head + ("左移 1 格" if left else "右移 1 格") + tail, "ok": true,
		"tip": "1 AP · 进入有牌格 −1 氧／空格免氧｜向%s走 1 格并结算该格。" % ("左" if left else "右")}


## 舱外位置提示：当前牌区归属、第几格、回自己泊位左右各需几步
func _out_place_hint(p: Dictionary, pos: int, center: int, host_id: int) -> String:
	var own := host_id == int(p["id"])
	var where := "自己牌区" if own else "%s 牌区" % String(state.player(host_id).get("name", ""))
	if pos == center and own:
		return "%s · 中央泊位（可直接收舱）" % where
	var l := state.steps_home(p, -1)
	var r := state.steps_home(p, 1)
	var lt := "—" if l < 0 else "%d 步" % l
	var rt := "—" if r < 0 else "%d 步" % r
	return "%s · 第 %d 格 ｜ 回自己泊位：左 %s ／ 右 %s" % [where, pos, lt, rt]


# ==================== 行动按钮 ====================

func _rebuild_actions() -> void:
	for c in action_box.get_children():
		action_box.remove_child(c)
		c.queue_free()
	if state == null or state.finished or state.phase_over:
		return
	var p := state.current_actor()
	if p.is_empty() or bool(p["is_ai"]):
		_add_label("AI 正在行动 · 推演中…")
		return
	var can := state.can_act()
	var no_ap := "AP 与步数已用尽（回合即将自动结束）"
	if not state.question_pending.is_empty():
		no_ap = "请先回答答题卡，再继续行动"

	_add_group("MOVE / 移动")
	if bool(p["outside"]):
		var area := state.area_of(p)
		var center := int(area.get("center", Rules.SHARED_AREA_CENTER))
		var pos := int(p["out_pos"])
		var host_id := int(p.get("area_owner", int(p["id"])))
		var own_berth := host_id == int(p["id"])
		# 左右两个方向常显：舱外任意位置都能朝任一方向推进，端头自动接入同层邻位玩家的牌区，
		# 因此可以沿环一直探索（自己的泊位＝回舱终点，他人泊位＝可穿行）。
		for step_dir in [-1, 1]:
			var b := _out_dir_button(p, step_dir)
			_add_button(can and bool(b["ok"]), String(b["label"]),
				"out_left" if step_dir < 0 else "out_right", null,
				String(b["tip"]), String(b["tip"]), "primary")
		if pos == center and own_berth:
			_add_button(can, "收舱 · 泊位", "out_return", null, no_ap,
				"0 AP／0 氧｜已停在自己的中央泊位，可直接收舱；补满氧，随身样本进入分析轨。")
		_add_hint(_out_place_hint(p, pos, center, host_id))
		# 氧气预算：回程至少还要几步（空格免氧，实际消耗只会更少）
		var need_l := state.steps_home(p, -1)
		var need_r := state.steps_home(p, 1)
		var need := -1
		if need_l >= 0 and need_r >= 0:
			need = mini(need_l, need_r)
		elif need_l >= 0:
			need = need_l
		elif need_r >= 0:
			need = need_r
		if need >= 0:
			var spare := int(p["o2"]) - need
			var verdict := "可继续探索" if spare > 0 else "已到安全线，建议收舱"
			_add_hint("氧气预算：%d 点 ｜ 回自己泊位至少 %d 步 → 余 %d 点（%s）" % [
				int(p["o2"]), need, spare, verdict])
		_add_button(can, "洗混 · 原地", "out_stay", null, no_ap,
			"1 AP · −1 氧｜洗混当前所在牌区中的背面牌；停在自己的中央泊位时不扣氧。")
	else:
		var at_sea := MapModel.is_sea(p["pos"])
		var no_out := bool(p["no_out_this_turn"])
		var dock_ok := can and not at_sea and not no_out
		var left_n := state.wing_card_count(p, -1)
		var right_n := state.wing_card_count(p, 1)
		var dock_reason := "水雷区：本回合禁止出舱" if no_out else ("海表无法出舱" if at_sea else no_ap)
		if dock_ok and left_n + right_n <= 0:
			dock_reason = "两舷均已无牌（下回合开始补牌）"
		_add_button(dock_ok and left_n + right_n > 0, "出舱 · 中央泊位", "dock_out", null, dock_reason,
			"1 AP｜潜艇停在该层，人物先泊入牌区中央泊位（不耗氧）；下一步再选左舷或右舷，首步免氧。", "primary")
		_add_button(can and int(p["ap"]) > 0, "原地待命", "sub_stay", null,
			("需 ≥1 AP" if can else no_ap),
			"1 AP｜潜艇原地待命，放弃当前步数额度。")
		_add_hint("移动：点击棋盘高亮格 · 1 AP／格")
		_add_divider()
		_add_group("ACT / 行动")
		if not at_sea:
			for fid in state.board_targets("seize"):
				var foe := state.player(int(fid))
				_add_button(can, "掠夺 · %s" % String(foe["name"]), "board_seize", fid, no_ap,
					"接舷掠夺 · %d AP｜须与对方潜艇同格，夺取其 1 件样本（自身载位需装得下）。" % Rules.SEIZE_AP, "danger")
			for fid2 in state.board_targets("jam"):
				var foe2 := state.player(int(fid2))
				_add_button(can, "干扰 · %s" % String(foe2["name"]), "board_jam", fid2, no_ap,
					"声呐干扰 · %d AP｜同格或相邻，令对方下一回合推进 −%d 格且无法使用海底隧道。" % [
						Rules.JAM_AP, Rules.JAM_SPEED_PENALTY], "amber")
		if at_sea:
			for sid in Rules.SUB_ORDER:
				var sname := String(Rules.SUBMERSIBLES[sid]["name"])
				if String(p["sub"]) == sid:
					continue
				var sd: Dictionary = Rules.SUBMERSIBLES[sid]
				_add_button(can, "换艇 · %s" % sname, "switch_sub", sid, no_ap,
					"1 AP｜在泊靠区换乘：推进 %d／压力舱 %d／工具 %d／载位 %d。\n%s" % [
						int(sd["speed"]), int(sd["pressure"]), int(sd["tool"]), int(sd["capacity"]),
						String(sd.get("desc", ""))])
		var is_pirate := String(p["faction"]) == "pirate"
		var marker_label := "布雷" if is_pirate else "设检查点"
		var marker_noun := "水雷" if is_pirate else "检查点"
		var foe_name := "科考" if is_pirate else "海盗"
		var marker_ready := can and not at_sea and int(p["ap"]) >= Rules.MARKER_AP
		var place_ok := marker_ready and not state.marker_targets(p).is_empty()
		_add_button(place_ok, marker_label, "marker", null,
			("海表无法放置／无合法空位（自身格或四邻）／同阵营标记已达 %d 个上限" % Rules.MARKER_LIMIT),
			"%s · %d AP｜在自己的潜艇格或四邻格放置 1 个%s（每格 1 个、同阵营最多 %d 个）；%s可进入该格但须付代价，阶段结束收回。点击后在地图上选目标格。" % [
				marker_label, Rules.MARKER_AP, marker_noun, Rules.MARKER_LIMIT, foe_name], "amber")
		var no_item := bool(p["no_item_this_turn"])
		for it in p["items"]:
			var iid := String(it)
			var idata: Dictionary = Rules.ITEMS[iid]
			_add_button(can and not no_item, "道具 · %s" % String(idata["name"]), "item", iid,
				("本回合装备受潮，禁用道具" if no_item else no_ap),
				"0 AP｜%s（时机：%s）\n%s" % [String(idata["text"]), String(idata["timing"]),
					String(idata.get("tip", ""))])
	_add_divider()
	_add_group("END / 收尾")
	_add_button(can, "结束回合 ⏎", "end_turn", null,
		("无可行动作时自动结束" if can else no_ap),
		"0 AP｜立即结束本回合，移交下一位行动者。")


func _add_button(enabled: bool, text: String, action: String, arg: Variant,
		reason: String, tip: String, variant: String = "ghost") -> void:
	var b := Button.new()
	b.text = text
	b.disabled = not enabled
	UITheme.style_button(b, variant)
	b.tooltip_text = tip if enabled else "不可用：%s" % reason
	b.pressed.connect(func(): action_requested.emit(action, arg))
	action_box.add_child(b)


func _add_group(title: String) -> void:
	var l := UITheme.kicker(title, UITheme.AMBER, 9)
	action_box.add_child(l)


func _add_divider() -> void:
	var l := Label.new()
	l.text = "│"
	l.add_theme_font_size_override("font_size", 11)
	l.add_theme_color_override("font_color", Color(UITheme.HAIR_HI, 0.9))
	action_box.add_child(l)


func _add_label(text: String) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 12)
	l.add_theme_color_override("font_color", UITheme.MUTED)
	action_box.add_child(l)


func _add_hint(text: String) -> void:
	var l := Label.new()
	l.text = "（%s）" % text
	l.add_theme_font_size_override("font_size", 10)
	l.add_theme_color_override("font_color", UITheme.FAINT)
	l.tooltip_text = text
	action_box.add_child(l)

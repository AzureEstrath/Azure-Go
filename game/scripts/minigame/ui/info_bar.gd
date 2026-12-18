class_name InfoBar
extends PanelContainer
## 任务仪表条 / 当前行动条。
## task：阶段与任务、双阵营分段完成度、任务口径；
## turn：当前行动者、位置、AP 与氧位读数。

signal task_requested()

var mode := "task"

var state: GameState = null

var task_root: VBoxContainer
var turn_view: RichTextLabel
var _phase_label: Label
var _task_label: TaskTitle
var _theme_label: Label
var _sci_meter: UIMeter
var _pirate_meter: UIMeter
var _sci_text: Label
var _pirate_text: Label


func _ready() -> void:
	_build()


func _build() -> void:
	var bar_style := UITheme.panel_style(Color(1, 1, 1, 0.55), UITheme.HAIR, 1)
	bar_style.content_margin_top = 4.0
	bar_style.content_margin_bottom = 4.0
	add_theme_stylebox_override("panel", bar_style)
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 0)
	add_child(outer)

	task_root = VBoxContainer.new()
	task_root.add_theme_constant_override("separation", 0)
	outer.add_child(task_root)
	var accent := ColorRect.new()
	accent.color = Color(UITheme.AMBER, 0.65)
	accent.custom_minimum_size = Vector2(0, 2)
	accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	task_root.add_child(accent)
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 14)
	task_root.add_child(body)

	# 左：阶段 / 任务 / 主题
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(316, 0)
	left.add_theme_constant_override("separation", 1)
	body.add_child(left)
	_phase_label = UITheme.kicker("PHASE 01 / 05    ROUND 01 / 06", UITheme.AMBER, 10)
	left.add_child(_phase_label)
	_task_label = TaskTitle.new()
	left.add_child(_task_label)
	_theme_label = UITheme.kicker("主题 · —", UITheme.MUTED, 9)
	left.add_child(_theme_label)

	body.add_child(UITheme.vline(UITheme.HAIR, 1.0))

	# 中：双阵营完成度＋口径
	var meters := HBoxContainer.new()
	meters.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	meters.add_theme_constant_override("separation", 16)
	body.add_child(meters)
	var sci_col := VBoxContainer.new()
	sci_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sci_col.add_theme_constant_override("separation", 2)
	meters.add_child(sci_col)
	_sci_meter = UIMeter.new()
	_sci_meter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sci_col.add_child(_sci_meter)
	_sci_text = _criterion_label(UITheme.SCI)
	sci_col.add_child(_sci_text)
	var pirate_col := VBoxContainer.new()
	pirate_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pirate_col.add_theme_constant_override("separation", 2)
	meters.add_child(pirate_col)
	_pirate_meter = UIMeter.new()
	_pirate_meter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pirate_col.add_child(_pirate_meter)
	_pirate_text = _criterion_label(UITheme.PIRATE)
	pirate_col.add_child(_pirate_text)

	body.add_child(UITheme.vline(UITheme.HAIR, 1.0))

	var btn := Button.new()
	btn.text = "任务卡 ↗"
	btn.custom_minimum_size = Vector2(84, 0)
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	UITheme.style_button(btn, "ghost")
	btn.add_theme_color_override("font_color", UITheme.AMBER)
	btn.tooltip_text = "查看本阶段任务卡面与双方口径。"
	btn.pressed.connect(func(): task_requested.emit())
	body.add_child(btn)

	# 下：当前行动
	var turn_panel := VBoxContainer.new()
	turn_panel.add_theme_constant_override("separation", 0)
	outer.add_child(turn_panel)
	var turn_accent := ColorRect.new()
	turn_accent.color = Color(UITheme.CYAN, 0.35)
	turn_accent.custom_minimum_size = Vector2(0, 1)
	turn_panel.add_child(turn_accent)
	turn_view = RichTextLabel.new()
	turn_view.bbcode_enabled = true
	turn_view.fit_content = true
	turn_view.scroll_active = false
	turn_view.add_theme_font_override("normal_font", UITheme.body_font())
	turn_view.add_theme_font_size_override("normal_font_size", 11)
	turn_view.add_theme_constant_override("line_separation", 0)
	turn_view.add_theme_color_override("default_color", UITheme.INK)
	turn_panel.add_child(turn_view)

	refresh()


func _criterion_label(accent: Color) -> Label:
	var l := Label.new()
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", 10)
	l.add_theme_color_override("font_color", UITheme.MUTED)
	l.custom_minimum_size = Vector2(0, 14)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0))
	return l


func setup(st: GameState) -> void:
	state = st
	refresh()


func refresh() -> void:
	if state == null:
		return
	var is_task := mode == "task"
	task_root.visible = is_task
	turn_view.visible = not is_task
	if is_task:
		_update_title()
	else:
		_update_turn()


func _update_title() -> void:
	var t := state.task_info()
	_phase_label.text = "PHASE %02d / %02d     ROUND %02d / %02d" % [
		state.phase, state.phases_total, state.round_num, Rules.ROUNDS_PER_PHASE]
	if not t.is_empty():
		_task_label.set_text("任务【%s】" % String(t["name"]))
		_theme_label.text = "主题 · %s" % String(t["theme"])
		_sci_text.text = "科考口径 · %s" % state.task_text("sci")
		_pirate_text.text = "海盗口径 · %s" % state.task_text("pirate")
	else:
		_task_label.set_text("任务【—】")
		_theme_label.text = "主题 · —"
		_sci_text.text = ""
		_pirate_text.text = ""
	var sci_base := int(Rules.BASE_SCORE["sci"]) * state.count_side("sci")
	var pir_base := int(Rules.BASE_SCORE["pirate"]) * state.count_side("pirate")
	_sci_meter.setup("SCI / 科考队", "%.1f%%  ·  %d / %d" % [
		state.completion_rate("sci") * 100.0, state.side_total("sci"), sci_base],
		state.completion_rate("sci"), UITheme.SCI)
	_pirate_meter.setup("PIRATE / 海盗团", "%.1f%%  ·  %d / %d" % [
		state.completion_rate("pirate") * 100.0, state.side_total("pirate"), pir_base],
		state.completion_rate("pirate"), UITheme.PIRATE)


func _update_turn() -> void:
	var p := state.current_actor()
	if p.is_empty() or state.finished:
		turn_view.text = ""
		return
	var who := "%s" % String(p["name"])
	var tag := "AI" if bool(p["is_ai"]) else "你"
	var where := state.outside_pos_text(p)
	if not bool(p["outside"]):
		where = "舱内 · %s" % _pos_text(p)
	var extra := ""
	if not bool(p["outside"]):
		extra = "   步数 %d/%d" % [int(p["steps_left"]), state.speed_of(p)]
	turn_view.text = "[color=#a86a2c][font_size=10]NOW / 当前行动[/font_size][/color]   [b]%s[/b] [color=#5c6663]· %s · %s[/color]     [color=#a86a2c]AP[/color] [color=#a86a2c]%s[/color]     [color=#1f6b64]O2[/color] [color=#1f6b64]%s[/color]%s" % [
		who, tag, where,
		UITheme.pips(3, int(p["ap"])),
		UITheme.pips(int(p["o2_max"]), int(p["o2"])),
		extra]


func _pos_text(p: Dictionary) -> String:
	var cell: Vector2i = p["pos"]
	if MapModel.is_sea(cell):
		return MapModel.sea_label(cell)
	return "%s R%d·C%d" % [MapModel.layer_of(cell), cell.x, cell.y]

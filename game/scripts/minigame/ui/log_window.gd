class_name LogWindow
extends Window
## 黑匣记录器：独立测试窗口。上半为事件流，下半为遥测数据（分析轨/随身/道具/牌堆余量）。
## 视觉：近黑底、等宽读数、发丝分隔；不参与主界面的焦点与布局。

var state: GameState = null

var log_view: RichTextLabel
var debug_view: RichTextLabel
var _font: Font = null


func _ready() -> void:
	title = "BLACK BOX · 记录器"
	size = Vector2i(640, 720)
	min_size = Vector2i(460, 420)
	visible = false
	initial_position = Window.WINDOW_INITIAL_POSITION_ABSOLUTE
	position = _side_position()
	UITheme.apply(self)

	var bg := ColorRect.new()
	bg.color = UITheme.HULL
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	var page := MarginContainer.new()
	page.set_anchors_preset(Control.PRESET_FULL_RECT)
	page.add_theme_constant_override("margin_left", 12)
	page.add_theme_constant_override("margin_right", 12)
	page.add_theme_constant_override("margin_top", 10)
	page.add_theme_constant_override("margin_bottom", 10)
	add_child(page)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 6)
	page.add_child(root)

	# 抬头
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	root.add_child(head)
	head.add_child(UITheme.kicker("BLACK BOX / 黑匣记录器", UITheme.CYAN, 10))
	var exp := Control.new()
	exp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	exp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(exp)
	head.add_child(UITheme.kicker("LIVE · MARIANA", UITheme.FAINT, 9))
	var close := Button.new()
	close.text = "关闭 ✕"
	close.custom_minimum_size = Vector2(0, 24)
	UITheme.style_button(close, "ghost")
	close.add_theme_font_size_override("font_size", 10)
	close.pressed.connect(toggle)
	head.add_child(close)
	root.add_child(UITheme.hline(Color(UITheme.HAIR, 0.9)))

	# 01 事件流
	root.add_child(_section("01 · EVENT STREAM / 事件流", UITheme.AMBER))
	log_view = _make_view("normal_font_size", 11)
	root.add_child(_wrap_view(log_view, true))

	root.add_child(UITheme.hline(Color(UITheme.HAIR, 0.9)))

	# 02 遥测
	root.add_child(_section("02 · TELEMETRY / 遥测数据", UITheme.CYAN))
	debug_view = _make_view("normal_font_size", 10)
	debug_view.scroll_following = false
	debug_view.fit_content = true
	debug_view.scroll_active = false
	root.add_child(_wrap_view(debug_view, true))
	root.add_child(UITheme.kicker("AUTO-REFRESH · EVERY ACTION", UITheme.FAINT, 8))


func _section(text: String, color: Color) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var bar := ColorRect.new()
	bar.color = Color(color, 0.8)
	bar.custom_minimum_size = Vector2(3, 10)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(bar)
	row.add_child(UITheme.kicker(text, color, 9))
	return row


func _make_view(size_key: String, size: int) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.scroll_following = true
	r.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	r.size_flags_vertical = Control.SIZE_EXPAND_FILL
	r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.add_theme_font_override("normal_font", UITheme.mono_font())
	r.add_theme_font_size_override(size_key, size)
	r.add_theme_constant_override("line_separation", 2)
	return r


func _wrap_view(view: RichTextLabel, expand: bool) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UITheme.panel_style(Color(1, 1, 1, 0.55), UITheme.HAIR, 1))
	if expand:
		panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
		panel.custom_minimum_size = Vector2(0, 180)
	panel.add_child(view)
	return panel


# 显示时把窗口挪到主窗口右侧，避免遮挡棋盘
func _side_position() -> Vector2i:
	var r := get_tree().root
	return Vector2i(int(r.position.x) + int(r.size.x) + 8, 40)


func toggle() -> void:
	visible = not visible
	if visible:
		position = _side_position()
		move_to_foreground()


func setup(st: GameState) -> void:
	state = st


func append_log(text: String) -> void:
	if log_view != null:
		log_view.append_text(text + "\n")


func refresh_debug() -> void:
	if debug_view == null or state == null:
		return
	var lines: Array = []
	for i in range(state.players.size()):
		var p: Dictionary = state.players[i]
		var col := UITheme.SCI.to_html(false) if String(p["faction"]) == "sci" else UITheme.PIRATE.to_html(false)
		lines.append("[b][color=#%s]%02d %s[/color][/b]  [color=#8c948f]艇[/color] %s   [color=#8c948f]步数[/color] %d/%d" % [
			col, i + 1, String(p["name"]), String(Rules.SUBMERSIBLES[String(p["sub"])]["name"]),
			int(p["steps_left"]), state.speed_of(p)])
		var track_parts: Array = []
		for s in p["track"]:
			track_parts.append("%s(%d)" % [String(s["name"]), int(s["remaining"])])
		lines.append("[color=#8c948f]  分析轨[/color] %s" % ("、".join(track_parts) if not track_parts.is_empty() else "—"))
		var carry_parts: Array = []
		for s in p["carried"]:
			carry_parts.append("%s" % String(s["name"]))
		lines.append("[color=#8c948f]  随身　[/color] %s" % ("、".join(carry_parts) if not carry_parts.is_empty() else "—"))
		var item_parts: Array = []
		for it in p["items"]:
			item_parts.append(String(Rules.ITEMS[String(it)]["name"]))
		lines.append("[color=#8c948f]  道具　[/color] %s" % ("、".join(item_parts) if not item_parts.is_empty() else "—"))
		if bool(p["outside"]):
			lines.append("[color=#1f6b64]  %s（%s）[/color]" % [state.outside_pos_text(p), String(p["area_layer"])])
	var deck_info: Array = []
	for layer in Rules.LAYERS:
		deck_info.append("%s×%d" % [layer, state.decks.get(layer, []).size()])
	lines.append("")
	lines.append("[color=#a86a2c]牌堆余量[/color]　" + "　".join(deck_info))
	lines.append("[color=#8c948f]事件 %d 条 · 标记 %d 个[/color]" % [state.events.size(), state.markers_placed])
	debug_view.text = "\n".join(lines)

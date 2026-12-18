class_name TelemetryPanel
extends PanelContainer
## 遥测台：棋盘右侧的常驻信息柱。
## 船员状态、最近行动、五层牌堆余量——把原本空置的横向空间变成可读的仪器读数。

var state: GameState = null

var _crew_host: VBoxContainer
var _log_view: RichTextLabel
var _stack_cols: Array = []
var _crew_rows: Array = []
var _recent: Array = []
var _tag_re: RegEx = null


func _ready() -> void:
	_build()


func _build() -> void:
	add_theme_stylebox_override("panel", UITheme.panel_style(Color(1, 1, 1, 0.55), UITheme.HAIR, 1))
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	add_child(vb)

	var accent := ColorRect.new()
	accent.color = Color(UITheme.CYAN, 0.55)
	accent.custom_minimum_size = Vector2(0, 2)
	accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(accent)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	vb.add_child(head)
	head.add_child(UITheme.kicker("TELEMETRY / 遥测台", UITheme.CYAN, 10))
	head.add_child(_expander())
	head.add_child(UITheme.kicker("LIVE", UITheme.FAINT, 9))
	vb.add_child(UITheme.hline(Color(UITheme.HAIR, 0.9)))

	vb.add_child(UITheme.kicker("CREW / 船员状态", UITheme.MUTED, 9))
	_crew_host = VBoxContainer.new()
	_crew_host.add_theme_constant_override("separation", 3)
	vb.add_child(_crew_host)

	vb.add_child(UITheme.hline(Color(UITheme.HAIR, 0.7)))
	vb.add_child(UITheme.kicker("ACTION LOG / 最近行动", UITheme.MUTED, 9))
	_log_view = RichTextLabel.new()
	_log_view.bbcode_enabled = true
	_log_view.fit_content = false
	_log_view.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_log_view.scroll_active = false
	_log_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log_view.add_theme_font_override("normal_font", UITheme.body_font())
	_log_view.add_theme_font_size_override("normal_font_size", 10)
	_log_view.add_theme_constant_override("line_separation", 3)
	_log_view.add_theme_color_override("default_color", UITheme.INK)
	_log_view.custom_minimum_size = Vector2(0, 36)
	vb.add_child(_log_view)

	vb.add_child(UITheme.hline(Color(UITheme.HAIR, 0.7)))
	vb.add_child(UITheme.kicker("STACKS / 牌堆余量", UITheme.MUTED, 9))
	var stacks := HBoxContainer.new()
	stacks.add_theme_constant_override("separation", 4)
	vb.add_child(stacks)
	for layer in Rules.LAYERS:
		var col := ColorRect.new()
		col.color = Color(_layer_color(String(layer), UITheme.MUTED), 0.75)
		col.custom_minimum_size = Vector2(2, 10)
		col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var item := HBoxContainer.new()
		item.add_theme_constant_override("separation", 4)
		item.add_child(col)
		var cell := VBoxContainer.new()
		cell.add_theme_constant_override("separation", 0)
		var nm := UITheme.kicker(_clip(String(layer), 3), UITheme.FAINT, 7)
		cell.add_child(nm)
		var cnt := UITheme.label("0", UITheme.INK, 11)
		cnt.add_theme_font_override("font", UITheme.mono_font())
		cell.add_child(cnt)
		item.add_child(cell)
		stacks.add_child(item)
		_stack_cols.append(cnt)
	stacks.add_child(_expander())


func _layer_color(layer: String, fallback: Color) -> Color:
	var cols := {
		"透光层": Color("6bc6d9"), "弱光层": Color("4f9fb4"),
		"深海层": Color("357b95"), "深渊层": Color("235b74"),
		"超深渊层": Color("153f56"),
	}
	return cols.get(layer, fallback)


func _expander() -> Control:
	var c := Control.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


func setup(st: GameState) -> void:
	state = st
	_build_crew()
	refresh()


func _build_crew() -> void:
	for c in _crew_host.get_children():
		_crew_host.remove_child(c)
		c.queue_free()
	_crew_rows = []
	for p in state.players:
		var panel := PanelContainer.new()
		panel.add_theme_stylebox_override("panel", UITheme.panel_style(Color(1, 1, 1, 0.55), UITheme.HAIR, 1))
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 7)
		panel.add_child(hb)
		var bar := ColorRect.new()
		bar.custom_minimum_size = Vector2(2, 0)
		bar.size_flags_vertical = Control.SIZE_EXPAND_FILL
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hb.add_child(bar)
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 0)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hb.add_child(col)
		var line1 := HBoxContainer.new()
		line1.add_theme_constant_override("separation", 6)
		col.add_child(line1)
		var nm := UITheme.label("", UITheme.INK, 11)
		line1.add_child(nm)
		var meta := UITheme.kicker("", UITheme.MUTED, 8)
		line1.add_child(meta)
		line1.add_child(_expander())
		var pos := UITheme.kicker("", UITheme.MUTED, 8)
		line1.add_child(pos)
		var line2 := HBoxContainer.new()
		line2.add_theme_constant_override("separation", 9)
		col.add_child(line2)
		var o2 := UITheme.kicker("", UITheme.CYAN, 9)
		line2.add_child(o2)
		var ap := UITheme.kicker("", UITheme.AMBER, 9)
		line2.add_child(ap)
		line2.add_child(_expander())
		var stats := UITheme.kicker("", UITheme.FAINT, 8)
		line2.add_child(stats)
		_crew_host.add_child(panel)
		_crew_rows.append({
			"panel": panel, "bar": bar, "name": nm, "meta": meta,
			"pos": pos, "o2": o2, "ap": ap, "stats": stats,
		})


func refresh() -> void:
	if state == null:
		return
	_update_crew()
	_update_log()
	for i in range(mini(_stack_cols.size(), Rules.LAYERS.size())):
		var layer := String(Rules.LAYERS[i])
		var cnt: Label = _stack_cols[i]
		cnt.text = str((state.decks.get(layer, []) as Array).size())


func _update_crew() -> void:
	for i in range(mini(state.players.size(), _crew_rows.size())):
		var p: Dictionary = state.players[i]
		var row: Dictionary = _crew_rows[i]
		var sci := String(p["faction"]) == "sci"
		var col := UITheme.SCI if sci else UITheme.PIRATE
		var active := int(p["id"]) == state.current_player_id and not state.phase_over
		var panel: PanelContainer = row["panel"]
		panel.add_theme_stylebox_override("panel", UITheme.panel_style(
			Color(1, 1, 1, 0.85) if active else Color(1, 1, 1, 0.55),
			Color(UITheme.CYAN, 0.55) if active else UITheme.HAIR,
			1, UITheme.CYAN if active else col, 2))
		(row["bar"] as ColorRect).color = UITheme.CYAN if active else col
		var nm: Label = row["name"]
		nm.text = "%02d %s" % [i + 1, String(p["name"])]
		nm.add_theme_color_override("font_color", UITheme.INK)
		var meta: Label = row["meta"]
		meta.text = "%s · %s%s" % [String(p["role"]), "AI" if bool(p["is_ai"]) else "真人",
			" · ◀" if active else ""]
		var pos: Label = row["pos"]
		pos.text = _pos_text(p)
		pos.add_theme_color_override("font_color", UITheme.CYAN if bool(p["outside"]) else UITheme.MUTED)
		var o2: Label = row["o2"]
		var o2n := int(p["o2"])
		o2.text = "O2 " + UITheme.pips(int(p["o2_max"]), o2n)
		o2.add_theme_color_override("font_color", UITheme.CYAN if o2n > 1 else UITheme.CORAL)
		var ap: Label = row["ap"]
		ap.text = "AP " + UITheme.pips(3, int(p["ap"]))
		var stats: Label = row["stats"]
		stats.text = "载 %d/%d · 随身 %d · 轨 %d" % [
			state.occupied(p), state.capacity(p),
			(p["carried"] as Array).size(), (p["track"] as Array).size()]


func _update_log() -> void:
	var lines: Array = []
	for i in range(_recent.size() - 1, -1, -1):
		lines.append("[color=#8c948f]▪[/color] " + _clip(String(_recent[i]), 110))
	_log_view.text = "\n".join(lines) if not lines.is_empty() else "[color=#8c948f]等待行动记录…[/color]"


## 由主界面在消费事件时调用：把最近行动写入遥测台。
func record(text: String) -> void:
	if text.strip_edges() == "":
		return
	if _tag_re == null:
		_tag_re = RegEx.new()
		_tag_re.compile("\\[[^\\]]*\\]")
	var clean := _tag_re.sub(text, "", true).strip_edges()
	if clean == "":
		return
	_recent.append(clean)
	if _recent.size() > 6:
		_recent.pop_front()
	_update_log()


func _pos_text(p: Dictionary) -> String:
	if bool(p["outside"]):
		return "%s · %s" % [state.outside_pos_text(p), String(p["area_layer"])]
	var cell: Vector2i = p["pos"]
	if MapModel.is_sea(cell):
		return MapModel.sea_label(cell)
	return "%s R%d·C%d" % [MapModel.layer_of(cell), cell.x, cell.y]


func _clip(text: String, n: int) -> String:
	return text if text.length() <= n else text.substr(0, n - 1) + "…"


class_name CardDetail
extends CanvasLayer
## 样本档案 · 卡片详情弹窗：遮罩＋档案面板，按卡类切换强调色。
## 入口：玩家面板样本／分析轨样本、info_bar 当前任务卡、牌区正面卡。数据一律来自 game_state/Rules。

const COL_SCI := "5cc8ff"
const COL_PIRATE := "f5b25e"

var _dim: ColorRect
var _panel: PanelContainer
var _accent: ColorRect
var _kicker: Label
var _title: Label
var _body: RichTextLabel


func _ready() -> void:
	layer = 100
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(root)

	_dim = ColorRect.new()
	_dim.color = Color(0.008, 0.025, 0.04, 0.72)
	_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_dim.gui_input.connect(_on_dim_input)
	root.add_child(_dim)

	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(cc)

	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", _panel_style())
	cc.add_child(_panel)

	var rail := HBoxContainer.new()
	rail.add_theme_constant_override("separation", 0)
	_panel.add_child(rail)
	_accent = ColorRect.new()
	_accent.color = UITheme.SCI
	_accent.custom_minimum_size = Vector2(3, 0)
	_accent.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rail.add_child(_accent)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 0)
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rail.add_child(vb)

	var kick_row := HBoxContainer.new()
	kick_row.add_theme_constant_override("separation", 8)
	vb.add_child(kick_row)
	_kicker = UITheme.kicker("SPECIMEN FILE / 样本档案", UITheme.SCI, 10)
	kick_row.add_child(_kicker)
	var exp := Control.new()
	exp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	exp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	kick_row.add_child(exp)
	var close := Button.new()
	close.text = "ESC ✕"
	close.custom_minimum_size = Vector2(0, 26)
	UITheme.style_button(close, "ghost")
	close.add_theme_font_size_override("font_size", 10)
	close.add_theme_font_override("font", UITheme.mono_font())
	close.tooltip_text = "关闭档案（也可点击遮罩或按 Esc）。"
	close.pressed.connect(close_self)
	kick_row.add_child(close)

	_title = UITheme.label("样本", UITheme.INK, 26, true)
	_title.add_theme_font_override("font", UITheme.serif_font())
	vb.add_child(_title)
	vb.add_child(UITheme.hline(Color(UITheme.HAIR, 1.0)))
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 12)
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(gap)

	_body = RichTextLabel.new()
	_body.bbcode_enabled = true
	_body.fit_content = true
	_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.scroll_active = false
	_body.custom_minimum_size = Vector2(clampf(get_viewport().get_visible_rect().size.x * 0.42, 420.0, 620.0), 0)
	_body.add_theme_font_override("normal_font", UITheme.body_font())
	_body.add_theme_font_size_override("normal_font_size", 13)
	_body.add_theme_constant_override("line_separation", 6)
	_body.add_theme_color_override("default_color", UITheme.INK)
	vb.add_child(_body)

	var foot_gap := Control.new()
	foot_gap.custom_minimum_size = Vector2(0, 14)
	foot_gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(foot_gap)
	vb.add_child(UITheme.hline(Color(UITheme.HAIR, 0.7)))
	var foot := UITheme.kicker("SOURCE · RULES CARD TABLE", UITheme.FAINT, 9)
	vb.add_child(foot)

	visible = false


func _panel_style() -> StyleBoxFlat:
	var sb := UITheme.panel_style(Color(1, 1, 1, 0.98), UITheme.HAIR_HI, 1)
	sb.content_margin_left = 18.0
	sb.content_margin_right = 18.0
	sb.content_margin_top = 14.0
	sb.content_margin_bottom = 12.0
	return sb


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		close_self()
		get_viewport().set_input_as_handled()


func _on_dim_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		close_self()


func close_self() -> void:
	visible = false


func _set_kind(kind: String, d: Dictionary) -> void:
	var accent := UITheme.SCI
	var kick := "SPECIMEN FILE / 样本档案"
	var title := String(d.get("name", d.get("q", "卡片")))
	match kind:
		"event":
			accent = UITheme.PIRATE
			kick = "EVENT RECORD / 事件记录"
		"question":
			accent = UITheme.CYAN
			kick = "SCIENCE QUIZ / 科普题库"
			title = "科普答题"
		"task":
			accent = UITheme.AMBER
			kick = "MISSION CARD / 任务卡"
		"creature":
			accent = UITheme.SCI
			if bool(d.get("star", false)):
				title += "　★"
	_accent.color = accent
	_kicker.text = kick
	_kicker.add_theme_color_override("font_color", accent)
	_title.text = title


# 统一入口：kind ∈ creature / event / question / task
func show_card(kind: String, d: Dictionary) -> void:
	if d.is_empty():
		return
	_set_kind(kind, d)
	match kind:
		"creature":
			_show_creature(d)
		"event":
			_show_event(d)
		"question":
			_show_question(d)
		"task":
			_show_task(d)
		_:
			_body.text = String(d.get("name", String(d.get("q", "?"))))
	visible = true
	_panel.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(_panel, "modulate:a", 1.0, 0.16).set_ease(Tween.EASE_OUT)


func _stat(label: String, value: String, accent: String) -> String:
	return "[color=#8c948f][font_size=9]%s[/font_size][/color]  [color=#%s][b]%s[/b][/color]" % [
		label, accent, value]


func _show_creature(d: Dictionary) -> void:
	var star := bool(d.get("star", false))
	var lines: Array = []
	lines.append("%s    %s    %s" % [
		_stat("LAYER 层", String(d.get("layer", "?")), "e6f0f4"),
		_stat("SIZE 载位", str(int(d.get("size", 0))), "e6f0f4"),
		_stat("ANALYSIS 分析", "%d 回合" % int(d.get("analysis", 0)), "e6f0f4")])
	lines.append("")
	lines.append("[color=#8c948f][font_size=9]SCORE / 计分[/font_size][/color]")
	lines.append("[color=#%s][font_size=11]科考[/font_size] [b][font_size=22]+%d[/font_size][/b][/color]　　[color=#%s][font_size=11]经济[/font_size] [b][font_size=22]+%d[/font_size][/b][/color]" % [
		COL_SCI, int(d.get("sci", 0)), COL_PIRATE, int(d.get("eco", 0))])
	lines.append("[color=#8c948f][font_size=10]样本进入分析轨后，需经过对应数量的完整己方回合才完成分析；完成后可按阵营计入积分。[/font_size][/color]")
	if star:
		lines.append("")
		lines.append("[color=#a86a2c]★ 稀有样本 · 可满足「稀缺标本／星级样本」类任务[/color]")
		lines.append("")
	var trivia := String(d.get("trivia", ""))
	if trivia != "":
		lines.append("[color=#8c948f][font_size=9]FIELD NOTE / 科普[/font_size][/color]")
		lines.append("[color=#5c6663]%s[/color]" % trivia)
	# 所属层的生态速览（纯文案，帮助新手理解「为什么这层值得来」）
	var guide := String(Rules.LAYER_GUIDE.get(String(d.get("layer", "")), ""))
	if guide != "":
		lines.append("")
		lines.append("[color=#8c948f][font_size=9]LAYER GUIDE / 本层速览[/font_size][/color]")
		lines.append("[color=#5c6663]%s[/color]" % guide)
	_body.text = "\n".join(lines)


func _show_event(d: Dictionary) -> void:
	var lines: Array = []
	lines.append("[color=#b86b2e][font_size=10]EVENT / 事件效果[/font_size][/color]")
	var text := String(d.get("text", ""))
	if text != "":
		lines.append("[font_size=15]%s[/font_size]" % text)
	else:
		lines.append("[color=#8c948f]（无附加效果文本）[/color]")
	lines.append("")
	lines.append("[color=#8c948f][font_size=9]NOTE / 备注[/font_size][/color]")
	lines.append("[color=#5c6663]事件卡在翻面结算后立即生效，结算完成即弃置。[/color]")
	_body.text = "\n".join(lines)


func _show_question(d: Dictionary) -> void:
	var lines: Array = []
	lines.append("[font_size=16]%s[/font_size]" % String(d.get("q", "?")))
	lines.append("")
	lines.append("[color=#1f6b64][font_size=9]OPTIONS / 选项[/font_size][/color]")
	lines.append("[color=#2f6b3a]正确答案　%s[/color]" % String(d.get("right", "")))
	lines.append("[color=#b84033]干扰选项　%s[/color]" % String(d.get("wrong", "")))
	var rid := String(d.get("reward", ""))
	if rid != "" and Rules.ITEMS.has(rid):
		lines.append("")
		lines.append("[color=#a86a2c][font_size=9]REWARD / 奖励[/font_size][/color]")
		lines.append("道具【%s】——%s" % [String(Rules.ITEMS[rid]["name"]), String(Rules.ITEMS[rid]["text"])])
	var trivia := String(d.get("trivia", ""))
	if trivia != "":
		lines.append("")
		lines.append("[color=#8c948f][font_size=9]FIELD NOTE / 科普[/font_size][/color]")
		lines.append("[color=#5c6663]%s[/color]" % trivia)
	_body.text = "\n".join(lines)


func _show_task(d: Dictionary) -> void:
	var lines: Array = []
	lines.append("%s" % _stat("THEME 主题", String(d.get("theme", "—")), "f0b35b"))
	lines.append("")
	lines.append("[color=#3373a6][font_size=9]SCI CRITERION / 科考口径[/font_size][/color]")
	lines.append("[font_size=14]%s[/font_size]" % String(d.get("sci_text", "")))
	lines.append("")
	lines.append("[color=#b86b2e][font_size=9]PIRATE CRITERION / 海盗口径[/font_size][/color]")
	lines.append("[font_size=14]%s[/font_size]" % String(d.get("pirate_text", "")))
	var hint := String(d.get("hint", ""))
	if hint != "":
		lines.append("")
		lines.append("[color=#8c948f][font_size=9]TACTICS / 达成思路[/font_size][/color]")
		lines.append("[color=#5c6663][font_size=12]%s[/font_size][/color]" % hint)
	_body.text = "\n".join(lines)

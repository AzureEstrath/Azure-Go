## 【跨文件】上游：Main.gd、PetShell.gd
## 　　　　　下游：—
extends CanvasLayer
## 纸感二选一对话框（v5.0.3）：替代 Godot 原生 ConfirmationDialog。
##
## 原生对话框用系统主题与固定尺寸，在窄窗口里会截断文字、配色也和纸感 UI 打架。
## 这里统一走 GufengTheme：纸面卡片、墨色正文、随视口收窄的宽度、正文自动换行。
##
## 用法（await 直接拿到结果）：
##     var dlg := ChoiceDialogScript.new()
##     dlg.title_text = "语音朗读"
##     dlg.body_text = "…"
##     dlg.ok_text = "开启语音"
##     dlg.cancel_text = "先静音"
##     add_child(dlg)
##     var picked: bool = await dlg.finished
##     dlg.queue_free()

signal finished(value: bool)

var title_text := ""
var body_text := ""
var ok_text := "确定"
var cancel_text := "取消"
## true = 确认键在左（默认确认在右，与纸面 UI 的「主操作在右」一致）
var ok_first := false

var _done := false

## Godot 回调：铺半透明遮罩 + 居中纸卡（宽度随视口收窄、正文自动换行），并开启键盘输入。
func _ready() -> void:
	layer = 80
	var veil := ColorRect.new()
	veil.color = Color(0.05, 0.08, 0.11, 0.42)
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	veil.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(veil)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 20)
	margin.add_theme_constant_override("margin_right", 20)
	margin.add_theme_constant_override("margin_top", 20)
	margin.add_theme_constant_override("margin_bottom", 20)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(margin)

	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(center)

	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", GufengTheme.veil_card(0.995, 24))
	var vp := get_viewport().get_visible_rect().size
	card.custom_minimum_size.x = clampf(vp.x - 96.0, 300.0, 520.0)
	center.add_child(card)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	card.add_child(col)

	var head := Label.new()
	head.text = title_text
	head.add_theme_font_override("font", GufengTheme.display_font())
	head.add_theme_font_size_override("font_size", 20)
	head.add_theme_color_override("font_color", GufengTheme.INK)
	col.add_child(head)

	var rule := ColorRect.new()
	rule.color = Color(GufengTheme.ACCENT, 0.28)
	rule.custom_minimum_size.y = 1
	col.add_child(rule)

	var body := Label.new()
	body.text = body_text
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_font_size_override("font_size", 13)
	body.add_theme_color_override("font_color", GufengTheme.INK_SOFT)
	body.add_theme_constant_override("line_spacing", 5)
	col.add_child(body)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.alignment = BoxContainer.ALIGNMENT_END
	col.add_child(row)

	var ok := Button.new()
	ok.text = ok_text
	GufengTheme.apply_seal_button(ok, true)
	ok.pressed.connect(func(): _close(true))
	var cancel := Button.new()
	cancel.text = cancel_text
	GufengTheme.apply_button(cancel)
	cancel.pressed.connect(func(): _close(false))
	if ok_first:
		row.add_child(ok)
		row.add_child(cancel)
	else:
		row.add_child(cancel)
		row.add_child(ok)

	# 键盘：Enter = 确认，Esc = 取消（与原生对话框的习惯一致）
	set_process_input(true)

## 键盘输入：Enter / 小键盘 Enter = 确认，Esc = 取消；只认按下、忽略长按重复。
func _input(event: InputEvent) -> void:
	if _done or not (event is InputEventKey) or not event.pressed or event.echo:
		return
	if event.keycode == KEY_ESCAPE:
		_close(false)
		get_viewport().set_input_as_handled()
	elif event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER:
		_close(true)
		get_viewport().set_input_as_handled()

## 收口：只生效一次，发 finished(value)；调用方 await 后自行 queue_free。
func _close(value: bool) -> void:
	if _done:
		return
	_done = true
	finished.emit(value)

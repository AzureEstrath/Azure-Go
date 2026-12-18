class_name UIMeter
extends Control
## 分段式完成度读数：左侧科考／海盗标签，右侧数值，下方 22 段发光刻度。
## 用于任务条；比普通进度条更贴近「测量仪器」的视觉语言。

var title := ""
var value := ""
var ratio := 0.0
var accent := UITheme.SCI
var segments := 22

var _font: Font = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(250, 30)
	_font = ThemeDB.fallback_font


func setup(p_title: String, p_value: String, p_ratio: float, p_accent: Color) -> void:
	title = p_title
	value = p_value
	ratio = clampf(p_ratio, 0.0, 1.0)
	accent = p_accent
	queue_redraw()


func _draw() -> void:
	if _font == null:
		_font = UITheme.body_font()
	var w := size.x
	var mono := UITheme.mono_font()
	draw_string(mono, Vector2(0.0, 12.0), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, UITheme.MUTED)
	draw_string(mono, Vector2(0.0, 14.0), value, HORIZONTAL_ALIGNMENT_RIGHT, w, 13, UITheme.INK)
	var bar_y := 21.0
	var bar_h := 6.0
	var gap := 2.0
	var sw := (w - gap * float(segments - 1)) / float(segments)
	var filled := int(round(ratio * float(segments)))
	for i in range(segments):
		var x := float(i) * (sw + gap)
		if i < filled:
			draw_rect(Rect2(x, bar_y, sw, bar_h), accent, true)
			draw_rect(Rect2(x, bar_y, sw, 1.0), Color(1, 1, 1, 0.28), true)
		else:
			draw_rect(Rect2(x, bar_y, sw, bar_h), Color(1, 1, 1, 0.045), true)
			draw_rect(Rect2(x, bar_y, sw, bar_h), Color(1, 1, 1, 0.07), false, 1.0)

class_name TaskTitle
extends Control
## 任务条的大标题：自己画字，不用 Label / RichTextLabel。
## 某些机器上 Label 会在窗口左上角残留一帧同文本；自绘可以彻底避开这条渲染路径。

var text := ""
var font_size := 16
var color := UITheme.INK


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(0, 24)


func set_text(t: String) -> void:
	if text == t:
		return
	text = t
	update_minimum_size()
	queue_redraw()


func _get_minimum_size() -> Vector2:
	var f := UITheme.serif_font()
	var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	return Vector2(w, 24.0)


func _draw() -> void:
	if text == "":
		return
	var f := UITheme.serif_font()
	draw_string(f, Vector2(0.0, f.get_ascent(font_size)), text,
		HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)

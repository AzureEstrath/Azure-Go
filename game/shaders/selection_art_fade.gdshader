shader_type canvas_item;
render_mode unshaded;

// 启动选择页的人物背景：右侧渐显、左侧淡出，让文字仍然可读。
// 参考图本身是白底，卡片也是白底，所以 alpha 淡出不会露出方形边缘。

uniform float fade_start : hint_range(0.0, 1.0) = 0.02;
uniform float fade_end : hint_range(0.0, 1.0) = 0.55;
uniform float opacity : hint_range(0.0, 1.0) = 0.72;

void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	COLOR = vec4(tex.rgb, tex.a * smoothstep(fade_start, fade_end, UV.x) * opacity);
}

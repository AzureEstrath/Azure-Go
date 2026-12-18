## 【跨文件】上游：Launcher.gd ｜ 下游：AzureConfig.gd、AssistantProfiles.gd、GufengTheme.gd
extends Control
## 启动动效（v5.0.6）：在**服务拉起的同一段时间**里播放，把「等后端」变成「她醒过来」。
##
## 为什么放在 Launcher：服务（LLM / KataGo / 双后端）本来就有一两秒到十几秒的冷启动，
## 过去这段时间是空白窗口或直接卡在选择页；现在先在启动页里跑动画，同时后台把
## `dev_local.ps1 -NoGame` 拉起来，动画结束就正好能连上（见 Launcher._show_launch）。
##
## 三种风格（`style`）——都只用 `_draw()` 画，不依赖任何贴图：
##   · breath  ：一息微光在中心呼吸，随后散成粒子光晕（温柔、无主题）
##   · ribbon  ：流动的光带从两侧掠过，收束成一道水平光缝（夜色、Bordeaux）
##   · crystal ：冷色晶格从中心结晶扩散，节点连成一张网（利落、未来感）
##
## 注意：这三套**刻意不用围棋语汇**（没有棋盘网格、没有星位、没有棋子）。
## 这里是「程序醒来」的动效，不是棋局的一部分；围棋视觉只属于对局窗口。
##
## 约定：
##   · `progress` 由调用方推进（0=刚开始，1=服务就绪），内部只做平滑，不自己发请求；
##   · `close()` 淡出后发 `finished`，调用方再决定进选择页还是直接进桌宠；
##   · 无头 / 截图模式不播放（见 Launcher 的 `--shot-launch=` / `--shot-select=`）。

signal finished
signal skipped

## 三种风格之一；未知值按 breath 处理。旧键（ink/orbit/press）在 `normalize_style` 里映射过来。
var style := "breath"
## 服务就绪度（0..1）。调用方按 /api/health 推进；内部平滑到 `_p`。
var progress := 0.0
## 桌宠小窗（240×280）用紧凑排版：字号与留白按窗口宽度收缩。
var compact := false
## 启动页上显示的名字（由 Launcher 传入选中的助手名）。
var assistant_name := "Azure"
## 副标题（默认是「正在唤醒」；截图时可以改成别的）。
var subtitle := "正在唤醒"

const STYLES := ["breath", "ribbon", "ribbon_light", "crystal"]
## 旧键兼容（v5.0.6 的三套围棋母题）：只做映射，不再绘制。
const STYLE_ALIASES := {"ink": "breath", "orbit": "ribbon", "press": "crystal"}

## 纯函数：把任意输入规整成受支持的风格（未知值 → breath）。
static func normalize_style(v: String) -> String:
	var s := str(v).strip_edges().to_lower()
	if STYLE_ALIASES.has(s):
		s = STYLE_ALIASES[s]
	return s if s in STYLES else "breath"

var _t := 0.0
var _p := 0.0
var _closing := false
## 确定性扰动用的种子：同一帧永远画出同一个形状（截图可复现）。
var _seed := 7

## 入场：铺满父级、吞鼠标、开逐帧与按键处理，并加入 `launch_screen` 组供 Launcher 查找
func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_process(true)
	set_process_unhandled_input(true)
	add_to_group("launch_screen")

## 每帧：推进动画时间，把 `progress` 平滑到内部 `_p`，再请求重绘；淡出中不再更新
func _process(delta: float) -> void:
	if _closing:
		return
	_t += delta
	_p = lerpf(_p, clampf(progress, 0.0, 1.0), clampf(delta * 3.2, 0.0, 1.0))
	queue_redraw()

## 外部推进就绪度（0..1）。平滑在 `_process` 里做，避免进度条一跳一跳。
func set_progress(v: float) -> void:
	progress = clampf(v, 0.0, 1.0)

## 调试 / 截图：直接跳到某个动画时间（秒），保证截图可复现。
func set_time(t: float) -> void:
	_t = maxf(0.0, t)
	queue_redraw()

## 淡出并结束（调用方 await `finished`）。
func close() -> void:
	if _closing:
		return
	_closing = true
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, 0.28).set_ease(Tween.EASE_IN)
	await tw.finished
	finished.emit()
	queue_free()

## 鼠标按下即跳过：发 `skipped` 并吃掉事件（淡出中不响应）
func _gui_input(event: InputEvent) -> void:
	if _closing:
		return
	if event is InputEventMouseButton and event.pressed:
		skipped.emit()
		accept_event()

## 键盘 Esc / 空格 / 回车即跳过：发 `skipped` 并标记已处理（淡出中、长按重复不响应）
func _unhandled_input(event: InputEvent) -> void:
	if _closing:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode in [KEY_ESCAPE, KEY_SPACE, KEY_ENTER]:
			skipped.emit()
			get_viewport().set_input_as_handled()

# ================= 绘制入口 =================

## 绘制入口：按 `style` 分派到 breath / ribbon / ribbon_light / crystal 四套程序化动效，再画底部进度
func _draw() -> void:
	var w := size.x
	var h := size.y
	if w < 2.0 or h < 2.0:
		return
	match style:
		"ribbon":
			_draw_ribbon(w, h, true)
		"ribbon_light":
			_draw_ribbon(w, h, false)
		"crystal":
			_draw_crystal(w, h)
		_:
			_draw_breath(w, h)
	_draw_footer(w, h)

## 缓动：先快后慢，让「扩散 / 收束」有落点。
static func _ease(x: float) -> float:
	var t := clampf(x, 0.0, 1.0)
	return 1.0 - pow(1.0 - t, 3.0)

## 标题字体（走主题的展示字体）
func _font() -> Font:
	return GufengTheme.display_font()

## 小字字体（主题正文字体，用于副标题 / 页脚）
func _micro_font() -> Font:
	return GufengTheme.font()

## 以 x 居中画一行字：先量宽再落笔；不传字体时用展示字体
func _text_center(text: String, y: float, px: int, col: Color, w: float, f: Font = null) -> void:
	var font := f if f != null else _font()
	var tw := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	draw_string(font, Vector2((w - tw) * 0.5, y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, col)

# ================= ① breath：一息微光 =================

## 风格一「呼吸」：近白底上一团冷光缓脉动，向外散三圈声呐环与 96 颗粒子，就绪度越高越亮
func _draw_breath(w: float, h: float) -> void:
	# 近白底 + 一团极淡的冷光：不用纸色，避免和围棋的宣纸视觉混淆
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.972, 0.976, 0.984), true)
	var c := Vector2(w * 0.5, h * 0.42)
	var unit := minf(w, h)
	var accent := GufengTheme.ACCENT
	var t := _t
	var reveal := _ease(_p)

	# 底色光晕：随呼吸轻微起伏
	var pulse := 1.0 + 0.06 * sin(t * 1.5)
	for k in range(9):
		var r := unit * (0.07 + 0.055 * float(k)) * pulse
		draw_circle(c, r, Color(accent, 0.030 * (1.0 - float(k) / 10.0)))

	# 核心：两层实心，就绪度越高越亮
	var core := unit * 0.020 * (0.6 + 0.4 * reveal)
	draw_circle(c, core * 1.9, Color(accent, 0.10))
	draw_circle(c, core, Color(accent, 0.92))

	# 呼吸环：三圈不同相位的「声呐」，向外扩散并淡出
	for i in range(3):
		var phase := fmod(t * 0.55 + float(i) / 3.0, 1.0)
		var r := unit * (0.05 + 0.30 * phase)
		var a := (1.0 - phase) * 0.22 * (0.4 + 0.6 * reveal)
		draw_arc(c, r, 0.0, TAU, 96, Color(accent, a), 1.4, true)

	# 粒子光晕：96 个点沿确定性角度缓慢外漂（黄金角分布，不会结块）
	for i in range(96):
		var ang := float(i) * 2.399963 + 0.05 * sin(float(i) * 1.7)
		var drift := fmod(t * 0.045 + float(i) * 0.0137, 1.0)
		var r := unit * (0.05 + 0.34 * drift) * (0.55 + 0.45 * reveal)
		var p := c + Vector2(cos(ang), sin(ang)) * r
		draw_circle(p, 1.3, Color(accent, (1.0 - drift) * 0.35))

	var title_px := int(clampf(unit * 0.062, 22.0, 44.0))
	var y := c.y + unit * 0.30
	var fade := clampf((_p - 0.18) / 0.5, 0.0, 1.0)
	_text_center(assistant_name, y, title_px, Color(GufengTheme.INK, fade), w)
	_text_center(subtitle, y + title_px * 0.95, int(maxf(12.0, title_px * 0.34)),
		Color(GufengTheme.INK_SOFT, 0.75 * fade), w, _micro_font())

# ================= ② ribbon：流动光带（dark / light 两种底） =================

## 风格二「光带」：五条正弦光带随就绪度收束成中央光缝；`dark=true` 是夜色底，`false` 是亮底版
func _draw_ribbon(w: float, h: float, dark: bool = true) -> void:
	# 暗底：深蓝灰到深紫灰；亮底：暖白到极淡的青（同一套光带，只换底与配色）
	if dark:
		var top := Color(0.055, 0.063, 0.086)
		var bot := Color(0.086, 0.075, 0.114)
		for i in range(48):
			var k := float(i) / 47.0
			draw_rect(Rect2(0, h * k, w, h / 47.0 + 1.0), top.lerp(bot, k), true)
	else:
		var top2 := Color(0.980, 0.978, 0.968)
		var bot2 := Color(0.925, 0.949, 0.960)
		for i in range(48):
			var k2 := float(i) / 47.0
			draw_rect(Rect2(0, h * k2, w, h / 47.0 + 1.0), top2.lerp(bot2, k2), true)

	var c := Vector2(w * 0.5, h * 0.42)
	var unit := minf(w, h)
	# 亮底要把彩度压深一点，否则在白纸上会「糊」
	var cool := Color(0.42, 0.72, 0.86) if dark else Color(0.176, 0.478, 0.639)
	var warm := Color(0.94, 0.72, 0.44) if dark else Color(0.827, 0.502, 0.157)
	var t := _t
	var settle := _ease(_p)          # 1 = 已收束成一道缝

	# 五条光带：正弦叠加；振幅随就绪度收束（从「飘」到「停」）
	for band in range(5):
		var amp := unit * (0.075 - 0.012 * float(band)) * (1.0 - 0.55 * settle)
		var speed := 0.22 + 0.07 * float(band)
		var phase := float(band) * 1.3
		var y0 := c.y + float(band - 2) * unit * 0.055
		var col := cool.lerp(warm, float(band) / 4.0)
		var pts := PackedVector2Array()
		var steps := 80
		for i in range(steps + 1):
			var u := float(i) / float(steps)
			var env := sin(PI * u)                 # 两端收细，不硬切边
			pts.append(Vector2(w * u, y0 + sin(u * 5.2 + t * speed + phase) * amp * env))
		var line_a := (0.16 + 0.07 * float(band % 2)) * (0.55 + 0.45 * (1.0 - settle))
		if not dark:
			line_a *= 1.35
		for i in range(pts.size() - 1):
			draw_line(pts[i], pts[i + 1], Color(col, line_a), 2.0, true)
		# 光带上的粒子：沿曲线滑动
		for i in range(14):
			var u2 := fmod(float(i) / 14.0 + t * 0.05 + float(band) * 0.11, 1.0)
			draw_circle(pts[clampi(int(u2 * float(steps)), 0, steps)], 1.2, Color(col, 0.70))

	# 中央光缝：收束完成后亮起，像一扇门被推开一条线
	var seam_w := unit * (0.06 + 0.26 * settle)
	draw_rect(Rect2(c.x - seam_w * 0.5, c.y - 1.0, seam_w, 2.0), Color(warm, 0.25 + 0.50 * settle), true)
	if settle > 0.35:
		var hh := unit * 0.18 * settle
		# 暗底用白光，亮底用暖色（白光在白纸上等于没有）
		var beam := Color(1, 1, 1, 0.26) if dark else Color(warm, 0.42)
		draw_rect(Rect2(c.x - 1.0, c.y - hh * 0.5, 2.0, hh), beam, true)

	var title_px := int(clampf(unit * 0.060, 22.0, 44.0))
	var y := c.y + unit * 0.30
	var fade := clampf((_p - 0.18) / 0.5, 0.0, 1.0)
	var cream := Color(0.953, 0.941, 0.918) if dark else GufengTheme.INK
	_text_center(assistant_name, y, title_px, Color(cream, fade), w)
	_text_center(subtitle, y + title_px * 0.95, int(maxf(12.0, title_px * 0.34)),
		Color(cream, (0.60 if dark else 0.62) * fade), w, _micro_font())

# ================= ③ crystal：晶格生长 =================

## 风格三「晶格」：48 条放射折线从中心生长，外圈近邻连成网，中央六棱柱缓慢自转
func _draw_crystal(w: float, h: float) -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.949, 0.960, 0.972), true)
	var c := Vector2(w * 0.5, h * 0.42)
	var unit := minf(w, h)
	var deep := Color(0.157, 0.294, 0.396)
	var ice := Color(0.318, 0.612, 0.741)
	var t := _t
	var grow := _ease(_p)

	# 背景：三条极淡的斜向光带，给纯色底一点纵深
	for i in range(3):
		var x0 := w * (0.18 + 0.28 * float(i)) + sin(t * 0.2 + float(i)) * w * 0.01
		draw_line(Vector2(x0, 0), Vector2(x0 + w * 0.22, h), Color(ice, 0.05), 1.0)

	# 晶格：48 条从中心放射的折线（每条折一下，像棱），长度由黄金比序列决定
	var nodes: Array[Vector2] = []
	for i in range(48):
		var a := float(i) * (TAU / 48.0) + 0.06 * sin(float(i) * 3.1)
		var len_i := unit * (0.09 + 0.21 * fmod(float(i) * 0.6180339887, 1.0)) * (0.35 + 0.65 * grow)
		var mid := c + Vector2(cos(a + 0.05), sin(a + 0.05)) * len_i * 0.55
		var p1 := c + Vector2(cos(a), sin(a)) * len_i
		draw_line(c, mid, Color(deep, 0.16), 1.0, true)
		draw_line(mid, p1, Color(deep, 0.22), 1.2, true)
		if fmod(float(i), 3.0) < 1.0:
			nodes.append(p1)
	# 外圈连网：只有彼此够近的节点才连线（近邻图，避免杂乱）
	for i in range(nodes.size()):
		var a := nodes[i]
		var b := nodes[(i + 1) % nodes.size()]
		if a.distance_to(b) < unit * 0.20:
			draw_line(a, b, Color(ice, 0.20), 1.0, true)
	for p in nodes:
		draw_circle(p, 1.7, Color(deep, 0.45))

	# 核心棱柱：一个缓慢自转的六边形 + 中心亮点
	var rot := t * 0.35
	var rad := unit * 0.035 * (0.7 + 0.3 * grow)
	var hex := PackedVector2Array()
	for i in range(6):
		var a := rot + TAU * float(i) / 6.0
		hex.append(c + Vector2(cos(a), sin(a)) * rad)
	hex.append(hex[0])
	for i in range(hex.size() - 1):
		draw_line(hex[i], hex[i + 1], Color(deep, 0.75), 1.6, true)
	draw_circle(c, rad * 0.35, Color(ice, 0.85))

	var title_px := int(clampf(unit * 0.058, 20.0, 42.0))
	var y := c.y + unit * 0.31
	var fade := clampf((_p - 0.18) / 0.5, 0.0, 1.0)
	_text_center(assistant_name, y, title_px, Color(deep, fade), w)
	_text_center(subtitle, y + title_px * 0.95, int(maxf(12.0, title_px * 0.34)),
		Color(deep, 0.55 * fade), w, _micro_font())

# ================= 底部：进度与提示 =================

## 页脚：品牌行与风格名（紧凑模式省略）、底部进度条；非紧凑时再给一行「按任意键跳过」
func _draw_footer(w: float, h: float) -> void:
	var dark := style == "ribbon"
	var fg := Color(0.953, 0.894, 0.816) if dark else GufengTheme.INK_SOFT
	var accent := Color(0.851, 0.643, 0.255) if dark else GufengTheme.ACCENT

	# 顶部品牌行：与选择页同一条编辑式 overline，让「启动 → 选择 → 桌宠」像同一本册子。
	if not compact:
		var brand := "COMPASSISTANTGO  ·  START  /  01"
		draw_string(_micro_font(), Vector2(28.0, 34.0), brand, HORIZONTAL_ALIGNMENT_LEFT,
			-1, 11, Color(fg, 0.55))
		var tag := str(style).to_upper()
		var tw2 := _micro_font().get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		draw_string(_micro_font(), Vector2(w - 28.0 - tw2, 34.0), tag,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(accent, 0.65))

	var bar_w := w * (0.30 if not compact else 0.56)
	var bar_h := 2.0
	var x := (w - bar_w) * 0.5
	var y := h - (56.0 if not compact else 34.0)
	draw_rect(Rect2(x, y, bar_w, bar_h), Color(fg, 0.16), true)
	draw_rect(Rect2(x, y, bar_w * clampf(_p, 0.03, 1.0), bar_h), Color(accent, 0.9), true)

	if compact:
		return
	var hint := "按任意键跳过"
	var px := 12
	var tw := _micro_font().get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	draw_string(_micro_font(), Vector2((w - tw) * 0.5, y + 22.0), hint,
		HORIZONTAL_ALIGNMENT_LEFT, -1, px, Color(fg, 0.55))

class_name UITheme
extends RefCounted
## HeartOfMariana 统一视觉系统「Abyssal Survey Console」。
## 深海测量仪器台：近黑底、细发丝线、分段读数、冰蓝科考／琥珀海盗。
## 所有 UI 脚本从这里取色、取字体、取 StyleBox，避免各窗口各写一套。

# ---------- 色板（纸感版：只换配色，保留原项目结构） ----------
const ABYSS := Color(0.976, 0.965, 0.937)      # 页面纸色
const HULL := Color(0.945, 0.929, 0.894)       # 纸面深一档
const PANEL := Color(1, 1, 1, 0.62)            # 标准面板
const PANEL_HI := Color(1, 1, 1, 0.86)         # 浮起面板
const HAIR := Color(0.18, 0.20, 0.20, 0.16)    # 发丝线
const HAIR_HI := Color(0.18, 0.20, 0.20, 0.34) # 强调发丝线
const INK := Color(0.13, 0.15, 0.15)           # 主文字
const MUTED := Color(0.36, 0.40, 0.39)         # 次文字
const FAINT := Color(0.55, 0.58, 0.56)         # 弱文字
const CYAN := Color(0.12, 0.42, 0.39)          # UI 主强调（墨青）
const CYAN_DEEP := Color(0.08, 0.30, 0.28)
const SCI := Color(0.20, 0.45, 0.65)           # 科考队
const PIRATE := Color(0.72, 0.42, 0.18)        # 海盗团
const AMBER := Color(0.68, 0.44, 0.16)         # 任务／警告
const CORAL := Color(0.72, 0.25, 0.20)         # 危险／水雷
const WHITE := Color(1, 1, 1)

# ---------- 字体 ----------
static var _body: Font = null
static var _display: Font = null
static var _mono: Font = null
static var _serif: Font = null
static var _theme: Theme = null


static func _sys(names: Array, weight: int = 400) -> SystemFont:
	var f := SystemFont.new()
	f.font_names = PackedStringArray(names)
	f.font_weight = weight
	f.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	return f


static func body_font() -> Font:
	if _body == null:
		_body = _sys(["Microsoft YaHei UI", "Microsoft YaHei", "Noto Sans CJK SC", "SimHei"])
	return _body


static func display_font() -> Font:
	if _display == null:
		_display = _sys(["Source Han Sans SC", "Noto Sans CJK SC", "Microsoft YaHei UI", "Microsoft YaHei"], 700)
	return _display


static func serif_font() -> Font:
	if _serif == null:
		_serif = _sys(["Source Han Serif SC", "Noto Serif CJK SC", "STZhongsong", "SimSun", "Microsoft YaHei UI"], 600)
	return _serif


static func mono_font() -> Font:
	if _mono == null:
		_mono = _sys(["Cascadia Mono", "Consolas", "Courier New"], 400)
	return _mono


# ---------- StyleBox ----------
static func panel_style(bg: Color = PANEL, border: Color = HAIR, border_w: int = 1,
		accent_left: Color = Color(0, 0, 0, 0), accent_w: int = 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	if accent_w > 0:
		sb.border_width_left = accent_w
		sb.border_color = accent_left
	sb.set_corner_radius_all(2)
	sb.content_margin_left = 10.0
	sb.content_margin_right = 10.0
	sb.content_margin_top = 6.0
	sb.content_margin_bottom = 6.0
	return sb


static func button_box(bg: Color, border: Color, bw: int = 1) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(bw)
	sb.set_corner_radius_all(2)
	sb.content_margin_left = 9.0
	sb.content_margin_right = 9.0
	sb.content_margin_top = 4.0
	sb.content_margin_bottom = 4.0
	return sb


static func style_button(b: Button, variant: String = "ghost") -> void:
	var normal_bg := PANEL
	var normal_border := HAIR
	var normal_text := INK
	var hover_bg := PANEL_HI
	var hover_border := CYAN_DEEP
	var hover_text := INK
	var pressed_bg := Color(0.84, 0.91, 0.88)
	var pressed_border := CYAN
	var pressed_text := INK
	if variant == "primary":
		normal_bg = CYAN
		normal_border = CYAN
		normal_text = ABYSS
		hover_bg = Color(0.18, 0.52, 0.48)
		hover_border = Color(0.28, 0.62, 0.57)
		hover_text = ABYSS
		pressed_bg = CYAN_DEEP
		pressed_border = CYAN
		pressed_text = ABYSS
	elif variant == "amber":
		normal_bg = Color(0.96, 0.70, 0.36, 0.10)
		normal_border = PIRATE
		normal_text = PIRATE
		hover_bg = Color(0.96, 0.70, 0.36, 0.20)
		hover_border = Color("ffd89a")
		hover_text = Color("ffe6bd")
		pressed_bg = Color(0.96, 0.70, 0.36, 0.28)
		pressed_border = PIRATE
		pressed_text = Color("fff1d6")
	elif variant == "danger":
		normal_bg = Color(1.0, 0.44, 0.39, 0.08)
		normal_border = Color(1.0, 0.44, 0.39, 0.55)
		normal_text = CORAL
		hover_bg = Color(1.0, 0.44, 0.39, 0.16)
		hover_border = CORAL
		hover_text = Color("ffc1ba")
		pressed_bg = Color(1.0, 0.44, 0.39, 0.24)
		pressed_border = CORAL
		pressed_text = WHITE
	b.add_theme_stylebox_override("normal", button_box(normal_bg, normal_border))
	b.add_theme_stylebox_override("hover", button_box(hover_bg, hover_border))
	b.add_theme_stylebox_override("pressed", button_box(pressed_bg, pressed_border))
	b.add_theme_stylebox_override("focus", button_box(Color(0, 0, 0, 0), CYAN, 1))
	b.add_theme_stylebox_override("disabled", button_box(Color(0.88, 0.88, 0.86, 0.55), Color(0.18, 0.20, 0.20, 0.12)))
	b.add_theme_color_override("font_color", normal_text)
	b.add_theme_color_override("font_hover_color", hover_text)
	b.add_theme_color_override("font_pressed_color", pressed_text)
	b.add_theme_color_override("font_focus_color", normal_text)
	b.add_theme_color_override("font_disabled_color", FAINT)
	b.add_theme_font_override("font", body_font())
	b.add_theme_font_size_override("font_size", 13)
	b.add_theme_constant_override("outline_size", 0)
	b.tooltip_text = b.tooltip_text


static func style_option(o: OptionButton) -> void:
	o.add_theme_stylebox_override("normal", button_box(PANEL, HAIR))
	o.add_theme_stylebox_override("hover", button_box(PANEL_HI, CYAN_DEEP))
	o.add_theme_stylebox_override("pressed", button_box(PANEL_HI, CYAN))
	o.add_theme_stylebox_override("focus", button_box(Color(0, 0, 0, 0), CYAN))
	o.add_theme_color_override("font_color", INK)
	o.add_theme_color_override("font_hover_color", INK)
	o.add_theme_color_override("font_pressed_color", INK)
	o.add_theme_font_override("font", body_font())
	o.add_theme_font_size_override("font_size", 13)
	var pop := o.get_popup()
	pop.theme = popup_theme()
	pop.add_theme_font_override("font", body_font())


static func popup_theme() -> Theme:
	var th := Theme.new()
	th.default_font = body_font()
	th.set_stylebox("panel", "PopupMenu", panel_style(PANEL, HAIR_HI))
	th.set_stylebox("hover", "PopupMenu", panel_style(PANEL_HI, CYAN_DEEP, 0))
	th.set_stylebox("separator", "PopupMenu", button_box(Color(0, 0, 0, 0), HAIR, 0))
	th.set_color("font_color", "PopupMenu", INK)
	th.set_color("font_hover_color", "PopupMenu", CYAN)
	th.set_color("font_separator_color", "PopupMenu", FAINT)
	th.set_font_size("font_size", "PopupMenu", 13)
	th.set_font("font", "PopupMenu", body_font())
	return th


# ---------- 根主题 ----------
static func build_theme() -> Theme:
	if _theme != null:
		return _theme
	var th := Theme.new()
	th.default_font = body_font()
	th.default_font_size = 13
	th.set_color("font_color", "Label", INK)
	th.set_font("font", "Label", body_font())
	th.set_font_size("font_size", "Label", 13)
	th.set_color("default_color", "RichTextLabel", INK)
	th.set_font("normal_font", "RichTextLabel", body_font())
	th.set_font_size("normal_font_size", "RichTextLabel", 13)
	th.set_stylebox("panel", "PanelContainer", panel_style(PANEL, HAIR))
	th.set_stylebox("panel", "TooltipPanel", panel_style(Color(1, 1, 1, 0.96), HAIR_HI))
	th.set_color("font_color", "TooltipLabel", INK)
	th.set_font_size("font_size", "TooltipLabel", 12)
	th.set_color("font_color", "Button", INK)
	th.set_color("font_hover_color", "Button", INK)
	th.set_color("font_disabled_color", "Button", FAINT)
	th.set_stylebox("normal", "Button", button_box(PANEL, HAIR))
	th.set_stylebox("hover", "Button", button_box(PANEL_HI, CYAN_DEEP))
	th.set_stylebox("pressed", "Button", button_box(Color(0.84, 0.91, 0.88), CYAN))
	th.set_stylebox("disabled", "Button", button_box(Color(0.88, 0.88, 0.86, 0.55), Color(0.18, 0.20, 0.20, 0.12)))
	th.set_font("font", "Button", body_font())
	th.set_font_size("font_size", "Button", 13)
	th.set_stylebox("normal", "OptionButton", button_box(PANEL, HAIR))
	th.set_stylebox("hover", "OptionButton", button_box(PANEL_HI, CYAN_DEEP))
	th.set_stylebox("pressed", "OptionButton", button_box(PANEL_HI, CYAN))
	th.set_color("font_color", "OptionButton", INK)
	th.set_font("font", "OptionButton", body_font())
	th.set_font_size("font_size", "OptionButton", 13)
	# 滚动条：近黑轨道＋青色抓握块，避免黑匣窗口出现系统默认灰色滚动条。
	var scroll_track := StyleBoxFlat.new()
	scroll_track.bg_color = Color(0.94, 0.93, 0.90)
	var grab := StyleBoxFlat.new()
	grab.bg_color = Color(CYAN_DEEP, 0.65)
	var grab_hi := StyleBoxFlat.new()
	grab_hi.bg_color = CYAN
	var grab_down := StyleBoxFlat.new()
	grab_down.bg_color = Color("8ff3e3")
	for bar in ["VScrollBar", "HScrollBar"]:
		th.set_stylebox("scroll", bar, scroll_track)
		th.set_stylebox("scroll_focus", bar, scroll_track)
		th.set_stylebox("grabber", bar, grab)
		th.set_stylebox("grabber_highlight", bar, grab_hi)
		th.set_stylebox("grabber_pressed", bar, grab_down)
	_theme = th
	return th


static func apply(root: Node) -> void:
	ThemeDB.fallback_font = body_font()
	if root is Control:
		(root as Control).theme = build_theme()
	elif root is Window:
		(root as Window).theme = build_theme()


# ---------- 小工具 ----------
static func hline(color: Color = HAIR, h: float = 1.0) -> ColorRect:
	var r := ColorRect.new()
	r.color = color
	r.custom_minimum_size = Vector2(0, h)
	r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


static func vline(color: Color = HAIR, w: float = 1.0, h: float = 0.0) -> ColorRect:
	var r := ColorRect.new()
	r.color = color
	r.custom_minimum_size = Vector2(w, h)
	r.size_flags_vertical = Control.SIZE_EXPAND_FILL
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


static func kicker(text: String, color: Color = MUTED, size: int = 10) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", mono_font())
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


static func label(text: String, color: Color = INK, size: int = 13, display: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", display_font() if display else body_font())
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


## 分段读数：n 个格，filled 个亮起（用于氧／AP）。
static func pips(n: int, filled: int, color: Color = CYAN) -> String:
	var s := ""
	for i in range(n):
		if i > 0:
			s += " "
		s += "●" if i < filled else "○"
	return s

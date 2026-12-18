## 【跨文件】上游：—
## 　　　　　下游：—
class_name GufengTheme
extends RefCounted
## 明亮纸感主题（v5.0.0 · 晨光编辑部）。
##
## 设计原则（不是随手调色）：
##   ① 60-30-10：大面积高明度纸色 → 中等明度雾面 → 少量高饱和强调色；
##   ② 对比优先：正文 / 强调字的对比度用 `contrast_ratio()` 门卫，不靠肉眼猜；
##   ③ 层级靠明度、字重与 1px 细线，不靠重阴影和深色块；
##   ④ 每套预设共享同一组语义 token（paper / panel / header / ink / accent），
##      工厂函数只读 token，别在 UI 里另写死颜色；
##   ⑤ 深色主题也抬高中灰面，避免「黑块 + 荧光字」的廉价感。
##
## 布局、尺寸、控件位置保持不变；本文件只负责颜色、字体、圆角、阴影与主题装配。

## —— 预设 ——
static var PALETTES := {
	# 暖杏：米白纸 + 陶土橙 + 橄榄绿。最接近「午后阳光下的稿纸」。
	"warm": {
		"paper": Color(0.988, 0.969, 0.937),        # #FCF7EF
		"paper_warm": Color(1.000, 0.996, 0.984),   # #FFFDF9
		"paper_tone": Color(0.957, 0.925, 0.878),
		"ink": Color(0.106, 0.086, 0.071),          # #1B1612
		"ink_soft": Color(0.408, 0.353, 0.302),
		"accent": Color(0.690, 0.333, 0.204),       # #B05534 陶土橙（小字对比 4.7:1）
		"danger": Color(0.680, 0.270, 0.220),
		"warn": Color(0.420, 0.482, 0.251),         # #6B7B40 橄榄绿
		"deep": Color(0.220, 0.157, 0.118),
		"on_accent": Color(0.996, 0.980, 0.957),
		"panel": Color(0.996, 0.984, 0.961, 0.95),
		"panel_soft": Color(0.961, 0.929, 0.882, 0.96),
		"panel_dark": Color(0.984, 0.960, 0.925, 0.98),
		"border": Color(0.831, 0.776, 0.694, 0.80),
		"bubble_user": Color(0.957, 0.898, 0.831, 0.95),
		"hover": Color(0.976, 0.945, 0.902, 0.98),
		"world": Color(0.898, 0.851, 0.776),        # 3D 背景：暖雾纸（比纸面深一档）
		"ambient": Color(1.000, 0.940, 0.850),
		"energy": 0.94,
		"label": Color(0.980, 0.950, 0.890),
		"label_outline": Color(0.080, 0.060, 0.050, 0.90),
		"shadow": 0.12,
		"serif": false,
		"header_bg": Color(0.957, 0.918, 0.859),
		"header_fg": Color(0.220, 0.157, 0.118),
		"header_muted": Color(0.443, 0.369, 0.306),
	},
	# 宣纸：青瓷米白 + 深松绿 + 赭石。衬线标题，像一本旧书。
	"classic": {
		"paper": Color(0.973, 0.965, 0.925),        # #F8F6EC
		"paper_warm": Color(1.000, 0.996, 0.976),
		"paper_tone": Color(0.925, 0.925, 0.867),
		"ink": Color(0.118, 0.137, 0.098),          # #1E2319
		"ink_soft": Color(0.369, 0.408, 0.325),
		"accent": Color(0.271, 0.435, 0.227),       # #456F3A 深松绿
		"danger": Color(0.690, 0.282, 0.231),
		"warn": Color(0.600, 0.467, 0.173),
		"deep": Color(0.180, 0.227, 0.157),
		"on_accent": Color(0.976, 0.992, 0.953),
		"panel": Color(0.992, 0.988, 0.957, 0.95),
		"panel_soft": Color(0.937, 0.937, 0.878, 0.96),
		"panel_dark": Color(0.976, 0.969, 0.925, 0.98),
		"border": Color(0.812, 0.831, 0.761, 0.82),
		"bubble_user": Color(0.914, 0.914, 0.839, 0.95),
		"hover": Color(0.957, 0.957, 0.898, 0.98),
		"world": Color(0.867, 0.882, 0.808),
		"ambient": Color(0.960, 0.940, 0.840),
		"energy": 0.94,
		"label": Color(0.970, 0.960, 0.900),
		"label_outline": Color(0.060, 0.080, 0.040, 0.90),
		"shadow": 0.12,
		"serif": true,
		"header_bg": Color(0.925, 0.933, 0.855),
		"header_fg": Color(0.180, 0.227, 0.157),
		"header_muted": Color(0.376, 0.416, 0.333),
	},
	# 瓷白：主界面以纯白面板为主，冷灰蓝只做分隔与氛围。默认主题，最通用。
	"mist": {
		"paper": Color(0.973, 0.984, 0.992),        # #F8FBFD 冷白纸
		"paper_warm": Color(1.000, 1.000, 1.000),   # #FFFFFF 主面板
		"paper_tone": Color(0.918, 0.941, 0.961),
		"ink": Color(0.078, 0.125, 0.165),          # #14202A
		"ink_soft": Color(0.353, 0.420, 0.471),
		"accent": Color(0.145, 0.424, 0.596),       # #256C98 深天蓝
		"danger": Color(0.670, 0.300, 0.220),
		"warn": Color(0.373, 0.486, 0.286),
		"deep": Color(0.090, 0.188, 0.247),
		"on_accent": Color(0.976, 0.992, 1.000),
		"panel": Color(1.000, 1.000, 1.000, 0.985),
		"panel_soft": Color(0.929, 0.949, 0.965, 0.97),
		"panel_dark": Color(0.973, 0.980, 0.988, 0.98),
		"border": Color(0.812, 0.851, 0.886, 0.85),
		"bubble_user": Color(0.914, 0.945, 0.965, 0.95),
		"hover": Color(0.957, 0.973, 0.984, 0.98),
		"world": Color(0.863, 0.906, 0.937),        # 3D 背景：冷白雾
		"ambient": Color(0.950, 0.976, 1.000),
		"energy": 0.96,
		"label": Color(0.957, 0.980, 0.992),
		"label_outline": Color(0.040, 0.080, 0.120, 0.90),
		"shadow": 0.10,
		"serif": false,
		"header_bg": Color(0.945, 0.961, 0.973),
		"header_fg": Color(0.090, 0.188, 0.247),
		"header_muted": Color(0.353, 0.420, 0.471),
	},
	# 夜航：抬高中灰面的深色主题；强调色用亮杏橙，避免荧光感。
	"dark": {
		"paper": Color(0.102, 0.118, 0.137),        # #1A1F24
		"paper_warm": Color(0.957, 0.941, 0.898),
		"paper_tone": Color(0.141, 0.169, 0.192),
		"ink": Color(0.933, 0.949, 0.965),          # #EEF2F6
		"ink_soft": Color(0.647, 0.694, 0.737),
		"accent": Color(0.949, 0.643, 0.435),       # #F2A36F 亮杏橙
		"danger": Color(0.941, 0.498, 0.525),
		"warn": Color(0.725, 0.800, 0.494),
		"deep": Color(0.075, 0.102, 0.125),
		"on_accent": Color(0.102, 0.133, 0.157),
		"panel": Color(0.125, 0.149, 0.173, 0.95),
		"panel_soft": Color(0.169, 0.192, 0.220, 0.96),
		"panel_dark": Color(0.090, 0.110, 0.129, 0.98),
		"border": Color(0.259, 0.298, 0.337, 0.85),
		"bubble_user": Color(0.176, 0.225, 0.259, 0.95),
		"hover": Color(0.173, 0.200, 0.231, 0.98),
		"world": Color(0.055, 0.075, 0.094),
		"ambient": Color(0.850, 0.740, 0.620),
		"energy": 0.80,
		"label": Color(0.949, 0.933, 0.890),
		"label_outline": Color(0.000, 0.000, 0.000, 0.90),
		"shadow": 0.30,
		"serif": false,
		"header_bg": Color(0.141, 0.169, 0.196),
		"header_fg": Color(0.933, 0.949, 0.965),
		"header_muted": Color(0.655, 0.702, 0.745),
	},
	# 酒红：明亮香槟粉纸 + 酒红字 + 暗金次强调。保留 Bordeaux 的身份，不再整屏发黑。
	"bordeaux": {
		"paper": Color(0.984, 0.949, 0.941),        # #FBF2F0
		"paper_warm": Color(1.000, 0.988, 0.980),
		"paper_tone": Color(0.949, 0.890, 0.878),
		"ink": Color(0.165, 0.078, 0.106),          # #2A141B
		"ink_soft": Color(0.424, 0.318, 0.345),
		"accent": Color(0.557, 0.184, 0.271),       # #8E2F45 酒红
		"danger": Color(0.670, 0.270, 0.230),
		"warn": Color(0.604, 0.424, 0.165),         # #9A6C2A 暗金
		"deep": Color(0.290, 0.082, 0.133),
		"on_accent": Color(1.000, 0.973, 0.949),
		"panel": Color(0.996, 0.976, 0.973, 0.95),
		"panel_soft": Color(0.965, 0.906, 0.902, 0.96),
		"panel_dark": Color(0.988, 0.949, 0.945, 0.98),
		"border": Color(0.863, 0.753, 0.761, 0.82),
		"bubble_user": Color(0.965, 0.875, 0.886, 0.95),
		"hover": Color(0.980, 0.922, 0.929, 0.98),
		"world": Color(0.906, 0.827, 0.835),        # 3D 背景：香槟粉灰
		"ambient": Color(1.000, 0.900, 0.840),
		"energy": 0.94,
		"label": Color(0.984, 0.949, 0.929),
		"label_outline": Color(0.100, 0.030, 0.050, 0.90),
		"shadow": 0.13,
		"serif": true,
		"header_bg": Color(0.965, 0.898, 0.890),
		"header_fg": Color(0.290, 0.082, 0.133),
		"header_muted": Color(0.478, 0.290, 0.322),
	},
	# 素白雨青（v5.0.9，Snowink）：素白纸 + 墨字 + 雨青强调；serif 保留水墨感，
	# 但不用纯黑，避免屏幕上的硬边。所有浅色 token 都按 4.5:1 对比度校验。
	"snowink_rain": {
		"paper": Color(0.957, 0.953, 0.937),        # #F4F3EF 素白纸
		"paper_warm": Color(0.980, 0.976, 0.965),   # #FAF9F6 主面板
		"paper_tone": Color(0.910, 0.902, 0.871),
		"ink": Color(0.169, 0.169, 0.165),          # #2B2B2A
		"ink_soft": Color(0.353, 0.373, 0.361),
		"accent": Color(0.298, 0.416, 0.400),       # #4C6A66 雨青
		"danger": Color(0.600, 0.270, 0.210),
		"warn": Color(0.478, 0.416, 0.227),
		"deep": Color(0.133, 0.231, 0.224),
		"on_accent": Color(0.969, 0.984, 0.976),
		"panel": Color(0.988, 0.984, 0.973, 0.97),
		"panel_soft": Color(0.925, 0.918, 0.890, 0.97),
		"panel_dark": Color(0.965, 0.961, 0.945, 0.98),
		"border": Color(0.788, 0.812, 0.788, 0.85),
		"bubble_user": Color(0.894, 0.922, 0.910, 0.95),
		"hover": Color(0.949, 0.957, 0.945, 0.98),
		"world": Color(0.867, 0.890, 0.882),        # 3D 背景：雨青灰白
		"ambient": Color(0.949, 0.969, 0.961),
		"energy": 0.95,
		"label": Color(0.957, 0.953, 0.937),
		"label_outline": Color(0.078, 0.125, 0.118, 0.90),
		"shadow": 0.11,
		"serif": true,
		"header_bg": Color(0.914, 0.929, 0.910),
		"header_fg": Color(0.133, 0.231, 0.224),
		"header_muted": Color(0.298, 0.353, 0.333),
	},
}

static var THEME_ID := "mist"
static var FONT_SERIF := false
static var PAPER := Color(0.973, 0.984, 0.992)
static var PAPER_WARM := Color(1.000, 1.000, 1.000)
static var PAPER_TONE := Color(0.918, 0.941, 0.961)
static var INK := Color(0.078, 0.125, 0.165)
static var INK_SOFT := Color(0.353, 0.420, 0.471)
static var CINNABAR := Color(0.670, 0.300, 0.220)
static var DAI := Color(0.145, 0.424, 0.596)
static var DEEP := Color(0.090, 0.188, 0.247)
static var OCHRE := Color(0.373, 0.486, 0.286)
static var ACCENT := DAI
static var ON_ACCENT := Color(0.976, 0.992, 1.000)
static var PANEL_BG := Color(1.000, 1.000, 1.000, 0.985)
static var PANEL_SOFT := Color(0.929, 0.949, 0.965, 0.97)
static var PANEL_DARK := Color(0.973, 0.980, 0.988, 0.98)
static var BORDER := Color(0.812, 0.851, 0.886, 0.85)
static var BORDER_SOFT := Color(0.812, 0.851, 0.886, 0.45)
static var BUBBLE_USER_BG := Color(0.914, 0.945, 0.965, 0.95)
static var HOVER_BG := Color(0.957, 0.973, 0.984, 0.98)
static var WORLD_BG := Color(0.863, 0.906, 0.937)
static var AMBIENT_COLOR := Color(0.950, 0.976, 1.000)
static var AMBIENT_ENERGY := 0.96
static var LABEL_FG := Color(0.957, 0.980, 0.992)
static var LABEL_OUTLINE := Color(0.040, 0.080, 0.120, 0.90)
static var TIP_FG := ACCENT
static var SHADOW_ALPHA := 0.10
static var HEADER_BG := Color(0.945, 0.961, 0.973)
static var HEADER_FG := Color(0.090, 0.188, 0.247)
static var HEADER_MUTED := Color(0.353, 0.420, 0.471)

## —— 设计 token：所有面板 / 控件从这里取间距与圆角，别在各处另写一套。——
const RADIUS_SM := 10
const RADIUS_MD := 14
const RADIUS_LG := 20
const GAP_XS := 4
const GAP_SM := 8
const GAP_MD := 12
const GAP_LG := 18

## 字体缓存：`display_font()` 被几十处调用，SystemFont 不必每次重建；换主题时失效。
static var _font_cache: Font = null
static var _display_cache: Font = null
static var _emoji_cache: SystemFont = null

## 应用主题预设：按 id 写入全部语义 token；未知 id 回落 mist，并清空字体缓存。
static func apply_preset(id: String) -> void:
	var key := id.strip_edges().to_lower()
	if not PALETTES.has(key):
		key = "mist"
	THEME_ID = key
	var p: Dictionary = PALETTES[key]
	PAPER = p["paper"]
	PAPER_WARM = p["paper_warm"]
	PAPER_TONE = p["paper_tone"]
	INK = p["ink"]
	INK_SOFT = p["ink_soft"]
	CINNABAR = p["danger"]
	DAI = p["accent"]
	DEEP = p["deep"]
	OCHRE = p["warn"]
	ACCENT = p["accent"]
	ON_ACCENT = p["on_accent"]
	PANEL_BG = p["panel"]
	PANEL_SOFT = p["panel_soft"]
	PANEL_DARK = p["panel_dark"]
	BORDER = p["border"]
	BORDER_SOFT = Color(p["border"], 0.45)
	BUBBLE_USER_BG = p["bubble_user"]
	HOVER_BG = p["hover"]
	WORLD_BG = p["world"]
	AMBIENT_COLOR = p["ambient"]
	AMBIENT_ENERGY = float(p["energy"])
	LABEL_FG = p["label"]
	LABEL_OUTLINE = p["label_outline"]
	TIP_FG = p["accent"]
	SHADOW_ALPHA = float(p["shadow"])
	FONT_SERIF = bool(p["serif"])
	HEADER_BG = p["header_bg"]
	HEADER_FG = p["header_fg"]
	HEADER_MUTED = p["header_muted"]
	_font_cache = null
	_display_cache = null

## 设置面板的主题下拉项：返回全部预设的 {id, label}，数组顺序即展示顺序。
static func theme_options() -> Array:
	return [
		{"id": "warm", "label": "暖杏 · 陶土橙"},
		{"id": "classic", "label": "宣纸 · 松绿"},
		{"id": "mist", "label": "瓷白 · 天蓝"},
		{"id": "dark", "label": "夜航 · 杏橙"},
		{"id": "bordeaux", "label": "香槟 · 酒红金（Bordeaux）"},
		{"id": "snowink_rain", "label": "素白 · 雨青（Snowink）"},
	]

# ================= 对比度（设计门卫） =================

## sRGB 分量线性化（WCAG 亮度计算用）：输入 0..1，越界先夹紧再转线性。
static func _srgb_channel(c: float) -> float:
	var v := clampf(c, 0.0, 1.0)
	return v / 12.92 if v <= 0.04045 else pow((v + 0.055) / 1.055, 2.4)

## WCAG 相对亮度（sRGB 线性化）。只取 RGB，忽略 alpha（调用方传实色）。
static func relative_luminance(c: Color) -> float:
	return 0.2126 * _srgb_channel(c.r) + 0.7152 * _srgb_channel(c.g) + 0.0722 * _srgb_channel(c.b)

## WCAG 对比度：1.0（无对比）〜 21.0（黑白）。正文目标 ≥ 4.5，大字 / 强调按钮 ≥ 3.0。
static func contrast_ratio(fg: Color, bg: Color) -> float:
	var a := relative_luminance(fg)
	var b := relative_luminance(bg)
	return (maxf(a, b) + 0.05) / (minf(a, b) + 0.05)

# ================= 字体 =================

## 取（并缓存）emoji 回退字体：Segoe UI Emoji → Segoe UI Symbol → Noto Color Emoji。
static func _emoji_font() -> SystemFont:
	if _emoji_cache != null:
		return _emoji_cache
	var emoji := SystemFont.new()
	emoji.font_names = PackedStringArray(["Segoe UI Emoji", "Segoe UI Symbol", "Noto Color Emoji"])
	_emoji_cache = emoji
	return emoji

## 正文 / 控件字体：按 FONT_SERIF 选衬线或黑体，挂 emoji 回退；结果缓存在 _font_cache。
static func font() -> Font:
	if _font_cache != null:
		return _font_cache
	var f := SystemFont.new()
	if FONT_SERIF:
		# 品牌规范：Lora 作正文衬线；中文回落到楷体 / 宋体。
		f.font_names = PackedStringArray(["Lora", "KaiTi", "STKaiti", "华文楷体", "Kaiti SC",
			"SimSun", "宋体", "Noto Serif CJK SC", "Georgia", "serif"])
	else:
		f.font_names = PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei", "PingFang SC",
			"Noto Sans CJK SC", "Segoe UI", "sans-serif"])
	f.fallbacks = [_emoji_font()]
	_font_cache = f
	return f

## 标题 / 大字号用 display 字体：Poppins（无衬线）或 Lora（衬线），中文自动回落。
static func display_font() -> Font:
	if _display_cache != null:
		return _display_cache
	var f := SystemFont.new()
	if FONT_SERIF:
		f.font_names = PackedStringArray(["Lora", "KaiTi", "STKaiti", "华文楷体", "SimSun",
			"Noto Serif CJK SC", "Georgia", "serif"])
	else:
		f.font_names = PackedStringArray(["Poppins", "Microsoft YaHei UI", "Microsoft YaHei",
			"PingFang SC", "Noto Sans CJK SC", "Segoe UI", "sans-serif"])
	f.fallbacks = [font(), _emoji_font()]
	_display_cache = f
	return f

## 标题级排版：大字号 + display 字体；调用方只负责文本与颜色。
static func style_display(label: Label, size: int) -> void:
	label.add_theme_font_override("font", display_font())
	label.add_theme_font_size_override("font_size", size)

## 小标签 / 编号：小字号、宽字距感由留白与短文本承担。
static func style_micro(label: Label) -> void:
	label.add_theme_font_size_override("font_size", 10)
	label.add_theme_color_override("font_color", Color(INK_SOFT, 0.92))

## 圆形头像遮罩：桌宠 / 聊天标题 / 助手选择页共用，避免各自复制一份 shader。
static var _circle_shader_cache: Shader = null
## 圆形头像遮罩 shader：透明处补圆底、外缘画一圈描边；首次调用后缓存复用。
static func circle_mask_shader() -> Shader:
	if _circle_shader_cache != null:
		return _circle_shader_cache
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
uniform vec4 bg_color : source_color = vec4(1.0, 1.0, 1.0, 0.96);
uniform vec4 ring_color : source_color = vec4(0.18, 0.42, 0.38, 0.85);
uniform float ring_width = 0.027;

void fragment() {
    vec2 d = UV - vec2(0.5);
    float r = length(d);
    if (r > 0.5) {
        discard;
    }
    vec4 tex = texture(TEXTURE, UV);
    // 透明处补圆底，角色边缘的半透明像素仍与原图混合。
    vec4 col = mix(bg_color, tex, tex.a);
    if (r > 0.5 - ring_width) {
        col = ring_color;
    }
    COLOR = col;
}
"""
	_circle_shader_cache = sh
	return sh

# ================= 面 =================

## 纸面卡片基座：底色 + 1px 描边 + 圆角 + 内边距；shadow 为真时再加一层柔和投影。
static func _panel_box(bg: Color, border: Color, radius: int, pad: int, shadow := true) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad + 4
	sb.content_margin_right = pad + 4
	sb.content_margin_top = pad + 2
	sb.content_margin_bottom = pad + 3
	if shadow and SHADOW_ALPHA > 0.0:
		# 明亮主题用更散、更浅的投影：有纸的厚度，但不像旧版黑框。
		sb.shadow_color = Color(0.10, 0.08, 0.06, SHADOW_ALPHA * 0.72)
		sb.shadow_size = 20
		sb.shadow_offset = Vector2(0, 8)
	return sb

## 常规纸面面板：大圆角 + 默认 12px 内边距，主界面 / 侧栏 / 菜单通用。
static func panel(pad := 12) -> StyleBoxFlat:
	return _panel_box(PANEL_BG, BORDER, RADIUS_LG, pad)

## 紧凑窗口（桌宠 240px 体系）用：不跟主界面的大留白，保住关闭 / 输入按钮在视口内。
static func compact_panel(pad := 8, radius := RADIUS_MD) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = PANEL_BG
	sb.border_color = BORDER
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad
	sb.content_margin_right = pad
	sb.content_margin_top = pad
	sb.content_margin_bottom = pad
	sb.shadow_color = Color(0.10, 0.08, 0.06, SHADOW_ALPHA * 0.45)
	sb.shadow_size = 10
	sb.shadow_offset = Vector2(0, 4)
	return sb

## 封面 / 棋谱库的大卡片：近白纸面 + 左侧 5px 品牌书脊，不用深色遮罩盒。
static func veil_card(alpha := 0.97, pad := 30) -> StyleBoxFlat:
	"""封面 / 棋谱库的大卡片：近白纸面 + 左侧品牌书脊，不用深色遮罩盒。"""
	var bg := Color(PANEL_BG.r, PANEL_BG.g, PANEL_BG.b, alpha)
	var sb := _panel_box(bg, Color(ACCENT, 0.26), 24, pad)
	sb.border_width_left = 5
	sb.border_color = Color(ACCENT, 0.62)
	return sb

## 标题条：明亮雾面 + 左侧 4px 品牌书脊；文字颜色由调用方取 HEADER_FG / HEADER_MUTED。
static func header() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = HEADER_BG
	sb.border_color = Color(ACCENT, 0.48)
	sb.border_width_left = 4
	sb.border_width_bottom = 1
	sb.set_corner_radius_all(RADIUS_MD)
	sb.content_margin_left = 16
	sb.content_margin_right = 14
	sb.content_margin_top = 11
	sb.content_margin_bottom = 11
	return sb

## 轻纸签：同 _panel_box 但不带投影，用于次级信息块。
static func slip(bg := PANEL_SOFT, pad := 12) -> StyleBoxFlat:
	return _panel_box(bg, BORDER_SOFT, RADIUS_MD, pad, false)

# ================= 手账 / 航次日志（v6.0.0） =================
# 日程面板的语汇：纸签、印章、账本横线。颜色仍然只从现有 token 取，
# 不给这套面板另起一套色板。

## 手账纸签：小圆角、无投影、更薄的内边距，用于日期贴纸 / 课程块 / 页眉。
static func paper_slip(bg := PANEL_SOFT, pad := 5) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = BORDER_SOFT
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(3)
	sb.content_margin_left = pad + 1
	sb.content_margin_right = pad + 1
	sb.content_margin_top = pad
	sb.content_margin_bottom = pad
	return sb

## 印章式小标签：实心强调色 + 一圈浅描边 + 2px 圆角，白字。
static func seal_badge(bg := ACCENT) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = Color(ON_ACCENT, 0.45)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(2)
	sb.content_margin_left = 4
	sb.content_margin_right = 4
	sb.content_margin_top = 1
	sb.content_margin_bottom = 1
	return sb

## 账本横线：透明底 + 底部 1px 墨线，用在页眉 / 日期贴纸下面，像纸上画的一道线。
static func ledger_rule(col := Color(0, 0, 0, 0)) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0)
	sb.border_color = Color(INK, 0.18) if col.a <= 0.0 else col
	sb.border_width_bottom = 1
	sb.content_margin_left = 0
	sb.content_margin_right = 0
	sb.content_margin_top = 0
	sb.content_margin_bottom = 2
	return sb


# ================= 聊天面板 =================

## 聊天标题条样式：雾面底 + 底部一条品牌色细线，只有上方两角是圆的。
static func chat_header() -> StyleBoxFlat:
	"""聊天标题条：随主题明暗的雾面 + 一条细品牌色底线。"""
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(PANEL_BG, 0.78)
	sb.border_color = Color(ACCENT, 0.34)
	sb.border_width_bottom = 1
	sb.corner_radius_top_left = RADIUS_MD
	sb.corner_radius_top_right = RADIUS_MD
	sb.corner_radius_bottom_left = 0
	sb.corner_radius_bottom_right = 0
	sb.content_margin_left = 14
	sb.content_margin_right = 12
	sb.content_margin_top = 11
	sb.content_margin_bottom = 10
	return sb

## 桌宠小窗版聊天标题条：收紧内边距，给窄窗口让出关闭 / 标题空间。
static func compact_chat_header() -> StyleBoxFlat:
	var sb := chat_header()
	sb.content_margin_left = 8
	sb.content_margin_right = 6
	sb.content_margin_top = 7
	sb.content_margin_bottom = 6
	sb.corner_radius_top_left = RADIUS_SM
	sb.corner_radius_top_right = RADIUS_SM
	return sb

## 聊天底部工具托盘：更轻的纸色，只用顶部一条细线与正文分隔。
static func chat_dock() -> StyleBoxFlat:
	"""底部工具托盘：更轻的纸色，和聊天正文隔开但不另外做成一张卡。"""
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(PAPER_TONE, 0.44)
	sb.border_color = Color(ACCENT, 0.22)
	sb.border_width_top = 1
	sb.corner_radius_bottom_left = RADIUS_MD
	sb.corner_radius_bottom_right = RADIUS_MD
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 8
	sb.content_margin_bottom = 9
	return sb

## 分段按钮样式：on = 品牌色实心，未选中 = 半透明纸色；hover 各提一档。
static func seg_box(on: bool, hover := false) -> StyleBoxFlat:
	"""分段按钮：选中是品牌色实心；未选中是半透明纸色。"""
	var sb := StyleBoxFlat.new()
	if on:
		sb.bg_color = ACCENT.lightened(0.06) if hover else ACCENT
		sb.border_color = Color(ON_ACCENT, 0.28)
	else:
		sb.bg_color = Color(PANEL_SOFT, 0.66 if not hover else 0.96)
		sb.border_color = Color(ACCENT, 0.18 if not hover else 0.42)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(RADIUS_SM)
	sb.content_margin_left = 9
	sb.content_margin_right = 9
	sb.content_margin_top = 5
	sb.content_margin_bottom = 5
	return sb

## 把分段按钮的四种状态样式与字色一次性套到按钮上；on 为当前选中态。
static func apply_seg_button(b: Button, on: bool) -> void:
	b.add_theme_stylebox_override("normal", seg_box(on, false))
	b.add_theme_stylebox_override("hover", seg_box(on, true))
	b.add_theme_stylebox_override("pressed", seg_box(true, false))
	b.add_theme_stylebox_override("focus", seg_box(on, true))
	var fg := ON_ACCENT if on else INK_SOFT
	b.add_theme_color_override("font_color", fg)
	b.add_theme_color_override("font_hover_color", fg)
	b.add_theme_color_override("font_pressed_color", ON_ACCENT)
	b.add_theme_color_override("font_focus_color", fg)

# ================= 对话气泡 =================

## AI 气泡：左侧 3px 品牌色书脊 + 左上小圆角，纸签底。
static func bubble_ai() -> StyleBoxFlat:
	var sb := slip(PANEL_SOFT, 11)
	sb.border_color = Color(ACCENT, 0.62)
	sb.border_width_left = 3
	sb.border_width_right = 0
	sb.border_width_top = 0
	sb.border_width_bottom = 0
	sb.corner_radius_top_left = 4
	sb.corner_radius_top_right = RADIUS_MD
	sb.corner_radius_bottom_right = RADIUS_MD
	sb.corner_radius_bottom_left = RADIUS_MD
	sb.shadow_color = Color(0.10, 0.08, 0.06, 0.05)
	sb.shadow_size = 8
	sb.shadow_offset = Vector2(0, 3)
	return sb

## 系统提示气泡：更浅的纸色 + 极淡描边，不带书脊。
static func bubble_sys() -> StyleBoxFlat:
	var sb := slip(PANEL_DARK, 11)
	sb.border_color = BORDER_SOFT
	return sb

## 用户气泡：右侧 3px 品牌色书脊 + 右上小圆角，与 AI 气泡左右对称。
static func bubble_user() -> StyleBoxFlat:
	var sb := slip(BUBBLE_USER_BG, 11)
	sb.border_color = Color(ACCENT, 0.72)
	sb.border_width_left = 0
	sb.border_width_right = 3
	sb.border_width_top = 0
	sb.border_width_bottom = 0
	sb.corner_radius_top_left = RADIUS_MD
	sb.corner_radius_top_right = 4
	sb.corner_radius_bottom_right = RADIUS_MD
	sb.corner_radius_bottom_left = RADIUS_MD
	sb.shadow_color = Color(0.10, 0.08, 0.06, 0.04)
	sb.shadow_size = 8
	sb.shadow_offset = Vector2(0, 3)
	return sb

## 印章块基座：品牌色实心 + 深一档描边，用于单字徽标与主按钮。
static func seal(pad := 10) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = ACCENT
	sb.border_color = Color(ACCENT.darkened(0.28))
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(RADIUS_SM)
	sb.content_margin_left = pad
	sb.content_margin_right = pad
	sb.content_margin_top = int(pad * 0.6)
	sb.content_margin_bottom = int(pad * 0.6)
	return sb

# ================= 控件 =================

## 常规按钮（浅纸底 + 深墨字）：big 时字号 17 否则 14，hover/pressed 换品牌色。
static func apply_button(b: Button, big := false) -> void:
	var fs := 17 if big else 14
	b.add_theme_font_size_override("font_size", fs)
	b.add_theme_stylebox_override("normal", _btn_box(PAPER_WARM, BORDER_SOFT, false))
	b.add_theme_stylebox_override("hover", _btn_box(Color(ACCENT, 0.10), Color(ACCENT, 0.72), false))
	b.add_theme_stylebox_override("pressed", _btn_box(ACCENT, ACCENT, true))
	b.add_theme_stylebox_override("focus", _btn_box(Color(0, 0, 0, 0), Color(ACCENT, 0.55), false))
	b.add_theme_stylebox_override("disabled", _btn_box(Color(PANEL_DARK, 0.55), BORDER_SOFT, false))
	# 浅纸底按钮必须用深色字：Bordeaux / dark 的 INK 是浅色（给深面板用），不能直接用在这里。
	b.add_theme_color_override("font_color", DEEP)
	b.add_theme_color_override("font_hover_color", ACCENT)
	b.add_theme_color_override("font_pressed_color", ON_ACCENT)
	b.add_theme_color_override("font_focus_color", DEEP)
	b.add_theme_color_override("font_disabled_color", Color(DEEP, 0.40))

## 按钮 StyleBox 生成器：inverted（实心态）时描边换成 ON_ACCENT 且不加投影。
static func _btn_box(bg: Color, border: Color, inverted := false) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border if not inverted else Color(ON_ACCENT, 0.35)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(12)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 9
	sb.content_margin_bottom = 9
	if not inverted and SHADOW_ALPHA > 0.0:
		sb.shadow_color = Color(0.10, 0.08, 0.06, SHADOW_ALPHA * 0.22)
		sb.shadow_size = 7
		sb.shadow_offset = Vector2(0, 2)
	return sb

## 主操作按钮（品牌色实心）：字色恒为 ON_ACCENT，hover 提亮、pressed 压暗。
static func apply_seal_button(b: Button, big := true) -> void:
	b.add_theme_font_size_override("font_size", 17 if big else 14)
	b.add_theme_stylebox_override("normal", seal(12))
	b.add_theme_stylebox_override("hover", _seal_variant(ACCENT.lightened(0.12)))
	b.add_theme_stylebox_override("pressed", _seal_variant(ACCENT.darkened(0.18)))
	b.add_theme_stylebox_override("focus", _seal_variant(Color(0, 0, 0, 0)))
	b.add_theme_color_override("font_color", ON_ACCENT)
	b.add_theme_color_override("font_hover_color", ON_ACCENT)
	b.add_theme_color_override("font_pressed_color", ON_ACCENT)

## 印章样式换底色：继承 seal() 的边距与圆角，只替换 bg。
static func _seal_variant(bg: Color) -> StyleBoxFlat:
	var sb := seal(12)
	sb.bg_color = bg
	return sb

## 裸按钮：无底无框，只在 hover / pressed 时铺一层极淡品牌色。
static func apply_bare_button(b: Button) -> void:
	b.add_theme_font_size_override("font_size", 14)
	var empty := StyleBoxFlat.new()
	empty.bg_color = Color(0, 0, 0, 0)
	var hover := StyleBoxFlat.new()
	hover.bg_color = Color(ACCENT, 0.12)
	hover.set_corner_radius_all(RADIUS_SM)
	b.add_theme_stylebox_override("normal", empty)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", hover)
	b.add_theme_stylebox_override("focus", empty)
	b.add_theme_color_override("font_color", INK_SOFT)
	b.add_theme_color_override("font_hover_color", ACCENT)
	b.add_theme_color_override("font_pressed_color", ACCENT)

# ================= 危险操作 =================

## 危险操作按钮：朱砂描边，只有 hover / pressed 才逐步加重。
static func apply_danger_button(b: Button) -> void:
	"""危险操作按钮：低饱和朱砂描边，只有 hover / pressed 才加重。"""
	b.add_theme_font_size_override("font_size", 13)
	b.add_theme_stylebox_override("normal", _btn_box(Color(PANEL_SOFT, 0.72), Color(CINNABAR, 0.30), false))
	b.add_theme_stylebox_override("hover", _btn_box(Color(CINNABAR, 0.09), Color(CINNABAR, 0.62), false))
	b.add_theme_stylebox_override("pressed", _btn_box(Color(CINNABAR, 0.88), Color(CINNABAR, 0.88), true))
	b.add_theme_stylebox_override("focus", _btn_box(Color(0, 0, 0, 0), Color(CINNABAR, 0.45), false))
	b.add_theme_color_override("font_color", CINNABAR)
	b.add_theme_color_override("font_hover_color", CINNABAR.darkened(0.10))
	b.add_theme_color_override("font_pressed_color", ON_ACCENT)
	b.add_theme_color_override("font_focus_color", CINNABAR)

## 生成单字印章控件（34×34 品牌色方块 + 居中 ON_ACCENT 字），返回面板节点。
static func seal_char(ch: String) -> Control:
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(34, 34)
	p.size_flags_horizontal = Control.SIZE_SHRINK_END
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.add_theme_stylebox_override("panel", seal(5))
	var l := Label.new()
	l.text = ch
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_override("font", display_font())
	l.add_theme_font_size_override("font_size", 17)
	l.add_theme_color_override("font_color", ON_ACCENT)
	p.add_child(l)
	return p

# ================= 组装 =================

## 组装全局 Theme：字体 / 按钮 / 输入框 / 滑块 / 勾选 / 滚动条 / tooltip 一次配齐。
static func build_theme(f: Font) -> Theme:
	var th := Theme.new()
	th.default_font = f
	th.default_font_size = 15
	th.set_color("font_color", "Label", INK)
	th.set_color("font_color", "Button", DEEP)
	th.set_color("font_color", "CheckBox", INK)
	th.set_color("font_color", "OptionButton", DEEP)
	th.set_color("font_color", "LineEdit", DEEP)
	th.set_stylebox("panel", "PanelContainer", panel(10))
	th.set_stylebox("normal", "Button", _btn_box(PAPER_WARM, BORDER_SOFT, false))
	th.set_stylebox("hover", "Button", _btn_box(Color(ACCENT, 0.10), Color(ACCENT, 0.72), false))
	th.set_stylebox("pressed", "Button", _btn_box(ACCENT, ACCENT, true))
	th.set_stylebox("normal", "OptionButton", _btn_box(PAPER_WARM, BORDER_SOFT, false))
	th.set_stylebox("hover", "OptionButton", _btn_box(Color(ACCENT, 0.10), Color(ACCENT, 0.72), false))
	th.set_stylebox("pressed", "OptionButton", _btn_box(ACCENT, ACCENT, true))
	th.set_stylebox("focus", "OptionButton", _btn_box(Color(0, 0, 0, 0), Color(ACCENT, 0.55), false))
	th.set_color("font_pressed_color", "OptionButton", ON_ACCENT)
	th.set_stylebox("normal", "LineEdit", _input_box(false))
	th.set_stylebox("focus", "LineEdit", _input_box(true))
	th.set_color("font_placeholder_color", "LineEdit", Color(DEEP, 0.50))
	th.set_color("selection_color", "LineEdit", Color(ACCENT, 0.26))
	th.set_color("caret_color", "LineEdit", ACCENT)
	var track := StyleBoxFlat.new()
	track.bg_color = Color(INK_SOFT, 0.28)
	track.set_corner_radius_all(2)
	track.content_margin_top = 1
	track.content_margin_bottom = 1
	th.set_stylebox("slider", "HSlider", track)
	th.set_stylebox("grabber_area", "HSlider", _bar(ACCENT))
	th.set_stylebox("grabber_area_highlight", "HSlider", _bar(ACCENT))
	var grab := _grabber_icon()
	th.set_icon("grabber", "HSlider", grab)
	th.set_icon("grabber_highlight", "HSlider", grab)
	th.set_icon("unchecked", "CheckBox", _check_icon(false))
	th.set_icon("checked", "CheckBox", _check_icon(true))
	for st in ["normal", "pressed", "hover", "disabled", "focus"]:
		th.set_stylebox(st, "CheckBox", _empty_box())
	for st in ["font_color", "font_pressed_color", "font_hover_color", "font_focus_color", "font_disabled_color"]:
		th.set_color(st, "CheckBox", INK)
	th.set_stylebox("scroll", "VScrollBar", _scroll_grabber(Color(0, 0, 0, 0), 3))
	th.set_stylebox("scroll_focus", "VScrollBar", _scroll_grabber(Color(0, 0, 0, 0), 3))
	th.set_stylebox("grabber", "VScrollBar", _scroll_grabber(Color(ACCENT, 0.35), 3))
	th.set_stylebox("grabber_highlight", "VScrollBar", _scroll_grabber(Color(ACCENT, 0.55), 3))
	th.set_stylebox("grabber_pressed", "VScrollBar", _scroll_grabber(Color(ACCENT, 0.75), 3))
	# Godot 默认 tooltip 是黑底白字，与明亮界面割裂；统一成浅雾纸卡片。
	th.set_stylebox("panel", "TooltipPanel", _panel_box(PANEL_BG, BORDER, RADIUS_SM, 7, true))
	th.set_color("font_color", "TooltipLabel", INK)
	th.set_font_size("font_size", "TooltipLabel", 11)
	return th

## 空 StyleBox：勾选框只靠图标表现，这里把底座样式全部清空。
static func _empty_box() -> StyleBoxEmpty:
	return StyleBoxEmpty.new()

## 滚动条滑块样式：纯色圆角块，half 同时决定圆角与左右内缩。
static func _scroll_grabber(col: Color, half := 3) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(half)
	sb.content_margin_left = half
	sb.content_margin_right = half
	return sb

## 滑块已填充部分的轨道样式（纯色、2px 圆角的细条）。
static func _bar(col: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(2)
	sb.content_margin_top = 1
	sb.content_margin_bottom = 1
	return sb

## 输入框样式：纸白底 + 1px 描边；focused 时描边换成品牌色。
static func _input_box(focused := false) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = PAPER_WARM
	sb.border_color = Color(ACCENT, 0.72) if focused else BORDER
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(12)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 9
	sb.content_margin_bottom = 9
	return sb

## 程序化画 16×16 的滑块圆点图标（半径 6 的品牌色实心圆），返回纹理。
static func _grabber_icon() -> Texture2D:
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var c := Vector2(8, 8)
	for y in 16:
		for x in 16:
			if Vector2(x + 0.5, y + 0.5).distance_to(c) <= 6.0:
				img.set_pixel(x, y, ACCENT)
	return ImageTexture.create_from_image(img)

## 程序化画 16×16 勾选框图标：空心方框；on 时填品牌色并叠一道 ON_ACCENT 对勾。
static func _check_icon(on: bool) -> Texture2D:
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var box := Color(INK_SOFT, 0.70)
	for i in range(2, 14):
		img.set_pixel(i, 2, box)
		img.set_pixel(i, 13, box)
		img.set_pixel(2, i, box)
		img.set_pixel(13, i, box)
	if on:
		for i in range(3, 13):
			for j in range(3, 13):
				img.set_pixel(i, j, ACCENT)
		_draw_icon_line(img, Vector2i(4, 8), Vector2i(7, 11), ON_ACCENT)
		_draw_icon_line(img, Vector2i(7, 11), Vector2i(12, 5), ON_ACCENT)
	return ImageTexture.create_from_image(img)

## 在 Image 上画 1px 直线（Bresenham），勾选框的对勾用它拼出来。
static func _draw_icon_line(img: Image, a: Vector2i, b: Vector2i, col: Color) -> void:
	var dx := absi(b.x - a.x)
	var dy := -absi(b.y - a.y)
	var sx := 1 if a.x < b.x else -1
	var sy := 1 if a.y < b.y else -1
	var err := dx + dy
	var p := a
	while true:
		img.set_pixel(p.x, p.y, col)
		if p == b:
			break
		var e2 := 2 * err
		if e2 >= dy:
			err += dy
			p.x += sx
		if e2 <= dx:
			err += dx
			p.y += sy

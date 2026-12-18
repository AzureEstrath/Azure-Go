## 【跨文件】上游：Launcher.gd
## 　　　　　下游：—
extends Control
## 启动选择页（v5.0.0 · 明亮档案卡；v5.0.7 加入非围棋母题与入场动画）。
##
## 设计取向：不再是「两张深色卡片并排」，而是一张晨光纸上的双人档案：
##   · 大标题左对齐，编号 / overline 提供编辑部式层级；
##   · 两张横向档案卡（01 / 02），浅色 tint + 左侧品牌书脊，正文用深墨；
##   · 卡片区域可滚动，窗口再矮也不会把第二个人裁掉；
##   · 颜色只从 `AssistantProfiles` 与 `GufengTheme` 取，不在这里写死品牌色。
##   · **母题不绑定围棋**：breath / ribbon / crystal 只借用启动动效的视觉语汇（一圈呼吸、一道光带、
##     一片晶格），落在标题右侧的空白带里，不压标题与卡片。
##   · 入场动画只动透明度（标题 → 副标题 → 卡片，70ms 错峰），不动容器布局。
##
## 无头 / 截图 / 显式 `--assistant=` 时不会创建本页（见 Launcher）。

signal chosen(id: String)

const GeneralSettingsScript := preload("res://scripts/app/GeneralSettings.gd")

## 窗口尺寸由 Launcher.SELECT_SIZE / select_size_for() 统一决定，本页不再留重复常量。
var _picked := false
var _hint: Label = null
var _margin: MarginContainer = null
var _settings_panel: Control = null
## v5.0.7：与启动动效同一套「母题」（breath / ribbon / crystal）。默认 breath = 与旧版基本一致；
## Launcher 会在创建后、加入场景树之前设置它（启动页刚播完哪种风格，这里就延续哪种）。
var motif := "breath"
## 窄窗口（编辑器嵌入 / 小屏）切换成紧凑卡：隐藏编号与启动药丸，保留头像、正文与右上角箭头。
const COMPACT_W := 560.0
## 入场动画的节点顺序（标题 → 副标题 → 每张卡）：只做透明度错峰，不动容器布局。
var _enter_nodes: Array[Control] = []

class PaperWash extends Control:
	"""纸面氛围：两团极淡的品牌色晕染 + 几条发丝线，避免纯色背景的空洞感。

	v5.0.6 起按 `motif` 追加一层极淡的母题纹样（ink 不追加，保持原样）：
	  · orbit：右下角三道金色轨道弧 + 弧上的小点
	  · press：19 路极淡网格 + 右上角一个红笔刻度
	"""
	var motif := "ink"

	## Godot 回调（自绘）：铺两团淡色晕染与三条发丝线，再按 `motif` 叠一层极淡母题纹样。
	func _draw() -> void:
		var w := size.x
		var h := size.y
		draw_circle(Vector2(w * 0.88, h * 0.06), w * 0.30, Color(GufengTheme.ACCENT, 0.055))
		draw_circle(Vector2(w * 0.06, h * 0.98), w * 0.26, Color(GufengTheme.OCHRE, 0.045))
		for i in range(3):
			var y := h * (0.20 + 0.28 * i)
			draw_line(Vector2(w * 0.62, y), Vector2(w * 0.96, y),
				Color(GufengTheme.BORDER, 0.20), 1.0)
		# 母题只占「标题右侧、A/B 提示下方」的一小条空白带（y≈0.075–0.12h）：
		# 不压标题、不压卡片、也不压右上角的快捷键提示。
		if motif == "breath":
			# 一息微光：三个同心环（像一声轻轻的呼吸）
			for ring in range(3):
				draw_arc(Vector2(w * 0.78, h * 0.095), w * (0.010 + 0.009 * float(ring)),
					0.0, TAU, 40, Color(GufengTheme.ACCENT, 0.20), 1.0, true)
		elif motif == "ribbon" or motif == "ribbon_light":
			# 流动光带：两条很短的波纹（亮色版用更深的琥珀色，白纸上才看得见）
			var wave_col := Color(GufengTheme.OCHRE, 0.34) if motif == "ribbon" \
				else Color(0.827, 0.502, 0.157, 0.62)
			for band in range(2):
				var pts := PackedVector2Array()
				for i in range(25):
					var u := float(i) / 24.0
					pts.append(Vector2(w * (0.66 + 0.30 * u),
						h * (0.088 + 0.020 * float(band)) + sin(u * 6.0 + float(band) * 1.6) * h * 0.008))
				for i in range(pts.size() - 1):
					draw_line(pts[i], pts[i + 1], wave_col, 1.2, true)
		elif motif == "crystal":
			# 晶格：五个小节点连成一片
			var cc := Vector2(w * 0.78, h * 0.095)
			var nodes: Array[Vector2] = []
			for i in range(5):
				var a := float(i) * 2.399963
				nodes.append(cc + Vector2(cos(a), sin(a)) * w * 0.016)
			var ice := Color(0.318, 0.612, 0.741, 0.42)
			for i in range(nodes.size()):
				draw_line(nodes[i], nodes[(i + 1) % nodes.size()], ice, 1.0, true)
				draw_circle(nodes[i], 1.5, Color(0.157, 0.294, 0.396, 0.50))

## Godot 回调：铺满窗口、套主题后建页并播入场动画（截图 / 无头下不播）。
func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	if theme == null:
		theme = GufengTheme.build_theme(GufengTheme.font())
	_build()
	_play_entrance()
	set_process_unhandled_input(true)

## 入场动画（v5.0.7）：标题、副标题、每张档案卡按 70ms 错峰淡入。
## 只动 `modulate:a`（容器布局不受影响），无头 / 截图模式保持原样，避免拍不到内容。
func _play_entrance() -> void:
	if DisplayServer.get_name() == "headless":
		return
	for a in OS.get_cmdline_user_args():
		if str(a).begins_with("--shot"):
			return
	var i := 0
	for node in _enter_nodes:
		if node == null or not is_instance_valid(node):
			continue
		node.modulate.a = 0.0
		var tw := create_tween()
		tw.tween_interval(0.07 * float(i))
		tw.tween_property(node, "modulate:a", 1.0, 0.26).set_ease(Tween.EASE_OUT)
		i += 1

## 构建整页：背景 + 纸面纹样 + 标题 / 副标题 + 可滚动档案卡区 + 底部提示。
## 只把标题、副标题与卡片登记进 `_enter_nodes`，供入场动画错峰淡入。
func _build() -> void:
	var bg := ColorRect.new()
	# v5.1.0：选择页背景改为纯白；品牌色只留在卡片书脊与淡纹样里。
	bg.color = Color(1, 1, 1)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	# v5.1.0：纯白背景不再叠纸纹晕染，避免四角出现浅绿 / 浅蓝的色块。
	var margin := MarginContainer.new()
	_margin = margin
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(margin)
	_apply_page_margins(size.x)
	resized.connect(func(): _apply_page_margins(size.x))

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	margin.add_child(vb)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	vb.add_child(top)
	var brand := Label.new()
	brand.text = "COMPASSISTANTGO  ·  START  /  01"
	GufengTheme.style_micro(brand)
	brand.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	brand.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(brand)
	var keys := Label.new()
	keys.text = "A / B / C 键也可以选"
	keys.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	GufengTheme.style_micro(keys)
	keys.add_theme_color_override("font_color", Color(GufengTheme.INK_SOFT, 0.70))
	top.add_child(keys)

	var title := Label.new()
	title.text = "今天，想让谁陪你？"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	title.add_theme_color_override("font_color", GufengTheme.INK)
	GufengTheme.style_display(title, 34)
	vb.add_child(title)
	_enter_nodes.append(title)

	var sub := Label.new()
	sub.text = "三位助手各有一套记忆、心情与界面；这一次只载入你选中的那一位。"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.add_theme_font_size_override("font_size", 12)
	sub.add_theme_color_override("font_color", GufengTheme.INK_SOFT)
	vb.add_child(sub)
	_enter_nodes.append(sub)

	# 卡片区：窗口高度不足时只滚卡片，标题 / 底部提示始终留在视野里。
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(scroll)
	var cards := VBoxContainer.new()
	cards.add_theme_constant_override("separation", 12)
	cards.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cards.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(cards)
	for prof in AssistantProfiles.all():
		var card := _card(prof)
		cards.add_child(card)
		_enter_nodes.append(card)
	# 空间够时让卡片填满可视区（而不是在底部留一大块空白）；
	# 空间不够时保持 132px 的自然高度并交给 ScrollContainer 滚动（三位助手时更容易触发）。
	var card_floor := 132.0 * float(AssistantProfiles.ORDER.size()) \
		+ 12.0 * float(maxi(0, AssistantProfiles.ORDER.size() - 1))
	scroll.resized.connect(func():
		if cards != null:
			cards.custom_minimum_size.y = maxf(scroll.size.y, card_floor))

	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 8)
	vb.add_child(bottom)
	var hint := Label.new()
	hint.text = "点击档案卡，或按 A / B / C 选择 · 每次启动都会重新询问"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.add_theme_font_size_override("font_size", 10)
	hint.add_theme_color_override("font_color", Color(GufengTheme.INK_SOFT, 0.78))
	bottom.add_child(hint)
	_hint = hint
	# v5.0.9：通用设置（主题 / 自发光 / 思考 / 语音 / LLM / 窥屏）放在选助手之前。
	var settings := Button.new()
	settings.text = "通用设置"
	settings.tooltip_text = "界面主题、人物自发光、思考模式、语音朗读、LLM 与窥屏——与围棋无关，选助手之前就能配好"
	GufengTheme.apply_button(settings)
	settings.pressed.connect(_open_general_settings)
	bottom.add_child(settings)

## 生成一张助手档案卡：白底深字、左侧编号与圆头像、右侧人物上半身淡入图与启动药丸。
## 窄于 COMPACT_W 时切紧凑布局（隐编号 / 人物图 / 药丸，启动提示移到正文下方）。
func _card(prof: Dictionary) -> Button:
	var color: Color = prof["color"]
	var accent: Color = prof["accent"]
	var b := Button.new()
	b.custom_minimum_size = Vector2(0, 132)      # 不设 320 下限：360 宽的嵌入窗口也能完整放下
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.size_flags_vertical = Control.SIZE_EXPAND_FILL
	b.clip_contents = true
	b.tooltip_text = "以 %s 启动" % str(prof["name"])
	b.add_theme_stylebox_override("normal", _card_box(color, accent, false))
	b.add_theme_stylebox_override("hover", _card_box(color, accent, true))
	b.add_theme_stylebox_override("pressed", _card_box(color, accent, false))
	b.add_theme_stylebox_override("focus", _card_box(color, accent, true))
	b.pressed.connect(func(): _choose(str(prof["id"])))
	b.resized.connect(func(): b.pivot_offset = b.size * 0.5)
	b.mouse_entered.connect(func():
		b.create_tween().tween_property(b, "scale", Vector2(1.006, 1.006),
			0.16).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT))
	b.mouse_exited.connect(func():
		b.create_tween().tween_property(b, "scale", Vector2.ONE,
			0.16).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT))

	# 人物上半身背景：右侧渐显、左侧淡出；参考图是白底，卡片也走白底，边缘不会露方块。
	var art_rect: TextureRect = null
	var art_space: Control = null
	var roster := str(prof.get("roster", "")).strip_edges()
	var art_tex := _load_tex(roster)
	if art_tex == null:
		# 旧构建 / 导出包漏带 roster 时，退回小头像，至少背景不是空的。
		roster = str(prof.get("pet_texture", "")).strip_edges()
		art_tex = _load_tex(roster)
	if art_tex != null:
		var art := TextureRect.new()
		art.texture = art_tex
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		art.anchor_left = 0.62
		art.anchor_right = 1.0
		art.anchor_top = 0.0
		art.anchor_bottom = 1.0
		art.offset_left = -16
		art.offset_top = 0
		art.offset_right = 0
		art.offset_bottom = 40
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var fade := load("res://shaders/selection_art_fade.gdshader") as Shader
		if fade != null:
			var amat := ShaderMaterial.new()
			amat.shader = fade
			amat.set_shader_parameter("fade_start", 0.02)
			amat.set_shader_parameter("fade_end", 0.62)
			amat.set_shader_parameter("opacity", 0.58)
			art.material = amat
		art_rect = art
		b.add_child(art)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(margin)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(row)

	var num := Label.new()
	num.text = "%02d" % (AssistantProfiles.ORDER.find(str(prof["id"])) + 1)
	num.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	num.custom_minimum_size = Vector2(38, 0)
	num.add_theme_font_override("font", GufengTheme.display_font())
	num.add_theme_font_size_override("font_size", 22)
	num.add_theme_color_override("font_color", Color(accent, 0.92))
	num.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(num)

	var mark_box := CenterContainer.new()
	mark_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(mark_box)
	var portrait := str(prof.get("pet_texture", "")).strip_edges()
	var portrait_tex := _load_tex(portrait)
	var portrait_wrap: Control = null
	var portrait_badge: PanelContainer = null
	if portrait_tex != null:
		# 有 2D 头像就展示本人：圆形遮罩 + 助手色圆底 + 右下角单字徽标。
		var wrap := Control.new()
		wrap.custom_minimum_size = Vector2(72, 72)
		wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		portrait_wrap = wrap
		var avatar := TextureRect.new()
		avatar.texture = portrait_tex
		avatar.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		avatar.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		avatar.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		avatar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var amat := ShaderMaterial.new()
		amat.shader = GufengTheme.circle_mask_shader()
		amat.set_shader_parameter("bg_color", Color(color.lightened(0.82), 0.98))
		amat.set_shader_parameter("ring_color", Color(accent, 0.94))
		amat.set_shader_parameter("ring_width", 0.035)
		avatar.material = amat
		wrap.add_child(avatar)
		var badge := PanelContainer.new()
		badge.custom_minimum_size = Vector2(22, 22)
		badge.position = Vector2(50, 50)
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		portrait_badge = badge
		var bsb := StyleBoxFlat.new()
		bsb.bg_color = accent
		bsb.border_color = accent.darkened(0.28)
		bsb.set_border_width_all(1)
		bsb.set_corner_radius_all(11)
		badge.add_theme_stylebox_override("panel", bsb)
		var mark_label := Label.new()
		mark_label.text = str(prof["mark"])
		mark_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		mark_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		mark_label.add_theme_font_override("font", GufengTheme.display_font())
		mark_label.add_theme_font_size_override("font_size", 11)
		mark_label.add_theme_color_override("font_color", Color(1, 1, 1, 0.96))
		mark_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge.add_child(mark_label)
		wrap.add_child(badge)
		mark_box.add_child(wrap)
	else:
		var icon := PanelContainer.new()
		icon.custom_minimum_size = Vector2(64, 64)
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sb := StyleBoxFlat.new()
		sb.bg_color = accent
		sb.border_color = accent.darkened(0.24)
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(16)
		sb.shadow_color = Color(0.12, 0.08, 0.06, 0.14)
		sb.shadow_size = 8
		sb.shadow_offset = Vector2(0, 3)
		icon.add_theme_stylebox_override("panel", sb)
		var mark := Label.new()
		mark.text = str(prof["mark"])
		mark.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		mark.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		mark.add_theme_font_override("font", GufengTheme.display_font())
		mark.add_theme_font_size_override("font_size", 30)
		mark.add_theme_color_override("font_color", Color(1, 1, 1, 0.96))
		mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.add_child(mark)
		mark_box.add_child(icon)

	var info := VBoxContainer.new()
	info.add_theme_constant_override("separation", 3)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.size_flags_stretch_ratio = 3.0
	info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(info)
	var name := Label.new()
	name.text = str(prof["name"])
	name.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	name.add_theme_font_override("font", GufengTheme.display_font())
	name.add_theme_font_size_override("font_size", 25)
	name.add_theme_color_override("font_color", GufengTheme.INK)
	name.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(name)
	var tag := Label.new()
	tag.text = str(prof["tagline"])
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	tag.add_theme_font_size_override("font_size", 11)
	tag.add_theme_color_override("font_color", accent.darkened(0.10))
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(tag)
	var style := Label.new()
	style.text = str(prof["style"])
	style.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	style.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	style.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	style.add_theme_font_size_override("font_size", 11)
	style.add_theme_color_override("font_color", Color(GufengTheme.INK_SOFT, 0.94))
	style.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(style)
	# 窄卡专用：启动提示放在正文下方，避免右侧药丸被窗口裁掉。
	var compact_cta := Label.new()
	compact_cta.text = "以 %s 启动  →" % str(prof["name"])
	compact_cta.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	compact_cta.add_theme_font_size_override("font_size", 10)
	compact_cta.add_theme_color_override("font_color", Color(accent.darkened(0.10), 0.94))
	compact_cta.mouse_filter = Control.MOUSE_FILTER_IGNORE
	compact_cta.visible = false
	info.add_child(compact_cta)

	if art_rect != null:
		art_space = Control.new()
		art_space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		art_space.size_flags_stretch_ratio = 2.0
		art_space.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(art_space)

	var cta := VBoxContainer.new()
	cta.add_theme_constant_override("separation", 2)
	cta.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	cta.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var cta_wrap := PanelContainer.new()
	cta_wrap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	cta_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 白色半透明小药丸：人物背景在右侧时，启动文字仍然清楚。
	cta_wrap.add_theme_stylebox_override("panel",
		GufengTheme.slip(Color(1, 1, 1, 0.86), 4))
	cta_wrap.add_child(cta)
	row.add_child(cta_wrap)
	var cta_text := Label.new()
	cta_text.text = "以 %s 启动" % str(prof["name"])
	cta_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	cta_text.add_theme_font_size_override("font_size", 10)
	cta_text.add_theme_color_override("font_color", Color(accent.darkened(0.10), 0.92))
	cta_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cta.add_child(cta_text)
	var arrow := Label.new()
	arrow.text = "→"
	arrow.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	arrow.add_theme_font_override("font", GufengTheme.display_font())
	arrow.add_theme_font_size_override("font_size", 22)
	arrow.add_theme_color_override("font_color", GufengTheme.INK)
	arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cta.add_child(arrow)
	# 窄卡（编辑器嵌入 / 小屏）：隐藏编号、人物背景与右侧药丸，启动提示改到正文下方。
	# 正常 800×620 走完整横向布局（人物上半身在右侧淡入）。
	var apply_mode := func():
		var compact := b.size.x < COMPACT_W
		if art_rect != null:
			art_rect.visible = not compact
		if art_space != null:
			art_space.visible = not compact
			art_space.size_flags_stretch_ratio = 0.0 if compact else 2.0
		num.visible = not compact
		cta_wrap.visible = not compact
		compact_cta.visible = compact
		row.add_theme_constant_override("separation", 10 if compact else 16)
		margin.add_theme_constant_override("margin_left", 14 if compact else 20)
		margin.add_theme_constant_override("margin_right", 14 if compact else 18)
		margin.add_theme_constant_override("margin_top", 12 if compact else 14)
		margin.add_theme_constant_override("margin_bottom", 12 if compact else 14)
		info.size_flags_stretch_ratio = 1.0 if compact else 3.0
		var side := 56.0 if compact else 72.0
		if portrait_wrap != null:
			portrait_wrap.custom_minimum_size = Vector2(side, side)
		if portrait_badge != null:
			portrait_badge.position = Vector2(side - 22, side - 22)
	b.resized.connect(func():
		b.pivot_offset = b.size * 0.5
		apply_mode.call())
	apply_mode.call()
	return b

## 页面外边距：窄窗口收紧一圈，给卡片留出正文宽度；宽窗口保持刊首留白。
func _apply_page_margins(w: float) -> void:
	if _margin == null:
		return
	var compact := w < COMPACT_W
	_margin.add_theme_constant_override("margin_left", 18 if compact else 36)
	_margin.add_theme_constant_override("margin_right", 18 if compact else 36)
	_margin.add_theme_constant_override("margin_top", 20 if compact else 28)
	_margin.add_theme_constant_override("margin_bottom", 12 if compact else 18)

## 资源加载：优先走 Godot import；import 缓存缺失时直接从工程文件读 PNG。
## 这样源码运行 / 刚拖进 assets 的图片也能在选择页出现，不会因为没 import 就变成空白卡。
func _load_tex(path: String) -> Texture2D:
	var p := path.strip_edges()
	if p == "":
		return null
	var t := load(p) as Texture2D
	if t != null:
		return t
	var abs_path := ProjectSettings.globalize_path(p)
	if FileAccess.file_exists(abs_path):
		var img := Image.load_from_file(abs_path)
		if img != null:
			return ImageTexture.create_from_image(img)
	return null

## 档案卡样式：白底 + 助手强调色左边框与圆角阴影，hover 时提高透明度与描边强度。
func _card_box(_color: Color, accent: Color, hover: bool) -> StyleBoxFlat:
	"""白色档案卡：人物参考图是白底，卡片也走白底；助手身份由书脊 / 徽标 / 文字强调色承担。"""
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1.0, 1.0, 1.0, 0.97 if not hover else 1.0)
	sb.border_color = Color(accent, 0.42 if not hover else 0.78)
	sb.set_border_width_all(1)
	sb.border_width_left = 6
	sb.set_corner_radius_all(18)
	sb.shadow_color = Color(0.12, 0.08, 0.06, 0.10 if not hover else 0.16)
	sb.shadow_size = 12 if not hover else 16
	sb.shadow_offset = Vector2(0, 4)
	return sb

## 打开「通用设置」浮层：主题 / 自发光 / 思考 / 语音 / LLM / 窥屏。
## 只写 config.json，不拉起服务；再次点击只把已有面板提到最前。
func _open_general_settings() -> void:
	if _settings_panel != null and is_instance_valid(_settings_panel):
		_settings_panel.move_to_front()
		return
	var panel := GeneralSettingsScript.new()
	panel.cfg = AzureConfig.load_config()
	panel.closed.connect(func(): _settings_panel = null)
	_settings_panel = panel
	add_child(panel)
	panel.move_to_front()

## 选定向导：把 id 规范化后只发一次 `chosen` 信号，避免按键 / 点击重复触发。
func _choose(id: String) -> void:
	if _picked:
		return
	var who := AssistantProfiles.normalize(id)
	_picked = true
	chosen.emit(who)

## Godot 回调（未处理输入）：按 A / B / C 分别选中 azure / bordeaux / snowink，其余按键忽略。
func _unhandled_input(event: InputEvent) -> void:
	if _settings_panel != null and is_instance_valid(_settings_panel):
		return                              # 通用设置浮层打开时，A/B/C 不许穿透选择助手
	if event is InputEventKey and (event as InputEventKey).pressed \
			and not (event as InputEventKey).echo:
		var k := (event as InputEventKey).keycode
		if k == KEY_A:
			_choose(AssistantProfiles.AZURE)
		elif k == KEY_B:
			_choose(AssistantProfiles.BORDEAUX)
		elif k == KEY_C:
			_choose(AssistantProfiles.SNOWINK)

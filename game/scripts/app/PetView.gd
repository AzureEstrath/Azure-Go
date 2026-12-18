## 【跨文件】上游：PetShell.gd
## 　　　　　下游：—
class_name PetView
extends Control
## 桌宠主界面（PetShell 的“身体”）。
##
## 只负责窗口形态、布局、气泡、右键菜单、聊天面板与点击反馈：
##   · 主程序是桌宠；围棋由 PetShell 另开独立窗口
##   · 完整半身贴图（不裁圆、不做待机摇摆/倾斜）
##   · 悬浮球式拖动：按住跟手，松手带一点惯性，限制在屏幕内
##   · 尺寸可调（右键菜单），记住位置与尺寸
##   · 聊天气泡/记录只出现在右键聊天面板；桌宠气泡只用于待机情绪台词

signal interacted
signal chat_submitted(text: String)
signal chat_opened
signal chat_closed
signal files_opened
signal files_closed
signal files_refresh_requested
signal files_scan_requested
signal files_auto_plan_requested
signal files_archive_requested
signal files_cleanup_requested
signal files_review_requested
signal schedule_feedback_requested(id: int, outcome: String, actual_min: int)
signal schedule_plan_cancel_requested(group: String)
signal go_requested
signal boardgame_requested
signal size_selected(height: int)
signal prebuilt_tts_toggled(on: bool)
signal companion_toggled(on: bool)
signal think_level_selected(level: int)
signal test_reset_requested
signal quit_requested

const SIZE_PRESETS := [120, 160, 200, 240]
const SIZE_LABELS := ["小", "中", "大", "特大"]
const MARGIN := 10.0
const BUBBLE_TOP := 8.0
const MENU_W := 210.0
const CHAT_W := 230.0
const FILES_W := 480.0
# 周课表网格：左侧节次列 + 7 个星期列 × 12 节。单元格外框与参考图一致，课程块跨行显示。
const TABLE_HEAD_H := 32.0
const TABLE_ROW_H := 26.0
const TABLE_TIME_W := 44.0
const TABLE_PERIODS := 12
# 标准节次开始时间（分钟）：第5节是午间空档，12:00-13:00 的约定会落在这一行。
const PERIOD_START_MIN := [480, 530, 590, 640, 700, 810, 860, 920, 970, 1110, 1160, 1210]
const EVENT_TINT := Color(0.96, 0.83, 0.56, 0.55)
const COURSE_TINTS := [
	Color(0.58, 0.84, 0.74, 0.40), Color(0.58, 0.80, 0.93, 0.40),
	Color(0.96, 0.82, 0.58, 0.40), Color(0.93, 0.70, 0.74, 0.40),
	Color(0.76, 0.74, 0.93, 0.40), Color(0.68, 0.88, 0.64, 0.40),
	Color(0.96, 0.89, 0.62, 0.40),
]
const DRAG_CLICK_MAX := 4.0
const INERTIA_FRICTION := 6.0
const INERTIA_MAX := 1600.0
const BLUSH_SEC := 1.6

var pet_height := 160
## 当前助手（v4.8.0）：名字 / 副标题 / 色块占位由 PetShell 在加入场景树前写入。
var assistant_name := "Azure"
var assistant_tagline := "温柔 · 含蓄 · 青蓝与宣纸"
var assistant_color := Color(0.33, 0.62, 0.82)
var assistant_accent := Color(0.14, 0.48, 0.46)
var pet_texture_path := "res://assets/azure_pet.png"
var thinking_text := "Azure 思考中…"

var _tex: Texture2D
var _pet_anchor: Control
var _pet_tex: TextureRect
var _pet_mark: Label
var _bubble: PanelContainer
var _bubble_label: Label
var _bubble_until := 0
var _menu: PanelContainer
var _menu_veil: ColorRect
var _clear_data_btn: Button
var _clear_data_timer: Timer
var _clear_data_armed_until := 0
var _chat: PanelContainer
var _chat_log: VBoxContainer
var _chat_scroll: ScrollContainer
var _chat_input: LineEdit
var _chat_send: Button
var _chat_status: Label
var _chat_avatar: TextureRect
var _chat_title: Label
var _chat_sub: Label
var _chat_dock: PanelContainer
var _think_label: Label
var _think_buttons: Array[Button] = []
var _think_level := 1
## 聊天面板的内存流水（v4.2.6）：后端历史只做「合并」，空响应绝不清空当前会话。
var _chat_items: Array[Dictionary] = []
var _chat_rebuilding := false
var _files: PanelContainer
var _files_scroll: ScrollContainer
var _files_folder: Label
var _files_help: Label
var _files_rows: VBoxContainer
var _schedule_rows: VBoxContainer
var _schedule_table: Control
var _schedule_agenda: VBoxContainer
var _timetable: Dictionary = {}
# 年月历 / 周视图（v4.2.0）：默认月历；点某天打开那一周，周视图可前后翻周。
var _schedule_items: Array = []
var _schedule_view := "month"        # "month" | "week"
var _calendar_month := ""            # "YYYY-MM"；空 = 当前月
var _week_start := ""                # "YYYY-MM-DD" 周一；空 = 当前周
var _calendar_grid: GridContainer
var _calendar_title: Label
var _week_title: Label
var _files_status: Label
var _files_scan: Button
var _files_refresh: Button
var _files_auto_plan: Button
var _files_archive: Button
var _files_cleanup: Button
var _files_review: Button
var _files_close: Button
var _files_actions: GridContainer
var _files_bottom: GridContainer
# 手账封面（v6.0.0）：今日日期印章 + 今天有几项 / 下一件，随 set_schedule_items 刷新。
var _files_today_num: Label
var _files_today_title: Label
var _files_today_sub: Label
var _files_cover: PanelContainer
var _files_affinity_bar: ProgressBar
var _files_affinity_text: Label
var _affinity := -1.0
# 航次手账的三个助手色调（v6.0.0）：Azure 青蓝 / Bordeaux 暗金 / Snowink 雨青。
# 只作用于日程面板，不改变聊天、菜单与全局主题。
var _journal_accent := Color(0.12, 0.42, 0.39)
var _journal_wash := Color(0.973, 0.984, 0.992, 0.92)
var _reminder: PanelContainer
var _reminder_label: Label
var _reminder_until := 0
var _hover_card: PanelContainer
var _hover_label: Label
var _online_dot: Label
var _fx: FxLayer
# 聊天历史清洗：旧记忆里可能存着 [[tone:...]] / [[mood:...]] / {动作} 这类舞台标记，面板里不能原样显示。
var _tone_tag_re := RegEx.new()
var _meta_tag_re := RegEx.new()
var _action_tag_re := RegEx.new()
var _tool_tag_re := RegEx.new()

var _chat_open := false
var _files_open := false
var _menu_open := false
var _prebuilt_check: CheckBox
var _companion_check: CheckBox
var _companion_on := false
var _think_opt: OptionButton
var _pet_box := Rect2()
var _window_dragging := false
var _drag_moved := false
var _press_mouse := Vector2i.ZERO
var _press_win := Vector2i.ZERO
var _last_motion_ms := 0
var _last_drag_d := Vector2.ZERO
var _drag_vel := Vector2.ZERO
var _inertia := false
var _blush := 0.0
var _blush_until := 0
var _particles: Array[Dictionary] = []
var _ripples: Array[Dictionary] = []
var _t := 0.0

class FxLayer extends Control:
	var host = null

	## FxLayer 每帧重绘时由 Godot 调用；把特效绘制转交给宿主 PetView.draw_fx。
	func _draw() -> void:
		if host != null:
			host.draw_fx(self)

class GridLayer extends Control:
	"""周课表的底格：只画表头 / 网格线，课程块是它的子节点（可跨行）。"""
	var host = null

	## GridLayer 重绘时由 Godot 调用；把表头与网格线绘制转交给宿主 draw_schedule_table。
	func _draw() -> void:
		if host != null:
			host.draw_schedule_table(self, size)

## 节点进入场景树时调用：初始化主题、编译聊天清洗用正则、载入头像贴图并构建全部子面板，
## 随后应用窗口尺寸、恢复上次位置、做一次布局并开启逐帧处理。
func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if theme == null:
		theme = GufengTheme.build_theme(GufengTheme.font())
	_tone_tag_re.compile("\\[\\[?\\s*tone\\s*[:：]\\s*[a-zA-Z]+\\s*\\]\\]?")
	# 情绪小调用 / 旧模型偶尔会吐 [[mood:+0.15,+0.25,+0.10]]；所有双中括号标记整段丢弃。
	_meta_tag_re.compile("\\[\\[[^\\[\\]]*\\]\\]")
	_action_tag_re.compile("\\{([^{}\"\\n]{1,16})\\}")
	# v5.0.3：模型偶发把工具调用原文（<tool_call><function=MoodDelta>…）写进 content，
	# 旧聊天记录里也已经存过；显示前整段丢掉，绝不画进气泡。
	_tool_tag_re.compile("<tool_call>.*?</tool_call>|<function\\s*=[^>]*>.*?</function>|</?(?:tool_call|function|parameter)(?:\\s*=[^>]*)?>")
	_tex = _load_pet_texture()
	_build()
	resized.connect(_layout)
	_apply_window_size(_base_size(), false)
	_restore_position()
	_layout()
	set_process(true)

## 有立绘就用立绘；两位助手现在都有 2D 头像（Azure / Bordeaux）。
## 贴图缺失时才退回助手色块占位（圆形遮罩与描边由 `_circle_mask_shader` 负责）。
func _load_pet_texture() -> Texture2D:
	var path := pet_texture_path.strip_edges()
	if path != "" and ResourceLoader.exists(path):
		var t := load(path) as Texture2D
		if t != null:
			return t
	return _placeholder_texture()

## 用 assistant_color 生成 256×256 的竖向渐变占位贴图，并叠加柔和的斜向高光。
## 只在 _load_pet_texture 找不到立绘时调用。
func _placeholder_texture() -> Texture2D:
	var n := 256
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var top := assistant_color.lightened(0.16)
	var bottom := assistant_color.darkened(0.24)
	for y in n:
		var c := top.lerp(bottom, float(y) / float(n - 1))
		for x in n:
			# 柔和的斜向高光，避免纯色块显得像占位方框。
			var k := 0.06 * (1.0 - absf(float(x) / n - 0.35) * 2.0)
			img.set_pixel(x, y, c.lightened(clampf(k, 0.0, 1.0)))
	return ImageTexture.create_from_image(img)

# ================= 构建 =================

## 构建桌宠本体：情绪气泡、可拖动头像（圆形遮罩，缺图时叠名字首字）、特效层，
## 再依次构建右键菜单、聊天面板、资料与日程面板以及浮层卡片。
func _build() -> void:
	_init_journal_tone()
	_bubble = PanelContainer.new()
	_bubble.name = "PetBubble"
	_bubble.add_theme_stylebox_override("panel", GufengTheme.bubble_ai())
	_bubble.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bubble.visible = false
	add_child(_bubble)
	_bubble_label = Label.new()
	_bubble_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_bubble_label.max_lines_visible = 4
	_bubble_label.add_theme_font_size_override("font_size", 13)
	_bubble_label.add_theme_color_override("font_color", GufengTheme.INK)
	_bubble_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bubble.add_child(_bubble_label)

	_pet_anchor = Control.new()
	_pet_anchor.name = "PetBody"
	_pet_anchor.mouse_filter = Control.MOUSE_FILTER_STOP
	_pet_anchor.mouse_default_cursor_shape = Control.CURSOR_DRAG
	_pet_anchor.gui_input.connect(_on_pet_input)
	add_child(_pet_anchor)
	_pet_tex = TextureRect.new()
	_pet_tex.name = "PetTexture"
	_pet_tex.texture = _tex
	_pet_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_pet_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_pet_tex.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pet_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# v4.2.7：桌宠改为圆形头像——方形容器 + 圆形遮罩；透明背景补成纸色圆底，外圈一圈淡墨描边。
	var mat := ShaderMaterial.new()
	mat.shader = GufengTheme.circle_mask_shader()
	mat.set_shader_parameter("bg_color", Color(GufengTheme.PANEL_SOFT, 0.96))
	mat.set_shader_parameter("ring_color", Color(GufengTheme.ACCENT, 0.85))
	mat.set_shader_parameter("ring_width", 0.027)
	_pet_tex.material = mat
	_pet_anchor.add_child(_pet_tex)
	# 贴图缺失时的兜底：在色块上叠一个名字首字母占位。
	if pet_texture_path.strip_edges() == "" or not ResourceLoader.exists(pet_texture_path):
		_pet_mark = Label.new()
		_pet_mark.name = "PetMark"
		_pet_mark.text = assistant_name.substr(0, 1).to_upper()
		_pet_mark.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_pet_mark.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_pet_mark.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_pet_mark.add_theme_font_size_override("font_size", 64)
		_pet_mark.add_theme_color_override("font_color", Color(1, 1, 1, 0.92))
		_pet_mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_pet_anchor.add_child(_pet_mark)

	_fx = FxLayer.new()
	_fx.host = self
	_fx.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_fx)

	_build_menu()
	_build_chat()
	_build_files()
	_build_cards()

## 构建右键菜单：透明命中遮罩（点空白处收起）、标题 / 关闭、聊天 / 资料 / 围棋入口、
## 尺寸预设，以及「清理测试」（两次确认）与退出按钮，并挂上 4 秒确认计时器。
func _build_menu() -> void:
	# 菜单打开时的薄纱：既压暗背景，也让「点空白处收起菜单」在透明窗上可靠命中
	_menu_veil = ColorRect.new()
	_menu_veil.name = "PetMenuVeil"
	# 只做「点空白收起菜单」的透明命中层；不再压暗背景（v4.4.2：去掉菜单黑色底）。
	_menu_veil.color = Color(0, 0, 0, 0)
	_menu_veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_menu_veil.mouse_filter = Control.MOUSE_FILTER_STOP
	_menu_veil.visible = false
	_menu_veil.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
			close_menu())
	add_child(_menu_veil)

	_menu = PanelContainer.new()
	_menu.name = "PetMenu"
	_menu.add_theme_stylebox_override("panel", GufengTheme.compact_panel(4))
	_menu.mouse_filter = Control.MOUSE_FILTER_STOP
	_menu.visible = false
	add_child(_menu)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	_menu.add_child(vb)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	vb.add_child(head)
	_online_dot = Label.new()
	_online_dot.text = "●"
	_online_dot.add_theme_font_size_override("font_size", 9)
	_online_dot.add_theme_color_override("font_color", GufengTheme.CINNABAR)
	head.add_child(_online_dot)
	var title := Label.new()
	title.text = assistant_name
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_override("font", GufengTheme.display_font())
	title.add_theme_font_size_override("font_size", 15)
	title.add_theme_color_override("font_color", GufengTheme.INK)
	head.add_child(title)
	var ver := Label.new()
	ver.text = "v6.0.5"
	ver.add_theme_font_size_override("font_size", 9)
	ver.add_theme_color_override("font_color", Color(GufengTheme.INK_SOFT, 0.72))
	head.add_child(ver)
	var close := Button.new()
	close.text = "×"
	close.custom_minimum_size = Vector2(24, 24)
	GufengTheme.apply_bare_button(close)
	close.pressed.connect(close_menu)
	head.add_child(close)

	_rule(vb)

	var chat := _menu_button(vb, "聊天")
	chat.tooltip_text = "打开聊天面板（聊天回复用 TTS，不冒泡）"
	chat.pressed.connect(func():
		close_menu()
		open_chat())

	# 资料与日程 + 陪伴模式并排：多一个入口但不额外占一行高度（小窗菜单不能被裁）。
	var tools_row := HBoxContainer.new()
	tools_row.add_theme_constant_override("separation", 4)
	vb.add_child(tools_row)
	var files := _menu_button(tools_row, "资料与日程")
	files.custom_minimum_size = Vector2(116, 28)   # 和「陪伴」并排，给小窗菜单留出勾选框
	files.tooltip_text = "把 assistant_files/inbox 的资料经 OCR / VLM 整理成日程"
	files.pressed.connect(func():
		close_menu()
		open_files())

	_companion_check = CheckBox.new()
	_companion_check.text = "陪伴"
	_companion_check.custom_minimum_size = Vector2(0, 26)
	_companion_check.tooltip_text = "开着时，我会更快地看一眼你在做什么；\n" \
		+ "不认识的应用或游戏会先搭句话，再后台问一下。\n" \
		+ "聊天 / 支付 / 账号类窗口照旧不猜内容。"
	_companion_check.add_theme_font_size_override("font_size", 10)
	_companion_check.add_theme_color_override("font_color", GufengTheme.INK)
	_companion_check.toggled.connect(func(on: bool):
		_companion_on = on
		companion_toggled.emit(on))
	tools_row.add_child(_companion_check)

	# 两种娱乐模式并排，省一行高度：240×280 的小窗里菜单不能被裁到底部。
	var play_row := HBoxContainer.new()
	play_row.add_theme_constant_override("separation", 4)
	vb.add_child(play_row)

	var go := _menu_button(play_row, "围棋陪练", true)
	go.custom_minimum_size = Vector2(0, 28)
	go.tooltip_text = "单独打开围棋窗口；关闭后棋局保留"
	go.pressed.connect(func():
		close_menu()
		go_requested.emit())

	var board := _menu_button(play_row, "深海科考", true)
	board.custom_minimum_size = Vector2(0, 28)
	board.tooltip_text = "邀请 1~3 位助手，一起玩一局深海桌游"
	board.pressed.connect(func():
		close_menu()
		boardgame_requested.emit())

	var size_row := HBoxContainer.new()
	size_row.add_theme_constant_override("separation", 4)
	vb.add_child(size_row)
	var sl := Label.new()
	sl.text = "大小"
	sl.custom_minimum_size = Vector2(30, 0)
	sl.add_theme_font_size_override("font_size", 11)
	sl.add_theme_color_override("font_color", GufengTheme.INK_SOFT)
	size_row.add_child(sl)
	for i in SIZE_PRESETS.size():
		var b := Button.new()
		b.text = SIZE_LABELS[i]
		b.custom_minimum_size = Vector2(34, 26)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		GufengTheme.apply_button(b)
		b.pressed.connect(_on_size_pick.bind(int(SIZE_PRESETS[i])))
		size_row.add_child(b)

	_rule(vb)

	# 底部一行：测试清理（两次确认） + 退出。放在同一行，不额外撑高小窗菜单。
	var bottom_row := HBoxContainer.new()
	bottom_row.add_theme_constant_override("separation", 4)
	vb.add_child(bottom_row)
	_clear_data_btn = Button.new()
	_clear_data_btn.name = "ClearTestData"
	_clear_data_btn.text = "清理测试"
	_clear_data_btn.custom_minimum_size = Vector2(0, 30)
	_clear_data_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_clear_data_btn.tooltip_text = "测试专用：清空全部聊天记录、长期记忆与 episode，\n" \
		+ "并让情绪与慢变量回到平静基线。不会删除日程、课程、棋谱与画像。\n" \
		+ "第一次点击后需在 4 秒内再点一次确认。"
	GufengTheme.apply_danger_button(_clear_data_btn)
	_clear_data_btn.pressed.connect(_on_clear_data_pressed)
	bottom_row.add_child(_clear_data_btn)

	var quit := Button.new()
	quit.text = "退出桌宠"
	quit.custom_minimum_size = Vector2(0, 30)
	quit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	quit.tooltip_text = "真正退出程序"
	GufengTheme.apply_button(quit)
	quit.pressed.connect(func():
		close_menu()
		quit_requested.emit())
	bottom_row.add_child(quit)

	_clear_data_timer = Timer.new()
	_clear_data_timer.one_shot = true
	_clear_data_timer.wait_time = 4.0
	_clear_data_timer.timeout.connect(_disarm_clear_data)
	add_child(_clear_data_timer)

	var hint := Label.new()
	hint.text = "左键摸摸 · 右键菜单"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", 9)
	hint.add_theme_color_override("font_color", Color(GufengTheme.INK_SOFT, 0.8))
	vb.add_child(hint)
	_menu.reset_size()

## 新建菜单项按钮并挂到 parent；primary 为真时用印章样式，否则用普通按钮样式。
## 返回该按钮，供调用方继续连接 pressed 信号。
func _menu_button(parent: Node, text: String, primary := false) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(176, 28)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if primary:
		GufengTheme.apply_seal_button(b, false)
	else:
		GufengTheme.apply_button(b)
	parent.add_child(b)
	return b

## 「清理测试」按下时调用：首次点击进入 4 秒确认态并改写按钮文案；
## 确认期内再次点击才收起菜单并发出 test_reset_requested，交给 PetShell 清理数据。
func _on_clear_data_pressed() -> void:
	var now := Time.get_ticks_msec()
	if _clear_data_armed_until <= 0 or now > _clear_data_armed_until:
		_clear_data_armed_until = now + 4000
		if _clear_data_btn != null:
			_clear_data_btn.text = "再点一次确认"
		if _clear_data_timer != null:
			_clear_data_timer.start()
		return
	_disarm_clear_data()
	close_menu()
	test_reset_requested.emit()

## 取消清理确认：清空确认截止时间、停掉计时器并把按钮文案恢复为「清理测试」。
## 菜单收起或确认超时都会走到这里。
func _disarm_clear_data() -> void:
	_clear_data_armed_until = 0
	if _clear_data_timer != null:
		_clear_data_timer.stop()
	if _clear_data_btn != null:
		_clear_data_btn.text = "清理测试"

## 清空聊天面板与内存流水 _chat_items，删除全部消息行、清空状态文字并滚到底部。
## 由 PetShell 在测试清理成功后调用；后端返回空历史本身不会清屏。
func clear_chat() -> void:
	"""测试清理后强制清空聊天面板（后端空历史本身不会清屏，所以这里单独走一条）。"""
	_chat_items.clear()
	_chat_rebuilding = false
	if _chat_log != null:
		for c in _chat_log.get_children():
			_chat_log.remove_child(c)
			c.queue_free()
	if _chat_status != null:
		_chat_status.text = ""
	_scroll_chat()

## 同步「预制音」勾选状态但不触发 prebuilt_tts_toggled；PetShell 启动时用配置值回填。
func set_prebuilt_tts(on: bool) -> void:
	if _prebuilt_check != null:
		_prebuilt_check.set_pressed_no_signal(on)     # 只同步勾选状态，不反向触发 `prebuilt_tts_toggled`

## 同步「陪伴模式」勾选状态但不触发 companion_toggled；PetShell 启动 / 关闭时回填。
func set_companion(on: bool) -> void:
	_companion_on = bool(on)
	if _companion_check != null:
		_companion_check.set_pressed_no_signal(_companion_on)

## 设置聊天思考档位（夹在 0~3）并刷新四档分段按钮样式；PetShell 启动时回填配置。
func set_think_level(level: int) -> void:
	_think_level = clampi(level, 0, 3)
	for i in _think_buttons.size():
		GufengTheme.apply_seg_button(_think_buttons[i], i == _think_level)

## 点击某一思考档按钮时调用：记录并夹紧档位、刷新分段样式，
## 再发出 think_level_selected 交给 PetShell 写回配置。
func _on_think_pick(level: int) -> void:
	_think_level = clampi(level, 0, 3)
	for i in _think_buttons.size():
		GufengTheme.apply_seg_button(_think_buttons[i], i == _think_level)
	think_level_selected.emit(_think_level)

## 在 parent 里插入一条 1 像素高的淡墨分隔线，不接收鼠标事件。
func _rule(parent: Node) -> void:
	var r := ColorRect.new()
	r.color = Color(GufengTheme.INK, 0.20)
	r.custom_minimum_size = Vector2(0, 1)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(r)

## 构建聊天面板：头像 / 标题 / 关闭组成的头部、可滚动消息区、状态行，
## 以及底部托盘（预制音开关、四档思考、输入框与发送按钮）。
func _build_chat() -> void:
	_chat = PanelContainer.new()
	_chat.name = "ChatPanel"
	_chat.add_theme_stylebox_override("panel", GufengTheme.compact_panel(8))
	_chat.mouse_filter = Control.MOUSE_FILTER_STOP
	_chat.visible = false
	add_child(_chat)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 0)
	_chat.add_child(vb)

	# v4.4.0（方案 A · 雾窗）：标题条是一张很小的名片，头像 / 状态 / 关闭都在这里。
	var head_panel := PanelContainer.new()
	head_panel.name = "ChatHeader"
	head_panel.add_theme_stylebox_override("panel", GufengTheme.compact_chat_header())
	vb.add_child(head_panel)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	head_panel.add_child(head)

	_chat_avatar = TextureRect.new()
	_chat_avatar.name = "ChatAvatar"
	_chat_avatar.custom_minimum_size = Vector2(30, 30)
	_chat_avatar.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_chat_avatar.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_chat_avatar.texture = _tex
	_chat_avatar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var avatar_mat := ShaderMaterial.new()
	avatar_mat.shader = GufengTheme.circle_mask_shader()
	avatar_mat.set_shader_parameter("bg_color", Color(GufengTheme.PANEL_SOFT, 0.96))
	avatar_mat.set_shader_parameter("ring_color", Color(GufengTheme.ACCENT, 0.80))
	avatar_mat.set_shader_parameter("ring_width", 0.05)
	_chat_avatar.material = avatar_mat
	head.add_child(_chat_avatar)

	var who := VBoxContainer.new()
	who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	who.add_theme_constant_override("separation", 0)
	var title := Label.new()
	title.text = assistant_name + " · 聊天"
	title.add_theme_font_override("font", GufengTheme.display_font())
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", GufengTheme.INK)
	who.add_child(title)
	_chat_title = title
	_chat_sub = Label.new()
	_chat_sub.text = "● 在线 · " + assistant_tagline.get_slice(" · ", 2)
	_chat_sub.add_theme_font_size_override("font_size", 9)
	_chat_sub.add_theme_color_override("font_color", Color(GufengTheme.ACCENT, 0.82))
	who.add_child(_chat_sub)
	head.add_child(who)

	var close := Button.new()
	close.text = "×"
	close.custom_minimum_size = Vector2(22, 22)
	GufengTheme.apply_bare_button(close)
	close.pressed.connect(close_chat)
	head.add_child(close)

	_rule(vb)

	_chat_scroll = ScrollContainer.new()
	_chat_scroll.name = "ChatScroll"
	_chat_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_chat_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vb.add_child(_chat_scroll)
	_chat_log = VBoxContainer.new()
	_chat_log.name = "ChatLog"
	_chat_log.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_log.custom_minimum_size = Vector2(CHAT_W - 34, 0)  # ScrollContainer 不会自动把子项拉到视口宽
	_chat_log.add_theme_constant_override("separation", 9)
	_chat_scroll.add_child(_chat_log)

	_chat_status = Label.new()
	_chat_status.add_theme_font_size_override("font_size", 10)
	_chat_status.add_theme_color_override("font_color", Color(GufengTheme.ACCENT, 0.9))
	_chat_status.custom_minimum_size = Vector2(0, 13)
	_chat_status.text = ""
	vb.add_child(_chat_status)

	# 底部工具托盘：预制音 / 四档思考 / 输入，收进一块很淡的雾色里。
	_chat_dock = PanelContainer.new()
	_chat_dock.name = "ChatDock"
	_chat_dock.add_theme_stylebox_override("panel", GufengTheme.chat_dock())
	vb.add_child(_chat_dock)
	var dock := VBoxContainer.new()
	dock.add_theme_constant_override("separation", 6)
	_chat_dock.add_child(dock)

	var tools := HBoxContainer.new()
	tools.add_theme_constant_override("separation", 3)
	dock.add_child(tools)
	_prebuilt_check = CheckBox.new()
	_prebuilt_check.text = "预制音"
	_prebuilt_check.tooltip_text = "开：聊天回复只播对应情绪的预制语气（CosyVoice 服务照常启动，不合成整句，出字更快）。\n" \
		+ "关：聊天恢复整句语音合成。改动立即写回 config.json，并对当前聊天生效。"
	_prebuilt_check.add_theme_font_size_override("font_size", 10)
	_prebuilt_check.toggled.connect(func(on: bool): prebuilt_tts_toggled.emit(on))
	tools.add_child(_prebuilt_check)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tools.add_child(spacer)
	_think_label = Label.new()
	_think_label.text = "思考"
	_think_label.add_theme_font_size_override("font_size", 9)
	_think_label.add_theme_color_override("font_color", GufengTheme.INK_SOFT)
	tools.add_child(_think_label)
	var seg := HBoxContainer.new()
	seg.add_theme_constant_override("separation", 2)
	tools.add_child(seg)
	var think_labels := ["无", "低", "中", "强"]
	for i in think_labels.size():
		var b := Button.new()
		b.name = "Think%d" % i
		b.text = think_labels[i]
		b.custom_minimum_size = Vector2(25, 22)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.tooltip_text = "聊天思考强度：无 = 直接回答（最快）；低 = 快速档（默认）；\n" \
			+ "中 = 中等推理；强 = 更完整的推理（更慢）。只影响聊天，棋评不受影响。"
		GufengTheme.apply_seg_button(b, i == _think_level)
		b.pressed.connect(_on_think_pick.bind(i))
		seg.add_child(b)
		_think_buttons.append(b)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	dock.add_child(row)
	_chat_input = LineEdit.new()
	_chat_input.placeholder_text = "和 %s 说点什么…" % assistant_name
	_chat_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_input.custom_minimum_size = Vector2(0, 32)
	_chat_input.add_theme_font_size_override("font_size", 10)
	_chat_input.text_submitted.connect(func(_t: String): _submit_chat())
	row.add_child(_chat_input)
	_chat_send = Button.new()
	_chat_send.text = "发送"
	_chat_send.custom_minimum_size = Vector2(50, 32)
	GufengTheme.apply_seal_button(_chat_send, false)
	_chat_send.pressed.connect(_submit_chat)
	row.add_child(_chat_send)

## 初始化「航次手账」的三套色调：纸底取助手主色的极浅混合，印章 / 今天 / 好感尺取强调色。
## Azure 青蓝、Bordeaux 暗金、Snowink 雨青——同一套手账版式，三种对应的纸感。
func _init_journal_tone() -> void:
	_journal_accent = assistant_accent
	_journal_wash = Color(GufengTheme.PAPER.lerp(assistant_color, 0.10), 0.92)

## 构建「资料与日程」面板：资料箱说明、文件列表、日程区容器、状态行，
## 以及刷新 / 开始处理 / 收起和自动排班 / 归档 / 清理留档 / 复盘等操作按钮。
func _build_files() -> void:
	_files = PanelContainer.new()
	_files.name = "FilesPanel"
	# 左侧一条 4px 的「手账书脊」用当前助手的强调色，三种色调一眼可分。
	var shell: StyleBoxFlat = GufengTheme.compact_panel(8).duplicate()
	shell.border_width_left = 4
	shell.border_color = Color(_journal_accent, 0.52)
	_files.add_theme_stylebox_override("panel", shell)
	_files.mouse_filter = Control.MOUSE_FILTER_STOP
	_files.visible = false
	add_child(_files)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	_files.add_child(vb)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	vb.add_child(head)
	var title := Label.new()
	title.text = assistant_name + " · 航次手账"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_override("font", GufengTheme.display_font())
	title.add_theme_font_size_override("font_size", 15)
	title.add_theme_color_override("font_color", GufengTheme.INK)
	head.add_child(title)
	var close := Button.new()
	close.text = "×"
	close.custom_minimum_size = Vector2(24, 24)
	GufengTheme.apply_bare_button(close)
	close.pressed.connect(close_files)
	head.add_child(close)
	_files_close = close

	# —— 今日摘要（手账封面）：日期印章 + 今天几项 / 下一件 + 一条好感纸尺 ——
	var cover := PanelContainer.new()
	cover.add_theme_stylebox_override("panel", GufengTheme.paper_slip(_journal_wash, 5))
	vb.add_child(cover)
	_files_cover = cover
	var cover_row := HBoxContainer.new()
	cover_row.add_theme_constant_override("separation", 8)
	cover.add_child(cover_row)
	_files_today_num = Label.new()
	_files_today_num.text = "--"
	_files_today_num.custom_minimum_size = Vector2(32, 30)
	_files_today_num.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_files_today_num.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_files_today_num.add_theme_font_override("font", GufengTheme.display_font())
	_files_today_num.add_theme_font_size_override("font_size", 18)
	_files_today_num.add_theme_stylebox_override("normal", GufengTheme.seal_badge(_journal_accent))
	_files_today_num.add_theme_color_override("font_color", GufengTheme.ON_ACCENT)
	_files_today_num.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cover_row.add_child(_files_today_num)
	var cover_text := VBoxContainer.new()
	cover_text.add_theme_constant_override("separation", 0)
	cover_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cover_row.add_child(cover_text)
	_files_today_title = Label.new()
	_files_today_title.text = "今天"
	_files_today_title.add_theme_font_size_override("font_size", 9)
	_files_today_title.add_theme_color_override("font_color", GufengTheme.INK)
	cover_text.add_child(_files_today_title)
	# 第二行：今天几项 / 下一件 + 一条很细的好感纸尺（不额外占一行）。
	var sub_row := HBoxContainer.new()
	sub_row.add_theme_constant_override("separation", 4)
	cover_text.add_child(sub_row)
	_files_today_sub = Label.new()
	_files_today_sub.text = "正在整理日程…"
	_files_today_sub.clip_text = true
	_files_today_sub.max_lines_visible = 1
	_files_today_sub.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_files_today_sub.add_theme_font_size_override("font_size", 8)
	_files_today_sub.add_theme_color_override("font_color", Color(GufengTheme.INK_SOFT, 0.9))
	sub_row.add_child(_files_today_sub)
	_files_affinity_bar = ProgressBar.new()
	_files_affinity_bar.min_value = 0
	_files_affinity_bar.max_value = 100
	_files_affinity_bar.value = 0
	_files_affinity_bar.show_percentage = false
	_files_affinity_bar.custom_minimum_size = Vector2(34, 3)
	_files_affinity_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_files_affinity_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bar_bg := StyleBoxFlat.new()
	bar_bg.bg_color = Color(GufengTheme.INK, 0.08)
	bar_bg.set_corner_radius_all(2)
	var bar_fg := StyleBoxFlat.new()
	bar_fg.bg_color = Color(_journal_accent, 0.85)
	bar_fg.set_corner_radius_all(2)
	_files_affinity_bar.add_theme_stylebox_override("background", bar_bg)
	_files_affinity_bar.add_theme_stylebox_override("fill", bar_fg)
	sub_row.add_child(_files_affinity_bar)
	_files_affinity_text = Label.new()
	_files_affinity_text.text = "--"
	_files_affinity_text.add_theme_font_size_override("font_size", 8)
	_files_affinity_text.add_theme_color_override("font_color", Color(GufengTheme.INK_SOFT, 0.85))
	_files_affinity_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sub_row.add_child(_files_affinity_text)

	_files_folder = Label.new()
	_files_folder.text = "资料箱 · assistant_files/inbox"
	_files_folder.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# 自适应宽度，但保底 140：Label 的 autowrap 在 min 宽为 0 时会按 1px 排版（几百行高），
	# 反而把面板撑到几千像素、按钮全被挤出窗口；140 又能容纳窄窗口。
	_files_folder.custom_minimum_size = Vector2(140, 0)
	_files_folder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_files_folder.add_theme_font_size_override("font_size", 10)
	_files_folder.add_theme_color_override("font_color", GufengTheme.INK_SOFT)
	_files_folder.add_theme_stylebox_override("normal",
		GufengTheme.ledger_rule(Color(_journal_accent, 0.24)))
	vb.add_child(_files_folder)

	var hint := Label.new()
	hint.text = "把图片 / PDF / 文档放进资料箱，点「开始处理」；OCR 会按行列还原课程表，%s 再整理成日程。" % assistant_name
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size = Vector2(140, 0)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.add_theme_font_size_override("font_size", 10)
	hint.add_theme_color_override("font_color", Color(GufengTheme.INK_SOFT, 0.9))
	vb.add_child(hint)
	_files_help = hint

	_files_scroll = ScrollContainer.new()
	_files_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_files_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vb.add_child(_files_scroll)
	var log := VBoxContainer.new()
	log.custom_minimum_size = Vector2(0, 0)
	log.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	log.add_theme_constant_override("separation", 4)
	_files_scroll.add_child(log)

	var fh := Label.new()
	fh.text = "资料文件"
	fh.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fh.add_theme_font_size_override("font_size", 11)
	fh.add_theme_color_override("font_color", GufengTheme.INK)
	fh.add_theme_stylebox_override("normal",
		GufengTheme.ledger_rule(Color(_journal_accent, 0.40)))
	log.add_child(fh)
	_files_rows = VBoxContainer.new()
	_files_rows.add_theme_constant_override("separation", 3)
	log.add_child(_files_rows)

	_rule(log)
	var sh := Label.new()
	sh.text = "日程"
	sh.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sh.add_theme_font_size_override("font_size", 11)
	sh.add_theme_color_override("font_color", GufengTheme.INK)
	sh.add_theme_stylebox_override("normal",
		GufengTheme.ledger_rule(Color(_journal_accent, 0.40)))
	log.add_child(sh)
	_schedule_rows = VBoxContainer.new()
	_schedule_rows.add_theme_constant_override("separation", 3)
	log.add_child(_schedule_rows)

	_files_status = Label.new()
	_files_status.text = ""
	_files_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_files_status.custom_minimum_size = Vector2(140, 0)
	_files_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_files_status.add_theme_font_size_override("font_size", 10)
	_files_status.add_theme_color_override("font_color", GufengTheme.INK_SOFT)
	vb.add_child(_files_status)

	# 操作区用 GridContainer：宽面板一行，窄面板自动折成两列/两排，避免最小宽度把面板撑出视口。
	_files_bottom = GridContainer.new()
	_files_bottom.columns = 3
	_files_bottom.add_theme_constant_override("h_separation", 4)
	_files_bottom.add_theme_constant_override("v_separation", 4)
	_files_bottom.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(_files_bottom)
	_files_refresh = Button.new()
	_files_refresh.text = "刷新"
	_files_refresh.custom_minimum_size = Vector2(60, 28)
	GufengTheme.apply_button(_files_refresh)
	_files_refresh.pressed.connect(func(): files_refresh_requested.emit())
	_files_bottom.add_child(_files_refresh)
	_files_scan = Button.new()
	_files_scan.text = "开始处理"
	_files_scan.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_files_scan.custom_minimum_size = Vector2(84, 28)
	GufengTheme.apply_seal_button(_files_scan, false)
	_files_scan.pressed.connect(func(): files_scan_requested.emit())
	_files_bottom.add_child(_files_scan)
	# 底部始终可见的「收起」：窗口被限制 / 内嵌在编辑器小视口时，右上角的 × 可能够不到。
	var collapse := Button.new()
	collapse.text = "收起"
	collapse.custom_minimum_size = Vector2(60, 28)
	GufengTheme.apply_button(collapse)
	collapse.pressed.connect(close_files)
	_files_bottom.add_child(collapse)

	# 第二排：自动排班 / 留档 / 清理 / 复盘（窄面板折成 2×2）。
	_files_actions = GridContainer.new()
	_files_actions.columns = 4
	_files_actions.add_theme_constant_override("h_separation", 4)
	_files_actions.add_theme_constant_override("v_separation", 4)
	_files_actions.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(_files_actions)
	_files_auto_plan = Button.new()
	_files_auto_plan.text = "自动排班"
	_files_auto_plan.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_files_auto_plan.custom_minimum_size = Vector2(70, 26)
	GufengTheme.apply_button(_files_auto_plan)
	_files_auto_plan.pressed.connect(func(): files_auto_plan_requested.emit())
	_files_actions.add_child(_files_auto_plan)
	_files_archive = Button.new()
	_files_archive.text = "归档过期"
	_files_archive.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_files_archive.custom_minimum_size = Vector2(70, 26)
	GufengTheme.apply_button(_files_archive)
	_files_archive.pressed.connect(func(): files_archive_requested.emit())
	_files_actions.add_child(_files_archive)
	_files_cleanup = Button.new()
	_files_cleanup.text = "清理留档"
	_files_cleanup.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_files_cleanup.custom_minimum_size = Vector2(70, 26)
	GufengTheme.apply_button(_files_cleanup)
	_files_cleanup.pressed.connect(func(): files_cleanup_requested.emit())
	_files_actions.add_child(_files_cleanup)
	_files_review = Button.new()
	_files_review.text = "复盘"
	_files_review.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_files_review.custom_minimum_size = Vector2(70, 26)
	GufengTheme.apply_button(_files_review)
	_files_review.pressed.connect(func(): files_review_requested.emit())
	_files_actions.add_child(_files_review)

## 构建两张浮动卡片：右上角的事务提醒卡（由 show_reminder 驱动）与课表格子的悬停详情卡。
func _build_cards() -> void:
	# 事务提醒卡：到点时由 PetShell 调 show_reminder()；压在聊天 / 资料面板之上，12 秒后自动消失。
	_reminder = PanelContainer.new()
	_reminder.name = "ReminderCard"
	_reminder.add_theme_stylebox_override("panel", _card_style())
	_reminder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reminder.visible = false
	add_child(_reminder)
	var rv := VBoxContainer.new()
	rv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rv.add_theme_constant_override("separation", 2)
	var head := Label.new()
	head.text = "事务提醒"
	head.add_theme_font_size_override("font_size", 9)
	head.add_theme_color_override("font_color", _journal_accent)
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rv.add_child(head)
	_reminder_label = Label.new()
	_reminder_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_reminder_label.custom_minimum_size = Vector2(220, 0)
	_reminder_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_reminder_label.add_theme_font_size_override("font_size", 12)
	_reminder_label.add_theme_color_override("font_color", GufengTheme.INK)
	_reminder_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rv.add_child(_reminder_label)
	_reminder.add_child(rv)
	# 课表格子的悬停展开卡：完整显示课程名 / 教师 / 地点 / 时间 / 备注。
	_hover_card = PanelContainer.new()
	_hover_card.name = "HoverCard"
	_hover_card.add_theme_stylebox_override("panel", _card_style())
	_hover_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hover_card.visible = false
	add_child(_hover_card)
	_hover_label = Label.new()
	_hover_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hover_label.custom_minimum_size = Vector2(180, 0)
	_hover_label.add_theme_font_size_override("font_size", 10)
	_hover_label.add_theme_color_override("font_color", GufengTheme.INK)
	_hover_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hover_card.add_child(_hover_label)

## 生成浮动卡片样式：随主题明暗的底色、强调色细边、圆角与淡阴影。
func _card_style() -> StyleBoxFlat:
	# 用随主题明暗的 PANEL_BG，而不是永远浅色的 PAPER_WARM：
	# 深色主题下 INK 是浅色，浅底卡片会把悬停字整块吃掉（v5.0.0 修复）。
	var sb := GufengTheme.slip(GufengTheme.PANEL_BG, 9)
	sb.border_color = _journal_accent
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(10)
	sb.shadow_color = Color(0, 0, 0, 0.12)
	sb.shadow_size = 6
	return sb

## 显示事务提醒卡：空文本直接忽略，宽度按窗口收窄并置顶到最上层，
## 到 secs 秒（至少 2 秒）后由 _process 自动隐藏；PetShell 在定时事务到点时调用。
func show_reminder(text: String, secs := 12.0) -> void:
	if _reminder == null or _reminder_label == null:
		return
	var clean := str(text).strip_edges()
	if clean == "":
		return
	_reminder_label.text = clean
	var w := minf(320.0, maxf(200.0, size.x - MARGIN * 2.0))
	_reminder.custom_minimum_size = Vector2(w - 18.0, 0)
	_reminder_label.custom_minimum_size = Vector2(w - 36.0, 0)
	_reminder.visible = true
	_reminder.position = Vector2(MARGIN, 40.0)
	_reminder.size = Vector2(w, _reminder.get_combined_minimum_size().y)
	move_child(_reminder, get_child_count() - 1)
	_reminder_until = Time.get_ticks_msec() + int(maxf(2.0, secs) * 1000.0)

## 在 anchor 旁弹出悬停详情卡：把日程字典拼成标题 / 时间 / 分级 / 理由 / 教师 / 地点 / 备注；
## 放不下时翻到左侧并夹在窗口内，anchor 或标题为空则直接返回。
func _show_hover_card(anchor: Control, d: Dictionary) -> void:
	if _hover_card == null or _hover_label == null or anchor == null:
		return
	var title := str(d.get("title", "")).strip_edges()
	if title == "":
		return
	var lines: Array[String] = [title]
	var when := str(d.get("when_text", "")).strip_edges()
	if when != "":
		lines.append(when)
	var grade := _grade_text(d)
	if grade != "":
		lines.append("分级：%s" % grade)
	if str(d.get("owner", "")) == "azure" and str(d.get("plan_group", "")) != "":
		lines.append("这是 %s 自己排的复习；整组可以随时取消，不影响你的课程与约定。" % assistant_name)
	var reason := _reason_text(d)
	if reason != "":
		lines.append("排班理由：%s" % reason)
	var teacher := str(d.get("teacher", "")).strip_edges()
	var location := str(d.get("location", "")).strip_edges()
	if teacher != "":
		lines.append("教师：%s" % teacher)
	if location != "":
		lines.append("地点：%s" % location)
	var notes := str(d.get("notes", "")).strip_edges()
	if notes != "":
		lines.append(notes)
	_hover_label.text = "\n".join(lines)
	var w := minf(260.0, maxf(160.0, size.x - 32.0))
	_hover_label.custom_minimum_size = Vector2(w - 24.0, 0)
	_hover_card.custom_minimum_size = Vector2(w - 12.0, 0)
	_hover_card.visible = true
	_hover_card.reset_size()
	var card := _hover_card.get_combined_minimum_size()
	card.x = maxf(card.x, w)
	var gp := anchor.get_global_rect()
	var origin := get_global_rect().position
	var pos := gp.position - origin + Vector2(gp.size.x + 4.0, 0.0)
	if pos.x + card.x > size.x - 8.0:
		pos.x = maxf(8.0, gp.position.x - origin.x - card.x - 4.0)
	pos.y = clampf(pos.y, 8.0, maxf(8.0, size.y - card.y - 8.0))
	_hover_card.position = pos
	_hover_card.size = card
	move_child(_hover_card, get_child_count() - 1)

## 隐藏悬停详情卡；卡片尚未构建时为空操作。
func _hide_hover_card() -> void:
	if _hover_card != null:
		_hover_card.visible = false

## 发送聊天输入：去掉首尾空白，空文本或发送按钮禁用时忽略；
## 否则清空输入框、把用户消息追加到面板并发出 chat_submitted 交给 PetShell。
func _submit_chat() -> void:
	var text := _chat_input.text.strip_edges()
	if text == "" or _chat_send.disabled:
		return
	_chat_input.text = ""
	append_chat("user", text)
	chat_submitted.emit(text)

# ================= 尺寸 / 窗口 / 布局 =================

## 返回头像宽度：圆形头像必须用正方形容器，所以宽度直接等于当前 pet_height。
func _pet_width() -> float:
	# v4.2.7：圆形头像必须用正方形容器（否则 UV 圆会变成椭圆）。
	return float(pet_height)

## 圆形遮罩现在由 `GufengTheme.circle_mask_shader()` 统一提供（桌宠 / 选择页共用）。

## 计算桌宠态窗口尺寸：头像宽度加左右留白，并保证至少 240×280。
func _base_size() -> Vector2i:
	var pw := _pet_width()
	return Vector2i(maxi(240, int(round(pw)) + 32), maxi(280, pet_height + 110))

## 计算聊天面板展开时的窗口尺寸：在头像宽度之外再留出面板与边距。
func _chat_size() -> Vector2i:
	var pw := _pet_width()
	return Vector2i(maxi(450, int(round(pw)) + 280), maxi(470, pet_height + 120))

## 计算「资料与日程」面板展开时的窗口尺寸（至少 544×520）。
func _files_size() -> Vector2i:
	# 资料 / 日程单独用紧凑窗口（不再为了并排宠物撑到 700 宽）；关闭后宠物回来。
	return Vector2i(maxi(544, int(FILES_W) + 64), maxi(520, pet_height + 150))

## 计算头像在给定窗口尺寸内的矩形：平时居中，聊天 / 资料面板打开时靠右，竖直方向贴底。
func _pet_rect_for(win: Vector2i) -> Rect2:
	var pw := _pet_width()
	var x := (float(win.x) - pw) * 0.5
	if _chat_open or _files_open:
		x = float(win.x) - pw - MARGIN
	var y := float(win.y) - float(pet_height) - MARGIN
	return Rect2(Vector2(x, y), Vector2(pw, float(pet_height)))

## 改变窗口尺寸；keep_pet_anchor 为真时保持头像右下角不动，
## 再把窗口夹回可用屏幕区域并延迟重排布局（headless 下直接返回）。
func _apply_window_size(target: Vector2i, keep_pet_anchor := true) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var old_win := DisplayServer.window_get_size()
	var old_pet := _pet_rect_for(old_win)
	var old_br := DisplayServer.window_get_position() + Vector2i(
		int(round(old_pet.position.x + old_pet.size.x)),
		int(round(old_pet.position.y + old_pet.size.y)))
	DisplayServer.window_set_size(target)
	var new_pet := _pet_rect_for(target)
	var pos := DisplayServer.window_get_position()
	if keep_pet_anchor:
		pos = old_br - Vector2i(int(round(new_pet.position.x + new_pet.size.x)),
			int(round(new_pet.position.y + new_pet.size.y)))
	pos = _clamp_window_pos(pos, target)
	DisplayServer.window_set_position(pos)
	call_deferred("_layout")

## 把窗口位置夹进当前屏幕可用区域；win_size 为零时取当前窗口尺寸，返回夹紧后的坐标。
func _clamp_window_pos(pos: Vector2i, win_size := Vector2i.ZERO) -> Vector2i:
	var s := win_size if win_size.x > 0 else DisplayServer.window_get_size()
	var scr := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
	var max_x := scr.position.x + maxi(0, scr.size.x - s.x)
	var max_y := scr.position.y + maxi(0, scr.size.y - s.y)
	return Vector2i(clampi(pos.x, scr.position.x, max_x), clampi(pos.y, scr.position.y, max_y))

## 重排全部子控件：头像矩形、气泡、聊天 / 资料面板宽度，以及窄窗口下隐藏头像与副标题、
## 缩小按钮、折叠按钮列数等自适应处理，最后请求重绘。
func _layout() -> void:
	if _tex == null:
		return
	var s := size
	if s.x < 1.0 or s.y < 1.0:
		s = get_viewport_rect().size
	_pet_box = _pet_rect_for(Vector2i(int(s.x), int(s.y)))
	_pet_anchor.position = _pet_box.position
	_pet_anchor.size = _pet_box.size
	if _bubble != null:
		_bubble.visible = _bubble.visible and not _chat_open and not _files_open
		if _bubble.visible:
			_relayout_bubble()
	if _chat != null:
		# 聊天面板也跟着视口收窄；窄窗口下仍然保留关闭入口。
		var cw := minf(CHAT_W, maxf(180.0, s.x - MARGIN * 2.0))
		_chat.position = Vector2(MARGIN, MARGIN)
		_chat.size = Vector2(cw, maxf(80.0, s.y - MARGIN * 2.0))
		_chat.visible = _chat_open
		# v4.4.0：窄窗优先保住输入与发送；头像 / 副标题 / “思考”两个字让位。
		var tight := cw < 250.0
		if _chat_avatar != null:
			_chat_avatar.visible = cw >= 230.0
		if _chat_sub != null:
			_chat_sub.visible = cw >= 230.0
		if _chat_title != null:
			_chat_title.add_theme_font_size_override("font_size",
				12 if cw < 210.0 else (14 if cw < 260.0 else 16))
		if _prebuilt_check != null:
			_prebuilt_check.text = "" if tight else "预制音"
			_prebuilt_check.add_theme_font_size_override("font_size", 9 if tight else 10)
		if _think_label != null:
			_think_label.visible = not tight
		for b in _think_buttons:
			b.custom_minimum_size = Vector2(21 if tight else 25, 22)
			b.add_theme_font_size_override("font_size", 9 if tight else 10)
		if _chat_send != null:
			_chat_send.custom_minimum_size = Vector2(44 if tight else 50, 32)
		if _chat_input != null:
			# 窄窗不把助手名塞进输入框：占位提示的文字宽度会撑高整块面板的最小宽度。
			_chat_input.placeholder_text = ("说点什么…" if cw < 260.0
				else "和 %s 说点什么…" % assistant_name)
		if _chat_log != null:
			_chat_log.custom_minimum_size = Vector2(maxf(120.0, cw - 34.0), 0)
	if _files != null:
		# 面板宽度跟着**实际视口**走：小屏 / 内嵌窗口也不把关闭按钮挤出屏幕。
		var fw := minf(FILES_W, maxf(200.0, s.x - MARGIN * 2.0))
		# 窄面板把操作按钮折成两列，宽面板保持一行；避免按钮的最小宽度把面板撑出视口。
		if _files_actions != null:
			_files_actions.columns = 4 if fw >= 360.0 else 2
		if _files_bottom != null:
			_files_bottom.columns = 3 if fw >= 260.0 else 2
		# 极窄 / 矮的窗口里先让位给日程与底部按钮：手账封面与操作提示不占高度。
		if _files_cover != null:
			_files_cover.visible = s.y >= 360.0
		if _files_help != null:
			_files_help.visible = s.y >= 360.0
		_files.position = Vector2(MARGIN, MARGIN)
		_files.size = Vector2(fw, maxf(160.0, s.y - MARGIN * 2.0))
		_files.visible = _files_open
		# 面板占满宽度时宠物会从半透明面板后面透出来：位置不够就把宠物藏起来。
		if _pet_anchor != null:
			var panel_w := 0.0
			if _files_open:
				panel_w = _files.size.x
			elif _chat_open:
				panel_w = CHAT_W
			var need := MARGIN * 3.0 + panel_w + _pet_width()
			_pet_anchor.visible = not ((_files_open or _chat_open) and s.x < need)
	queue_redraw()

## 修改头像高度（夹在 96~360）：保持头像右下角不动地调整窗口尺寸与位置并保存位置。
## 右键菜单选择尺寸预设时调用。
func set_pet_height(h: int) -> void:
	var nh := clampi(h, 96, 360)
	if nh == pet_height:
		return
	var old_win := DisplayServer.window_get_size()
	var old_pet := _pet_rect_for(old_win)
	var old_br := DisplayServer.window_get_position() + Vector2i(
		int(round(old_pet.position.x + old_pet.size.x)),
		int(round(old_pet.position.y + old_pet.size.y)))
	pet_height = nh
	var target := _files_size() if _files_open else (_chat_size() if _chat_open else _base_size())
	DisplayServer.window_set_size(target)
	var new_pet := _pet_rect_for(target)
	var pos := old_br - Vector2i(int(round(new_pet.position.x + new_pet.size.x)),
		int(round(new_pet.position.y + new_pet.size.y)))
	DisplayServer.window_set_position(_clamp_window_pos(pos, target))
	call_deferred("_layout")
	save_position()

## 选择尺寸预设的回调：应用新高度后发出 size_selected，交给 PetShell 写回配置。
func _on_size_pick(h: int) -> void:
	set_pet_height(h)
	size_selected.emit(pet_height)

## 打开聊天面板：先收起资料面板与菜单，切到聊天窗口尺寸、聚焦输入框并发出 chat_opened；
## 已打开时直接返回。
func open_chat() -> void:
	if _chat_open:
		return
	if _files_open:
		close_files()
	_chat_open = true
	_menu.visible = false
	_menu_open = false
	_bubble.visible = false
	_apply_window_size(_chat_size(), true)
	_layout()
	_chat.visible = true
	_chat_input.grab_focus()
	chat_opened.emit()

## 关闭聊天面板：恢复桌宠窗口尺寸并发出 chat_closed；未打开时直接返回。
func close_chat() -> void:
	if not _chat_open:
		return
	_chat_open = false
	_chat.visible = false
	_apply_window_size(_base_size(), true)
	_layout()
	chat_closed.emit()

## 返回聊天面板当前是否展开。
func is_chat_open() -> bool:
	return _chat_open

# ================= 资料与日程 =================

## 打开资料与日程面板：先关掉聊天、收起菜单，重置为当前月 / 当前周后切换窗口尺寸，
## 重新渲染日程并发出 files_opened；已打开时直接返回。
func open_files() -> void:
	if _files_open:
		return
	if _chat_open:
		close_chat()
	_files_open = true
	_menu.visible = false
	_menu_open = false
	_bubble.visible = false
	# 每次打开都回到当前月 / 当前周：用户上次翻到十二月，不该成为这次打开的第一眼。
	_schedule_view = "month"
	_calendar_month = ""
	_week_start = ""
	_apply_window_size(_files_size(), true)
	_layout()
	_render_schedule()
	_files.visible = true
	files_opened.emit()

## 关闭资料与日程面板：隐藏悬停卡、恢复桌宠窗口尺寸并发出 files_closed；未打开时直接返回。
func close_files() -> void:
	if not _files_open:
		return
	_files_open = false
	_files.visible = false
	_hide_hover_card()
	_apply_window_size(_base_size(), true)
	_layout()
	files_closed.emit()

## 返回资料与日程面板当前是否展开。
func is_files_open() -> bool:
	return _files_open

## 未处理按键回调：收到 ui_cancel（Esc）时按资料面板 → 聊天面板 → 菜单的顺序关闭，
## 并标记事件已处理；其余按键不拦截。
func _unhandled_key_input(event: InputEvent) -> void:
	# Esc 也能收起面板：鼠标点不到右上角 / 底部按钮时还有键盘出口。
	if event != null and event.is_action_pressed("ui_cancel"):
		if _files_open:
			close_files()
			get_viewport().set_input_as_handled()
		elif _chat_open:
			close_chat()
			get_viewport().set_input_as_handled()
		elif _menu_open:
			close_menu()
			get_viewport().set_input_as_handled()

## 刷新资料箱信息：更新文件夹文案并重建文件列表（名称加可选错误信息），
## 空列表显示占位提示；PetShell 拉取资料目录后调用。
func set_files_info(folder: String, files: Array) -> void:
	if _files_folder != null:
		_files_folder.text = "资料箱：" + str(folder)
	if _files_rows == null:
		return
	for c in _files_rows.get_children():
		c.queue_free()
	if files.is_empty():
		_files_rows.add_child(_files_hint("（资料箱还是空的，放些图片 / PDF / 文档进来）"))
		return
	for it in files:
		if typeof(it) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = it
		var name := str(d.get("name", "")).strip_edges()
		if name == "":
			continue
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		var lbl := Label.new()
		lbl.text = "· " + name
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
		lbl.custom_minimum_size = Vector2(120, 0)
		lbl.add_theme_font_size_override("font_size", 10)
		lbl.add_theme_color_override("font_color", GufengTheme.INK)
		var err := str(d.get("error", "")).strip_edges()
		if err != "":
			lbl.text += "（%s）" % err
			lbl.add_theme_color_override("font_color", GufengTheme.CINNABAR)
		row.add_child(lbl)
		_files_rows.add_child(row)

## 接收日程数组：过滤非字典项与空标题后缓存到 _schedule_items，并立即重绘日程视图。
func set_schedule_items(items: Array) -> void:
	_schedule_items = []
	for it in items:
		if typeof(it) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = it
		if str(d.get("title", "")).strip_edges() == "":
			continue
		_schedule_items.append(d)
	_render_schedule()

## 视图切换：月历（默认）/ 周表。数据只存一份，切换只重画。
func show_month() -> void:
	_schedule_view = "month"
	_render_schedule()
	call_deferred("_reset_schedule_scroll")

## 点某天 → 打开那一周（周一为起点）。
func show_week_for_date(date: String) -> void:
	var ds := str(date).strip_edges()
	if ds.length() < 10:
		ds = _today_key()
	var unix := _date_unix(ds.substr(0, 10))
	if unix <= 0:
		return
	_week_start = Time.get_date_string_from_unix_time(unix - _weekday_index(unix) * 86400)
	_calendar_month = _week_start.substr(0, 7)
	_schedule_view = "week"
	_render_schedule()
	call_deferred("_reset_schedule_scroll")

## 重建日程区：清掉旧视图与悬停卡，把条目按「有星期且有起始节」分成课程与普通日程，
## 再按当前视图分派到月历或周表；无条目时显示占位提示。
func _render_schedule() -> void:
	if _schedule_rows == null:
		return
	_hide_hover_card()
	# 先 remove 再 queue_free：切月 / 切周时旧视图不会和新视图叠在同一帧里。
	for c in _schedule_rows.get_children():
		_schedule_rows.remove_child(c)
		c.queue_free()
	_schedule_table = null
	_schedule_agenda = null
	_timetable = {}
	_calendar_grid = null
	_calendar_title = null
	_week_title = null
	if _schedule_items.is_empty():
		_schedule_rows.add_child(_files_hint("（还没有整理出日程）"))
		_update_day_cover([], [])
		return
	var courses: Array = []
	var plain: Array = []
	for d in _schedule_items:
		var wd := int(d.get("weekday", -1))
		var p0 := int(d.get("period_start", 0))
		if wd >= 0 and wd < 7 and p0 >= 1 and p0 <= TABLE_PERIODS:
			courses.append(d)
		else:
			plain.append(d)
	if _schedule_view == "week":
		_render_week(courses, plain)
	else:
		_render_month(courses, plain)
	_update_day_cover(courses, plain)

## 刷新手账封面：今日日期印章 + 今天几项 / 下一件；数据只从已收到的日程派生。
func _update_day_cover(courses: Array, plain: Array) -> void:
	if _files_today_num == null:
		return
	var today := _today_key()
	var unix := _date_unix(today)
	if unix <= 0:
		unix = int(Time.get_unix_time_from_system())
	var dd := Time.get_datetime_dict_from_unix_time(unix)
	_files_today_num.text = str(int(dd.get("day", 0)))
	var wd: String = ["一", "二", "三", "四", "五", "六", "日"][clampi(_weekday_index(unix), 0, 6)]
	_files_today_title.text = "%d月%d日 · 周%s" % [
		int(dd.get("month", 0)), int(dd.get("day", 0)), wd]
	var items := _day_items(today, courses, plain)
	if items.is_empty():
		_files_today_sub.text = "今天没有安排，留一点空给自己"
		return
	var now_min := _now_minutes()
	var next_text := ""
	for it in items:
		var d: Dictionary = it
		var m := _item_start_minutes(d)
		if m >= now_min:
			next_text = " · 下一件 %s %s" % [_item_clock(d),
				str(d.get("title", "")).strip_edges()]
			break
	_files_today_sub.text = "今日 %d 项%s" % [items.size(), next_text]

## 当前本地时间的分钟数（0~1439），用于「下一件」判断。
func _now_minutes() -> int:
	var t := Time.get_time_dict_from_system()
	return int(t.get("hour", 0)) * 60 + int(t.get("minute", 0))

## 回填好感（0~1）：手账封面上的细纸尺与文字；未知时保持「好感 --」。
func set_affinity(value: float) -> void:
	_affinity = clampf(value, 0.0, 1.0)
	if _files_affinity_bar != null:
		_files_affinity_bar.value = round(_affinity * 100.0)
	if _files_affinity_text != null:
		_files_affinity_text.text = str(int(round(_affinity * 100.0)))

# ================= 日期工具 =================

## 把 "YYYY-MM-DD" 转成当天 00:00 的 Unix 时间戳；不足 10 位返回 0。
func _date_unix(date: String) -> int:
	var ds := str(date).strip_edges()
	if ds.length() < 10:
		return 0
	return int(Time.get_unix_time_from_datetime_string(ds.substr(0, 10) + "T00:00:00"))

## 返回系统当天的 "YYYY-MM-DD" 字符串。
func _today_key() -> String:
	return Time.get_date_string_from_system()

## 返回给定时间戳是本周第几天（0 = 周一，6 = 周日）。
func _weekday_index(unix: int) -> int:
	var dd := Time.get_datetime_dict_from_unix_time(int(unix))
	return (int(dd.get("weekday", 0)) + 6) % 7

## 取条目所属日期：优先 date 字段，其次 start_ts；都没有返回空串。
func _item_date_key(d: Dictionary) -> String:
	"""条目所属日期：优先库里的 date，其次 start_ts；没有日期返回空串。"""
	var date := str(d.get("date", "")).strip_edges()
	if date.length() >= 10:
		return date.substr(0, 10)
	var ts := float(d.get("start_ts", 0.0))
	if ts > 0.0:
		return Time.get_date_string_from_unix_time(int(ts))
	return ""

## 返回月历当前月份 "YYYY-MM"；未设置时用今天所在月份。
func _month_key() -> String:
	if _calendar_month.length() >= 7:
		return _calendar_month.substr(0, 7)
	return _today_key().substr(0, 7)

## 返回周视图起点的周一日期 "YYYY-MM-DD"；未设置时由今天回推到本周一。
func _week_start_key() -> String:
	if _week_start.length() >= 10:
		return _week_start.substr(0, 10)
	var today := _today_key()
	var unix := _date_unix(today)
	if unix <= 0:
		return today
	return Time.get_date_string_from_unix_time(unix - _weekday_index(unix) * 86400)

## 判断某日期是否落在当前选中的那一周内（周一为起点）。
func _week_contains_date(date: String) -> bool:
	var d := _date_unix(date)
	var ws := _date_unix(_week_start_key())
	return d > 0 and ws > 0 and d >= ws and d < ws + 7 * 86400

## 当前这一周是否包含某天（周一为起点）；月历里「只有星期没有日期」的条目只在本周显示。
func _current_week_contains(date: String) -> bool:
	var today := _today_key()
	var ws := _date_unix(today)
	if ws <= 0:
		return false
	ws -= _weekday_index(ws) * 86400
	var d := _date_unix(date)
	return d > 0 and d >= ws and d < ws + 7 * 86400

## 判断条目是否属于当前选中周：有日期按日期判断；
## 只有星期没有日期的条目只在当前周显示。
func _item_in_week(d: Dictionary) -> bool:
	var key := _item_date_key(d)
	if key != "":
		return _week_contains_date(key)
	# 只有星期 / 没有日期的条目不再每周重复，先只在当前周显示。
	return _weekday_from_item(d) >= 0 and _week_contains_date(_today_key())

## 判断课程是否属于当前选中周：有日期按日期判断，无日期的旧条目只在当前周显示。
func _course_in_week(d: Dictionary) -> bool:
	"""基底课表只显示它所属的那一周；没有日期的旧条目先只在本周显示。"""
	var key := _item_date_key(d)
	if key != "":
		return _week_contains_date(key)
	return _weekday_from_item(d) >= 0 and _week_contains_date(_today_key())

## 判断条目是否为课程：kind 为 course、带 period，或 period_start 不小于 1。
func _is_course(d: Dictionary) -> bool:
	return str(d.get("kind", "")) == "course" or str(d.get("period", "")) != "" \
		or int(d.get("period_start", 0)) >= 1

## 由起始节次查标准开始时间（分钟）；节次越界返回 -1。
func _period_minutes(d: Dictionary) -> int:
	var p := int(d.get("period_start", 0))
	if p >= 1 and p <= PERIOD_START_MIN.size():
		return int(PERIOD_START_MIN[p - 1])
	return -1

## 取条目的 "HH:MM"：优先 start_time，其次起始节标准时间，最后从 when_text 解析；
## 都取不到返回空串。
func _item_clock(d: Dictionary) -> String:
	var t := str(d.get("start_time", "")).strip_edges()
	if t != "":
		return t
	var m := _period_minutes(d)
	if m < 0:
		m = _item_start_minutes(d)
	if m < 0:
		return ""
	return "%02d:%02d" % [int(m / 60.0), m % 60]

## 返回条目排序用的开始分钟：优先 start_time / when_text，其次节次；
## 都没有时返回很大的值排到末尾。
func _item_sort_minutes(d: Dictionary) -> int:
	var m := _item_start_minutes(d)
	if m >= 0:
		return m
	m = _period_minutes(d)
	return m if m >= 0 else 1 << 30

## 供 sort_custom 使用的比较函数：按开始分钟升序。
func _sort_schedule_items(a: Dictionary, b: Dictionary) -> bool:
	return _item_sort_minutes(a) < _item_sort_minutes(b)

## 把时间戳格式化为「M月D日」。
func _month_day(unix: int) -> String:
	var dd := Time.get_datetime_dict_from_unix_time(int(unix))
	return "%d月%d日" % [int(dd.get("month", 0)), int(dd.get("day", 0))]

## 把 "YYYY-MM-DD" 格式化为「M月D日 周X」；不足 10 位原样返回。
func _friendly_date(date: String) -> String:
	if date.length() < 10:
		return date
	return "%s %s" % [_month_day(_date_unix(date)),
		["周一", "周二", "周三", "周四", "周五", "周六", "周日"][
			_weekday_index(_date_unix(date))]]

# ================= 月历 =================

## 绘制月历视图：月份翻页栏、星期表头、42 个日格（今天高亮），
## 再列出本月日程与待安排清单。
func _render_month(courses: Array, plain: Array) -> void:
	var month := _month_key()
	# 翻页栏装进一张纸签：像手账页顶的月份贴条。
	var bar_wrap := PanelContainer.new()
	bar_wrap.add_theme_stylebox_override("panel",
		GufengTheme.paper_slip(Color(_journal_wash, 0.78), 4))
	_schedule_rows.add_child(bar_wrap)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 3)
	bar_wrap.add_child(bar)
	bar.add_child(_nav_button("‹‹", func(): _shift_month(-12)))
	bar.add_child(_nav_button("‹", func(): _shift_month(-1)))
	var title := Label.new()
	title.text = "%s 年 %s 月" % [month.substr(0, 4), month.substr(5, 2)]
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", GufengTheme.display_font())
	title.add_theme_font_size_override("font_size", 12)
	title.add_theme_color_override("font_color", GufengTheme.INK)
	title.custom_minimum_size = Vector2(90, 0)
	bar.add_child(title)
	_calendar_title = title
	bar.add_child(_nav_button("›", func(): _shift_month(1)))
	bar.add_child(_nav_button("››", func(): _shift_month(12)))
	var this_week := _compact_button("本周")
	this_week.pressed.connect(_open_current_week)
	bar.add_child(this_week)

	_schedule_rows.add_child(_files_hint("点某一天打开那一周；课程只显示在它的日期上。"))

	var heads := GridContainer.new()
	heads.columns = 7
	heads.add_theme_constant_override("h_separation", 2)
	heads.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var names := ["一", "二", "三", "四", "五", "六", "日"]
	for i in range(7):
		var lbl := Label.new()
		lbl.text = "周" + names[i]
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.add_theme_font_size_override("font_size", 9)
		# 周末用强调色小字，像潮汐表里单独标出来的一列。
		lbl.add_theme_color_override("font_color",
			Color(_journal_accent, 0.90) if i >= 5 else GufengTheme.INK_SOFT)
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		heads.add_child(lbl)
	_schedule_rows.add_child(heads)
	var head_rule := ColorRect.new()
	head_rule.color = Color(_journal_accent, 0.32)
	head_rule.custom_minimum_size = Vector2(0, 1)
	head_rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_schedule_rows.add_child(head_rule)

	var grid := GridContainer.new()
	grid.columns = 7
	grid.add_theme_constant_override("h_separation", 2)
	grid.add_theme_constant_override("v_separation", 2)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_calendar_grid = grid
	_schedule_rows.add_child(grid)
	var first_unix := _date_unix(month + "-01")
	var start_unix := first_unix - _weekday_index(first_unix) * 86400
	var today := _today_key()
	for i in range(42):
		var unix := start_unix + i * 86400
		var date := Time.get_date_string_from_unix_time(unix)
		grid.add_child(_calendar_cell(date, _day_items(date, courses, plain),
			date.begins_with(month), date == today))

	var month_items: Array = []
	for d in plain:
		var key := _item_date_key(d)
		if key != "" and key.begins_with(month):
			month_items.append(d)
	month_items.sort_custom(_sort_schedule_items)
	if not month_items.is_empty():
		_build_agenda(month_items, "本月日程")
	var undated := _undated_items(plain)
	if not undated.is_empty():
		_build_agenda(undated, "待安排")
	if month_items.is_empty() and undated.is_empty() and courses.is_empty():
		_schedule_rows.add_child(_files_hint("本月还没有日程；点日期打开那一周。"))

## 构建月历中的一个日格：底色随是否本月、今天加粗描边，最多显示两行条目（约定优先于课程），
## 超出显示「+N」，并挂上悬停、移出与点击进入周视图的事件。
func _calendar_cell(date: String, entries: Array, in_month: bool, is_today: bool) -> PanelContainer:
	var cell := PanelContainer.new()
	cell.custom_minimum_size = Vector2(0, 50)
	cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cell.mouse_filter = Control.MOUSE_FILTER_STOP
	# 手账潮汐格：本月浅纸、非本月淡化；今天用琥珀描边 + 一枚日期小印章。
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(GufengTheme.PANEL_SOFT, 0.55 if in_month else 0.18)
	sb.border_color = Color(_journal_accent, 0.88) if is_today else Color(GufengTheme.BORDER_SOFT, 0.5)
	sb.set_border_width_all(2 if is_today else 1)
	sb.set_corner_radius_all(3)
	sb.content_margin_left = 3
	sb.content_margin_right = 3
	sb.content_margin_top = 1
	sb.content_margin_bottom = 2
	cell.add_theme_stylebox_override("panel", sb)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 0)
	cell.add_child(vb)
	# 日期行：普通日子是右对齐小字；今天在右上角盖一枚实心小印章。
	var num_row := HBoxContainer.new()
	num_row.add_theme_constant_override("separation", 0)
	num_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(num_row)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	num_row.add_child(spacer)
	var num := Label.new()
	num.text = str(int(date.substr(8, 2)))
	num.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	num.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	num.custom_minimum_size = Vector2(0 if not is_today else 16, 12)
	num.add_theme_font_size_override("font_size", 8 if is_today else 9)
	if is_today:
		num.add_theme_stylebox_override("normal", GufengTheme.seal_badge(_journal_accent))
		num.add_theme_color_override("font_color", GufengTheme.ON_ACCENT)
	else:
		num.add_theme_color_override("font_color",
			GufengTheme.INK if in_month else Color(GufengTheme.INK_SOFT, 0.4))
	num.mouse_filter = Control.MOUSE_FILTER_IGNORE
	num_row.add_child(num)
	# 日期下的账本细线：把「日」和「这天的条目」分开。
	var rule := ColorRect.new()
	rule.color = Color(GufengTheme.INK, 0.10)
	rule.custom_minimum_size = Vector2(0, 1)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(rule)
	# 日格只有两行：先显示约定 / 事务，再显示课程（v4.2.6）——
	# 否则一个满课的工作日里，刚记进日程的会议会被课程挤进「+N」。
	var ordered: Array = []
	for d in entries:
		if not _is_course(d):
			ordered.append(d)
	for d in entries:
		if _is_course(d):
			ordered.append(d)
	var shown := 0
	for d in ordered:
		if shown >= 2:
			break
		var lbl := Label.new()
		var t := _item_clock(d)
		lbl.text = (t + " " + str(d.get("title", ""))) if t != "" else "· " + str(d.get("title", ""))
		lbl.clip_text = true
		lbl.max_lines_visible = 1
		lbl.add_theme_font_size_override("font_size", 8)
		lbl.add_theme_color_override("font_color",
			GufengTheme.INK if in_month and not _is_course(d) else GufengTheme.INK_SOFT)
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vb.add_child(lbl)
		shown += 1
	if entries.size() > shown:
		var more := Label.new()
		more.text = "+%d" % (entries.size() - shown)
		more.add_theme_font_size_override("font_size", 8)
		more.add_theme_color_override("font_color", Color(GufengTheme.INK_SOFT, 0.8))
		more.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vb.add_child(more)
	cell.set_meta("calendar_date", date)
	cell.mouse_entered.connect(func(): _show_day_hover(cell, date, entries))
	cell.mouse_exited.connect(_hide_hover_card)
	cell.gui_input.connect(_on_calendar_cell_input.bind(date))
	return cell

## 收集某天要显示的条目：日期匹配的，或无日期但星期匹配且只在本周显示的；
## 结果按开始时间排序返回。
func _day_items(date: String, courses: Array, plain: Array) -> Array:
	var wd := _weekday_index(_date_unix(date))
	var out: Array = []
	for d in courses:
		var key := _item_date_key(d)
		if key == date:
			out.append(d)
		elif key == "" and _weekday_from_item(d) == wd and _current_week_contains(date):
			out.append(d)
	for d in plain:
		var key := _item_date_key(d)
		if key == date:
			out.append(d)
		elif key == "" and _weekday_from_item(d) == wd and _current_week_contains(date):
			out.append(d)
	out.sort_custom(_sort_schedule_items)
	return out

## 从条目里筛出既没有日期也没有星期的「待安排」项，并按开始时间排序返回。
func _undated_items(items: Array) -> Array:
	var out: Array = []
	for d in items:
		if typeof(d) != TYPE_DICTIONARY:
			continue
		if _item_date_key(d) == "" and _weekday_from_item(d) < 0:
			out.append(d)
	out.sort_custom(_sort_schedule_items)
	return out

## 月历日格的鼠标输入：左键按下时打开该日所在周，并标记事件已处理。
func _on_calendar_cell_input(event: InputEvent, date: String) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			show_week_for_date(date)
			accept_event()

## 悬停某一天时，把当天条目拼成多行详情，交给 _show_hover_card 在日格旁弹出。
func _show_day_hover(anchor: Control, date: String, entries: Array) -> void:
	var lines: Array[String] = []
	for d in entries:
		var t := _item_clock(d)
		var title := str(d.get("title", "")).strip_edges()
		var loc := str(d.get("location", "")).strip_edges()
		var line := (t + " " if t != "" else "") + title
		if loc != "":
			line += " · " + loc
		lines.append(line)
	var info := {
		"title": _friendly_date(date),
		"when_text": "点一下打开这一周",
		"grade": "day",
		"notes": "\n".join(lines) if not lines.is_empty() else "（这一天没有日程）",
	}
	_show_hover_card(anchor, info)

## 生成一个紧凑的翻页按钮（26×22），把 cb 连到 pressed 后返回。
func _nav_button(text: String, cb: Callable) -> Button:
	var b := _compact_button(text)
	b.custom_minimum_size = Vector2(26, 22)
	b.pressed.connect(cb)
	return b

## 按月翻页 delta 个月（跨年自动进位），切回月历视图重绘并滚回顶部。
func _shift_month(delta: int) -> void:
	var month := _month_key()
	var year := int(month.substr(0, 4))
	var idx := int(month.substr(5, 2)) - 1 + delta
	year += int(floor(float(idx) / 12.0))
	idx = ((idx % 12) + 12) % 12
	_calendar_month = "%04d-%02d" % [year, idx + 1]
	_schedule_view = "month"
	_render_schedule()
	call_deferred("_reset_schedule_scroll")

## 跳到当前这一周：清空月份与周起点的手选状态，切到周视图重绘并滚回顶部。
func _open_current_week() -> void:
	_week_start = ""
	_calendar_month = ""
	_schedule_view = "week"
	_render_schedule()
	call_deferred("_reset_schedule_scroll")

## 按周翻页 delta 周：更新 _week_start 与所属月份后重绘并滚回顶部；日期非法时直接返回。
func _shift_week(delta: int) -> void:
	var ws := _week_start_key()
	var unix := _date_unix(ws)
	if unix <= 0:
		return
	_week_start = Time.get_date_string_from_unix_time(unix + delta * 7 * 86400)
	_calendar_month = _week_start.substr(0, 7)
	_render_schedule()
	call_deferred("_reset_schedule_scroll")

# ================= 周表 =================

## 绘制周视图：只收属于这一周的课程（去重）与定时约定，生成翻周 / 回月历按钮、
## 本周清单与课表网格；没有内容时显示占位提示。
func _render_week(courses: Array, plain: Array) -> void:
	# 基底课表不再每周套同一张：只收日期落在选中周的课程（无日期的旧条目只在当前周显示）。
	var week_courses: Array = []
	for c in courses:
		if _course_in_week(c):
			week_courses.append(c)
	week_courses = _dedupe_courses(week_courses)
	# 翻周栏同样是一张纸签，和月历页保持一致的手账语汇。
	var bar_wrap := PanelContainer.new()
	bar_wrap.add_theme_stylebox_override("panel",
		GufengTheme.paper_slip(Color(_journal_wash, 0.78), 4))
	_schedule_rows.add_child(bar_wrap)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 3)
	bar_wrap.add_child(bar)
	bar.add_child(_nav_button("‹", func(): _shift_week(-1)))
	var title := Label.new()
	title.text = _week_title_text()
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", GufengTheme.display_font())
	title.add_theme_font_size_override("font_size", 11)
	title.add_theme_color_override("font_color", GufengTheme.INK)
	title.custom_minimum_size = Vector2(90, 0)
	bar.add_child(title)
	_week_title = title
	bar.add_child(_nav_button("›", func(): _shift_week(1)))
	var month_btn := _compact_button("月历")
	month_btn.pressed.connect(show_month)
	bar.add_child(month_btn)
	var this_btn := _compact_button("本周")
	this_btn.pressed.connect(_open_current_week)
	bar.add_child(this_btn)
	_schedule_rows.add_child(_files_hint("课程只显示所属周；定时约定只显示这一周。"))

	var timed: Array = []
	var week_plain: Array = []
	for d in plain:
		if _item_in_week(d):
			week_plain.append(d)
			var ev := _event_block(d)
			if not ev.is_empty():
				timed.append(ev)
	timed = _dedupe_events(timed)
	week_plain.sort_custom(_sort_schedule_items)
	if not week_plain.is_empty():
		_build_agenda(week_plain, "本周日程")
	var undated := _undated_items(plain)
	if not undated.is_empty():
		_build_agenda(undated, "待安排")
	if week_courses.is_empty() and timed.is_empty():
		_schedule_rows.add_child(_files_hint("本周没有课程或定时约定；可以切到月历看其他周。"))
		return
	_build_timetable(week_courses, timed)

## 返回周标题「M月D日 - M月D日」；起点日期非法时返回「本周」。
func _week_title_text() -> String:
	var ws := _date_unix(_week_start_key())
	if ws <= 0:
		return "本周"
	return "%s - %s" % [_month_day(ws), _month_day(ws + 6 * 86400)]

## 切月 / 切周后把资料面板滚回顶部；滚动容器为空时忽略。
func _reset_schedule_scroll() -> void:
	"""切月 / 切周后回到顶部：否则用户从月历下半屏点进来，会看不见周标题与表头。"""
	if _files_scroll != null:
		_files_scroll.scroll_vertical = 0

## 按「日期 + 星期 + 起始节 + 标题」去重同一周的课程，再按日期、星期、节次排序返回。
func _dedupe_courses(courses: Array) -> Array:
	"""同一周的同一门课：按「日期 + 星期 + 起始节 + 标题」去重（不再跨周合并）。"""
	var map := {}
	for it in courses:
		var d: Dictionary = it
		var key := "%s|%d|%d|%s" % [str(d.get("date", "")),
			int(d.get("weekday", -1)), int(d.get("period_start", 0)),
			str(d.get("title", ""))]
		if not map.has(key):
			map[key] = d
	var out: Array = []
	for k in map.keys():
		out.append(map[k])
	out.sort_custom(func(a, b):
		var da := str(a.get("date", ""))
		var db := str(b.get("date", ""))
		if da != db:
			return da < db
		if int(a.get("weekday", 0)) != int(b.get("weekday", 0)):
			return int(a.get("weekday", 0)) < int(b.get("weekday", 0))
		return int(a.get("period_start", 0)) < int(b.get("period_start", 0)))
	return out

## 取条目星期（0 = 周一）：优先 weekday 字段，其次由 date 或 start_ts 推算；
## 取不到返回 -1。
func _weekday_from_item(d: Dictionary) -> int:
	"""优先用库里的 weekday；没有就从 date / start_ts 推（0=周一）。"""
	var wd := int(d.get("weekday", -1))
	if wd >= 0 and wd < 7:
		return wd
	var date := str(d.get("date", "")).strip_edges()
	if date.length() >= 10:
		var unix := int(Time.get_unix_time_from_datetime_string(date.substr(0, 10) + "T00:00:00"))
		if unix > 0:
			var dd := Time.get_datetime_dict_from_unix_time(unix)
			return (int(dd.get("weekday", 0)) + 6) % 7
	var ts := float(d.get("start_ts", 0.0))
	if ts > 0.0:
		var dd2 := Time.get_datetime_dict_from_unix_time(int(ts))
		return (int(dd2.get("weekday", 0)) + 6) % 7
	return -1

## 从文本里解析「H:MM」并换算成分钟；解析不到或时分越界返回 -1。
func _clock_minutes(text: String) -> int:
	var re := RegEx.new()
	re.compile("(\\d{1,2})\\s*[:：]\\s*(\\d{2})")
	var m := re.search(str(text))
	if m == null:
		return -1
	var h := int(m.get_string(1))
	var mi := int(m.get_string(2))
	if h > 23 or mi > 59:
		return -1
	return h * 60 + mi

## 取条目的开始分钟：优先 start_time，其次 when_text；「全天」或解析不到返回 -1。
func _item_start_minutes(d: Dictionary) -> int:
	var t := _clock_minutes(str(d.get("start_time", "")))
	if t >= 0:
		return t
	var when := str(d.get("when_text", ""))
	if "全天" in when:
		return -1
	return _clock_minutes(when)

## 把开始分钟映射到节次（1~12）：取不晚于该时刻的最后一节，并夹进表格范围。
func _period_index(minutes: int) -> int:
	var idx := 1
	for i in range(PERIOD_START_MIN.size()):
		if minutes >= PERIOD_START_MIN[i]:
			idx = i + 1
	return clampi(idx, 1, TABLE_PERIODS)

## 把有星期与明确时刻的约定 / 自动安排转成周表块，附上 _event_wd / _event_p0 / _event_p1；
## 只接受 planned 与 done，缺星期或时刻时返回空字典。
func _event_block(d: Dictionary) -> Dictionary:
	"""有明确时刻的约定 / 自动安排 → 周表块（避免被只画课程的网格漏掉）。

    ``closed`` 只表示「不再自动重排」，不是「从历史里消失」：本周已经结束的比赛仍要
    留在这一周的周表里（灰色「已结束」标签），否则用户会看到事项在月历里、周表里却没有。
    已完成的条目同样保留（「已完成」），只有取消 / 归档不进来。
    """
	var status := str(d.get("status", "planned"))
	if status != "planned" and status != "done":
		return {}
	var wd := _weekday_from_item(d)
	var start := _item_start_minutes(d)
	if wd < 0 or start < 0:
		return {}
	var dur := maxi(5, int(d.get("duration_min", 60)))
	var p0 := _period_index(start)
	var p1 := _period_index(start + dur - 1)
	var ev := d.duplicate()
	ev["_event_wd"] = wd
	ev["_event_p0"] = p0
	ev["_event_p1"] = maxi(p0, p1)
	return ev

## 按「星期 + 起始节 + 标题」去掉重复的定时事件，返回保序去重后的数组。
func _dedupe_events(items: Array) -> Array:
	var map := {}
	for it in items:
		var d: Dictionary = it
		var key := "%d|%d|%s" % [int(d.get("_event_wd", -1)),
			int(d.get("_event_p0", 0)), str(d.get("title", ""))]
		if not map.has(key):
			map[key] = d
	var out: Array = []
	for k in map.keys():
		out.append(map[k])
	return out

## 建立「节次 → 开始时间」映射：只收每门课的起始节，已有值不覆盖。
func _period_time_map(courses: Array) -> Dictionary:
	"""节次 → 开始时间（只收每门课的起始节；结束节不冒充下一节的开始时间）。"""
	var out := {}
	for it in courses:
		var d: Dictionary = it
		var p := int(d.get("period_start", 0))
		var t0 := str(d.get("start_time", "")).strip_edges()
		if p >= 1 and t0 != "" and not out.has(p):
			out[p] = t0
	return out

## 在课表网格里放一个课程 / 事件块：按节次范围定位，事件用暖色、课程按标题取色板色；
## compact 为真时压成格子底部窄条，并统一挂上悬停展开详情。
func _add_timetable_block(grid: Control, col_w: float, d: Dictionary,
		wd: int, p0: int, p1: int, is_event: bool, compact := false) -> void:
	var title := str(d.get("title", "")).strip_edges()
	if str(d.get("owner", "")) == "azure":
		title = "规划·" + title
	var teacher := str(d.get("teacher", "")).strip_edges()
	var location := str(d.get("location", "")).strip_edges()
	var tint: Color = EVENT_TINT if is_event else COURSE_TINTS[absi(hash(title)) % COURSE_TINTS.size()]
	var block_h := float(p1 - p0 + 1) * TABLE_ROW_H - 3
	# 与课程同格的事件（v4.2.6）：不整块盖住课程，改成贴在格子底部的一条窄条；
	# 仍可悬停展开完整信息，既看得见又不会把课程标题遮没。
	var panel_h := minf(block_h, maxf(14.0, TABLE_ROW_H - 5.0)) if compact else block_h
	var panel_y := TABLE_HEAD_H + float(p0 - 1) * TABLE_ROW_H + 1
	if compact:
		panel_y += block_h - panel_h
	# 用 Panel（不是 PanelContainer）：块要精确控制文字位置，容器会把 Label 压回最小高度。
	var panel := Panel.new()
	panel.position = Vector2(TABLE_TIME_W + float(wd) * col_w + 2, panel_y)
	panel.size = Vector2(col_w - 4, panel_h)
	panel.mouse_filter = Control.MOUSE_FILTER_PASS
	var sb := StyleBoxFlat.new()
	sb.bg_color = tint
	# 课程块像一张贴着时间轴的纸签；约定用琥珀描边 + 左侧色条，一眼区分。
	sb.border_color = Color(_journal_accent, 0.82) if is_event else Color(GufengTheme.INK, 0.14)
	sb.set_border_width_all(1)
	if is_event:
		sb.border_width_left = 2 if compact else 3
	else:
		sb.border_width_left = 2
	sb.set_corner_radius_all(3)
	panel.add_theme_stylebox_override("panel", sb)
	var lbl := Label.new()
	lbl.position = Vector2(3, 1)
	lbl.size = Vector2(col_w - 10, maxf(8.0, panel_h - 4))
	var text := title
	if compact:
		text = "· " + title          # 窄条只放标题，分级信息留给悬停卡
	elif is_event:
		# 约定块：窄列优先保留标题；宽列再带一行分级。
		if col_w >= 52.0:
			var grade := _grade_text(d)
			if grade != "":
				text += "\n" + grade
	elif col_w >= 52.0:
		# 窄列不塞教师 / 地点，给课程名留出可读空间；悬停卡仍显示完整信息。
		var sub: Array[String] = []
		if teacher != "":
			sub.append(teacher)
		if location != "":
			sub.append(location)
		if not sub.is_empty():
			text += "\n" + " ".join(sub)
	lbl.text = text
	lbl.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	lbl.clip_text = true
	lbl.max_lines_visible = 1 if compact else 4
	lbl.add_theme_font_size_override("font_size", 7 if (is_event and col_w < 44.0) or compact else 8)
	lbl.add_theme_color_override("font_color", GufengTheme.INK)
	# 悬停只保留一个自绘浮层：**不再设置 tooltip_text**，避免 Godot 默认黑底白字提示
	# 和这张卡同时出现。
	panel.set_meta("sched_item", d)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(lbl)
	# 鼠标停留 → 浮层展开完整信息（格子放不下的长标题 / 教师 / 地点 / 备注）。
	panel.mouse_entered.connect(func(): _show_hover_card(panel, d))
	panel.mouse_exited.connect(_hide_hover_card)
	grid.add_child(panel)

## 构建周课表：按视口宽度算列宽，画表头与节次列、课程块，
## 并把同一格里的多个约定合并成「N 项约定」块（与课程同格时改为窄条）。
func _build_timetable(courses: Array, timed: Array = []) -> void:
	# 表格宽度跟着视口走：7 天优先全部可见；预留外层纵向滚动条约 14px，
	# 否则 360px 宽窗口会多出 12px 横向滚动条、右侧星期列被裁掉。
	var table_w := clampf(size.x - MARGIN * 2.0 - 36.0, 280.0, FILES_W - 44.0)
	var col_w := (table_w - TABLE_TIME_W) / 7.0
	var table_h := TABLE_HEAD_H + TABLE_ROW_H * TABLE_PERIODS
	# —— 周标题：以选中的周一为起点（课程按周重复，不再从扫描日期推） ——
	var ws := _week_start_key()
	var ws_unix := _date_unix(ws)
	var note := Label.new()
	var end_txt := ""
	if ws_unix > 0:
		var ed := Time.get_datetime_dict_from_unix_time(ws_unix + 6 * 86400)
		end_txt = "%02d-%02d" % [int(ed.get("month", 0)), int(ed.get("day", 0))]
	note.text = "航海日志 · %s ~ %s" % [ws.substr(5), end_txt]
	var today_col := -1
	var today_unix := _date_unix(_today_key())
	if ws_unix > 0 and today_unix >= ws_unix and today_unix < ws_unix + 7 * 86400:
		today_col = _weekday_index(today_unix)
	note.add_theme_font_override("font", GufengTheme.display_font())
	note.add_theme_font_size_override("font_size", 10)
	note.add_theme_color_override("font_color", GufengTheme.INK)
	_schedule_rows.add_child(note)
	# —— 网格底图 ——
	# 表格宽度跟着视口走：7 天优先全部可见；只有极窄窗口才用内部横向滚动。
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(table_w, table_h)
	holder.mouse_filter = Control.MOUSE_FILTER_PASS
	var grid := GridLayer.new()
	grid.host = self
	grid.position = Vector2.ZERO
	grid.size = Vector2(table_w, table_h)
	grid.custom_minimum_size = Vector2(table_w, table_h)
	grid.mouse_filter = Control.MOUSE_FILTER_PASS
	holder.add_child(grid)
	var hscroll := ScrollContainer.new()
	hscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	hscroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	hscroll.custom_minimum_size = Vector2(0, table_h + 14.0)
	hscroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hscroll.add_child(holder)
	_timetable = {"col_w": col_w, "width": table_w, "height": table_h, "today_col": today_col}
	_schedule_table = grid
	_schedule_rows.add_child(hscroll)
	# —— 表头：星期 + 选中周的日期 ——
	var col_dates := {}
	if ws_unix > 0:
		for wd in range(7):
			var ds := Time.get_date_string_from_unix_time(ws_unix + wd * 86400)
			col_dates[wd] = ds.substr(5)
	for wd in range(7):
		var head := Label.new()
		var suffix := ""
		if col_dates.has(wd):
			suffix = "\n" + str(col_dates[wd])
		head.text = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"][wd] + suffix
		head.position = Vector2(TABLE_TIME_W + float(wd) * col_w, 1)
		head.size = Vector2(col_w, TABLE_HEAD_H - 2)
		head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		head.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		head.add_theme_font_size_override("font_size", 9 if wd == today_col else 8)
		head.add_theme_color_override("font_color",
			_journal_accent if wd == today_col else GufengTheme.INK_SOFT)
		head.mouse_filter = Control.MOUSE_FILTER_IGNORE
		grid.add_child(head)
	# —— 左侧节次 / 时间 ——
	var times := _period_time_map(courses)
	for p in range(1, TABLE_PERIODS + 1):
		var lbl := Label.new()
		var t := str(times.get(p, ""))
		lbl.text = str(p) + ("\n" + t if t != "" else "")
		lbl.position = Vector2(0, TABLE_HEAD_H + float(p - 1) * TABLE_ROW_H)
		lbl.size = Vector2(TABLE_TIME_W - 2, TABLE_ROW_H)
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lbl.add_theme_font_size_override("font_size", 7)
		lbl.add_theme_color_override("font_color", Color(GufengTheme.INK_SOFT, 0.9))
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		grid.add_child(lbl)
	# —— 课程块（跨节）——
	var occupied := {}
	for it in courses:
		var d: Dictionary = it
		var wd := clampi(int(d.get("weekday", 0)), 0, 6)
		var p0 := clampi(int(d.get("period_start", 1)), 1, TABLE_PERIODS)
		var p1 := clampi(int(d.get("period_end", p0)), p0, TABLE_PERIODS)
		for p in range(p0, p1 + 1):
			occupied["%d|%d" % [wd, p]] = true
		_add_timetable_block(grid, col_w, d, wd, p0, p1, false)
	# —— 约定 / 定时事件：按开始时刻落到对应节次行，不再只出现在列表里 ——
	# 同一格有多个约定时合并成一个「N 项约定」块（悬停卡列出全部）。
	# v4.2.6：与课程同格时不再整块跳过，改为在格子底部画一条窄条（见 `_add_timetable_block`）。
	var groups := {}
	var group_order := []
	var group_compact := {}
	for it in timed:
		var ev: Dictionary = it
		var wd := clampi(int(ev.get("_event_wd", 0)), 0, 6)
		var p0 := clampi(int(ev.get("_event_p0", 1)), 1, TABLE_PERIODS)
		var p1 := clampi(int(ev.get("_event_p1", p0)), p0, TABLE_PERIODS)
		var blocked := false
		for p in range(p0, p1 + 1):
			if occupied.has("%d|%d" % [wd, p]):
				blocked = true
				break
		var key := "%d|%d" % [wd, p0]
		if not groups.has(key):
			groups[key] = []
			group_order.append(key)
		if blocked:
			group_compact[key] = true
		groups[key].append(ev)
	for key in group_order:
		var group: Array = groups[key]
		var base: Dictionary = group[0]
		var wd := clampi(int(base.get("_event_wd", 0)), 0, 6)
		var p0 := clampi(int(base.get("_event_p0", 1)), 1, TABLE_PERIODS)
		var p1 := clampi(int(base.get("_event_p1", p0)), p0, TABLE_PERIODS)
		for ev in group:
			p1 = maxi(p1, clampi(int(ev.get("_event_p1", p0)), p0, TABLE_PERIODS))
		var compact := bool(group_compact.get(key, false))
		if group.size() == 1:
			_add_timetable_block(grid, col_w, base, wd, p0, p1, true, compact)
			continue
		var merged: Dictionary = base.duplicate()
		merged["title"] = "%d 项约定" % group.size()
		var any_open := false
		for ev in group:
			if str(ev.get("grade", "")) != "closed":
				any_open = true
				break
		merged["grade"] = "committed" if any_open else "closed"
		merged["grade_label"] = "已约定" if any_open else "已结束"
		var whens: Array[String] = []
		var seen_when := {}
		var lines: Array[String] = []
		for ev in group:
			var title := str(ev.get("title", "")).strip_edges()
			var when := str(ev.get("when_text", "")).strip_edges()
			var loc := str(ev.get("location", "")).strip_edges()
			if when != "" and not seen_when.has(when):
				seen_when[when] = true
				whens.append(when)
			var line := title
			if when != "":
				line += "（%s）" % when
			if loc != "":
				line += " " + loc
			lines.append(line)
		merged["when_text"] = "；".join(whens)
		merged["notes"] = "\n".join(lines)
		_add_timetable_block(grid, col_w, merged, wd, p0, p1, true, compact)

## 在课表上方生成按天分组的清单：每组一个日期小标题，每条日程只占一行。
func _build_agenda(items: Array, heading := "日程 / 约定") -> void:
	"""表上方的清单：**按天分组、每条只占一行**。

	旧版把完整日期 + 分级 + 优先级 + 两个按钮都塞进一行，长标题还会折成两三行，
	十几条就成了一堵字墙。这里时间只留「时:分」（周视图不再重复年份），标题单行省略，
	分级只留一个小标签；优先级 / 地点 / 排班理由留给悬停卡。
	"""
	var wrap := VBoxContainer.new()
	wrap.add_theme_constant_override("separation", 1)
	wrap.custom_minimum_size = Vector2(0, 0)
	wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if _schedule_agenda == null:
		_schedule_agenda = wrap
	_schedule_rows.add_child(wrap)
	var head := _files_hint("%s · %d 项" % [heading, items.size()])
	head.add_theme_color_override("font_color", _journal_accent)
	head.add_theme_stylebox_override("normal",
		GufengTheme.ledger_rule(Color(_journal_accent, 0.34)))
	wrap.add_child(head)
	var last_day := ""
	for it in items:
		if not (it is Dictionary):
			continue
		var d: Dictionary = it
		var day := _agenda_day_key(d)
		if day != last_day:
			last_day = day
			if not (day == "" and heading == "待安排"):
				wrap.add_child(_agenda_day_label(_agenda_day_text(d)))
		wrap.add_child(_agenda_row(d))

## 取清单分组用日期：优先 date，其次 when_text 里的日期，最后 start_ts；都没有返回空串。
func _agenda_day_key(d: Dictionary) -> String:
	"""清单分组用的日期：库里 date → when_text 里的日期 → start_ts；都没有 ⇒ 空串（待定）。"""
	var date := str(d.get("date", "")).strip_edges()
	if date.length() >= 10:
		return date.substr(0, 10)
	var from_text := _date_in_text(str(d.get("when_text", "")))
	if from_text != "":
		return from_text
	var ts := float(d.get("start_ts", 0.0))
	if ts > 0.0:
		return Time.get_date_string_from_unix_time(int(ts))
	return ""

## 从文本里匹配「YYYY-MM-DD / YYYY/MM/DD」并补零成 YYYY-MM-DD；匹配不到返回空串。
func _date_in_text(text: String) -> String:
	var re := RegEx.new()
	re.compile("(\\d{4})[-/](\\d{1,2})[-/](\\d{1,2})")
	var m := re.search(str(text))
	if m == null:
		return ""
	return "%s-%02d-%02d" % [m.get_string(1), int(m.get_string(2)), int(m.get_string(3))]

## 返回清单分组标题「MM-DD 周X」；无日期返回「待定」，日期非法时退回 MM-DD。
func _agenda_day_text(d: Dictionary) -> String:
	var date := _agenda_day_key(d)
	if date == "":
		return "待定"
	var unix := _date_unix(date)
	if unix <= 0:
		return date.substr(5)
	var dd := Time.get_datetime_dict_from_unix_time(unix)
	return "%02d-%02d 周%s" % [int(dd.get("month", 0)), int(dd.get("day", 0)),
		["一", "二", "三", "四", "五", "六", "日"][clampi(_weekday_index(unix), 0, 6)]]

## 生成清单里的日期小标签：做成一条可撕的日期贴纸（淡纸底 + 琥珀字）。
func _agenda_day_label(text: String) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.custom_minimum_size = Vector2(0, 15)
	lbl.add_theme_font_size_override("font_size", 8)
	lbl.add_theme_color_override("font_color", Color(_journal_accent, 0.98))
	lbl.add_theme_stylebox_override("normal",
		GufengTheme.paper_slip(Color(_journal_wash, 0.72), 2))
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return lbl

## 返回清单里的时间文字：优先 start / end_time，其次 when_text 中的时刻；
## 有日期没时刻显示「全天」，连日期都没有显示「待定」。
func _agenda_time_text(d: Dictionary) -> String:
	var start := str(d.get("start_time", "")).strip_edges()
	var end := str(d.get("end_time", "")).strip_edges()
	if start != "":
		return start if end == "" else "%s-%s" % [start, end]
	var when := str(d.get("when_text", ""))
	if "全天" in when:
		return "全天"
	var re := RegEx.new()
	re.compile("(\\d{1,2})\\s*[:：]\\s*(\\d{2})")
	var found := re.search_all(when)
	if found.is_empty():
		# 有日期但没时刻 ⇒「全天」；连日期都没有（或写着待定）⇒「待定」。
		return "全天" if _agenda_day_key(d) != "" else "待定"
	var first = found[0]
	var text := "%02d:%s" % [int(first.get_string(1)), first.get_string(2)]
	if found.size() >= 2:
		var second = found[1]
		text += "-%02d:%s" % [int(second.get_string(1)), second.get_string(2)]
	return text

## 生成清单标题：可带写入助手与分级前缀，并按状态追加「已完成 / 已取消 / 已结束」后缀。
func _agenda_title_text(d: Dictionary) -> String:
	"""清单里的标题：只留一个分级短标签；结束 / 完成 / 取消用后缀，优先级进悬停卡。"""
	var status := str(d.get("status", "planned")).strip_edges()
	var grade := str(d.get("grade", "")).strip_edges()
	var title := str(d.get("title", "")).strip_edges()
	var prefix := ""
	var editor := str(d.get("assistant_name", "")).strip_edges()
	if editor != "":
		prefix = "[%s] " % editor            # v5.0.2：标明这条日程由哪位助手写入 / 最后更新
	if str(d.get("owner", "")) == "azure" and str(d.get("plan_group", "")) != "":
		prefix += "[规划] "
	elif status == "planned" and grade != "closed":
		var tag := _grade_tag(d)
		if tag != "":
			prefix += "[%s] " % tag
	var suffix := ""
	if status == "done":
		suffix = "（已完成）"
	elif status == "cancelled":
		suffix = "（已取消）"
	elif grade == "closed":
		suffix = "（已结束）"
	return prefix + title + suffix

## 生成一条清单行：时间加单行省略的标题，悬停展开详情；
## 仅 planned 且未结束的条目带「完成」以及「推迟」或规划组的「取消」按钮。
func _agenda_row(d: Dictionary) -> HBoxContainer:
	var status := str(d.get("status", "planned")).strip_edges()
	var grade := str(d.get("grade", "")).strip_edges()
	# 「已结束」只是历史记录：不再给完成 / 推迟按钮（周表里仍能看到它）。
	var active := status == "planned" and grade != "closed"
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 2)
	var when := Label.new()
	when.text = _agenda_time_text(d)
	when.custom_minimum_size = Vector2(60, 0)
	when.add_theme_font_size_override("font_size", 8)
	when.add_theme_color_override("font_color", Color(_journal_accent, 0.86))
	when.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	when.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(when)
	var lbl := Label.new()
	lbl.text = _agenda_title_text(d)
	lbl.custom_minimum_size = Vector2(96, 0)
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.clip_text = true
	lbl.max_lines_visible = 1
	lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	lbl.add_theme_font_size_override("font_size", 9)
	lbl.add_theme_color_override("font_color",
		GufengTheme.INK if active else GufengTheme.INK_SOFT)
	# 悬停只显示一张自绘卡；不再用 Godot 默认的黑底 tooltip（会和卡片重复）。
	lbl.set_meta("sched_item", d)
	lbl.mouse_entered.connect(func(): _show_hover_card(lbl, d))
	lbl.mouse_exited.connect(_hide_hover_card)
	row.add_child(lbl)
	if active:
		# 执行反馈：完成 → 后端按「现在 - 开始时间」估实际耗时；推迟 → 明天优先再排。
		var bd := _compact_button("完成")
		bd.pressed.connect(func(): schedule_feedback_requested.emit(
			int(d.get("id", 0)), "done", 0))
		row.add_child(bd)
		var group := str(d.get("plan_group", ""))
		if str(d.get("owner", "")) == "azure" and group != "":
			var bc := _compact_button("取消")
			bc.tooltip_text = "取消这一组 %s 复习（不影响你自己的日程）" % assistant_name
			bc.pressed.connect(func(): schedule_plan_cancel_requested.emit(group))
			row.add_child(bc)
		else:
			var bp := _compact_button("推迟")
			bp.pressed.connect(func(): schedule_feedback_requested.emit(
				int(d.get("id", 0)), "deferred", 0))
			row.add_child(bp)
	return row

## 返回日程分级短标签（固定 / 约定 / 锁定 / 截止 / 可调 / 待排 / 结束）；
## grade 缺失时按课程、start_ts、截止时间、是否自动排班等字段兜底推断。
func _grade_tag(d: Dictionary) -> String:
	"""日程分级短标签（后端已分级；离线 / 测试数据时按字段兜底推断）。"""
	if str(d.get("status", "")) == "done":
		return "完成"
	var grade := str(d.get("grade", "")).strip_edges()
	if grade == "":
		if str(d.get("kind", "")) == "course" or str(d.get("period", "")) != "":
			grade = "fixed"
		elif int(d.get("start_ts", 0)) > 0 and not bool(d.get("auto_planned", false)):
			grade = "committed"
		elif float(d.get("deadline_ts", 0.0)) > 0.0:
			grade = "deadline"
		elif bool(d.get("auto_planned", false)):
			grade = "tentative"
		else:
			grade = "flexible"
	match grade:
		"fixed":
			return "固定"
		"committed":
			return "约定"
		"locked":
			return "锁定"
		"deadline":
			return "截止"
		"tentative":
			return "可调"
		"flexible":
			return "待排"
		"closed":
			return "结束"
	return ""

## 返回悬停卡里的分级长文案：优先后端 grade_label，否则由 _grade_tag 映射；已完成单独说明。
func _grade_text(d: Dictionary) -> String:
	if str(d.get("status", "")) == "done":
		return "已完成（保留在日历里）"
	var label := str(d.get("grade_label", "")).strip_edges()
	if label != "":
		return label
	match _grade_tag(d):
		"固定":
			return "固定课程"
		"约定":
			return "已约定（不会自动移动）"
		"锁定":
			return "锁定中（本次不重排）"
		"截止":
			return "截止驱动（时间可调）"
		"可调":
			return "可调整（优先保持原位）"
		"待排":
			return "待安排（按优先级放置）"
		"结束":
			return "已结束（不再自动重排）"
	return ""

## 返回悬停卡里的排班理由：优先后端 reason，否则按分级兜底；
## 自动排班的条目会被推迟次数与「已超截止」改写或追加。
func _reason_text(d: Dictionary) -> String:
	"""悬停卡里的排班理由：后端 assignment 带 reason 时直接用，否则按字段兜底推断。"""
	var custom := str(d.get("reason", "")).strip_edges()
	if custom != "":
		return custom
	var tag := _grade_tag(d)
	var text := ""
	match tag:
		"固定":
			text = "固定课程，不自动移动"
		"约定":
			text = "已约定时间，不自动移动"
		"锁定":
			text = "在锁定窗内，本次不重排"
		"截止":
			text = "按截止时间优先，时间可调"
		"可调":
			text = "上次自动安排，原时间可行时优先保位"
		"待排":
			text = "待安排，按优先级密度放入最早空档"
		"结束":
			text = "已结束，不再自动重排"
		"完成":
			text = "已完成，仍保留在日历里"
	if bool(d.get("auto_planned", false)):
		var defer := int(d.get("defer_count", 0))
		if defer >= 2:
			text = "连续推迟 %d 次，优先放到较大空档" % defer
		elif defer == 1:
			text = "上次推迟过，优先排到明天"
	if str(d.get("when_text", "")).contains("已超截止"):
		text += "；已晚于截止"
	return text

## GridLayer 的重绘回调：画表头底色、今天列高亮、横线与列竖线、左侧节次分隔线；
## 课表数据为空或尺寸过小时不画。
func draw_schedule_table(c: Control, s: Vector2) -> void:
	if _timetable.is_empty() or s.x < 4.0 or s.y < 4.0:
		return
	var col_w := float(_timetable.get("col_w", 0.0))
	if col_w <= 0.0:
		return
	# 纸面：表头一条雾面横带，左侧节次列稍深，像航海日志的栏头。
	c.draw_rect(Rect2(Vector2.ZERO, Vector2(s.x, TABLE_HEAD_H)), Color(GufengTheme.PANEL_SOFT, 0.70))
	c.draw_rect(Rect2(0, 0, TABLE_TIME_W, s.y), Color(GufengTheme.PAPER_TONE, 0.34))
	var today_col := int(_timetable.get("today_col", -1))
	if today_col >= 0 and today_col < 7:
		var tx := TABLE_TIME_W + float(today_col) * col_w
		c.draw_rect(Rect2(tx, 0, col_w, TABLE_HEAD_H), Color(_journal_accent, 0.18))
		c.draw_rect(Rect2(tx, TABLE_HEAD_H, col_w, s.y - TABLE_HEAD_H), Color(_journal_accent, 0.045))
	# 横线用细实线，竖线用虚线：弱化成手账格，不抢课程纸签。
	var line := Color(GufengTheme.INK, 0.10)
	for i in range(TABLE_PERIODS + 1):
		var y := TABLE_HEAD_H + float(i) * TABLE_ROW_H
		c.draw_line(Vector2(0, y), Vector2(s.x, y), line, 1.0)
	for i in range(9):
		var x := 0.0 if i == 0 else TABLE_TIME_W + float(i - 1) * col_w
		if i == 8:
			x = s.x - 1.0
		c.draw_dashed_line(Vector2(x, 0), Vector2(x, s.y), Color(GufengTheme.INK, 0.10), 1.0, 3.0)
	# 表头底线 + 节次列分隔线 + 纸张下沿。
	c.draw_line(Vector2(0, TABLE_HEAD_H), Vector2(s.x, TABLE_HEAD_H),
		Color(_journal_accent, 0.34), 1.0)
	c.draw_line(Vector2(TABLE_TIME_W, TABLE_HEAD_H), Vector2(TABLE_TIME_W, s.y),
		Color(GufengTheme.INK, 0.18), 1.0)
	c.draw_line(Vector2(0, s.y - 1), Vector2(s.x, s.y - 1),
		Color(GufengTheme.INK, 0.16), 1.0)

## 设置资料面板底部状态文字；标签尚未构建时忽略。
func set_files_status(text: String) -> void:
	if _files_status != null:
		_files_status.text = str(text)

## 切换资料面板忙碌态：禁用 / 恢复六个操作按钮，忙碌时写入「正在处理」提示。
func set_files_busy(on: bool) -> void:
	for b in [_files_scan, _files_refresh, _files_auto_plan, _files_archive,
			_files_cleanup, _files_review]:
		if b != null:
			b.disabled = on
	if on:
		set_files_status("正在处理，请稍等…")

## 生成资料 / 日程面板里的灰色提示标签（自动换行、最小宽 140）。
func _files_hint(text: String) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.custom_minimum_size = Vector2(140, 0)
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.add_theme_font_size_override("font_size", 10)
	lbl.add_theme_color_override("font_color", Color(GufengTheme.INK_SOFT, 0.9))
	return lbl

## 生成小号文字按钮（34×20）并设好普通 / 悬停 / 按下三态样式，用于日程行与翻页。
func _compact_button(text: String) -> Button:
	"""小号手账按钮：纸签底 + 1px 边，悬停变琥珀，按下实心；窄面板也放得下。"""
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(32, 19)
	b.add_theme_font_size_override("font_size", 10)
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(GufengTheme.PANEL_SOFT, 0.62)
	normal.border_color = Color(GufengTheme.BORDER_SOFT, 0.95)
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(3)
	normal.content_margin_left = 4
	normal.content_margin_right = 4
	normal.content_margin_top = 1
	normal.content_margin_bottom = 1
	var hover := normal.duplicate()
	hover.bg_color = Color(GufengTheme.PAPER_WARM, 0.96)
	hover.border_color = Color(_journal_accent, 0.70)
	var pressed := normal.duplicate()
	pressed.bg_color = _journal_accent
	pressed.border_color = _journal_accent
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", pressed)
	b.add_theme_color_override("font_color", GufengTheme.INK)
	b.add_theme_color_override("font_hover_color", _journal_accent)
	b.add_theme_color_override("font_pressed_color", GufengTheme.ON_ACCENT)
	return b

# ================= 气泡 =================

## 显示桌宠情绪气泡（聊天 / 资料面板打开或文本为空时忽略）；
## 时长优先用 secs，否则按文字长度由 _bubble_ttl 估算，随后重排气泡。
func show_bubble(text: String, secs := 0.0) -> void:
	if _chat_open or _files_open or _bubble == null:
		return
	var clean := str(text).strip_edges()
	if clean == "":
		return
	_bubble_label.text = clean
	_bubble.visible = true
	_bubble_until = Time.get_ticks_msec() + int((secs if secs > 0.0 else _bubble_ttl(clean)) * 1000.0)
	_relayout_bubble()
	queue_redraw()

## 按当前窗口宽度与头像顶部位置重新计算气泡宽高（多行文字自适应），并请求重绘气泡尾巴。
func _relayout_bubble() -> void:
	var avail := maxf(120.0, size.x - 16.0)
	var pet_top := _pet_box.position.y if _pet_box.size.y > 0 else size.y - pet_height - MARGIN
	var max_h := maxf(48.0, pet_top - BUBBLE_TOP - 8.0)
	_bubble_label.custom_minimum_size = Vector2(avail - 22.0, 0)
	var h := 52.0
	var font: Font = _bubble_label.get_theme_font("font")
	if font != null:
		var ts := font.get_multiline_string_size(_bubble_label.text, HORIZONTAL_ALIGNMENT_LEFT,
			avail - 22.0, _bubble_label.get_theme_font_size("font_size"))
		h = clampf(ts.y + 22.0, 45.0, max_h)
	_bubble.position = Vector2(8.0, BUBBLE_TOP)
	_bubble.size = Vector2(avail, h)
	queue_redraw()

## 按文字长度估算气泡停留秒数，夹在 3.5~8 秒之间。
func _bubble_ttl(text: String) -> float:
	return clampf(3.0 + float(text.length()) * 0.06, 3.5, 8.0)

# ================= 右键菜单 =================

## 在 pos 处打开右键菜单：先取消清理确认，显示遮罩与菜单，测量尺寸后夹进窗口内。
func open_menu(pos: Vector2) -> void:
	if _menu == null:
		return
	_disarm_clear_data()
	_menu_veil.visible = true
	_menu.visible = true
	_menu_open = true
	_menu.reset_size()
	_menu.size = _menu.get_combined_minimum_size()
	var mx := maxf(4.0, size.x - _menu.size.x - 4.0)
	var my := maxf(4.0, size.y - _menu.size.y - 4.0)
	_menu.position = Vector2(clampf(pos.x, 4.0, mx), clampf(pos.y, 4.0, my))
	# 第一次测量可能发生在菜单还没按当前宽度排版的瞬间（窄窗里文字换行数不同，
	# 会量出偏高的高度）；下一帧按真实最小尺寸再收一次，避免底部被裁掉。
	call_deferred("_fit_menu")


## 菜单打开后按真实最小尺寸再量一次，并夹回窗口内。
func _fit_menu() -> void:
	if _menu == null or not _menu.visible:
		return
	var m := _menu.get_combined_minimum_size()
	_menu.size = m
	var mx := maxf(4.0, size.x - m.x - 4.0)
	var my := maxf(4.0, size.y - m.y - 4.0)
	_menu.position = Vector2(clampf(_menu.position.x, 4.0, mx), clampf(_menu.position.y, 4.0, my))

## 关闭右键菜单与遮罩并取消清理确认；菜单为空时也安全。
func close_menu() -> void:
	if _menu != null:
		_menu.visible = false
	if _menu_veil != null:
		_menu_veil.visible = false
	_menu_open = false
	_disarm_clear_data()

## 返回右键菜单当前是否展开。
func is_menu_open() -> bool:
	return _menu_open

# ================= 拖动（悬浮球手感） =================

## 头像的鼠标输入（由 _pet_anchor 的 gui_input 触发）：右键打开菜单；
## 左键按下开始拖动，松开时结束拖动并区分点击与拖拽。
func _on_pet_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			open_menu(_pet_anchor.position + mb.position)
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_begin_drag()
				accept_event()
			elif _window_dragging:
				_finish_drag()
				accept_event()

## 开始拖动：记录鼠标与窗口起点，重置速度 / 位移 / 点击判定，并置位拖动中。
func _begin_drag() -> void:
	_inertia = false
	_press_mouse = DisplayServer.mouse_get_position()
	_press_win = DisplayServer.window_get_position()
	_last_motion_ms = Time.get_ticks_msec()
	_last_drag_d = Vector2.ZERO
	_drag_vel = Vector2.ZERO
	_drag_moved = false
	_window_dragging = true

## 拖动不依赖 MouseMotion 事件：每帧读一次全局鼠标位置。
## 透明置顶窗在部分 Windows / DWM 组合下会把 motion 事件延后到松开之后，
## 轮询光标才能保证「按住就跟手」，也顺便让惯性速度更平滑。
func _tick_drag(delta: float) -> void:
	if not _window_dragging:
		return
	if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_finish_drag()
		return
	var mp := DisplayServer.mouse_get_position()
	var d := Vector2(mp - _press_mouse)
	if d.length() > DRAG_CLICK_MAX:
		_drag_moved = true
	var now := Time.get_ticks_msec()
	var dt := maxf(0.001, float(now - _last_motion_ms) / 1000.0)
	if _drag_moved:
		_drag_vel = (d - _last_drag_d) / dt
		if _drag_vel.length() > INERTIA_MAX:
			_drag_vel = _drag_vel.normalized() * INERTIA_MAX
		DisplayServer.window_set_position(_clamp_window_pos(_press_win + Vector2i(d)))
	_last_drag_d = d
	_last_motion_ms = now

## 结束拖动：未真正移动就发出 interacted（摸摸反馈），移动过则按速度进入惯性滑行。
func _finish_drag() -> void:
	if not _window_dragging:
		return
	_window_dragging = false
	if _drag_moved:
		_start_inertia()
	else:
		interacted.emit()

## 松手后速度够大（不小于 110）才开启惯性滑行，否则直接保存窗口位置。
func _start_inertia() -> void:
	if _drag_vel.length() < 110.0:
		save_position()
		return
	_inertia = true

## 每帧回调：推进计时、隐藏到期的提醒卡 / 气泡 / 腮红，轮询拖动与惯性减速，
## 更新粒子并重绘特效层与自身。
func _process(delta: float) -> void:
	_t += delta
	if _reminder != null and _reminder.visible and Time.get_ticks_msec() >= _reminder_until:
		_reminder.visible = false
	_tick_drag(delta)
	if _inertia:
		var pos := DisplayServer.window_get_position()
		var step := _drag_vel * delta
		var target := Vector2i(int(round(pos.x + step.x)), int(round(pos.y + step.y)))
		var clamped := _clamp_window_pos(target)
		if clamped.x != target.x:
			_drag_vel.x = 0.0
		if clamped.y != target.y:
			_drag_vel.y = 0.0
		DisplayServer.window_set_position(clamped)
		_drag_vel *= exp(-INERTIA_FRICTION * delta)
		if _drag_vel.length() < 18.0:
			_inertia = false
			save_position()
	if _bubble != null and _bubble.visible and not _chat_open \
			and Time.get_ticks_msec() >= _bubble_until:
		_bubble.visible = false
		queue_redraw()
	if _blush > 0.0 and Time.get_ticks_msec() >= _blush_until:
		_blush = 0.0
	_update_particles(delta)
	_fx.queue_redraw()
	queue_redraw()

## 推进粒子与涟漪的存活时间，更新心形 / 星形粒子的位置与速度（含轻微重力），
## 丢弃超过生命周期的项。
func _update_particles(delta: float) -> void:
	var keep: Array[Dictionary] = []
	for p in _particles:
		p["age"] = float(p["age"]) + delta
		if float(p["age"]) < float(p["life"]):
			p["pos"] = (p["pos"] as Vector2) + (p["vel"] as Vector2) * delta
			p["vel"] = (p["vel"] as Vector2) + Vector2(0.0, 36.0 * delta)
			keep.append(p)
	_particles = keep
	var keep_r: Array[Dictionary] = []
	for r in _ripples:
		r["age"] = float(r["age"]) + delta
		if float(r["age"]) < float(r["life"]):
			keep_r.append(r)
	_ripples = keep_r

# ================= 绘制 / 点击反馈 =================

## 自身重绘回调：气泡可见且聊天未打开时，在气泡底部画一个指向头像的小三角尾巴。
func _draw() -> void:
	# 气泡尾巴（不画任何待机摇摆 / 光环抖动）
	if _bubble != null and _bubble.visible and not _chat_open:
		var bx := _bubble.position.x + _bubble.size.x * 0.5
		var by := _bubble.position.y + _bubble.size.y - 1.0
		draw_colored_polygon(PackedVector2Array([
			Vector2(bx - 7.0, by - 2.0),
			Vector2(bx + 7.0, by - 2.0),
			Vector2(bx, by + 8.0),
		]), Color(GufengTheme.PANEL_SOFT.r, GufengTheme.PANEL_SOFT.g,
			GufengTheme.PANEL_SOFT.b, 0.97))

## 供 FxLayer 每帧调用的特效绘制：按 _blush 画两颊腮红，再画心形 / 星形粒子与扩散涟漪，
## 透明度随生命周期衰减。
func draw_fx(c: CanvasItem) -> void:
	if _blush > 0.01 and _pet_box.size.x > 0.0:
		var fc := _pet_box.position
		var sz := _pet_box.size
		var a := _blush * 0.38
		c.draw_circle(fc + Vector2(sz.x * 0.43, sz.y * 0.62), sz.x * 0.037,
			Color(0.94, 0.52, 0.58, a))
		c.draw_circle(fc + Vector2(sz.x * 0.67, sz.y * 0.62), sz.x * 0.037,
			Color(0.94, 0.52, 0.58, a))
	for p in _particles:
		var life := float(p["life"])
		var age := float(p["age"])
		var k := clampf(1.0 - age / maxf(life, 0.01), 0.0, 1.0)
		var pp: Vector2 = p["pos"]
		var pcol: Color = p["color"]
		pcol.a *= k
		if str(p["kind"]) == "heart":
			c.draw_colored_polygon(_heart_points(pp, float(p["size"]) * (0.7 + 0.3 * k)), pcol)
		else:
			var s := float(p["size"]) * (0.5 + 0.5 * k)
			c.draw_colored_polygon(PackedVector2Array([
				pp + Vector2(0.0, -s), pp + Vector2(s * 0.3, 0.0),
				pp + Vector2(0.0, s), pp + Vector2(-s * 0.3, 0.0),
			]), pcol)
	for r in _ripples:
		var life := float(r["life"])
		var age := float(r["age"])
		var k := clampf(age / maxf(life, 0.01), 0.0, 1.0)
		var rr := float(r["r"]) + k * 42.0
		var rp: Vector2 = r["pos"]
		var rcol: Color = r["color"]
		rcol.a *= (1.0 - k) * 0.50
		c.draw_arc(rp, rr, 0.0, TAU, 28, rcol, 1.8, true)

## 用参数方程生成 n 个点的爱心多边形顶点，center 为中心、s 控制大小。
func _heart_points(center: Vector2, s: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var n := 18
	for i in n:
		var t := TAU * float(i) / float(n)
		var x := 16.0 * pow(sin(t), 3.0)
		var y := -(13.0 * cos(t) - 5.0 * cos(2.0 * t) - 2.0 * cos(3.0 * t) - cos(4.0 * t))
		pts.append(center + Vector2(x, y) * (s / 16.0))
	return pts

## 摸摸反馈：点亮 1.6 秒腮红，冒出 4 颗爱心并在头像下方扩散一圈涟漪；PetShell 收到交互时调用。
func play_pat_effect() -> void:
	_blush = 1.0
	_blush_until = Time.get_ticks_msec() + int(BLUSH_SEC * 1000.0)
	_spawn_hearts(4)
	_spawn_ripple(_pet_box.position + Vector2(_pet_box.size.x * 0.5, _pet_box.size.y * 0.82), 5.0)

## 播放情绪动作：把 blush / smile / laugh / proud / surprise / worried / sad 映射为腮红、
## 爱心或星点，最多处理两个，未知动作跳过。
func play_actions(acts: Array) -> void:
	var played := 0
	for a in acts:
		match str(a):
			"blush":
				_blush = 1.0
				_blush_until = Time.get_ticks_msec() + int(BLUSH_SEC * 1000.0)
			"smile", "laugh":
				_spawn_hearts(3)
			"proud", "surprise":
				_spawn_sparkles(3)
			"worried", "sad":
				_spawn_sparkles(2, Color(GufengTheme.CINNABAR, 0.8))
			_:
				continue
		played += 1
		if played >= 2:
			break

## 在头像范围内随机撒 n 颗爱心粒子（带初速度与随机透明度），总量超过 24 时丢弃最旧的。
func _spawn_hearts(n: int) -> void:
	var sz := _pet_box.size
	for i in n:
		var angle := randf_range(-2.6, -0.5)
		_particles.append({
			"kind": "heart",
			"pos": _pet_box.position + Vector2(sz.x * randf_range(0.28, 0.72), sz.y * randf_range(0.32, 0.60)),
			"vel": Vector2(cos(angle), sin(angle)) * randf_range(24.0, 48.0),
			"age": 0.0, "life": randf_range(0.9, 1.4), "size": randf_range(5.0, 9.0),
			"color": Color(GufengTheme.CINNABAR.r, GufengTheme.CINNABAR.g,
				GufengTheme.CINNABAR.b, randf_range(0.55, 0.9)),
		})
	while _particles.size() > 24:
		_particles.pop_front()

## 在头像范围内随机撒 n 颗星形粒子；未指定颜色时用黛色。
func _spawn_sparkles(n: int, color := Color(0, 0, 0, 0)) -> void:
	var col := color
	if col.a <= 0.0:
		col = Color(GufengTheme.DAI.r, GufengTheme.DAI.g, GufengTheme.DAI.b, 0.9)
	var sz := _pet_box.size
	for i in n:
		_particles.append({
			"kind": "spark",
			"pos": _pet_box.position + Vector2(sz.x * randf_range(0.2, 0.8), sz.y * randf_range(0.2, 0.7)),
			"vel": Vector2(randf_range(-20.0, 20.0), randf_range(-38.0, -18.0)),
			"age": 0.0, "life": randf_range(0.6, 1.0), "size": randf_range(3.5, 7.0),
			"color": col,
		})

## 在 pos 处添加一圈半径 radius、0.7 秒内向外扩散的涟漪。
func _spawn_ripple(pos: Vector2, radius: float) -> void:
	_ripples.append({"pos": pos, "r": radius, "age": 0.0, "life": 0.7,
		"color": Color(GufengTheme.DAI.r, GufengTheme.DAI.g, GufengTheme.DAI.b, 0.7)})

# ================= 聊天面板 =================

## 追加一条聊天消息：先清洗标记，空文本忽略；重建历史时不写流水，
## 非重建态按「紧邻同角色同文本」去重后写入 _chat_items 并生成气泡行；PetShell 推送消息时调用。
func append_chat(role: String, text: String, ts: float = -1.0) -> void:
	if _chat_log == null:
		return
	var clean := _clean_chat_text(role, text)
	if clean == "":
		return
	if not _chat_rebuilding and not _chat_items.is_empty():
		# v4.2.9：历史刚拉回这条回复、WS 的实时 message 又到一次 ⇒ 不再重复同一气泡。
		# 只按「紧邻同角色同文本」判断，正常的连续不同回复不受影响。
		var last: Dictionary = _chat_items[_chat_items.size() - 1]
		if str(last.get("role", "")) == role and str(last.get("text", "")) == clean:
			return
	if not _chat_rebuilding:
		if ts < 0.0:
			ts = Time.get_unix_time_from_system()   # 让内存流水也有稳定时刻，重建历史时不漂移
		_chat_items.append({"role": role, "text": clean, "ts": ts})
	_append_chat_row(role, clean, ts)

## 把消息时间戳按系统时区转成 "HH:MM"；ts 为负用当前时间，为 0（历史无时刻）返回空串。
func _chat_clock(ts: float = -1.0) -> String:
	"""把消息时间戳转成本地 HH:MM；``ts < 0`` 用当前时间，``ts <= 0`` 表示历史没有时刻。"""
	var unix := Time.get_unix_time_from_system() if ts < 0.0 else ts
	if unix <= 0.0:
		return ""
	var bias := int(Time.get_time_zone_from_system().get("bias", 0))
	var dt := Time.get_datetime_dict_from_unix_time(int(unix) + bias * 60)
	return "%02d:%02d" % [int(dt.get("hour", 0)), int(dt.get("minute", 0))]

## 清洗聊天文本：非用户消息依次剥掉双中括号标记、tone 标记、{动作} 与 <tool_call> 原文。
## 与后端 backend/app/speech_text.py 的 strip_markers 属同一层兜底。
func _clean_chat_text(role: String, text: String) -> String:
	var clean := str(text).strip_edges()
	if role != "user":
		# 后台记忆存的是原始回复（可能带语气 / 情绪 / 动作标记）；显示前统一剥掉。
		clean = _meta_tag_re.sub(clean, "", true).strip_edges()
		clean = _tone_tag_re.sub(clean, "", true).strip_edges()
		clean = _action_tag_re.sub(clean, "", true).strip_edges()
		clean = _tool_tag_re.sub(clean, "", true).strip_edges()
	return clean

## 生成一条消息行：用户靠右、助手靠左并各用不同气泡样式，可选时间戳，然后滚到底部。
func _append_chat_row(role: String, clean: String, ts: float = -1.0) -> void:
	var row := HBoxContainer.new()
	row.name = "UserRow" if role == "user" else "AiRow"
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var col := VBoxContainer.new()
	col.name = "MessageColumn"
	col.add_theme_constant_override("separation", 3)
	col.size_flags_horizontal = Control.SIZE_SHRINK_END if role == "user" else Control.SIZE_SHRINK_BEGIN
	var bubble := PanelContainer.new()
	bubble.name = "Bubble"
	if role == "user":
		bubble.add_theme_stylebox_override("panel", GufengTheme.bubble_user())
	else:
		bubble.add_theme_stylebox_override("panel", GufengTheme.bubble_ai())
	bubble.size_flags_horizontal = Control.SIZE_SHRINK_END if role == "user" else Control.SIZE_SHRINK_BEGIN
	bubble.custom_minimum_size = Vector2(130, 0)
	var lbl := Label.new()
	lbl.name = "BubbleText"
	lbl.text = clean
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.custom_minimum_size = Vector2(130, 0)
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", GufengTheme.INK)
	bubble.add_child(lbl)
	col.add_child(bubble)
	var clock := _chat_clock(ts)
	if clock != "":
		var meta := Label.new()
		meta.name = "ChatTime"
		meta.text = clock
		meta.add_theme_font_size_override("font_size", 8)
		meta.add_theme_color_override("font_color", Color(GufengTheme.INK_SOFT, 0.72))
		meta.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if role == "user" else HORIZONTAL_ALIGNMENT_LEFT
		col.add_child(meta)
	if role == "user":
		var spacer := Control.new()
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(spacer)
	row.add_child(col)
	if role != "user":
		var spacer2 := Control.new()
		spacer2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(spacer2)
	_chat_log.add_child(row)
	_scroll_chat()

## 合并后端历史：空响应绝不清空当前会话；非空历史按「角色 + 文本」计数合并，
## 未落库的当前消息接在末尾，最多保留 200 条后整体重建面板。
func set_chat_history(items: Array) -> void:
	"""把后端历史并进当前面板：**空响应绝不清空**，已有会话优先保留（v4.2.6）。

    退出 / 重开桌宠时，后端历史可能因为写入时序暂时为空；此时不能把用户眼前
    已经出现的聊天擦掉。非空历史按「角色 + 文本」计数合并，未落库的当前消息
    追加在末尾，下一次打开面板仍能看到。
    """
	if _chat_log == null:
		return
	var incoming: Array[Dictionary] = []
	for it in items:
		if typeof(it) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = it
		var u := _clean_chat_text("user", str(d.get("user_text", "")))
		var a := _clean_chat_text("assistant", str(d.get("reply_text", "")))
		var ts := 0.0
		var raw_ts = d.get("ts", 0.0)
		if typeof(raw_ts) == TYPE_INT or typeof(raw_ts) == TYPE_FLOAT:
			ts = float(raw_ts)
		if u != "":
			incoming.append({"role": "user", "text": u, "ts": ts})
		if a != "":
			incoming.append({"role": "assistant", "text": a, "ts": ts})
	if incoming.is_empty():
		return
	# 现有会话里「历史还没包含」的那部分接在后面（计数去重，不吞合法的重复句）。
	var counts := {}
	for d in incoming:
		var key := "%s|%s" % [str(d.get("role", "")), str(d.get("text", ""))]
		counts[key] = int(counts.get(key, 0)) + 1
	var merged: Array[Dictionary] = incoming.duplicate()
	for d in _chat_items:
		var k2 := "%s|%s" % [str(d.get("role", "")), str(d.get("text", ""))]
		if int(counts.get(k2, 0)) > 0:
			counts[k2] = int(counts[k2]) - 1
		else:
			merged.append(d)
	if merged.size() > 200:
		merged = merged.slice(merged.size() - 200)
	_chat_items = merged
	_chat_rebuilding = true
	for c in _chat_log.get_children():
		_chat_log.remove_child(c)
		c.queue_free()
	for d in _chat_items:
		_append_chat_row(str(d.get("role", "")), str(d.get("text", "")), float(d.get("ts", 0.0)))
	_chat_rebuilding = false
	_scroll_chat()

## 切换聊天忙碌态：禁用 / 恢复输入框与发送按钮，忙碌时状态行显示「正在想…」。
func set_chat_busy(on: bool) -> void:
	if _chat_input != null:
		_chat_input.editable = not on
	if _chat_send != null:
		_chat_send.disabled = on
	if _chat_status != null:
		_chat_status.text = "%s 正在想…" % assistant_name if on else ""

## 设置聊天状态行文字；标签为空时忽略。
func set_chat_status(text: String) -> void:
	if _chat_status != null:
		_chat_status.text = str(text)

## 等一帧让容器完成排版后，把聊天滚动到最底部。
func _scroll_chat() -> void:
	if _chat_scroll == null:
		return
	await get_tree().process_frame
	_chat_scroll.scroll_vertical = int(_chat_scroll.get_v_scroll_bar().max_value)

## 设置菜单里在线圆点的颜色：在线用黛色，离线用朱砂色。
func set_online(on: bool) -> void:
	if _online_dot != null:
		_online_dot.add_theme_color_override("font_color",
			GufengTheme.DAI if on else GufengTheme.CINNABAR)

# ================= 位置持久化 =================

## 读取 user://pet_window.cfg 恢复窗口位置；配置缺失时落到屏幕右下角，最后统一夹进可用区域。
func _restore_position() -> void:
	var c := ConfigFile.new()
	var ok := c.load("user://pet_window.cfg") == OK
	var scr := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
	var pos := scr.position + scr.size - DisplayServer.window_get_size() - Vector2i(24, 42)
	if ok:
		pos = Vector2i(int(c.get_value("window", "x", pos.x)), int(c.get_value("window", "y", pos.y)))
	DisplayServer.window_set_position(_clamp_window_pos(pos))

## 把当前窗口坐标写入 user://pet_window.cfg（headless 下跳过）。
func save_position() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var pos := DisplayServer.window_get_position()
	var c := ConfigFile.new()
	c.load("user://pet_window.cfg")
	c.set_value("window", "x", pos.x)
	c.set_value("window", "y", pos.y)
	c.save("user://pet_window.cfg")

## 独立围棋窗口关闭后：收起聊天面板，回到小桌宠尺寸与上次位置。
func restore_after_game() -> void:
	_chat_open = false
	_files_open = false
	_menu_open = false
	_inertia = false
	if _chat != null:
		_chat.visible = false
	if _files != null:
		_files.visible = false
	if _menu != null:
		_menu.visible = false
	if _bubble != null:
		_bubble.visible = false
	var target := _base_size()
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_size(target)
		_restore_position()
	call_deferred("_layout")

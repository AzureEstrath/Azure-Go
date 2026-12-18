## 【跨文件】上游：—
## 　　　　　下游：—
class_name TitleScreen
extends Control
## 主界面（深色封面，v3.11.3）。
##
## 设计取向：**不另起一套视觉**——深色遮罩、青蓝线、强调块、无衬线全部取自 `GufengTheme`，
## 3D 棋盘与化身仍在深色遮罩后面（半透明），所以从主界面进对局没有"场景切换"的割裂感。
##
## 版式（v3.11.3）：封面是**远看棋盘时**的一枚半透明深色卡片——卡片偏上（给棋盘留出下半屏），
## 满屏遮罩只做一层很淡的深色（`Veil` 的 alpha 压在 0.4，棋盘清楚可见）。
## 进出对局时的淡入 / 淡出由 `Main` 编排，这里只提供 `fade_in` / `fade_out` / `set_alpha`。
##
## 这个类只负责画与发信号，**不碰配置、不碰服务、不碰棋盘**：
##   · `primary_pressed`  —— 开始对局 / 开始新对局（由 `Main` 决定是不是首次开局）
##   · `settings_pressed` —— 打开 `Main` 的启动设置面板（复用同一块面板，不另写一份设置）
##   · `library_pressed`  —— 打开棋谱库（v3.11.5；列表 / SGF 由 `Main` 接线）
##   · `quit_pressed`     —— 退出游戏
##
## `set_restart_mode(true)` 把主按钮改成「开始新对局」、提示行明说**上一局不保留**——
## 对局中按 Esc 回来时，进入就是新的一局（v3.12.1），不再有「继续上一局」这条路径。

signal primary_pressed
signal settings_pressed
signal library_pressed
signal quit_pressed

var _primary: Button = null
var _hint: Label = null
var _quit_btn: Button = null
var _mark_label: Label = null
var _name_label: Label = null
var _title_label: Label = null
var _sub_label: Label = null

## 双助手（v4.8.0）：Main 在 add_child 前写入；默认仍是 Azure。
var assistant_name := "Azure"
var assistant_tagline := "青蓝色 · 永恒十七岁 · 天才少女"
var assistant_mark := "A"

## Godot 回调：铺满父级（必须带 offsets，否则纸幕 0×0）、挡住棋盘点击、建封面并先隐藏。
func _ready() -> void:
	# 必须用 `set_anchors_and_offsets_preset`：`set_anchors_preset` 会保留当前尺寸（这里是 0），
	# 于是 offsets 变成 -父宽/-父高，纸幕实际是 0×0（v3.11.2 实机截图发现的坑）。
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()
	visible = false                              # 由 Main 的 open()/close() 控制

## 建封面：淡墨遮罩 + 左侧刊首卡（徽标 / 标题 / 关键词 / 三键 / 提示 / 落款）。
func _build() -> void:
	# ① 空气层：让棋盘还在，但退成一块安静的背景。
	var veil := ColorRect.new()
	veil.name = "Veil"
	# 浅色主题的棋盘背景已经提亮：这里用很淡的深墨压一层，让封面卡片浮起来，
	# 又不会把 3D 棋盘重新压成黑块（v5.0.0）。
	veil.color = Color(GufengTheme.DEEP, 0.18)
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	veil.mouse_filter = Control.MOUSE_FILTER_STOP     # 挡住棋盘点击（菜单期间不落子、不摸头）
	add_child(veil)

	# ② 左对齐的编辑式封面：不是居中弹窗，而是一张摆在棋盘左侧的「刊首卡」。
	var center := CenterContainer.new()
	center.anchor_left = 0.0
	center.anchor_right = 0.47
	center.anchor_top = 0.08
	center.anchor_bottom = 0.92
	center.offset_left = 48.0
	center.offset_right = 0.0
	center.offset_top = 0.0
	center.offset_bottom = 0.0
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", GufengTheme.veil_card(0.97, 32))
	box.custom_minimum_size = Vector2(448, 0)
	center.add_child(box)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	box.add_child(vb)

	# 刊头：左边单字徽标，右边 overline + 大标题；对齐左边缘，像一本杂志的封面。
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 16)
	vb.add_child(head)
	var mark := PanelContainer.new()
	mark.add_theme_stylebox_override("panel", GufengTheme.seal(10))
	mark.custom_minimum_size = Vector2(58, 58)
	mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var mark_label := Label.new()
	mark_label.text = assistant_mark
	mark_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mark_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	mark_label.add_theme_font_override("font", GufengTheme.display_font())
	mark_label.add_theme_font_size_override("font_size", 30)
	mark_label.add_theme_color_override("font_color", GufengTheme.ON_ACCENT)
	mark.add_child(mark_label)
	_mark_label = mark_label
	head.add_child(mark)

	var hv := VBoxContainer.new()
	hv.add_theme_constant_override("separation", 2)
	hv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(hv)
	var overline := Label.new()
	overline.text = "COMPASSISTANTGO · 01 / GO"
	GufengTheme.style_micro(overline)
	hv.add_child(overline)
	var title := Label.new()
	title.text = assistant_name
	title.add_theme_color_override("font_color", GufengTheme.INK)
	GufengTheme.style_display(title, 42)
	hv.add_child(title)
	_name_label = title
	_title_label = Label.new()
	_title_label.text = "围棋陪练"                  # 门卫 / set_assistant 依赖的完整标题行
	_title_label.add_theme_color_override("font_color", GufengTheme.INK_SOFT)
	_title_label.add_theme_font_size_override("font_size", 13)
	hv.add_child(_title_label)

	var sub := Label.new()
	sub.text = assistant_tagline
	sub.add_theme_font_size_override("font_size", 12)
	sub.add_theme_color_override("font_color", Color(GufengTheme.INK_SOFT, 0.92))
	vb.add_child(sub)
	_sub_label = sub

	_rule(vb)

	var intro := Label.new()
	intro.text = "棋盘对面，她会记得你上次停在哪里。\n本地推理与语音，不必把这一局交给云端。"
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	intro.add_theme_font_size_override("font_size", 12)
	intro.add_theme_color_override("font_color", GufengTheme.INK_SOFT)
	vb.add_child(intro)

	# 三个关键词纸签：比一整段说明更容易一眼扫到，也给浅色封面一点结构。
	var chips := HBoxContainer.new()
	chips.add_theme_constant_override("separation", 6)
	vb.add_child(chips)
	for text in ["本地推理", "语音朗读", "记忆连续"]:
		var chip := PanelContainer.new()
		chip.add_theme_stylebox_override("panel", GufengTheme.slip(GufengTheme.PANEL_SOFT, 5))
		chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var chip_label := Label.new()
		chip_label.text = text
		chip_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		chip_label.add_theme_font_size_override("font_size", 10)
		chip_label.add_theme_color_override("font_color", GufengTheme.INK_SOFT)
		chip.add_child(chip_label)
		chips.add_child(chip)

	# 主按钮：整张卡里唯一的高饱和块。
	_primary = Button.new()
	_primary.text = "开始对局"
	_primary.custom_minimum_size = Vector2(0, 48)
	_primary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	GufengTheme.apply_seal_button(_primary)
	_primary.pressed.connect(func(): primary_pressed.emit())
	vb.add_child(_primary)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	vb.add_child(row)
	var library_btn := Button.new()
	library_btn.text = "棋谱库"
	library_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	library_btn.custom_minimum_size = Vector2(0, 38)
	library_btn.tooltip_text = "查看已保存的对局，导入 / 导出 SGF 棋谱"
	GufengTheme.apply_button(library_btn)
	library_btn.pressed.connect(func(): library_pressed.emit())
	row.add_child(library_btn)

	var settings_btn := Button.new()
	settings_btn.text = "设置"
	settings_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	settings_btn.custom_minimum_size = Vector2(0, 38)
	settings_btn.tooltip_text = "打开启动设置面板（思考强度 / LLM / 语音），改完回到主界面"
	GufengTheme.apply_button(settings_btn)
	settings_btn.pressed.connect(func(): settings_pressed.emit())
	row.add_child(settings_btn)

	_quit_btn = Button.new()
	_quit_btn.text = "退出"
	_quit_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_quit_btn.custom_minimum_size = Vector2(0, 38)
	GufengTheme.apply_button(_quit_btn)
	_quit_btn.pressed.connect(func(): quit_pressed.emit())
	row.add_child(_quit_btn)

	_hint = Label.new()
	_hint.text = "左键落子，右键拖拽旋转视角 · 对局中按 Esc 回主界面"
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.add_theme_font_size_override("font_size", 11)
	_hint.add_theme_color_override("font_color", Color(GufengTheme.INK_SOFT, 0.88))
	vb.add_child(_hint)

	# 底部署名：封面落款位（版本号不进封面）。
	var sign := Label.new()
	sign.text = "落子无声，落笔有情"
	sign.add_theme_font_override("font", GufengTheme.display_font())
	sign.add_theme_font_size_override("font_size", 11)
	sign.add_theme_color_override("font_color", Color(GufengTheme.INK_SOFT, 0.70))
	vb.add_child(sign)

## 在容器里插一条 1px 的墨色分隔线。
func _rule(parent: Node) -> void:
	var r := ColorRect.new()
	r.color = Color(GufengTheme.INK, 0.24)
	r.custom_minimum_size = Vector2(0, 1)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(r)

## 双助手：Main 在 add_child 前写属性；若已经建好，也可用本方法即时换字。
func set_assistant(who: String, tagline: String, mark := "") -> void:
	assistant_name = who if who.strip_edges() != "" else "Azure"
	assistant_tagline = tagline
	assistant_mark = mark if mark.strip_edges() != "" else assistant_name.substr(0, 1).to_upper()
	if _name_label != null:
		_name_label.text = assistant_name
	if _title_label != null:
		_title_label.text = "围棋陪练"
	if _sub_label != null:
		_sub_label.text = assistant_tagline
	if _mark_label != null:
		_mark_label.text = assistant_mark

## 首次启动 vs 对局中按 Esc：只换主按钮与提示行的措辞，其余一字不动。
## 对局中回来时**没有「继续」语义**：进入就是新的一局（`Main` 会清棋盘并 reset 后端）。
func set_restart_mode(on: bool) -> void:
	if _primary != null:
		_primary.text = "开始新对局" if on else "开始对局"
	if _hint != null:
		_hint.text = ("Esc 开始新对局（上一局不保留） · 左键落子，右键拖拽旋转视角" if on
			else "左键落子，右键拖拽旋转视角 · 对局中按 Esc 回主界面")

## 从桌宠独立窗口拉起：继续 backend 里的上一局，不提示「上一局不保留」。
func set_resume_mode() -> void:
	if _primary != null:
		_primary.text = "继续对局"
	if _hint != null:
		_hint.text = "棋局与记忆都保留着 · 左键落子，右键拖拽旋转视角 · Esc 回主界面"

## 主按钮文字（门卫用；不暴露内部节点）
func primary_text() -> String:
	return _primary.text if _primary != null else ""

## 「退出」按钮的措辞：有桌宠时 Main 会改成「回桌宠」（不退出程序）
func set_quit_text(text: String) -> void:
	if _quit_btn != null:
		_quit_btn.text = text
		_quit_btn.tooltip_text = "退出正式界面，回到桌面上的 %s" % assistant_name if text == "回桌宠" else ""

## 整块封面的不透明度（0..1）：淡入淡出由 `Main` 运镜时调用
func set_alpha(a: float) -> void:
	modulate.a = clampf(a, 0.0, 1.0)

## 当前封面不透明度（0..1），供 Main 判断淡入淡出的进度。
func alpha_value() -> float:
	return modulate.a

## 淡出：开始对局时先让封面化进纸里（0.35s 左右），再飞相机
func fade_out(dur := 0.35) -> void:
	if dur <= 0.0:
		set_alpha(0.0)
		return
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, dur).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	await tw.finished

## 淡入：从主界面飞远之后，封面再浮上来
func fade_in(dur := 0.45) -> void:
	if dur <= 0.0:
		set_alpha(1.0)
		return
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 1.0, dur).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	await tw.finished

## 显示封面并把焦点交给主按钮（Enter 可直接开局）。
func open() -> void:
	visible = true
	if _primary != null:
		_primary.grab_focus()

## 隐藏封面并释放主按钮焦点（看不见的按钮不能再吃 Enter）。
func close() -> void:
	visible = false
	if _primary != null and _primary.has_focus():
		_primary.release_focus()                  # 藏起来还占着焦点：Enter 会打到看不见的按钮上

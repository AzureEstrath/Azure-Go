extends SceneTree
## 桌宠外壳（PetView / Launcher）纯函数与布局自检。
## 运行：godot --headless --path game --script res://tests/test_pet_shell.gd

var _total := 0
var _fail := 0

var _view_script = null
var _shell_script = null
var _launcher_script = null

## 只记录「有没有真的出声」，避免 headless 测试拉起系统语音进程。
class FakeTTS extends Node:
	var enabled := true
	var system_lines: Array[String] = []
	var fillers: Array[String] = []

	func set_suppress_system(_on: bool) -> void:
		pass

	func speak_system(text: String, _seq: int, _kind: String) -> void:
		system_lines.append(text)

	func play_audio(_body: PackedByteArray, _seq: int, _kind: String) -> void:
		pass

	func play_filler(kind: String, _force: bool) -> void:
		fillers.append(kind)

	func set_mood_pitch(_pitch: float) -> void:
		pass

class FakeAgent extends Node:
	var fetched: Array[String] = []
	var reset_calls := 0
	var reset_callback = null
	var health_assistant := "azure"
	var health_calls := 0
	var history_assistant := "azure"
	var history_items: Array = []
	var history_calls := 0

	func fetch_bytes(path: String, _method: int, _headers: Dictionary,
			_callback: Callable, _timeout: float) -> void:
		fetched.append(path)

	func fetch_health(callback: Callable) -> void:
		health_calls += 1
		callback.call(true, 200, {"assistant": health_assistant})

	func fetch_chat_history(_limit: int, callback: Callable) -> void:
		history_calls += 1
		callback.call(true, 200, {"assistant": history_assistant, "items": history_items})

	func fetch_mood(_callback: Callable) -> void:
		pass

	func fetch_life(_callback: Callable) -> void:
		pass

	func reset_test_data(callback: Callable) -> void:
		reset_calls += 1
		reset_callback = callback

func _initialize() -> void:
	_view_script = preload("res://scripts/app/PetView.gd")
	_shell_script = preload("res://scripts/app/PetShell.gd")
	_launcher_script = preload("res://scripts/app/Launcher.gd")
	_run()

func _check(name: String, ok: bool) -> void:
	_total += 1
	if ok:
		print("  PASS  ", name)
	else:
		_fail += 1
		print("  FAIL  ", name)

func _agenda_row_with(wrap, needle: String):
	"""清单行：按标题找（行首是时间列，不再把整行文字拼成一条 Label）。"""
	if wrap == null:
		return null
	for c in wrap.get_children():
		if c is HBoxContainer:
			for ch in c.get_children():
				if ch is Label and str(ch.text).contains(needle):
					return c
	return null

func _agenda_has_label(wrap, needle: String) -> bool:
	"""清单里的独立文字（日期分组标题 / 汇总标题）。"""
	if wrap == null:
		return false
	for c in wrap.get_children():
		if c is Label and str(c.text).contains(needle):
			return true
	return false

func _agenda_button_count(row) -> int:
	var n := 0
	if row == null:
		return 0
	for c in row.get_children():
		if c is Button:
			n += 1
	return n

func _run() -> void:
	print("[petshell] 桌宠外壳自检（尺寸 / 菜单 / 聊天 / 拖动 / 启动判断）")
	await _test_view()
	_test_shell_static()
	_test_launcher()
	await _test_shell_instance()
	if _fail == 0:
		print("[petshell] PASS：", _total, " 项断言全部通过")
	else:
		print("[petshell] FAIL：", _total, " 项断言中 ", _fail, " 项失败")
	quit(0 if _fail == 0 else 1)

func _test_view() -> void:
	var host := Control.new()
	host.size = Vector2(240, 280)
	root.add_child(host)
	var v = _view_script.new()
	v.pet_height = 160
	host.add_child(v)
	await process_frame
	await process_frame
	_check("PetView 能装入场景树", is_instance_valid(v))
	_check("默认高度 160", v.pet_height == 160)
	var tex: TextureRect = v.get_node_or_null("PetBody/PetTexture")
	_check("完整贴图已加载", tex != null and tex.texture != null)
	if tex != null:
		_check("贴图保持原始比例、不裁切", tex.stretch_mode == TextureRect.STRETCH_KEEP_ASPECT_CENTERED)
		_check("贴图随容器铺开（不是固定小图）", tex.expand_mode == TextureRect.EXPAND_IGNORE_SIZE)
		_check("桌宠使用圆形遮罩材质", tex.material is ShaderMaterial
			and tex.material.shader != null)
	var pet_rect: Rect2 = v._pet_rect_for(Vector2i(240, 280))
	_check("桌宠区域为正方形（圆形头像不变形）",
		is_equal_approx(pet_rect.size.x, pet_rect.size.y))

	var menu = v.get_node_or_null("PetMenu")
	_check("右键菜单存在", menu != null)
	_check("菜单默认收起", not v.is_menu_open())
	v.open_menu(Vector2(120, 190))
	await process_frame
	_check("菜单能打开", v.is_menu_open())
	_check("菜单完整落在窗口内", menu != null
		and menu.position.x + menu.size.x <= v.size.x + 0.5
		and menu.position.y + menu.size.y <= v.size.y + 0.5)
	var veil = v.get_node_or_null("PetMenuVeil")
	_check("菜单有可点击的薄纱背景", veil != null and veil.visible)
	v.close_menu()
	_check("菜单能收起", not v.is_menu_open())
	_check("聊天面板有聊天预制音开关", v._prebuilt_check != null)
	_check("聊天面板有思考档选项（无/低/中/强）", v._think_buttons.size() == 4)
	v.set_think_level(2)
	_check("思考档能同步配置", v._think_level == 2)
	_check("聊天标题条有圆形头像", v._chat_avatar != null
		and v._chat_avatar.material is ShaderMaterial)
	var clear_btn: Button = menu.find_child("ClearTestData", true, false)
	_check("右键菜单有测试数据清理按钮", clear_btn != null)
	_check("菜单遮罩不再压黑背景", v._menu_veil.color.a <= 0.01)
	var reset_calls := [0]
	v.test_reset_requested.connect(func(): reset_calls[0] += 1)
	v._on_clear_data_pressed()
	_check("清理按钮第一次点击进入确认", clear_btn != null
		and clear_btn.text == "再点一次确认")
	v._on_clear_data_pressed()
	_check("清理按钮第二次点击发出请求", reset_calls[0] == 1 and not v.is_menu_open())
	var toggled := [true]
	v.prebuilt_tts_toggled.connect(func(on: bool): toggled[0] = on)
	v.set_prebuilt_tts(true)
	v._prebuilt_check.button_pressed = false
	_check("预制音开关会发出信号", not toggled[0])

	v.append_chat("user", "你好")
	v.append_chat("assistant", "在呢。")
	v.open_chat()
	await process_frame
	await process_frame
	_check("聊天面板能打开", v.is_chat_open())
	var chat_rect := Rect2(v._chat.position, v._chat.size)
	_check("窄窗口聊天面板完整在视口内",
		chat_rect.end.x <= v.size.x + 0.5 and chat_rect.end.y <= v.size.y + 0.5)
	var scroll = v.get_node_or_null("ChatPanel").get_child(0).get_child(2)
	var log = scroll.get_child(0)
	var rows = log.get_children()
	_check("聊天有两行", rows.size() == 2)
	if rows.size() == 2:
		var user_bubble: Control = rows[0].find_child("Bubble", true, false)
		var ai_bubble: Control = rows[1].find_child("Bubble", true, false)
		_check("玩家消息在右、Azure 在左",
			user_bubble.get_global_rect().position.x > ai_bubble.get_global_rect().position.x)
		_check("聊天消息带本地时间", rows[1].find_child("ChatTime", true, false) != null)
	v.close_chat()
	await process_frame
	_check("聊天面板能收起", not v.is_chat_open())
	_check("聊天记录保留在面板里", log.get_child_count() == 2)

	# v4.4.0：极窄视口也要保住输入 / 发送；头像、副标题与“思考”文字让位。
	var narrow_host := Control.new()
	narrow_host.size = Vector2(200, 260)
	root.add_child(narrow_host)
	var narrow = _view_script.new()
	narrow.pet_height = 160
	narrow_host.add_child(narrow)
	await process_frame
	await process_frame
	narrow.open_chat()
	await process_frame
	await process_frame
	var narrow_rect := Rect2(narrow._chat.position, narrow._chat.size)
	_check("极窄窗口聊天面板仍在视口内",
		narrow_rect.end.x <= narrow.size.x + 0.5 and narrow_rect.end.y <= narrow.size.y + 0.5)
	_check("极窄窗口让位思考文字与预制音文字",
		not narrow._think_label.visible and narrow._prebuilt_check.text == "")
	_check("极窄窗口四个思考档仍完整", narrow._think_buttons.size() == 4)
	narrow.close_chat()
	narrow_host.queue_free()
	v.append_chat("assistant", "[[tone:proud]] {轻轻点头} 记着呢")
	var last_row = log.get_child(log.get_child_count() - 1)
	var last_text: Label = last_row.find_child("BubbleText", true, false)
	_check("聊天气泡不显示语气 / 动作标记",
		last_text.text.contains("记着呢") and not last_text.text.contains("tone")
		and not last_text.text.contains("轻轻点头"))
	var mood_rows: int = log.get_child_count()
	v.append_chat("assistant", "[[mood:+0.15,+0.25,+0.10]]")
	_check("纯情绪标记不进入聊天气泡", log.get_child_count() == mood_rows)

	# v4.2.6：后端历史暂时为空也不能清空当前会话；非空历史与现有消息合并、不重复。
	var keep_n: int = log.get_child_count()
	v.set_chat_history([])
	_check("空历史不清空当前聊天", log.get_child_count() == keep_n)
	v.set_chat_history([
		{"user_text": "昨天的约定", "reply_text": "记着呢。"},
		{"user_text": "你好", "reply_text": "在呢。"},
	])
	_check("历史与当前会话合并且不重复",
		log.get_child_count() == keep_n + 2 and v._chat_items.size() == keep_n + 2)
	var dup_n: int = log.get_child_count()
	v.append_chat("assistant", "重复测试")
	var dup_one: int = log.get_child_count()
	v.append_chat("assistant", "重复测试")
	_check("紧邻同角色同文本回复不重复",
		dup_one == dup_n + 1 and log.get_child_count() == dup_one)

	v.clear_chat()
	_check("测试清理能强制清空聊天面板",
		log.get_child_count() == 0 and v._chat_items.is_empty())

	v.open_files()
	await process_frame
	_check("资料面板能打开", v.is_files_open())
	_check("资料面板存在", v.get_node_or_null("FilesPanel") != null)
	_check("小窗口面板占满时宠物让位（不挡文字）", not v._pet_anchor.visible)
	var panel_rect := Rect2(v._files.position, v._files.size)
	_check("窄窗口资料面板完整在视口内",
		panel_rect.end.x <= v.size.x + 0.5 and panel_rect.end.y <= v.size.y + 0.5)
	_check("窄窗口关闭按钮可达", v._files_close != null
		and v._files_close.get_global_rect().end.x <= v.get_global_rect().end.x + 0.5)
	_check("窄窗口操作按钮折成两列",
		v._files_actions.columns == 2 and v._files_bottom.columns == 2)
	var buttons_inside := true
	for b in v._files_actions.get_children():
		var br: Rect2 = b.get_global_rect()
		if br.end.x > v.get_global_rect().end.x + 0.5 \
				or br.end.y > v.get_global_rect().end.y + 0.5:
			buttons_inside = false
	_check("窄窗口操作按钮都在视口内", buttons_inside)
	_check("资料窗口不再撑到 700 宽", v._files_size().x <= 560)
	v.set_files_info("C:/inbox", [{"name": "a.png"}, {"name": "b.pdf"}])
	_check("资料文件列表显示", v._files_rows.get_child_count() == 2)
	v._calendar_month = "2026-10"
	v.set_schedule_items([{"when_text": "2026-10-28 15:30", "title": "评审", "notes": ""}])
	_check("月历默认显示 42 个日格", v._calendar_grid != null
		and v._calendar_grid.get_child_count() == 42)
	_check("月历标题显示年月", v._calendar_title != null
		and v._calendar_title.text.contains("2026") and v._calendar_title.text.contains("10"))
	_check("没有课程时默认不画周表", v._schedule_table == null)
	_check("本月日程列表显示", v._schedule_agenda != null
		and v._schedule_agenda.get_child_count() >= 2)
	_check("复盘按钮存在", v._files_review != null)
	_check("执行反馈 / 复盘信号已定义",
		v.has_signal("schedule_feedback_requested") and v.has_signal("files_review_requested"))
	var agenda_wrap = v._schedule_agenda
	var task_row = _agenda_row_with(agenda_wrap, "评审")
	_check("普通日程行带完成 / 推迟按钮",
		task_row != null and _agenda_button_count(task_row) >= 2)
	_check("普通日程行显示自动分级",
		task_row != null and str(task_row.get_child(1).text).contains("[待排]"))
	_check("普通日程行只占一行文字（标题省略）",
		task_row != null and int(task_row.get_child(1).max_lines_visible) == 1
		and bool(task_row.get_child(1).clip_text))
	_check("日程清单按天分组、不再重复年份",
		_agenda_has_label(agenda_wrap, "10-28 周三")
		and not _agenda_has_label(agenda_wrap, "2026-10-28"))
	# v4.7.0：Azure 自己排的复习：标「规划」、有完成 + 取消规划，取消发整组 id。
	var cancelled_groups: Array[String] = []
	v.schedule_plan_cancel_requested.connect(func(g: String): cancelled_groups.append(g))
	_check("Azure 规划取消信号已定义", v.has_signal("schedule_plan_cancel_requested"))
	v.set_schedule_items([{
		"when_text": "2026-10-29 18:00-18:50（Azure 规划）",
		"title": "复习：英语考试 · 第1/4次", "notes": "Azure 规划",
		"owner": "azure", "plan_group": "exam:9", "status": "planned",
	}])
	var plan_agenda = v._schedule_agenda
	var plan_row = _agenda_row_with(plan_agenda, "复习：英语考试")
	_check("Azure 规划行带 [规划] 标签",
		plan_row != null and str(plan_row.get_child(1).text).contains("[规划]"))
	_check("Azure 规划行有完成 / 取消按钮",
		plan_row != null and _agenda_button_count(plan_row) == 2)
	var cancel_btn: Button = null
	if plan_row != null:
		for ch in plan_row.get_children():
			if ch is Button and str(ch.text) == "取消":
				cancel_btn = ch
	_check("Azure 规划行能找到取消按钮", cancel_btn != null)
	if cancel_btn != null:
		cancel_btn.pressed.emit()
	_check("取消规划发出整组 id",
		cancelled_groups.size() == 1 and cancelled_groups[0] == "exam:9")
	v.show_month()
	v._shift_month(1)
	_check("月历能翻到下个月", v._calendar_title != null
		and v._calendar_title.text.contains("11"))
	v._shift_month(-1)
	_check("月历能翻回本月", v._calendar_title != null
		and v._calendar_title.text.contains("10"))
	var click_ev := InputEventMouseButton.new()
	click_ev.button_index = MOUSE_BUTTON_LEFT
	click_ev.pressed = true
	v._on_calendar_cell_input(click_ev, "2026-10-29")
	_check("点月历日期进入那一周", v._schedule_view == "week"
		and v._week_start == "2026-10-26")
	v._open_current_week()
	_check("本周按钮回到当前周", v._week_start == "" and v._schedule_view == "week")
	v.show_month()
	_check("月历按钮能回到月历", v._calendar_grid != null)
	await process_frame
	await process_frame
	_check("窄窗口月历网格不超出面板", v._calendar_grid != null
		and v._calendar_grid.size.x <= v._files.size.x + 0.5)
	v.set_schedule_items([
		{"when_text": "2026-10-28 周三 第1-2节 08:00-09:35",
		 "title": "高等数学", "teacher": "张老师", "location": "综合楼101",
		 "date": "2026-10-28", "weekday": 2, "period": "1-2",
		 "period_start": 1, "period_end": 2, "start_time": "08:00", "end_time": "09:35"},
		{"when_text": "2026-10-27 周二 第6-7节 13:30-15:05",
		 "title": "学术英语", "teacher": "李老师", "location": "综合楼203",
		 "date": "2026-10-27", "weekday": 1, "period": "6-7",
		 "period_start": 6, "period_end": 7, "start_time": "13:30", "end_time": "15:05"},
	])
	v.show_week_for_date("2026-10-28")
	_check("点日期能打开对应周", v._week_start == "2026-10-26"
		and v._week_title != null and v._week_title.text.contains("10月"))
	_check("周课表网格生成", v._schedule_table != null)
	_check("课程块跨节落在网格里", v._schedule_table.get_child_count() > 7 + 12)
	_check("表格宽度按面板铺开（窄窗口也保留 7 天）", v._schedule_table.custom_minimum_size.x >= 280.0
		and v._schedule_table.custom_minimum_size.x <= 480.0)
	v.set_schedule_items([
		{"title": "高等数学", "teacher": "张老师", "location": "综合楼101",
		 "date": "2026-10-28", "weekday": 2, "period": "1-2", "period_start": 1,
		 "period_end": 2, "start_time": "08:00", "end_time": "09:35"},
		{"title": "高等数学", "teacher": "张老师", "location": "综合楼101",
		 "date": "2026-11-04", "weekday": 2, "period": "1-2", "period_start": 1,
		 "period_end": 2, "start_time": "08:00", "end_time": "09:35"},
	])
	_check("同一门课跨周扫描只留一格", v._schedule_table.get_child_count() == 7 + 12 + 1)
	v.show_week_for_date("2026-11-04")
	_check("下一周只显示它自己的课表", v._schedule_table != null
		and v._schedule_table.get_child_count() == 7 + 12 + 1)
	v._calendar_month = "2026-11"
	v.show_month()
	await process_frame
	await process_frame
	var cell_1104 := false
	var cell_1111 := false
	for cell in v._calendar_grid.get_children():
		if not (cell is PanelContainer):
			continue
		var cdate := str(cell.get_meta("calendar_date", ""))
		var has_math := _calendar_cell_has_text(cell, "高等数学")
		if cdate == "2026-11-04":
			cell_1104 = has_math
		elif cdate == "2026-11-11":
			cell_1111 = has_math
	_check("月历只在课程真实日期显示", cell_1104 and not cell_1111)
	v.show_week_for_date("2026-10-26")
	_check("自动排班 / 归档 / 清理按钮存在",
		v._files_auto_plan != null and v._files_archive != null and v._files_cleanup != null)
	v.show_reminder("到点了：「高等数学」，别忘了。")
	_check("事务提醒卡能弹出", v._reminder != null and v._reminder.visible
		and v._reminder_label.text.contains("高等数学"))
	v._reminder.visible = false
	var block = null
	for c in v._schedule_table.get_children():
		if c is Panel:
			block = c
			break
	if block != null:
		_check("课程块不再使用原生黑底 tooltip", block.tooltip_text == "")
		v._show_hover_card(block, {"title": "高等数学", "when_text": "2026-10-28 周三 第1-2节",
			"teacher": "张老师", "location": "综合楼101",
			"grade": "fixed", "grade_label": "固定课程"})
		_check("悬停展开卡显示完整课程信息",
			v._hover_card.visible and v._hover_label.text.contains("综合楼101"))
		_check("悬停展开卡显示课程分级",
			v._hover_label.text.contains("分级：固定课程"))
		v._hide_hover_card()
	else:
		_check("悬停展开卡显示完整课程信息", false)
	host.size = Vector2(360, 540)
	await process_frame
	await process_frame
	v.set_schedule_items([
		{"id": 1, "title": "高等数学", "teacher": "张老师", "location": "综合楼101",
		 "date": "2026-10-28", "weekday": 2, "period": "1-2",
		 "period_start": 1, "period_end": 2, "start_time": "08:00",
		 "end_time": "09:35", "kind": "course", "status": "planned"},
		{"id": 4, "title": "班级篮球赛（A 队 VS B 队）",
		 "when_text": "2026-10-29 周四 12:00-13:00", "weekday": 3, "period": "",
		 "period_start": 0, "start_ts": 1793246400, "start_time": "12:00",
		 "end_time": "13:00", "kind": "task", "status": "planned",
		 "grade": "committed", "grade_label": "已约定", "location": "体育馆",
		 "priority": 50, "duration_min": 60},
		{"id": 5, "title": "班级足球赛（A 队 VS C 队）",
		 "when_text": "2026-10-29 周四 12:20-13:20", "weekday": 3, "period": "",
		 "period_start": 0, "start_ts": 1793247600, "start_time": "12:20",
		 "end_time": "13:20", "kind": "task", "status": "planned",
		 "grade": "committed", "grade_label": "已约定", "location": "体育馆",
		 "priority": 50, "duration_min": 60},
	])
	await process_frame
	var event_wrap = v._schedule_agenda
	var event_row = _agenda_row_with(event_wrap, "篮球赛")
	_check("聊天公告提取的活动按普通日程显示并标为约定",
		event_row != null and str(event_row.get_child(1).text).contains("篮球赛")
		and str(event_row.get_child(1).text).contains("[约定]"))
	_check("360 宽也能完整显示 7 天", v._schedule_table != null
		and v._timetable.has("col_w")
		and float(v._timetable.get("col_w", 0.0)) * 7.0 + 44.0
			<= float(v._timetable.get("width", 0.0)) + 0.5)
	var event_block = null
	if v._schedule_table != null:
		for c in v._schedule_table.get_children():
			if c is Panel and c.has_meta("sched_item"):
				var meta: Dictionary = c.get_meta("sched_item")
				if str(meta.get("title", "")).contains("篮球赛") \
						or str(meta.get("notes", "")).contains("篮球赛"):
					event_block = c
					break
	_check("同一格多个约定合并成一个块", event_block != null
		and str(event_block.get_meta("sched_item").get("title", "")) == "2 项约定")
	_check("合并块在悬停卡里列出两场比赛", event_block != null
		and str(event_block.get_meta("sched_item").get("notes", "")).contains("足球赛"))
	_check("定时约定块也不使用原生黑底 tooltip", event_block != null
		and event_block.tooltip_text == "")
	var event_lbl = event_row.get_child(1) if event_row != null else null
	_check("日程行不再使用原生黑底 tooltip", event_lbl != null
		and event_lbl.tooltip_text == "")
	if event_lbl != null:
		v._show_hover_card(event_lbl, event_lbl.get_meta("sched_item"))
		_check("日程行悬停只显示一张自绘卡",
			v._hover_card.visible and v._hover_label.text.contains("篮球赛"))
		_check("悬停卡显示排班理由",
			v._hover_label.text.contains("排班理由："))
		v._hide_hover_card()

	# v4.2.6：与课程同格的约定不再消失——课程块底部画窄条；月历日格优先列事务。
	v.set_schedule_items([
		{"id": 20, "title": "体育足球", "date": "2026-10-30", "weekday": 4,
		 "period": "6-7", "period_start": 6, "period_end": 7,
		 "start_time": "13:30", "end_time": "15:05", "kind": "course",
		 "status": "planned", "grade": "fixed"},
		{"id": 21, "title": "电脑线上会议",
		 "when_text": "2026-10-30 周五 15:00-16:00", "date": "2026-10-30",
		 "weekday": 4, "start_time": "15:00", "end_time": "16:00",
		 "kind": "task", "status": "planned", "grade": "committed",
		 "duration_min": 60},
	])
	v.show_week_for_date("2026-10-30")
	var course_block = null
	var overlap_block = null
	if v._schedule_table != null:
		for c in v._schedule_table.get_children():
			if c is Panel and c.has_meta("sched_item"):
				var meta: Dictionary = c.get_meta("sched_item")
				if str(meta.get("title", "")) == "体育足球":
					course_block = c
				elif str(meta.get("title", "")) == "电脑线上会议":
					overlap_block = c
	_check("与课程同格的约定仍然画进周表", overlap_block != null)
	_check("同格约定改为底部窄条、不遮住课程",
		overlap_block != null and course_block != null
		and overlap_block.size.y <= float(v.TABLE_ROW_H)
		and overlap_block.position.y >= course_block.position.y + course_block.size.y - 20.0)
	v._calendar_month = "2026-10"
	v.show_month()
	await process_frame
	var day_cell = null
	for cell in v._calendar_grid.get_children():
		if cell is PanelContainer and str(cell.get_meta("calendar_date", "")) == "2026-10-30":
			day_cell = cell
			break
	_check("满课日的约定在月历日格优先显示",
		day_cell != null and _calendar_cell_has_text(day_cell, "电脑线上会议"))

	# 已经结束的星期型事件：不再自动重排，但仍应留在它所属那一周的周表里。
	v.set_schedule_items([
		{"id": 4, "title": "班级篮球赛",
		 "when_text": "2026-10-29 周四 12:00-13:00", "weekday": 3, "period": "",
		 "period_start": 0, "start_ts": 1793246400, "start_time": "12:00",
		 "end_time": "13:00", "kind": "task", "status": "planned",
		 "grade": "closed", "grade_label": "已结束", "location": "体育馆",
		 "priority": 50, "duration_min": 60},
		{"id": 5, "title": "班级足球赛",
		 "when_text": "2026-10-29 周四 12:20-13:20", "weekday": 3, "period": "",
		 "period_start": 0, "start_ts": 1793247600, "start_time": "12:20",
		 "end_time": "13:20", "kind": "task", "status": "planned",
		 "grade": "closed", "grade_label": "已结束", "location": "体育馆",
		 "priority": 50, "duration_min": 60},
	])
	v.show_week_for_date("2026-10-29")
	var closed_block = null
	if v._schedule_table != null:
		for c in v._schedule_table.get_children():
			if c is Panel and c.has_meta("sched_item") \
					and str(c.get_meta("sched_item").get("title", "")) == "2 项约定":
				closed_block = c
				break
	_check("已结束的两条约定仍留在本周周表", closed_block != null)
	_check("已结束的合并块标为已结束", closed_block != null
		and str(closed_block.get_meta("sched_item").get("grade", "")) == "closed")
	var closed_row = _agenda_row_with(v._schedule_agenda, "班级篮球赛")
	_check("已结束的清单行不再给完成 / 推迟按钮",
		closed_row != null and _agenda_button_count(closed_row) == 0)
	_check("已结束的清单行标为已结束",
		closed_row != null and str(closed_row.get_child(1).text).contains("（已结束）"))
	# 完成的任务也不能从周表消失（后端 include_done + 前端允许 done）。
	v.set_schedule_items([{
		"id": 6, "title": "交实验报告",
		"when_text": "2026-10-29 周四 19:00-20:00", "date": "2026-10-29",
		"weekday": 3, "period": "", "period_start": 0, "start_ts": 1793271600,
		"start_time": "19:00", "end_time": "20:00", "kind": "task",
		"status": "done", "grade": "closed", "grade_label": "已结束",
		"duration_min": 60,
	}])
	v.show_week_for_date("2026-10-29")
	var done_block = null
	if v._schedule_table != null:
		for c in v._schedule_table.get_children():
			if c is Panel and c.has_meta("sched_item") \
					and str(c.get_meta("sched_item").get("title", "")) == "交实验报告":
				done_block = c
				break
	_check("完成的任务仍留在周表", done_block != null
		and str(done_block.get_meta("sched_item").get("status", "")) == "done")
	_check("完成的任务悬停显示已完成", done_block != null
		and v._grade_text(done_block.get_meta("sched_item")).contains("已完成"))
	host.size = Vector2(544, 520)
	await process_frame
	await process_frame
	var wide_rect := Rect2(v._files.position, v._files.size)
	_check("宽窗口操作按钮恢复一行",
		v._files_actions.columns == 4 and v._files_bottom.columns == 3)
	_check("宽窗口资料面板完整在视口内",
		wide_rect.end.x <= v.size.x + 0.5 and wide_rect.end.y <= v.size.y + 0.5)
	_check("宽窗口重新显示操作提示", v._files_help.visible)
	v.close_files()
	await process_frame
	_check("资料面板能收起", not v.is_files_open())
	_check("收起后面板让出的宠物回来", v._pet_anchor.visible)
	v.queue_free()
	host.queue_free()

func _test_shell_static() -> void:
	_check("localhost 是本地后端", _shell_script._is_local_url("http://127.0.0.1:8000"))
	_check("LAN host 不是本地后端", not _shell_script._is_local_url("http://192.168.1.8:8000"))
	_check("https 域名不是本地后端", not _shell_script._is_local_url("https://api.example.com/v1"))
	_check("离开不到 15 分钟不主动寒暄", _shell_script.away_notice(300.0) == "")
	_check("离开 20 分钟会说回来啦", _shell_script.away_notice(1200.0) != "")
	_check("离开一天以上会提上次聊到哪", _shell_script.away_notice(90000.0).contains("上次"))
	_check("离开时长的脏值不冒泡", _shell_script.away_notice(NAN) == "")
	_check("普通台词原样显示", _shell_script.clean_display_text("嗯，我在。") == "嗯，我在。")
	var schedule_text: String = _shell_script.clean_display_text(
		'[{"date":"2026-10-28","time":"08:00","title":"无机化学实验","notes":"李老师 @综合楼103"}]')
	_check("日程 JSON 只转一句自然确认", schedule_text == "嗯，记下了。")
	_check("半截 JSON 不显示成 [", _shell_script.clean_display_text("[{") == "")
	_check("认不出的 JSON 不显示", _shell_script.clean_display_text('{"foo":1}') == "")
	_check("句首 [笑] 不会被当成 JSON", _shell_script.clean_display_text("[笑] 好呀") == "[笑] 好呀")
	_check("句首长动作标签原样保留", _shell_script.clean_display_text("{轻轻叹了口气}") == "{轻轻叹了口气}")
	_check("精力低时主动搭话间隔变长", _shell_script.idle_mood_scale(0.2, 0.2) > 1.1)
	_check("无聊高时主动搭话更频繁", _shell_script.idle_mood_scale(0.7, 0.9) < 1.0)
	_check("助手开口基线不超过 20 秒", _shell_script.IDLE_FIRST_SEC <= 20.0)
	_check("低精力也不会把开口间隔放到沉默", _shell_script.idle_mood_scale(0.0, 0.0) <= 1.5)
	_check("精力低时窥屏更少", _shell_script.peek_mood_scale(0.2, 0.2) > 1.1)
	_check("无聊高时窥屏更频繁", _shell_script.peek_mood_scale(0.7, 0.9) < 1.0)
	var h_noise0: float = _shell_script.humanized_idle_delay_sec(
		0.72, 0.16, 0.35, 0.5, 0.5, 0.58, 0.30, "下午", 0, 0.0, 0.5)
	var h_noise1: float = _shell_script.humanized_idle_delay_sec(
		0.72, 0.16, 0.35, 0.5, 0.5, 0.58, 0.30, "下午", 0, 1.0, 0.5)
	_check("开口节奏不是固定间隔", not is_equal_approx(h_noise0, h_noise1))
	var h_unanswered: float = _shell_script.humanized_idle_delay_sec(
		0.72, 0.16, 0.35, 0.5, 0.5, 0.58, 0.30, "下午", 3, 0.0, 0.5)
	_check("连续没人接话会读空气拉长", h_unanswered > h_noise0)
	var h_night: float = _shell_script.humanized_idle_delay_sec(
		0.72, 0.16, 0.35, 0.5, 0.5, 0.58, 0.30, "深夜", 0, 0.0, 0.5)
	_check("深夜比下午更克制", h_night > h_noise0)
	var h_burst: float = _shell_script.humanized_idle_delay_sec(
		0.72, 0.16, 0.35, 0.5, 0.5, 0.58, 0.30, "下午", 0, 0.0, 0.10)
	_check("偶尔会有短追问", h_burst < h_noise0)
	var h_long: float = _shell_script.humanized_idle_delay_sec(
		0.72, 0.16, 0.35, 0.5, 0.5, 0.58, 0.30, "下午", 0, 0.0, 0.99)
	_check("偶尔会有长停顿", h_long > h_noise0)
	_check("人格化节奏有上限", h_long <= 150.0)
	# v5.0.9：主动发言习惯按助手不同（Snowink 更慢、Bordeaux 更快；纯函数参数化）。
	var snow_params := AssistantProfiles.proactive("snowink")
	var bdx_params := AssistantProfiles.proactive("bordeaux")
	var h_snow: float = _shell_script.humanized_idle_delay_sec(
		0.72, 0.16, 0.35, 0.5, 0.5, 0.58, 0.30, "下午", 0, 0.0, 0.5, snow_params)
	var h_bdx: float = _shell_script.humanized_idle_delay_sec(
		0.72, 0.16, 0.35, 0.5, 0.5, 0.58, 0.30, "下午", 0, 0.0, 0.5, bdx_params)
	_check("Snowink 主动开口比 Bordeaux 慢", h_snow > h_bdx)
	_check("主动开口参数不越上限", h_snow <= 150.0 and h_bdx >= 18.0)

## 真正装配一次 PetShell（不拉服务、不连后端）：抓「界面没建出来」这类运行时错误。
func _test_shell_instance() -> void:
	var shell = _shell_script.new()
	root.add_child(shell)
	await process_frame
	await process_frame
	_check("PetShell 能装配出桌宠界面", shell.view != null)
	_check("PetShell 发出启动问候", shell.view != null and shell.view._bubble.visible)
	_check("PetShell 创建了后端客户端", shell.agent != null)
	_check("PetShell 创建了语音客户端", shell.tts != null)
	_check("聊天面板勾选状态跟随配置",
		shell.view._prebuilt_check != null
		and shell.view._prebuilt_check.button_pressed == shell.cfg.pet_chat_tts_prebuilt)
	_check("聊天思考档跟随配置",
		shell.view._think_buttons.size() == 4
		and shell.view._think_level == shell.cfg.pet_chat_think_level)
	shell._on_mood({"energy": 0.21, "boredom": 0.81, "affinity": 0.66, "trust": 0.44, "dominance": 0.55})
	_check("桌宠接收精力 / 无聊 / 亲密 / 信任 / 掌控感",
		is_equal_approx(shell._energy, 0.21) and is_equal_approx(shell._boredom, 0.81)
		and is_equal_approx(shell._affinity, 0.66) and is_equal_approx(shell._trust, 0.44)
		and is_equal_approx(shell._dominance, 0.55))
	shell._energy = 0.10
	shell._boredom = 0.10
	var tired_line: String = shell._reaction_line()
	_check("精力低时台词变疲惫",
		tired_line in ["唔…有点没力气。", "让我靠一会儿。", "今天慢一点也没关系吧。"])
	shell._energy = 0.70
	shell._boredom = 0.90
	var bored_line: String = shell._reaction_line()
	_check("无聊高时台词想找人说话",
		bored_line in ["桌面好安静。", "你是不是很久没理我了。", "我在等你说句话。"])
	shell._life_greeted = true
	shell._on_life(true, 0, {"state": {"energy": 0.33, "boredom": 0.44}, "temporal": {}})
	_check("生命时间线刷新慢变量",
		is_equal_approx(shell._energy, 0.33) and is_equal_approx(shell._boredom, 0.44))
	_test_speech_policy(shell)
	_test_chat_schedule_note(shell)
	_test_late_chat_reply(shell)
	_test_test_reset(shell)
	_test_backend_identity_gate(shell)
	shell.queue_free()
	await process_frame

## v4.4.2 测试清理：请求到达后端后，聊天面板清空、busy 归位、情绪回基线。
func _test_test_reset(shell) -> void:
	var fake_agent := FakeAgent.new()
	shell.agent = fake_agent
	shell._chat_busy = true
	shell._chat_awaiting = true
	shell.view.append_chat("user", "清理前的聊天")
	var before: int = shell.view._chat_log.get_child_count()
	shell.view.test_reset_requested.emit()
	_check("测试清理请求到达后端", fake_agent.reset_calls == 1)
	fake_agent.reset_callback.call(true, 200, {
		"ok": true, "removed": 3,
		"mood": {"v": 0.58, "c": 0.55, "a": 0.30, "name": "平静"}})
	_check("清理后聊天面板为空", before > 0
		and shell.view._chat_log.get_child_count() == 0
		and shell.view._chat_items.is_empty())
	_check("清理后聊天 busy / awaiting 归位",
		not shell._chat_busy and not shell._chat_awaiting)
	_check("清理后情绪回到平静基线",
		is_equal_approx(shell._mood_v, 0.58)
		and is_equal_approx(shell._mood_c, 0.55)
		and is_equal_approx(shell._mood_a, 0.30))
	shell.agent = null
	fake_agent.free()

## 双助手安全闸：后端还没切到当前助手时，旧助手的聊天记录不能画进当前窗口。
## （v5.0.1：修「选 Azure 却看到 Bordeaux 历史」的启动竞态。）
func _test_backend_identity_gate(shell) -> void:
	var fake := FakeAgent.new()
	shell.agent = fake
	shell.cfg.assistant_id = "azure"
	fake.health_assistant = "bordeaux"
	shell._net_connected = true
	shell._online = false
	shell._backend_verified = false
	shell._identity_checking = false
	shell._identity_cleared = false
	shell.view.append_chat("assistant", "Bordeaux 旧历史", 0.0)
	shell._verify_backend_identity()
	_check("后端身份不匹配时清空旧助手聊天", shell.view._chat_items.is_empty())
	_check("后端身份不匹配时不放行聊天动作",
		not shell._online and not shell._backend_verified)
	fake.health_assistant = "azure"
	fake.history_items = [{"user_text": "你好", "reply_text": "在呢。"}]
	shell._verify_backend_identity()
	_check("后端身份匹配后才加载聊天历史",
		shell._online and shell._backend_verified
		and shell.view._chat_items.size() == 2)
	# 停掉可能排队的重试定时器，清理替身。
	shell._net_connected = false
	shell._online = false
	shell.agent = null
	fake.free()

## 待机 / 窥屏只允许气泡 + 预制语气；只有聊天面板这一条可以走完整语音。
func _test_speech_policy(shell) -> void:
	var fake_tts := FakeTTS.new()
	var fake_agent := FakeAgent.new()
	shell.tts = fake_tts
	shell.agent = fake_agent
	shell.cfg.tts_enabled = true

	shell._chat_busy = false
	shell._speech_kinds.clear()
	shell._on_speech({"mode": "system", "text": "待机不该念出来", "seq": 1})
	_check("待机 speech 不走系统语音", fake_tts.system_lines.is_empty())

	shell._speech_kinds.append({"kind": "idle", "ts": Time.get_ticks_msec()})
	shell._on_speech({"mode": "system", "text": "走神也不念", "seq": 2})
	_check("走神 speech 不走系统语音", fake_tts.system_lines.is_empty())

	shell.cfg.tts_mode = "system"
	shell._chat_busy = true
	shell._on_speech({"mode": "system", "text": "聊天这句可以念", "seq": 3})
	_check("聊天 speech 允许系统语音",
		fake_tts.system_lines.size() == 1 and fake_tts.system_lines[0] == "聊天这句可以念")

	shell.cfg.tts_mode = "local"
	shell._on_speech({"mode": "system", "text": "本地模式不退化系统", "seq": 4})
	_check("本地模式不退回系统语音", fake_tts.system_lines.size() == 1)

	shell._chat_busy = false
	shell._speech_kinds.clear()
	shell._audio_queue.clear()
	shell._audio_busy = false
	shell._on_speech({"mode": "openai", "id": "idle1", "seq": 5})
	_check("待机合成语音也不会取回", fake_agent.fetched.is_empty())

	shell._chat_busy = true
	shell._on_speech({"mode": "openai", "id": "chat1", "seq": 6})
	_check("聊天合成语音会取回",
		fake_agent.fetched.size() == 1 and fake_agent.fetched[0] == "/api/tts/audio/chat1")

	shell._chat_busy = false
	shell._audio_busy = false
	shell._audio_queue.clear()
	shell.agent = null
	shell.tts = null
	fake_tts.free()
	fake_agent.free()

## 聊天排程补充：不显示额外播报，只当数据刷新信号；也不抢 `_chat_busy`。
func _test_chat_schedule_note(shell) -> void:
	shell.view.open_chat()
	var before: int = shell.view._chat_log.get_child_count()
	shell._chat_busy = true
	shell._on_message("ai_schedule", "好，日程记好了：「组会」（10月30日 周五 15:00）。")
	_check("聊天排程不再插入生硬播报", shell.view._chat_log.get_child_count() == before)
	_check("聊天排程补充不抢聊天 busy", shell._chat_busy)
	# v4.7.0：复习规划说明是无语音 ai_notice；聊天面板开着也要看得到。
	var before_notice: int = shell.view._chat_log.get_child_count()
	shell._on_message("ai_notice", "我按空闲时间给「英语考试」排了 4 次复习。")
	_check("规划说明在聊天面板可见", shell.view._chat_log.get_child_count() == before_notice + 1)
	shell._chat_busy = false
	shell.view.close_chat()

## v4.2.5：60 秒超时只解锁输入，回复仍算「在途」——迟到的这句必须直接进面板；
## 桌宠聊天默认只播预制情绪音，不再等 CosyVoice 合成整句。
func _test_late_chat_reply(shell) -> void:
	var fake_tts := FakeTTS.new()
	var fake_agent := FakeAgent.new()
	shell.tts = fake_tts
	shell.agent = fake_agent
	shell.cfg.tts_enabled = true
	shell.cfg.pet_chat_tts_prebuilt = true

	shell.view.open_chat()
	var before: int = shell.view._chat_log.get_child_count()
	shell._chat_busy = false                 # 60 秒超时已经把忙态清掉
	shell._chat_awaiting = true
	shell._chat_await_since = Time.get_ticks_msec()
	shell._on_message("ai", "记下了，明晚七点数据科学。")
	_check("超时后迟到的聊天回复仍进入面板",
		shell.view._chat_log.get_child_count() == before + 1)
	_check("迟到回复到达后清掉等待态", not shell._chat_awaiting and not shell._chat_busy)
	_check("预制音模式聊天不取回整句语音", fake_agent.fetched.is_empty())
	_check("预制音模式聊天播一句情绪语气", fake_tts.fillers.size() == 1)

	# 面板关着：迟到回复至少用气泡露面，不能悄悄只进历史。
	shell.view.close_chat()
	shell._chat_awaiting = true
	shell._chat_await_since = Time.get_ticks_msec()
	shell._on_message("ai", "面板关着也要冒泡。")
	_check("面板关闭时迟到回复改为气泡", shell.view._bubble.visible)

	# 开关关掉：恢复整句 TTS 的取回路径。
	shell.cfg.pet_chat_tts_prebuilt = false
	shell._chat_awaiting = true
	shell._chat_await_since = Time.get_ticks_msec()
	shell._on_message("ai", "关掉开关就要念出来。")
	shell._on_speech({"mode": "openai", "id": "late1", "seq": 1})
	_check("关闭预制音后聊天恢复整句语音",
		fake_agent.fetched.size() == 1 and fake_agent.fetched[0] == "/api/tts/audio/late1")

	shell._chat_awaiting = false
	shell._audio_queue.clear()
	shell._audio_busy = false
	shell.agent = null
	shell.tts = null
	fake_tts.free()
	fake_agent.free()

## 月历日格里有没有某个文字（日格 = PanelContainer → VBox → Labels）。
func _calendar_cell_has_text(cell, needle: String) -> bool:
	if cell == null or cell.get_child_count() == 0:
		return false
	var vb = cell.get_child(0)
	if vb == null:
		return false
	for lbl in vb.get_children():
		if lbl is Label and str(lbl.text).contains(needle):
			return true
	return false

func _test_launcher() -> void:
	_check("默认配置开桌宠 ⇒ 桌宠外壳",
		not _launcher_script.pick_mode(PackedStringArray([]), false, true))
	_check("配置关桌宠 ⇒ 围棋窗口",
		_launcher_script.pick_mode(PackedStringArray([]), false, false))
	_check("--pet 强制桌宠",
		not _launcher_script.pick_mode(PackedStringArray(["--pet"]), false, false))
	_check("--game 强制围棋",
		_launcher_script.pick_mode(PackedStringArray(["--game"]), false, true))
	_check("--no-pet 强制围棋",
		_launcher_script.pick_mode(PackedStringArray(["--no-pet"]), false, true))
	_check("--shot 走围棋（截图调试）",
		_launcher_script.pick_mode(PackedStringArray(["--shot=x.png"]), false, true))
	_check("无头模式走围棋", _launcher_script.pick_mode(PackedStringArray([]), true, true))
	_check("桌宠位置参数解析",
		_launcher_script.pet_position(PackedStringArray(["--pet-x=120", "--pet-y=80"]))
			== Vector2i(120, 80))
	_check("缺一维不猜桌宠位置",
		_launcher_script.pet_position(PackedStringArray(["--pet-x=120"])) == Vector2i(-1, -1))
	_check("多屏按桌宠位置选屏",
		_launcher_script.screen_for_point(Vector2i(2100, 100),
			[Rect2i(0, 0, 1920, 1080), Rect2i(1920, 0, 1920, 1080)]) == 1)
	_check("落不到任何屏时回主屏",
		_launcher_script.screen_for_point(Vector2i(-50, -50),
			[Rect2i(0, 0, 1920, 1080)]) == 0)
	_check("大屏选择页保持 800×620",
		_launcher_script.select_size_for(Vector2i(2560, 1440)) == Vector2i(800, 620))
	_check("小屏选择页按可用高度收缩",
		_launcher_script.select_size_for(Vector2i(1024, 600)) == Vector2i(800, 552)
		and _launcher_script.select_size_for(Vector2i(800, 500)) == Vector2i(752, 452))
	_check("极小屏保底 480×400（剩余交给页面滚动）",
		_launcher_script.select_size_for(Vector2i(500, 420)) == Vector2i(480, 400))
	# —— 双助手启动选择（v4.8.0）——
	_check("普通启动先显示助手选择页",
		_launcher_script.should_select(PackedStringArray([]), false))
	_check("--assistant=... 跳过选择页",
		not _launcher_script.should_select(PackedStringArray(["--assistant=bordeaux"]), false))
	_check("桌宠拉起的子窗口跳过选择页",
		not _launcher_script.should_select(PackedStringArray(["--from-pet", "--assistant=bordeaux"]), false))
	_check("无头 / 截图不卡在交互页",
		not _launcher_script.should_select(PackedStringArray([]), true)
		and not _launcher_script.should_select(PackedStringArray(["--shot=x.png"]), false))
	_check("--assistant=bordeaux 解析为 bordeaux",
		_launcher_script.assistant_arg(PackedStringArray(["--assistant=bordeaux"])) == "bordeaux")
	_check("--assistant 空格形式也能解析，未知值回落 azure",
		_launcher_script.assistant_arg(PackedStringArray(["--assistant", "Bordeaux"])) == "bordeaux"
		and _launcher_script.assistant_arg(PackedStringArray(["--assistant=unknown"])) == "azure")
	_check("没写 --assistant 时返回空串（触发选择页）",
		_launcher_script.assistant_arg(PackedStringArray([])) == "")
	# —— 启动页品牌（v5.0.9）：选助手之前显示产品名，选定后才显示助手名 ——
	_check("选择前的启动页写 CompassistantGo",
		_launcher_script.launch_brand(true, "Azure") == "CompassistantGo"
		and _launcher_script.launch_brand(true, "Snowink") == "CompassistantGo")
	_check("选定后的启动页写助手名",
		_launcher_script.launch_brand(false, "Azure") == "Azure"
		and _launcher_script.launch_brand(false, "Snowink") == "Snowink")

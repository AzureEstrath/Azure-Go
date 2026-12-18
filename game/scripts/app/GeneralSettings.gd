## 【跨文件】上游：AssistantSelect.gd ｜ 下游：AzureConfig.gd、GufengTheme.gd
extends Control
## 启动选择页的「通用设置」（v5.0.9）。
##
## 这些设置与围棋无关：界面主题、人物自发光、思考模式、语音朗读、LLM 对话 API、窥屏 VLM。
## 以前它们只出现在围棋窗口的「出发前的准备」里；现在在选助手之前就能配好，
## 选完直接进桌宠 / 围棋，不再被设置面板拦一道。
##
## 硬约束：只读写 config.json，不拉起任何服务、不连后端；保存后由调用方决定是否重开选择页。

const ChoiceDialogScript := preload("res://scripts/ui/ChoiceDialog.gd")

signal closed

var cfg: AzureConfig
var _theme_opt: OptionButton
var _glow: HSlider
var _think_opt: OptionButton
var _tts_chk: CheckBox
var _tts_mode_opt: OptionButton
var _tts_voice: LineEdit
var _llm_url: LineEdit
var _llm_model: LineEdit
var _llm_key: LineEdit
var _vlm_chk: CheckBox
var _vlm_port: LineEdit
var _status: Label
var _reset_btn: Button
var _resetting := false

## Godot 回调：铺满窗口、套主题、建面板。
func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	if theme == null:
		theme = GufengTheme.build_theme(GufengTheme.font())
	_build()
	set_process_unhandled_input(true)

## 建遮罩 + 居中纸面 + 滚动内容 + 固定动作区。
func _build() -> void:
	var veil := ColorRect.new()
	veil.color = Color(0.09, 0.08, 0.06, 0.42)
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	veil.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(veil)

	var vp := get_viewport().get_visible_rect().size
	var bw := clampf(vp.x - 48.0, 320.0, 560.0)
	var bh := clampf(vp.y - 48.0, 300.0, 620.0)
	var box := PanelContainer.new()
	box.anchor_left = 0.5
	box.anchor_right = 0.5
	box.anchor_top = 0.5
	box.anchor_bottom = 0.5
	box.offset_left = -bw * 0.5
	box.offset_right = bw * 0.5
	box.offset_top = -bh * 0.5
	box.offset_bottom = bh * 0.5
	box.add_theme_stylebox_override("panel", GufengTheme.panel(16))
	add_child(box)

	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 10)
	box.add_child(outer)

	var title := Label.new()
	title.text = "通用设置"
	title.add_theme_font_override("font", GufengTheme.display_font())
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", GufengTheme.INK)
	outer.add_child(title)

	var sub := Label.new()
	sub.text = "这些设置与围棋无关，选助手之前就可以配好；保存后写回 config.json。"
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.add_theme_font_size_override("font_size", 11)
	sub.add_theme_color_override("font_color", GufengTheme.INK_SOFT)
	outer.add_child(sub)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(scroll)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(vb)

	# —— 外观 ——
	_section(vb, "外观")
	_label(vb, "界面主题（重启游戏后生效）")
	_theme_opt = OptionButton.new()
	_theme_opt.fit_to_longest_item = false
	for t in GufengTheme.theme_options():
		_theme_opt.add_item(str(t["label"]))
		_theme_opt.set_item_metadata(_theme_opt.item_count - 1, str(t["id"]))
	for i in _theme_opt.item_count:
		if str(_theme_opt.get_item_metadata(i)) == cfg.ui_theme:
			_theme_opt.select(i)
			break
	vb.add_child(_theme_opt)

	_label(vb, "人物自发光（VRM 材质，0 = 关闭）")
	_glow = HSlider.new()
	_glow.min_value = 0.0
	_glow.max_value = 1.0
	_glow.step = 0.05
	_glow.value = cfg.avatar_glow
	_glow.custom_minimum_size = Vector2(0, 18)
	vb.add_child(_glow)

	# —— 对话 ——
	_section(vb, "对话模型")
	_label(vb, "思考模式")
	_think_opt = OptionButton.new()
	_think_opt.fit_to_longest_item = false
	_think_opt.add_item("快速：不思考，首字 1~2 秒")
	_think_opt.add_item("中等：先想几句再答")
	_think_opt.add_item("强思考：先推理再回答，更慢")
	_think_opt.selected = clampi(cfg.llm_think_mode, 0, 2)
	vb.add_child(_think_opt)
	_llm_url = _field(vb, "LLM 服务地址", cfg.llm_base_url)
	_llm_model = _field(vb, "模型名", cfg.llm_model)
	_llm_key = _field(vb, "API Key（只有云端需要）", cfg.llm_api_key)
	_llm_key.secret = true

	# —— 语音 ——
	_section(vb, "语音朗读")
	_tts_chk = CheckBox.new()
	_tts_chk.text = "开启语音朗读（关闭 = 只显示文字，最快）"
	_tts_chk.button_pressed = cfg.tts_enabled
	vb.add_child(_tts_chk)
	_label(vb, "朗读方式")
	_tts_mode_opt = OptionButton.new()
	var modes := [
		["本地（CosyVoice / 轻量）", "local"],
		["Windows 系统语音", "system"],
		["OpenAI 兼容云端", "openai"],
		["阿里云 Voice Studio", "aliyun"],
	]
	for m in modes:
		_tts_mode_opt.add_item(str(m[0]))
		_tts_mode_opt.set_item_metadata(_tts_mode_opt.item_count - 1, str(m[1]))
	for i in _tts_mode_opt.item_count:
		if str(_tts_mode_opt.get_item_metadata(i)) == cfg.tts_mode:
			_tts_mode_opt.select(i)
			break
	vb.add_child(_tts_mode_opt)
	_tts_voice = _field(vb, "本地音色（如 azure / nvsheng / 中文女）", cfg.tts_local_voice)

	# —— 窥屏 ——
	_section(vb, "窥屏")
	_vlm_chk = CheckBox.new()
	_vlm_chk.text = "长时间闲置、切到别的窗口时看她一眼"
	_vlm_chk.button_pressed = cfg.vlm_enabled
	vb.add_child(_vlm_chk)
	_vlm_port = _field(vb, "本机 VLM 端口", str(cfg.vlm_port))

	var hint := Label.new()
	hint.text = "提示：主题需要重启游戏；其余设置保存后，下一次进桌宠 / 围棋窗口生效。"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", 10)
	hint.add_theme_color_override("font_color", Color(GufengTheme.INK_SOFT, 0.82))
	outer.add_child(hint)

	# v5.1.0：一键重置的状态行（平时为空，只占一行高度，避免按钮跳动）。
	_status = Label.new()
	_status.text = ""
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_font_size_override("font_size", 10)
	_status.add_theme_color_override("font_color", Color(GufengTheme.INK_SOFT, 0.9))
	outer.add_child(_status)

	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_END
	actions.add_theme_constant_override("separation", 8)
	outer.add_child(actions)
	# 一键重置固定在左下：后面接一根弹簧，把「取消 / 保存」顶到右侧。
	_reset_btn = Button.new()
	_reset_btn.text = "一键重置"
	_reset_btn.tooltip_text = "清空三位助手的全部长期记忆、日程与情绪；不可撤销"
	GufengTheme.apply_button(_reset_btn)
	_reset_btn.add_theme_color_override("font_color", Color(0.72, 0.20, 0.16))
	_reset_btn.pressed.connect(_confirm_reset_all)
	actions.add_child(_reset_btn)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_child(spacer)
	var cancel := Button.new()
	cancel.text = "取消"
	GufengTheme.apply_button(cancel)
	cancel.pressed.connect(_close)
	actions.add_child(cancel)
	var save := Button.new()
	save.text = "保存"
	GufengTheme.apply_seal_button(save)
	save.pressed.connect(_save)
	actions.add_child(save)

## 小节标题：一条细分隔线 + 小字。
func _section(vb: VBoxContainer, text: String) -> void:
	var sep := ColorRect.new()
	sep.color = Color(GufengTheme.INK, 0.12)
	sep.custom_minimum_size = Vector2(0, 1)
	vb.add_child(sep)
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", GufengTheme.INK)
	vb.add_child(l)

## 字段小标题。
func _label(vb: VBoxContainer, text: String) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 11)
	l.add_theme_color_override("font_color", GufengTheme.INK_SOFT)
	vb.add_child(l)

## 单行输入框（带占位与默认值）。
func _field(vb: VBoxContainer, label_text: String, value: String) -> LineEdit:
	_label(vb, label_text)
	var le := LineEdit.new()
	le.text = str(value)
	le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(le)
	return le

## 保存：只写 config.json，不碰服务；随后关闭面板。
func _save() -> void:
	cfg.ui_theme = str(_theme_opt.get_item_metadata(maxi(0, _theme_opt.selected)))
	cfg.avatar_glow = clampf(float(_glow.value), 0.0, 1.0)
	cfg.llm_think_mode = clampi(_think_opt.selected, 0, 2)
	cfg.llm_base_url = _llm_url.text.strip_edges()
	cfg.llm_model = _llm_model.text.strip_edges()
	cfg.llm_api_key = _llm_key.text.strip_edges()
	cfg.tts_enabled = _tts_chk.button_pressed
	cfg.tts_mode = str(_tts_mode_opt.get_item_metadata(maxi(0, _tts_mode_opt.selected)))
	cfg.tts_local_voice = _tts_voice.text.strip_edges()
	cfg.vlm_enabled = _vlm_chk.button_pressed
	var port := _vlm_port.text.strip_edges().to_int()
	if port > 0:
		cfg.vlm_port = port
	cfg.save()
	_close()

## 关闭并通知调用方（选择页可据此刷新卡片 / 保持当前选择）。
func _close() -> void:
	closed.emit()
	queue_free()

# ================= 一键重置（v5.1.0） =================

## 二次确认后执行：确认框明确列出三位助手与「不可撤销」。
func _confirm_reset_all() -> void:
	if _resetting:
		return
	var dlg := ChoiceDialogScript.new()
	dlg.title_text = "一键重置"
	dlg.body_text = ("将清空 Azure / Bordeaux / Snowink 三位助手的\n"
		+ "全部长期记忆、日程与情绪状态，并清空共享日程网页。\n\n"
		+ "棋谱、定式进度与用户画像会保留。此操作不可撤销，确定继续吗？")
	dlg.ok_text = "全部重置"
	dlg.cancel_text = "取消"
	add_child(dlg)
	var yes: bool = await dlg.finished
	dlg.queue_free()
	if yes:
		await _reset_all()

## 依次重置三位助手：后端在线走 HTTP；端口无响应才删本地库（避免删打开中的文件）。
## 任何失败都只写状态行，不中断设置面板。
func _reset_all() -> void:
	if _resetting:
		return
	_resetting = true
	_reset_btn.disabled = true
	_status.text = "正在重置三位助手的记忆、日程与情绪…"
	var ok := 0
	var mem := 0
	var sched := 0
	var offline: Array[String] = []
	var busy: Array[String] = []
	for prof in AssistantProfiles.all():
		var id := str(prof.get("id", ""))
		var port := int(prof.get("backend_port", 0))
		if id == "" or port <= 0:
			continue
		var r: Dictionary = await _reset_one(port)
		if bool(r.get("ok", false)):
			ok += 1
			mem += int(r.get("removed", 0))
			sched += int(r.get("schedule_removed", 0))
		elif not bool(r.get("reachable", false)):
			offline.append(id)
			_wipe_local_db(id)
		else:
			busy.append(id)
	_write_empty_site_schedule()
	_resetting = false
	_reset_btn.disabled = false
	var text := "已重置 %d/%d 位助手 · 记忆 %d 条 · 日程 %d 条" % [
		ok, AssistantProfiles.ORDER.size(), mem, sched]
	if not offline.is_empty():
		text += "；%s 未运行，已清本地库" % ", ".join(offline)
	if not busy.is_empty():
		text += "；%s 正忙，未重置" % ", ".join(busy)
	_status.text = text

## 对单个助手后端 POST /api/testing/reset（all=true）。
## 返回 ok / reachable / removed / schedule_removed；只有 reachable=false 才允许删本地库。
func _reset_one(port: int) -> Dictionary:
	var req := HTTPRequest.new()
	req.timeout = 30.0
	add_child(req)
	var url := "http://127.0.0.1:%d/api/testing/reset" % port
	var err := req.request(url, PackedStringArray(["Content-Type: application/json"]),
		HTTPClient.METHOD_POST, JSON.stringify({"all": true}))
	if err != OK:
		req.queue_free()
		return {"ok": false, "reachable": false, "removed": 0, "schedule_removed": 0}
	var res: Array = await req.request_completed
	req.queue_free()
	if res.is_empty() or int(res[0]) != HTTPRequest.RESULT_SUCCESS:
		return {"ok": false, "reachable": false, "removed": 0, "schedule_removed": 0}
	var code := int(res[1])
	var raw := ""
	if res.size() > 3:
		raw = (res[3] as PackedByteArray).get_string_from_utf8()
	var parsed = JSON.parse_string(raw)
	if code < 200 or code >= 300 or typeof(parsed) != TYPE_DICTIONARY:
		return {"ok": false, "reachable": true, "removed": 0, "schedule_removed": 0}
	if not bool(parsed.get("ok", false)):
		return {"ok": false, "reachable": true, "removed": 0, "schedule_removed": 0}
	return {
		"ok": true,
		"reachable": true,
		"removed": int(parsed.get("removed", 0)),
		"schedule_removed": int(parsed.get("schedule_removed", 0)),
	}

## 后端未运行时直接删该助手的 life.db / memory.db（不动 profile.db / games.db / joseki）。
func _wipe_local_db(id: String) -> void:
	var root := _project_root()
	if root == "":
		return
	var dir := root.path_join("backend/data")
	if id != AssistantProfiles.AZURE:
		dir = dir.path_join(id)
	for base in ["life.db", "memory.db"]:
		for suffix in ["", "-wal", "-shm"]:
			var path := dir.path_join(base + suffix)
			if FileAccess.file_exists(path):
				DirAccess.remove_absolute(path)

## 仓库里的共享日程网页：重置后写回空表，避免网页继续显示旧日程。
func _write_empty_site_schedule() -> void:
	var root := _project_root()
	if root == "":
		return
	var path := root.path_join("site/schedule.json")
	if not FileAccess.file_exists(path):
		return
	var data := {
		"updated_ts": int(Time.get_unix_time_from_system()),
		"updated": Time.get_datetime_string_from_system(false, true),
		"assistant": "",
		"count": 0,
		"items": [],
	}
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(data, "\t"))

## 向上最多 4 层找同时含 backend/app/main.py 的仓库根（源码运行 / 导出包运行都适用）。
func _project_root() -> String:
	var starts: Array[String] = [
		ProjectSettings.globalize_path("res://"),
		OS.get_executable_path().get_base_dir(),
	]
	for start in starts:
		var dir := start.replace("\\", "/").trim_suffix("/")
		for i in 4:
			if FileAccess.file_exists(dir.path_join("backend/app/main.py")):
				return dir
			var up := dir.get_base_dir()
			if up == "" or up == dir:
				break
			dir = up
	return ""

## Esc = 取消。
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and (event as InputEventKey).pressed \
			and (event as InputEventKey).keycode == KEY_ESCAPE:
		accept_event()
		_close()

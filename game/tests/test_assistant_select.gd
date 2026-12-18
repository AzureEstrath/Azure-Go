extends SceneTree
## 启动助手选择页自检（v4.8.0；v5.0.9 起三位）：卡片能建、颜色够深、三位助手都能选。
##
## 纯 UI 构建，不依赖窗口 / 网络；无头下 `_ready` 仍会跑完整建树。
## 运行：godot --headless --path game --script res://tests/test_assistant_select.gd

var _total := 0
var _fail := 0

func _initialize() -> void:
	_run()

func _check(name: String, ok: bool) -> void:
	_total += 1
	if ok:
		print("  PASS  ", name)
	else:
		_fail += 1
		print("  FAIL  ", name)

func _run() -> void:
	print("[assistant] 启动助手选择页自检（三张卡片 / 对比度 / 选择信号）")
	var sel = preload("res://scripts/app/AssistantSelect.gd").new()
	root.add_child(sel)
	await process_frame

	var buttons := _buttons(sel)
	_check("选择页至少有三张助手卡片", buttons.size() >= 3)
	var names: Array[String] = []
	var marks: Array[String] = []
	for b in buttons:
		for child in b.find_children("*", "Label", true, false):
			var lbl := child as Label
			if lbl == null:
				continue
			names.append(lbl.text)
			if lbl.text.length() == 1:
				marks.append(lbl.text)
	_check("卡片里出现 Azure / Bordeaux / Snowink",
		" ".join(names).contains("Azure") and " ".join(names).contains("Bordeaux")
		and " ".join(names).contains("Snowink"))
	_check("三张卡片都有单字徽标", marks.has("A") and marks.has("B") and marks.has("S"))
	var portrait_count := 0
	for b in buttons:
		for child in b.find_children("*", "TextureRect", true, false):
			var tr := child as TextureRect
			if tr != null and tr.texture != null and tr.material is ShaderMaterial:
				portrait_count += 1
	_check("三张档案卡都展示各自的 2D 头像（圆形遮罩）", portrait_count >= 3)
	_check("Bordeaux / Snowink 头像资源已登记",
		ResourceLoader.exists("res://assets/bordeaux_pet.png")
		and ResourceLoader.exists("res://assets/snowink_pet.png"))
	var roster_ok := true
	for prof in AssistantProfiles.all():
		if not ResourceLoader.exists(str(prof.get("roster", ""))):
			roster_ok = false
	_check("三位助手都有选择页人物背景图", roster_ok)
	_check("人物背景淡入 shader 可加载",
		load("res://shaders/selection_art_fade.gdshader") is Shader)
	var light := true
	var contrast := true
	for b in buttons:
		var sb := b.get_theme_stylebox("normal")
		if sb is StyleBoxFlat:
			var bg := (sb as StyleBoxFlat).bg_color
			if bg.get_luminance() <= 0.55:
				light = false
			if GufengTheme.contrast_ratio(GufengTheme.INK, bg) < 4.5:
				contrast = false
	_check("卡片改成浅色 tint 档案卡（整体提亮）", light)
	_check("卡片正文对比度 ≥ 4.5:1（不是浅底白字）", contrast)
	_check("卡片区可滚动（窗口再矮也裁不掉最后一张）",
		_find_scroll(sel) != null)
	var accent_ok := true
	var mark_ok := true
	for prof in AssistantProfiles.all():
		var tint: Color = (prof["color"] as Color).lightened(0.86)
		var accent: Color = prof["accent"] as Color
		if GufengTheme.contrast_ratio(accent.darkened(0.10), tint) < 4.5:
			accent_ok = false
		if GufengTheme.contrast_ratio(Color(1, 1, 1), accent) < 3.0:
			mark_ok = false
	_check("三位助手的强调色在浅色卡片上 ≥ 4.5:1", accent_ok)
	_check("单字徽标白字 / 助手色 ≥ 3:1（大字阈值）", mark_ok)
	var profs := AssistantProfiles.all()
	_check("三位助手的围棋开场白 / 桌宠问候各不相同",
		profs[0]["go_greeting"] != profs[1]["go_greeting"]
		and profs[0]["go_greeting"] != profs[2]["go_greeting"]
		and profs[1]["go_greeting"] != profs[2]["go_greeting"]
		and profs[0]["pet_greeting"] != profs[2]["pet_greeting"])
	_check("三位助手的试听句按自己的人设走",
		str(profs[0]["tts_preview"]).contains("Azure")
		and str(profs[1]["tts_preview"]).contains("Bordeaux")
		and str(profs[2]["tts_preview"]).contains("Snowink"))

	# v5.0.9：三位头像统一成 512×512、内容左下对齐（圆形遮罩里脸不会各偏一边）。
	for n in ["azure_pet", "bordeaux_pet", "snowink_pet"]:
		var img := Image.load_from_file(
			ProjectSettings.globalize_path("res://assets/%s.png" % n))
		_check("%s 头像为 512×512" % n,
			img != null and img.get_width() == 512 and img.get_height() == 512)

	# v5.0.9：通用设置搬到选择页——按钮 / 浮层都能建。
	var has_settings := false
	for b in _buttons(sel):
		if b is Button and (b as Button).text == "通用设置":
			has_settings = true
	_check("选择页有「通用设置」入口", has_settings)
	var gs = preload("res://scripts/app/GeneralSettings.gd").new()
	gs.cfg = AzureConfig.load_config()
	root.add_child(gs)
	await process_frame
	var gs_labels := []
	for l in gs.find_children("*", "Label", true, false):
		gs_labels.append((l as Label).text)
	_check("通用设置浮层可建（主题 / 语音 / LLM / 窥屏）",
		" ".join(gs_labels).contains("通用设置")
		and " ".join(gs_labels).contains("语音朗读")
		and " ".join(gs_labels).contains("LLM 服务地址")
		and " ".join(gs_labels).contains("窥屏"))
	# v5.1.0：一键重置（三位助手的记忆 / 日程 / 情绪）固定在设置面板左下。
	var has_reset := false
	for b in gs.find_children("*", "Button", true, false):
		if (b as Button).text == "一键重置":
			has_reset = true
	_check("通用设置左下有一键重置", has_reset)
	gs.queue_free()
	await process_frame

	var picked: Array[String] = []
	sel.chosen.connect(func(id: String): picked.append(id))
	sel.call("_choose", "bordeaux")
	_check("选 Bordeaux 发出 chosen(bordeaux)", picked == ["bordeaux"])
	sel.call("_choose", "azure")
	_check("同一次启动只能选一次（第二次被忽略）", picked.size() == 1)

	# 第三位助手（v5.0.9）：换一个全新的选择页，确认 Snowink 也能正常发出选择信号。
	var sel2 = preload("res://scripts/app/AssistantSelect.gd").new()
	root.add_child(sel2)
	await process_frame
	var picked2: Array[String] = []
	sel2.chosen.connect(func(id: String): picked2.append(id))
	sel2.call("_choose", "snowink")
	_check("选 Snowink 发出 chosen(snowink)", picked2 == ["snowink"])
	sel2.queue_free()
	await process_frame

	var theme := GufengTheme.PALETTES
	_check("Bordeaux 主题调色板存在", theme.has("bordeaux"))
	_check("Snowink 主题调色板存在", theme.has("snowink_rain"))
	GufengTheme.apply_preset("bordeaux")
	_check("Bordeaux 改为明亮香槟纸 + 酒红强调 / 暗金次强调",
		GufengTheme.PAPER.get_luminance() > 0.7
		and GufengTheme.contrast_ratio(GufengTheme.INK, GufengTheme.PAPER) >= 7.0
		and GufengTheme.ACCENT.r > GufengTheme.ACCENT.b
		and GufengTheme.OCHRE.r > GufengTheme.OCHRE.b)
	GufengTheme.apply_preset("snowink_rain")
	_check("Snowink 改为素白纸 + 雨青强调",
		GufengTheme.PAPER.get_luminance() > 0.7
		and GufengTheme.contrast_ratio(GufengTheme.INK, GufengTheme.PAPER) >= 7.0
		and GufengTheme.ACCENT.g > GufengTheme.ACCENT.r)
	GufengTheme.apply_preset("mist")

	sel.queue_free()
	await process_frame
	if _fail == 0:
		print("[assistant] PASS：", _total, " 项断言全部通过")
	else:
		print("[assistant] FAIL：", _total, " 项断言中 ", _fail, " 项失败")
	quit(0 if _fail == 0 else 1)

func _buttons(node: Node) -> Array[Button]:
	var out: Array[Button] = []
	for child in node.get_children():
		if child is Button:
			out.append(child)
		out.append_array(_buttons(child))
	return out

func _find_scroll(node: Node) -> ScrollContainer:
	for child in node.get_children():
		if child is ScrollContainer:
			return child as ScrollContainer
		var found := _find_scroll(child)
		if found != null:
			return found
	return null

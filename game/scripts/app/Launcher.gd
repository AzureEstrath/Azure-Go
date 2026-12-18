## 【跨文件】上游：—
## 　　　　　下游：AssistantSelect.gd、PetShell.gd
extends Node
## 进程入口：桌宠是主程序；围棋是桌宠另开的独立窗口。
##
## 规则：
##   · 默认 / `--pet`：加载 PetShell（透明置顶小窗）
##   · `--game` / `--no-pet` / 截图调试参数 / 无头：加载 Main.tscn（正式围棋窗口）
##   · `--from-pet`：由 PetShell 拉起，Main 继续 backend 里的上一局
##
## 这样项目主场景不再是“带桌宠模式的围棋”，而是“能打开围棋的桌宠”。

const MainScene := preload("res://scenes/Main.tscn")
const PetShellScript := preload("res://scripts/app/PetShell.gd")
const AssistantSelectScript := preload("res://scripts/app/AssistantSelect.gd")
const LaunchScreenScript := preload("res://scripts/ui/LaunchScreen.gd")
const BoardGameViewScript := preload("res://scripts/minigame/board_game_view.gd")
const GAME_SIZE := Vector2i(1280, 800)
const SELECT_SIZE := Vector2i(800, 620)
# 启动动效的最短 / 最长展示时间（毫秒）：最短保证「看得见」，最长保证「不挡人」。
const LAUNCH_MIN_MS := 1100
const LAUNCH_MAX_MS := 6000
# 与默认主题 mist 的 PAPER 同步：新窗口第一帧不能先闪一下旧纸色。
const PAPER_CLEAR := Color(0.973, 0.984, 0.992)

## Godot 回调：读命令行，决定截图 / 无头 / 指定助手 / 选择页 / 直接启动几条路径。
## 正常路径在启动动效（与服务拉起并行）结束后再切到桌宠或围棋窗口。
func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	# 截图调试：只拍启动页 / 选择页（不拉服务、不进游戏）。`--out=` 指定输出路径。
	if _has_shots(args):
		await _run_shots(args)
		return
	var who := assistant_arg(args)
	var game := _game_mode(args)
	if DisplayServer.get_name() == "headless":
		if who != "":
			AzureConfig.set_active_assistant(who)
		_start(game, args)
		return
	if who != "":
		AzureConfig.set_active_assistant(who)
		await _play_launch(args, game, who)
		_start(game, args)
		return
	if not should_select(args, false):
		AzureConfig.set_active_assistant(AzureConfig.ACTIVE_ASSISTANT)
		await _play_launch(args, game, AzureConfig.ACTIVE_ASSISTANT)
		_start(game, args)
		return
	await _play_launch(args, game, AzureConfig.ACTIVE_ASSISTANT)
	_start_selection(game, args)

# ================= 启动动效（v5.0.6） =================

## 启动动效风格：`--no-launch` 关闭，`--launch=ink|orbit|press` 临时覆盖，
## 否则读配置里的 `launch_style`（默认 ink）。返回空串 = 本次不播。
func _launch_style(args: PackedStringArray) -> String:
	for a in args:
		if a == "--no-launch":
			return ""
	for a in args:
		if a.begins_with("--launch="):
			return LaunchScreenScript.normalize_style(a.substr("--launch=".length()))
	return LaunchScreenScript.normalize_style(AzureConfig.load_config().launch_style)

## 在窗口里播放启动动效，**同时**把本地服务拉起来（这就是「看着它醒来」的那一两秒）。
## 结束条件：服务就绪（且已过最短展示）／超过上限／用户按键跳过。
func _play_launch(args: PackedStringArray, game: bool, who: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var style := _launch_style(args)
	if style == "":
		return
	var select_next := should_select(args, false)
	# 先把窗口摆成「之后要用的尺寸」：避免动画结束的一瞬间窗口跳一下。
	if game:
		_prepare_game_window(args)
	elif select_next:
		_prepare_select_window()
	else:
		_prepare_pet_window()
	var scr = LaunchScreenScript.new()
	scr.style = style
	scr.compact = not (game or select_next)
	# v5.0.9：**选择助手之前**的启动页显示产品名，不显示某一位助手的名字——
	# 玩家还没选，写 Azure 会让人以为已经进了 Azure。选定之后才显示助手名。
	scr.assistant_name = launch_brand(select_next, _assistant_name())
	add_child(scr)
	_kick_services(args, who)
	var t0 := Time.get_ticks_msec()
	var skipped := [false]
	scr.skipped.connect(func(): skipped[0] = true)
	while not skipped[0]:
		var el := Time.get_ticks_msec() - t0
		if el >= LAUNCH_MAX_MS:
			break
		if el >= LAUNCH_MIN_MS:
			# 就绪就把进度推满；没就绪也让进度慢慢爬，别像卡住。
			if await _backend_ready(who):
				scr.set_progress(1.0)
				break
			scr.set_progress(minf(0.85, float(el) / float(LAUNCH_MAX_MS) * 1.4))
		else:
			scr.set_progress(minf(0.80, float(el) / float(LAUNCH_MIN_MS) * 0.55))
		await get_tree().create_timer(0.12).timeout
	scr.set_progress(1.0)
	await get_tree().create_timer(0.18).timeout
	await scr.close()

## 启动期就把服务拉起来（与 PetShell._start_services 同一套隐藏启动方式）。
## 拉起成功后置 `AZURE_SERVICES_MANAGED=1`：桌宠 / 围棋窗口看到它就不再重复拉起。
func _kick_services(args: PackedStringArray, who: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if OS.get_environment("AZURE_SERVICES_MANAGED") == "1":
		return
	for a in args:
		if a == "--from-pet":
			return
	var cfg := AzureConfig.load_config()
	if not cfg.auto_start_services:
		return
	var base := cfg.effective_backend_url()
	if not (base.contains("127.0.0.1") or base.contains("localhost")):
		return                                     # 远端后端：本机不需要起服务
	var root := _service_root()
	if root == "":
		return
	var script := root.path_join("dev_local.ps1")
	var vbs := root.path_join("tools/run_hidden_dev_local.vbs")
	var pid := -1
	if FileAccess.file_exists(vbs):
		var wscript := OS.get_environment("SystemRoot").path_join("System32/wscript.exe")
		if wscript == "" or not FileAccess.file_exists(wscript):
			wscript = "wscript.exe"
		pid = OS.create_process(wscript, PackedStringArray([vbs, script, "-NoWaitTts", "-Assistant", who]))
	if pid <= 0:
		var ps := OS.get_environment("SystemRoot").path_join("System32/WindowsPowerShell/v1.0/powershell.exe")
		if ps == "" or not FileAccess.file_exists(ps):
			ps = "powershell.exe"
		pid = OS.create_process(ps, ["-NoProfile", "-ExecutionPolicy", "Bypass",
			"-WindowStyle", "Hidden", "-File", script, "-NoGame", "-NoWaitTts", "-Assistant", who])
	if pid > 0:
		OS.set_environment("AZURE_SERVICES_MANAGED", "1")
		print("[Launch] 启动动效期间已拉起本地服务链 pid=%d（%s）" % [pid, root])

## 目标助手的后端是否已就绪（桌宠窗口没有身份闸，这里顺手帮忙等）。
func _backend_ready(who: String) -> bool:
	var base := AzureConfig.load_config().effective_backend_url().strip_edges()
	if base == "":
		base = "http://127.0.0.1:8000"
	var got := await _backend_assistant_at(base)
	return got != "" and (who == "" or got == who)

## 源码运行 = 仓库根；导出包 = exe 所在目录向上找（build/<pkg>/）。
## 同时要求 dev_local.ps1 + tools/run_hidden_dev_local.vbs 存在（与 PetShell 同一判据）。
func _service_root() -> String:
	var starts: Array[String] = []
	var res_dir := ProjectSettings.globalize_path("res://").simplify_path()
	if res_dir != "":
		starts.append(res_dir)
	var exe_dir := OS.get_executable_path().get_base_dir().simplify_path()
	if exe_dir != "" and exe_dir != res_dir:
		starts.append(exe_dir)
	for s in starts:
		var d := s
		for _i in range(3):
			if FileAccess.file_exists(d.path_join("dev_local.ps1")) \
					and FileAccess.file_exists(d.path_join("tools/run_hidden_dev_local.vbs")):
				return d
			d = d.path_join("..").simplify_path()
	return ""

# —— 截图调试：--shot-launch=<style> / --shot-select=<path> ——
# 两种都要求窗口化运行；都只画界面、不拉服务，拍完就退出。

## 纯判定：命令行里是否带 `--shot-launch=` 或 `--shot-select=`（截图调试模式）。
func _has_shots(args: PackedStringArray) -> bool:
	for a in args:
		if a.begins_with("--shot-launch=") or a.begins_with("--shot-select=") \
				or a.begins_with("--shot-board=") or a.begins_with("--shot-pet=") \
				or a.begins_with("--shot-tts="):
			return true
	return false

## `--shot-launch=ink|orbit|press` + `--out=输出.png`；`--t=` 指定动画时刻（默认 1.35 秒）。
func _run_shots(args: PackedStringArray) -> void:
	var out := ""
	var style := "ink"
	var mode := ""
	var t := 1.35
	var progress := 0.62
	var board_start := false
	for a in args:
		if a.begins_with("--shot-launch="):
			mode = "launch"
			style = LaunchScreenScript.normalize_style(a.substr("--shot-launch=".length()))
		elif a.begins_with("--shot-select="):
			mode = "select"
			out = a.substr("--shot-select=".length())
		elif a.begins_with("--shot-board="):
			mode = "board"
			out = a.substr("--shot-board=".length())
		elif a.begins_with("--shot-pet="):
			mode = "pet"
			out = a.substr("--shot-pet=".length())
		elif a.begins_with("--shot-tts="):
			mode = "tts"
			out = a.substr("--shot-tts=".length())
		elif a == "--board-start":
			board_start = true
		elif a.begins_with("--launch="):
			style = LaunchScreenScript.normalize_style(a.substr("--launch=".length()))
		elif a.begins_with("--out="):
			out = a.substr("--out=".length())
		elif a.begins_with("--t="):
			t = float(a.substr("--t=".length()))
		elif a.begins_with("--p="):
			progress = float(a.substr("--p=".length()))
	if out == "":
		out = ProjectSettings.globalize_path("res://").path_join("build/shots/shot.png")
	if mode == "launch":
		_prepare_game_window(args)
		var scr = LaunchScreenScript.new()
		scr.style = style
		scr.assistant_name = _assistant_name()
		add_child(scr)
		scr.set_progress(progress)
		scr.set_time(t)
		await get_tree().create_timer(0.8).timeout
	elif mode == "select":
		_prepare_select_window()
		await get_tree().process_frame
		await get_tree().process_frame
		var sel = AssistantSelectScript.new()
		sel.motif = style
		add_child(sel)
		await get_tree().create_timer(0.9).timeout
	elif mode == "board":
		_prepare_board_window()
		await get_tree().process_frame
		await get_tree().process_frame
		var cfg := AzureConfig.load_config()
		var bg = BoardGameViewScript.new()
		bg.cfg = cfg
		bg.host_id = cfg.assistant_id
		bg.host_name = cfg.assistant_name
		bg.host_color = cfg.assistant_color
		add_child(bg)
		await get_tree().create_timer(0.55).timeout
		if board_start:
			bg.debug_start(["azure", "bordeaux", "snowink"], "sci")
			await get_tree().create_timer(1.0).timeout
	elif mode == "pet":
		_prepare_pet_window()
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_TRANSPARENT, false)
		get_viewport().transparent_bg = false
		RenderingServer.set_default_clear_color(Color(0.10, 0.12, 0.14))
		await get_tree().process_frame
		await get_tree().process_frame
		var pv = preload("res://scripts/app/PetView.gd").new()
		pv.assistant_name = _assistant_name()
		pv.assistant_tagline = "菜单截图"
		pv.assistant_color = Color(0.33, 0.62, 0.82)
		pv.assistant_accent = Color(0.12, 0.42, 0.39)
		pv.pet_texture_path = "res://assets/azure_pet.png"
		pv.thinking_text = "%s 思考中…" % _assistant_name()
		pv.theme = GufengTheme.build_theme(GufengTheme.font())
		add_child(pv)
		pv.size = Vector2(240, 280)
		await get_tree().process_frame
		await get_tree().process_frame
		pv.open_menu(Vector2(8, 8))
		await get_tree().process_frame
		await get_tree().process_frame
	elif mode == "tts":
		var win := Window.new()
		win.title = "语音朗读"
		var sscr := DisplayServer.screen_get_usable_rect(DisplayServer.get_primary_screen())
		var ssize := Vector2i(480, 340)
		win.size = ssize
		win.position = sscr.position + (sscr.size - ssize) / 2
		win.transient = false
		win.always_on_top = true
		add_child(win)
		var paper := ColorRect.new()
		paper.color = Color(0.976, 0.965, 0.937)
		paper.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		win.add_child(paper)
		var dlg = preload("res://scripts/ui/ChoiceDialog.gd").new()
		dlg.title_text = "语音朗读"
		dlg.body_text = ("这次要开启语音朗读吗？\n\n"
			+ "先静音（推荐）：桌宠与棋局出字最快，随时可在聊天栏「预制音」或围棋设置里热切换。\n"
			+ "开启语音：按当前朗读方式合成；桌宠聊天保持「预制音」时仍然出字很快。")
		dlg.ok_text = "开启语音"
		dlg.cancel_text = "先静音"
		win.add_child(dlg)
		win.popup(Rect2i(win.position, ssize))
		await get_tree().create_timer(0.6).timeout
		await RenderingServer.frame_post_draw
		var timg := win.get_texture().get_image()
		var terr := timg.save_png(out)
		print("[shot-tts] %s -> %s" % [error_string(terr), out])
		get_tree().quit()
		return
	else:
		get_tree().quit()
		return
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var err := img.save_png(out)
	print("[shot] %s -> %s" % [error_string(err), out])
	get_tree().quit()

## 启动选择页：先问以哪一位助手启动，再切回桌宠 / 围棋窗口。
## 先等窗口尺寸真正落到 viewport，再建页面：否则极慢的机器上第一帧会按旧的 360px
## 宽视口排一次版，看起来像「页面只显示了一半」（v5.0.0 实机反馈）。
func _start_selection(game: bool, args: PackedStringArray) -> void:
	_prepare_select_window()
	await get_tree().process_frame
	await get_tree().process_frame
	var sel = AssistantSelectScript.new()
	sel.motif = _launch_style(args) if _launch_style(args) != "" else "ink"
	add_child(sel)
	sel.chosen.connect(func(id: String):
		AzureConfig.set_active_assistant(id)
		var switching := _switch_backend_assistant(id)
		# 桌宠有自己的身份闸（PetShell._verify_backend_identity），选完立即开窗，不再显示
		# 「正在切换到 X…」的小字，也不再为等后端把选择页停住（v5.0.2 启动提速）。
		# 围棋窗口没有这层身份闸，托管切换时仍短暂等目标后端；但不再显示切换文案。
		if game and switching:
			await _wait_backend_assistant(id, 8.0)
		sel.queue_free()
		_start(game, args))

## 外层 dev_local 已托管服务时，切换后端到刚选中的助手（否则会继续用启动时那一位的记忆库）。
## 未托管时不用管：Main / PetShell 会用 --assistant 自己拉起匹配的服务链。
## 返回 true 表示已发起切换进程，调用方可以等 /api/health 确认。
func _switch_backend_assistant(id: String) -> bool:
	if DisplayServer.get_name() == "headless":
		return false
	if OS.get_environment("AZURE_SERVICES_MANAGED") != "1":
		return false
	var root := ProjectSettings.globalize_path("res://").simplify_path().path_join("..").simplify_path()
	var script := root.path_join("dev_local.ps1")
	if not FileAccess.file_exists(script):
		return false
	var vbs := root.path_join("tools/run_hidden_dev_local.vbs")
	if FileAccess.file_exists(vbs):
		var wscript := OS.get_environment("SystemRoot").path_join("System32/wscript.exe")
		if wscript == "" or not FileAccess.file_exists(wscript):
			wscript = "wscript.exe"
		if OS.create_process(wscript, PackedStringArray(
				[vbs, script, "-SwitchOnly", "-Assistant", id])) > 0:
			return true
	var ps := OS.get_environment("SystemRoot").path_join(
		"System32/WindowsPowerShell/v1.0/powershell.exe")
	if ps == "" or not FileAccess.file_exists(ps):
		ps = "powershell.exe"
	return OS.create_process(ps, ["-NoProfile", "-ExecutionPolicy", "Bypass",
		"-WindowStyle", "Hidden", "-File", script, "-NoGame", "-SwitchOnly",
		"-Assistant", id]) > 0

## 轮询 /api/health，直到后端报出目标助手或超时。超时不阻塞启动：PetShell 还有第二道身份闸。
func _wait_backend_assistant(id: String, timeout_sec: float) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var base := AzureConfig.load_config().effective_backend_url().strip_edges()
	if base == "":
		base = "http://127.0.0.1:8000"
	var deadline := Time.get_ticks_msec() + int(maxf(0.0, timeout_sec) * 1000.0)
	while Time.get_ticks_msec() < deadline:
		var who := await _backend_assistant_at(base)
		if who == id:
			return
		await get_tree().create_timer(0.45).timeout

## 请求 `<base>/api/health` 并返回后端当前服务的助手 id（小写）；请求失败 / 非 200 返回空串。
func _backend_assistant_at(base_url: String) -> String:
	var http := HTTPRequest.new()
	http.timeout = 2.0
	add_child(http)
	var b := base_url.strip_edges()
	while b.ends_with("/"):
		b = b.substr(0, b.length() - 1)
	var err := http.request(b + "/api/health")
	if err != OK:
		http.queue_free()
		return ""
	var res = await http.request_completed
	http.queue_free()
	if res == null or res.size() < 4 or int(res[1]) != 200:
		return ""
	var d = JSON.parse_string((res[3] as PackedByteArray).get_string_from_utf8())
	if typeof(d) != TYPE_DICTIONARY:
		return ""
	return str((d as Dictionary).get("assistant", "")).strip_edges().to_lower()

## 按模式落地主界面：围棋窗口先铺纸色再实例化 Main.tscn，桌宠则实例化 PetShell。
## 无头时不动窗口属性，直接挂节点，供自检使用。
func _start(game: bool, args: PackedStringArray) -> void:
	if DisplayServer.get_name() != "headless":
		if game:
			_prepare_game_window(args)
		else:
			_prepare_pet_window()
	if game:
		# 桌宠打开的窗口：第一帧先铺纸，Main 再用 ModeTransition 淡开，避免白闪 / 桌面空洞。
		RenderingServer.set_default_clear_color(PAPER_CLEAR)
		var main = MainScene.instantiate()
		add_child(main)
	else:
		add_child(PetShellScript.new())

## 本次运行是否加载围棋窗口（把命令行、无头、配置 pet_enabled 交给纯函数 pick_mode）。
func _game_mode(args: PackedStringArray) -> bool:
	return pick_mode(args, DisplayServer.get_name() == "headless",
		AzureConfig.load_config().pet_enabled)

## 纯函数（门卫可测）：这次运行加载围棋窗口，还是桌宠外壳。
static func pick_mode(args: PackedStringArray, headless: bool, pet_enabled: bool) -> bool:
	if headless:
		return true                            # 无头测试 / 自检：走正式窗口，不卡在桌宠交互
	for a in args:
		if a == "--pet":
			return false
	for a in args:
		if a == "--game" or a == "--no-pet":
			return true
		if a == "--title" or a == "--demo" or a == "--setup" or a.begins_with("--shot="):
			return true
	return not pet_enabled

## 纯函数（门卫可测）：这次运行是否先显示助手选择页。
## `--assistant=azure|bordeaux` 已显式指定；`--from-pet` 是桌宠拉起的子窗口；
## 截图 / 演示 / 无头也不应卡在交互页。
static func should_select(args: PackedStringArray, headless: bool) -> bool:
	if headless:
		return false
	if assistant_arg(args) != "":
		return false
	for a in args:
		if a == "--from-pet" or a == "--title" or a == "--demo" or a == "--setup" \
				or a.begins_with("--shot="):
			return false
	return true

## 纯函数：从 `--assistant=bordeaux`（或 `--assistant bordeaux`）取助手 id；缺省空串。
static func assistant_arg(args: PackedStringArray) -> String:
	for i in args.size():
		var a := str(args[i])
		if a.begins_with("--assistant="):
			return AssistantProfiles.normalize(a.substr("--assistant=".length()))
		if a == "--assistant" and i + 1 < args.size():
			return AssistantProfiles.normalize(str(args[i + 1]))
	return ""

## 纯函数（门卫可测）：启动页标题。选择助手**之前**显示产品名，选定后才显示助手名。
static func launch_brand(select_next: bool, assistant_name: String) -> String:
	return "CompassistantGo" if select_next else assistant_name

## 当前激活助手的显示名（取自 AssistantProfiles 注册表）。
func _assistant_name() -> String:
	return str(AssistantProfiles.profile(AzureConfig.ACTIVE_ASSISTANT)["name"])

## 把窗口摆成选择页形态：有边框、不可缩放、不置顶，按屏幕可用区收缩并居中。
func _prepare_board_window() -> void:
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, false)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_ALWAYS_ON_TOP, false)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_TRANSPARENT, false)
	get_viewport().transparent_bg = false
	RenderingServer.set_default_clear_color(Color(0.976, 0.965, 0.937))
	DisplayServer.window_set_title("CompassistantGo · 深海科考")
	var size := Vector2i(1500, 920)
	DisplayServer.window_set_size(size)
	var scr := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
	DisplayServer.window_set_position(scr.position + (scr.size - size) / 2)


func _prepare_select_window() -> void:
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, false)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_ALWAYS_ON_TOP, false)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_RESIZE_DISABLED, true)
	# 不在这里关透明标志：选完可能要进透明桌宠窗，Windows 运行期重新开启并不可靠。
	# 选择页本身铺满不透明纯白背景（v5.1.0），视觉上仍是实心窗口。
	RenderingServer.set_default_clear_color(Color(1, 1, 1))
	DisplayServer.window_set_title("CompassistantGo · 选择助手")
	var scr := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
	var size := select_size_for(scr.size)
	DisplayServer.window_set_size(size)
	DisplayServer.window_set_position(scr.position + (scr.size - size) / 2)

## 纯函数（门卫可测）：选择页窗口按屏幕可用区域收缩。
## 800×620 是理想尺寸（比旧 720×540 多留一截，避免贴边看起来像被裁）；
## 小屏至少保住 480×400，再小就由页面自己的滚动区兜底。
static func select_size_for(screen: Vector2i) -> Vector2i:
	return Vector2i(
		maxi(480, mini(SELECT_SIZE.x, screen.x - 48)),
		maxi(400, mini(SELECT_SIZE.y, screen.y - 48)))

## 把窗口摆成围棋窗口形态：1280×800 可缩放、标题带助手名，
## 屏幕由 `--pet-x/--pet-y` 决定（桌宠拉起的窗口沿用桌宠所在屏）。
func _prepare_game_window(args: PackedStringArray = []) -> void:
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, false)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_ALWAYS_ON_TOP, false)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_RESIZE_DISABLED, false)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_TRANSPARENT, true)
	get_viewport().transparent_bg = false
	DisplayServer.window_set_title("%s · 围棋陪练" % _assistant_name())
	DisplayServer.window_set_size(GAME_SIZE)
	var scr := _screen_rect_for(pet_position(args))
	DisplayServer.window_set_position(scr.position + (scr.size - GAME_SIZE) / 2)

## 把窗口摆成桌宠形态：无边框、置顶、透明背景、不可缩放，240×280。
func _prepare_pet_window() -> void:
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, true)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_ALWAYS_ON_TOP, true)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_TRANSPARENT, true)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_RESIZE_DISABLED, true)
	get_viewport().transparent_bg = true
	DisplayServer.window_set_title("%s · 桌宠" % _assistant_name())
	DisplayServer.window_set_size(Vector2i(240, 280))

## 桌宠拉起的窗口：沿用桌宠所在屏幕，而不是新进程默认的主屏。
func _screen_rect_for(point: Vector2i) -> Rect2i:
	if point.x < 0 or point.y < 0:
		return DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
	var idx := screen_for_point(point, _screen_rects())
	return DisplayServer.screen_get_usable_rect(idx)

## 收集所有屏幕的可用区域（避开任务栏），供 `screen_for_point` 判断桌宠在哪块屏。
func _screen_rects() -> Array:
	var out := []
	for i in range(DisplayServer.get_screen_count()):
		out.append(DisplayServer.screen_get_usable_rect(i))
	return out

## 纯函数（门卫可测）：桌宠位置落在哪块屏幕；认不出返回 0。
static func screen_for_point(point: Vector2i, rects: Array) -> int:
	for i in range(rects.size()):
		var r: Rect2i = rects[i]
		if r.has_point(point):
			return i
	return 0

## 纯函数：从 `--pet-x=123 --pet-y=456` 取桌宠位置；缺任何一维返回 (-1,-1)。
static func pet_position(args: PackedStringArray) -> Vector2i:
	var x := -1
	var y := -1
	for a in args:
		var s := str(a)
		if s.begins_with("--pet-x="):
			x = int(s.substr(8))
		elif s.begins_with("--pet-y="):
			y = int(s.substr(8))
	if x < 0 or y < 0:
		return Vector2i(-1, -1)
	return Vector2i(x, y)

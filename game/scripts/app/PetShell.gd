## 【跨文件】上游：Launcher.gd
## 　　　　　下游：ChoiceDialog.gd、ModeTransition.gd、NetClient.gd、PetView.gd 等 5 个
extends Node
## 桌宠主程序（服务与内容接线）。
##
## 产品结构：**桌宠是主程序，围棋是它另开的独立窗口**。
##   · 启动即拉起 dev_local（LLM / TTS / KataGo / 后端）
##   · 右键聊天：走 /api/chat，回复显示在聊天面板、用 TTS 播放
##   · 待机/窥屏：走 /api/idle、/api/peer（共享记忆 + 情绪），只显示气泡 + 预制情绪音
##   · 围棋：另起进程打开 Main（1280×800），桌宠最小化；围棋关闭后恢复桌宠，棋局在 backend 保留
##   · 所有模式共用 backend 的 mood 与 memory；聊天流水 / 事件写入共享 memory.db

const NetClientScript := preload("res://scripts/net/NetClient.gd")
const TTSClientScript := preload("res://scripts/services/TTSClient.gd")
const PetViewScript := preload("res://scripts/app/PetView.gd")
const ModeTransitionScript := preload("res://scripts/ui/ModeTransition.gd")
const BoardGameViewScript := preload("res://scripts/minigame/board_game_view.gd")
const ChoiceDialogScript := preload("res://scripts/ui/ChoiceDialog.gd")

const IDLE_FIRST_SEC := 15.0              # 助手存在感：先开口，但不抢话
const PEEK_FIRST_SEC := 150.0
const AWAY_NOTICE_SEC := 900.0            # 15 分钟：只有真的离开过，才提“你回来了”

var cfg: AzureConfig
var view
var agent
var tts

var _online := false            # 已连接 **且** 后端助手身份核对通过（所有聊天 / 资料动作的总闸）
var _net_connected := false     # WS 已连上，但身份可能还没核对 / 后端可能还是上一位助手
var _backend_verified := false
var _identity_checking := false
var _identity_cleared := false
var _away_sec := -1.0
var _life_greeted := false
var _user_interacted := false
var _day_phase := ""
var _unanswered_proactive := 0
var _mood_v := 0.5
var _mood_c := 0.5
var _mood_a := 0.5
var _mood_name := "平静"
var _mood_pitch := 0.0
var _energy := 0.72
var _boredom := 0.16
var _affinity := 0.35
var _trust := 0.50
var _dominance := 0.50

var _services_started := false
var _game_running := false
var _game_pid := -1
var _transition = null
var _boardgame = null
var _boardgame_window = null

var _last_activity := 0
var _next_idle := 0
var _next_peek := 0
var _idle_muted := false
var _pat_count := 0

var _chat_busy := false
var _llm_warned := false            # v5.0.3：本地模型未就绪的提示只说一次，恢复后复位
var _chat_started_ms := 0
## v4.2.5 迟到回复：`_chat_busy` 超时只解锁输入框，不代表这条回复作废。
## `_chat_awaiting` 独立保留「还在等这一句」的事实，迟到的 `ai` 仍会落进聊天面板；
## 超过 AWAIT 窗口（3 分钟）才放弃，避免把后面的主动话误认成聊天回复。
var _chat_awaiting := false
var _chat_await_since := 0
const CHAT_AWAIT_MS := 180000
var _speech_kinds: Array[Dictionary] = []
var _audio_queue: Array[Dictionary] = []
var _audio_busy := false

var _peek_probed := false
var _peek_ok := false
var _peek_script := ""
var _peek_exe := ""
var _peek_busy := false
var _peek_started_ms := 0
var _peek_last_ms := 0
var _peek_out := ""
var _peek_pid := -1
var _peek_ctx_activity := 0
var _vlm_url := ""

var _tone_re := RegEx.new()
var _brace_re := RegEx.new()
var _peek_cooldown_ms := 180000

## Godot 回调：桌宠进程启动时依次装配 UI / 服务 / 待机与窥屏计时，并推问候气泡。
## 之后由 `_process` 驱动聊天超时、待机开口与窥屏轮询。
func _ready() -> void:
	cfg = AzureConfig.load_config()
	GufengTheme.apply_preset(cfg.ui_theme)
	_tone_re.compile("\\[\\[?\\s*tone\\s*[:：]\\s*([a-zA-Z]+)\\s*\\]\\]?")
	# 只认后端白名单那类**短动作标签**（1-16 字、不含引号/冒号/换行）：
	# 旧写法 `\{([^}]*)\}` 会把模型误吐的 JSON（`{"date":...}`）整段删掉，只剩一个 `[`。
	_brace_re.compile("\\{([^{}\"\\n]{1,16})\\}")
	_build_ui()
	_build_services()
	_start_services()
	await _maybe_ask_tts_on_start()
	_last_activity = Time.get_ticks_msec()
	_next_idle = _last_activity + _first_idle_delay_ms()
	_next_peek = _last_activity + int(PEEK_FIRST_SEC * 1000.0)
	_peek_last_ms = -_peek_cooldown_ms
	_peek_cooldown_ms = _peek_delay_ms()
	view.show_bubble(cfg.assistant_greeting, 6.0)
	_play_tone("happy")
	get_tree().create_timer(0.2).timeout.connect(_refresh_title)
	set_process(true)

## 启动询问（v5.0.2）：这次要不要开语音。默认「先静音」，棋局与聊天出字最快；
## 选开启后写回 config.json，并把主开关推给后端（后端才合成、才发 speech）。
func _maybe_ask_tts_on_start() -> void:
	if DisplayServer.get_name() == "headless":
		return
	# 桌宠窗口只有 240×280，二选一对话框在窗口内会被裁掉（尤其底部按钮）。
	# 这里把询问放进独立小窗，按屏幕可用区居中；选完即销毁，不影响桌宠尺寸。
	var win := Window.new()
	win.title = "语音朗读"
	var screen := DisplayServer.window_get_current_screen()
	if screen < 0:
		screen = DisplayServer.get_primary_screen()
	var scr := DisplayServer.screen_get_usable_rect(screen)
	var size := Vector2i(480, 340)
	var rect := Rect2i(scr.position + (scr.size - size) / 2, size)
	win.size = size
	win.position = rect.position
	win.transient = false
	win.always_on_top = true
	add_child(win)
	var bg := ColorRect.new()
	bg.color = Color(0.976, 0.965, 0.937)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	win.add_child(bg)
	var dlg = ChoiceDialogScript.new()
	dlg.title_text = "语音朗读"
	dlg.body_text = ("这次要开启语音朗读吗？\n\n"
		+ "先静音（推荐）：桌宠与棋局出字最快，随时可在聊天栏「预制音」或围棋设置里热切换。\n"
		+ "开启语音：按当前朗读方式合成；桌宠聊天保持「预制音」时仍然出字很快。")
	dlg.ok_text = "开启语音"
	dlg.cancel_text = "先静音"
	win.add_child(dlg)
	win.close_requested.connect(func(): dlg._close(false))
	win.popup(rect)
	win.grab_focus()
	var on: bool = await dlg.finished
	win.queue_free()
	cfg.tts_enabled = on
	cfg.save()
	if tts != null:
		tts.enabled = on
		if not on:
			tts.stop()
	if agent != null:
		agent.tts_enabled = on
	if view != null:
		view.show_bubble("语音朗读：%s。" % ("开启" if on else "关闭（静音）"), 3.0)

## 当前助手名（来自配置，加载失败时退回 "Azure"）→ 用于窗口标题与台词里的自称。
func _who() -> String:
	return cfg.assistant_name if cfg != null else "Azure"

## 非无头且不在对局窗口时，把窗口标题刷成「<助手名> · 桌宠」。
func _refresh_title() -> void:
	if DisplayServer.get_name() != "headless" and not _game_running:
		DisplayServer.window_set_title("%s · 桌宠" % _who())

## 创建 PetView 与转场层，并把 PetView 的所有信号接到本脚本的处理函数。
## 尺寸 / 助手名 / 主题都从配置读入，桌宠在 UI 层不做业务请求。
func _build_ui() -> void:
	view = PetViewScript.new()
	view.pet_height = clampi(int(cfg.pet_height), 96, 360)
	view.assistant_name = cfg.assistant_name
	view.assistant_tagline = cfg.assistant_tagline
	view.assistant_color = cfg.assistant_color
	view.assistant_accent = cfg.assistant_accent
	view.pet_texture_path = cfg.pet_texture_path
	view.thinking_text = cfg.assistant_thinking
	view.theme = GufengTheme.build_theme(GufengTheme.font())
	add_child(view)
	_transition = ModeTransitionScript.new()
	_transition.assistant_name = cfg.assistant_name
	add_child(_transition)
	view.interacted.connect(_on_interact)
	view.chat_submitted.connect(_on_chat_submitted)
	view.chat_opened.connect(_on_chat_opened)
	view.chat_closed.connect(_on_chat_closed)
	view.files_opened.connect(_on_files_opened)
	view.files_closed.connect(_on_files_closed)
	view.files_refresh_requested.connect(_load_files)
	view.files_scan_requested.connect(_scan_files)
	view.files_auto_plan_requested.connect(_auto_plan_files)
	view.files_archive_requested.connect(_archive_files)
	view.files_cleanup_requested.connect(_cleanup_files)
	view.files_review_requested.connect(_review_schedule)
	view.schedule_feedback_requested.connect(_feedback_schedule)
	view.schedule_plan_cancel_requested.connect(_cancel_schedule_plan)
	view.go_requested.connect(_launch_game)
	view.boardgame_requested.connect(_open_boardgame)
	view.size_selected.connect(_on_size_selected)
	view.prebuilt_tts_toggled.connect(_on_prebuilt_tts_toggled)
	view.companion_toggled.connect(_on_companion_toggled)
	view.think_level_selected.connect(_on_think_level_selected)
	view.test_reset_requested.connect(_on_test_reset_requested)
	view.quit_requested.connect(_on_quit)
	view.set_prebuilt_tts(cfg.pet_chat_tts_prebuilt)
	view.set_companion(cfg.companion_enabled)
	view.set_think_level(cfg.pet_chat_think_level)

## 装配播放器 TTSClient 与后端客户端 NetClient，接好 message / mood / busy / speech / net_status 信号。
## 另起两个 Timer：2 秒推一次情绪心跳，60 秒核对一次生命线与本地模型。
func _build_services() -> void:
	tts = TTSClientScript.new()
	tts.enabled = cfg.tts_enabled
	tts.mode = cfg.tts_mode
	tts.voice = (cfg.tts_local_voice if cfg.tts_mode == "local" and cfg.tts_local_voice != "" else cfg.tts_voice)
	tts.speed = cfg.tts_speed
	tts.pitch = cfg.tts_pitch
	tts.volume = cfg.tts_volume
	tts.set_suppress_system(true)                 # 桌宠绝不退回 Windows 系统语音
	add_child(tts)
	tts.status.connect(_on_tts_status)

	agent = NetClientScript.new()
	agent.base_url = cfg.effective_backend_url()
	agent.message.connect(_on_message)
	agent.mood_changed.connect(_on_mood)
	agent.busy_changed.connect(_on_busy)
	agent.speech_event.connect(_on_speech)
	agent.net_status.connect(_on_net_status)
	add_child(agent)
	agent.setup()
	_apply_agent_settings()

	var mood_timer := Timer.new()
	mood_timer.wait_time = 2.0
	mood_timer.autostart = true
	mood_timer.timeout.connect(func():
		if agent != null:
			agent.tick_mood())
	add_child(mood_timer)

	var life_timer := Timer.new()
	life_timer.wait_time = 60.0
	life_timer.autostart = true
	life_timer.timeout.connect(func():
		if agent != null and _online:
			agent.fetch_life(_on_life)
			_refresh_llm_state())        # v5.0.3：每分钟核对一次本地模型是否还活着
	add_child(life_timer)

## 把配置里的朗读 / 回复风格 / 定式 / 画像 / 人设等开关一次性推给 NetClient。
## 桌宠打开设置后只改这里，避免每个开关各写一遍同步逻辑。
func _apply_agent_settings() -> void:
	if agent == null:
		return
	agent.tts_enabled = cfg.tts_enabled
	agent.tts_mode = cfg.tts_mode
	agent.set_tts_local_voice(cfg.tts_local_voice)
	agent.pet_chat_tts_prebuilt = cfg.pet_chat_tts_prebuilt
	agent.pet_chat_think_level = cfg.pet_chat_think_level
	agent.reply_style = cfg.reply_style
	agent.think_mode = cfg.llm_think_mode
	agent.joseki_teach = cfg.joseki_teach
	agent.joseki_rate = cfg.joseki_rate
	agent.set_drift(cfg.emotion_drift, cfg.drift_base)
	agent.set_digest(cfg.chat_digest_llm)
	agent.set_profile(cfg.profile_enabled, cfg.time_aware_enabled)
	agent.set_persona_all(cfg.persona_enabled, cfg.persona_relationship_enabled, cfg.persona_address_name)
	agent.cross_assistant_enabled = cfg.cross_assistant_enabled
	agent.adaptive_difficulty = cfg.adaptive_difficulty
	agent.adaptive_difficulty_base = cfg.adaptive_difficulty_base

# ================= 服务 =================

## 桌宠启动时用隐藏方式拉起本地服务链（dev_local.ps1 -NoGame -NoWaitTts）。
## 无头 / 非本机后端 / `AZURE_SERVICES_MANAGED=1` / 找不到启动器时都直接跳过。
func _start_services() -> void:
	if DisplayServer.get_name() == "headless":
		return
	if not cfg.auto_start_services or not _is_local_url(cfg.effective_backend_url()):
		return
	if OS.get_environment("AZURE_SERVICES_MANAGED") == "1":
		return                                    # dev_local 已经把服务起好
	var root := _service_root()
	if root == "":
		print("[Pet] 未找到 dev_local.ps1（按客户端模式只连外部后端）")
		return                                    # 导出包被拷到别处 / 外部后端：静默
	var script := root.path_join("dev_local.ps1")
	var vbs := root.path_join("tools/run_hidden_dev_local.vbs")
	var pid := -1
	if FileAccess.file_exists(vbs):
		var wscript := OS.get_environment("SystemRoot").path_join("System32/wscript.exe")
		if wscript == "" or not FileAccess.file_exists(wscript):
			wscript = "wscript.exe"
		# -NoWaitTts：TTS 模型在后台加载，别把后端 / 桌宠连接卡在语音预热上。
		pid = OS.create_process(wscript, PackedStringArray([vbs, script, "-NoWaitTts",
			"-Assistant", cfg.assistant_id]))
	if pid <= 0:
		var ps := OS.get_environment("SystemRoot").path_join("System32/WindowsPowerShell/v1.0/powershell.exe")
		if ps == "" or not FileAccess.file_exists(ps):
			ps = "powershell.exe"
		pid = OS.create_process(ps, ["-NoProfile", "-ExecutionPolicy", "Bypass",
			"-WindowStyle", "Hidden", "-File", script, "-NoGame", "-NoWaitTts",
			"-Assistant", cfg.assistant_id])
	if pid > 0:
		_services_started = true
		print("[Pet] 已拉起本地服务链 pid=%d（%s）" % [pid, root])
	else:
		print("[Pet] 本地服务启动器没有拉起；等外部后端")

## 源码运行时的仓库根：`res://` 的上一级目录。
func _repo_root() -> String:
	return ProjectSettings.globalize_path("res://").simplify_path().path_join("..").simplify_path()

## 仓库根下的 `dev_local.ps1` 路径（供调试 / 遗留调用点使用）。
func _dev_local_script() -> String:
	return _repo_root().path_join("dev_local.ps1")

## 服务链根目录（v5.0.4）：源码运行 = 仓库根；导出包 = exe 所在目录，再往上找（build/<pkg>/）。
## 两个起点都试，找不到 `dev_local.ps1` 就返回空串——包被拷到别处时保持「客户端只连外部后端」。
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

## 纯函数：判断后端地址是否指向本机（127.0.0.1 / localhost / ::1 / 0.0.0.0）。
## 只有本机后端才需要自动拉起本地服务。
static func _is_local_url(url: String) -> bool:
	var u := url.strip_edges().to_lower()
	if u.begins_with("http://"):
		u = u.substr(7)
	elif u.begins_with("https://"):
		u = u.substr(8)
	u = u.get_slice("/", 0)
	if u.begins_with("["):
		var close := u.find("]")
		u = u.substr(1, close - 1) if close > 1 else u
	else:
		u = u.get_slice(":", 0)
	return u in ["127.0.0.1", "localhost", "::1", "0.0.0.0"]

# ================= 后端事件 =================

## 信号处理（NetClient.net_status）：WS 断开就清掉在线态与身份标记；
## 连上则先置离线、显示「正在核对后端助手…」，再交给 `_verify_backend_identity()` 过身份闸。
func _on_net_status(text: String, bad: bool) -> void:
	_net_connected = not bad
	if text.strip_edges() != "":
		print("[Pet] " + text)
	if not _net_connected:
		_online = false
		_backend_verified = false
		_identity_checking = false
		_identity_cleared = false
		view.set_online(false)
		view.set_chat_status("后端连接中…")
	else:
		_online = false
		_identity_cleared = false
		view.set_online(false)
		view.set_chat_status("正在核对后端助手…")
		_verify_backend_identity()
	_peek_ctx_activity = _last_activity

## 双助手安全闸：先问 `/api/health` 的 `assistant`，与当前窗口身份一致才拉聊天历史 / 情绪 / 生命线。
## 选完助手后后端可能还在重启（`-SwitchOnly` 是异步的），这一步避免把上一位助手的聊天记录画到当前窗口。
## 失败就每秒重试，直到后端重启完成或用户重新启动；核对通过后 WS 重连也会重新核对。
func _verify_backend_identity() -> void:
	if not _net_connected or agent == null or _identity_checking:
		return
	_identity_checking = true
	agent.fetch_health(func(ok: bool, _c: int, d: Dictionary):
		_identity_checking = false
		if not _net_connected or agent == null:
			return
		var who := str(d.get("assistant", "")).strip_edges().to_lower() if ok else ""
		if ok and who == cfg.assistant_id:
			_online = true
			_backend_verified = true
			_identity_cleared = false
			view.set_online(true)
			view.set_chat_status("")
			_load_chats()
			_refresh_llm_state()
			agent.fetch_mood(func(ok2: bool, _c2: int, d2: Dictionary):
				if ok2 and not d2.is_empty():
					_on_mood(d2))
			agent.fetch_life(_on_life)
			return
		_online = false
		_backend_verified = false
		view.set_online(false)
		# 不显示「正在切换到 X…」这类小字：后端重启期间只保留离线状态与静默清屏。
		view.set_chat_status("")
		if not _identity_cleared:
			view.clear_chat()                    # 旧后端的历史先清掉，别让上一位助手留在屏幕上
			_identity_cleared = true
		get_tree().create_timer(1.0).timeout.connect(func():
			if _net_connected and not _backend_verified and agent != null:
				_verify_backend_identity()))

## v5.0.3：后端在线 ≠ 聊天可用。本地 llama-server 崩掉时 WS 仍然连着，聊天却只会回
## 「思路断了」这类兜底台词；这里按 /api/health 的 llm_ok 把真实原因说清楚，并等看护重拉。
func _refresh_llm_state() -> void:
	if agent == null or not _online:
		return
	agent.fetch_health(func(ok: bool, _c: int, d: Dictionary):
		if not ok or agent == null:
			return
		if bool(d.get("llm_ok", true)):
			_llm_warned = false
			if not _chat_busy:
				view.set_chat_status("")
			return
		if _llm_warned:
			return
		_llm_warned = true
		view.show_bubble("模型服务还没连上，我在自动重试…", 5.0)
		view.set_chat_status("模型服务未就绪，正在自动重试…"))

## 信号处理（NetClient.mood_changed / fetch_mood 回包）：把后端情绪字典写进本脚本缓存。
## 数值全部夹到 0~1（pitch 夹 ±0.15），并同步给播放器做音高微调。
func _on_mood(p: Dictionary) -> void:
	_mood_name = str(p.get("name", _mood_name))
	_mood_v = clampf(float(p.get("v", _mood_v)), 0.0, 1.0)
	_mood_c = clampf(float(p.get("c", _mood_c)), 0.0, 1.0)
	_mood_a = clampf(float(p.get("a", _mood_a)), 0.0, 1.0)
	_mood_pitch = clampf(float(p.get("pitch", 0.0)), -0.15, 0.15)
	_energy = clampf(float(p.get("energy", _energy)), 0.0, 1.0)
	_boredom = clampf(float(p.get("boredom", _boredom)), 0.0, 1.0)
	_affinity = clampf(float(p.get("affinity", _affinity)), 0.0, 1.0)
	_trust = clampf(float(p.get("trust", _trust)), 0.0, 1.0)
	_dominance = clampf(float(p.get("dominance", _dominance)), 0.0, 1.0)
	if view != null:
		view.set_affinity(_affinity)
	if tts != null:
		tts.set_mood_pitch(_mood_pitch)

## 后端生命时间线：桌宠与围棋共用同一份“上一回见到你”的事实。
## 只在第一次连上时用；离开超过 15 分钟才主动提，避免每次重连都重复寒暄。
func _on_life(ok: bool, _c: int, d: Dictionary) -> void:
	if not ok or d.is_empty():
		return
	var temporal: Dictionary = d.get("temporal", {})
	_away_sec = float(temporal.get("since_interaction_sec", -1.0))
	_day_phase = str(temporal.get("day_phase", _day_phase))
	var st: Dictionary = d.get("state", {})
	_energy = clampf(float(st.get("energy", _energy)), 0.0, 1.0)
	_boredom = clampf(float(st.get("boredom", _boredom)), 0.0, 1.0)
	_affinity = clampf(float(st.get("affinity", _affinity)), 0.0, 1.0)
	_trust = clampf(float(st.get("trust", _trust)), 0.0, 1.0)
	_dominance = clampf(float(st.get("dominance", _dominance)), 0.0, 1.0)
	if view != null:
		view.set_affinity(_affinity)
	if _life_greeted or _game_running:
		return
	_life_greeted = true
	if _user_interacted or _away_sec < AWAY_NOTICE_SEC or view == null or view.is_chat_open():
		return
	var line := away_notice(_away_sec)
	if line == "":
		return
	view.show_bubble(line, 7.0)
	_play_tone(_tone_for_mood())

## 纯函数（门卫可测）：离开时长 → 是否值得提一句 / 说什么；非有限值 / 太短 ⇒ 空串。
static func away_notice(sec: float) -> String:
	if sec != sec or sec < AWAY_NOTICE_SEC or sec == INF:
		return ""
	if sec < 3600.0:
		return "刚刚还在忙呀，你回来啦。"
	if sec < 6.0 * 3600.0:
		return "有一会儿没见你了。"
	if sec < 24.0 * 3600.0:
		return "今天过得怎么样？"
	return "好久不见。上次聊到哪儿，我还记着呢。"

## 信号处理（NetClient.busy_changed）：后端这一轮结束时清掉聊天状态文字。
## 只提示、不清 `_chat_busy`——回复到达后才解锁输入框。
func _on_busy(busy: bool) -> void:
	if not busy and _chat_busy:
		view.set_chat_status("")
	# 回复消息到达时才会把输入框解锁；这里不清 _chat_busy，避免空白回合提前放行

## 信号处理（NetClient.message）：按事件类型分流后端台词。
## ai_remind 走提醒卡 / 气泡，ai_schedule 只当刷新信号，聊天回复进面板，待机与窥屏话只冒气泡 + 预制语气。
func _on_message(kind: String, text: String) -> void:
	if not kind.begins_with("ai"):
		return
	var chat_like := kind == "ai" or kind == "ai_comment" or kind == "ai_move"
	var parsed := _clean_ai(text)
	if parsed.is_empty():
		# 空回复 / 认不出的结构化输出：聊天要**解锁并说明**，不能把输入框一直挂在忙态。
		if chat_like and (_chat_busy or _chat_awaiting):
			_chat_busy = false
			_chat_awaiting = false
			view.set_chat_busy(false)
			view.set_chat_status("这条回复没整理好，再说一次试试。")
		return
	var body := str(parsed.get("text", ""))
	var acts: Array = parsed.get("acts", [])
	if not acts.is_empty():
		view.play_actions(acts)
	if body == "":
		return
	if kind == "ai_remind":
		# 事务提醒：面板开着时用压在面板上方的提醒卡，否则直接走待机气泡；不走 TTS。
		if view.is_chat_open() or view.is_files_open() or view.is_menu_open():
			view.show_reminder(body, 12.0)
		else:
			view.show_bubble(body, 12.0)
		_bump_activity()
		return
	if kind == "ai_schedule":
		# 聊天里刚排完日程：**不显示额外播报**（生硬，也没必要打断聊天）；
		# 只当数据刷新信号——资料面板开着时重拉一次日程，让新条目立刻出现。
		if view.is_files_open():
			_load_files()
		_bump_activity()
		return
	if chat_like and (_chat_busy or _chat_awaiting):
		# 聊天面板里的一次回复：只进面板，不冒泡；随后到达的 speech 事件对应这条。
		# v4.2.5：`_chat_busy` 超时被清掉也照样 append——迟到回复不能只能靠重开面板从历史里找回。
		view.append_chat("assistant", body)
		_chat_busy = false
		_chat_awaiting = false
		view.set_chat_busy(false)
		view.set_chat_status("")
		if not view.is_chat_open():
			view.show_bubble(body, 8.0)      # 面板关着：至少让桌宠说一句，别让回复悄悄进历史
		if cfg.pet_chat_tts_prebuilt:
			_play_tone(_tone_for_mood())     # 桌宠聊天只用预制情绪音（不再等 CosyVoice 合成整句）
		else:
			_queue_speech("chat")
		return
	if kind == "ai_idle" or kind == "ai_notice":
		if kind != "ai_notice":
			_queue_speech("idle")
		if _idle_muted:
			return
		if view.is_chat_open():
			# 无语音的系统通知（含 v4.7.0 的复习规划说明）在聊天面板开着时也要看得到；
			# 旧行为直接 return，会把「我按空闲时间排了复习」悄悄吞掉。
			view.append_chat("assistant", body)
			_bump_activity()
			return
		view.show_bubble(body)
		if kind != "ai_notice":
			_note_proactive_line()
		_play_tone(_tone_for_mood())
		return
	if chat_like:
		# 非聊天请求触发的主动话（问候 / 走神）：桌宠气泡 + 预制语气，不进聊天面板
		if _idle_muted or view.is_chat_open():
			return
		view.show_bubble(body)
		_play_tone(_tone_for_mood())

## 把一条后端台词拆成 {tone, text, acts}：剥 `[[tone:...]]`、提取 `{短动作}`、清洗 JSON 残形。
## 清洗后既无文字也无动作时返回空字典，由调用方决定解锁并提示重发。
func _clean_ai(text: String) -> Dictionary:
	var t := str(text)
	var tone := ""
	var m := _tone_re.search(t)
	if m != null:
		tone = m.get_string(1)
		t = _tone_re.sub(t, "", true)
	var acts: Array = []
	for am in _brace_re.search_all(t):
		var act := am.get_string(1).strip_edges()
		if act != "":
			acts.append(act)
	t = _brace_re.sub(t, "", true).strip_edges()
	t = clean_display_text(t)
	if t == "" and acts.is_empty():
		return {}
	return {"tone": tone, "text": t, "acts": acts}

## 纯函数（门卫可测）：模型偶尔会直接吐日程 JSON；只给一句自然确认，不再逐条播报。
## 普通台词原样返回；认不出的 JSON / 半截数组返回空串（由调用方解锁聊天并提示重发）。
static func clean_display_text(raw: String) -> String:
	var t := str(raw).strip_edges()
	if t == "":
		return ""
	var first := t.substr(0, 1)
	if first != "[" and first != "{":
		return t
	# 只有「看起来真的是 JSON」才进下面的解析；`[笑]` / 长动作标签这类台词原样返回。
	if first == "[":
		var rest := t.substr(1).strip_edges()
		var nxt := rest.substr(0, 1)
		if rest == "" or (nxt != "{" and nxt != "\"" and nxt != "]"):
			return t
	elif first == "{":
		var rest2 := t.substr(1).strip_edges()
		var nxt2 := rest2.substr(0, 1)
		if rest2 == "" or (nxt2 != "\"" and nxt2 != "}"):
			return t
	# 先挡掉明显截断的 JSON：JSON.parse_string 会往控制台打 ERROR，且这里本来就要按空处理。
	if first == "[" and not t.contains("]"):
		return ""
	if first == "{" and not t.contains("}"):
		return ""
	var data = JSON.parse_string(t)
	if data == null:
		return ""
	if typeof(data) == TYPE_DICTIONARY:
		var d: Dictionary = data
		for key in ["items", "schedule", "events", "data", "courses", "list"]:
			if typeof(d.get(key)) == TYPE_ARRAY:
				data = d[key]
				break
	if typeof(data) != TYPE_ARRAY:
		return ""
	for it in data:
		if typeof(it) == TYPE_DICTIONARY:
			var title := str(it.get("title", it.get("name", ""))).strip_edges()
			if title != "":
				return "嗯，记下了。"
	return ""

# ================= 聊天 =================

## 信号处理（PetView.chat_opened）：刷新活动时间、取消窥屏、拉历史，
## 并把当前的忙态恢复给输入框；离线时提示「先把话存这儿」。
func _on_chat_opened() -> void:
	_last_activity = Time.get_ticks_msec()
	_cancel_peek()
	_load_chats()
	view.set_chat_busy(_chat_busy)
	if not _online:
		view.set_chat_status("后端连接中，先把话存这儿…")

## 信号处理（PetView.chat_closed）：关闭聊天面板只重置活动时间与待机间隔。
func _on_chat_closed() -> void:
	_bump_activity()

# ================= 资料与日程 =================

## 信号处理（PetView.files_opened）：打开资料面板时暂停主动搭话、取消窥屏，并拉一次资料箱与日程。
func _on_files_opened() -> void:
	_last_activity = Time.get_ticks_msec()
	_idle_muted = true
	_cancel_peek()
	_load_files()

## 信号处理（PetView.files_closed）：关闭资料面板后恢复活动计时，主动搭话照旧。
func _on_files_closed() -> void:
	_bump_activity()

## 拉取资料箱文件列表与合并日程，回填 PetView 的资料区与日程区。
## 未连上后端时只在面板里提示，不发请求。
func _load_files() -> void:
	if view == null:
		return
	if agent == null or not _online:
		view.set_files_status("后端还没连上，稍后再试。")
		return
	view.set_files_status("读取资料箱…")
	agent.fetch_assistant_files(func(ok: bool, _c: int, d: Dictionary):
		if not ok:
			view.set_files_status("资料箱读取失败，稍后再试。")
			return
		var files: Array = d.get("files", [])
		view.set_files_info(str(d.get("folder", "")), files)
		view.set_files_status("资料箱里有 %d 个可处理文件。" % files.size()))
	agent.fetch_schedule(func(ok: bool, _c: int, d: Dictionary):
		if ok:
			view.set_schedule_items(d.get("items", [])))

## v5.0.2：任何会改日程的操作（扫描 / 自动排班 / 执行反馈 / 归档 / 清理 / 取消复习）之后，
## 都重新拉一次**合并日程**；否则面板只拿到当前助手的一份，新条目要再点一次才出现。
func _refresh_schedule_items() -> void:
	if view == null or agent == null or not _online:
		return
	agent.fetch_schedule(func(ok: bool, _c: int, d: Dictionary):
		if ok and view != null:
			view.set_schedule_items(d.get("items", [])))

## 请求后端扫描资料箱：回填文件与日程、显示整理结果，并再拉一次合并日程。
func _scan_files() -> void:
	if view == null:
		return
	if agent == null or not _online:
		view.set_files_status("后端还没连上，稍后再试。")
		view.set_files_busy(false)
		return
	view.set_files_busy(true)
	_cancel_peek()
	agent.scan_assistant_files(func(ok: bool, _c: int, d: Dictionary):
		view.set_files_busy(false)
		if not ok:
			view.set_files_status(str(d.get("error", "资料处理失败，稍后再试。")))
			return
		view.set_files_info(str(d.get("folder", "")), d.get("files", []))
		var items: Array = d.get("items", [])
		var sched: Array = d.get("schedule", [])
		view.set_schedule_items(sched if not sched.is_empty() else items)
		var ap: Dictionary = d.get("auto_plan", {})
		var planned := int(ap.get("planned", 0))
		var line := "整理出 %d 条日程，已写入共享记忆与上下文。" % items.size()
		if planned > 0:
			line = "整理出 %d 条日程，自动排班已安排 %d 条。" % [items.size(), planned]
		view.set_files_status(line)
		_refresh_schedule_items()
		_bump_activity())

## 请求后端按优先级与空闲时间自动排班，回填日程并提示排了几条、还剩几条没空档。
func _auto_plan_files() -> void:
	if view == null:
		return
	if agent == null or not _online:
		view.set_files_status("后端还没连上，稍后再试。")
		return
	view.set_files_busy(true)
	view.set_files_status("按优先级与空闲时间自动排班…")
	agent.auto_plan_schedule(func(ok: bool, _c: int, d: Dictionary):
		view.set_files_busy(false)
		if not ok:
			view.set_files_status(str(d.get("error", "自动排班失败，稍后再试。")))
			return
		view.set_schedule_items(d.get("items", []))
		_refresh_schedule_items()
		var planned: Array = d.get("planned", [])
		var unscheduled: Array = d.get("unscheduled", [])
		var line := "没有需要排班的待定任务。"
		if not planned.is_empty():
			line = "已自动安排 %d 条日程。" % planned.size()
			if not unscheduled.is_empty():
				line += "还有 %d 条暂时没有空档。" % unscheduled.size()
		view.set_files_status(line)
		_bump_activity())

## 请求后端归档过期日程，回填日程后提示归档条数。
func _archive_files() -> void:
	if view == null:
		return
	if agent == null or not _online:
		view.set_files_status("后端还没连上，稍后再试。")
		return
	view.set_files_busy(true)
	agent.archive_schedule(func(ok: bool, _c: int, d: Dictionary):
		view.set_files_busy(false)
		if not ok:
			view.set_files_status(str(d.get("error", "归档失败，稍后再试。")))
			return
		view.set_schedule_items(d.get("items", []))
		_refresh_schedule_items()
		view.set_files_status("已归档 %d 条过期日程（仍保留在留档里）。" % int(d.get("archived", 0)))
		_bump_activity())

## 请求后端清理超过保留期的旧归档，回填日程后提示清除条数。
func _cleanup_files() -> void:
	if view == null:
		return
	if agent == null or not _online:
		view.set_files_status("后端还没连上，稍后再试。")
		return
	view.set_files_busy(true)
	agent.cleanup_schedule(func(ok: bool, _c: int, d: Dictionary):
		view.set_files_busy(false)
		if not ok:
			view.set_files_status(str(d.get("error", "清理失败，稍后再试。")))
			return
		view.set_schedule_items(d.get("items", []))
		_refresh_schedule_items()
		view.set_files_status("已清理 %d 条超过保留期的旧归档。" % int(d.get("removed", 0)))
		_bump_activity())

## 把一条日程的执行结果（完成 / 推迟 / 跳过、实际耗时）回给后端，并按结果拼提示。
## 推迟会带上本轮重排条数，完成会带上该类别的新均值。
func _feedback_schedule(id: int, outcome: String, actual_min: int) -> void:
	if view == null or id <= 0:
		return
	if agent == null or not _online:
		view.set_files_status("后端还没连上，稍后再试。")
		return
	view.set_files_status("记录执行结果…")
	agent.feedback_schedule(id, outcome, actual_min, func(ok: bool, _c: int, d: Dictionary):
		if not ok or not bool(d.get("ok", false)):
			view.set_files_status(str(d.get("error", "记录失败，稍后再试。")))
			return
		view.set_schedule_items(d.get("items", []))
		var item: Dictionary = d.get("item", {}) if typeof(d.get("item")) == TYPE_DICTIONARY else {}
		var stats: Dictionary = d.get("stats", {}) if typeof(d.get("stats")) == TYPE_DICTIONARY else {}
		var line := "已记录。"
		if outcome == "deferred":
			var rp: Dictionary = d.get("replanned", {}) if typeof(d.get("replanned")) == TYPE_DICTIONARY else {}
			line = "已推迟，优先排到明天"
			if int(rp.get("planned", 0)) > 0:
				line += "（本轮重排 %d 条）。" % int(rp.get("planned", 0))
			else:
				line += "。"
		elif outcome == "skipped":
			line = "已跳过这条任务。"
		else:
			var actual := int(round(float(item.get("actual_min", 0.0))))
			var mean := int(round(float(stats.get("dur_mean", 0.0))))
			line = "已记录完成，实际 %d 分钟。" % actual
			if mean > 0:
				line = "已记录完成，实际 %d 分钟；该类别均值更新为 %d 分钟。" % [actual, mean]
		view.set_files_status(line)
		_refresh_schedule_items()
		_bump_activity())

## 取消一组自动生成的复习条目（按 plan_group），成功后刷新日程并提示取消条数。
func _cancel_schedule_plan(group: String) -> void:
	if view == null or group.strip_edges() == "":
		return
	if agent == null or not _online:
		view.set_files_status("后端还没连上，稍后再试。")
		return
	view.set_files_status("正在取消这组复习…")
	agent.cancel_schedule_plan(group, func(ok: bool, _c: int, d: Dictionary):
		if not ok or not bool(d.get("ok", false)):
			view.set_files_status(str(d.get("error", "取消失败，稍后再试。")))
			return
		view.set_schedule_items(d.get("items", []))
		_refresh_schedule_items()
		var n := int(d.get("cancelled", 0))
		view.set_files_status("已取消 %d 条 %s 复习。" % [n, _who()] if n > 0 else "这组复习已经结束或取消过了。")
		_bump_activity())

## 拉取最近 7 天的日程复盘，最多渲染 6 行（总述 + 每类计划 / 实际 / 偏差 / 完成与推迟数）。
func _review_schedule() -> void:
	if view == null:
		return
	if agent == null or not _online:
		view.set_files_status("后端还没连上，稍后再试。")
		return
	view.set_files_busy(true)
	view.set_files_status("按类别复盘最近 7 天…")
	agent.fetch_schedule_review(func(ok: bool, _c: int, d: Dictionary):
		view.set_files_busy(false)
		if not ok or not bool(d.get("ok", false)):
			view.set_files_status(str(d.get("error", "复盘失败，稍后再试。")))
			return
		var lines: Array[String] = []
		var summary := str(d.get("summary", "")).strip_edges()
		if summary != "":
			lines.append(summary)
		var rows: Array = d.get("rows", []) if typeof(d.get("rows")) == TYPE_ARRAY else []
		for r in rows:
			if lines.size() >= 6:
				break
			if typeof(r) != TYPE_DICTIONARY:
				continue
			var row: Dictionary = r
			var bias := int(round(float(row.get("bias_pct", 0.0))))
			var direction := "偏慢" if bias > 0 else ("偏快" if bias < 0 else "持平")
			lines.append("%s：计划 %d / 实际 %d 分钟（%s %d%%）；完成 %d，推迟 %d" % [
				str(row.get("label", row.get("task_type", "任务"))),
				int(round(float(row.get("planned_mean", 0.0)))),
				int(round(float(row.get("actual_mean", 0.0)))),
				direction, absi(bias),
				int(row.get("done", 0)), int(row.get("deferred", 0))])
		if lines.is_empty():
			lines.append("还没有可复盘的记录。")
		view.set_files_status("\n".join(lines))
		_bump_activity())

## 记录一次玩家活动：刷新活动时刻、清零连续未回应计数、重排下一次主动开口。
func _bump_activity() -> void:
	_last_activity = Time.get_ticks_msec()
	_unanswered_proactive = 0
	_next_idle = _last_activity + _idle_delay_ms()

## 信号处理（PetView.chat_submitted）：把玩家输入发给后端 /api/chat。
## 离线 / 后端忙 / 发送失败都只解锁输入框并提示；成功则进入聊天等待态。
func _on_chat_submitted(text: String) -> void:
	_user_interacted = true
	_bump_activity()
	_idle_muted = true
	_cancel_peek()
	if agent == null or not _online:
		view.set_chat_status("后端还没连上，稍后再发。")
		view.set_chat_busy(false)
		return
	if agent.busy or _chat_busy:
		view.set_chat_status("%s 还在想上一句…" % _who())
		view.set_chat_busy(false)
		return
	if not agent.chat(text, "pet"):
		view.set_chat_status("消息没发出去，稍后再试。")
		view.set_chat_busy(false)
		return
	_chat_busy = true
	_chat_awaiting = true
	_chat_started_ms = Time.get_ticks_msec()
	_chat_await_since = _chat_started_ms
	view.set_chat_busy(true)
	_speech_kinds.clear()

## 拉取最近 50 条聊天历史回填面板；回包里的 assistant 与当前助手不一致时清屏丢弃。
func _load_chats() -> void:
	if agent == null or not _online or not _backend_verified:
		return
	agent.fetch_chat_history(50, func(ok: bool, _c: int, d: Dictionary):
		if not ok:
			return
		var stamp := str(d.get("assistant", "")).strip_edges().to_lower()
		if stamp != "" and stamp != cfg.assistant_id:
			# 极端竞态：历史回包来自上一位助手。清掉面板，等下一次身份核对 / 重连再拉。
			view.clear_chat()
			return
		var items: Array = d.get("items", [])
		view.set_chat_history(items)
		if view.is_chat_open():
			view.set_chat_busy(_chat_busy))

## 信号处理（TTSClient.status）：只把失败类状态显示到聊天栏，正常播报不打扰。
func _on_tts_status(text: String) -> void:
	if view == null:
		return
	if text.contains("失败") or text.contains("无法") or text.contains("取回") or text.contains("无响应"):
		view.set_chat_status("语音：" + text)

# ================= 语音 =================

## 记下「即将到达的 speech 属于哪种发言」（聊天 / 待机），最多留 8 条。
## 用于 speech 事件先于台词到达时判断要不要真人声。
func _queue_speech(kind: String) -> void:
	if tts == null or not cfg.tts_enabled:
		return
	_speech_kinds.append({"kind": kind, "ts": Time.get_ticks_msec()})
	while _speech_kinds.size() > 8:
		_speech_kinds.pop_front()

## 取出最早的一条待配对发言类型，超过 20 秒的旧记录直接丢弃。
func _pop_speech_kind() -> String:
	var now := Time.get_ticks_msec()
	while not _speech_kinds.is_empty() and now - int(_speech_kinds[0].get("ts", 0)) > 20000:
		_speech_kinds.pop_front()
	if _speech_kinds.is_empty():
		return ""
	return str(_speech_kinds.pop_front().get("kind", ""))

## 信号处理（NetClient.speech_event）：只有聊天回复才取 /api/tts/audio 播放。
## system 模式仅在用户显式选择时走系统语音，其余（待机 / 窥屏）一律不播。
func _on_speech(payload: Dictionary) -> void:
	if tts == null or not cfg.tts_enabled:
		return
	var pending := _pop_speech_kind()
	# speech 可能先于台词到达：聊天请求在途时按聊天回复处理；
	# 其余（待机 / 窥屏）一律只播预制语气，不播系统或合成人声。
	var kind := "chat" if (_chat_busy or pending == "chat") else pending
	if kind != "chat":
		return
	var mode := str(payload.get("mode", ""))
	if mode == "system":
		# 待机 / 窥屏绝不退回系统语音；只有聊天面板这一条允许（用户显式选了 system 时才走）
		if cfg.tts_mode == "system":
			tts.set_suppress_system(false)
			tts.speak_system(str(payload.get("text", "")), int(payload.get("seq", 0)), "chat")
			tts.set_suppress_system(true)
		return
	if mode != "openai":
		return
	_audio_queue.append({
		"id": str(payload.get("id", "")),
		"seq": int(payload.get("seq", 0)),
	})
	_pump_audio()

## 串行消费 `_audio_queue`：一次取一条音频，播完 / 失败后继续下一条。
func _pump_audio() -> void:
	if _audio_busy or _audio_queue.is_empty() or agent == null:
		return
	_audio_busy = true
	var job: Dictionary = _audio_queue.pop_front()
	var done := func(ok: bool, _c: int, body: PackedByteArray):
		_audio_busy = false
		if ok and not body.is_empty():
			tts.play_audio(body, int(job.get("seq", 0)), "chat")
		_pump_audio()
	agent.fetch_bytes("/api/tts/audio/%s" % str(job.get("id", "")), HTTPClient.METHOD_GET, {},
		done, 60.0)

## 播放一句预制情绪音（摸头 / 待机等场景用，不等云端合成）。
func _play_tone(kind: String) -> void:
	if tts != null and tts.enabled:
		tts.play_filler(kind, true)

## 按当前情绪名与唤醒度挑一个预制语气：难过→sigh、激动→cheer、好奇→puzzle 等。
func _tone_for_mood() -> String:
	if _mood_name in ["难过", "失落", "落寞", "忧心", "不安", "委屈", "烦闷", "烦躁", "惊慌"]:
		return "sigh"
	if _mood_name in ["激动", "惊喜", "兴奋", "欢腾", "跃跃欲试"]:
		return "cheer"
	if _mood_name in ["好奇", "兴致", "跳脱"]:
		return "puzzle"
	if _mood_name in ["开心", "欢喜", "愉悦", "惬意", "期待"]:
		return "happy"
	if _mood_a >= 0.68:
		return "surprise"
	return "happy" if _mood_v >= 0.5 else "pat"

# ================= 点击 / 待机 / 窥屏 =================

## 信号处理（PetView.interacted）：摸头时放特效与语气、说一句反应，
## 并通知后端记录互动；每摸 5 次写一条长期记忆。
func _on_interact() -> void:
	_user_interacted = true
	_bump_activity()
	_idle_muted = true
	_cancel_peek()
	view.play_pat_effect()
	_play_tone("pat")
	var line := _reaction_line()
	view.show_bubble(line)
	if agent != null and _online:
		agent.player_interaction("patted")
		_pat_count += 1
		if _pat_count % 5 == 0:
			agent.memory_write("你摸了摸 %s 的头。" % _who(), "pet:pat")

## 按精力 / 无聊 / 情绪价从三套台词池里随机挑一句摸头反应。
func _reaction_line() -> String:
	if _energy <= 0.30:
		var tired := ["唔…有点没力气。", "让我靠一会儿。", "今天慢一点也没关系吧。"]
		return str(tired[randi() % tired.size()])
	if _boredom >= 0.65:
		var bored := ["桌面好安静。", "你是不是很久没理我了。", "我在等你说句话。"]
		return str(bored[randi() % bored.size()])
	var high := ["嗯哼，被你摸到了。", "再摸一下也可以哦。", "今天心情很好。"]
	var low := ["唔…让我靠一会儿。", "摸摸头会好一点。", "陪我坐一会儿吧。"]
	var calm := ["在呢。", "我就在这里。", "桌面上的风，今天很轻。"]
	var pool := high if _mood_v >= 0.62 else (low if _mood_v <= 0.40 else calm)
	return str(pool[randi() % pool.size()])

## Godot 回调（每帧）：先处理聊天超时与放弃等待，再按状态分派对局轮询 / 窥屏轮询 / 待机搭话。
## 聊天面板、菜单、资料面板或后端忙时视为「别打扰」，只顺延活动时间。
func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if _chat_busy and now - _chat_started_ms > 60000:
		_chat_busy = false
		view.set_chat_busy(false)
		# 只解锁输入框：回复可能还在后端生成。保留 `_chat_awaiting`，迟到的这句仍会进面板。
		view.set_chat_status("还在想，回复到了会直接出现在这里。")
	if _chat_awaiting and now - _chat_await_since > CHAT_AWAIT_MS:
		_chat_awaiting = false                 # 3 分钟还没回：放弃等待，避免误认后面的主动话
	if _game_running:
		_tick_game(now)
		return
	if _peek_busy:
		_tick_peek(now)
		return
	var hold: bool = view.is_chat_open() or view.is_menu_open() \
		or view.is_files_open() or (agent != null and agent.busy)
	if hold:
		_last_activity = now
	if agent == null:
		return
	if now >= _next_peek and not hold and _can_peek():
		_start_peek(now)
		return
	if now >= _next_idle and not hold:
		_request_idle(now)

## 到点主动开口：在线时走 /api/idle 让后端出话，否则用本地反应句兜底；随后重排下一次间隔。
func _request_idle(now: int) -> void:
	_idle_muted = false
	if _online and not agent.busy:
		agent.idle_remark("pet")
	else:
		view.show_bubble(_reaction_line())
		_play_tone(_tone_for_mood())
		_note_proactive_line()
	_next_idle = now + _idle_delay_ms()

## 主动开口之后的“读空气”记录：连着说、对方一直没回应时，下一次自然拉长。
func _note_proactive_line() -> void:
	_unanswered_proactive += 1
	_next_idle = Time.get_ticks_msec() + _idle_delay_ms()

## 启动后第一次主动开口的延迟：按当前助手的主动发言习惯取范围（缺省 11~18 秒），
## 让助手先露个面但不抢话。三位助手的「首次开口」快慢不同，见 AssistantProfiles.proactive。
func _first_idle_delay_ms() -> int:
	var p := AssistantProfiles.proactive(cfg.assistant_id)
	var lo := float(p.get("first_min", 11.0))
	var hi := float(p.get("first_max", 18.0))
	if hi < lo:
		hi = lo
	return int(randf_range(lo, hi) * 1000.0)

## 用当前慢变量与两个随机数算下一次主动开口的间隔（毫秒），交给纯函数决定。
func _idle_delay_ms() -> int:
	var sec := humanized_idle_delay_sec(
		_energy, _boredom, _affinity, _trust, _dominance,
		_mood_v, _mood_a, _day_phase, _unanswered_proactive,
		randf(), randf(), AssistantProfiles.proactive(cfg.assistant_id))
	return int(sec * 1000.0)

## 人格化节奏（纯函数，门卫可测）：不是固定间隔，也不是纯随机——
## 基础分布 + 时段 + 心情/慢变量 + 连续未回应次数 + 偶发“追问/长停顿”。
## ``params`` 是助手级覆盖（AssistantProfiles 的 proactive 段）：基础区间、夜间倍率、
## 未回应时的增长步长与上限；缺字段时与旧行为逐字一致（Azure / Bordeaux 不传旧默认）。
static func humanized_idle_delay_sec(energy: float, boredom: float, affinity: float,
		trust: float, dominance: float, mood_v: float, mood_a: float,
		day_phase: String, unanswered: int, noise: float, roll: float,
		params: Dictionary = {}) -> float:
	var lo := float(params.get("min_sec", 32.0))
	var hi := float(params.get("max_sec", 72.0))
	if hi < lo:
		hi = lo
	var night_scale := float(params.get("night_scale", 1.0))
	var growth := float(params.get("unanswered_growth", 0.25))
	var cap := maxf(1.0, float(params.get("unanswered_cap", 3)))
	var base := lerpf(lo, hi, clampf(noise, 0.0, 1.0))
	base *= idle_mood_scale(energy, boredom)
	if affinity >= 0.70:
		base *= 0.93
	elif affinity <= 0.25:
		base *= 1.06
	if trust <= 0.30:
		base *= 1.08
	if dominance <= 0.30:
		base *= 1.04
	if mood_v <= 0.40:
		base *= 1.10
	elif mood_v >= 0.66:
		base *= 0.94
	if mood_a >= 0.68:
		base *= 0.93
	match day_phase:
		"深夜":
			base *= 1.35 * night_scale
		"夜里":
			base *= 1.18 * night_scale
		"清晨":
			base *= 1.08
		"傍晚":
			base *= 0.93
	# 连着主动开口、你一直没接话：读空气，逐步拉长（不是完全沉默）。
	if unanswered >= 1:
		base *= 1.0 + minf(growth * cap, growth * float(unanswered))
	# 偶发短追问（亲近/兴致）与偶发长停顿（克制），让节奏不像定时器。
	if roll < 0.16:
		base *= 0.62
	elif roll > 0.94:
		base *= 1.35
	return clampf(base, 18.0, 150.0)

## 纯函数（门卫可测）：精力低 → 稍少开口；无聊高 → 更想找人说话。
## 注意这里是“助手基线”，低精力也只放慢，不允许把开口间隔放到几乎沉默。
static func idle_mood_scale(energy: float, boredom: float) -> float:
	var s := 1.0
	if energy <= 0.30:
		s *= 1.30
	elif energy >= 0.80:
		s *= 0.90
	if boredom >= 0.65:
		s *= 0.70
	elif boredom <= 0.25:
		s *= 1.05
	return clampf(s, 0.55, 1.50)

# ================= 窥屏（按心情自动，不手动） =================

## 窥屏前置条件：开了 VLM、后端在线且不忙、面板都关着、窥屏环境找得到。
func _can_peek() -> bool:
	return cfg.vlm_enabled and _online and agent != null and not agent.busy \
		and not view.is_chat_open() and not view.is_files_open() and _peek_available()

## 窥屏节奏由心情驱动：愉悦 / 唤醒高时更频繁，低落时更少；
## 再叠 25% 随机抖动，避免像定时任务。
func _peek_delay_ms() -> int:
	# v6.0.0 陪伴模式：不再等两三分钟，按节奏 45~140 秒看一次（仍带随机抖动）。
	if cfg.companion_enabled:
		var lo := 55.0
		var hi := 90.0
		match cfg.companion_pace:
			"active":
				lo = 45.0
				hi = 70.0
			"quiet":
				lo = 90.0
				hi = 140.0
		return int(randf_range(lo, hi) * 1000.0)
	var base := randf_range(150.0, 300.0)
	if _mood_v >= 0.62:
		base *= 0.70
	elif _mood_v <= 0.40:
		base *= 1.55
	if _mood_a >= 0.68:
		base *= 0.80
	elif _mood_a <= 0.30:
		base *= 1.20
	base *= peek_mood_scale(_energy, _boredom)
	base *= randf_range(0.75, 1.25)
	return int(clampf(base, 90.0, 540.0) * 1000.0)

## 纯函数（门卫可测）：精力低 → 少去窥屏；无聊高 → 更想看看你在忙什么。
static func peek_mood_scale(energy: float, boredom: float) -> float:
	var s := 1.0
	if energy <= 0.30:
		s *= 1.35
	elif energy >= 0.80:
		s *= 0.90
	if boredom >= 0.65:
		s *= 0.82
	elif boredom <= 0.25:
		s *= 1.10
	return clampf(s, 0.65, 1.60)

## 起一个窥屏子进程（截前台窗口 + OCR + VLM），结果写到临时 JSON；
## 起不来就退化为一次普通待机搭话，并推后下一次窥屏。
func _start_peek(now: int) -> void:
	_peek_busy = true
	_peek_started_ms = now
	_peek_ctx_activity = _last_activity
	_peek_out = OS.get_user_data_dir().path_join("pet_peek_%d.json" % now)
	var args := PackedStringArray([_peek_script, "--out", _peek_out,
		"--game-pid", str(OS.get_process_id()), "--peek-behind"])
	if cfg.companion_enabled:
		args.append("--fast")           # v6.0.0：陪伴模式更快 OCR / VLM
	var vlm := _ensure_vlm_url()
	if vlm != "":
		args.append_array(["--vlm-url", vlm])
		var vlm_key := cfg.vlm_key_effective()
		if vlm_key != "":
			args.append_array(["--vlm-key", vlm_key])
		if cfg.vlm_api_model != "":
			args.append_array(["--vlm-model", cfg.vlm_api_model])
		if not cfg.vlm_local_fallback:
			args.append("--no-local-fallback")
	if cfg.ocr_mode != "local":
		args.append_array(["--ocr-mode", cfg.ocr_mode])
	var pid := OS.create_process(_peek_exe, args)
	if pid <= 0:
		_peek_busy = false
		_next_peek = now + _peek_cooldown_ms
		agent.idle_remark("pet")
		return
	_peek_pid = pid
	_peek_last_ms = now
	_peek_cooldown_ms = _peek_delay_ms()
	_next_peek = now + _peek_cooldown_ms
	view.show_bubble("我陪你一会儿，看看你在玩什么…" if cfg.companion_enabled
		else "让我看看你在忙什么…", 5.0)
	_play_tone("puzzle")

## 窥屏子进程轮询：读到结果文件就按「是否游戏画面 / 是否成功」决定走 peer_remark 还是普通待机；
## 超过 4 分钟没结果则杀掉进程并退化为待机搭话。
func _tick_peek(now: int) -> void:
	if FileAccess.file_exists(_peek_out):
		_peek_pid = -1
		var data := {}
		var f := FileAccess.open(_peek_out, FileAccess.READ)
		if f != null:
			var parsed = JSON.parse_string(f.get_as_text())
			if typeof(parsed) == TYPE_DICTIONARY:
				data = parsed
			f.close()
		DirAccess.remove_absolute(_peek_out)
		_peek_busy = false
		if data.is_empty():
			return
		if _last_activity != _peek_ctx_activity or view.is_chat_open() or agent == null or agent.busy:
			return
		if not bool(data.get("ok", true)) or bool(data.get("is_game", true)):
			agent.idle_remark("pet")
			return
		agent.peer_remark(data, "pet")
		return
	if now - _peek_started_ms > 240000:
		if _peek_pid > 0:
			OS.kill(_peek_pid)
		_peek_pid = -1
		_peek_busy = false
		if _last_activity == _peek_ctx_activity and not view.is_chat_open() and agent != null and not agent.busy:
			agent.idle_remark("pet")

## 取消正在进行的窥屏：杀掉子进程、删结果文件，并重排下一次窥屏时间。
func _cancel_peek() -> void:
	if not _peek_busy:
		return
	if _peek_pid > 0:
		OS.kill(_peek_pid)
	_peek_pid = -1
	_peek_busy = false
	if _peek_out != "" and FileAccess.file_exists(_peek_out):
		DirAccess.remove_absolute(_peek_out)
	_peek_cooldown_ms = _peek_delay_ms()
	_next_peek = Time.get_ticks_msec() + _peek_cooldown_ms

## 惰性探测窥屏环境（脚本 + Python 解释器），结果缓存；找不到时静默退化为普通搭话。
func _peek_available() -> bool:
	if _peek_probed:
		return _peek_ok
	_peek_probed = true
	var dirs := [_repo_root().path_join("peek"),
		OS.get_executable_path().get_base_dir().path_join("peek"),
		"D:/CompassistantGo/peek"]
	for d in dirs:
		var script: String = str(d).path_join("azure_peek.py")
		if not FileAccess.file_exists(script):
			continue
		var pys := [d.path_join(".venv/Scripts/pythonw.exe"), d.path_join(".venv/Scripts/python.exe"),
			"D:/CompassistantGo/peek/.venv/Scripts/pythonw.exe", "D:/CompassistantGo/peek/.venv/Scripts/python.exe",
			"E:/AI_Omni/Python/pythonw.exe", "E:/AI_Omni/Python/python.exe"]
		for py in pys:
			if FileAccess.file_exists(py):
				_peek_script = script
				_peek_exe = py
				_peek_ok = true
				return true
	print("[Pet] 未找到窥屏环境：自动窥屏退化为普通待机搭话")
	return false

## 取 VLM 服务地址：配置里手填的优先，否则在需要时拉起本地 VLM 并返回其 OpenAI 兼容地址。
## 无头 / 未开启自动启动 / 缺窥屏环境时返回空串。
func _ensure_vlm_url() -> String:
	if DisplayServer.get_name() == "headless":
		return ""
	if _vlm_url != "":
		return _vlm_url
	var manual := cfg.vlm_base_url.strip_edges()
	if manual != "":
		_vlm_url = manual
		return _vlm_url
	if not cfg.vlm_auto_start or not _peek_available():
		return ""
	var starter := ""
	for d in [_repo_root().path_join("peek"), OS.get_executable_path().get_base_dir().path_join("peek"), "D:/CompassistantGo/peek"]:
		var st: String = str(d).path_join("start_vlm_server.py")
		if FileAccess.file_exists(st):
			starter = st
			break
	if starter == "":
		return ""
	var args := PackedStringArray([starter, "--port", str(cfg.vlm_port)])
	if cfg.vlm_exe != "":
		args.append_array(["--exe", cfg.vlm_exe])
	if cfg.vlm_model != "":
		args.append_array(["--model", cfg.vlm_model])
	if cfg.vlm_mmproj != "":
		args.append_array(["--mmproj", cfg.vlm_mmproj])
	if OS.create_process(_peek_exe, args) <= 0:
		return ""
	_vlm_url = "http://127.0.0.1:%d/v1" % cfg.vlm_port
	return _vlm_url

# ================= 围棋独立窗口 =================

## 打开「深海科考」桌游：独立窗口（桌宠只有 240×280，装不下棋盘）。
## 首次创建后保留实例；关闭窗口只是隐藏，下次打开还能接着上一局。
func _open_boardgame() -> void:
	if _boardgame_window == null:
		var win := Window.new()
		win.title = "深海科考 · %s" % cfg.assistant_name
		# 桌宠窗口只有 240×280：子窗口若用 popup_centered() 会以桌宠为锚点居中，
		# 1500×920 会被推到屏幕外（左边/上边负坐标）。这里显式按屏幕可用区居中。
		var screen := DisplayServer.window_get_current_screen()
		if screen < 0:
			screen = DisplayServer.get_primary_screen()
		var scr := DisplayServer.screen_get_usable_rect(screen)
		var want := Vector2i(1500, 920)
		var size := Vector2i(
			mini(want.x, maxi(960, scr.size.x - 80)),
			mini(want.y, maxi(640, scr.size.y - 80)))
		win.size = size
		win.min_size = Vector2i(mini(1080, size.x), mini(700, size.y))
		win.position = scr.position + (scr.size - size) / 2
		win.transient = false
		win.exclusive = false
		win.always_on_top = true   # 桌宠窗口是置顶的；桌游必须压在它上面，否则会被小窗挡住一角
		add_child(win)
		view.visible = false       # 桌游玩的时候收起桌宠，避免小窗遮住棋盘
		_boardgame = BoardGameViewScript.new()
		_boardgame.cfg = cfg
		_boardgame.host_id = cfg.assistant_id
		_boardgame.host_name = cfg.assistant_name
		_boardgame.host_color = cfg.assistant_color
		win.add_child(_boardgame)
		var restore := func():
			win.hide()
			if view != null:
				view.visible = true
		_boardgame.closed.connect(restore)
		win.close_requested.connect(func(): _boardgame._close_view())
		_boardgame_window = win
	_boardgame_window.popup(Rect2i(_boardgame_window.position, _boardgame_window.size))
	_boardgame_window.grab_focus()
	if _boardgame.has_method("reopen"):
		_boardgame.reopen()
	if _boardgame.has_method("_on_viewport_resized"):
		_boardgame._on_viewport_resized()


## 打开围棋独立窗口：先收起面板、存位置、停语音，再另起本进程（--game --from-pet --assistant=…）。
## 子进程起来后用转场纸盖住桌面再最小化桌宠；只有这一局确实在跑才最小化。
func _launch_game() -> void:
	if _game_running:
		return
	_last_activity = Time.get_ticks_msec()
	_cancel_peek()
	_chat_busy = false
	_chat_awaiting = false
	view.set_chat_busy(false)
	view.close_chat()
	view.close_files()
	view.close_menu()
	view.save_position()
	var pet_pos := Vector2i(-1, -1)
	if DisplayServer.get_name() != "headless":
		pet_pos = DisplayServer.window_get_position()
	if tts != null:
		tts.stop()
	_game_running = true
	_game_pid = -1
	var exe := OS.get_executable_path()
	if exe.ends_with("_console.exe"):
		var alt := exe.substr(0, exe.length() - "_console.exe".length()) + ".exe"
		if FileAccess.file_exists(alt):
			exe = alt
	var args := PackedStringArray()
	if not OS.has_feature("template"):
		args.append("--path")
		args.append(ProjectSettings.globalize_path("res://"))
	args.append("--")
	args.append("--game")
	args.append("--from-pet")
	args.append("--assistant=%s" % cfg.assistant_id)
	if pet_pos.x >= 0 and pet_pos.y >= 0:
		args.append("--pet-x=%d" % pet_pos.x)
		args.append("--pet-y=%d" % pet_pos.y)
	if _services_started:
		OS.set_environment("AZURE_SERVICES_MANAGED", "1")
	var pid := OS.create_process(exe, args)
	if pid <= 0:
		_restore_after_game()
		view.show_bubble("围棋窗口没有打开，稍后再试。", 5.0)
		return
	_game_pid = pid
	# 先启动新进程，让它的启动与这张纸的淡入重叠；纸盖满后再最小化桌宠。
	if _transition != null and DisplayServer.get_name() != "headless":
		await _transition.cover()
		# 纸已经盖满：再给子进程一点时间创建自己的窗口，桌面不会先空出一块。
		await get_tree().create_timer(0.35).timeout
	# 启动失败 / 对弈窗口极快退出时，_restore_after_game 可能已经跑过：此时再最小化就会把
	# 刚恢复的桌宠藏起来。只在「这一局还在跑」时才最小化。
	if DisplayServer.get_name() != "headless" and _game_running and _game_pid == pid \
			and OS.is_process_running(pid):
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MINIMIZED)

## 对局窗口轮询：子进程退出后调用 `_restore_after_game()` 把桌宠恢复回来。
func _tick_game(now: int) -> void:
	if _game_pid <= 0 or OS.is_process_running(_game_pid):
		return
	_restore_after_game(now)

## 对弈窗口关闭后的恢复：把窗口改回透明置顶小窗、淡入桌宠、重置待机 / 窥屏计时，
## 再拉一次情绪与聊天历史，让棋局期间的变化同步到桌宠。
func _restore_after_game(now := 0) -> void:
	_game_running = false
	_game_pid = -1
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, true)
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_ALWAYS_ON_TOP, true)
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_TRANSPARENT, true)
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_RESIZE_DISABLED, true)
		get_viewport().transparent_bg = true
		DisplayServer.window_set_title("%s · 桌宠" % _who())
	view.restore_after_game()
	_last_activity = now if now > 0 else Time.get_ticks_msec()
	_unanswered_proactive = 0
	_next_idle = _last_activity + _first_idle_delay_ms()
	# 对弈窗口关掉：桌宠以「纸 → 小桌宠」淡入，不再瞬间弹回来。
	if _transition != null and DisplayServer.get_name() != "headless":
		await _transition.reveal()
	_next_peek = _last_activity + int(PEEK_FIRST_SEC * 1000.0)
	view.show_bubble("棋局先放着，我回来了。", 6.0)
	_play_tone("happy")
	if agent != null and _online:
		agent.fetch_mood(func(ok: bool, _c: int, d: Dictionary):
			if ok and not d.is_empty():
				_on_mood(d))
		_load_chats()

## 信号处理（PetView.size_selected）：把桌宠高度夹到 96~360 并写回配置。
func _on_size_selected(h: int) -> void:
	cfg.pet_height = clampi(h, 96, 360)
	cfg.save()

## v4.2.5 桌宠聊天语音开关：预制情绪音 ⇄ 整句合成。写回配置，并即时推给后端 agent。
func _on_prebuilt_tts_toggled(on: bool) -> void:
	cfg.pet_chat_tts_prebuilt = on
	cfg.save()
	if agent != null:
		agent.pet_chat_tts_prebuilt = on
	view.show_bubble("聊天语音：%s。" % ("只用预制情绪音" if on else "整句合成"), 4.0)
	_play_tone(_tone_for_mood())

## v6.0.0 陪伴模式：写回配置；开启后很快看一眼屏幕，之后按更短的间隔陪在旁边。
func _on_companion_toggled(on: bool) -> void:
	cfg.companion_enabled = bool(on)
	cfg.save()
	if on:
		_peek_cooldown_ms = _peek_delay_ms()
		_next_peek = Time.get_ticks_msec() + 2500
		if not cfg.vlm_enabled:
			view.show_bubble("我陪你一会儿；不过 VLM 没开，我暂时看不清屏幕。", 6.0)
		else:
			view.show_bubble("我陪你一会儿。", 5.0)
		_play_tone("happy")
	else:
		view.show_bubble("好，那我先安静待着。", 4.0)

## v4.2.9 桌宠聊天思考档（无 / 低 / 中 / 强）：写回配置并即时推给后端。
func _on_think_level_selected(level: int) -> void:
	cfg.pet_chat_think_level = clampi(level, 0, 3)
	cfg.save()
	if agent != null:
		agent.pet_chat_think_level = cfg.pet_chat_think_level
	var labels := ["无", "低", "中", "强"]
	view.show_bubble("聊天思考：%s。" % labels[cfg.pet_chat_think_level], 4.0)

## 信号处理（PetView.test_reset_requested）：清空后端聊天 / 记忆 / episode，并把情绪拉回基线。
## 后端正在回复时拒绝清理；成功后清空面板并刷新情绪。
func _on_test_reset_requested() -> void:
	"""v4.4.2 测试清理：清空聊天 / 记忆 / episode，情绪与慢变量回到基线。"""
	if agent == null:
		view.set_chat_status("后端还没连上，稍后再清理。")
		return
	view.set_chat_status("正在清理测试数据…")
	agent.reset_test_data(func(ok: bool, _code: int, d: Dictionary):
		if not ok:
			view.set_chat_status("清理失败：后端没有响应。")
			return
		if not bool(d.get("ok", false)):
			view.set_chat_status("%s 正在回复，等这轮结束再清理。" % _who())
			return
		_chat_busy = false
		_chat_awaiting = false
		view.set_chat_busy(false)
		view.clear_chat()
		var mood = d.get("mood", {})
		if typeof(mood) == TYPE_DICTIONARY and not mood.is_empty():
			_on_mood(mood)
		var n := int(d.get("removed", 0) or 0)
		view.set_chat_status("测试数据已清理 · 情绪回到平静")
		view.show_bubble("测试数据已清理（%d 条记忆），%s 回到平静。" % [n, _who()], 4.5)
		_play_tone(_tone_for_mood()))

## 信号处理（PetView.quit_requested）：退出前保存桌宠位置，然后结束进程。
func _on_quit() -> void:
	view.save_position()
	get_tree().quit()

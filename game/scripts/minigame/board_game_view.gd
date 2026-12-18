class_name BoardGameView
extends Control
## 桌游《深海科考》的前端视图（v5.2.0）。
##
## 结构：
##   Lobby（选助手 / 选阵营） → Game（棋盘 + 侧栏 + 群聊 + 行动条）
## 规则状态由 GameState（移植自 OceanLight-godot）负责；本文件只做渲染、输入与回合调度。
## 助手回合：先等 1.4~3.8 秒「思考」，再请该助手后端选候选行动；后端不可用时回退脚本推荐。

signal closed

const PAPER := Color(0.976, 0.965, 0.937)
const PAPER_DEEP := Color(0.945, 0.929, 0.894)
const LINE := Color(0.18, 0.20, 0.20, 0.16)
const BAND_COLORS := [
	Color(0.17, 0.25, 0.31),   # 超深渊
	Color(0.22, 0.33, 0.40),   # 深渊
	Color(0.29, 0.44, 0.50),   # 深海
	Color(0.44, 0.62, 0.66),   # 弱光
	Color(0.67, 0.80, 0.82),   # 透光
]
const SEA_COLOR := Color(0.87, 0.92, 0.92)
const ROCK_COLOR := Color(0.30, 0.30, 0.29)
const BAND_NAMES := ["超深渊", "深渊", "深海", "弱光", "透光"]
## 玩家消息队列上限：@ 消息永不因普通消息被挤掉。
const CHAT_QUEUE_MAX := 4

var cfg: AzureConfig
var host_id := "azure"
var host_name := "Azure"
var host_color := Color(0.33, 0.62, 0.82)

var game: GameState
var invited: Array = []
var seats: Dictionary = {}
var chat := BoardGameChat.new()
var player_faction := "sci"

var _rng := RandomNumberGenerator.new()
var _lobby: Control
var _game_ui: Control
var _board_grid: GridContainer
## 原项目页面组件（v5.4.0：完整移植 + 潜艇名/动画 + 自由组队 + 四阶段台词 + 群聊上下文
## + 回复轮换 + 朋友语气/互损）
var _game_shell: MarginContainer
var _game_root: VBoxContainer
var _area_top: AreaView
var _area_right: AreaView
var _area_bottom: AreaView
var _area_left: AreaView
var _area_views: Array = []
var _hud_top: InfoBar
var _hud_bottom: InfoBar
var _action_bar_ui: ActionBar
var _telemetry: TelemetryPanel
var _public_ledger: PublicLedger
var _log_window: LogWindow
var _card_detail: CardDetail
var _top_row: Control
var _bottom_row: Control
var _target_mode := ""
## 四边个人牌区：player_id -> {root, head, sub, cards, vertical}
var _area_panels: Dictionary = {}
var _chat_log: VBoxContainer
var _chat_scroll: ScrollContainer
var _chat_input: LineEdit
var _action_bar: HBoxContainer
var _task_label: Label
var _completion_label: Label
var _turn_label: Label
var _turn_bar: Label
var _log_label: Label
var _log_history: Array[String] = []
## 真实行动链（v6.0.1）：只记 apply 成功的行动，供提示词判断「她到底做过什么」。
var _action_history: Array[Dictionary] = []
var _modal_layer: Control
var _lobby_hint: Label
var _lobby_factions: Label
var _faction_sci: Button
var _faction_pirate: Button
var _team_row: HBoxContainer
var _team_factions: Dictionary = {}   # assistant_id -> "sci" / "pirate"（自由组队）
var _team_buttons: Dictionary = {}    # assistant_id -> {sci, pirate}
var _selected_cards: Dictionary = {}
var _legal_cells: Dictionary = {}
var _awaiting_player := false
var _busy := false
var _closed := false
var _result_shown := false
var _last_chat_ms := 0
var _proactive_at := 0
var _finish_sent := false
var _last_turn_pid := -1
var _local_cd: Dictionary = {}   # assistant_id -> 本地兜底台词的解禁时间（ms）
var _chat_queue: Array = []      # 玩家消息串行队列：一次只处理一条，避免多路回复交错
var _chat_busy := false

## 棋盘表现层（潜艇 + 玩家名 + 行动动画）
var _board_actors: BoardActors
var _board_panel: PanelContainer
var _action_flash: Label
var _dock_label: Label
var _flash_tween: Tween


func _ready() -> void:
	size = get_viewport_rect().size
	if not get_viewport().size_changed.is_connected(_on_viewport_resized):
		get_viewport().size_changed.connect(_on_viewport_resized)
	_rng.randomize()
	invited = [host_id]
	_last_chat_ms = Time.get_ticks_msec()
	_proactive_at = _last_chat_ms + 18000
	set_process(true)
	_build()


func _on_viewport_resized() -> void:
	size = get_viewport_rect().size


## 自由聊天室：安静一段时间后，随机一位助手主动开话题（思考/行动中不抢话）。
func _process(_delta: float) -> void:
	if game == null or _closed or _busy or _chat_busy or not _chat_queue.is_empty():
		return
	if game.finished or game.phase_over:
		return
	var now := Time.get_ticks_msec()
	if now < _proactive_at:
		return
	_proactive_at = now + int(_rng.randf_range(18000, 32000))
	if now - _last_chat_ms < 12000 or invited.is_empty():
		return
	_proactive_say("自由聊天：安静了一会儿，主动开个话题、吐槽局面，或问问别人")


func _proactive_say(trigger: String) -> void:
	if invited.is_empty() or _closed or _chat_busy or not _chat_queue.is_empty():
		return
	# 刚说过的那位先歇一轮，让群里换个人开口。
	var last := chat.last_speaker()
	var pool: Array = []
	for id in invited:
		if String(id) != last:
			pool.append(id)
	if pool.is_empty():
		pool = invited.duplicate()
	var aid := String(pool[_rng.randi_range(0, pool.size() - 1)])
	# 主动开话题也只认 LLM 自己的话；生成失败就不说，不用固定句补位。
	await _ask_say(aid, trigger)


# ==================== 通用小工具 ====================

func _label(text: String, size: int = 12, color: Color = GufengTheme.INK) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _ignore_mouse(node: Node) -> void:
	if node is Control:
		(node as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	for c in node.get_children():
		_ignore_mouse(c)


## 清空容器：必须**立刻** remove_child，否则 queue_free 的旧节点还会参与本帧布局，
## 连续刷新时会出现「旧棋盘 + 新棋盘」叠在一起的错位。
func _clear(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()


func _panel_sb(bg: Color, border: Color, radius: int = 12, pad: int = 10) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.set_content_margin_all(pad)
	return sb


func _panel(bg: Color, border: Color, radius: int = 12, pad: int = 10) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _panel_sb(bg, border, radius, pad))
	return p


func _button(text: String, primary := false, size: int = 12) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", size)
	if primary:
		GufengTheme.apply_seal_button(b, true)
	else:
		GufengTheme.apply_button(b)
	return b


func _cell_style(bg: Color, border: Color = LINE, width: int = 1, radius: int = 6) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(width)
	sb.set_corner_radius_all(radius)
	return sb


func _display_name(p: Dictionary) -> String:
	var pid := int(p.get("id", -1))
	if String(seats.get(pid, "")) == "player":
		return "你"
	var aid := String(seats.get(pid, ""))
	if aid == "":
		return String(p.get("name", "?"))
	return String(AssistantProfiles.profile(aid).get("name", aid))


func _player_color(pid: int) -> Color:
	var aid := String(seats.get(pid, ""))
	if aid == "" or aid == "player":
		return GufengTheme.INK
	return Color(AssistantProfiles.profile(aid).get("color", GufengTheme.INK))


func _is_human(p: Dictionary) -> bool:
	return String(seats.get(int(p.get("id", -1)), "")) == "player"


## 棋盘上的短标记：你 / 助手首字母（完整名字放侧栏）。
func _seat_mark(p: Dictionary) -> String:
	if _is_human(p):
		return "你"
	var name := _display_name(p)
	return name.substr(0, 1) if name != "" else "?"


## 原始 OceanLight 的个人牌区：横排（上/下）或竖排（左/右）围绕棋盘。
## 每条牌区同时显示该玩家的身份、氧/AP/载位、得分与个人牌区 7 格。
func _make_area_panel(pid: int, vertical: bool) -> Dictionary:
	var root := _panel(Color(1, 1, 1, 0.46), Color(GufengTheme.INK, 0.12), 12, 8)
	if vertical:
		root.custom_minimum_size = Vector2(170, 0)
		root.size_flags_horizontal = Control.SIZE_FILL
		root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	else:
		root.custom_minimum_size = Vector2(0, 0)
		root.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		root.size_flags_vertical = Control.SIZE_FILL
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 3)
	root.add_child(vb)
	var head := _label("", 12, GufengTheme.INK)
	head.clip_text = true
	vb.add_child(head)
	var sub := _label("", 9, GufengTheme.INK_SOFT)
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.clip_text = true
	vb.add_child(sub)
	var cards: Control
	if vertical:
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 3)
		v.size_flags_vertical = Control.SIZE_EXPAND_FILL
		cards = v
	else:
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 3)
		h.alignment = BoxContainer.ALIGNMENT_CENTER
		h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cards = h
	vb.add_child(cards)
	return {"root": root, "head": head, "sub": sub, "cards": cards, "vertical": vertical}


func _area_slot(text: String, vertical: bool, bg: Color, border: Color) -> PanelContainer:
	var slot := _panel(bg, border, 6, 2)
	slot.custom_minimum_size = Vector2(150, 26) if vertical else Vector2(60, 30)
	slot.mouse_filter = Control.MOUSE_FILTER_STOP
	var l := _label(text, 8, GufengTheme.INK)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.size_flags_vertical = Control.SIZE_EXPAND_FILL
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.add_child(l)
	return slot


# ==================== 大厅 ====================

func _build() -> void:
	var bg := ColorRect.new()
	bg.color = PAPER
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)
	_build_lobby()
	_build_game_ui()
	_game_ui.visible = false


func _build_lobby() -> void:
	_lobby = Control.new()
	_lobby.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_lobby)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_lobby.add_child(center)
	var card := _panel(Color(1, 1, 1, 0.97), Color(GufengTheme.INK, 0.18), 20, 26)
	card.custom_minimum_size = Vector2(980, 640)
	center.add_child(card)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 14)
	card.add_child(vb)

	var head := HBoxContainer.new()
	vb.add_child(head)
	var titles := VBoxContainer.new()
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(titles)
	titles.add_child(_label("深海科考", 30, GufengTheme.INK))
	titles.add_child(_label("和她们一起下潜，或者各怀心思。", 13, GufengTheme.INK_SOFT))
	var close := _button("关闭", false, 12)
	close.pressed.connect(_close_view)
	head.add_child(close)

	var rule := ColorRect.new()
	rule.color = Color(GufengTheme.INK, 0.12)
	rule.custom_minimum_size = Vector2(0, 1)
	vb.add_child(rule)

	var sec1 := _label("① 邀请几位助手（至少 1 位，最多 3 位）", 13, GufengTheme.INK)
	vb.add_child(sec1)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	vb.add_child(row)
	for prof in AssistantProfiles.all():
		row.add_child(_assistant_card(prof))
	for id in _selected_cards:
		var b: Button = _selected_cards[id]
		b.modulate = Color(1, 1, 1, 1)
	_update_lobby_hint()

	var sec2 := _label("② 自由组队（每边至少 1 人，可 1v3 / 2v2 / 3v1）", 13, GufengTheme.INK)
	vb.add_child(sec2)
	_team_row = HBoxContainer.new()
	_team_row.add_theme_constant_override("separation", 8)
	vb.add_child(_team_row)
	var fdesc := _label("科考：分析样本，慢而稳；海盗：出售样本，快而波动。点名字旁的按钮即可换边。", 11, GufengTheme.INK_SOFT)
	vb.add_child(fdesc)

	_lobby_factions = _label("", 11, GufengTheme.INK_SOFT)
	_lobby_factions.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(_lobby_factions)

	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 12)
	vb.add_child(bottom)
	_lobby_hint = _label("已邀请：%s" % host_name, 12, GufengTheme.INK_SOFT)
	_lobby_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(_lobby_hint)
	var start := _button("开始下潜", true, 14)
	start.custom_minimum_size = Vector2(180, 44)
	start.pressed.connect(_start_game)
	bottom.add_child(start)
	_reset_team_defaults()
	_refresh_team_ui()
	_update_lobby_hint()


func _assistant_card(prof: Dictionary) -> Control:
	var aid := String(prof.get("id", ""))
	var card := Button.new()
	card.toggle_mode = true
	card.button_pressed = aid == host_id
	card.custom_minimum_size = Vector2(286, 160)
	card.add_theme_font_size_override("font_size", 1)   # 文字全用子节点
	var col: Color = prof.get("color", GufengTheme.INK)
	card.add_theme_stylebox_override("normal", _cell_style(Color(1, 1, 1, 0.86), Color(col, 0.30), 1, 12))
	card.add_theme_stylebox_override("hover", _cell_style(Color(1, 1, 1, 0.96), Color(col, 0.58), 1, 12))
	card.add_theme_stylebox_override("pressed", _cell_style(Color(col, 0.12), Color(col, 0.88), 2, 12))
	card.add_theme_stylebox_override("focus", _cell_style(Color(0, 0, 0, 0), Color(col, 0.45), 1, 12))
	_selected_cards[aid] = card
	card.toggled.connect(func(on: bool): _toggle_invite(aid, on))

	var vb := VBoxContainer.new()
	vb.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vb.offset_left = 14
	vb.offset_top = 12
	vb.offset_right = -14
	vb.offset_bottom = -12
	vb.add_theme_constant_override("separation", 6)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(vb)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(head)
	var avatar := TextureRect.new()
	avatar.custom_minimum_size = Vector2(48, 48)
	avatar.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	avatar.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	avatar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tex_path := String(prof.get("pet_texture", ""))
	if tex_path != "" and ResourceLoader.exists(tex_path):
		avatar.texture = load(tex_path)
	head.add_child(avatar)
	var names := VBoxContainer.new()
	names.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(names)
	var nm := _label(String(prof.get("name", aid)), 16, col.darkened(0.28))
	names.add_child(nm)
	names.add_child(_label(String(prof.get("tagline", "")), 10, GufengTheme.INK_SOFT))
	var tag := _label("受邀" if aid == host_id else "", 10, col.darkened(0.28))
	head.add_child(tag)
	card.set_meta("tag", tag)

	var style := _label(String(prof.get("style", "")), 11, GufengTheme.INK)
	style.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	style.custom_minimum_size = Vector2(0, 40)
	style.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(style)
	var habit := String((prof.get("proactive", {}) as Dictionary).get("habit", ""))
	var habit_text: String = {"share": "爱分享小发现", "company": "安静陪着", "care": "会关心人"}.get(habit, "")
	vb.add_child(_label(habit_text, 10, GufengTheme.INK_SOFT))
	_ignore_mouse(vb)
	return card


func _reset_team_defaults() -> void:
	_team_factions.clear()
	var total := invited.size() + 1
	if total < 2:
		return
	var seating: Array = (Rules.SEATING.get(total, ["sci", "pirate"]) as Array).duplicate()
	if player_faction == "pirate":
		var idx := seating.find("pirate")
		if idx > 0:
			seating = seating.slice(idx) + seating.slice(0, idx)
	for i in range(invited.size()):
		if i + 1 < seating.size():
			_team_factions[String(invited[i])] = String(seating[i + 1])


func _team_counts() -> Vector2i:
	var sci := 0
	var pirate := 0
	if player_faction == "sci":
		sci += 1
	else:
		pirate += 1
	for aid in invited:
		if String(_team_factions.get(String(aid), "sci")) == "sci":
			sci += 1
		else:
			pirate += 1
	return Vector2i(sci, pirate)


func _valid_teams() -> bool:
	var c := _team_counts()
	return c.x > 0 and c.y > 0


func _team_button(text: String, on: bool, col: Color) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(46, 22)
	b.add_theme_font_size_override("font_size", 9)
	var bg := Color(col, 0.16) if on else Color(1, 1, 1, 0.45)
	var border := Color(col, 0.85) if on else Color(GufengTheme.INK, 0.14)
	b.add_theme_stylebox_override("normal", _cell_style(bg, border, 1 if not on else 2, 6))
	b.add_theme_stylebox_override("hover", _cell_style(Color(col, 0.24), Color(col, 0.85), 1, 6))
	b.add_theme_stylebox_override("pressed", _cell_style(Color(col, 0.30), Color(col, 0.95), 2, 6))
	b.add_theme_color_override("font_color", col.darkened(0.25) if on else GufengTheme.INK_SOFT)
	b.add_theme_color_override("font_hover_color", col.darkened(0.35))
	b.add_theme_color_override("font_pressed_color", col.darkened(0.35))
	return b


func _team_chip(nm: String, col: Color, active: bool, faction: String, aid: String,
		not_invited: bool = false) -> Control:
	var chip := _panel(Color(1, 1, 1, 0.72) if active else Color(0.94, 0.93, 0.90, 0.55),
		Color(col, 0.35 if active else 0.12), 10, 6)
	chip.custom_minimum_size = Vector2(218, 40)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 4)
	chip.add_child(h)
	var l := _label(nm, 11, col.darkened(0.2) if active else GufengTheme.INK_SOFT)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.clip_text = true
	l.tooltip_text = nm
	h.add_child(l)
	if not_invited:
		h.add_child(_label("未邀请", 9, GufengTheme.INK_SOFT))
		return chip
	var b1 := _team_button("科考", faction == "sci", UITheme.SCI)
	var b2 := _team_button("海盗", faction == "pirate", UITheme.PIRATE)
	if aid == "player":
		_faction_sci = b1
		_faction_pirate = b2
		b1.pressed.connect(func(): _select_faction("sci"))
		b2.pressed.connect(func(): _select_faction("pirate"))
	else:
		_team_buttons[aid] = {"sci": b1, "pirate": b2}
		b1.pressed.connect(func(): _select_team_faction(aid, "sci"))
		b2.pressed.connect(func(): _select_team_faction(aid, "pirate"))
	h.add_child(b1)
	h.add_child(b2)
	return chip


## 重建「你 + 三位助手」的自由组队行；未邀请的助手显示为灰条。
func _refresh_team_ui() -> void:
	if _team_row == null:
		return
	_clear(_team_row)
	_team_buttons.clear()
	_team_row.add_child(_team_chip("你", GufengTheme.INK, true, player_faction, "player"))
	for prof in AssistantProfiles.all():
		var aid := String(prof.get("id", ""))
		var invited_now := invited.has(aid)
		var col: Color = prof.get("color", GufengTheme.INK)
		_team_row.add_child(_team_chip(String(prof.get("name", aid)), col, invited_now,
			String(_team_factions.get(aid, "sci")), aid, not invited_now))


func _select_team_faction(aid: String, f: String) -> void:
	var old := String(_team_factions.get(aid, "sci"))
	if old == f:
		return
	_team_factions[aid] = f
	if not _valid_teams():
		_team_factions[aid] = old
		if _lobby_factions != null:
			_lobby_factions.text = "每边至少 1 人：这次换边会让另一边没人，已撤销。"
		return
	_refresh_team_ui()
	_update_lobby_hint()


func _toggle_invite(aid: String, on: bool) -> void:
	if on and not invited.has(aid):
		if invited.size() >= 3:
			var card: Button = _selected_cards.get(aid, null)
			if card != null:
				card.set_pressed_no_signal(false)
			return
		invited.append(aid)
	elif not on and invited.has(aid):
		if invited.size() <= 1:
			var card2: Button = _selected_cards.get(aid, null)
			if card2 != null:
				card2.set_pressed_no_signal(true)
			return
		invited.erase(aid)
	for id in _selected_cards:
		var b: Button = _selected_cards[id]
		b.modulate = Color(1, 1, 1, 1)
		var tag: Label = b.get_meta("tag", null)
		if tag != null:
			tag.text = "受邀" if invited.has(id) else ""
	var keep := _team_factions.duplicate()
	_reset_team_defaults()
	# 已邀请且手动换过边的助手保留选择；新加入的按默认分座。
	for id in invited:
		if keep.has(id):
			_team_factions[id] = String(keep[id])
	_refresh_team_ui()
	_update_lobby_hint()


func _update_lobby_hint() -> void:
	if _lobby_hint == null:
		return
	var names: Array = []
	for id in invited:
		names.append(String(AssistantProfiles.profile(String(id)).get("name", id)))
	_lobby_hint.text = "已邀请：%s（共 %d 人局）" % ["、".join(names), invited.size() + 1]
	if _lobby_factions != null:
		_lobby_factions.text = _faction_preview_text()


## 大厅里的阵营预览：直接读「自由组队」里每人的当前选择。
func _faction_preview_text() -> String:
	var total := invited.size() + 1
	if total < 2:
		return ""
	var sci: Array = []
	var pirate: Array = []
	if player_faction == "sci":
		sci.append("你")
	else:
		pirate.append("你")
	for aid in invited:
		var nm := String(AssistantProfiles.profile(String(aid)).get("name", "?"))
		if String(_team_factions.get(String(aid), "sci")) == "sci":
			sci.append(nm)
		else:
			pirate.append(nm)
	var c := _team_counts()
	var warn := "" if _valid_teams() else "　⚠ 每边至少 1 人"
	return "当前分队：科考队 %s ｜ 海盗团 %s（%d v %d）%s" % [
		"、".join(sci), "、".join(pirate), c.x, c.y, warn]


func _players_payload() -> Array:
	var out: Array = []
	if game == null:
		return out
	for p in game.players:
		out.append({
			"name": _display_name(p),
			"faction": String(p.get("faction", "")),
			"role": String(p.get("role", "")),
			"score": int(p.get("score", 0)),
		})
	return out


func _player_for_assistant(aid: String) -> Dictionary:
	if game == null:
		return {}
	for p in game.players:
		if String(seats.get(int(p.get("id", -1)), "")) == aid:
			return p
	return {}


func _select_faction(f: String) -> void:
	if f == player_faction:
		return
	var old := player_faction
	player_faction = f
	# 换边若把一边清空，自动把一位同边助手挪到另一边；仍不合法则撤销。
	if not _valid_teams():
		for aid in invited:
			if String(_team_factions.get(String(aid), "sci")) == f:
				_team_factions[aid] = "pirate" if f == "sci" else "sci"
				break
	if not _valid_teams():
		player_faction = old
		if _lobby_factions != null:
			_lobby_factions.text = "每边至少 1 人：这次换边会让另一边没人，已撤销。"
		return
	_refresh_team_ui()
	_update_lobby_hint()


## 截图 / 自测入口：跳过大厅直接开一局（ids 为受邀助手 id）。
func debug_start(ids: Array, faction: String = "sci") -> void:
	invited = ids.duplicate()
	player_faction = faction
	_reset_team_defaults()
	_refresh_team_ui()
	_start_game()


# ==================== 游戏界面 ====================

func _build_game_ui() -> void:
	_game_ui = Control.new()
	_game_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_game_ui)

	var bg := ColorRect.new()
	bg.color = PAPER
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_game_ui.add_child(bg)

	# 原项目 game_shell：14 / 10 / 14 / 10 边距，VBox 间距 5。
	_game_shell = MarginContainer.new()
	_game_shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_game_shell.add_theme_constant_override("margin_left", 14)
	_game_shell.add_theme_constant_override("margin_right", 14)
	_game_shell.add_theme_constant_override("margin_top", 8)
	_game_shell.add_theme_constant_override("margin_bottom", 8)
	_game_ui.add_child(_game_shell)

	_game_root = VBoxContainer.new()
	_game_root.add_theme_constant_override("separation", 4)
	_game_shell.add_child(_game_root)

	# 上牌区（玩家 0）
	_top_row = Control.new()
	_top_row.custom_minimum_size = Vector2(0, AreaView.ROW_H)
	_top_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_game_root.add_child(_top_row)
	_area_top = AreaView.new()
	_top_row.add_child(_area_top)

	# 任务条
	_hud_top = InfoBar.new()
	_hud_top.mode = "task"
	_game_root.add_child(_hud_top)

	# 中部：左牌区（玩家 3）｜棋盘｜右牌区（玩家 1）｜遥测 + 聊天
	var mid := HBoxContainer.new()
	mid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid.add_theme_constant_override("separation", 4)
	_game_root.add_child(mid)

	_area_left = AreaView.new()
	_area_left.vertical = true
	mid.add_child(_area_left)
	mid.add_child(_hgap(8))

	var board_col := VBoxContainer.new()
	board_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	board_col.add_theme_constant_override("separation", 3)
	mid.add_child(board_col)
	board_col.add_child(_build_board_header())
	_board_panel = _panel(Color(1, 1, 1, 0.50), Color(GufengTheme.INK, 0.12), 14, 8)
	_board_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_board_grid = GridContainer.new()
	_board_grid.columns = 6
	_board_grid.add_theme_constant_override("h_separation", 5)
	_board_grid.add_theme_constant_override("v_separation", 5)
	_board_panel.add_child(_board_grid)
	_board_actors = BoardActors.new()
	_board_actors.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_board_actors.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_board_panel.add_child(_board_actors)
	board_col.add_child(_board_panel)
	mid.add_child(_hgap(8))

	_area_right = AreaView.new()
	_area_right.vertical = true
	mid.add_child(_area_right)

	var right_col := VBoxContainer.new()
	right_col.custom_minimum_size = Vector2(300, 0)
	right_col.size_flags_horizontal = Control.SIZE_FILL
	right_col.add_theme_constant_override("separation", 6)
	mid.add_child(right_col)
	_telemetry = TelemetryPanel.new()
	_telemetry.custom_minimum_size = Vector2(300, 0)
	_telemetry.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_col.add_child(_telemetry)
	var chat_panel := _build_chat_panel()
	chat_panel.custom_minimum_size = Vector2(340, 0)
	chat_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid.add_child(chat_panel)

	# 当前行动条
	_hud_bottom = InfoBar.new()
	_hud_bottom.mode = "turn"
	_game_root.add_child(_hud_bottom)

	# 下牌区（玩家 2）+ 公开读数
	_bottom_row = Control.new()
	_bottom_row.custom_minimum_size = Vector2(0, maxf(AreaView.ROW_H, PublicLedger.PANEL_H))
	_bottom_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bottom_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_game_root.add_child(_bottom_row)
	_area_bottom = AreaView.new()
	_bottom_row.add_child(_area_bottom)
	_public_ledger = PublicLedger.new()
	_public_ledger.anchor_left = 1.0
	_public_ledger.anchor_right = 1.0
	_public_ledger.anchor_top = 0.0
	_public_ledger.anchor_bottom = 0.0
	_public_ledger.offset_left = -PublicLedger.PANEL_W
	_public_ledger.offset_right = 0.0
	_public_ledger.offset_top = 0.0
	_public_ledger.offset_bottom = PublicLedger.PANEL_H
	_bottom_row.add_child(_public_ledger)

	# 底部指挥台
	_action_bar_ui = ActionBar.new()
	_game_root.add_child(_action_bar_ui)

	_area_views = [_area_top, _area_right, _area_bottom, _area_left]

	_card_detail = CardDetail.new()
	add_child(_card_detail)
	_log_window = LogWindow.new()
	add_child(_log_window)

	_action_bar_ui.action_requested.connect(_on_hud_action)
	_action_bar_ui.card_inspect_requested.connect(func(kind, card): _card_detail.show_card(kind, card))
	_hud_top.task_requested.connect(func():
		if game != null:
			_card_detail.show_card("task", game.task_info()))
	for a in _area_views:
		a.card_inspected.connect(func(kind, card): _card_detail.show_card(kind, card))
	_public_ledger.card_inspected.connect(func(kind, card): _card_detail.show_card(kind, card))
	_game_root.resized.connect(func(): call_deferred("_align_area_rows"))

	_modal_layer = Control.new()
	_modal_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_modal_layer.visible = false
	_modal_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	_game_ui.add_child(_modal_layer)


func _hgap(w: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(w, 0)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


## 棋盘抬头：图纸名、当前行动浮字、泊靠名单、尺寸图例。
func _build_board_header() -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	h.add_child(UITheme.kicker("DIVE CHART / 测深图", UITheme.CYAN, 9))
	var exp := Control.new()
	exp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	exp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(exp)
	_action_flash = _label("", 9, GufengTheme.INK_SOFT)
	_action_flash.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_action_flash.clip_text = true
	_action_flash.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(_action_flash)
	_dock_label = _label("", 8, GufengTheme.INK_SOFT)
	h.add_child(_dock_label)
	h.add_child(UITheme.kicker("10×6 · 深 → 浅", UITheme.FAINT, 8))
	return h


func _flash_action(text: String, col: Color) -> void:
	if _action_flash == null or text.strip_edges() == "":
		return
	_action_flash.text = text
	_action_flash.add_theme_color_override("font_color", col)
	_action_flash.modulate.a = 0.0
	if _flash_tween != null and _flash_tween.is_valid():
		_flash_tween.kill()
	_flash_tween = create_tween()
	_flash_tween.tween_property(_action_flash, "modulate:a", 1.0, 0.12)
	_flash_tween.tween_interval(1.5)
	_flash_tween.tween_property(_action_flash, "modulate:a", 0.35, 0.6)


func _refresh_dock_label() -> void:
	if _dock_label == null or game == null:
		return
	var names: Array = []
	for p in game.players:
		var cell: Vector2i = p.get("pos", Vector2i.ZERO)
		if MapModel.is_dock(cell):
			names.append(_display_name(p))
	_dock_label.text = "" if names.is_empty() else "泊靠 · " + "、".join(names)


## 队伍频道：原项目遥测台下方新增的聊天区。
func _build_chat_panel() -> PanelContainer:
	var chat_panel := _panel(Color(1, 1, 1, 0.62), Color(GufengTheme.INK, 0.12), 14, 10)
	chat_panel.custom_minimum_size = Vector2(340, 0)
	chat_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var cv := VBoxContainer.new()
	cv.add_theme_constant_override("separation", 6)
	chat_panel.add_child(cv)
	cv.add_child(_label("队伍频道", 14, GufengTheme.INK))
	cv.add_child(_label("自由聊天室 · @ 指定助手必答", 9, GufengTheme.INK_SOFT))
	_chat_scroll = ScrollContainer.new()
	_chat_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_chat_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	cv.add_child(_chat_scroll)
	_chat_log = VBoxContainer.new()
	_chat_log.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_log.add_theme_constant_override("separation", 5)
	_chat_scroll.add_child(_chat_log)
	var input_row := HBoxContainer.new()
	input_row.add_theme_constant_override("separation", 6)
	cv.add_child(input_row)
	_chat_input = LineEdit.new()
	_chat_input.placeholder_text = "说点什么，或 @某位助手…"
	_chat_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_input.text_submitted.connect(func(_t): _send_chat())
	input_row.add_child(_chat_input)
	var send := _button("发送", true, 12)
	send.pressed.connect(_send_chat)
	input_row.add_child(send)
	var mentions := HBoxContainer.new()
	mentions.add_theme_constant_override("separation", 4)
	cv.add_child(mentions)
	for prof in AssistantProfiles.all():
		var aid := String(prof.get("id", ""))
		var b := _button("@" + String(prof.get("name", aid)), false, 10)
		b.pressed.connect(func(): _mention(aid))
		mentions.add_child(b)
	return chat_panel


func _start_game() -> void:
	if invited.is_empty():
		return
	var factions: Array = [player_faction]
	for aid in invited:
		factions.append(String(_team_factions.get(String(aid), "sci")))
	var sci_n := 0
	for f in factions:
		if String(f) == "sci":
			sci_n += 1
	if sci_n == 0 or sci_n == factions.size():
		if _lobby_hint != null:
			_lobby_hint.text = "每边至少 1 人：现在是 %d v %d，先给至少一位换边。" % [
				sci_n, factions.size() - sci_n]
		return
	game = GameState.new(invited.size() + 1, 1, 5, 0, player_faction, factions)
	seats = {0: "player"}
	for i in invited.size():
		seats[i + 1] = String(invited[i])
	# 原项目 UI 直接读 player["name"]；换成玩家 / 助手名，别显示「科考队1」。
	for p in game.players:
		p["name"] = _display_name(p)
	_lobby.visible = false
	# 先不显示游戏页：等容器完成一次布局再显示，避免任务标题在第一帧被画到左上角。
	_game_ui.visible = false
	_setup_board_components()
	_result_shown = false
	_finish_sent = false
	_last_turn_pid = -1
	_local_cd.clear()
	_action_history.clear()
	chat = BoardGameChat.new()
	_chat_queue.clear()
	_chat_busy = false
	_last_chat_ms = Time.get_ticks_msec()
	_proactive_at = _last_chat_ms + int(_rng.randf_range(18000, 32000))
	chat.add("system", "", "系统", "你们潜入了同一片海。")
	for prof in AssistantProfiles.all():
		var aid := String(prof.get("id", ""))
		if not invited.has(aid):
			continue
		var line: String = {
			"azure": "那我坐这边。你先手，我跟着。",
			"bordeaux": "人齐了，开局吧——我可不会让着你。",
			"snowink": "我坐这儿。慢慢来。",
		}.get(aid, "我准备好了。")
		chat.add("assistant", aid, String(prof.get("name", aid)), line)
	_refresh_chat()
	_refresh_all()
	_reveal_game()


func _reveal_game() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if _closed:
		return
	_game_ui.visible = true
	_refresh_all()
	_align_area_rows()
	call_deferred("_begin_turn")


## 把一局状态接到原项目组件上（每局开始时调用一次）。
func _setup_board_components() -> void:
	if game == null:
		return
	_hud_top.setup(game)
	_hud_bottom.setup(game)
	_action_bar_ui.setup(game)
	_telemetry.setup(game)
	_public_ledger.set_data(game)
	_log_window.setup(game)
	_area_top.set_data(game, game.player(0))
	_area_right.set_data(game, game.player(1))
	_area_bottom.set_data(game, game.player(2))
	_area_left.set_data(game, game.player(3))
	for a in _area_views:
		a.visible = not a.owner_player.is_empty()
	_top_row.visible = _area_top.visible
	var names := {}
	var colors := {}
	for p in game.players:
		var pid := int(p["id"])
		names[pid] = _display_name(p)
		colors[pid] = _player_color(pid)
	if _board_actors != null:
		_board_actors.setup(game, names, colors)
	call_deferred("_align_area_rows")
	_align_later()


## 首帧布局还没算完时多对齐两次，避免上下牌区停在最左边（v5.3.5 截图里的错位）。
func _align_later() -> void:
	await get_tree().process_frame
	_align_area_rows()
	await get_tree().process_frame
	_align_area_rows()


## 上下牌区按棋盘中线水平对齐（原项目 _align_area_rows 的纸感版）。
func _align_area_rows() -> void:
	if _game_root == null or _board_panel == null:
		return
	if not is_instance_valid(_game_root) or not is_instance_valid(_board_panel):
		return
	var row_w := _game_root.size.x
	if row_w <= 1.0:
		return
	var b := _board_panel.get_global_rect()
	if b.size.x <= 1.0:
		return
	var center_x := b.position.x + b.size.x * 0.5 - _game_root.get_global_rect().position.x
	for a in [_area_top, _area_bottom]:
		if not a.visible:
			continue
		var s: Vector2 = a.custom_minimum_size
		var x := clampf(center_x - s.x * 0.5, 0.0, maxf(0.0, row_w - s.x))
		a.size = s
		a.position = Vector2(x, 0.0)


func _begin_turn() -> void:
	if _closed or game == null:
		return
	if game.finished:
		_show_result()
		return
	if game.phase_over:
		_show_phase_end()
		return
	var p := game.current_actor()
	if p.is_empty():
		return
	if int(p.get("id", -1)) != _last_turn_pid:
		_last_turn_pid = int(p.get("id", -1))
		_flash_action("轮到 %s" % _display_name(p), _player_color(_last_turn_pid))
	if _is_human(p):
		_awaiting_player = true
		_refresh_all()
		if not game.question_pending.is_empty():
			_show_question()
	else:
		_awaiting_player = false
		_refresh_all()
		call_deferred("_run_ai_turn")


## 同名行动者连续行动 / 连续免费动作的上限：超过就强制结束回合。
## 免费动作（海表↔棋盘的上浮下潜）不耗 AP，模型若反复选它，回合会永远不结束——
## 实测 Bordeaux 在后端连续返回几次免费移动后卡住，就是这条路径。
static func needs_force_end_turn(same_count: int, free_streak: int) -> bool:
	return same_count >= 8 or free_streak >= 3


func _run_ai_turn() -> void:
	var same_actor := -1
	var same_count := 0
	var free_streak := 0
	var spoke_before := false
	while not _closed and game != null and not game.finished and not game.phase_over:
		var p := game.current_actor()
		if p.is_empty() or _is_human(p):
			_begin_turn()
			return
		var pid := int(p.get("id", -1))
		if pid == same_actor:
			same_count += 1
		else:
			same_actor = pid
			same_count = 1
			free_streak = 0
		var aid := String(seats.get(pid, ""))
		var name := _display_name(p)
		_busy = true
		_refresh_all()
		await get_tree().create_timer(_delay_for(aid)).timeout
		if _closed or game == null or game.finished or game.phase_over:
			_busy = false
			_begin_turn()
			return
		if not spoke_before:
			spoke_before = true
			# 不再每回合固定报「轮到我」；只有场面安静很久时才轻声补一句。
			if Time.get_ticks_msec() - _last_chat_ms > 15000 and _rng.randf() < 0.4:
				_speak_local("before", p)
		var cands := BoardGameBrain.candidates(game)
		if cands.is_empty():
			if not game.question_pending.is_empty():
				game.answer_question(true)
			if game.act_end_turn():
				_record_action(aid, name, {"kind": "end_turn", "label": "结束回合"})
			else:
				await get_tree().create_timer(0.2).timeout
			continue
		var actions: Array = []
		for c in cands:
			actions.append({"kind": String(c.get("kind", "")),
				"label": String(c.get("label", "")),
				"score": float(c.get("score", 0.0))})
		var payload := {
			"state": BoardGameBrain.state_summary(game),
			"candidates": BoardGameBrain.candidates_text(game),
			"actions": actions,
			"count": cands.size(),
			"recent": chat.recent(8),
			"own_lines": chat.recent_by(aid, 3),
			"own_actions": _own_action_text(aid, 6),
			"action_chain": _action_chain_text(6),
			"last_self": _last_line_by(aid),
			"turn_now": _turn_now_text(),
			"assistant_name": name,
			"faction": String(p.get("faction", "")),
			"faction_name": String(Rules.FACTION_NAME.get(String(p.get("faction", "")), "")),
			"role": String(p.get("role", "")),
			"players": _players_payload(),
		}
		var res := await _post_json(_base_url_for(aid), "/api/boardgame/decide", payload)
		var idx := int(res.get("choice", 0))
		if idx < 0 or idx >= cands.size():
			idx = 0
		var line := String(res.get("line", ""))
		# 行动还没发生：这句若声称「我刚…」，一定是幻觉，直接让本地短句补位。
		if _claims_past_action(line):
			line = ""
		var mood_delay := clampf(float(res.get("delay", 0.0)), 0.0, 2.2)
		var ap_before := int(p.get("ap", 0))
		var steps_before := int(p.get("steps_left", 0))
		var act: Dictionary = cands[idx]
		var acted := act
		var ok := BoardGameBrain.apply(game, act)
		if not ok:
			acted = cands[0]
			BoardGameBrain.apply(game, acted)
		print("[BoardGame] %s 选择 %s" % [name, String(acted.get("label", acted.get("kind", "")))])
		_record_action(aid, name, acted)
		var said := false
		# LLM 给了台词就用她的原话，不再按概率丢掉，减少本地固定句的出现。
		if not _chat_busy and line != "":
			said = chat.add("assistant", aid, name, line)
			if said:
				chat.mark_spoke(aid)
				_refresh_chat()
		if not said:
			said = _speak_local("during", p, String(acted.get("kind", "")))
		_actor_feedback(String(acted.get("kind", "")), p, acted)
		for e in game.drain_events():
			var ev: Dictionary = e
			var t := String(ev.get("text", ""))
			if t != "":
				_log(t)
			_effect_from_event(ev)
		if not said:
			_speak_local("after", p, String(acted.get("kind", "")))
		var now := game.current_actor()
		var same_now := not now.is_empty() and int(now.get("id", -1)) == pid
		if same_now:
			var ap_after := int(now.get("ap", 0))
			var steps_after := int(now.get("steps_left", 0))
			if ap_after >= ap_before and steps_after >= steps_before:
				free_streak += 1
			else:
				free_streak = 0
			if needs_force_end_turn(same_count, free_streak):
				print("[BoardGame] %s 连续行动 %d 次（免费 %d 次），强制结束回合" % [
					name, same_count, free_streak])
				if not game.question_pending.is_empty():
					game.answer_question(true)
				game.act_end_turn()
				_record_action(aid, name, {"kind": "end_turn", "label": "结束回合"})
				same_actor = -1
				same_count = 0
				free_streak = 0
				_busy = false
				_refresh_all()
				continue
		else:
			same_count = 0
			free_streak = 0
		_busy = false
		_refresh_all()
		if game.finished or game.phase_over:
			_begin_turn()
			return
		now = game.current_actor()
		if now.is_empty() or _is_human(now):
			_begin_turn()
			return
		if int(now.get("id", -1)) != pid:
			continue
		if not game.can_act():
			game.act_end_turn()
			_record_action(aid, name, {"kind": "end_turn", "label": "结束回合"})
		await get_tree().create_timer(0.35 + mood_delay * 0.18).timeout
	_busy = false


func _delay_for(aid: String) -> float:
	match aid:
		"bordeaux":
			return _rng.randf_range(1.35, 2.55)
		"snowink":
			return _rng.randf_range(2.10, 3.80)
		_:
			return _rng.randf_range(1.70, 3.10)


func _base_url_for(aid: String) -> String:
	var base := cfg.effective_backend_url() if aid == String(cfg.assistant_id) else cfg.backend_url
	var m := RegEx.new()
	m.compile("^(https?://[^/:]+)")
	var host := "http://127.0.0.1"
	var found := m.search(base)
	if found:
		host = found.get_string(0)
	var prof := AssistantProfiles.profile(aid)
	var port := int(prof.get("backend_port", 8000))
	return "%s:%d" % [host, port]


func _post_json(base_url: String, path: String, payload: Dictionary,
		timeout_sec: float = 16.0) -> Dictionary:
	var http := HTTPRequest.new()
	http.timeout = timeout_sec
	add_child(http)
	var err := http.request(base_url + path, ["Content-Type: application/json"],
		HTTPClient.METHOD_POST, JSON.stringify(payload))
	if err != OK:
		http.queue_free()
		return {}
	var res = await http.request_completed
	http.queue_free()
	if int(res[1]) != 200:
		return {}
	var data = JSON.parse_string(str((res[3] as PackedByteArray).get_string_from_utf8()))
	return data if typeof(data) == TYPE_DICTIONARY else {}


# ==================== 渲染 ====================

func _refresh_all() -> void:
	if game == null:
		return
	_refresh_board()
	if _hud_top != null:
		_hud_top.refresh()
	if _hud_bottom != null:
		_hud_bottom.refresh()
	if _action_bar_ui != null:
		_action_bar_ui.refresh()
	if _telemetry != null:
		_telemetry.refresh()
	if _public_ledger != null:
		_public_ledger.refresh()
	for a in _area_views:
		if a != null:
			a.refresh()
	if _board_actors != null:
		_board_actors.sync()
	_refresh_dock_label()
	_align_area_rows()
	if _log_window != null:
		_log_window.refresh_debug()


func _refresh_top() -> void:
	var p := game.current_actor()
	var task := game.task_text(String(p.get("faction", "sci"))) if not p.is_empty() else ""
	_task_label.text = "第%d阶段 · 第%d回合 ｜ %s" % [game.phase, game.round_num, task]
	_task_label.clip_text = true
	_task_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if _completion_label != null:
		_completion_label.text = "科考 %.0f%% ｜ 海盗 %.0f%%" % [
			game.completion_rate("sci") * 100.0, game.completion_rate("pirate") * 100.0]
	_refresh_turn_bar()


## 当前行动条：对应原始 InfoBar 的 turn 模式（行动者 / 位置 / AP / 氧 / 载位）。
func _refresh_turn_bar() -> void:
	if _turn_bar == null:
		return
	var p := game.current_actor()
	if p.is_empty() or game.finished:
		_turn_bar.text = ""
		return
	var where := "舱外" if bool(p.get("outside", false)) else BoardGameBrain._cell_text(p.get("pos", Vector2i.ZERO))
	_turn_bar.text = "当前行动：%s · %s · %s ｜ AP %d/%d ｜ 氧 %d/%d ｜ 载 %d/%d ｜ 得分 %d" % [
		_display_name(p),
		String(Rules.FACTION_NAME.get(String(p.get("faction", "")), "")),
		where,
		int(p.get("ap", 0)), int(Rules.AP_PER_TURN),
		int(p.get("o2", 0)), int(p.get("o2_max", 0)),
		game.occupied(p), game.capacity(p), int(p.get("score", 0))]
	var flags: Array = []
	if bool(p.get("jammed", false)):
		flags.append("声呐干扰")
	if int(p.get("jam_turns", 0)) > 0 and not bool(p.get("jammed", false)):
		flags.append("将被干扰")
	if bool(p.get("no_out_this_turn", false)):
		flags.append("禁出舱")
	if bool(p.get("no_tunnel", false)):
		flags.append("禁隧道")
	if bool(p.get("no_item_this_turn", false)):
		flags.append("禁道具")
	if bool(p.get("free_return_cabin", false)):
		flags.append("回舱免费")
	if not flags.is_empty():
		_turn_bar.text += " ｜ 状态：" + "、".join(PackedStringArray(flags))


## 四边牌区：每条固定显示该玩家自己的个人牌区与读数，不再只显示当前行动者。
func _refresh_areas() -> void:
	for pid in _area_panels.keys():
		_refresh_area(int(pid))


func _refresh_area(pid: int) -> void:
	var ui: Dictionary = _area_panels.get(pid, {})
	if ui.is_empty() or game == null:
		return
	var root: PanelContainer = ui["root"]
	var p := game.player(pid)
	if p.is_empty():
		root.visible = false
		return
	root.visible = true
	var current := pid == game.current_player_id
	var accent := _player_color(pid)
	root.add_theme_stylebox_override("panel", _panel_sb(
		Color(1, 1, 1, 0.82) if current else Color(1, 1, 1, 0.42),
		Color(accent, 0.75 if current else 0.22), 12, 8))
	var head: Label = ui["head"]
	head.text = ("● " if current else "") + _display_name(p)
	head.add_theme_color_override("font_color", accent)
	var vertical := bool(ui["vertical"])
	var sub: Label = ui["sub"]
	var faction := String(Rules.FACTION_NAME.get(String(p.get("faction", "")), ""))
	var role := String(p.get("role", ""))
	var stats := "氧 %d/%d · AP %d/%d · 载 %d/%d" % [
		int(p.get("o2", 0)), int(p.get("o2_max", 0)),
		int(p.get("ap", 0)), int(Rules.AP_PER_TURN),
		game.occupied(p), game.capacity(p)]
	var extra := "得分 %d · 随身 %d · 分析 %d" % [
		int(p.get("score", 0)), (p.get("carried", []) as Array).size(),
		(p.get("track", []) as Array).size()]
	var pos := "舱外" if bool(p.get("outside", false)) else BoardGameBrain._cell_text(p.get("pos", Vector2i.ZERO))
	if vertical:
		sub.text = "%s · %s\n%s\n%s\n%s" % [faction, role, stats, extra, pos]
	else:
		sub.text = "%s · %s ｜ %s ｜ %s ｜ %s" % [faction, role, stats, extra, pos]
	var cards: Control = ui["cards"]
	_clear(cards)
	var area: Dictionary = game.areas.get(pid, {})
	if area.is_empty():
		return
	var cells: Array = area.get("cells", [])
	var center := int(area.get("center", 3))
	for i in cells.size():
		var cell = cells[i]
		var text := "泊位" if i == center else "空"
		var bg := Color(1, 1, 1, 0.50)
		var border := Color(GufengTheme.INK, 0.12)
		var card_data: Dictionary = {}
		var revealed := false
		if cell != null and typeof(cell) == TYPE_DICTIONARY:
			card_data = cell.get("card", {})
			revealed = bool(cell.get("revealed", false)) or bool(cell.get("face_up", false))
			text = String(card_data.get("name", "?")) if revealed else "?"
			bg = Color(0.86, 0.92, 0.90, 0.90) if revealed else Color(0.80, 0.84, 0.86, 0.90)
		var marks: Array = []
		for q in game.players:
			if not bool(q.get("outside", false)):
				continue
			if int(q.get("area_owner", -1)) != pid:
				continue
			if int(q.get("out_pos", -1)) != i:
				continue
			marks.append(_seat_mark(q))
			if int(q.get("id", -1)) == game.current_player_id:
				border = GufengTheme.CINNABAR
		if not marks.is_empty():
			text = "%s %s" % [text, " ".join(marks)]
		var slot := _area_slot(text, vertical, bg, border)
		if revealed and not card_data.is_empty():
			slot.tooltip_text = "点击查看样本档案"
			slot.gui_input.connect(_on_area_slot_input.bind(
				String(card_data.get("kind", "creature")), card_data.duplicate(true)))
		cards.add_child(slot)


func _on_area_slot_input(event: InputEvent, kind: String, payload: Dictionary) -> void:
	if event is InputEventMouseButton and event.pressed \
			and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		_show_card_detail(kind, payload)


func _refresh_board() -> void:
	_clear(_board_grid)
	_legal_cells.clear()
	var p := game.current_actor()
	var can_move := not p.is_empty() and _is_human(p) and not bool(p.get("outside", false))
	if can_move:
		for a in BoardGameBrain.candidates(game):
			if String(a.get("kind", "")) == "sub_move":
				_legal_cells[a.get("cell", Vector2i.ZERO)] = true
		if _target_mode == "marker":
			for cell in game.marker_targets(p):
				_legal_cells[cell] = true
	for r in range(1, 11):
		for c in range(1, 7):
			_board_grid.add_child(_cell_button(Vector2i(r, c)))


func _cell_button(cell: Vector2i) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(72, 36)
	b.add_theme_font_size_override("font_size", 10)
	b.focus_mode = Control.FOCUS_NONE
	b.clip_text = true
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var rock := MapModel.is_rock(cell)
	var sea := MapModel.is_sea(cell)
	var band := MapModel.band_of(cell)
	var bg: Color = ROCK_COLOR if rock else (SEA_COLOR if sea else BAND_COLORS[clampi(band, 0, 4)])
	var fg := GufengTheme.INK if (rock or sea or band >= 3) else Color(1, 1, 1, 0.94)
	var border := Color(GufengTheme.INK, 0.16)
	var width := 1
	if _legal_cells.has(cell):
		border = GufengTheme.CINNABAR
		width = 2
	elif MapModel.tunnel_partner(cell).x >= 0:
		border = Color(0.82, 0.62, 0.28, 0.85)
	b.add_theme_stylebox_override("normal", _cell_style(bg, border, width))
	b.add_theme_stylebox_override("hover", _cell_style(bg.lightened(0.08), border, width))
	b.add_theme_stylebox_override("pressed", _cell_style(bg.darkened(0.08), border, width))
	b.add_theme_color_override("font_color", fg)
	b.add_theme_color_override("font_hover_color", fg)
	b.add_theme_color_override("font_pressed_color", fg)
	var lines: Array = []
	if rock:
		lines.append("礁石")
		lines.append("%d-%d" % [cell.x, cell.y])
	else:
		var layer: String = "海表" if sea else BAND_NAMES[clampi(band, 0, 4)]
		lines.append(layer)
		lines.append("%d-%d" % [cell.x, cell.y])
	var occupied_now := false
	for q in game.players:
		if q.get("pos", Vector2i.ZERO) == cell:
			occupied_now = true
			break
	# 有潜艇的格子让出中心：格子文字交给潜艇名条（含坐标），避免两层字叠在一起。
	b.text = "" if occupied_now else "\n".join(lines)
	# 潜艇与标记由棋盘表现层绘制；这里只留浮层读数，避免第三行把格子文字挤出边界。
	var extra: Array = []
	for q in game.players:
		if q.get("pos", Vector2i.ZERO) == cell:
			extra.append(_display_name(q))
	var markers := game.markers_at(cell)
	if not markers.is_empty():
		extra.append("标记×%d" % markers.size())
	var tunnel := MapModel.tunnel_label(cell)
	if tunnel != "":
		extra.append("隧道 " + tunnel)
	b.tooltip_text = "%s ｜ %s%s" % [BoardGameBrain._cell_text(cell),
		"不可进入" if rock else ("海表" if sea else BAND_NAMES[clampi(band, 0, 4)]),
		("" if extra.is_empty() else " ｜ " + " · ".join(extra))]
	b.pressed.connect(func(): _on_cell_pressed(cell))
	return b


func _refresh_actions() -> void:
	_clear(_action_bar)
	if not _awaiting_player or game == null or game.finished or game.phase_over:
		_action_bar.add_child(_label("等待其他玩家…" if not _awaiting_player else "", 11, GufengTheme.INK_SOFT))
		return
	var cands := BoardGameBrain.candidates(game)
	var shown := 0
	for a in cands:
		var kind := String(a.get("kind", ""))
		if kind == "sub_move":
			continue
		if shown >= 9:
			break
		var act: Dictionary = a
		var text := String(a.get("label", ""))
		if kind == "end_turn":
			text = "结束回合"
		var b := _button(text, kind == "end_turn", 11)
		b.tooltip_text = String(a.get("reason", ""))
		b.pressed.connect(func(): _player_action(act))
		_action_bar.add_child(b)
		shown += 1
	var p := game.current_actor()
	if bool(p.get("outside", false)):
		var pos := int(p.get("out_pos", 0))
		var left_steps := game.steps_home(p, -1)
		var right_steps := game.steps_home(p, 1)
		var lt := "—" if left_steps < 0 else "%d步" % left_steps
		var rt := "—" if right_steps < 0 else "%d步" % right_steps
		_action_bar.add_child(_label("舱外 · %s ｜ 第 %d 格 ｜ 回泊位 左 %s / 右 %s ｜ 氧 %d" % [
			game.outside_pos_text(p), pos, lt, rt, int(p.get("o2", 0))], 9, GufengTheme.INK_SOFT))
	else:
		_action_bar.add_child(_label("移动请点棋盘高亮格 · 1 AP/格", 9, GufengTheme.INK_SOFT))


func _refresh_chat() -> void:
	var now := Time.get_ticks_msec()
	_last_chat_ms = now
	_proactive_at = maxi(_proactive_at, now + 15000)
	_clear(_chat_log)
	for m in chat.messages:
		var role := String(m.get("role", ""))
		var name := String(m.get("name", ""))
		var text := String(m.get("text", ""))
		var color := GufengTheme.INK
		if role == "assistant":
			color = _color_for_chat(String(m.get("id", "")))
		elif role == "system":
			color = GufengTheme.INK_SOFT
		var quoted: Dictionary = m.get("reply_to", {})
		if not quoted.is_empty():
			var qt := String(quoted.get("text", ""))
			if qt.length() > 42:
				qt = qt.substr(0, 42) + "…"
			# QQ 式引用：带上回复者名字，避免看起来像系统消息。
			var q := _label("  %s 回复 %s：%s" % [name, String(quoted.get("name", "你")), qt],
				9, GufengTheme.INK_SOFT)
			q.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			q.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_chat_log.add_child(q)
		var l := _label("%s：%s" % [name, text], 11, color)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_chat_log.add_child(l)
	call_deferred("_scroll_chat")


func _color_for_chat(aid: String) -> Color:
	if aid == "":
		return GufengTheme.INK
	return Color(AssistantProfiles.profile(aid).get("color", GufengTheme.INK))


func _scroll_chat() -> void:
	if _chat_scroll == null:
		return
	await get_tree().process_frame
	_chat_scroll.scroll_vertical = int(_chat_scroll.get_v_scroll_bar().max_value)


func _log(text: String) -> void:
	var t := " ".join(text.split(" ", false)).strip_edges()
	if t == "":
		return
	_log_history.append(t)
	if _log_history.size() > 200:
		_log_history = _log_history.slice(_log_history.size() - 200)
	if _log_window != null:
		_log_window.append_log(t)
	if _telemetry != null:
		_telemetry.record(t)


# ==================== 玩家操作 ====================

func _on_cell_pressed(cell: Vector2i) -> void:
	if game == null or game.finished or game.phase_over or not game.can_act():
		return
	var p := game.current_actor()
	if p.is_empty() or bool(p.get("is_ai", false)) or bool(p.get("outside", false)):
		return
	if _target_mode != "":
		var ok := game.act_place_marker(p, cell)
		if not ok:
			_log("该格无法放置标记（须为自身格或四邻；另需空置、非海表/礁石且未达上限）")
		else:
			_actor_feedback("marker", p, {"cell": cell})
			_record_action("player", _display_name(p), {"kind": "marker", "label": "放置标记"})
		_target_mode = ""
		_drain_events()
		_refresh_all()
		return
	if not game.act_sub_move(cell):
		_log("只能移动到相邻高亮格（礁石／压力舱／步数额度限制）")
		return
	_actor_feedback("sub_move", p, {"cell": cell})
	_record_action("player", _display_name(p), {"kind": "sub_move", "label": "潜航移动"})
	_drain_events()
	_refresh_all()
	call_deferred("_begin_turn")


## 原项目 ActionBar 的动作分发。
func _on_hud_action(action: String, arg: Variant) -> void:
	if game == null or game.finished or game.phase_over:
		return
	var actor := game.current_actor().duplicate(true)
	var ok := true
	match action:
		"dock_out":
			ok = game.act_dock_out()
		"out_right":
			ok = game.act_outside_move(1)
		"out_left":
			ok = game.act_outside_move(-1)
		"out_stay":
			ok = game.act_outside_stay()
		"out_return":
			ok = game.act_outside_return()
		"sub_stay":
			ok = game.act_sub_stay()
		"board_seize":
			ok = game.act_board_seize(int(arg))
		"board_jam":
			ok = game.act_board_jam(int(arg))
		"switch_sub":
			ok = game.act_switch_sub(String(arg))
		"marker":
			_target_mode = "" if _target_mode == "marker" else "marker"
			_refresh_all()
			return
		"item":
			ok = game.act_use_item(String(arg))
		"toggle_debug":
			if _log_window != null:
				_log_window.toggle()
			return
		"end_turn":
			ok = game.act_end_turn()
	_drain_events()
	if ok and not actor.is_empty():
		var kind := action
		var detail: Variant = null
		match action:
			"board_seize":
				kind = "seize"
				detail = {"foe_id": int(arg)}
			"board_jam":
				kind = "jam"
				detail = {"foe_id": int(arg)}
			"item":
				kind = "use_item"
		if kind != "end_turn":
			_actor_feedback(kind, actor, detail)
		_record_action("player", _display_name(actor),
			{"kind": kind, "label": _hud_action_label(action)})
	_refresh_all()
	call_deferred("_begin_turn")


## 把一次行动翻译成棋盘上的动画 + 抬头浮字。
func _actor_feedback(kind: String, p: Dictionary, detail: Variant = null) -> void:
	if _board_actors == null or p.is_empty():
		return
	_board_actors.play(kind, p, detail)
	var nm := _display_name(p)
	var col := _player_color(int(p["id"]))
	var d: Dictionary = detail if detail is Dictionary else {}
	var text := ""
	match kind:
		"sub_move":
			text = "%s 潜航 → %s" % [nm, BoardGameBrain._cell_text(d.get("cell", p.get("pos", Vector2i.ZERO)))]
		"dock_out":
			text = "%s 出舱" % nm
		"outside_move":
			text = "%s 舱外移动" % nm
		"outside_stay":
			text = "%s 洗混牌区" % nm
		"outside_return":
			text = "%s 收舱归位" % nm
		"seize":
			text = "%s 接舷掠夺" % nm
		"jam":
			text = "%s 声呐干扰" % nm
		"marker":
			text = "%s 布设%s" % [nm, "水雷" if String(p.get("faction", "")) == "pirate" else "检查点"]
		"switch_sub":
			text = "%s 换乘" % nm
		"use_item":
			text = "%s 使用道具" % nm
		"answer":
			text = "%s 答题" % nm
		"sub_stay":
			text = "%s 原地待命" % nm
	if text != "":
		_flash_action(text, col)


func _drain_events() -> void:
	if game == null:
		return
	for e in game.drain_events():
		var ev: Dictionary = e
		var t := String(ev.get("text", ""))
		if t != "":
			_log(t)
		_effect_from_event(ev)


## 把「得分 / 取样」事件变成潜艇旁的浮字。
func _effect_from_event(ev: Dictionary) -> void:
	if _board_actors == null:
		return
	var etype := String(ev.get("type", ""))
	if etype == "score":
		var q := game.player(int(ev.get("player", -1)))
		if q.is_empty():
			return
		var t := String(ev.get("text", ""))
		var gain := ""
		var idx := t.rfind("＋")
		if idx >= 0:
			gain = t.substr(idx).strip_edges()
		_board_actors.pop_text(gain if gain != "" else "得分", q.get("pos", Vector2i.ZERO),
			_player_color(int(q["id"])), "text")
		_speak_local("after_score", q)
	elif etype == "card":
		var card = ev.get("card", {})
		if typeof(card) != TYPE_DICTIONARY:
			return
		var c: Dictionary = card
		var actor := game.current_actor()
		if actor.is_empty():
			return
		var nm := String(c.get("name", ""))
		if nm == "":
			return
		_board_actors.pop_text(("取样 · " + nm) if String(c.get("kind", "")) == "creature" \
			else String(c.get("name", "")), actor.get("pos", Vector2i.ZERO),
			_player_color(int(actor["id"])), "card")
		_speak_local("after_card", actor)


func _player_action(a: Dictionary) -> void:
	if not _awaiting_player or game == null:
		return
	var actor := game.current_actor().duplicate(true)
	if not BoardGameBrain.apply(game, a):
		return
	_record_action("player", _display_name(actor), a)
	_awaiting_player = false
	_actor_feedback(String(a.get("kind", "")), actor, a)
	for e in game.drain_events():
		var ev: Dictionary = e
		var t := String(ev.get("text", ""))
		if t != "":
			_log(t)
		_effect_from_event(ev)
	_refresh_all()
	if not game.question_pending.is_empty():
		_show_question()
		return
	if game.finished or game.phase_over:
		_begin_turn()
		return
	var p := game.current_actor()
	if p.is_empty():
		return
	if not _is_human(p):
		_begin_turn()
	elif not game.can_act():
		game.act_end_turn()
		_record_action("player", _display_name(actor), {"kind": "end_turn", "label": "结束回合"})
		_begin_turn()
	else:
		_awaiting_player = true
		_refresh_all()


# ==================== 弹窗 ====================

func _modal(title: String, body: String, buttons: Array) -> void:
	_clear(_modal_layer)
	_modal_layer.visible = true
	var veil := ColorRect.new()
	veil.color = Color(0.06, 0.08, 0.09, 0.38)
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_modal_layer.add_child(veil)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_modal_layer.add_child(center)
	var card := _panel(Color(1, 1, 1, 0.98), Color(GufengTheme.INK, 0.18), 16, 20)
	card.custom_minimum_size = Vector2(520, 0)
	center.add_child(card)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	card.add_child(vb)
	vb.add_child(_label(title, 18, GufengTheme.INK))
	var l := _label(body, 12, GufengTheme.INK)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(l)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	vb.add_child(row)
	for item in buttons:
		var b := _button(String(item.get("text", "好")), bool(item.get("primary", false)), 12)
		var cb: Callable = item.get("callback", Callable())
		b.pressed.connect(func():
			_modal_layer.visible = false
			if cb.is_valid():
				cb.call())
		row.add_child(b)


## 可滚动的信息窗（遥测 / 日志 / 公开读数共用）；返回内容容器。
func _modal_shell(title: String, width: int = 680, height: int = 440) -> Dictionary:
	_clear(_modal_layer)
	_modal_layer.visible = true
	var veil := ColorRect.new()
	veil.color = Color(0.06, 0.08, 0.09, 0.38)
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_modal_layer.add_child(veil)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_modal_layer.add_child(center)
	var card := _panel(Color(1, 1, 1, 0.98), Color(GufengTheme.INK, 0.18), 16, 18)
	card.custom_minimum_size = Vector2(width, height)
	center.add_child(card)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	card.add_child(vb)
	vb.add_child(_label(title, 18, GufengTheme.INK))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vb.add_child(scroll)
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 6)
	scroll.add_child(content)
	var close := _button("关闭", true, 12)
	close.pressed.connect(func(): _modal_layer.visible = false)
	vb.add_child(close)
	return {"root": vb, "content": content}


func _info_modal(title: String, text: String, width: int = 680, height: int = 440) -> void:
	var shell := _modal_shell(title, width, height)
	var content: VBoxContainer = shell["content"]
	var rt := RichTextLabel.new()
	rt.bbcode_enabled = true
	rt.fit_content = true
	rt.scroll_active = false
	rt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rt.add_theme_font_size_override("normal_font_size", 11)
	rt.add_theme_color_override("default_color", GufengTheme.INK)
	rt.text = text
	content.add_child(rt)


func _show_card_detail(kind: String, card: Dictionary) -> void:
	if card.is_empty():
		return
	var title := String(card.get("name", card.get("q", "卡片")))
	var body := ""
	match kind:
		"creature":
			body = "层：%s\n体型 %d ｜ 分析 %d 回合\n科考 +%d ｜ 海盗 +%d%s\n\n%s" % [
				String(card.get("layer", "—")), int(card.get("size", 1)),
				int(card.get("analysis", 1)), int(card.get("sci", 0)),
				int(card.get("eco", 0)), "　★" if bool(card.get("star", false)) else "",
				String(card.get("trivia", ""))]
		"event":
			body = String(card.get("text", card.get("trivia", "事件卡")))
		"question":
			body = "%s\n\n正确：%s\n错误：%s" % [
				String(card.get("q", "")), String(card.get("right", "")),
				String(card.get("wrong", ""))]
		"task":
			_show_task_card()
			return
		_:
			body = JSON.stringify(card, "  ")
	_modal(title, body, [{"text": "关闭", "primary": true}])


func _show_task_card() -> void:
	if game == null:
		return
	var t := game.task_info()
	var body := "阶段 %d / %d · 回合 %d / %d\n" % [
		game.phase, game.phases_total, game.round_num, Rules.ROUNDS_PER_PHASE]
	if t.is_empty():
		body += "本阶段任务：—"
	else:
		body += "主题：%s\n任务【%s】\n\n科考口径：%s\n海盗口径：%s" % [
			String(t.get("theme", "—")), String(t.get("name", "—")),
			game.task_text("sci"), game.task_text("pirate")]
	body += "\n\n完成度：科考 %.0f%% ｜ 海盗 %.0f%%" % [
		game.completion_rate("sci") * 100.0, game.completion_rate("pirate") * 100.0]
	_modal("任务卡", body, [{"text": "关闭", "primary": true}])


func _show_telemetry() -> void:
	if game == null:
		return
	var lines := PackedStringArray()
	lines.append("船员状态")
	for p in game.players:
		var pid := int(p.get("id", -1))
		var where := "舱外" if bool(p.get("outside", false)) else BoardGameBrain._cell_text(p.get("pos", Vector2i.ZERO))
		lines.append("%s · %s · %s ｜ 位置 %s ｜ 氧 %d/%d ｜ AP %d ｜ 载 %d/%d ｜ 得分 %d" % [
			_display_name(p), String(Rules.FACTION_NAME.get(String(p.get("faction", "")), "")),
			String(p.get("role", "")), where, int(p.get("o2", 0)), int(p.get("o2_max", 0)),
			int(p.get("ap", 0)), game.occupied(p), game.capacity(p), int(p.get("score", 0))])
	lines.append("\n最近行动")
	var recent := _log_history.slice(maxi(0, _log_history.size() - 8))
	for t in recent:
		lines.append("· " + String(t))
	lines.append("\n牌堆余量")
	for layer in Rules.LAYERS:
		lines.append("%s：%d 张" % [String(layer), (game.decks.get(String(layer), []) as Array).size()])
	_info_modal("遥测台", "\n".join(lines))


func _show_log() -> void:
	var lines := PackedStringArray(["事件流（最近 80 条）"])
	var recent := _log_history.slice(maxi(0, _log_history.size() - 80))
	if recent.is_empty():
		lines.append("（还没有行动）")
	for t in recent:
		lines.append("· " + String(t))
	_info_modal("黑匣记录器", "\n".join(lines), 720, 480)


func _show_ledger() -> void:
	if game == null:
		return
	var shell := _modal_shell("公开读数 · 个人牌区", 720, 460)
	var content: VBoxContainer = shell["content"]
	for p in game.players:
		var pid := int(p.get("id", -1))
		content.add_child(_label("%s · 载 %d/%d · 分析轨 %d · 得分 %d" % [
			_display_name(p), game.occupied(p), game.capacity(p),
			(p.get("track", []) as Array).size(), int(p.get("score", 0))],
			11, _player_color(pid)))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		content.add_child(row)
		var shown := 0
		for arr in [p.get("carried", []), p.get("track", [])]:
			for s in (arr as Array):
				var card: Dictionary = (s as Dictionary).duplicate(true)
				var nm := String(card.get("name", "?")) + ("★" if bool(card.get("star", false)) else "")
				var b := _button(nm, false, 9)
				b.pressed.connect(_show_card_detail.bind("creature", card))
				row.add_child(b)
				shown += 1
		if shown == 0:
			row.add_child(_label("—", 10, GufengTheme.INK_SOFT))


func _show_question() -> void:
	var card: Dictionary = game.question_pending
	if card.is_empty():
		return
	var q := String(card.get("q", "答题卡"))
	var right := String(card.get("right", "正确"))
	var wrong := String(card.get("wrong", "错误"))
	_modal("答题卡", "%s\n\nA. %s\nB. %s" % [q, right, wrong], [
		{"text": "A. " + right, "primary": true, "callback": func(): _answer_question(true)},
		{"text": "B. " + wrong, "callback": func(): _answer_question(false)},
	])


func _answer_question(correct: bool) -> void:
	if game == null:
		return
	game.answer_question(correct)
	_awaiting_player = false
	_refresh_all()
	var p := game.current_actor()
	if game.finished or game.phase_over:
		_begin_turn()
	elif p.is_empty():
		return
	elif not _is_human(p):
		_begin_turn()
	elif not game.can_act():
		game.act_end_turn()
		_record_action("player", _display_name(p), {"kind": "end_turn", "label": "结束回合"})
		_begin_turn()
	else:
		_awaiting_player = true
		_refresh_all()


func _show_phase_end() -> void:
	if _result_shown:
		return
	_result_shown = true
	_proactive_say("阶段结束：说说你对这一阶段的感受，或者下一阶段打算怎么做")
	var winner := String(game.phase_winner)
	var body := "第 %d 阶段结束。%s" % [game.phase,
		("本阶段胜方：" + Rules.FACTION_NAME.get(winner, winner)) if winner != "" else "双方都未完成任务。"]
	_modal("阶段结束", body, [
		{"text": "继续下一阶段", "primary": true, "callback": func():
			_result_shown = false
			game.end_phase_and_continue()
			_refresh_all()
			_begin_turn()},
		{"text": "结束这局", "callback": func(): _close_view()},
	])


func _show_result() -> void:
	if _result_shown:
		return
	_result_shown = true
	_send_finish()
	_modal("对局结束", game.result_text(), [
		{"text": "再开一局", "primary": true, "callback": func():
			game = null
			_start_game()},
		{"text": "回到桌宠", "callback": func(): _close_view()},
	])


## 一局结束后，把结果写给每位受邀助手（各自后端写入自己的记忆）。
func _send_finish() -> void:
	if _finish_sent or game == null:
		return
	_finish_sent = true
	var summary := " ".join(game.result_text().split("\n", false)).strip_edges()
	if summary == "":
		return
	for aid in invited:
		var p := _player_for_assistant(String(aid))
		_post_finish(String(aid), summary,
			String(Rules.FACTION_NAME.get(String(p.get("faction", "")), "")),
			String(p.get("role", "")))


func _post_finish(aid: String, summary: String, faction_name: String, role: String) -> void:
	await _post_json(_base_url_for(aid), "/api/boardgame/finish", {
		"summary": summary, "faction_name": faction_name, "role": role,
		"faction": String(_player_for_assistant(aid).get("faction", "")),
	})


# ==================== 群聊 ====================

func _mention(aid: String) -> void:
	var nm := String(AssistantProfiles.profile(aid).get("name", aid))
	var t := _chat_input.text
	_chat_input.text = (t + " " if t != "" else "") + "@" + nm + " "
	_chat_input.caret_column = _chat_input.text.length()
	_chat_input.grab_focus()


func _send_chat() -> void:
	if _chat_input == null:
		return
	var text := _chat_input.text.strip_edges()
	if text == "" or game == null:
		return
	_chat_input.text = ""
	chat.add("player", "player", "你", text)
	_refresh_chat()
	# @ 的消息排到所有普通消息之前，且不会被后来的普通消息挤掉（v6.0.3）。
	var addressed := not chat.mention_targets(text, invited).is_empty()
	_enqueue_chat({"text": text}, addressed)
	if addressed:
		print("[BoardGame] @ 消息优先入队：%s" % text)
	_pump_chat()


## 玩家消息入队：@ 优先，普通消息按到达顺序；队列满时只丢最旧的普通消息。
## 助手正在想/行动时不打断她，但 @ 一定排在下一次处理的第一位。
func _enqueue_chat(item: Dictionary, addressed: bool) -> void:
	item["addressed"] = addressed
	if addressed:
		# 插在所有 @ 之后、所有普通消息之前：多个 @ 仍按玩家发送顺序回复。
		var at := 0
		while at < _chat_queue.size() \
				and bool((_chat_queue[at] as Dictionary).get("addressed", false)):
			at += 1
		_chat_queue.insert(at, item)
	else:
		_chat_queue.append(item)
	while _chat_queue.size() > CHAT_QUEUE_MAX:
		var drop := -1
		for i in _chat_queue.size():
			if not bool((_chat_queue[i] as Dictionary).get("addressed", false)):
				drop = i
				break
		if drop < 0:
			drop = 0
		_chat_queue.remove_at(drop)


func _pump_chat() -> void:
	if _chat_busy or _closed or _chat_queue.is_empty():
		return
	_chat_busy = true
	var item: Dictionary = _chat_queue.pop_front()
	# 用处理时的最新聊天上下文，而不是入队时的快照：排队期间别人说过的话也要看到。
	await _handle_player_chat(String(item.get("text", "")))
	_chat_busy = false
	_pump_chat()


func _handle_player_chat(text: String) -> void:
	var ids := invited.duplicate()
	var mentioned := chat.mention_targets(text, ids)
	var kind := BoardGameTalk.intent(text)
	var responders: Array = mentioned.slice(0, 2) if not mentioned.is_empty() \
		else chat.choose_responders(text, ids, _rng)
	if responders.is_empty():
		return
	var quote := {"name": "你", "text": text}
	var continue_aid := ""
	var last_aid := ""
	for i in responders.size():
		if _closed:
			return
		var aid := String(responders[i])
		await get_tree().create_timer(0.35 if i == 0 else _rng.randf_range(0.9, 1.6)).timeout
		if _closed:
			return
		var p := _player_for_assistant(aid)
		if p.is_empty():
			continue
		var fact_hint := ""
		var strict_fact := false
		# 只给「位置 / 资源 / 任务 / 下一步」这类事实题喂事实；
		# 看法题不喂坐标；组队名单已经在 state_summary 里，交给 LLM 自己说，
		# 否则「和我同阵营你想说什么」会被答成念名单。
		if kind != "" and kind != "win" and kind != "team":
			fact_hint = BoardGameTalk.answer(game, text, int(p.get("id", -1)), _rng)
			strict_fact = kind == "where"
		var addressed := mentioned.has(aid)
		var trigger := "玩家：%s" % text
		if addressed:
			trigger += "（玩家在等你回应：先直接接住这句话，别说走 / 待命 / 回头再说）"
		if kind == "win":
			trigger += "（看法题：说自己的态度，别报坐标）"
		# 先让 LLM 用她自己的话回答（带群聊上下文 + 局面事实）。
		# 不再用本地通用句补位：生成失败就宁可这一轮不说，也不拿预制句硬凑。
		var said := await _ask_say(aid, trigger, fact_hint, chat.recent(12),
			addressed, strict_fact, kind, quote)
		if not said and addressed:
			# 被 @ 是最高优先级：失败只重试一次，仍失败就安静（不换行动句敷衍）。
			var retry := "玩家在等你回话：%s（直接回应这句话，不要行动句）" % text
			said = await _ask_say(aid, retry, fact_hint, chat.recent(12),
				true, strict_fact, kind, quote)
		# 唯一保留的兜底：局面事实（位置 / 氧 / 任务）仍按真实状态答，避免答错。
		if not said and fact_hint != "":
			said = _say_text(aid, fact_hint, quote)
		if not said and addressed:
			print("[BoardGame] %s 对 @ 消息生成失败（超时/空回/被过滤）：%s" % [aid, text])
		last_aid = aid
		# 被 @ 的人先答完；等所有点名回复都说完，再接着自己的思路补一句。
		if addressed and said and continue_aid == "":
			continue_aid = aid
	var continued := false
	if continue_aid != "" and _rng.randf() < 0.72:
		continued = await _continue_thought(continue_aid)
	# v6.0.0：玩家夸 / 提到某位助手时，另一位可能轻轻吃醋一次。
	# 客户端只发 intent；是否真的出话由后端按好感决定（低好感返回空串，这里不补本地台词）。
	if not continued and _rng.randf() < 0.55:
		var jealous_aid := _pick_jealous(text, responders)
		if jealous_aid != "":
			await _jealous_say(jealous_aid, text, chat.recent(8), quote)
	# 已经有两位接话 / 刚补过思路时不再加第三人，避免刷屏。
	if not continued and responders.size() == 1:
		_maybe_banter(last_aid, kind != "")


## 选一位「可能吃醋」的助手：优先没被点名、也不是刚回复的那位；
## 玩家话里出现某位助手的名字，或出现明显的夸赞词时才触发。
func _pick_jealous(text: String, responders: Array) -> String:
	if invited.size() < 2:
		return ""
	var praised := ""
	for id in invited:
		var aid := String(id)
		var name := String(AssistantProfiles.profile(aid).get("name", aid))
		if name != "" and text.contains(name):
			praised = aid
			break
	var praised_word := false
	for kw in ["厉害", "可爱", "喜欢", "真棒", "温柔", "帅", "好强", "可靠", "有意思"]:
		if text.contains(kw):
			praised_word = true
			break
	if praised == "" and not praised_word:
		return ""
	var pool: Array = []
	for id in invited:
		var aid := String(id)
		if aid == praised or responders.has(aid):
			continue
		pool.append(aid)
	if pool.is_empty():
		return ""
	return String(pool[_rng.randi_range(0, pool.size() - 1)])


## 吃醋短反应：只尝试一次；后端返回空（好感不够）就安静，不补本地句。
func _jealous_say(aid: String, text: String, history: String, quote: Dictionary) -> bool:
	await get_tree().create_timer(_rng.randf_range(0.8, 1.5)).timeout
	if _closed or _chat_busy or not _chat_queue.is_empty():
		return false
	var trigger := "玩家刚才说：%s（话里提到了别的助手，或夸了别人）" % text
	return await _ask_say(aid, trigger, "", history, false, false, "jealous", quote)


## 被 @ 的助手答完后，接着自己的思路补一句：明确告诉模型「你刚才说了什么」。
func _continue_thought(aid: String) -> bool:
	await get_tree().create_timer(_rng.randf_range(1.2, 2.2)).timeout
	if _closed or not _chat_queue.is_empty():
		return false
	var last_line := _last_line_by(aid)
	if last_line == "":
		return false
	var trigger := ("接着你刚才那句「%s」往下想一句：可以补充你的打算、理由或对局面的判断，"
		+ "不要重复原句，也不要重新回答玩家。") % last_line
	return await _ask_say(aid, trigger, "", chat.recent(8), false, false, "continue")


## 另一位助手的接话：队友优先，概率不高，失败也不影响主回复。
## 不靠关键词判定「丧气话」；把队友刚说的原句交给 LLM，由它按关系和上下文决定怎么接。
func _maybe_banter(after_aid: String, serious: bool) -> void:
	if _closed or invited.size() < 2:
		return
	var mate := _same_faction_mate(after_aid)
	if mate != "" and _rng.randf() < (0.5 if serious else 0.35):
		await get_tree().create_timer(_rng.randf_range(0.9, 1.6)).timeout
		if _closed or _chat_busy or not _chat_queue.is_empty():
			return
		var mate_name := String(AssistantProfiles.profile(mate).get("name", mate))
		var last_line := _last_line_by(after_aid)
		var trigger := ("队友 %s 刚说：%s\n如果这句话在泄气、夸对手或把胜利让出去，"
			+ "用队友口吻接一句打气或反驳；如果只是普通聊天，就自然接一句或保持简短。") % [
			mate_name, last_line]
		await _ask_say(mate, trigger, "", chat.recent(8), false, false, "teammate")
		return
	var chance := 0.12 if serious else 0.32
	if _rng.randf() > chance:
		return
	var pool: Array = []
	for id in invited:
		var aid := String(id)
		if aid != after_aid:
			pool.append(aid)
	if pool.is_empty():
		return
	await get_tree().create_timer(_rng.randf_range(0.9, 1.8)).timeout
	if _closed or _chat_busy or not _chat_queue.is_empty():
		return
	var other := String(pool[_rng.randi_range(0, pool.size() - 1)])
	# 互损也只认 LLM；失败就不接这一句。
	var who := String(AssistantProfiles.profile(after_aid).get("name", after_aid))
	await _ask_say(other, "自由聊天：接 %s 刚才那句，轻轻吐槽或搭话" % who,
		"", chat.recent(8), false, false, "tease")


## 同阵营、最久没说话的队友；没有则返回空串。
func _same_faction_mate(aid: String) -> String:
	if game == null:
		return ""
	var me := _player_for_assistant(aid)
	if me.is_empty():
		return ""
	var faction := String(me.get("faction", ""))
	var best := ""
	var oldest := 9223372036854775807
	for id in invited:
		var other := String(id)
		if other == aid:
			continue
		var p := _player_for_assistant(other)
		if p.is_empty() or String(p.get("faction", "")) != faction:
			continue
		var spoke := chat.last_spoke_ms(other)
		var when := spoke if spoke > 0 else 0
		if when < oldest:
			oldest = when
			best = other
	return best


## 指定台词：用于局面问答等必须答准的回复，不走本地台词池。
func _say_text(aid: String, text: String, reply_to: Dictionary = {}) -> bool:
	var t := text.strip_edges()
	if t == "":
		return false
	var p := _player_for_assistant(aid)
	if p.is_empty():
		return false
	var name := _display_name(p)
	if not chat.add("assistant", aid, name, t, reply_to):
		return false
	_local_cd[aid] = Time.get_ticks_msec() + 3500
	chat.mark_spoke(aid, 5000)
	_refresh_chat()
	return true


## 行动台词的本地兜底：只在「行动前 / 行动中 / 行动后」补一句与真实行动一致的短句。
## 聊天回复不再走这里——玩家消息只认 LLM 原话，生成失败就安静。
func _speak_local(phase: String, p: Dictionary, kind: String = "") -> bool:
	if p.is_empty() or _closed or _chat_busy:
		return false
	var pid := int(p.get("id", -1))
	var aid := String(seats.get(pid, ""))
	if aid == "" or aid == "player":
		return false
	var now := Time.get_ticks_msec()
	if now < int(_local_cd.get(aid, 0)):
		return false
	var name := _display_name(p)
	var last := _last_line_by(aid)
	for _i in 3:
		var line := BoardGameTalk.pick(phase, aid, kind, last, _rng)
		if line == "":
			break
		if chat.add("assistant", aid, name, line):
			_local_cd[aid] = now + BoardGameTalk.cooldown_ms(phase)
			chat.mark_spoke(aid, 5000)
			_refresh_chat()
			return true
	return false


## 某位助手最近一句（用于提示词「不要重复自己」）。
func _last_line_by(aid: String) -> String:
	for i in range(chat.messages.size() - 1, -1, -1):
		var m: Dictionary = chat.messages[i]
		if String(m.get("id", "")) == aid and String(m.get("role", "")) == "assistant":
			return String(m.get("text", ""))
	return ""


func _ask_say(aid: String, trigger: String, fact_hint: String = "",
		history: String = "", addressed: bool = false,
		strict_fact: bool = false, intent: String = "",
		reply_to: Dictionary = {}) -> bool:
	var name := String(AssistantProfiles.profile(aid).get("name", aid))
	var p := _player_for_assistant(aid)
	var payload := {
		"state": BoardGameBrain.table_summary(game, int(p.get("id", -1))),
		"recent": history if history != "" else chat.recent(12),
		"own_lines": chat.recent_by(aid, 3),
		"own_actions": _own_action_text(aid, 6),
		"action_chain": _action_chain_text(6),
		"turn_now": _turn_now_text(),
		"last_self": _last_line_by(aid),
		"trigger": trigger,
		"intent": intent,
		"reply_to": reply_to,
		"fact_hint": fact_hint,
		"recent_actions": _recent_action_text(),
		"addressed_to": name if addressed else "",
		"assistant_name": name,
		"faction": String(p.get("faction", "")),
		"faction_name": String(Rules.FACTION_NAME.get(String(p.get("faction", "")), "")),
		"role": String(p.get("role", "")),
		"players": _players_payload(),
	}
	# 后端 /say 自己的上限是 15 秒（含 2 秒记忆检索）；客户端必须等得更久，
	# 否则会先超时丢掉已经生成好的台词（实测 Snowink 的 @ 回复就这样消失过）。
	var res := await _post_json(_base_url_for(aid), "/api/boardgame/say", payload, 20.0)
	var line := String(res.get("text", ""))
	if line == "":
		return false
	# v6.0.1：没发生过的「我刚…」直接丢弃，宁可这一轮不说。
	if _claims_unreal_action(line, aid):
		return false
	# 只有「在哪 / 位置」类问题才强制事实里的地点；下一步/任务类允许自由措辞。
	if strict_fact and fact_hint != "" and not _reply_matches_fact(line, fact_hint):
		return false
	var added := chat.add("assistant", aid, name, line, reply_to)
	if not added:
		return false
	_refresh_chat()
	chat.mark_spoke(aid)
	return true


func _fact_coords(text: String) -> Array:
	var re := RegEx.new()
	re.compile("(行\\d+·列\\d+|R\\d+·C\\d+)")
	var out: Array = []
	for m in re.search_all(text):
		out.append(m.get_string(0))
	return out


## LLM 的回答可以不用逐字复述事实，但不能编地点：
## · 回答里出现坐标时，坐标必须是事实块里的；
## · 事实块有地点而回答没有坐标时，至少要出现同一个层名/浅水角/泊位等词；
## · 任务/资源类事实没有地点，不做这项限制。
## v6.0.1：行动幻觉门卫。模型很容易说「我刚去…」而其实没发生；
## 这里只挡「过去时 + 行动词」的硬声称，不挡打算 / 猜测。
const ACTION_WORDS := [
	"潜航", "移动", "出舱", "回舱", "收舱", "取样", "掠夺", "抢", "干扰",
	"标记", "布雷", "换艇", "换乘", "道具", "答题", "交付", "待命", "结束回合",
]
const PAST_MARKERS := ["我刚", "我刚刚", "我刚才", "我去了", "我已经", "我把"]


func _claims_past_action(line: String) -> bool:
	for m in PAST_MARKERS:
		if line.contains(m):
			return true
	return false


func _claims_unreal_action(line: String, aid: String) -> bool:
	if not _claims_past_action(line):
		return false
	var own := _own_action_text(aid, 8)
	if own == "":
		return true
	for w in ACTION_WORDS:
		if line.contains(w) and not own.contains(w):
			return true
	return false


func _reply_matches_fact(line: String, fact: String) -> bool:
	var fact_coords := _fact_coords(fact)
	var line_coords := _fact_coords(line)
	if not line_coords.is_empty():
		for c in line_coords:
			if not fact_coords.has(c):
				return false
		return true
	var keys := ["海表", "超深渊", "深渊", "深海", "弱光", "透光",
		"浅水角", "深水角", "泊位", "舱内", "舱外"]
	var fact_has_key := false
	for k in keys:
		if k in fact:
			fact_has_key = true
			break
	if not fact_has_key:
		return true
	for k in keys:
		if k in line:
			return true
	return false


func _recent_action_text() -> String:
	if _log_history.is_empty():
		return ""
	var n := mini(4, _log_history.size())
	return "\n".join(_log_history.slice(_log_history.size() - n))


## HUD 动作名 → 行动链里的人话标签（只用于提示词，不改 UI 文案）。
func _hud_action_label(action: String) -> String:
	match action:
		"dock_out":
			return "出舱"
		"out_right", "out_left":
			return "舱外移动"
		"out_stay":
			return "洗混牌区"
		"out_return":
			return "收舱归位"
		"sub_stay":
			return "原地待命"
		"board_seize":
			return "接舷掠夺"
		"board_jam":
			return "声呐干扰"
		"switch_sub":
			return "换乘潜艇"
		"marker":
			return "放置标记"
		"item":
			return "使用道具"
		"end_turn":
			return "结束回合"
	return action


## 记录一次真实发生的行动（v6.0.1）：只记 apply 成功的，模型不能凭空声称做过别的。
func _record_action(aid: String, name: String, a: Dictionary) -> void:
	var label := String(a.get("label", "")).strip_edges()
	if label == "":
		label = String(a.get("kind", "")).strip_edges()
	if label == "":
		return
	_action_history.append({
		"aid": String(aid), "name": String(name), "label": label,
		"kind": String(a.get("kind", "")), "ts": Time.get_ticks_msec(),
	})
	if _action_history.size() > 48:
		_action_history = _action_history.slice(_action_history.size() - 48)


## 全桌真实行动链（旧→新），供「全局局势 / 行动链」块使用。
func _action_chain_text(limit: int = 6) -> String:
	if _action_history.is_empty():
		return ""
	var lines: Array[String] = []
	var start := maxi(0, _action_history.size() - maxi(1, limit))
	for i in range(start, _action_history.size()):
		var d: Dictionary = _action_history[i]
		lines.append("%s：%s" % [String(d.get("name", "?")), String(d.get("label", ""))])
	return "\n".join(lines)


## 某位助手自己的真实行动链（旧→新）：她只能从这里认领「我刚做过什么」。
func _own_action_text(aid: String, limit: int = 6) -> String:
	var lines: Array[String] = []
	for i in range(_action_history.size() - 1, -1, -1):
		if lines.size() >= maxi(1, limit):
			break
		var d: Dictionary = _action_history[i]
		if String(d.get("aid", "")) != String(aid):
			continue
		lines.append(String(d.get("label", "")))
	lines.reverse()
	return "\n".join(lines)


## 当前行动者的显示名；没有对局 / 无行动者时返回空串。
func _turn_now_text() -> String:
	if game == null:
		return ""
	var p := game.current_actor()
	return "" if p.is_empty() else _display_name(p)


# ==================== 关闭 ====================

func _close_view() -> void:
	_closed = true
	_busy = false
	_chat_busy = false
	_chat_queue.clear()
	visible = false
	closed.emit()


## 从桌宠菜单再次打开：恢复隐藏的棋盘，并按当前回合继续（AI 回合会重新跑）。
func reopen() -> void:
	_closed = false
	visible = true
	if game == null:
		return
	_refresh_all()
	call_deferred("_begin_turn")

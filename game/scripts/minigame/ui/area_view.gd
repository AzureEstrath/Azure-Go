class_name AreaView
extends Control
## 舱外牌区 · 潜水遥测条：四边常显，每条显示「该玩家自己的个人牌区」。
## 舱内时人物在中央泊位画待命环；出舱后标记沿「中央泊位＋左右各 3 格」移动；
## 同层玩家的牌区首尾相接成环，走到端头即进入邻位玩家的牌区（可抢牌）。
## 卡面、泊位、氧位、当前格全部用仪器化图形语言绘制；正面牌可点击查看详情。

signal card_inspected(kind: String, card: Dictionary)

const PAD := 8.0
const GAP := 8.0
const CARD_W := 74.0
const CARD_H := 36.0
const HEAD_H := 32.0
const HEAD_V := 58.0
## 横排牌区整行高度（头部＋1 行卡面＋端头提示行）；main.gd 用它给上下牌区行容器定高。
const ROW_H := HEAD_H + CARD_H + 17.0

var state: GameState = null
var owner_player: Dictionary = {}
var vertical := false
var _font: Font = null
var _mono: Font = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	_font = UITheme.body_font()
	_mono = UITheme.mono_font()
	refresh()


func set_data(st: GameState, p: Dictionary) -> void:
	state = st
	owner_player = p
	refresh()


func _expect_cells() -> int:
	if owner_player.is_empty():
		return 1
	return Rules.SHARED_AREA_LEN


func _is_outside() -> bool:
	return not owner_player.is_empty() and bool(owner_player.get("outside", false))


## 四边牌区各自固定显示「该玩家自己的牌区」；层随牌区走（潜艇换层时牌区随之迁移）。
## 同层玩家的牌区首尾相接成一个环：两端可以走进别人的牌区抢牌，主人的中央泊位才可收舱。
func _view_area() -> Dictionary:
	if state == null or owner_player.is_empty():
		return {}
	return state.areas.get(int(owner_player["id"]), {})


func _view_layer() -> String:
	var area := _view_area()
	if area.is_empty():
		return ""
	return String(area.get("layer", ""))


func refresh() -> void:
	var n := _expect_cells()
	var has_area := not _view_area().is_empty()
	if vertical:
		# 竖排读数条需要比卡面多留 20px，否则 O2／位置读数会顶到面板边缘。
		custom_minimum_size = Vector2(PAD * 2.0 + CARD_W + 20.0,
			(HEAD_V + float(n) * (CARD_H + GAP) - GAP + 12.0) if has_area else HEAD_V)
		size_flags_horizontal = Control.SIZE_FILL
		size_flags_vertical = Control.SIZE_FILL
	else:
		custom_minimum_size = Vector2(
			(PAD * 2.0 + float(n) * (CARD_W + GAP) - GAP) if has_area else 0.0,
			ROW_H if has_area else HEAD_H)
		size_flags_horizontal = Control.SIZE_SHRINK_CENTER if has_area else Control.SIZE_EXPAND_FILL
		size_flags_vertical = Control.SIZE_FILL
	queue_redraw()


func _draw() -> void:
	if _font == null:
		_font = UITheme.body_font()
		_mono = UITheme.mono_font()
	if state == null or owner_player.is_empty():
		return
	var outside := _is_outside()
	var content_h := custom_minimum_size.y
	var accent: Color = UITheme.SCI if String(owner_player["faction"]) == "sci" else UITheme.PIRATE
	var active := int(owner_player["id"]) == state.current_player_id and not state.phase_over
	# 面板底与发丝边（只覆盖实际内容高度，避免整列大黑块）
	draw_rect(Rect2(0.0, 0.0, size.x, content_h), Color(UITheme.HULL, 0.72), true)
	draw_line(Vector2(0.0, content_h - 1.0), Vector2(size.x, content_h - 1.0),
		Color(UITheme.HAIR, 0.9), 1.0)
	draw_rect(Rect2(0.0, 0.0, 3.0, content_h), accent, true)
	if active:
		draw_rect(Rect2(0.0, 0.0, size.x, content_h), Color(UITheme.CYAN, 0.35), false, 1.0)
		draw_rect(Rect2(0.0, 0.0, 3.0, content_h), UITheme.CYAN, true)

	if vertical:
		_draw_header_v(outside, accent, active)
	else:
		_draw_header_h(outside, accent, active)

	# 四个牌区常显：每条固定画该玩家自己的牌区。舱内时主人标记停在中央泊位待命；
	# 出舱后按 out_pos 移动；走进别人牌区时，访客标记也会画在对方这条牌区的对应格上。
	var area := _view_area()
	if area.is_empty():
		return
	var cells: Array = area["cells"]
	var center := int(area["center"])
	var marks := _marks_in()
	var n := maxi(_expect_cells(), cells.size())
	if vertical:
		var cx := (size.x - CARD_W) * 0.5
		var y := HEAD_V
		draw_line(Vector2(cx - 10.0, HEAD_V - 1.0), Vector2(cx + CARD_W + 10.0, HEAD_V - 1.0),
			Color(UITheme.HAIR, 0.9), 1.0)
		for i in range(n):
			_draw_card(Rect2(cx, y, CARD_W, CARD_H), i, cells, marks, center, outside, accent)
			y += CARD_H + GAP
		_draw_edge_hint_v()
	else:
		draw_line(Vector2(PAD, HEAD_H - 1.0), Vector2(size.x - PAD, HEAD_H - 1.0),
			Color(UITheme.HAIR, 0.9), 1.0)
		for i in range(n):
			_draw_card(Rect2(PAD + float(i) * (CARD_W + GAP), HEAD_H, CARD_W, CARD_H),
				i, cells, marks, center, outside, accent)
		_draw_edge_hint_h()


## 当前站在这条牌区里的所有玩家：牌位下标 → 玩家（含访客）
func _marks_in() -> Dictionary:
	var out := {}
	if state == null or owner_player.is_empty():
		return out
	var area_id := int(owner_player["id"])
	for q in state.players:
		if not bool(q["outside"]):
			continue
		if int(q.get("area_owner", -1)) != area_id:
			continue
		var idx := int(q["out_pos"])
		if not out.has(idx):
			out[idx] = []
		(out[idx] as Array).append(q)
	return out


# ==================== 头部读数 ====================

func _draw_header_h(outside: bool, accent: Color, active: bool) -> void:
	var p := owner_player
	var tag := "AI" if bool(p["is_ai"]) else "真人"
	var o2_max := int(p["o2_max"])
	var o2 := int(p["o2"])
	var sub_name := String(Rules.SUBMERSIBLES[String(p["sub"])]["name"])
	var x := PAD + 6.0
	var right := size.x - 10.0
	var compact := size.x < 900.0
	draw_string(_mono, Vector2(x, 14.0), "%02d" % (int(p["id"]) + 1),
		HORIZONTAL_ALIGNMENT_LEFT, -1, 9, UITheme.FAINT)
	draw_string(_font, Vector2(x + 20.0, 15.0), String(p["name"]),
		HORIZONTAL_ALIGNMENT_LEFT, -1, 13, UITheme.INK)
	var name_w := _font.get_string_size(String(p["name"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	var meta := "· %s · %s" % [String(p["role"]), tag]
	if not compact:
		meta = "· %s · %s · %s" % [String(p["role"]), tag, sub_name]
	draw_string(_font, Vector2(x + 24.0 + name_w, 14.0), meta,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 9, UITheme.MUTED)

	if compact:
		# 窄幅（出舱）：第一行只留身份＋O2，第二行位置＋载位/随身/分析轨
		var o2_text := "O2 " + UITheme.pips(o2_max, o2)
		var o2_w := _mono.get_string_size(o2_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
		draw_string(_mono, Vector2(right - o2_w, 14.0), o2_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 9,
			UITheme.CYAN if o2 > 1 else UITheme.CORAL)
		if active:
			draw_circle(Vector2(size.x - 5.0, 5.0), 2.0, UITheme.CYAN)
		var place := ""
		var place_col := UITheme.MUTED
		if outside:
			place = "%s · %s" % [_view_layer(), _wing_text(p)]
			place_col = UITheme.CYAN
		else:
			place = "%s · 舱内待命" % _view_layer()
		var samples := "载 %d/%d · 随身 %d · 轨 %d" % [
			state.occupied(p), state.capacity(p), (p["carried"] as Array).size(), (p["track"] as Array).size()]
		var s_w := _mono.get_string_size(samples, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
		var s_x := right - s_w
		draw_string(_mono, Vector2(s_x, 28.0), samples,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 9, UITheme.FAINT)
		draw_string(_mono, Vector2(x, 28.0), _fit_text(place, _mono, 9, s_x - 10.0 - x),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 9, place_col)
		return

	if active:
		draw_colored_polygon(PackedVector2Array([
			Vector2(size.x - 13.0, 0.0), Vector2(size.x, 0.0), Vector2(size.x, 13.0)]),
			Color(UITheme.CYAN, 0.8))
	# 右侧：氧位与载位
	draw_string(_mono, Vector2(right - 168.0, 14.0), "O2", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, UITheme.FAINT)
	draw_string(_mono, Vector2(right - 148.0, 14.0), UITheme.pips(o2_max, o2),
		HORIZONTAL_ALIGNMENT_LEFT, -1, 10, UITheme.CYAN if o2 > 1 else UITheme.CORAL)
	draw_string(_mono, Vector2(right - 58.0, 14.0), "载 %d/%d" % [
		state.occupied(p), state.capacity(p)], HORIZONTAL_ALIGNMENT_LEFT, -1, 9, UITheme.MUTED)
	# 第二行：位置／随身／分析轨
	var place := "%s · 舱内待命" % _view_layer()
	var place_col := UITheme.MUTED
	if outside:
		place = "%s · %s" % [_view_layer(), _wing_text(p)]
		place_col = UITheme.CYAN
	var samples := "随身 %d｜分析轨 %d　%s" % [
		(p["carried"] as Array).size(), (p["track"] as Array).size(), _names_of(p["carried"], 2)]
	var samples_text := _clip(samples, 36)
	var sm_w := _font.get_string_size(samples_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
	var sm_x := right - sm_w
	draw_string(_font, Vector2(sm_x, 28.0), samples_text,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 9, UITheme.FAINT)
	draw_string(_mono, Vector2(x, 28.0), _fit_text(place, _mono, 9, sm_x - 12.0 - x),
		HORIZONTAL_ALIGNMENT_LEFT, -1, 9, place_col)


func _draw_header_v(outside: bool, accent: Color, active: bool) -> void:
	var p := owner_player
	var tag := "AI" if bool(p["is_ai"]) else "真人"
	var x := PAD + 4.0
	draw_string(_mono, Vector2(x, 13.0), "%02d" % (int(p["id"]) + 1),
		HORIZONTAL_ALIGNMENT_LEFT, -1, 8, UITheme.FAINT)
	draw_string(_font, Vector2(x + 16.0, 15.0), _clip(String(p["name"]), 6),
		HORIZONTAL_ALIGNMENT_LEFT, -1, 11, UITheme.INK)
	draw_string(_font, Vector2(x, 28.0), "%s · %s" % [
		tag, _clip(String(Rules.SUBMERSIBLES[String(p["sub"])]["name"]), 5)],
		HORIZONTAL_ALIGNMENT_LEFT, -1, 9, UITheme.MUTED)
	var o2_text := "O2 " + UITheme.pips(int(p["o2_max"]), int(p["o2"]))
	draw_string(_mono, Vector2(x, 42.0), o2_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 8,
		UITheme.CYAN if int(p["o2"]) > 1 else UITheme.CORAL)
	var place := "载 %d/%d · 舱内" % [state.occupied(p), state.capacity(p)]
	var place_col := UITheme.MUTED
	if outside:
		place = "%s · %s" % [_view_layer(), _wing_text(p)]
		place_col = UITheme.CYAN
	else:
		place = "%s · 舱内" % _view_layer()
	draw_string(_mono, Vector2(x, 53.0), _fit_text(place, _mono, 8, size.x - x - 4.0),
		HORIZONTAL_ALIGNMENT_LEFT, -1, 8, place_col)
	if active:
		draw_circle(Vector2(size.x - 7.0, 9.0), 2.5, UITheme.CYAN)


func _wing_text(p: Dictionary) -> String:
	var area := state.area_of(p)
	if area.is_empty():
		return ""
	var center := int(area["center"])
	var pos := int(p["out_pos"])
	var text := ""
	if pos == center:
		text = "中央泊位"
	elif pos < center:
		text = "左舷 %d/%d" % [center - pos, center]
	else:
		text = "右舷 %d/%d" % [pos - center, Rules.SHARED_AREA_WING]
	# 站在别人的牌区里：标出主人，避免与自己的读数条混淆
	var area_id := int(p.get("area_owner", int(p["id"])))
	if area_id != int(p["id"]):
		text += " · %s 牌区" % String(state.player(area_id).get("name", ""))
	return text


# ==================== 卡面 ====================

func _draw_card(rect: Rect2, idx: int, cells: Array, marks: Dictionary, center: int,
		outside: bool, marker_col: Color) -> void:
	if idx == center:
		_draw_berth(rect)
	elif idx >= cells.size() or cells[idx] == null:
		_draw_empty(rect)
	else:
		var cell: Dictionary = cells[idx]
		if bool(cell["revealed"]) or bool(cell["face_up"]):
			_draw_front(rect, cell["card"])
		else:
			_draw_back(rect, idx)
	var here: Array = marks.get(idx, [])
	var self_here := false
	for q in here:
		if int(q["id"]) == int(owner_player["id"]):
			self_here = true
	# 有人站立的格整格高亮：半透明填充＋2px 亮边，一眼定位角色在牌区的哪一格
	if not here.is_empty():
		var hi: Color = UITheme.CYAN if self_here else (
			UITheme.SCI if String((here[0] as Dictionary)["faction"]) == "sci" else UITheme.PIRATE)
		draw_rect(rect, Color(hi, 0.16), true)
		draw_rect(rect.grow(1.0), Color(hi, 0.95), false, 2.0)
	# 舱内：主人潜艇泊在中央泊位待命（访客标记照常绘制）
	if idx == center and not outside:
		var dot := Vector2(rect.position.x + rect.size.x * 0.5, rect.position.y + 13.0)
		draw_arc(dot, 7.5, 0.0, TAU, 24, Color(marker_col, 0.85), 1.5, true)
		draw_circle(dot, 1.8, marker_col)
	for j in range(here.size()):
		var q: Dictionary = here[j]
		var is_self := int(q["id"]) == int(owner_player["id"])
		var col: Color = UITheme.CYAN if is_self else (
			UITheme.SCI if String(q["faction"]) == "sci" else UITheme.PIRATE)
		_draw_pos_marker(rect, col, j, here.size(), is_self)


func _draw_berth(rect: Rect2) -> void:
	draw_rect(rect, Color(0.90, 0.94, 0.92, 0.90), true)
	_draw_hatch(rect.grow(-1.0), Color(0.55, 0.95, 0.95, 0.055), 9.0)
	draw_rect(rect, Color(UITheme.HAIR_HI, 0.9), false, 1.0)
	draw_line(Vector2(rect.position.x + rect.size.x * 0.5, rect.position.y + 4.0),
		Vector2(rect.position.x + rect.size.x * 0.5, rect.position.y + rect.size.y - 5.0),
		Color(UITheme.CYAN, 0.35), 1.0)
	draw_circle(Vector2(rect.position.x + rect.size.x * 0.5, rect.position.y + 13.0), 4.0,
		Color(UITheme.CYAN, 0.70))
	draw_circle(Vector2(rect.position.x + rect.size.x * 0.5, rect.position.y + 13.0), 1.5,
		Color(0.02, 0.10, 0.12))
	draw_string(_font, Vector2(rect.position.x + 4.0, rect.position.y + 25.0), "泊位",
		HORIZONTAL_ALIGNMENT_CENTER, rect.size.x - 8.0, 9, Color(UITheme.INK, 0.92))
	draw_string(_mono, Vector2(rect.position.x + 4.0, rect.position.y + 33.0), "CENTER · 回舱",
		HORIZONTAL_ALIGNMENT_CENTER, rect.size.x - 8.0, 7, UITheme.MUTED)


func _draw_empty(rect: Rect2) -> void:
	_dashed_rect(rect.grow(-0.5), Color(UITheme.FAINT, 0.5), 4.0, 4.0, 1.0)
	draw_string(_mono, Vector2(rect.position.x, rect.position.y + rect.size.y * 0.60),
		"—", HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 10, Color(UITheme.FAINT, 0.8))


func _draw_back(rect: Rect2, idx: int) -> void:
	draw_rect(rect, Color(0.86, 0.91, 0.89, 0.90), true)
	draw_rect(rect, Color(UITheme.HAIR, 0.9), false, 1.0)
	# 声呐同心弧纹样
	var origin := Vector2(rect.position.x + rect.size.x * 0.5, rect.position.y + rect.size.y * 0.58)
	for i in range(3):
		draw_arc(origin, 5.0 + float(i) * 4.0, -PI * 0.9, PI * 0.9, 20,
			Color(0.45, 0.88, 0.86, 0.10 + 0.04 * float(i)), 1.0, true)
	draw_circle(origin, 1.4, Color(UITheme.CYAN, 0.45))
	draw_string(_mono, Vector2(rect.position.x + 4.0, rect.position.y + 10.0), "??",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color(UITheme.FAINT, 0.8))
	draw_string(_mono, Vector2(rect.position.x, rect.position.y + rect.size.y - 4.0),
		"MAR-07", HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 6, Color(UITheme.FAINT, 0.55))


func _draw_front(rect: Rect2, card: Dictionary) -> void:
	var kind := String(card.get("kind", "creature"))
	var bg := Color(0.84, 0.90, 0.88, 0.90)
	var strip := UITheme.SCI
	var tag := "BIO"
	if kind == "event":
		bg = Color(0.93, 0.88, 0.76, 0.90)
		strip = UITheme.PIRATE
		tag = "EVT"
	elif kind == "question":
		bg = Color(0.86, 0.93, 0.88, 0.90)
		strip = UITheme.CYAN
		tag = "QST"
	draw_rect(rect, bg, true)
	draw_rect(Rect2(rect.position, Vector2(rect.size.x, 3.0)), strip, true)
	draw_rect(rect, Color(strip, 0.35), false, 1.0)
	draw_string(_mono, Vector2(rect.position.x + 5.0, rect.position.y + 12.0), tag,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color(strip, 0.95))
	if bool(card.get("star", false)):
		draw_string(_font, Vector2(rect.position.x + rect.size.x - 12.0, rect.position.y + 12.0), "★",
			HORIZONTAL_ALIGNMENT_LEFT, -1, 8, UITheme.AMBER)
	var nm := String(card.get("name", card.get("q", "?")))
	draw_string(_font, Vector2(rect.position.x + 5.0, rect.position.y + 23.0), _clip(nm, 6),
		HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(UITheme.INK, 0.95))
	if kind == "creature":
		draw_string(_mono, Vector2(rect.position.x + 5.0, rect.position.y + 33.0),
			"S%d E%d Z%d  A%d" % [int(card.get("sci", 0)), int(card.get("eco", 0)),
			int(card.get("size", 0)), int(card.get("analysis", 0))],
			HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color(UITheme.INK, 0.55))
	else:
		draw_string(_mono, Vector2(rect.position.x + 5.0, rect.position.y + 33.0),
			"CLICK · 查看", HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color(UITheme.INK, 0.45))


## 玩家位置标记：实心圆＋深色描边＋光晕，压在格子上半部；自己额外加一圈亮环与白芯。
## 同格多人时按 15px 水平错开，避免重叠看不清。
func _draw_pos_marker(rect: Rect2, col: Color, slot: int = 0, total: int = 1, is_self := false) -> void:
	var cx := rect.position.x + rect.size.x * 0.5
	if total > 1:
		cx += (float(slot) - float(total - 1) * 0.5) * 15.0
	var cy := rect.position.y + 9.0
	draw_circle(Vector2(cx, cy), 10.0, Color(col, 0.20))
	draw_circle(Vector2(cx, cy), 6.0, Color(0.02, 0.09, 0.12, 0.95))
	draw_circle(Vector2(cx, cy), 4.6, col)
	if is_self:
		draw_arc(Vector2(cx, cy), 8.0, 0.0, TAU, 24, Color(col, 0.95), 1.6, true)
		draw_circle(Vector2(cx, cy), 1.5, Color(1, 1, 1, 0.95))
	else:
		draw_circle(Vector2(cx, cy), 1.5, Color(0.02, 0.09, 0.12, 0.9))


## 同层牌区环上的左右邻位（-1＝尽头）
func _neighbors() -> Vector2i:
	var area := _view_area()
	if area.is_empty() or state == null:
		return Vector2i(-1, -1)
	var owner_id := int(area.get("owner", int(owner_player["id"])))
	var layer := String(area.get("layer", ""))
	return Vector2i(state.area_neighbor(owner_id, layer, -1),
		state.area_neighbor(owner_id, layer, 1))


## 环提示文案：两端接的是同层哪位玩家的牌区；该层只有这一条时标注尽头
func _ring_hint_text() -> String:
	var nb := _neighbors()
	var prev_name := "" if nb.x < 0 else String(state.player(nb.x).get("name", ""))
	var next_name := "" if nb.y < 0 else String(state.player(nb.y).get("name", ""))
	if prev_name == "" and next_name == "":
		return "本层仅此牌区 · 两端尽头"
	if prev_name == "":
		return "%s →" % next_name
	if next_name == "":
		return "← %s" % prev_name
	return "← %s ｜ %s →" % [prev_name, next_name]


## 横排：两端画箭头指向相邻玩家的牌区（尽头则不画），底部写出邻位主人
func _draw_edge_hint_h() -> void:
	var nb := _neighbors()
	var y := HEAD_H + CARD_H * 0.5
	var col := Color(UITheme.CYAN, 0.55)
	if nb.x >= 0:
		draw_colored_polygon(PackedVector2Array([
			Vector2(6.0, y - 4.0), Vector2(1.0, y), Vector2(6.0, y + 4.0)]), col)
	if nb.y >= 0:
		draw_colored_polygon(PackedVector2Array([
			Vector2(size.x - 6.0, y - 4.0), Vector2(size.x - 1.0, y), Vector2(size.x - 6.0, y + 4.0)]), col)
	var text := _ring_hint_text()
	if text == "":
		return
	var fitted := _fit_text(text, _mono, 7, size.x - PAD * 2.0)
	var w := _mono.get_string_size(fitted, HORIZONTAL_ALIGNMENT_LEFT, -1, 7).x
	draw_string(_mono, Vector2((size.x - w) * 0.5, HEAD_H + CARD_H + 12.0), fitted,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color(UITheme.CYAN, 0.62))


func _draw_edge_hint_v() -> void:
	var nb := _neighbors()
	var n := _expect_cells()
	var cx := (size.x - CARD_W) * 0.5 + CARD_W * 0.5
	var col := Color(UITheme.CYAN, 0.55)
	if nb.x >= 0:
		draw_colored_polygon(PackedVector2Array([
			Vector2(cx - 4.0, HEAD_V - 4.0), Vector2(cx + 4.0, HEAD_V - 4.0),
			Vector2(cx, HEAD_V - 9.0)]), col)
	if nb.y >= 0:
		var ye := HEAD_V + float(n) * (CARD_H + GAP) - GAP + 3.0
		draw_colored_polygon(PackedVector2Array([
			Vector2(cx - 4.0, ye), Vector2(cx + 4.0, ye), Vector2(cx, ye + 5.0)]), col)
	var text := _ring_hint_text()
	var y := HEAD_V + float(n) * (CARD_H + GAP) - GAP + 10.0
	draw_string(_mono, Vector2(2.0, y), _fit_text(text, _mono, 7, size.x - 4.0),
		HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color(UITheme.CYAN, 0.62))


# ==================== 文本 ====================

func _pos_text(p: Dictionary) -> String:
	var cell: Vector2i = p["pos"]
	if MapModel.is_sea(cell):
		return MapModel.sea_label(cell)
	return "%s R%d·C%d" % [MapModel.layer_of(cell), cell.x, cell.y]


func _names_of(arr: Array, maxn: int = 2) -> String:
	if arr.is_empty():
		return "—"
	var parts: Array = []
	for i in range(mini(arr.size(), maxn)):
		parts.append(String(arr[i]["name"]))
	if arr.size() > maxn:
		parts.append("…")
	return "、".join(parts)


func _clip(text: String, n: int) -> String:
	return text if text.length() <= n else text.substr(0, n - 1) + "…"


## 按像素宽度截断，避免竖排读数条／窄幅横排在面板边缘被硬裁。
func _fit_text(text: String, font: Font, size_px: int, max_w: float) -> String:
	if max_w <= 0.0:
		return ""
	if font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x <= max_w:
		return text
	var s := text
	while s.length() > 1:
		s = s.substr(0, s.length() - 1)
		if font.get_string_size(s + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x <= max_w:
			return s + "…"
	return "…"


# ==================== 命中 ====================

func _cell_rect_for(idx: int) -> Rect2:
	if vertical:
		return Rect2((size.x - CARD_W) * 0.5, HEAD_V + float(idx) * (CARD_H + GAP), CARD_W, CARD_H)
	return Rect2(PAD + float(idx) * (CARD_W + GAP), HEAD_H, CARD_W, CARD_H)


func _gui_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if not mb.pressed or mb.button_index != MOUSE_BUTTON_LEFT:
		return
	if state == null or owner_player.is_empty():
		return
	var area := _view_area()
	if area.is_empty():
		return
	var cells: Array = area["cells"]
	var center := int(area["center"])
	var n := maxi(_expect_cells(), cells.size())
	for i in range(n):
		if i == center:
			continue
		if _cell_rect_for(i).has_point(mb.position) and i < cells.size():
			var cell = cells[i]
			if cell != null and (bool(cell["revealed"]) or bool(cell["face_up"])):
				var card: Dictionary = cell["card"]
				card_inspected.emit(String(card.get("kind", "creature")), (card as Dictionary).duplicate(true))
			return


# ==================== 绘制辅助 ====================

func _draw_hatch(rect: Rect2, color: Color, step: float) -> void:
	var x := rect.position.x - rect.size.y
	while x < rect.end.x:
		var x0 := maxf(x, rect.position.x)
		var x1 := minf(x + rect.size.y, rect.end.x)
		if x1 > x0:
			draw_line(Vector2(x0, rect.position.y + (x0 - x)),
				Vector2(x1, rect.position.y + (x1 - x)), color, 1.0)
		x += step


func _dashed_rect(rect: Rect2, color: Color, dash: float, gap: float, width: float) -> void:
	var step := dash + gap
	var x := rect.position.x
	while x < rect.end.x:
		draw_line(Vector2(x, rect.position.y), Vector2(minf(x + dash, rect.end.x), rect.position.y), color, width)
		draw_line(Vector2(x, rect.end.y), Vector2(minf(x + dash, rect.end.x), rect.end.y), color, width)
		x += step
	var y := rect.position.y
	while y < rect.end.y:
		draw_line(Vector2(rect.position.x, y), Vector2(rect.position.x, minf(y + dash, rect.end.y)), color, width)
		draw_line(Vector2(rect.end.x, y), Vector2(rect.end.x, minf(y + dash, rect.end.y)), color, width)
		y += step

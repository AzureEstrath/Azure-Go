class_name PublicLedger
extends Control
## 个人牌区 · 公开样本台：把每位玩家的随身样本与分析轨样本陈列在全桌可见的读数行。
## 位于下牌区右侧、底部指挥台上方；样本名可点击打开 CardDetail 档案。

signal card_inspected(kind: String, card: Dictionary)

const PANEL_W := 438.0
const PANEL_H := 76.0
const HEAD_H := 18.0
const BOTTOM_PAD := 4.0
const SAMPLE_X := 108.0
const ZONE_GAP := 13.0

var state: GameState = null
var _font: Font = null
var _mono: Font = null
var _hits: Array = []
var _hover := -1


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	_font = UITheme.body_font()
	_mono = UITheme.mono_font()
	mouse_default_cursor_shape = Control.CURSOR_ARROW
	mouse_exited.connect(_clear_hover)
	refresh()


func set_data(st: GameState) -> void:
	state = st
	refresh()


func desired_height() -> float:
	return PANEL_H


func refresh() -> void:
	_hover = -1
	mouse_default_cursor_shape = Control.CURSOR_ARROW
	custom_minimum_size = Vector2(PANEL_W, desired_height())
	tooltip_text = _build_tooltip()
	queue_redraw()


func _build_tooltip() -> String:
	if state == null:
		return ""
	var lines := ["个人牌区 · 全桌公开（点击可见样本查看档案）"]
	for i in range(state.players.size()):
		var p: Dictionary = state.players[i]
		var carry := _all_names(p["carried"], false)
		var track := _all_names(p["track"], true)
		lines.append("%02d %s｜随身 %d：%s｜分析轨 %d：%s" % [
			i + 1, String(p["name"]),
			(p["carried"] as Array).size(), carry,
			(p["track"] as Array).size(), track])
	return "\n".join(lines)


func _all_names(arr: Array, with_remain: bool) -> String:
	if arr.is_empty():
		return "—"
	var out: Array = []
	for s in arr:
		var nm := String(s["name"])
		if bool(s.get("star", false)):
			nm += "★"
		if with_remain:
			nm += "(%d)" % int(s["remaining"])
		out.append(nm)
	return "、".join(out)


func _draw() -> void:
	if _font == null:
		_font = UITheme.body_font()
		_mono = UITheme.mono_font()
	_hits.clear()
	if state == null:
		return

	var w := size.x
	var h := size.y
	draw_rect(Rect2(0.0, 0.0, w, h), Color(1, 1, 1, 0.55), true)
	draw_rect(Rect2(0.0, 0.0, w, h), Color(UITheme.HAIR, 0.95), false, 1.0)
	draw_rect(Rect2(0.0, 0.0, w, 2.0), Color(UITheme.CYAN, 0.55), true)
	draw_rect(Rect2(0.0, 0.0, 3.0, h), Color(UITheme.CYAN, 0.75), true)

	_draw_header(w)
	for i in range(state.players.size()):
		_draw_player_row(state.players[i], i, w, h)

	if _hover >= 0 and _hover < _hits.size():
		var hit: Dictionary = _hits[_hover]
		var rect: Rect2 = hit["rect"]
		draw_rect(rect.grow_individual(1.0, 0.0, 1.0, 0.0), Color(UITheme.CYAN, 0.09), true)
		draw_line(Vector2(rect.position.x, rect.end.y - 1.0),
			Vector2(rect.end.x, rect.end.y - 1.0), Color(UITheme.CYAN, 0.9), 1.0)


func _row_y(i: int, h: float) -> float:
	var n := maxi(1, state.players.size())
	var step := 22.0 if n == 2 else (16.0 if n == 3 else 14.0)
	var block := 13.0 + float(n - 1) * step
	var top := HEAD_H + 2.0 + maxf(0.0, (h - HEAD_H - 2.0 - BOTTOM_PAD - block) * 0.5)
	return top + 10.0 + float(i) * step


func _draw_header(w: float) -> void:
	draw_string(_mono, Vector2(10.0, 14.0), "PUBLIC HOLD", HORIZONTAL_ALIGNMENT_LEFT,
		-1, 9, UITheme.CYAN)
	var tw := _mono.get_string_size("PUBLIC HOLD", HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
	draw_string(_font, Vector2(14.0 + tw, 14.0), "个人牌区", HORIZONTAL_ALIGNMENT_LEFT,
		-1, 9, UITheme.MUTED)
	var right := "全桌公开 · 点击样本"
	var rw := _mono.get_string_size(right, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x
	draw_string(_mono, Vector2(w - 9.0 - rw, 14.0), right, HORIZONTAL_ALIGNMENT_LEFT,
		-1, 8, UITheme.FAINT)
	draw_line(Vector2(9.0, HEAD_H - 1.0), Vector2(w - 9.0, HEAD_H - 1.0),
		Color(UITheme.HAIR, 0.9), 1.0)


func _draw_player_row(p: Dictionary, i: int, w: float, h: float) -> void:
	var sci := String(p["faction"]) == "sci"
	var col := UITheme.SCI if sci else UITheme.PIRATE
	var active := int(p["id"]) == state.current_player_id and not state.phase_over
	var y := _row_y(i, h)
	var right := w - 9.0

	if active:
		draw_rect(Rect2(5.0, y - 10.0, w - 10.0, 13.0), Color(UITheme.CYAN, 0.07), true)
		col = UITheme.CYAN
	draw_rect(Rect2(7.0, y - 9.0, 2.0, 12.0), col, true)
	draw_string(_mono, Vector2(13.0, y), "%02d" % (i + 1), HORIZONTAL_ALIGNMENT_LEFT,
		-1, 8, UITheme.FAINT)
	var load_text := "载 %d/%d" % [state.occupied(p), state.capacity(p)]
	var load_w := _mono.get_string_size(load_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x
	var load_x := SAMPLE_X - 7.0 - load_w
	draw_string(_font, Vector2(28.0, y),
		_fit_text(String(p["name"]), _font, 10, load_x - 33.0),
		HORIZONTAL_ALIGNMENT_LEFT, -1, 10, UITheme.INK)
	draw_string(_mono, Vector2(load_x, y), load_text,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 8, UITheme.FAINT)

	var total_w := right - SAMPLE_X
	var zone_w := maxf(56.0, (total_w - ZONE_GAP) * 0.5)
	var split := SAMPLE_X + zone_w
	draw_line(Vector2(split + 6.0, y - 10.0), Vector2(split + 6.0, y + 3.0),
		Color(UITheme.HAIR, 0.75), 1.0)
	_draw_category(p, i, "carried", SAMPLE_X, y, split)
	_draw_category(p, i, "track", split + ZONE_GAP, y, right)


func _draw_category(p: Dictionary, pid: int, kind: String, x: float, y: float, limit: float) -> void:
	var arr: Array = p[kind]
	var label := "随身" if kind == "carried" else "轨"
	var label_col := UITheme.MUTED if kind == "carried" else UITheme.AMBER
	draw_string(_mono, Vector2(x, y), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, label_col)
	var cnt := str(arr.size())
	var cw := _mono.get_string_size(cnt, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x
	draw_string(_mono, Vector2(x + 18.0, y), cnt, HORIZONTAL_ALIGNMENT_LEFT, -1, 8,
		UITheme.FAINT)
	var cursor := x + 25.0 + cw
	if arr.is_empty():
		draw_string(_mono, Vector2(cursor, y), "—", HORIZONTAL_ALIGNMENT_LEFT, -1, 8,
			UITheme.FAINT)
		return

	for i in range(arr.size()):
		var s: Dictionary = arr[i]
		var nm := String(s["name"])
		var suffix := ""
		if kind == "track":
			suffix = "(%d)" % int(s["remaining"])
		var star := bool(s.get("star", false))
		var name_w := _font.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
		var suffix_w := _mono.get_string_size(suffix, HORIZONTAL_ALIGNMENT_LEFT, -1, 7).x
		var star_w := 0.0
		if star:
			star_w = _font.get_string_size("★", HORIZONTAL_ALIGNMENT_LEFT, -1, 7).x + 1.0
		var sep_w := 0.0
		if i > 0:
			sep_w = _font.get_string_size("·", HORIZONTAL_ALIGNMENT_LEFT, -1, 7).x + 4.0
		var chip_w := sep_w + name_w + star_w + suffix_w
		if cursor + chip_w > limit:
			# 第一件仍然放不下时按像素截断；后续样本用总数与 tooltip 兜底。
			if i == 0:
				var avail := limit - cursor - star_w - suffix_w
				if avail >= 12.0:
					nm = _fit_text(nm, _font, 9, avail)
					name_w = _font.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
					chip_w = name_w + star_w + suffix_w
				else:
					chip_w = -1.0
			if chip_w < 0.0 or cursor + chip_w > limit:
				break
		if i > 0:
			draw_string(_font, Vector2(cursor, y), "·", HORIZONTAL_ALIGNMENT_LEFT, -1, 7,
				Color(UITheme.FAINT, 0.8))
			cursor += sep_w
		draw_string(_font, Vector2(cursor, y), nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 9,
			UITheme.INK)
		var hit_x := cursor
		cursor += name_w
		if star:
			draw_string(_font, Vector2(cursor, y), "★", HORIZONTAL_ALIGNMENT_LEFT, -1, 7,
				UITheme.AMBER)
			cursor += star_w
		if suffix != "":
			draw_string(_mono, Vector2(cursor, y), suffix, HORIZONTAL_ALIGNMENT_LEFT, -1, 7,
				UITheme.FAINT)
			cursor += suffix_w
		_hits.append({
			"rect": Rect2(hit_x, y - 10.0, cursor - hit_x + 1.0, 13.0),
			"pid": pid, "kind": kind, "idx": i,
		})
		cursor += 5.0

	var hidden := arr.size() - _shown_count(pid, kind, arr.size())
	if hidden > 0:
		var plus := "+%d" % hidden
		var pw := _mono.get_string_size(plus, HORIZONTAL_ALIGNMENT_LEFT, -1, 7).x
		if cursor + pw <= limit:
			draw_string(_mono, Vector2(cursor, y), plus, HORIZONTAL_ALIGNMENT_LEFT, -1, 7,
				UITheme.MUTED)


func _shown_count(pid: int, kind: String, total: int) -> int:
	var n := 0
	for hit in _hits:
		# 当前行只统计同一玩家的同类样本；hit 列表同时存放所有玩家与两类样本。
		if int(hit["pid"]) == pid and String(hit["kind"]) == kind:
			n += 1
	return mini(n, total)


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


func _hit_at(pos: Vector2) -> int:
	for i in range(_hits.size()):
		var hit: Dictionary = _hits[i]
		var rect: Rect2 = hit["rect"]
		if rect.has_point(pos):
			return i
	return -1


func _clear_hover() -> void:
	if _hover != -1:
		_hover = -1
		mouse_default_cursor_shape = Control.CURSOR_ARROW
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var idx := _hit_at((event as InputEventMouseMotion).position)
		if idx != _hover:
			_hover = idx
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if idx >= 0 else Control.CURSOR_ARROW
			queue_redraw()
		return
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if not mb.pressed or mb.button_index != MOUSE_BUTTON_LEFT:
		return
	var idx2 := _hit_at(mb.position)
	if idx2 < 0 or state == null:
		return
	var hit: Dictionary = _hits[idx2]
	var p := state.player(int(hit["pid"]))
	if p.is_empty():
		return
	var arr: Array = p[String(hit["kind"])]
	var i := int(hit["idx"])
	if i >= 0 and i < arr.size():
		card_inspected.emit("creature", (arr[i] as Dictionary).duplicate(true))
		accept_event()

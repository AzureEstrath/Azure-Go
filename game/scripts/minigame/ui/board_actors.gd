class_name BoardActors
extends Control
## 棋盘上的潜艇棋子层：画潜艇、玩家名、行动特效。
##
## 只负责表现，不改规则：
##   · 每艘潜艇按玩家色绘制，旁边常显玩家名（同格多人时横向错开）；
##   · 移动时平滑滑行并留下尾迹；上浮／下潜、出舱、收舱带气泡；
##   · 掠夺、干扰、布雷、道具、得分都有一次性脉冲／浮字；
##   · 当前行动者的潜艇外圈呼吸，玩家一眼能看出轮到谁。
## 由 board_game_view 在每次刷新后调用 sync()，行动后调用 play()。

const CELL_W := 72.0
const CELL_H := 36.0
const GAP := 5.0
const ROWS := 10
const COLS := 6

const PAPER := Color(0.988, 0.982, 0.962, 0.96)
const INK := Color(0.13, 0.15, 0.15)

var state: GameState = null
var display_names: Dictionary = {}
var display_colors: Dictionary = {}

var _font: Font = null
var _mono: Font = null
var _pos: Dictionary = {}        # pid -> 当前绘制位置
var _cell: Dictionary = {}       # pid -> 上一格
var _anim: Dictionary = {}       # pid -> {from, to, t, dur}
var _facing: Dictionary = {}     # pid -> 朝向单位向量
var _fx: Array = []              # 一次性特效
var _time := 0.0
var _snap := true


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = UITheme.body_font()
	_mono = UITheme.mono_font()
	set_process(true)


## 每局开始时接上状态；names / colors 以玩家 id 为键。
func setup(st: GameState, names: Dictionary, colors: Dictionary) -> void:
	state = st
	display_names = names
	display_colors = colors
	_pos.clear()
	_cell.clear()
	_anim.clear()
	_facing.clear()
	_fx.clear()
	_snap = true
	sync()


func _process(delta: float) -> void:
	_time += delta
	for pid in _anim.keys():
		var a: Dictionary = _anim[pid]
		a["t"] = minf(1.0, float(a["t"]) + delta / maxf(0.01, float(a["dur"])))
		var k: float = 1.0 - pow(1.0 - float(a["t"]), 3.0)
		_pos[pid] = (a["from"] as Vector2).lerp(a["to"], k)
		if float(a["t"]) >= 1.0:
			_anim.erase(pid)
	for i in range(_fx.size() - 1, -1, -1):
		var f: Dictionary = _fx[i]
		f["t"] = float(f["t"]) + delta
		if float(f["t"]) >= float(f["dur"]):
			_fx.remove_at(i)
	if state != null:
		queue_redraw()


## 状态刷新后同步位置：格子变了就滑过去，海表↔棋盘切换时冒气泡。
func sync() -> void:
	if state == null:
		return
	var groups := {}
	for p in state.players:
		var cell: Vector2i = p.get("pos", Vector2i.ZERO)
		if not MapModel.in_bounds(cell):
			continue
		if not groups.has(cell):
			groups[cell] = []
		(groups[cell] as Array).append(p)
	var targets := {}
	for cell in groups.keys():
		var arr: Array = groups[cell]
		var center := cell_center(cell)
		for i in range(arr.size()):
			var q: Dictionary = arr[i]
			var t := center
			if arr.size() > 1:
				t.x += (float(i) - float(arr.size() - 1) * 0.5) * 28.0
			targets[int(q["id"])] = t
	for p in state.players:
		var pid := int(p["id"])
		if not targets.has(pid):
			_pos.erase(pid)
			_cell.erase(pid)
			_anim.erase(pid)
			continue
		var target: Vector2 = targets[pid]
		var now_cell: Vector2i = p.get("pos", Vector2i.ZERO)
		if _snap or not _pos.has(pid):
			_pos[pid] = target
		else:
			var prev: Vector2 = _pos[pid]
			var old_cell: Vector2i = _cell.get(pid, now_cell)
			if old_cell != now_cell:
				var d := target - prev
				if d.length() > 0.5:
					_facing[pid] = d.normalized()
				_anim[pid] = {"from": prev, "to": target, "t": 0.0, "dur": 0.34}
				if MapModel.is_sea(old_cell) != MapModel.is_sea(now_cell):
					_bubbles(target, _color(pid))
			elif prev.distance_to(target) > 0.6:
				_anim[pid] = {"from": prev, "to": target, "t": 0.0, "dur": 0.22}
		_cell[pid] = now_cell
		if not _facing.has(pid):
			_facing[pid] = Vector2(0.0, -1.0) if String(p.get("faction", "")) == "pirate" \
				else Vector2(0.0, 1.0)
	_snap = false
	queue_redraw()


## 行动反馈：kind 与 BoardGameBrain 的动作名一致。
func play(kind: String, p: Dictionary, detail: Variant = null) -> void:
	if state == null or p.is_empty():
		return
	var pid := int(p["id"])
	var col := _color(pid)
	var cell: Vector2i = p.get("pos", Vector2i.ZERO)
	var d: Dictionary = detail if detail is Dictionary else {}
	match kind:
		"seize", "jam":
			var foe := state.player(int(d.get("foe_id", -1)))
			if not foe.is_empty():
				cell = foe.get("pos", cell)
		"marker", "sub_move":
			cell = d.get("cell", cell)
	if not MapModel.in_bounds(cell):
		return
	var at := cell_center(cell)
	var text := ""
	match kind:
		"sub_move":
			text = "潜航"
		"dock_out":
			text = "出舱"
			_bubbles(at, col)
		"outside_move":
			text = "舱外移动"
		"outside_stay":
			text = "洗牌"
		"outside_return":
			text = "收舱"
			_bubbles(at, col)
		"seize":
			text = "掠夺"
			_stamp("seize", text, at, UITheme.CORAL)
			return
		"jam":
			text = "干扰"
			_stamp("jam", text, at, UITheme.CYAN)
			return
		"marker":
			text = "布雷" if String(p.get("faction", "")) == "pirate" else "检查点"
			_stamp("marker", text, at, UITheme.AMBER)
			return
		"switch_sub":
			text = "换乘"
			_stamp("spark", text, at, col)
			return
		"use_item":
			text = "道具"
			_stamp("spark", text, at, UITheme.AMBER)
			return
		"answer":
			text = "答题"
		"sub_stay":
			text = "待命"
		"end_turn":
			return
	if text != "":
		_stamp("text", text, at, col)


## 额外浮字：得分 / 样本 / 阶段提示。
func pop_text(text: String, cell: Vector2i, color: Color, kind: String = "text") -> void:
	if state == null or text.strip_edges() == "" or not MapModel.in_bounds(cell):
		return
	_stamp(kind, text, cell_center(cell), color)


# ==================== 位置 ====================

func cell_center(cell: Vector2i) -> Vector2:
	return Vector2(
		float(cell.y - 1) * (CELL_W + GAP) + CELL_W * 0.5,
		float(cell.x - 1) * (CELL_H + GAP) + CELL_H * 0.5)


func _color(pid: int) -> Color:
	return display_colors.get(pid, UITheme.CYAN)


func _name(pid: int, p: Dictionary) -> String:
	return String(display_names.get(pid, p.get("name", "?")))


# ==================== 特效 ====================

func _stamp(kind: String, text: String, at: Vector2, color: Color) -> void:
	_fx.append({"kind": kind, "text": text, "pos": at, "t": 0.0,
		"dur": 1.1 if kind == "text" else 0.9, "color": color})
	queue_redraw()


func _bubbles(at: Vector2, color: Color) -> void:
	for i in range(5):
		_fx.append({
			"kind": "bubble", "text": "", "pos": at + Vector2(
				-10.0 + float(i) * 5.0, 4.0 + float(i % 2) * 2.0),
			"t": 0.0, "dur": 0.75, "color": color, "seed": float(i) * 0.7,
		})


# ==================== 绘制 ====================

func _draw() -> void:
	if state == null or _font == null:
		return
	_draw_markers()
	for p in state.players:
		var pid := int(p["id"])
		if not _pos.has(pid):
			continue
		_draw_sub(p, _pos[pid])
	for f in _fx:
		_draw_fx(f)
	_draw_names()


## 水雷／检查点：格子右上角的小菱形，用放置者颜色区分。
func _draw_markers() -> void:
	for r in range(1, ROWS + 1):
		for c in range(1, COLS + 1):
			var cell := Vector2i(r, c)
			var marks: Array = state.markers_at(cell)
			if marks.is_empty():
				continue
			var base := cell_center(cell) + Vector2(CELL_W * 0.5 - 8.0, -CELL_H * 0.5 + 8.0)
			for i in range(mini(marks.size(), 3)):
				var owner := int((marks[i] as Dictionary).get("owner", -1))
				var col: Color = display_colors.get(owner, UITheme.AMBER)
				var at := base + Vector2(-7.0 * float(i), 0.0)
				var pts := PackedVector2Array([
					at + Vector2(0.0, -4.0), at + Vector2(4.0, 0.0),
					at + Vector2(0.0, 4.0), at + Vector2(-4.0, 0.0)])
				draw_colored_polygon(pts, Color(col, 0.92))
				draw_polyline(PackedVector2Array([
					at + Vector2(0.0, -4.0), at + Vector2(4.0, 0.0),
					at + Vector2(0.0, 4.0), at + Vector2(-4.0, 0.0),
					at + Vector2(0.0, -4.0)]), Color(INK, 0.7), 1.0)


func _draw_sub(p: Dictionary, at: Vector2) -> void:
	var pid := int(p["id"])
	var col := _color(pid)
	var active := pid == state.current_player_id and not state.phase_over and not state.finished
	var bob := sin(_time * 2.1 + float(pid) * 1.7) * 1.1
	var c := at + Vector2(0.0, bob)
	if active:
		var r := 14.0 + sin(_time * 3.2) * 1.8
		draw_arc(c, r, 0.0, TAU, 28, Color(col, 0.42), 1.4, true)
		draw_arc(c, r + 3.0, 0.0, TAU, 28, Color(col, 0.16), 1.0, true)
	# 滑行尾迹
	if _anim.has(pid):
		var a: Dictionary = _anim[pid]
		var from: Vector2 = a["from"]
		var to: Vector2 = a["to"]
		for i in range(3):
			var k := 1.0 - float(i + 1) * 0.22
			var tp := from.lerp(to, clampf(k, 0.0, 1.0))
			draw_circle(tp, 7.0 - float(i) * 1.7, Color(col, 0.10 - float(i) * 0.025))
	var ang := (_facing.get(pid, Vector2.RIGHT) as Vector2).angle()
	# 艇体（压扁的椭圆）
	draw_set_transform(c, ang, Vector2(1.0, 0.56))
	draw_circle(Vector2.ZERO, 11.5, Color(1.0, 1.0, 1.0, 0.95))
	draw_circle(Vector2.ZERO, 10.4, Color(col, 0.92))
	draw_arc(Vector2.ZERO, 10.4, 0.0, TAU, 28, Color(INK, 0.75), 1.0, true)
	draw_circle(Vector2(3.4, 0.0), 2.2, Color(1.0, 1.0, 1.0, 0.92))
	draw_circle(Vector2(-3.6, 0.0), 1.4, Color(INK, 0.55))
	draw_line(Vector2(-11.0, 0.0), Vector2(-14.0, 0.0), Color(INK, 0.55), 1.2)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# 舱盖／尾鳍
	draw_rect(Rect2(c + Vector2(-3.0, -8.5), Vector2(6.0, 3.2)), Color(1, 1, 1, 0.9), true)
	draw_rect(Rect2(c + Vector2(-3.0, -8.5), Vector2(6.0, 3.2)), Color(INK, 0.6), false, 1.0)
	# 出舱状态：人物不在艇里，艇体加一圈虚线感的小点
	if bool(p.get("outside", false)):
		for i in range(8):
			var a2 := TAU * float(i) / 8.0 + _time * 0.5
			draw_circle(c + Vector2(cos(a2), sin(a2)) * 13.0, 1.1, Color(col, 0.55))


## 玩家名：同格多人合成一条标签，避免起始海角两艘潜艇的名字叠在一起。
func _draw_names() -> void:
	var groups := {}
	for p in state.players:
		var pid := int(p["id"])
		if not _pos.has(pid):
			continue
		var cell: Vector2i = _cell.get(pid, p.get("pos", Vector2i.ZERO))
		if not groups.has(cell):
			groups[cell] = []
		(groups[cell] as Array).append(p)
	for cell in groups.keys():
		var arr: Array = groups[cell]
		var at := Vector2.ZERO
		var texts: Array = []
		var cols: Array = []
		for q in arr:
			var pid2 := int(q["id"])
			at += _pos[pid2]
			texts.append(_name(pid2, q))
			cols.append(_color(pid2))
		at /= float(maxi(1, arr.size()))
		_draw_name_pill(texts, cols, at, cell)


func _draw_name_pill(texts: Array, cols: Array, at: Vector2, cell: Vector2i) -> void:
	var fs := 8
	var sep := " · "
	var sep_w := _font.get_string_size(sep, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var coord := "%d-%d" % [cell.x, cell.y]
	var coord_w := _mono.get_string_size(coord, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var widths: Array = []
	var total := 10.0 + coord_w + sep_w * float(texts.size())
	for t in texts:
		var w := _font.get_string_size(String(t), HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		widths.append(w)
		total += w
	var y := at.y + 13.0
	y = clampf(y, 0.0, maxf(0.0, size.y - 14.0))
	var x := clampf(at.x - total * 0.5, 2.0, maxf(2.0, size.x - total - 2.0))
	var r := Rect2(x, y, total, 13.0)
	draw_rect(r, PAPER, true)
	draw_rect(r, Color(INK, 0.55), false, 1.0)
	var cursor := r.position.x + 5.0
	draw_string(_mono, Vector2(cursor, r.position.y + 10.0), coord,
		HORIZONTAL_ALIGNMENT_LEFT, -1, fs, UITheme.MUTED)
	cursor += coord_w
	for i in range(texts.size()):
		draw_string(_font, Vector2(cursor, r.position.y + 10.0), sep,
			HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(INK, 0.45))
		cursor += sep_w
		draw_string(_font, Vector2(cursor, r.position.y + 10.0), String(texts[i]),
			HORIZONTAL_ALIGNMENT_LEFT, -1, fs, cols[i])
		cursor += float(widths[i])
	var anchor_x := clampf(at.x, r.position.x + 5.0, r.end.x - 5.0)
	draw_line(Vector2(anchor_x, r.position.y), Vector2(at.x, at.y + 5.0),
		Color(INK, 0.35), 1.0)


func _draw_fx(f: Dictionary) -> void:
	var t := clampf(float(f["t"]) / maxf(0.01, float(f["dur"])), 0.0, 1.0)
	var at: Vector2 = f["pos"]
	var col: Color = f["color"]
	var kind := String(f["kind"])
	var text := String(f["text"])
	match kind:
		"seize":
			var r := 10.0 + 26.0 * t
			draw_arc(at, r, 0.0, TAU, 32, Color(col, (1.0 - t) * 0.85), 2.0, true)
			for i in range(2):
				var a := -0.55 + float(i) * 1.4
				draw_line(at + Vector2(cos(a), sin(a)) * 5.0,
					at + Vector2(cos(a), sin(a)) * (12.0 + 16.0 * t),
					Color(col, (1.0 - t) * 0.9), 2.0)
		"jam":
			for i in range(3):
				var r2 := 6.0 + (18.0 + float(i) * 9.0) * t
				draw_arc(at, r2, 0.0, TAU, 32, Color(col, (1.0 - t) * 0.6), 1.2, true)
		"marker":
			var p0 := at + Vector2(0.0, -6.0 - 6.0 * t)
			var pts := PackedVector2Array([
				p0 + Vector2(0.0, -6.0), p0 + Vector2(5.0, 0.0),
				p0 + Vector2(0.0, 6.0), p0 + Vector2(-5.0, 0.0)])
			draw_colored_polygon(pts, Color(col, 0.9 - t * 0.4))
			draw_line(p0 + Vector2(0.0, 6.0), p0 + Vector2(0.0, 12.0),
				Color(col, 0.7), 1.2)
		"bubble":
			var by := at.y - 12.0 - 18.0 * t
			var bx := at.x + sin(t * 6.0 + float(f.get("seed", 0.0))) * 2.0
			draw_circle(Vector2(bx, by), 1.6 + 1.2 * t, Color(col, (1.0 - t) * 0.6))
		"spark":
			for i in range(5):
				var a3 := TAU * float(i) / 5.0 + _time
				var d := 4.0 + 14.0 * t
				draw_line(at + Vector2(cos(a3), sin(a3)) * d,
					at + Vector2(cos(a3), sin(a3)) * (d + 3.0),
					Color(col, (1.0 - t) * 0.8), 1.2)
		"card":
			var rr := Rect2(at + Vector2(-9.0, -14.0 - 16.0 * t), Vector2(18.0, 12.0))
			draw_rect(rr, Color(0.99, 0.98, 0.95, (1.0 - t) * 0.95), true)
			draw_rect(rr, Color(col, (1.0 - t) * 0.85), false, 1.0)
	if text != "":
		_draw_float_text(text, at + Vector2(0.0, -18.0 - 22.0 * t), col, 1.0 - t)


func _draw_float_text(text: String, at: Vector2, col: Color, alpha: float) -> void:
	var fs := 9
	var w := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 8.0
	var r := Rect2(at.x - w * 0.5, at.y - 10.0, w, 13.0)
	draw_rect(r, Color(0.99, 0.98, 0.96, 0.90 * alpha), true)
	draw_rect(r, Color(col, 0.8 * alpha), false, 1.0)
	draw_string(_font, Vector2(r.position.x + 4.0, r.position.y + 10.0), text,
		HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(INK, alpha))

class_name BoardView
extends Control
## 中央测深图（Bathymetric Chart）：
## 近黑海域、五条对角地块带填色（主对角线最深）、发丝网格、带间等深线、右侧仪器图例；
## 礁石／隧道／海表／代价标记各有独立符号语言，潜艇以舰体轮廓绘制。

signal cell_clicked(cell: Vector2i)

const CELL_W := 68.0
const CELL_H := 34.0
const DOCK_H := 42.0
const MARGIN := 52.0        # 左缘：行号
const RIGHT := 214.0        # 右缘：图例 + 层标注
const TOP := 44.0
const SUB_R := 12.0

# 水深分档色（逐格离散填充）：0＝最深（主对角线）→ 4＝最浅（两浅水角）
const DEPTH_RAMP := [
	Color("061018"),
	Color("0a2230"),
	Color("0f3446"),
	Color("154a5e"),
	Color("1d6176"),
]

var state: GameState = null
var highlight: Dictionary = {}
var hover_cell := Vector2i(-1, -1)
var mine_mode := ""              # ""｜"marker"：放置代价标记（水雷／检查点）的选格模式（由 main 设置）

var _font: Font = null
var _mono: Font = null
var _last_pos: Dictionary = {}   # 玩家 id → 上一格位置（用于推算潜艇朝向）
var _facing: Dictionary = {}     # 玩家 id → 朝向单位向量


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(MARGIN + CELL_W * float(MapModel.COLS) + RIGHT,
		TOP + DOCK_H + CELL_H * float(MapModel.ROWS) + 32.0)


func setup(st: GameState) -> void:
	state = st
	_last_pos = {}
	_facing = {}
	refresh()


func refresh() -> void:
	_update_facing()
	_update_highlight()
	queue_redraw()


# 潜艇朝向：由最近一次棋盘内位移推算；无位移时按阵营给默认朝向（科考朝深、海盗朝上）
func _update_facing() -> void:
	if state == null:
		return
	for p in state.players:
		var id := int(p["id"])
		var pos: Vector2i = p["pos"]
		if _last_pos.has(id):
			var prev: Vector2i = _last_pos[id]
			if prev != pos and not MapModel.is_sea(pos) and not MapModel.is_sea(prev):
				var d := Vector2(float(pos.x - prev.x), float(pos.y - prev.y))
				if d.length() > 0.01:
					_facing[id] = d.normalized()
		_last_pos[id] = pos
		if not _facing.has(id):
			_facing[id] = Vector2(0.0, -1.0) if String(p["faction"]) == "pirate" else Vector2(0.0, 1.0)


func _update_highlight() -> void:
	highlight = {}
	if state == null or state.finished or state.phase_over:
		return
	var p := state.current_actor()
	if p.is_empty():
		return
	if bool(p["is_ai"]) or bool(p["outside"]):
		return
	if mine_mode == "marker":
		for c in state.marker_targets(p):
			highlight[c] = true
		return
	for c in state.step_options(p):
		highlight[c] = true


func _cell_rect(row: int, col: int) -> Rect2:
	return Rect2(MARGIN + float(col - 1) * CELL_W, TOP + DOCK_H + float(row - 1) * CELL_H, CELL_W, CELL_H)


func _dock_rect() -> Rect2:
	return Rect2(MARGIN + CELL_W * float(MapModel.COLS - 1), TOP, CELL_W, DOCK_H)


func _dock_bottom_rect() -> Rect2:
	return Rect2(MARGIN, TOP + DOCK_H + CELL_H * float(MapModel.ROWS) + 3.0, CELL_W, 26.0)


func _cell_at(pos: Vector2) -> Vector2i:
	if _dock_rect().has_point(pos) or _dock_bottom_rect().has_point(pos):
		return MapModel.DOCK
	for r in range(1, MapModel.ROWS + 1):
		for c in range(1, MapModel.COLS + 1):
			if _cell_rect(r, c).has_point(pos):
				return Vector2i(r, c)
	return Vector2i(-1, -1)


func _draw() -> void:
	if _font == null:
		_font = UITheme.body_font()
		_mono = UITheme.mono_font()
	var grid_top := TOP + DOCK_H
	var grid_right := MARGIN + CELL_W * float(MapModel.COLS)
	var grid_bottom := grid_top + CELL_H * float(MapModel.ROWS)

	# 图板外框与四角刻线
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.035, 0.075, 0.10, 0.55), true)
	draw_rect(Rect2(Vector2.ZERO, size).grow(-0.5), Color(UITheme.HAIR, 0.75), false, 1.0)
	_corner_ticks(Rect2(Vector2.ZERO, size).grow(-4.0), UITheme.HAIR_HI, 12.0)

	# 顶部标题行
	draw_string(_mono, Vector2(2.0, 16.0), "DIVE CHART / 测深图", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, UITheme.AMBER)
	draw_string(_mono, Vector2(0.0, 16.0),
		"60 CELLS · 5 STRATA · 10×6", HORIZONTAL_ALIGNMENT_RIGHT, size.x - 2.0, 10, UITheme.FAINT)

	# 列号（测量刻度式）
	for c in range(1, MapModel.COLS + 1):
		var r0 := _cell_rect(1, c)
		draw_string(_mono, Vector2(r0.position.x + 2.0, TOP - 8.0), "C%d" % c,
			HORIZONTAL_ALIGNMENT_CENTER, CELL_W - 4.0, 9, UITheme.MUTED)
		draw_line(Vector2(r0.position.x + CELL_W * 0.5, TOP - 5.0),
			Vector2(r0.position.x + CELL_W * 0.5, TOP + 1.0), Color(1, 1, 1, 0.10), 1.0)

	# 海表带：顶亮底暗的渐变＋斜向波纹＋两处下潜口
	var sea_rect := Rect2(MARGIN, TOP, CELL_W * float(MapModel.COLS), DOCK_H)
	_vgradient(sea_rect, Color("143a48"), Color("081922"), 14)
	for i in range(9):
		var y := sea_rect.position.y + 5.0 + float(i) * 5.0
		draw_line(Vector2(sea_rect.position.x, y), Vector2(sea_rect.end.x, y),
			Color(0.6, 0.95, 1.0, 0.028), 1.0)
	draw_line(Vector2(sea_rect.position.x, sea_rect.end.y), Vector2(sea_rect.end.x, sea_rect.end.y),
		Color(UITheme.HAIR_HI, 0.9), 1.0)
	draw_string(_mono, Vector2(sea_rect.position.x + 8.0, sea_rect.position.y + 16.0),
		"SURFACE / 海表", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("bfe8ee"))
	draw_string(_font, Vector2(sea_rect.position.x + 8.0, sea_rect.position.y + 31.0),
		"下潜口＝右上（R1·C6）／左下（R10·C1）", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("8fc0cd"))

	# 右上母船框（泊靠区）
	var dr := _dock_rect()
	var dock_col := Color("103440")
	if highlight.has(MapModel.DOCK):
		dock_col = dock_col.lerp(UITheme.CYAN, 0.35)
	draw_rect(dr, dock_col, true)
	draw_rect(dr, Color(UITheme.HAIR_HI, 0.9), false, 1.0)
	_draw_hatch(dr.grow(-1.0), Color(1, 1, 1, 0.035), 12.0)
	draw_string(_mono, Vector2(dr.position.x + 6.0, dr.position.y + 16.0), "DOCK",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color("d6eef2"))
	draw_string(_font, Vector2(dr.position.x + 6.0, dr.position.y + 31.0), "母船·换艇",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("9fc7d2"))

	# 行号 + 对角地块带棋盘格（格子颜色＝所属层，主对角线最深）
	for r in range(1, MapModel.ROWS + 1):
		var row_rect := _cell_rect(r, 1)
		draw_string(_mono, Vector2(MARGIN - 30.0, row_rect.position.y + 23.0), "R%02d" % r,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 9, UITheme.FAINT)
		for c in range(1, MapModel.COLS + 1):
			var cell := Vector2i(r, c)
			var rect := _cell_rect(r, c)
			if MapModel.is_sea(cell):
				_draw_sea_cell(rect, cell)
				continue
			var band := MapModel.band_of(cell)
			var base: Color = DEPTH_RAMP[band]
			if highlight.has(cell):
				base = base.lerp(UITheme.CYAN, 0.20)
			draw_rect(rect, base, true)
			draw_rect(Rect2(rect.position.x, rect.position.y, rect.size.x, 1.0),
				Color(1, 1, 1, 0.045), true)
			draw_rect(rect, Color(0, 0, 0, 0.34), false, 1.0)
			_draw_band_edges(cell, rect, band)
			if MapModel.is_rock(cell):
				_draw_rock(rect)
			var tl := MapModel.tunnel_label(cell)
			if tl != "":
				_draw_tunnel(rect, tl)
			var mk: Array = [] if state == null else state.markers_at(cell)
			if not mk.is_empty():
				_draw_marker(rect, String(mk[0]["kind"]))
			if highlight.has(cell):
				_draw_highlight(rect, mine_mode != "")
			if hover_cell == cell and not highlight.is_empty():
				draw_rect(rect.grow(-1.0), Color(1, 1, 1, 0.55), false, 1.0)

	draw_rect(Rect2(MARGIN, grid_top, CELL_W * float(MapModel.COLS), CELL_H * float(MapModel.ROWS)),
		Color(UITheme.HAIR_HI, 0.55), false, 1.0)

	# 左下母船框
	var dr2 := _dock_bottom_rect()
	var dock_col2 := Color("103440")
	if highlight.has(MapModel.DOCK):
		dock_col2 = dock_col2.lerp(UITheme.CYAN, 0.35)
	draw_rect(dr2, dock_col2, true)
	draw_rect(dr2, Color(UITheme.HAIR_HI, 0.9), false, 1.0)
	_draw_hatch(dr2.grow(-1.0), Color(1, 1, 1, 0.035), 10.0)
	draw_string(_mono, Vector2(dr2.position.x + 6.0, dr2.position.y + 17.0), "DOCK · 母船",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color("d6eef2"))

	# 右缘仪器图例
	_draw_legend(grid_right + 14.0, grid_top)

	# 潜艇棋子
	_draw_subs()

	# 光标坐标读数
	_draw_hover_readout(grid_right, grid_bottom)


# ==================== 单元格细节 ====================

func _draw_sea_cell(rect: Rect2, cell: Vector2i) -> void:
	var col := Color("12323d")
	if highlight.has(cell):
		col = col.lerp(UITheme.CYAN, 0.42)
	draw_rect(rect, col, true)
	_draw_hatch(rect.grow(-1.0), Color(0.55, 0.9, 0.95, 0.075), 10.0)
	draw_rect(rect, Color(0.45, 0.8, 0.88, 0.55), false, 1.0)
	draw_string(_font, Vector2(rect.position.x + 6.0, rect.position.y + 15.0), "海表",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("e0f4f7"))
	draw_string(_font, Vector2(rect.position.x + 6.0, rect.position.y + 30.0), "下潜口",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color("9fc7d2"))


## 地块带边界等深线：只画右／下边，避免同一道边界重复描线。
func _draw_band_edges(cell: Vector2i, rect: Rect2, band: int) -> void:
	var contour := Color(0.55, 0.85, 0.90, 0.22)
	if cell.y < MapModel.COLS:
		var right := Vector2i(cell.x, cell.y + 1)
		if not MapModel.is_sea(right) and MapModel.band_of(right) != band:
			draw_line(Vector2(rect.end.x, rect.position.y), Vector2(rect.end.x, rect.end.y),
				contour, 1.0)
	if cell.x < MapModel.ROWS:
		var down := Vector2i(cell.x + 1, cell.y)
		if not MapModel.is_sea(down) and MapModel.band_of(down) != band:
			draw_line(Vector2(rect.position.x, rect.end.y), Vector2(rect.end.x, rect.end.y),
				contour, 1.0)


func _draw_rock(rect: Rect2) -> void:
	var cx := rect.position.x + rect.size.x * 0.5
	var cy := rect.position.y + rect.size.y * 0.62
	draw_colored_polygon(PackedVector2Array([
		Vector2(cx - 13.0, cy + 7.0),
		Vector2(cx - 8.0, cy - 5.0),
		Vector2(cx - 2.0, cy + 2.0),
		Vector2(cx + 4.0, cy - 9.0),
		Vector2(cx + 12.0, cy + 7.0),
	]), Color("3a4a52"))
	draw_colored_polygon(PackedVector2Array([
		Vector2(cx - 2.0, cy + 2.0),
		Vector2(cx + 4.0, cy - 9.0),
		Vector2(cx + 12.0, cy + 7.0),
	]), Color("4d5f66"))
	draw_line(Vector2(cx - 13.0, cy + 8.0), Vector2(cx + 12.0, cy + 8.0), Color(0, 0, 0, 0.45), 1.0)


func _draw_tunnel(rect: Rect2, label: String) -> void:
	_dashed_rect(rect.grow(-1.5), Color(0.44, 0.95, 0.88, 0.65), 4.0, 4.0, 1.0)
	draw_string(_mono, Vector2(rect.position.x + 5.0, rect.position.y + 12.0), label,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("9df3e6"))
	# 双向箭头符号，表示免费传送
	var cx := rect.position.x + rect.size.x * 0.76
	var cy := rect.position.y + rect.size.y * 0.38
	draw_line(Vector2(cx - 4.0, cy), Vector2(cx + 4.0, cy), Color(0.6, 1.0, 0.94, 0.75), 1.0)
	draw_line(Vector2(cx - 4.0, cy), Vector2(cx - 2.0, cy - 2.0), Color(0.6, 1.0, 0.94, 0.75), 1.0)
	draw_line(Vector2(cx + 4.0, cy), Vector2(cx + 2.0, cy + 2.0), Color(0.6, 1.0, 0.94, 0.75), 1.0)


func _draw_highlight(rect: Rect2, amber: bool) -> void:
	var col := UITheme.AMBER if amber else UITheme.CYAN
	draw_rect(rect.grow(-1.0), Color(col, 0.10), true)
	_corner_brackets(rect.grow(-1.0), col, 7.0, 2.0)


# 代价标记：水雷＝珊瑚色辐射盘；检查点＝冰蓝菱形
func _draw_marker(rect: Rect2, kind: String) -> void:
	var c := Vector2(rect.position.x + rect.size.x * 0.5, rect.position.y + rect.size.y * 0.55)
	if kind == "checkpoint":
		var cc := UITheme.SCI
		draw_circle(c, 10.0, Color(cc, 0.08))
		var pts := PackedVector2Array([
			c + Vector2(0.0, -9.0), c + Vector2(9.0, 0.0),
			c + Vector2(0.0, 9.0), c + Vector2(-9.0, 0.0)])
		draw_colored_polygon(pts, cc)
		draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]),
			Color(1, 1, 1, 0.85), 1.0)
		draw_circle(c, 2.4, Color(0.03, 0.16, 0.22))
		return
	var col := UITheme.CORAL
	draw_circle(c, 10.0, Color(col, 0.10))
	for i in range(6):
		var a := TAU * float(i) / 6.0 + 0.26
		var d := Vector2(cos(a), sin(a))
		draw_line(c + d * 5.0, c + d * 11.0, col, 1.6)
	draw_circle(c, 6.0, col)
	draw_circle(c, 6.0, Color(1, 1, 1, 0.75), false, 1.0)
	draw_circle(c, 1.8, Color(0.16, 0.05, 0.03))


# ==================== 右缘图例 ====================

func _draw_legend(x: float, y: float) -> void:
	var lx := x
	var ly := y + 13.0
	draw_string(_mono, Vector2(lx, ly), "CHART KEY / 图例", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, UITheme.AMBER)
	ly += 10.0
	draw_line(Vector2(lx, ly), Vector2(lx + 188.0, ly), Color(UITheme.HAIR, 0.9), 1.0)
	ly += 18.0
	draw_string(_mono, Vector2(lx, ly), "DEPTH / 五层分带", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, UITheme.MUTED)
	ly += 17.0
	for i in range(Rules.LAYERS.size()):
		var layer := String(Rules.LAYERS[i])
		var band := MapModel.band_of_layer(layer)
		var col: Color = DEPTH_RAMP[clampi(band, 0, DEPTH_RAMP.size() - 1)]
		draw_rect(Rect2(lx, ly - 9.0, 5.0, 10.0), col, true)
		draw_rect(Rect2(lx, ly - 9.0, 5.0, 10.0), Color(1, 1, 1, 0.28), false, 1.0)
		draw_string(_font, Vector2(lx + 12.0, ly), "%s" % layer,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 10, UITheme.INK)
		var tag := "B%d" % band
		if band == 0:
			tag = "B0 · 主对角线"
		elif band == 4:
			tag = "B4 · 浅水角"
		draw_string(_mono, Vector2(lx, ly), tag,
			HORIZONTAL_ALIGNMENT_RIGHT, 188.0, 9, UITheme.FAINT)
		ly += 17.0
	ly += 4.0
	draw_string(_mono, Vector2(lx, ly), "主对角线最深 → 浅水角最浅",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 9, UITheme.FAINT)
	ly += 17.0
	draw_string(_mono, Vector2(lx, ly), "SYMBOLS / 符号", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, UITheme.MUTED)
	ly += 16.0
	_legend_item(lx, ly, Color("3a4a52"), "▲", "礁石 · 不可进入")
	ly += 17.0
	_legend_item(lx, ly, Color(0.44, 0.95, 0.88, 0.8), "T", "海底隧道 · 免费传送")
	ly += 17.0
	_legend_item(lx, ly, Color("103440"), "▭", "母船／浅水角 · 海表")
	ly += 17.0
	_legend_item(lx, ly, UITheme.CORAL, "✸", "水雷 · 科考入＝本回合禁出舱")
	ly += 17.0
	_legend_item(lx, ly, UITheme.SCI, "◇", "检查点 · 海盗入＝弃 1 件随身")
	ly += 24.0
	draw_line(Vector2(lx, ly - 12.0), Vector2(lx + 188.0, ly - 12.0), Color(UITheme.HAIR, 0.9), 1.0)
	draw_string(_mono, Vector2(lx, ly), "O2 · 空格免氧 / 有牌 1 氧",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 9, UITheme.FAINT)
	draw_string(_mono, Vector2(lx, ly + 15.0), "AP · 3 / 回合，出舱不扣氧",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 9, UITheme.FAINT)


func _legend_item(x: float, y: float, col: Color, glyph: String, text: String) -> void:
	draw_rect(Rect2(x, y - 10.0, 14.0, 13.0), col, true)
	draw_rect(Rect2(x, y - 10.0, 14.0, 13.0), Color(1, 1, 1, 0.16), false, 1.0)
	draw_string(_mono, Vector2(x + 3.0, y), glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(1, 1, 1, 0.88))
	draw_string(_font, Vector2(x + 21.0, y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, UITheme.MUTED)


func _draw_hover_readout(x: float, y: float) -> void:
	var text := "CURSOR / 光标：—"
	if hover_cell != Vector2i(-1, -1):
		if MapModel.is_dock(hover_cell):
			text = "CURSOR / 光标：泊靠区 · 母船"
		elif MapModel.is_sea(hover_cell):
			text = "CURSOR / 光标：海表 · 下潜口"
		else:
			text = "CURSOR / 光标：R%02d · C%02d · %s · B%d" % [
				hover_cell.x, hover_cell.y, MapModel.layer_of(hover_cell),
				MapModel.band_of(hover_cell)]
	draw_string(_mono, Vector2(MARGIN + CELL_W + 14.0, y + 22.0), text,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 9, UITheme.FAINT)


# ==================== 潜艇棋子 ====================

func _draw_subs() -> void:
	if state == null:
		return
	var stack := {}
	for p in state.players:
		var st_key := _stack_key(p)
		stack[st_key] = int(stack.get(st_key, 0)) + 1
	var placed := {}
	for p in state.players:
		var st_key := _stack_key(p)
		var idx := int(placed.get(st_key, 0))
		placed[st_key] = idx + 1
		_draw_sub(_sub_center(p, idx, int(stack[st_key])), p, int(stack[st_key]))


func _stack_key(p: Dictionary) -> String:
	var cell: Vector2i = p["pos"]
	var key := "%d_%d" % [cell.x, cell.y]
	if MapModel.is_dock(cell):
		key += "_" + String(p.get("dock_anchor", "right"))
	return key


func _draw_sub(center: Vector2, p: Dictionary, n: int) -> void:
	var col: Color = UITheme.SCI if String(p["faction"]) == "sci" else UITheme.PIRATE
	var r := SUB_R if n <= 1 else SUB_R * 0.8
	var active := state != null and int(p["id"]) == state.current_player_id and not state.phase_over
	if active:
		draw_circle(center, r + 7.0, Color(UITheme.CYAN, 0.07))
		draw_arc(center, r + 5.0, 0.0, TAU, 32, Color(UITheme.CYAN, 0.85), 1.5, true)
	var face: Vector2 = _facing.get(int(p["id"]), Vector2(1.0, 0.0))
	draw_set_transform(center, face.angle(), Vector2.ONE)
	# 艇体（尖头在前，尾端收窄），阴影用偏移深色轮廓
	var hull := PackedVector2Array([
		Vector2(r, 0.0), Vector2(r * 0.42, r * 0.5), Vector2(-r * 0.66, r * 0.44),
		Vector2(-r, r * 0.16), Vector2(-r, -r * 0.16), Vector2(-r * 0.66, -r * 0.44),
		Vector2(r * 0.42, -r * 0.5)])
	var shadow := PackedVector2Array()
	for v in hull:
		shadow.append(v + Vector2(1.5, 2.0))
	draw_colored_polygon(shadow, Color(0, 0, 0, 0.35))
	draw_colored_polygon(hull, col)
	var hull_out := hull.duplicate()
	hull_out.append(hull[0])
	draw_polyline(hull_out, Color(0.03, 0.07, 0.10, 0.95), 1.4, true)
	# 舰桥
	var sail := PackedVector2Array([
		Vector2(-r * 0.18, -r * 0.4), Vector2(r * 0.3, -r * 0.4),
		Vector2(r * 0.3, -r * 0.86), Vector2(-r * 0.18, -r * 0.86)])
	draw_colored_polygon(sail, col.darkened(0.32))
	var sail_out := sail.duplicate()
	sail_out.append(sail[0])
	draw_polyline(sail_out, Color(0.03, 0.07, 0.10, 0.9), 1.0, true)
	# 尾鳍
	var fin := PackedVector2Array([
		Vector2(-r * 0.72, -r * 0.14), Vector2(-r * 0.72, r * 0.14), Vector2(-r * 1.18, 0.0)])
	draw_colored_polygon(fin, col.darkened(0.32))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	draw_string(_mono, center + Vector2(-3.0, 4.0), str(int(p["id"]) + 1),
		HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.03, 0.08, 0.10))


func _sub_center(p: Dictionary, index: int, n: int) -> Vector2:
	var cell: Vector2i = p["pos"]
	var rect: Rect2
	if MapModel.is_dock(cell):
		rect = _dock_bottom_rect() if String(p.get("dock_anchor", "right")) == "left" else _dock_rect()
	else:
		rect = _cell_rect(cell.x, cell.y)
	var off := (float(index) - float(n - 1) * 0.5) * 16.0
	var dy := 0.0
	if n > 1:
		dy = 3.0 if (index % 2 == 1) else -2.0
	return Vector2(rect.position.x + rect.size.x * 0.5 + off, rect.position.y + rect.size.y * 0.55 + dy)


# ==================== 绘制辅助 ====================

func _vgradient(rect: Rect2, top: Color, bottom: Color, steps: int) -> void:
	for i in range(steps):
		var f := float(i) / float(steps - 1)
		draw_rect(Rect2(rect.position.x, rect.position.y + f * rect.size.y,
			rect.size.x, rect.size.y / float(steps) + 1.0), top.lerp(bottom, f), true)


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


func _corner_brackets(rect: Rect2, color: Color, length: float, width: float) -> void:
	var p := rect.position
	var e := rect.end
	draw_line(p, p + Vector2(length, 0), color, width)
	draw_line(p, p + Vector2(0, length), color, width)
	draw_line(Vector2(e.x - length, p.y), Vector2(e.x, p.y), color, width)
	draw_line(Vector2(e.x, p.y), Vector2(e.x, p.y + length), color, width)
	draw_line(Vector2(p.x, e.y - length), Vector2(p.x, e.y), color, width)
	draw_line(Vector2(p.x, e.y), Vector2(p.x + length, e.y), color, width)
	draw_line(Vector2(e.x - length, e.y), Vector2(e.x, e.y), color, width)
	draw_line(Vector2(e.x, e.y - length), Vector2(e.x, e.y), color, width)


func _corner_ticks(rect: Rect2, color: Color, length: float) -> void:
	var p := rect.position
	var e := rect.end
	draw_line(p, p + Vector2(length, 0), color, 2.0)
	draw_line(p, p + Vector2(0, length), color, 2.0)
	draw_line(Vector2(e.x - length, p.y), Vector2(e.x, p.y), color, 2.0)
	draw_line(Vector2(e.x, p.y), Vector2(e.x, p.y + length), color, 2.0)
	draw_line(Vector2(p.x, e.y - length), Vector2(p.x, e.y), color, 2.0)
	draw_line(Vector2(p.x, e.y), Vector2(p.x + length, e.y), color, 2.0)
	draw_line(Vector2(e.x - length, e.y), Vector2(e.x, e.y), color, 2.0)
	draw_line(Vector2(e.x, e.y - length), Vector2(e.x, e.y), color, 2.0)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var c := _cell_at((event as InputEventMouseMotion).position)
		if c != hover_cell:
			hover_cell = c
			queue_redraw()
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			var cell := _cell_at(mb.position)
			if cell != Vector2i(-1, -1):
				cell_clicked.emit(cell)


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT:
		hover_cell = Vector2i(-1, -1)
		queue_redraw()

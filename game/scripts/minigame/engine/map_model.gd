class_name MapModel
extends RefCounted
## 中央大棋盘（10 行 × 6 列）＋ 网格外泊靠区。
## 层判定＝对角地块带（主对角线最深、两浅水角最浅），再叠加礁石、隧道、
## 压力舱拦截与可达范围（BFS）。

const ROWS := 10
const COLS := 6
const DOCK := Vector2i(0, 0)   # 泊靠区（虚拟节点；row 0）
# 副对角线两角＝海表浅水角（不计层、不可出舱；海表与棋盘之间的唯一下潜／上浮口）
const SEA_CORNERS := [Vector2i(1, 6), Vector2i(10, 1)]
const SEA_CORNER_BY_FACTION := {"sci": Vector2i(1, 6), "pirate": Vector2i(10, 1)}

## 五条对角地块带：主对角线（R1·C1 ↔ R10·C6）最深，
## 向副对角线两浅水角逐级变浅；按 |5·行 − 9·列 + 4| / 9 分 5 档：带 0（最深）…带 4（最浅）。
const BAND_COUNT := 5
const BAND_LAYERS := ["超深渊层", "深渊层", "深海层", "弱光层", "透光层"]

# 礁石障碍格（不可进入）
const ROCKS := [
	Vector2i(2, 2), Vector2i(2, 5), Vector2i(3, 4), Vector2i(4, 3),
	Vector2i(5, 1), Vector2i(6, 5), Vector2i(8, 6), Vector2i(10, 5),
]

# 海底隧道（成对；免费双向传送，每次移动 AP 至多 1 次；不豁免压力舱）
const TUNNELS := [
	[Vector2i(5, 6), Vector2i(6, 3)],   # T① 深海带 → 主对角线深带
	[Vector2i(8, 4), Vector2i(9, 6)],   # T② 主对角线深带内捷径
]

static var _cache_ready := false
static var _rocks: Dictionary = {}
static var _tunnels: Dictionary = {}
static var _sea: Dictionary = {}


static func _ensure_cache() -> void:
	if _cache_ready:
		return
	_cache_ready = true
	for c in ROCKS:
		_rocks[c] = true
	for pair in TUNNELS:
		_tunnels[pair[0]] = pair[1]
		_tunnels[pair[1]] = pair[0]
	for c2 in SEA_CORNERS:
		_sea[c2] = true


static func is_dock(cell: Vector2i) -> bool:
	return cell.x <= 0


# 海表格：泊靠区虚拟节点 ＋ 副对角线两角的浅水角
static func is_sea(cell: Vector2i) -> bool:
	_ensure_cache()
	return is_dock(cell) or _sea.has(cell)


static func sea_label(cell: Vector2i) -> String:
	if is_dock(cell):
		return "海表泊靠区"
	if cell == Vector2i(1, 6):
		return "海表·右上浅水角（行1·列6）"
	if cell == Vector2i(10, 1):
		return "海表·左下浅水角（行10·列1）"
	return ""


static func in_bounds(cell: Vector2i) -> bool:
	return cell.x >= 1 and cell.x <= ROWS and cell.y >= 1 and cell.y <= COLS


static func is_rock(cell: Vector2i) -> bool:
	_ensure_cache()
	return _rocks.has(cell)


## 某格的深度带：0＝主对角线（最深）… 4＝浅水角（最浅）；海表／越界返回 -1。
## 带色即层色：棋盘填色、图例与层判定都用同一个 band_of()。
static func band_of(cell: Vector2i) -> int:
	_ensure_cache()
	if not in_bounds(cell) or is_dock(cell) or _sea.has(cell):
		return -1
	# 到主对角线（R1·C1 ↔ R10·C6）的带符号距离；两浅水角处 |值| 最大（5 × 9 = 45）。
	var v := (COLS - 1) * (cell.x - 1) - (ROWS - 1) * (cell.y - 1)
	var step := float((COLS - 1) * (ROWS - 1)) / float(BAND_COUNT)
	return clampi(int(float(absi(v)) / step), 0, BAND_COUNT - 1)


## 层名 → 深度带序号（0 最深）；未知层返回 -1。
static func band_of_layer(layer: String) -> int:
	return BAND_LAYERS.find(layer)


static func layer_of(cell: Vector2i) -> String:
	var band := band_of(cell)
	if band < 0:
		return ""
	return BAND_LAYERS[band]


static func depth_of(cell: Vector2i) -> int:
	var l := layer_of(cell)
	if l == "":
		return 0
	return int(Rules.LAYER_DEPTH.get(l, 0))


static func tunnel_partner(cell: Vector2i) -> Vector2i:
	_ensure_cache()
	if _tunnels.has(cell):
		return _tunnels[cell]
	return Vector2i(-1, -1)


static func tunnel_label(cell: Vector2i) -> String:
	if cell == Vector2i(5, 6) or cell == Vector2i(6, 3):
		return "T1"
	if cell == Vector2i(8, 4) or cell == Vector2i(9, 6):
		return "T2"
	return ""


# 正交邻接：泊靠区 ↔ 两个浅水角；浅水角 ↔ 其相邻棋盘格（海表进出棋盘的唯一通道）
static func neighbors(cell: Vector2i) -> Array:
	_ensure_cache()
	var out: Array = []
	if is_dock(cell):
		for c in SEA_CORNERS:
			out.append(c)
		return out
	if _sea.has(cell):
		out.append(DOCK)
		var cand0 := [Vector2i(cell.x - 1, cell.y), Vector2i(cell.x + 1, cell.y),
			Vector2i(cell.x, cell.y - 1), Vector2i(cell.x, cell.y + 1)]
		for c2 in cand0:
			if in_bounds(c2) and not _sea.has(c2):
				out.append(c2)
		return out
	var cand := [Vector2i(cell.x - 1, cell.y), Vector2i(cell.x + 1, cell.y),
		Vector2i(cell.x, cell.y - 1), Vector2i(cell.x, cell.y + 1)]
	for c3 in cand:
		if in_bounds(c3):
			out.append(c3)
	return out


# 某格是否可进入／停留（海表格豁免；礁石禁入；不得深于压力舱）
static func passable(cell: Vector2i, pressure_depth: int) -> bool:
	if is_sea(cell):
		return true
	if not in_bounds(cell):
		return false
	if is_rock(cell):
		return false
	return depth_of(cell) <= pressure_depth


# 单步可走格（逐格相邻移动；隧道口是「一步」的捷径连接）
static func step_targets(from: Vector2i, pressure_depth: int) -> Array:
	var out: Array = []
	for nb_v in neighbors(from):
		var nb: Vector2i = nb_v
		if passable(nb, pressure_depth):
			out.append(nb)
	var tp := tunnel_partner(from)
	if tp.x >= 0 and passable(tp, pressure_depth) and not out.has(tp):
		out.append(tp)
	return out


# 多源 BFS：{Vector2i: 到最近目标格的步数}（隧道按一步连接；受压力舱限制）
static func distance_map(goals: Array, pressure_depth: int) -> Dictionary:
	var dist := {}
	var queue: Array = []
	for g in goals:
		var gc: Vector2i = g
		if passable(gc, pressure_depth) and not dist.has(gc):
			dist[gc] = 0
			queue.append(gc)
	var head := 0
	while head < queue.size():
		var c: Vector2i = queue[head]
		head += 1
		var d := int(dist[c])
		for nb_v in step_targets(c, pressure_depth):
			var nb: Vector2i = nb_v
			if not dist.has(nb):
				dist[nb] = d + 1
				queue.append(nb)
	return dist


# 棋盘格清单（行 1–10 × 列 1–6）
static func all_cells() -> Array:
	var out: Array = []
	for r in range(1, ROWS + 1):
		for c in range(1, COLS + 1):
			out.append(Vector2i(r, c))
	return out
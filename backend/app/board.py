"""完整围棋规则棋盘：提子、打劫、禁着点、自杀禁止。

逐方法移植自 AzureGoGodot/scripts/core/GoBoard.gd。
"""
# 【跨文件】上游：joseki.py ｜ 下游：coords.py ｜ 总览：docs/PROJECT_MAP.md



from . import coords

SIZE = 19
EMPTY = ""
KO_NONE = (-1, -1)
DIRS = ((1, 0), (-1, 0), (0, 1), (0, -1))


class GoBoard:
    """19×19 规则棋盘：只提供「合法性 + 落子 + 提子」这三件事，不含任何编排逻辑。

    **存储约定**：``grid[x][y]`` 是**列优先**（``x`` = 列、``y`` = 行，与 ``coords`` 的
    ``Vector2i(x, y)`` 一致）；值是 ``""`` / ``"black"`` / ``"white"``。
    **跨文件**：``state.GameState.board`` 持有实例；``agent.py`` 用 ``is_legal`` 做前置判定；
    ``joseki.py`` / ``tools.board_query`` 读 ``at``；``review_snapshot`` 用 ``clone`` 重放。
    """

    def __init__(self):
        """空棋盘 + 无打劫禁着点（``ko_point = (-1, -1)`` 表示没有）。"""
        # 列优先：grid[x][y] = "" / "black" / "white"
        self.grid = [[EMPTY] * SIZE for _ in range(SIZE)]
        self.ko_point = KO_NONE

    @staticmethod
    def opposite(color):
        """黑白互换；**任何不是 ``"black"`` 的值都当白**（调用方只传这两种）。"""
        return "white" if color == "black" else "black"

    def at(self, x, y):
        """读一格：越界返回 ``""``（空）——调用方不必先自己判边界。"""
        if not coords.valid(x, y):
            return EMPTY
        return self.grid[x][y]

    def _neighbors(self, x, y):
        """上下左右四个相邻点（不含斜向），越界的直接丢掉。

        围棋的「气 / 提子 / 禁着」全靠它递归：`_group_and_liberties` 用它做 DFS，
        `is_legal` 用它模拟落子后的自杀判定。斜向**永远不算连**。
        """
        out = []
        for dx, dy in DIRS:
            nx = x + dx
            ny = y + dy
            if 0 <= nx < SIZE and 0 <= ny < SIZE:
                out.append((nx, ny))
        return out

    def _group_and_liberties(self, x, y):
        """从 ``(x, y)`` 出发做 DFS，返回 ``(group, libs)``：整块同色棋子的坐标与被占的气数。

        ``libs`` 是**气数的计数**（同一口气被多颗子共享只算一次——因为空点是遍历时数出来的，
        不是按棋子累加的）。调用方 ``play`` 依赖这一点判断「是否提子 / 是否自杀」。
        复杂度 O(整块大小)；只读，不改棋盘。``(x, y)`` 必须是已有棋子的点。
        """
        color = self.grid[x][y]
        stack = [(x, y)]
        seen = {(x, y): True}
        libs = 0
        group = []
        while stack:
            p = stack.pop()
            group.append(p)
            for n in self._neighbors(p[0], p[1]):
                v = self.grid[n[0]][n[1]]
                if v == EMPTY:
                    libs += 1
                elif v == color and n not in seen:
                    seen[n] = True
                    stack.append(n)
        return group, libs

    def play(self, x, y, color):
        """落子并返回 ``{ok, captured, err}``；**会修改棋盘**（提子、改打劫点）。

        执行顺序（顺序本身是规则的一部分）：
        ① 越界 / 已有子 / 打劫禁着点 → 直接拒绝（不改任何状态）；
        ② 先放子，再检查四个方向的敌块，``libs == 0`` 的整块提掉；
        ③ 再算自己的块：自杀（无气且没提到子）→ 撤回并拒绝；
        ④ 只有「提了恰好一子 + 自己成单子 + 只剩一口气」才设打劫点，否则清空。
        返回的 ``captured`` 是**已被提掉**的坐标列表（顺序按四邻遍历，前端只用它做动画）。
        调用方 ``is_legal`` 在**克隆盘**上调用本方法，所以「只检查不落子」。
        """
        if not coords.valid(x, y):
            return {"ok": False, "captured": [], "err": "超出棋盘"}
        if self.grid[x][y] != EMPTY:
            return {"ok": False, "captured": [], "err": "此处已有棋子"}
        if self.ko_point == (x, y):
            return {"ok": False, "captured": [], "err": "打劫禁着点"}
        opp = self.opposite(color)
        self.grid[x][y] = color
        captured = []
        for n in self._neighbors(x, y):
            if self.grid[n[0]][n[1]] == opp:
                g, libs = self._group_and_liberties(n[0], n[1])
                if libs == 0:
                    captured.extend(g)
        for p in captured:
            self.grid[p[0]][p[1]] = EMPTY
        own_group, own_libs = self._group_and_liberties(x, y)
        if own_libs == 0 and len(captured) == 0:
            self.grid[x][y] = EMPTY
            return {"ok": False, "captured": [], "err": "自杀禁着点"}
        if len(captured) == 1 and len(own_group) == 1 and own_libs == 1:
            self.ko_point = captured[0]
        else:
            self.ko_point = KO_NONE
        return {"ok": True, "captured": captured, "err": ""}

    def is_legal(self, x, y, color):
        """只检查不落子：在**克隆盘**上跑一次完整 ``play``，返回同一份 ``{ok, captured, err}``。

        克隆一次是 19×19 的列表拷贝（微秒级），换来「判定与真实落子走同一段代码」——
        不许为了省这点开销写成两份规则判断（两份必然漂移）。
        """
        tmp = self.clone()
        return tmp.play(x, y, color)

    def pass_move(self):
        """虚着：唯一的状态变化是**清空打劫点**（虚着之后不再受上一劫的限制）。"""
        self.ko_point = KO_NONE

    def clone(self):
        """深拷贝棋盘（棋盘格逐列复制 + 打劫点），用于「模拟落子」而不污染真实局面。

        调用点：`is_legal` 的自杀判定、`review_snapshot` 的只读重放、工具的 `board_query`。
        注意：只复制棋盘与打劫点，**不复制**任何棋谱 / 统计（那些在 `GameState` 上）。
        """
        b = GoBoard()
        for x in range(SIZE):
            b.grid[x] = list(self.grid[x])
        b.ko_point = self.ko_point
        return b

    def stones_list(self, last_point=KO_NONE):
        """棋子列表；last_point 上的那颗带 last=true，遍历顺序 y 外 x 内。"""
        out = []
        for y in range(SIZE):
            for x in range(SIZE):
                c = self.grid[x][y]
                if c != EMPTY:
                    d = {"x": x, "y": y, "c": c}
                    if (x, y) == last_point:
                        d["last"] = True
                    out.append(d)
        return out

    def count(self):
        """统计双方棋子数。"""
        b = 0
        w = 0
        for x in range(SIZE):
            for y in range(SIZE):
                if self.grid[x][y] == "black":
                    b += 1
                elif self.grid[x][y] == "white":
                    w += 1
        return {"black": b, "white": w}

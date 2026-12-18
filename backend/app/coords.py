"""棋盘坐标换算：与 KataGo/GTP 一致，列 A..T 跳过 I，行 19..1。

逐方法移植自 AzureGoGodot/scripts/core/Coords.gd。
"""
# 【跨文件】上游：adaptive.py、agent.py、agent_graph.py、board.py 等 12 个 ｜ 下游：— ｜ 总览：docs/PROJECT_MAP.md



SIZE = 19


def letter(i):
    """列下标 -> 字母；跳过 I（index >= 8 时后移一位）。"""
    return chr(65 + i + (1 if i >= 8 else 0))


def _to_int(s):
    """复刻 GDScript String.to_int：解析开头整数，非法返回 0。"""
    i = 0
    n = len(s)
    while i < n and s[i] in " \t\n\r":
        i += 1
    sign = 1
    if i < n and (s[i] == "-" or s[i] == "+"):
        if s[i] == "-":
            sign = -1
        i += 1
    num = 0
    started = False
    while i < n and "0" <= s[i] <= "9":
        num = num * 10 + (ord(s[i]) - 48)
        i += 1
        started = True
    return sign * num if started else 0


def gtp_to_xy(pos):
    """GTP 坐标 -> 内部 ``(x, y)``；``pass`` / 空串 / 非法一律 ``(-1, -1)``。

    **输入**：``"Q16"`` 这类字符串（大小写都可，GTP 列字母跳过 ``I``）；``"pass"`` 也接受。
    **输出**：``x`` = 列（0..18 自左向右）、``y`` = 行（0..18 **自上向下**，与 GTP 行号相反）。
    **跨文件**：``agent._pick_ai_move``（引擎候选 → 内部坐标）、``tools.board_query``、
    ``state.last_played_xy``、``sgf.py`` 的导入导出都经过这里。
    **硬约束**：非法输入**返回哨兵而不是抛异常**——调用方一律先判 ``x < 0`` 再落子。
    """
    p = pos.strip()
    if p == "" or p.lower() == "pass":
        return (-1, -1)
    col = ord(p[0].upper()) - 65
    if col >= 8:
        col -= 1
    row = _to_int(p[1:])
    if col < 0 or col >= SIZE or row < 1 or row > SIZE:
        return (-1, -1)
    return (col, SIZE - row)


def xy_to_gtp(x, y):
    """内部 ``(x, y)`` -> GTP 坐标（例如 ``(15, 3)`` → ``"Q16"``）；``gtp_to_xy`` 的逆运算。

    **跨文件**：``agent._pick_ai_move`` 的兜底选点要转回 GTP 才能写进 ``st.moves``；
    ``sgf.py`` 导出与 ``events`` 的坐标字段也用它。
    **硬约束**：不做边界校验（负数会得到越界字母）；调用方必须先过 ``coords.valid``。
    """
    return letter(x) + str(SIZE - y)


def valid(x, y):
    """坐标是否在棋盘范围内。"""
    return 0 <= x < SIZE and 0 <= y < SIZE

"""共享日程 → 网页（v5.0.2）。

两位助手仍各写自己的 life.db；读取时由 main.py 合并成一张表。这里只负责把那张表
导出成 ``schedule.json``，并把「这次谁处理了资料 / 排了班 / 记录了什么」追加到
``messages.json`` 的留言板。网页（``<repo>/site``）直接 fetch 这两个文件。

设计纪律：
- 任何盘 / JSON / 路径错误都只打日志，绝不让日程主流程失败；
- 只写两个白名单文件（schedule.json / messages.json），不碰用户其它网页文件；
- 留言按时间倒序、最多保留 80 条，重复写入同一句会被跳过（避免每次 GET 都刷一条）。
"""
# 【跨文件】上游：main.py ｜ 下游：— ｜ 总览：docs/PROJECT_MAP.md



import datetime
import json
import os
import time


def _repo_dir():
    """仓库根目录（本文件位于 ``backend/app/``，向上三级即仓库根）。"""
    return os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


# 共享日程网页已并入仓库 site/；仍可用 cfg.schedule_site_dir 覆盖。
DEFAULT_SITE_DIR = os.path.join(_repo_dir(), "site")
MAX_MESSAGES = 80
MAX_TEXT = 300


def _site_dir(cfg=None):
    """取网页输出目录：``cfg.schedule_site_dir`` 非空就用它，否则回落 ``DEFAULT_SITE_DIR``。

    ``cfg`` 缺失 / 属性读取异常都按未配置处理，绝不上抛。
    """
    raw = ""
    try:
        raw = str(getattr(cfg, "schedule_site_dir", "") or "").strip()
    except Exception:                       # noqa: BLE001
        raw = ""
    return raw or DEFAULT_SITE_DIR


def _ensure_dir(path):
    """确保目录存在（``exist_ok=True``）；成功 ``True``，创建失败只打日志并返回 ``False``。"""
    try:
        os.makedirs(path, exist_ok=True)
        return True
    except Exception as e:                  # noqa: BLE001
        print("[ScheduleExport] 创建网页目录失败（已忽略）：%s" % e)
        return False


def _write_json(path, data):
    """以 UTF-8 + 中文不转义 + 两空格缩进写 JSON；成功 ``True``，任何写入异常返回 ``False``。"""
    try:
        with open(path, "w", encoding="utf-8") as f:
            json.dump(data, f, ensure_ascii=False, indent=2)
        return True
    except Exception as e:                  # noqa: BLE001
        print("[ScheduleExport] 写入失败 %s（已忽略）：%s" % (path, e))
        return False


def _clean_item(it):
    """一条合并日程 → 网页白名单字段；非 dict 返回 ``None``（脏行由调用方过滤）。

    **输入**：``main.py`` 合并后的日程行（含 ``assistant_name`` / ``editor`` / ``assistants``）。
    **输出**：只含展示所需字段的 dict；``notes`` 截到 240 字，``editor_name`` 优先取
    ``assistant_name``，否则按 ``editor`` 映射助手名。
    **跨文件**：只被 ``publish_schedule`` 调用，结果写进 ``schedule.json``。
    **硬约束**：不写库、不改入参；数值脏值按 0 / -1 兜底。
    """
    if not isinstance(it, dict):
        return None
    return {
        "id": int(it.get("id", 0) or 0),
        "title": str(it.get("title", "") or ""),
        "date": str(it.get("date", "") or ""),
        "weekday": int(it.get("weekday", -1) or -1),
        "period": str(it.get("period", "") or ""),
        "start_time": str(it.get("start_time", "") or ""),
        "end_time": str(it.get("end_time", "") or ""),
        "location": str(it.get("location", "") or ""),
        "teacher": str(it.get("teacher", "") or ""),
        "notes": str(it.get("notes", "") or "")[:240],
        "status": str(it.get("status", "planned") or "planned"),
        "kind": str(it.get("kind", "task") or "task"),
        "start_ts": float(it.get("start_ts", 0) or 0),
        "editor": str(it.get("editor", "") or ""),
        "editor_name": str(it.get("assistant_name", "") or
                           {"azure": "Azure", "bordeaux": "Bordeaux",
                            "snowink": "Snowink"}.get(str(it.get("editor", "")), "")),
        "assistants": list(it.get("assistants", []) or []),
    }


def publish_schedule(items, assistant_name="", site_dir=None):
    """把合并日程导出到网页目录（默认 ``<repo>/site``；旧 Downloads 目录只做镜像）。"""
    root = str(site_dir or DEFAULT_SITE_DIR)
    if not _ensure_dir(root):
        return False
    rows = [x for x in (_clean_item(it) for it in (items or [])) if x]
    payload = {
        "updated_ts": time.time(),
        "updated": datetime.datetime.now().strftime("%Y-%m-%d %H:%M"),
        "assistant": str(assistant_name or ""),
        "count": len(rows),
        "items": rows,
    }
    return _write_json(os.path.join(root, "schedule.json"), payload)


def _read_messages(path):
    """读留言板 JSON：接受 ``[...]`` 或 ``{"messages": [...]}``；文件缺失 / 坏 JSON 返回 ``[]``。"""
    if not os.path.exists(path):
        return []
    try:
        with open(path, "r", encoding="utf-8") as f:
            data = json.load(f)
        if isinstance(data, dict):
            data = data.get("messages", [])
        return data if isinstance(data, list) else []
    except Exception:                       # noqa: BLE001
        return []


def last_message(author="", site_dir=None):
    """取留言板里指定作者的最新一条（没有则 ``None``）。

    **输入**：``author`` 为空 ⇒ 取任何作者的最新一条；``site_dir`` 缺省用默认网页目录。
    **输出**：留言 dict 或 ``None``；只读，不建目录、不写盘、坏 JSON 按空板处理。
    **跨文件**：上游 ``main._sync_public_site``（给 ``prompts.web_note`` 做「接着上一条」）。
    **硬约束**：不修改留言板；文件缺失不算错误。
    """
    root = str(site_dir or DEFAULT_SITE_DIR)
    who = str(author or "").strip()
    for row in _read_messages(os.path.join(root, "messages.json")):
        if not isinstance(row, dict):
            continue
        if who == "" or str(row.get("author", "")) == who:
            return row
    return None


def append_message(text, author="", site_dir=None, kind="schedule"):
    """追加一条留言板消息（助理处理完日程时调用）。"""
    body = " ".join(str(text or "").split())[:MAX_TEXT]
    if body == "":
        return False
    root = str(site_dir or DEFAULT_SITE_DIR)
    if not _ensure_dir(root):
        return False
    path = os.path.join(root, "messages.json")
    rows = _read_messages(path)
    author = str(author or "").strip() or "助手"
    # 同作者 + 同文本 → 不重复追加（定时重排 / 重试不会刷屏）
    for old in rows:
        if isinstance(old, dict) and str(old.get("author", "")) == author \
                and str(old.get("text", "")) == body:
            return True
    rows.insert(0, {
        "author": author,
        "author_id": {"Bordeaux": "bordeaux", "Snowink": "snowink"}.get(author, "azure"),
        "text": body,
        "kind": str(kind or "schedule"),
        "ts": time.time(),
        "time": datetime.datetime.now().strftime("%m-%d %H:%M"),
    })
    rows = rows[:MAX_MESSAGES]
    return _write_json(path, {"messages": rows})


# 旧网页目录（过渡期镜像）：还在用它的浏览器 / Vercel 部署也能立刻看到新日程。
LEGACY_SITE_DIR = r"C:\Users\ROG\Downloads\my site"


def _mirror_legacy(root):
    """把刚写好的两个 JSON 复制到旧目录；目录不存在 / 与主目录相同就跳过。"""
    legacy = os.path.abspath(LEGACY_SITE_DIR)
    root = os.path.abspath(str(root or ""))
    if root == legacy or not os.path.isdir(legacy):
        return
    import shutil
    for name in ("schedule.json", "messages.json"):
        src = os.path.join(root, name)
        if not os.path.isfile(src):
            continue
        try:
            shutil.copyfile(src, os.path.join(legacy, name))
        except Exception as e:              # noqa: BLE001
            print("[ScheduleExport] 旧网页目录同步失败（已忽略）：%s" % e)


def sync_after_change(items, cfg=None, assistant_name="", note="", kind="schedule"):
    """一次完成：写日程 + 写一条留言。返回是否至少写成功一个文件。"""
    root = _site_dir(cfg)
    ok1 = publish_schedule(items, assistant_name=assistant_name, site_dir=root)
    ok2 = append_message(note, author=assistant_name, site_dir=root, kind=kind) if note else True
    _mirror_legacy(root)
    return bool(ok1 and ok2)

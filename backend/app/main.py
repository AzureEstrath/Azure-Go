"""FastAPI 入口：REST（命令通道）+ WebSocket（事件通道）。

命令通道（REST）——客户端用这些触发后端动作，与 AzureAgent 的方法一一对应：
    POST /api/move        {x, y}           玩家落子（含点评与她应手）
    POST /api/hint                          方向性提示
    POST /api/analyze                       局面分析
    POST /api/chat        {text}            自由聊天
    POST /api/summarize   {note}            对局总结（局末自动归档到棋谱库，与画像开关无关）
    POST /api/undo        {turn}            俗手回档
    POST /api/reset                         重开一局
    POST /api/config      {allow_pass}      允许虚着开关（另见 limit_len / reply_style / think_mode /
                                            joseki_teach / joseki_rate /
                                            emotion_drift / drift_base / drift_max / pv_max_drop /
                                            chat_digest_llm / tools_enabled /
                                            profile_enabled / time_aware_enabled）——后两项是
                                            v3.11.1 的「说话详略三档」与「思考强度三档」，均即时生效
    POST /api/reveal                        落子宣告语音开始（需要 round-trip 的客户端）
    POST /api/interaction {what}           玩家亲密互动（摸头等）
    POST /api/idle                          闲置搭话
    POST /api/peer        {fg_title,ocr,vlm} 窥屏搭话（客户端截屏/OCR/VLM 后交后端组织台词）
    POST /api/mood/tick                     情绪心跳（向基线回落）
    POST /api/review      {on}              进入 / 退出复盘模式（只读回看；期间落子/聊天/闲置/提示/分析被拒）
    POST /api/review/goto {n}               复盘：把第 n 手（含）之后的**只读**快照推一份 state 事件
    GET  /api/review/notes                  复盘：本局逐手存档（move_notes）+ 亏损手账（losses）
    POST /api/review/full/segment {game_id, from, to}  全盘复盘：分析一段棋谱并让 Azure 点评（分段拉取）
    GET  /api/games                         棋谱库列表（首次访问会塞入内置示例局）
    GET  /api/games/{id}                    一盘棋谱全文（moves / meta / notes / losses）
    GET  /api/games/{id}/sgf                导出 SGF（application/x-go-sgf）
    POST /api/games/import {sgf}            导入 SGF（逐手规则校验，非法可读拒绝）
    DELETE /api/games/{id}                  删除一盘棋谱
    POST /api/tts/speak   {text}            试听/手动合成 → 音频（WAV/MP3，按内容嗅探 MIME；合成不出来 → 409）
    GET  /api/tts/audio/{audio_id}          取一条已合成的音频 → 音频（未命中 → 404）
    POST /api/memory/query  {query, k?}     检索长期记忆（管理面；默认关闭时返回空列表）
    POST /api/memory/write  {tag?, text}    手动写一条长期记忆（关闭 / 空文本时被拒）
    GET  /api/memory/stats                  长期记忆体量（行数 / 归档数 / 向量数 / 库路径）
    POST /api/memory/forget {ids?}/{all}    忘掉指定或全部长期记忆
    GET  /api/profile                      玩家棋风画像（只读：各维值 + 置信度 + 最近 N 局记录）
    GET  /api/mood                          当前情绪快照（桌宠用）
    GET  /api/life                          生命时间线快照（状态 / 相对时间 / 最近事件）
    GET  /api/state                         当前棋盘权威快照
    GET  /api/health                        引擎/LLM/长期记忆状态

事件通道（WebSocket /ws）——后端把 13 类事件推给客户端，契约见 events.py：
    message / state / info / estimate / ownership / busy / mood / joseki / tool / token / speech / memory
    / difficulty（连接建立时先发一次 hello 同步；
    若距上次对局够久，紧随 hello 之后还会有一条**主动约战提醒**的 message——只触发一次、模板句、零 LLM 调用）。
    `token` 是可选流式增量（`stream_tokens` 开启时才有，默认关闭；最终内容以 `message` 为准）。
    `speech` 是每条台词的语音（`mode` 为 `openai` 时按 `id` 拉上面那条音频端点；`system` 时用 `text`，
    交给 Windows 系统语音；语音关闭时根本不发），与对应 `message` 同 `turn_id`、`seq` 递增配对。
    `memory` 由记忆管理端点推送，是元数据（不是台词），前端只记日志。

REST 应答统一返回 {"ok": bool, "state": <棋盘快照>}：命令是否被接受由 ok/busy 判断，
台词等内容一律经由 WS 事件送达（音画同步由客户端本地完成）。
"""
# 【跨文件】上游：— ｜ 下游：actions.py、association.py、auto_plan.py、config.py 等 20 个 ｜ 总览：docs/PROJECT_MAP.md



from contextlib import asynccontextmanager

import asyncio
import os
import socket
import sys
import time
import urllib.parse

from fastapi import FastAPI, WebSocket, WebSocketDisconnect
from fastapi.responses import JSONResponse, Response

from . import actions
from . import association as association_mod
from . import auto_plan
from . import boardgame
from . import config as config_mod
from . import coords, events, lanes, persona, prompts, sgf, speech_text
from . import cross_assistant as cross_mod
from . import exam_plan
from . import file_service
from . import full_review
from . import knowledge as knowledge_mod
from . import schedule as schedule_mod
from . import schedule_chat
from . import schedule_learning
from . import schedule_export
from .agent import AzureAgent
from .engine import KataGoEngine
from .game_store import GameStore
from .joseki_progress import JosekiProgress
from .life import LifeStore
from .llm import LLMClient
from .memory_service import MemoryService
from .profile_store import ProfileStore
from .tts import TTSClient, TTS_MODES
from .tts_aliyun import AliyunTTSClient, is_aliyun_mode


def _build_tts(cfg):
    """按 ``tts_mode`` 选客户端：``aliyun`` 走 WebSocket 实时合成，其余沿用原实现。

    两者共享同一套 ``speak() -> {"id","mode"}`` + ``audio(id)`` 契约，所以装配处
    （agent / 两个 TTS 端点 / 前端）完全不需要知道用的是哪家。
    """
    return AliyunTTSClient(cfg) if is_aliyun_mode(cfg) else TTSClient(cfg)


def _audio_media_type(blob: bytes) -> str:
    """按字节嗅探音频 MIME：云端服务常忽略 ``response_format``，不能一律标成 WAV。

    前端 ``TTSClient.play_audio`` 自己按字节解析（WAV/MP3 都认），这里只是让
    ``Content-Type`` 与真实内容一致（阿里云默认回 MP3）。
    """
    if len(blob) >= 12 and blob[:4] == b"RIFF" and blob[8:12] == b"WAVE":
        return "audio/wav"
    if blob[:3] == b"ID3" or (len(blob) >= 2 and blob[0] == 0xFF and (blob[1] & 0xE0) == 0xE0):
        return "audio/mpeg"
    if blob[:4] == b"OggS":
        return "audio/ogg"
    return "audio/wav"


def _int(v, d=-1):
    """把请求体字段安全转为 int；非法（缺省/非数字）时返回默认值，避免畸形请求打成 500。"""
    try:
        return int(v)
    except (TypeError, ValueError):
        return d


# —— v4.1.1 动态排程：事件驱动重排的节流 ——
REPLAN_CHECK_SEC = 300.0       # 每 5 分钟检查一次是否需要重排
REPLAN_COOLDOWN_SEC = 900.0    # 两次自动重排至少间隔 15 分钟


def _schedule_cfg(cfg):
    """自动排班 / 提醒的配置快照（脏值退回与 auto_plan 一致的默认）。"""
    def _i(v, d, lo, hi):
        """整数配置项：转不出来退回默认 ``d``，成功则夹到 ``[lo, hi]``（配置只能收紧）。"""
        try:
            return max(lo, min(hi, int(v)))
        except (TypeError, ValueError):
            return d

    def _f(v, d, lo, hi):
        """浮点配置项：同 ``_i``，另外吞掉 ``OverflowError``（``inf`` 之类）。"""
        try:
            return max(lo, min(hi, float(v)))
        except (TypeError, ValueError, OverflowError):
            return d

    return {
        "days": _i(getattr(cfg, "auto_plan_days", 7), 7, 1, 30),
        "buffer_min": _i(getattr(cfg, "schedule_buffer_min", 45), 45, 0, 240),
        "lock_sec": _f(getattr(cfg, "schedule_lock_hours", 12), 12.0, 0.0, 72.0) * 3600.0,
        "risk_z": _f(getattr(cfg, "schedule_risk_z", 0.0), 0.0, 0.0, 2.0),
        "alpha": _f(getattr(cfg, "schedule_ewma_alpha", 0.35), 0.35, 0.05, 0.95),
        "transition_min": _i(getattr(cfg, "schedule_transition_min", 10), 10, 0, 60),
        "align_min": _i(getattr(cfg, "schedule_align_min", 30), 30, 1, 60),
    }


async def _run_auto_plan(store, cfg, days=None, work_start=None, work_end=None):
    """读库存 → 自动排班 → 写回；params 全部来自配置（测试可注入小库）。"""
    params = _schedule_cfg(cfg)
    items = await asyncio.to_thread(store.list_schedule_plan, 200)
    history = await asyncio.to_thread(store.list_schedule, 200, True, True)
    loader = getattr(store, "load_schedule_stats", None)
    category_stats = await asyncio.to_thread(loader) if callable(loader) else {}
    assoc_bonus = {}
    try:
        patterns = await asyncio.to_thread(store.maybe_refresh_schedule_associations)
        assoc_bonus = association_mod.category_bonus(patterns, gain=1.2)
    except Exception as e:                  # noqa: BLE001 —— 关联只是弱偏好，失败就不加
        print("[Schedule] 关联偏好读取失败（已忽略）：%s" % e)
    res = auto_plan.plan(
        items, now=time.time(),
        days=params["days"] if days is None else days,
        work_start=work_start or auto_plan.DEFAULT_WORK_START,
        work_end=work_end or auto_plan.DEFAULT_WORK_END,
        history=history, category_stats=category_stats,
        risk_z=params["risk_z"], buffer_min=params["buffer_min"],
        lock_sec=params["lock_sec"], transition_min=params["transition_min"],
        align_min=params["align_min"], assoc_bonus=assoc_bonus)
    if res.get("assignments"):
        await asyncio.to_thread(store.update_schedule_plan, res["assignments"])
    return res


def _exam_plan_notice(info):
    """规划创建后的简短说明（AI_NOTICE，无语音）：不抢聊天，不重复生成。"""
    groups = (info or {}).get("groups") or []
    if not groups:
        return ""
    lines = []
    for g in groups[:2]:
        if not isinstance(g, dict):
            continue
        title = str(g.get("title") or "考试")
        count = int(g.get("count") or 0)
        lines.append("给「%s」排了 %d 次复习" % (title, count))
    if not lines:
        return ""
    text = "我按空闲时间" + "、".join(lines) + "，在日程表上标成「规划」。"
    if info.get("asked_scope"):
        text += "范围还不清楚，我先按整体复习；你要是告诉我范围，我再调整。"
    return text


async def _run_exam_plans(app, store, cfg, items, now=None):
    """给新出现的考试条目补 Azure 复习计划；失败只打日志。

    `items` 可能是「本次聊天 / 本次扫描」的新条目；实际排复习时必须用**完整日程**，
    否则只看见新考试、看不见课程 / 约定 / 已有任务，规划会和它们撞车。
    """
    try:
        loader = getattr(store, "list_schedule_plan", None)
        if callable(loader):
            full = list(await asyncio.to_thread(loader, 300) or [])
            if full:
                items = full
    except Exception as e:                  # noqa: BLE001 —— 读不到就用调用方给的条目
        print("[Plan] 完整日程读取失败（按本次条目规划）：%s" % e)
    try:
        info = await asyncio.to_thread(exam_plan.ensure, store, items, cfg, now)
    except Exception as e:                  # noqa: BLE001
        print("[Plan] 复习计划生成失败（已忽略）：%s" % e)
        return {"groups": [], "items": [], "asked_scope": False}
    groups = (info or {}).get("groups") or []
    if groups:
        # 只留最近一个待补充范围的规划；下一轮聊天问一次，之后自动清掉。
        pending = getattr(app.state, "exam_plan_pending", None)
        if not isinstance(pending, dict):
            pending = {}
        for g in groups:
            if isinstance(g, dict) and g.get("group") and not g.get("scope_known"):
                pending[str(g["group"])] = {
                    "title": str(g.get("title") or "考试"),
                    "ts": time.time(),
                }
        app.state.exam_plan_pending = pending
        try:
            agent = getattr(app.state, "agent", None)
            line = _exam_plan_notice(info)
            if agent is not None and line:
                agent._emit(events.message(events.AI_NOTICE, line))
        except Exception as e:              # noqa: BLE001
            print("[Plan] 规划说明发送失败（已忽略）：%s" % e)
    return info


async def _capture_plan_scope(app, text):
    """用户回答了「考试范围」：补进规划备注；只处理一次，不回答就算了。"""
    pending = getattr(app.state, "exam_plan_pending", None)
    if not isinstance(pending, dict) or not pending:
        return
    store = getattr(app.state, "life", None)
    app.state.exam_plan_pending = {}        # 一次性：无论是否识别到范围都清掉
    raw = str(text or "").strip()
    if store is None or len(raw) < 4:
        return
    scope_words = ("范围", "考的是", "包括", "Unit", "unit", "章", "单元",
                   "单词", "语法", "阅读", "听力", "写作", "考点")
    if not any(w in raw for w in scope_words):
        return
    scope = raw[:180]
    changed = 0
    for group, meta in pending.items():
        try:
            changed += int(await asyncio.to_thread(store.update_plan_notes, group, scope))
        except Exception as e:              # noqa: BLE001
            print("[Plan] 规划范围更新失败（已忽略）：%s" % e)
    if changed:
        try:
            agent = getattr(app.state, "agent", None)
            if agent is not None:
                agent._emit(events.message(
                    events.AI_NOTICE, "范围记下了；复习重点按这个调整。"))
        except Exception as e:              # noqa: BLE001
            print("[Plan] 范围确认发送失败（已忽略）：%s" % e)


def _plan_sig(gate):
    """重排闸门的「事件指纹」：只有新待定 / 新逾期 / 需求变化才值得再排。"""
    return (tuple(gate.get("unplanned_ids", [])),
            tuple(gate.get("overdue_ids", [])),
            int(float(gate.get("demand_min", 0.0)) // 30))


# —— v4.2.0 聊天排程：判断与落库都在后端，前端只负责显示 ——

def _start_chat_schedule(app, cfg, agent, text):
    """聊天回复结束后，起一个后台任务判断「这句话要不要排」。

    不阻塞 ``POST /api/chat`` 的 HTTP 回包：聊天回复已经通过 WS 送达，排程补充稍后以
    ``ai_schedule`` 事件追加。因为不 await，客户端不会把「回复慢」误判成「消息没发出去」
    而退回队列重发。
    """
    if not bool(getattr(cfg, "schedule_chat_enabled", True)):
        return
    if getattr(app.state, "life", None) is None:
        return
    if agent is None or not str(text or "").strip():
        return
    try:
        task = asyncio.create_task(_capture_chat_schedule(app, cfg, agent, text))
    except Exception as e:                  # noqa: BLE001 —— 建任务失败不影响聊天
        print("[Schedule] 聊天排程任务创建失败（已忽略）：%s" % e)
        return
    tasks = getattr(app.state, "chat_capture_tasks", None)
    if tasks is None:
        tasks = set()
        app.state.chat_capture_tasks = tasks
    tasks.add(task)
    task.add_done_callback(tasks.discard)


def _last_reply_text(agent):
    """最近一条**助手**台词（判断「她上一句是不是露怯」用；没有返回空串）。"""
    try:
        hist = list(getattr(getattr(agent, "st", None), "chat_history", []) or [])
    except Exception:                       # noqa: BLE001
        return ""
    for m in reversed(hist):
        if isinstance(m, dict) and str(m.get("role", "")) == "assistant":
            return str(m.get("content", "") or "")
    return ""


def _start_chat_knowledge(app, agent, text):
    """聊天结束后按需在后台查一次知识（v4.6.0）。

    只在明确的知识问句、或她上一句露怯时触发（``knowledge.need`` 是纯规则）；
    没有 token / cookie 时 ``available`` 为假，这里直接返回，**不发任何网络请求**。
    查证不占 ``busy``、不拖慢 HTTP 回包；任务与聊天排程共用同一个退出取消集合。
    """
    ks = getattr(app.state, "knowledge", None)
    if ks is None or not bool(getattr(ks, "available", False)):
        return
    if not str(text or "").strip():
        return
    try:
        if not knowledge_mod.need(text, _last_reply_text(agent)):
            return
    except Exception as e:                  # noqa: BLE001 —— 判断失败就当不需要查
        print("[Knowledge] 触发判断失败（已忽略）：%s" % e)
        return
    try:
        task = asyncio.create_task(_capture_chat_knowledge(ks, text))
    except Exception as e:                  # noqa: BLE001 —— 建任务失败不影响聊天
        print("[Knowledge] 查证任务创建失败（已忽略）：%s" % e)
        return
    tasks = getattr(app.state, "chat_capture_tasks", None)
    if tasks is None:
        tasks = set()
        app.state.chat_capture_tasks = tasks
    tasks.add(task)
    task.add_done_callback(tasks.discard)


async def _capture_chat_knowledge(ks, text):
    """后台查证 + 写结构化记忆；任何失败只打日志，绝不影响聊天。"""
    try:
        await ks.lookup_and_remember_async(text)
    except asyncio.CancelledError:
        raise
    except Exception as e:                  # noqa: BLE001
        print("[Knowledge] 后台查证失败（已忽略）：%s" % e)


def _recent_chat_text(agent, limit=8):
    """把最近几轮对话拼成一段**取消判断**用的上下文（当前这句已包含在 chat_history 里）。"""
    try:
        hist = list(getattr(getattr(agent, "st", None), "chat_history", []) or [])
    except Exception:                       # noqa: BLE001
        hist = []
    lines = []
    for m in hist[-max(2, int(limit or 8)):]:
        if not isinstance(m, dict):
            continue
        txt = str(m.get("content", "") or "").strip()
        if txt:
            lines.append(txt[:160])
    return " / ".join(lines)


async def _capture_chat_schedule(app, cfg, agent, text):
    """聊天 → 日程：判断、写库、按需自动排班、写记忆、发一条 ``ai_schedule`` 补充。

    单用户桌面场景，用一把锁串行多个后台判断，避免两条聊天同时触发全量重排。
    """
    life = getattr(app.state, "life", None)
    llm = getattr(agent, "llm", None)
    if life is None or llm is None:
        return
    # v4.7.0：上一轮问过的「考试范围」只在本轮处理一次；不答就算了。
    await _capture_plan_scope(app, text)
    # v4.4.1：日程判断是用户能看见的结果，优先于后台情绪精修。后者若已占住本地单槽
    # LLM，排程判断会直接超时（实测「这次没计入日程」）。
    try:
        cancel = getattr(agent, "cancel_background_llm", None)
        if callable(cancel):
            cancel()
    except Exception as e:              # noqa: BLE001 —— 取消失败不影响排程
        print("[Schedule] 让出后台 LLM 失败（已忽略）：%s" % e)
    lock = getattr(app.state, "chat_capture_lock", None)
    if lock is None:
        lock = asyncio.Lock()
        app.state.chat_capture_lock = lock
    async with lock:
        now = time.time()
        print("[Schedule] 开始判断：%s" % str(text or "")[:30])
        context = _recent_chat_text(agent)
        # v4.2.7：先看「这句话是不是在取消已有的日程」——规则匹配现有标题，
        # 拿不准才让 LLM 结合最近对话判断；课程等固定项不在这里取消。
        try:
            candidates = await asyncio.to_thread(life.list_schedule, 200)
            cancel_ids = await schedule_chat.extract_cancellations(
                llm, text, context, candidates, now=now)
        except Exception as e:              # noqa: BLE001 —— 取消判断失败不影响新增
            print("[Schedule] 聊天取消判断异常（已忽略）：%s" % e)
            candidates, cancel_ids = [], []
        if cancel_ids:
            by_id = {int(it.get("id", 0) or 0): it for it in candidates if isinstance(it, dict)}
            cancelled = []
            for sid in cancel_ids:
                try:
                    ok_cancel = await asyncio.to_thread(life.set_schedule_status, sid, "cancelled")
                except Exception as e:      # noqa: BLE001
                    print("[Schedule] 取消日程失败（已忽略）：%s" % e)
                    ok_cancel = False
                if ok_cancel and sid in by_id:
                    cancelled.append(by_id[sid])
                    # v4.3.0（F）：取消后让对应的旧日程记忆失效，并留一条「已取消」的审计记忆；
                    # 召回层只认 active，所以之后不会再拿旧安排当有效事实。
                    mem = getattr(app.state, "memory", None)
                    if mem is not None and bool(getattr(mem, "available", False)):
                        try:
                            await asyncio.to_thread(mem.supersede_schedule_item, by_id[sid])
                            await asyncio.to_thread(mem.remember_cancellation, by_id[sid])
                        except Exception as e:      # noqa: BLE001 —— 记忆失败不影响取消
                            print("[Schedule] 取消日程记忆更新失败（已忽略）：%s" % e)
            if cancelled:
                line = schedule_chat.cancellation_confirmation(cancelled)
                if line:
                    try:
                        agent._emit(events.message(events.AI_SCHEDULE, line))
                    except Exception as e:  # noqa: BLE001
                        print("[Schedule] 取消日程刷新事件发送失败（已忽略）：%s" % e)
                return
        try:
            # v4.5.0：带上最近几轮（理解「这个 / 那个」）和现有待细化的条目，
            # 让「活动是参加心理课」写回同一条占位日程，而不是另建一条。
            items = await schedule_chat.extract(
                llm, text, now=now, context_text=context,
                candidates=schedule_chat.refine_candidates(candidates, now=now),
                assistant_name=cfg.assistant_name)
        except Exception as e:              # noqa: BLE001 —— 判断失败只打日志
            print("[Schedule] 聊天日程判断异常（已忽略）：%s" % e)
            return
        print("[Schedule] 抽取结果 %d 条" % len(items or []))
        if not items:
            return
        try:
            saved = await asyncio.to_thread(life.upsert_schedule, items, "chat")
        except Exception as e:              # noqa: BLE001
            print("[Schedule] 聊天日程写入失败（已忽略）：%s" % e)
            return
        print("[Schedule] 写入 %d 条" % len(saved or []))
        if not saved:
            return
        # 只有「没有明确时刻」的条目才需要排班；已约定 15:00 的会议不该顺带扰动其他任务。
        needs_plan = any(not str(it.get("start_time", "")).strip() for it in items)
        if needs_plan and bool(getattr(cfg, "auto_plan_enabled", True)):
            try:
                await _run_auto_plan(life, cfg)
            except Exception as e:          # noqa: BLE001 —— 排班失败仍保留已写入的条目
                print("[Schedule] 聊天后排班失败（已忽略）：%s" % e)
        # 重读一遍：自动排班可能刚给待定项写了新的 when_text / start_ts。
        try:
            current = await asyncio.to_thread(life.list_schedule_plan, 200)
            ids = {int(x.get("id", 0)) for x in saved if isinstance(x, dict)}
            rows = [x for x in current if int(x.get("id", 0)) in ids]
        except Exception:                   # noqa: BLE001
            rows = []
        rows = rows or saved
        mem = getattr(app.state, "memory", None)
        if mem is not None and bool(getattr(mem, "available", False)):
            for it in rows:
                try:
                    await asyncio.to_thread(mem.remember_fact,
                                            schedule_mod.memory_text(it), "schedule",
                                            schedule_mod.memory_meta(it))
                except Exception:           # noqa: BLE001 —— 记忆失败不影响排程
                    pass
        line = schedule_chat.confirmation(rows)
        if line:
            try:
                agent._emit(events.message(events.AI_SCHEDULE, line))
            except Exception as e:          # noqa: BLE001
                print("[Schedule] 聊天排程补充发送失败（已忽略）：%s" % e)
        # v5.1.2：聊天抽到的日程也要刷新网页——之前只落库 + 发 ai_schedule，
        # schedule.json 一直停在旧内容，网页上看起来就是「整理不出日程」。
        # 注意：本函数在 create_app 之外，不能直接调闭包 _sync_public_site，走 app.state 注入。
        sync_public = getattr(app.state, "sync_public_site", None)
        if callable(sync_public):
            sync_public("plan", {"count": len(rows)})
        # v4.7.0：新考试条目 → Azure 自己排一组复习（owner=azure，可整组取消）。
        try:
            await _run_exam_plans(app, life, cfg, rows, now=now)
        except Exception as e:              # noqa: BLE001 —— 规划失败不拖累已写入的日程
            print("[Schedule] 考试复习规划失败（已忽略）：%s" % e)
        if callable(sync_public):
            sync_public("plan", {"count": len(rows)})


def _harden_stdout() -> None:
    """把标准输出的**编码错误策略**改成 ``replace``（v3.9.0）：日志打不出某个字符时不再抛异常。

    中文 Windows 的控制台 / 重定向文件是 cp936（``errors="strict"``），而日志里会带 emoji
    （如台词原文的 ``📋``）：``print`` 一旦遇到装不下的字符就抛 ``UnicodeEncodeError``。这些
    ``print`` 遍布在回合的调用链上——``llm.py`` 打服务商错误体、``profile_store.py`` /
    ``joseki_progress.py`` / ``memory.py`` 的 ``print("[…] …%s" % e)``——异常一路冒到公开方法，
    轻则丢一句日志、重则把整回合（连同写对局记录 / 画像融合）打挂。

    **只改 ``errors``、不动编码**：终端该用什么编码还用什么编码，只是把打不出的字符替换成
    ``?``，丢一个字符好过打挂一回合。带守卫：解释器 / 测试里被换过的 ``sys.stdout``（没有
    ``reconfigure``）或已关闭的流一律跳过，绝不让加固本身变成新故障。只在启动路径调用一次。
    """
    try:
        if hasattr(sys.stdout, "reconfigure"):
            sys.stdout.reconfigure(errors="replace")
    except Exception:                       # noqa: BLE001 —— 加固失败不是故障，照常启动
        pass


async def _schedule_reminder_loop(app, cfg):
    """后台事务提醒 / 自动留档循环（v4.1.0）。

    - 每 15 秒看一次「已到点 / 即将到点（提前 60 秒）」且未提醒的日程；
    - 她正在对局 / 聊天（``busy``）时这一轮跳过，等下一轮，不抢生成锁；
    - 提醒文本由 `agent.remind_schedule()` 生成（LLM 失败自动退回模板），发 `ai_remind`；
    - 每小时自动留档 7 天前的条目，每天清理一次超过保留期的归档；
    - 每 5 分钟过一次事件闸门：新待定 / 逾期 / 容量不足才重排，两次重排至少隔 15 分钟。
    任何异常只打日志；循环本身绝不退出（除非被 cancel）。
    """
    last_archive = 0.0
    last_clean = 0.0
    last_memory_maint = 0.0
    last_plan_check = 0.0
    last_plan_ts = 0.0
    last_plan_sig = None
    plan_cfg = _schedule_cfg(cfg)
    while True:
        await asyncio.sleep(15.0)
        life = getattr(app.state, "life", None)
        agent = getattr(app.state, "agent", None)
        if life is None or agent is None:
            continue
        now = time.time()
        try:
            if now - last_archive >= 3600.0:
                days = max(1, int(getattr(cfg, "schedule_archive_days", 7) or 7))
                await asyncio.to_thread(life.auto_archive, now, days)
                last_archive = now
            if now - last_clean >= 86400.0:
                keep = max(1, int(getattr(cfg, "schedule_retention_days", 30) or 30))
                await asyncio.to_thread(life.cleanup_schedule, keep, False, now)
                last_clean = now
            # v5.1.7：Dream 维护（每 6 小时）——遗忘衰减只休眠、不物理删除。
            if now - last_memory_maint >= 21600.0:
                mem = getattr(app.state, "memory", None)
                maint = getattr(mem, "maintain", None)
                if callable(maint):
                    info = await asyncio.to_thread(maint, now)
                    if isinstance(info, dict) and int(info.get("dormant") or 0) > 0:
                        print("[Memory] Dream 维护：%d 条情景转入 dormant"
                              % int(info.get("dormant") or 0))
                last_memory_maint = now
        except Exception as e:              # noqa: BLE001
            print("[Schedule] 自动留档 / 清理失败（已忽略）：%s" % e)
        if bool(getattr(agent, "busy", False)):
            continue
        # 事件驱动滚动重排（v4.1.1）：只重排未来 1~3 天，锁窗内的自动安排不动。
        if bool(getattr(cfg, "auto_plan_enabled", True)) and \
                now - last_plan_check >= REPLAN_CHECK_SEC:
            last_plan_check = now
            try:
                gate_items = await asyncio.to_thread(life.list_schedule_plan, 200)
                gate = await asyncio.to_thread(
                    auto_plan.should_replan, gate_items, now,
                    min(3, plan_cfg["days"]), buffer_min=plan_cfg["buffer_min"],
                    transition_min=plan_cfg["transition_min"])
                sig = _plan_sig(gate)
                if gate.get("trigger") and sig != last_plan_sig and \
                        now - last_plan_ts >= REPLAN_COOLDOWN_SEC:
                    # 事件驱动只重排未来 1~3 天；更远的自动安排视为已承诺，不扰动。
                    plan_days = min(3, plan_cfg["days"])
                    res = await _run_auto_plan(life, cfg, days=plan_days)
                    last_plan_ts = now
                    # 重排后重新取一次指纹，避免同一批事件在冷却结束后又触发一次。
                    after = await asyncio.to_thread(life.list_schedule_plan, 200)
                    gate2 = await asyncio.to_thread(
                        auto_plan.should_replan, after, time.time(),
                        min(3, plan_cfg["days"]), buffer_min=plan_cfg["buffer_min"],
                        transition_min=plan_cfg["transition_min"])
                    last_plan_sig = _plan_sig(gate2)
                    print("[Schedule] 事件触发重排（%s）：安排 %d 条" % (
                        ",".join(gate.get("reasons", [])) or "unknown",
                        len(res.get("assignments", []))))
                elif not gate.get("trigger"):
                    last_plan_sig = sig
            except Exception as e:          # noqa: BLE001
                print("[Schedule] 自动重排失败（已忽略）：%s" % e)
        try:
            due = await asyncio.to_thread(life.due_reminders, now, 600.0, 60.0)
        except Exception as e:              # noqa: BLE001
            print("[Schedule] 到点提醒读取失败（已忽略）：%s" % e)
            continue
        for it in due:
            if bool(getattr(agent, "busy", False)):
                break
            try:
                await agent.remind_schedule(it, now=now)
                await asyncio.to_thread(life.mark_reminded, it.get("id"), now)
            except asyncio.CancelledError:
                raise
            except Exception as e:          # noqa: BLE001
                print("[Schedule] 到点提醒发送失败（已忽略）：%s" % e)


# 画像面板（``GET /api/profile``）随各维一起带回来的**最近对局记录**条数（v3.9.0，设计 §6.4 / O20）。
# 口径（修复轮 1 / Minor #2 降级，别说成「每维的来源」）：这是**全局最近 N 局**——``profile`` 表
# 没有局 id 列，**逐维**溯源本来就做不到；面板据此只显示「这份画像基于最近哪几局」。
# 只带可读字段，不带 ``moves`` / ``per_move_ms`` 两列（面板不画棋谱，没必要传长 JSON）。
PROFILE_SOURCE_GAMES = 20


def _local_llm_port(cfg) -> int:
    """本机聊天 LLM 的端口；云端地址 / 解析失败返回 0（不参与自动重拉）。"""
    from urllib.parse import urlparse
    try:
        u = urlparse(str(getattr(cfg, "llm_base_url", "") or ""))
        if (u.hostname or "").lower() not in ("127.0.0.1", "localhost", "::1"):
            return 0
        return int(u.port or (443 if u.scheme == "https" else 80))
    except Exception:                       # noqa: BLE001
        return 0


def _llm_port_open(port: int, timeout: float = 0.5) -> bool:
    try:
        with socket.create_connection(("127.0.0.1", int(port)), timeout=timeout):
            return True
    except Exception:                       # noqa: BLE001
        return False


def _spawn_llm_starter(port: int) -> bool:
    """拉起仓库内 ``tools/start_llm_server.py``（自带锁 + 重试，重复调用幂等）。"""
    import subprocess
    root = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    starter = os.path.join(root, "tools", "start_llm_server.py")
    if not os.path.isfile(starter):
        return False
    try:
        subprocess.Popen(
            [sys.executable, starter, "--port", str(port), "--threads", "16"],
            cwd=root, creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return True
    except Exception as e:                  # noqa: BLE001
        print("[LLM] 自动重拉失败（已忽略）：%s" % e)
        return False


async def _llm_guard_loop(app, cfg):
    """v5.1.1：本地 llama-server 掉线看护（只在 8000 主后端跑，避免三份重复拉）。

    ROCm 偶发 `unspecified launch failure` 会把 8080 进程带走；聊天侧已经做了
    0.35 秒快拦，这里负责在后台把它重新拉起来，恢复后下一次聊天自动可用。
    """
    port = _local_llm_port(cfg)
    if port <= 0:
        return
    last_try = 0.0
    while True:
        await asyncio.sleep(20)
        if _llm_port_open(port):
            continue
        if time.monotonic() - last_try < 60:
            continue
        last_try = time.monotonic()
        if _spawn_llm_starter(port):
            print("[LLM] 检测到 %d 端口掉线，已触发后台重拉" % port)


def create_app(cfg=None, engine=None, llm=None, agent=None, tts=None, autostart=True, memory=None,
               game_store=None, life=None, knowledge=None):
    """构造应用；测试可注入 stub 引擎/LLM/agent/memory/tts/game_store（autostart=False 跳过引擎启动）。

    ``memory`` 显式传入时优先于 lifespan 构造的 ``MemoryService``（测试 seam）：
    ``agent`` 分支也不再覆盖它。``tts`` 同理——显式传入的假 TTS 优先；不传时 lifespan
    按 ``tts_mode`` 构造客户端（``aliyun`` → ``AliyunTTSClient``，其余 → ``TTSClient``），
    **两个分支**（自建 agent / 注入 agent）都把它挂到 agent 上（T16）。
    定式族计数（T5）没有 seam、也没有开关：lifespan 无条件构造 ``JosekiProgress()``（构造期不碰
    磁盘），**两个分支**都挂同一个实例（有开关就等于能悄悄关掉教学记忆，设计 §8.4 明确不设）。
    ``life`` 是生命时间线的测试 seam：显式注入优先；``autostart=False`` 且不注入 ⇒ 不碰真实
    ``data/life.db``。
    """
    cfg = cfg if cfg is not None else config_mod.AzureConfig.load()

    @asynccontextmanager
    async def lifespan(app: FastAPI):
        """应用生命周期：装配全部子服务 → 绑定 ``app.state`` → 等 KataGo 就绪 → 退出时收口。

        **装配顺序有依赖**：``prompts.configure(cfg)`` 必须最先（两位助手的人设 / 铁律都在那一刻定），
        然后才是记忆 / 生命时间线 / 近况 / TTS / 定式计数 / 画像 / 棋谱库 / agent。
        **跨文件**：``AzureAgent`` / ``MemoryService`` / ``LifeStore`` / ``TTSClient`` /
        ``JosekiProgress`` / ``ProfileStore`` / ``GameStore`` / ``CrossAssistantService``。
        **硬约束**：① ``autostart=False``（测试装配）时不碰真实 ``data/*.db``；
        ② 退出时取消 ``cross_tasks`` / ``chat_capture_tasks`` 并关库、关 httpx——漏掉会留孤儿任务；
        ③ 引擎探活最长等 180 秒，**期间不绑端口**（看起来像「没起来」是正常的）。
        """
        prompts.configure(cfg)
        # 长期记忆：显式注入优先；默认关闭时零开销（不建库、不调接口）
        mem = memory if memory is not None else MemoryService(cfg)
        app.state.memory = mem
        # 生命时间线（拟人化 P0）：显式注入优先；生产装配**无条件**建库（不受 memory_enabled 影响）。
        # autostart=False 是测试装配：未显式注入就不碰真实 data/life.db，保持门卫零副作用。
        life_store = life if life is not None else (LifeStore(cfg.life_db_path) if autostart else None)
        app.state.life = life_store
        # 另一位助手的近况（v4.8.0）：空闲时只读对方的元数据并写进自己的记忆。
        # 测试装配（autostart=False）默认关闭，保持门卫零副作用；显式注入 memory 时仍可用。
        app.state.cross = cross_mod.CrossAssistantService(
            cfg, mem, enabled=bool(getattr(cfg, "cross_assistant_enabled", True) and autostart))
        app.state.cross_tasks = set()

        async def _bootstrap_cross() -> None:
            """启动后台先观察一次对方的元数据：不用等玩家先闲聊，模型就能知道对方存在 / 近况。"""
            await asyncio.sleep(1.5)
            try:
                await app.state.cross.maybe_observe("startup")
            except Exception as e:              # noqa: BLE001 —— 近况观察绝不影响启动
                print("[Cross] 启动观察失败（已忽略）：%s" % e)

        if app.state.cross.enabled:
            _cross_boot = asyncio.create_task(_bootstrap_cross())
            app.state.cross_tasks.add(_cross_boot)
            _cross_boot.add_done_callback(
                lambda t: app.state.cross_tasks.discard(t))
        # 聊天排程的后台判断（v4.2.0）：单用户场景用一把锁串行；退出时一并取消。
        app.state.chat_capture_lock = asyncio.Lock()
        app.state.chat_capture_tasks = set()
        # 云端语音：显式注入优先（测试用假 TTS）；默认关闭时 speak() 零请求
        tts_client = tts if tts is not None else _build_tts(cfg)
        app.state.tts = tts_client
        # 定式族计数（T5）：**无条件装配**、不设开关（设计 §8.4）；构造期不碰磁盘——
        # 库目录 / 库文件只在真正 bump 时才按需创建（tick 只读时连目录都不建）。
        joseki_progress = JosekiProgress(getattr(cfg, "joseki_db_path", ""))
        app.state.joseki_progress = joseki_progress
        # 玩家棋风画像（v3.9.0）：**无条件装配**——构造期不碰磁盘、库按需懒建 ⇒ 关着时零开销；
        # 与 `memory.db` **解耦**（不读 `memory_enabled`，设计 §五 I）。**写入只在 `summarize()`
        # 且 `profile_enabled=true` 时发生**；`GET /api/profile` 始终可读（关着 / 无画像 ⇒ 空结果）。
        profile_store = ProfileStore(cfg.profile_db_path)
        app.state.profile_store = profile_store
        # 棋谱库（v3.11.5）：无开关、独立文件；构造期不碰磁盘（首列 / 首次导入 / 局末归档才建库）。
        # `autostart=False` 是测试装配：**未显式注入就不落真实库**，免得全量门卫往 data/games.db 写对局；
        # 显式注入（测试自己的临时库）照常使用。
        gstore = game_store if game_store is not None else (
            GameStore(cfg.game_db_path) if autostart else None)
        app.state.game_store = gstore
        if agent is None:
            eng = engine if engine is not None else KataGoEngine(cfg.katago_url, cfg.katago_token, cfg.max_visits, cfg.katago_timeout_ms)
            cli = llm if llm is not None else LLMClient(cfg.llm_base_url, cfg.llm_model, cfg.llm_api_key,
                                                         timeout_sec=cfg.llm_timeout_sec,
                                                         think_mode=cfg.llm_think_mode,
                                                         base_extra_body=cfg.llm_extra_body,
                                                         think_extra_body=cfg.llm_think_extra_body)
            app.state.agent = AzureAgent(eng, cli, events.EventBus(), joseki_teach=cfg.joseki_teach,
                                         joseki_rate=cfg.joseki_rate,
                                         tools_enabled=cfg.tools_enabled, max_tool_calls=cfg.max_tool_calls,
                                         stream_tokens=cfg.stream_tokens,
                                         pv_max_visits=cfg.pv_max_visits,
                                         emotion_drift=cfg.emotion_drift,
                                         drift_base=cfg.drift_base, drift_max=cfg.drift_max,
                                         pv_max_drop=cfg.pv_max_drop,
                                         emotion_style=cfg.emotion_style,
                                         chat_digest_llm=cfg.chat_digest_llm,
                                         profile_enabled=cfg.profile_enabled,
                                         time_aware_enabled=cfg.time_aware_enabled,
                                         persona_enabled=(cfg.persona_enabled and autostart),
                                         persona_relationship_enabled=cfg.persona_relationship_enabled,
                                         persona_address_name=cfg.persona_address_name,
                                         reply_style=cfg.reply_style,
                                         memory=mem, tts=tts_client,
                                         joseki_progress=joseki_progress,
                                         life=life_store)
            app.state.agent.profile_store = profile_store   # v3.9.0：画像库无条件接上（懒建库、零开销）
            app.state.agent.game_store = gstore             # v3.11.5：棋谱库同样无条件接上（懒建库）
            app.state.agent.cross_assistant_enabled = bool(
                getattr(cfg, "cross_assistant_enabled", True) and autostart)
            app.state.agent.player_name = cfg.prompt_user_name
            app.state.agent.pet_chat_tts_prebuilt = bool(cfg.pet_chat_tts_prebuilt)
            app.state.agent.pet_chat_think_level = int(cfg.pet_chat_think_level)
            app.state.agent.aesthetic_enabled = bool(cfg.aesthetic_enabled)
            _adaptive = getattr(app.state.agent, "configure_adaptive", None)
            if callable(_adaptive):                     # v3.11.5：默认关；关着＝落点与现状一致
                _adaptive(cfg.adaptive_difficulty, cfg.adaptive_difficulty_base,
                          cfg.adaptive_difficulty_spread)
            if autostart:
                ok = await eng.start()
                if not ok:
                    print("[KataGo] 云服务不可用：" + eng.last_error())
        else:
            app.state.agent = agent
            app.state.agent.memory = mem         # 注入的 agent 也接上同一个实例（显式 memory= 优先）
            app.state.agent.cross_assistant_enabled = bool(
                getattr(cfg, "cross_assistant_enabled", True) and autostart)
            app.state.agent.tts = tts_client     # 注入的 agent 同样接上（显式 tts= 优先）
            app.state.agent.joseki_progress = joseki_progress   # T5：注入的 agent 也接上同一个实例
            app.state.agent.life = life_store    # P0：注入的 agent 也接上同一条生命时间线（None ⇒ 不启用）
            app.state.agent.pet_chat_tts_prebuilt = bool(cfg.pet_chat_tts_prebuilt)
            app.state.agent.pet_chat_think_level = int(cfg.pet_chat_think_level)
            app.state.agent.profile_store = profile_store       # v3.9.0：画像库同样无条件接上
            # 人格化：测试装配（autostart=False）不读真实 profile.db，也不改提示词；
            # 生产在下面统一 load_persona() 读一次跨局状态。
            app.state.agent.persona_enabled = bool(cfg.persona_enabled and autostart)
            app.state.agent.aesthetic_enabled = bool(cfg.aesthetic_enabled and autostart)
            app.state.agent.persona_relationship_enabled = bool(cfg.persona_relationship_enabled)
            app.state.agent.persona_address_name = str(cfg.persona_address_name or "").strip()[:16]
            app.state.agent.player_name = cfg.prompt_user_name
            app.state.agent.pet_chat_tts_prebuilt = bool(cfg.pet_chat_tts_prebuilt)
            app.state.agent.pet_chat_think_level = int(cfg.pet_chat_think_level)
            # v3.9.0：画像 / 时间感知两个开关同样以 cfg 为准（关着＝现状）
            app.state.agent.profile_enabled = bool(cfg.profile_enabled)
            app.state.agent.time_aware_enabled = bool(cfg.time_aware_enabled)
            _adaptive = getattr(app.state.agent, "configure_adaptive", None)
            if callable(_adaptive):                     # v3.11.5：注入 agent 也按配置接通
                _adaptive(cfg.adaptive_difficulty, cfg.adaptive_difficulty_base,
                          cfg.adaptive_difficulty_spread)
        # 知识查证（v4.6.0）：显式注入优先；没有 token / cookie 时 available=False，
        # 后台查证与注入都不发生（零网络请求、提示词逐字符不变）。
        ks = knowledge if knowledge is not None else knowledge_mod.KnowledgeService(
            cfg, memory=mem, llm=getattr(app.state.agent, "llm", None))
        app.state.knowledge = ks
        try:
            app.state.agent.knowledge = ks
        except Exception as e:                  # noqa: BLE001 —— 假 agent 不能挂属性就算了
            print("[Knowledge] 挂到 agent 失败（已忽略）：%s" % e)
        # 人格化：生产装配读一次跨局状态（关系 / 情绪余温 / 互动数）。
        # 测试装配（autostart=False）刻意不读真实 profile.db，保持门卫与提示词逐字符不变。
        if autostart:
            _load_persona = getattr(app.state.agent, "load_persona", None)
            if callable(_load_persona):
                await _load_persona()
            # P0：跨重启的情绪余温（生命时间线里最后一次落盘的 v/c/a）。
            _load_life = getattr(app.state.agent, "load_life", None)
            if callable(_load_life):
                _load_life()
            # 共享记忆的连续性：把最近聊天灌回 chat_history（桌宠 ↔ 围棋 ↔ 重启后）。
            # 记忆关闭 / 库不可用时是空操作（提示词逐字符不变）。
            _load_chats = getattr(app.state.agent, "load_recent_chat_history", None)
            if callable(_load_chats):
                await asyncio.to_thread(_load_chats)
        # 后台事务提醒 / 自动留档（生产装配才起；测试 autostart=False 保持零副作用）。
        reminder_task = None
        if autostart and life_store is not None and bool(
                getattr(cfg, "schedule_reminder_enabled", True)):
            reminder_task = asyncio.create_task(_schedule_reminder_loop(app, cfg))
        app.state.reminder_task = reminder_task
        # v5.1.1：主后端（8000）负责本机 LLM 掉线看护；测试装配不起。
        llm_guard_task = None
        if autostart and os.environ.get("COMPASSISTANT_PORT", "8000") == "8000":
            llm_guard_task = asyncio.create_task(_llm_guard_loop(app, cfg))
        app.state.llm_guard_task = llm_guard_task
        yield
        if llm_guard_task is not None:
            llm_guard_task.cancel()
            try:
                await llm_guard_task
            except asyncio.CancelledError:
                pass
        if reminder_task is not None:
            reminder_task.cancel()
            try:
                await reminder_task
            except asyncio.CancelledError:
                pass
        # 聊天排程判断是后台任务：退出前取消，避免它继续往已经关闭的库里写。
        for task in list(getattr(app.state, "chat_capture_tasks", set()) or []):
            task.cancel()
        for task in list(getattr(app.state, "chat_capture_tasks", set()) or []):
            try:
                await task
            except (asyncio.CancelledError, Exception):   # noqa: BLE001
                pass
        # 另一位助手的近况观察同样是后台任务：退出前取消，别让它往关闭中的库写。
        for task in list(getattr(app.state, "cross_tasks", set()) or []):
            task.cancel()
        for task in list(getattr(app.state, "cross_tasks", set()) or []):
            try:
                await task
            except (asyncio.CancelledError, Exception):   # noqa: BLE001
                pass
        if autostart:
            _save_life = getattr(app.state.agent, "save_life", None)
            if callable(_save_life):
                _save_life()
        if life_store is not None:
            life_store.close()
        mem.close()                              # 退出时收尾（可重复调用）
        await tts_client.close()                 # 语音客户端**无条件**关闭（autostart 为假时也要关）
        if autostart:
            await app.state.agent.katago.shutdown()
            await app.state.agent.llm.close()

    app = FastAPI(title="%s 后端" % cfg.assistant_name, lifespan=lifespan)
    app.state.cfg = cfg                      # 启动日志 / 调试读当前助手身份（create_app 内的 cfg 不外泄）
    file_scan_lock = asyncio.Lock()          # 资料扫描是长任务：同一时刻只允许一批

    def _schedule_cross(trigger: str) -> None:
        """空闲时后台观察另一位助手；不占 busy、不阻塞响应、失败只打日志。"""
        svc = getattr(app.state, "cross", None)
        if svc is None or not bool(getattr(svc, "enabled", False)):
            return
        try:
            task = asyncio.create_task(svc.maybe_observe(str(trigger or "idle")))
            tasks = getattr(app.state, "cross_tasks", None)
            if tasks is not None:
                tasks.add(task)
                task.add_done_callback(lambda t: tasks.discard(t))
        except Exception as e:              # noqa: BLE001 —— 近况观察绝不影响任何端点
            print("[Cross] 后台任务创建失败（已忽略）：%s" % e)

    def a():
        """取当前 agent 的快捷方式（**唯一实例**，测试也会替换 ``app.state.agent``）。"""
        return app.state.agent

    def ok():
        """REST 统一应答：``{"ok": true, "busy": …, "state": <权威快照>}``。

        **硬约束**：所有命令型端点都回这个形状——前端据 ``busy`` 决定锁不锁棋盘，
        据 ``state`` 重同步；台词一律走 WS，不放进应答。
        """
        s = a()
        return {"ok": True, "busy": s.busy, "state": s.st.payload()}

    def mem_store():
        """记忆库；未启用 / 未装配时为 ``None``（健康面与管理端点据此退化为空结果）。"""
        return getattr(getattr(app.state, "memory", None), "store", None)

    def memory_rows() -> int:
        """长期记忆行数：未启用 / 库不可用时为 0（健康面绝不上抛）。"""
        store = mem_store()
        if store is None:
            return 0
        try:
            return int(store.stats().get("rows", 0) or 0)
        except Exception:                       # noqa: BLE001
            return 0

    def _llm_alive(s) -> bool:
        """LLM 是否可达（缓存 15 秒）：本机只做 TCP 探活，云端走轻量 ``GET /models``。

        健康检查每几秒就会被前端 / dev_local 轮询一次；本机 llama-server 单槽位，
        直接请求 ``/v1/models`` 会和聊天抢槽位，所以仍只回答「8080 有没有人听着」。
        v6.0.5 API 版：云端地址没有本机端口语义，改用 ``GET /models`` + 鉴权头验证
        「网络通 + Key 可用」（失败/401 报 false，前端会提示模型未就绪）。
        """
        now = time.time()
        cache = getattr(app.state, "llm_probe", None)
        if isinstance(cache, dict) and now - float(cache.get("ts", 0) or 0) < 15.0:
            return bool(cache.get("ok"))
        ok = False
        try:
            parsed = urllib.parse.urlparse(str(getattr(s.llm, "base_url", "") or ""))
            host = (parsed.hostname or "127.0.0.1").lower()
            if host in ("127.0.0.1", "localhost", "::1"):
                port = int(parsed.port or (443 if parsed.scheme == "https" else 80))
                with socket.create_connection((host, port), timeout=0.4):
                    ok = True
            else:
                import urllib.error
                import urllib.request
                headers = {}
                key = str(getattr(s.llm, "api_key", "") or "").strip()
                if key:
                    headers["Authorization"] = "Bearer " + key
                url = str(getattr(s.llm, "base_url", "") or "").rstrip("/") + "/models"
                req = urllib.request.Request(url, headers=headers)
                try:
                    with urllib.request.urlopen(req, timeout=2.0) as resp:
                        ok = 200 <= int(resp.status) < 300
                except urllib.error.HTTPError as he:
                    # 401/403=鉴权失败明确不可用；404=服务可达但未实现 /models（部分兼容网关），仍算可用
                    ok = int(he.code) == 404
        except Exception:                       # noqa: BLE001 —— 探活失败就是「没起来 / 不可用」
            ok = False
        app.state.llm_probe = {"ts": now, "ok": ok}
        return ok

    @app.get("/api/health")
    async def health():
        """健康面（前端 / dev_local 轮询）：**只读、绝不 500、绝不占生成槽位**。

        **输出**：``assistant`` 身份、``katago_dead`` / ``katago_error``（成对读：前者＝引擎没了，
        后者＝最近一次可恢复错误）、``llm_ok``（TCP 探活，缓存 15 秒）、``memory_rows``、
        ``knowledge_available``。
        **硬约束**：本机 ``llm_ok`` **只做 TCP 探活**——不许改成请求 ``/v1/models``（会抢单槽位模型，
        让聊天排队几十秒）；云端地址才用轻量 GET /models 验证鉴权与连通；``katago_url`` 报的是
        **配置值**（不读引擎实例，测试 stub 没有 ``url``）。
        """
        s = a()
        ks = getattr(app.state, "knowledge", None)
        return {
            "ok": True,
            "assistant": cfg.assistant_id,
            "assistant_name": cfg.assistant_name,
            "katago_dead": s.katago.is_dead(),
            "katago_error": s.katago.last_error(),
            # 报的是**配置值**：留空时客户端会回退到 DEFAULT_URL（http://127.0.0.1:8100），
            # 故可能与引擎实例实际连的地址不同；这里不读引擎实例（测试注入的 stub 没有 .url）。
            "katago_url": cfg.katago_url,
            "llm_url": s.llm.base_url,
            # v5.0.3：LLM 端口在不在听。前端据此把「模型没起来」和「模型在忙」分开提示——
            # 只靠 WS 连上并不能说明聊天可用（实机故障：后端在线、聊天一直回兜底台词）。
            "llm_ok": _llm_alive(s),
            "memory_rows": memory_rows(),
            # v4.6.0：知识查证是否真的可用（没配 token / cookie 时为 false，零请求）
            "knowledge_available": bool(getattr(ks, "available", False)),
        }

    @app.get("/api/lanes")
    async def lane_state():
        """任务车道可观测指标（v4.4.0）：只读统计，不改变任何执行顺序。"""
        return {"ok": True, "lanes": lanes.snapshot()}

    @app.get("/api/state")
    async def get_state():
        """当前棋盘权威快照（退出复盘 / WS 重连后前端用它拉回真实局面）。

        **输出**：与 WS ``state`` 事件同构的 ``payload()``（不含 ``ok`` 包装）。
        """
        return a().st.payload()

    @app.get("/api/profile")
    async def get_profile():
        """玩家棋风画像（**只读**，v3.9.0，设计 §6.4 / O20）：各维值 + 置信度 + **最近 N 局记录**。

        与记忆管理面同一套口径：**画像功能关着 / 未装配库 / 库不可用 ⇒ 空结果，绝不 500**；
        两次库读都走 ``asyncio.to_thread``（同步 SQLite 不得冻住事件循环）。返回形状：

        ``{"ok": True, "enabled": bool, "axes": {axis: {value, confidence, n_games, updated_ts}},
        "games": [{id, ts, move_count, result}]}``

        ``games`` 是**全局最近 ``PROFILE_SOURCE_GAMES`` 局**（面板据此显示「这份画像基于最近哪几局」），
        **不是每维各自的来源**——``profile`` 表没有局 id 列，逐维溯源做不到（修复轮 1 / Minor #2）。
        ``enabled`` 报的是当前开关（关着也照常可读——面板据此提示「打开开关」）。
        """
        s = a()
        store = getattr(s, "profile_store", None)
        axes = {}
        games = []
        if store is not None:
            try:
                axes = dict(await asyncio.to_thread(store.get_profile) or {})
            except Exception as e:              # noqa: BLE001 —— 读不到就当作「无画像」
                print("[Profile] 画像读取失败（返回空结果）：%s" % e)
                axes = {}
            try:
                rows = list(await asyncio.to_thread(store.games, PROFILE_SOURCE_GAMES) or [])
                games = [{"id": _int(r.get("id"), 0), "ts": float(r.get("ts", 0.0) or 0.0),
                          "move_count": _int(r.get("move_count"), 0),
                          "result": str(r.get("result") or "")}
                         for r in rows if isinstance(r, dict)]
            except Exception as e:              # noqa: BLE001 —— 最近 N 局记录读不到不影响各维
                print("[Profile] 最近 N 局记录读取失败（返回空列表）：%s" % e)
                games = []
        return {"ok": True, "enabled": bool(getattr(s, "profile_enabled", False)),
                "axes": axes, "games": games}

    @app.post("/api/move")
    async def move(body: dict):
        """玩家落子：``{x, y}``（内部坐标）→ 交给 ``agent.player_move``。

        **拒绝顺序固定**：① ``review_gate()``（复盘模式，先于 busy，回 ``{"ok":false,"error":"复盘模式中"}``）
        → ② ``busy``（回 ``{"ok":false,"busy":true,…}``）→ ③ 坐标越界（回 ok=false，不推事件）。
        **硬约束**：时间感知的打点**不在这里**——被拒的落子（自杀 / 打劫 / 占点）不能污染
        ``move_ts_list``，采集点在 ``agent.player_move`` 的合法性判定之后。
        """
        s = a()
        denied = review_gate()                  # 复盘先于 busy（V6）
        if denied is not None:
            return denied
        if s.busy:
            return {"ok": False, "busy": True, "state": s.st.payload()}
        x = _int(body.get("x"), -1)
        y = _int(body.get("y"), -1)
        if not (0 <= x < coords.SIZE and 0 <= y < coords.SIZE):
            return {"ok": False, "busy": s.busy, "state": s.st.payload()}
        # 时间感知的打点**不在这里**（v3.9.0 修复轮 1 / I-1）：坐标在盘内但 ``is_legal`` 不成立的
        # 落子（自杀手 / 打劫回提 / 占用点）同样是「被拒的一手」，打点会污染 ``move_ts_list`` 与
        # ``avg_move_sec`` ⇒ 采集点已移进 ``agent.player_move`` 的合法性判定之后。
        await s.player_move(x, y)
        return ok()

    @app.post("/api/hint")
    async def hint():
        """💡 方向性提示（不直接报坐标）：拒绝顺序同 ``/api/move``（复盘 → busy）。"""
        s = a()
        denied = review_gate()                  # 复盘先于 busy（V6）
        if denied is not None:
            return denied
        if s.busy:
            return {"ok": False, "busy": True, "state": s.st.payload()}
        await s.hint()
        return ok()

    @app.post("/api/analyze")
    async def analyze():
        """局面分析（以她执白的视角解读）：拒绝顺序同 ``/api/move``。"""
        s = a()
        denied = review_gate()                  # 复盘先于 busy（V6）
        if denied is not None:
            return denied
        if s.busy:
            return {"ok": False, "busy": True, "state": s.st.payload()}
        await s.analyze_position()
        return ok()

    @app.post("/api/chat")
    async def chat(body: dict):
        """自由聊天：``{text, mode?}``（``mode`` 缺省 ``game``，桌宠传 ``pet``）。

        **跨文件**：``agent.chat`` 跑 ``PHASE_CHAT`` 图；回包**之后**才起三个后台任务——
        日程判断 ``_start_chat_schedule``、知识查证 ``_start_chat_knowledge``、近况观察
        ``_schedule_cross``。三者都不占 ``busy``、不拖慢这条 HTTP 回包。
        **硬约束**：拒绝顺序同 ``/api/move``（复盘 → busy）；后台任务必须登记进
        ``chat_capture_tasks`` / ``cross_tasks`` 以便退出时统一取消。
        """
        s = a()
        denied = review_gate()                  # 复盘先于 busy（V6）
        if denied is not None:
            return denied
        if s.busy:
            return {"ok": False, "busy": True, "state": s.st.payload()}
        text = str(body.get("text", ""))
        await s.chat(text, str(body.get("mode", "game")))
        # 聊天回复已经通过 WS 送达；排程判断在后台继续，不拖慢这条 HTTP 回包。
        _start_chat_schedule(app, cfg, s, text)
        # v4.6.0：明确的知识问句同样在后台查证，不占 busy、不拖慢回包。
        _start_chat_knowledge(app, s, text)
        # 聊完在后台看一眼另一位助手的近况；冷却 / 指纹去重保证不会反复写记忆。
        _schedule_cross("chat")
        return ok()

    @app.get("/api/chat/history")
    async def chat_history(limit: int = 50):
        """最近聊天流水（桌宠聊天面板 / 连续性恢复共用）。

        返回 `{"ok": True, "items": [{id, ts, mode, user_text, reply_text, mood}]}`；
        记忆关闭 / 库不可用时返回空列表（不影响聊天面板打开）。
        """
        store = mem_store()
        items = []
        if store is not None:
            try:
                items = list(await asyncio.to_thread(store.recent_chats, max(1, min(int(limit), 200))) or [])
            except Exception as e:              # noqa: BLE001
                print("[Memory] 聊天历史读取失败（已忽略）：%s" % e)
                items = []
        # 历史里可能残留旧版本模型误吐的日程 JSON（已写进库、无法追溯改写）：
        # 出口统一转成人话，桌宠 / 围棋的聊天面板都不再显示 `[` 或字段名。
        for it in items:
            if isinstance(it, dict):
                clean = speech_text.strip_markers(actions.naturalize(it.get("reply_text", "")))
                it["reply_text"] = clean
        return {"ok": True, "assistant": cfg.assistant_id, "items": items}

    @app.post("/api/knowledge/search")
    async def knowledge_search(body: dict = None):
        """手动查一次知识并写成结构化记忆（v4.6.0）。

        关闭 / 没配 token / 网页不可用时返回 ``{"ok": false, "error": …}``，不 500。
        查证结果写入 ``kind=knowledge`` 记忆，同一话题旧条目自动失效。
        """
        ks = getattr(app.state, "knowledge", None)
        query = str((body or {}).get("query", "") or "").strip()
        if ks is None or not bool(getattr(ks, "available", False)):
            return {"ok": False, "error": "知识查证未启用或未配置"}
        if query == "":
            return {"ok": False, "error": "缺少 query"}
        try:
            item = await ks.lookup_and_remember_async(query)
        except Exception as e:              # noqa: BLE001
            print("[Knowledge] 手动查证失败（已忽略）：%s" % e)
            item = None
        if item is None:
            return {"ok": False, "error": "没有查到可靠结果"}
        return {"ok": True, "item": item}

    @app.get("/api/knowledge/recent")
    async def knowledge_recent(limit: int = 20):
        """最近的结构化知识记忆（只读；关闭 / 无库时返回空列表）。"""
        ks = getattr(app.state, "knowledge", None)
        if ks is None:
            return {"ok": True, "items": []}
        try:
            items = list(await asyncio.to_thread(ks.recent_rows, max(1, min(int(limit), 100))))
        except Exception as e:              # noqa: BLE001
            print("[Knowledge] 知识记忆读取失败（已忽略）：%s" % e)
            items = []
        return {"ok": True, "items": items}

    @app.post("/api/summarize")
    async def summarize(body: dict):
        """对局总结 ``{note?}``（本局唯一的落盘口）：busy 时拒绝，其余交给 ``agent.summarize``。

        **硬约束**：这里**只**做 busy 判定——复盘模式**不拦**总结（局后归档仍应发生）。
        """
        s = a()
        if s.busy:
            return {"ok": False, "busy": True, "state": s.st.payload()}
        await s.summarize(str(body.get("note", "")))
        return ok()

    @app.post("/api/undo")
    async def undo(body: dict):
        """俗手回档 ``{turn}``：``turn`` 是 ``snapshots`` 的下标（脏值退 -1 → 被拒）。

        ``agent.undo`` 是**同步**方法（会就地推事件、开新一代）；这里不 await 任何 IO。
        """
        s = a()
        if s.busy:
            return {"ok": False, "busy": True, "state": s.st.payload()}
        s.undo(_int(body.get("turn"), -1))
        return ok()

    @app.post("/api/reset")
    async def reset(body: dict = None):
        """重开一局；``{"silent": true}`` 时不发那句「嗯~ 重新来吧...」（主界面进对局用）。

        **硬约束**：busy 时拒绝——在途回合还在写状态，此时清盘会让它的写入落到新局上。
        """
        s = a()
        if s.busy:
            return {"ok": False, "busy": True, "state": s.st.payload()}
        # v3.12.1：从主界面进对局用 ``{"silent": true}``——只清棋局，不添一句「重新来吧」
        s.reset_game(silent=bool((body or {}).get("silent", False)))
        return ok()

    @app.post("/api/config")
    async def set_config(body: dict):
        """运行期设置热切换（**不重启后端、不丢棋局**）：逐字段检查、脏值一律保留原值。

        覆盖：``allow_pass`` / ``limit_len`` / ``reply_style`` / ``think_mode`` / ``joseki_*`` /
        ``emotion_drift`` / ``drift_*`` / ``pv_max_drop`` / ``chat_digest_llm`` /
        ``pet_chat_*`` / ``tools_enabled`` / ``tts_*`` / ``profile_enabled`` / ``time_aware_enabled`` /
        ``cross_assistant_enabled`` / ``persona_*`` / ``adaptive_*``。
        **硬约束**：① **布尔开关只认 JSON 的 true/false**（字符串 "false" 是脏值，不得当真值）；
        ② 数值字段成功才写、失败保留原值，绝不把端点打成 500；
        ③ ``drift_max`` 先夹到 ``DRIFT_MAX_LIMIT``（**不是 1.0**）、``drift_base`` 再夹到
        ``[0, drift_max]``，顺序不能反；④ 改 ``think_mode`` 要同时改 ``llm`` 与进程内 ``cfg``
        （落盘由客户端负责）；⑤ 朗读开关必须**同时**改 ``cfg`` 与 TTS 客户端的 ``cfg``，
        否则后端会继续合成、继续发 ``speech``。
        """
        s = a()
        if "allow_pass" in body:
            s.set_allow_pass(bool(body["allow_pass"]))
        if "limit_len" in body:                 # 旧字段（客户端「短回复」布尔开关）：转发到后端编排
            s.limit_len = bool(body["limit_len"])   # 属性：true → 精简档 / false → 适中档
        if "reply_style" in body:               # 说话详略三档（v3.11.1）：0 精简 / 1 适中 / 2 详细
            try:                                # 脏值不生效（保留原档），不把端点打成 500
                s.reply_style = max(0, min(2, int(float(body["reply_style"]))))
            except (TypeError, ValueError):
                pass
        if "think_mode" in body:                # 思考强度（v3.11.1）：运行时改档，立即生效、不用重启后端
            llm = getattr(s, "llm", None)
            if llm is not None:
                try:
                    mode = max(0, min(2, int(float(body["think_mode"]))))
                except (TypeError, ValueError):
                    mode = None
                if mode is not None:
                    fn = getattr(llm, "set_think_mode", None)
                    if callable(fn):
                        fn(mode)
                    else:                       # 注入的假 LLM / 老实现：只落属性，行为与原来一致
                        llm.think_mode = mode
                    cfg.llm_think_mode = mode   # 进程内 cfg 跟着走（帧内自洽；落盘由客户端负责）
        if "joseki_teach" in body:              # 客户端「定式导学」开关：转发到后端编排
            s.joseki_teach = bool(body["joseki_teach"])
        if "joseki_rate" in body:               # 「定式导学」的频率（0~1，与开关同一格）：门控的基础概率
            try:
                s.joseki_rate = max(0.0, min(1.0, float(body["joseki_rate"])))
            except (TypeError, ValueError):     # 脏值不生效：保留原值，不把端点打成 500
                pass
        if "emotion_drift" in body:             # 「情绪波动」开关：开启后她小概率走偏优解（默认关）
            v = body["emotion_drift"]           # 只认 JSON 的 true / false；字符串 "false" 是脏值（修复轮 1 / Minor #7）
            if isinstance(v, bool):
                s.emotion_drift = v
        # 情绪波动的三个数值：脏值不生效、保留原值（与 joseki_rate 同一口径）。`drift_max` 先夹到
        # 「小概率」上限 `DRIFT_MAX_LIMIT`（**不是 1.0**），`drift_base` 再夹到 `[0, drift_max]`
        # （修复轮 1 / Minor #3：p 太大时阶梯不变量会反转、p = 1 时她恒偏航）。顺序固定：先 max 后 base。
        if "drift_max" in body:
            try:
                s.drift_max = min(max(0.0, min(1.0, float(body["drift_max"]))), config_mod.DRIFT_MAX_LIMIT)
            except (TypeError, ValueError):
                pass
        if "drift_base" in body:
            try:
                s.drift_base = min(max(0.0, min(1.0, float(body["drift_base"]))), s.drift_max)
            except (TypeError, ValueError):
                pass
        if "pv_max_drop" in body:
            try:
                s.pv_max_drop = max(0.0, min(1.0, float(body["pv_max_drop"])))
            except (TypeError, ValueError):
                pass
        if "chat_digest_llm" in body:           # 聊天摘要用 LLM（默认关）：开启后只在局末 / 空闲补做
            v = body["chat_digest_llm"]         # 只认 JSON 的 true / false；字符串 "false" 是脏值
            if isinstance(v, bool):
                s.chat_digest_llm = v
        if "pet_chat_tts_prebuilt" in body:     # 桌宠聊天只用预制音（默认开）：即时生效
            v = body["pet_chat_tts_prebuilt"]
            if isinstance(v, bool):
                s.pet_chat_tts_prebuilt = v
        if "pet_chat_think_level" in body:      # 桌宠聊天思考档：0 无 / 1 低 / 2 中 / 3 强
            try:
                s.pet_chat_think_level = max(0, min(3, int(float(body["pet_chat_think_level"]))))
            except (TypeError, ValueError):
                pass
        if "tools_enabled" in body:             # 发言侧工具开关：开启后她才会在提示/落子宣告里查资料
            s.tools_enabled = bool(body["tools_enabled"])
        if "tts_enabled" in body:               # v5.0.2：朗读热切换——关闭时后端零合成、不发 speech
            v = body["tts_enabled"]
            if isinstance(v, bool):
                cfg.tts_enabled = v
                t = getattr(app.state, "tts", None) or getattr(s, "tts", None)
                if t is not None and hasattr(t, "cfg"):
                    t.cfg.tts_enabled = v
        if "tts_mode" in body:                  # 朗读方式热切换（system / local / openai / aliyun）
            v = str(body["tts_mode"] or "").strip().lower()
            if v in TTS_MODES:
                cfg.tts_mode = v
                t = getattr(app.state, "tts", None) or getattr(s, "tts", None)
                if t is not None and hasattr(t, "cfg"):
                    t.cfg.tts_mode = v
        if "tts_local_voice" in body:           # 本地音色：只改后端内存里的 TTS 配置，不重启、不丢棋局
            v = body.get("tts_local_voice")
            if isinstance(v, str):              # 非字符串是脏值：保留原值
                tts_client = getattr(app.state, "tts", None)
                tts_cfg = getattr(tts_client, "cfg", None)
                if tts_cfg is not None:
                    tts_cfg.tts_local_voice = v.strip()
        if "profile_enabled" in body:           # 「玩家棋风画像」开关（默认关）：关着＝不注入画像块
            v = body["profile_enabled"]         # 只认 JSON 的 true / false；字符串 "false" 是脏值
            if isinstance(v, bool):
                s.profile_enabled = v
        if "time_aware_enabled" in body:        # 「时间感知」开关（默认关）：关着＝不注入时间块
            v = body["time_aware_enabled"]      # 与 `emotion_drift` / `chat_digest_llm` 同一口径
            if isinstance(v, bool):
                s.time_aware_enabled = v
        if "cross_assistant_enabled" in body:   # 另一位助手近况（v4.8.0）：默认开
            v = body["cross_assistant_enabled"] # 只认 JSON true/false；脏值保留原值
            if isinstance(v, bool):
                s.cross_assistant_enabled = v
                mem_live = getattr(s, "memory", None)
                if mem_live is not None:
                    mem_live.cross_assistant_enabled = v
                svc = getattr(app.state, "cross", None)
                if svc is not None:
                    svc.set_enabled(v)
        if "persona_enabled" in body:           # 「人格化」开关（默认开）：关着＝提示词逐字符不变
            v = body["persona_enabled"]
            if isinstance(v, bool):
                s.persona_enabled = v
                if v:                            # 运行时重新打开：补读一次跨局状态（失败按初识）
                    _loader = getattr(s, "load_persona", None)
                    if callable(_loader):
                        await _loader()
        if "persona_relationship_enabled" in body:   # 关系阶段与称呼变化（默认关）
            v = body["persona_relationship_enabled"]
            if isinstance(v, bool):
                s.persona_relationship_enabled = v
        if "persona_address_name" in body:      # 高阶段称呼名（留空＝仍叫 prompt_user_name）
            v = body.get("persona_address_name")
            if isinstance(v, str):              # null / 数字 / 对象是脏值：保留原值
                s.persona_address_name = v.strip()[:16]
        if ("adaptive_difficulty" in body or "adaptive_difficulty_base" in body) \
                and hasattr(s, "adaptive"):
            on = s.adaptive.enabled
            base = s.adaptive.base_cfg
            if "adaptive_difficulty" in body:
                v = body["adaptive_difficulty"]         # 只认 true / false；脏值保留原值
                if isinstance(v, bool):
                    on = v
            if "adaptive_difficulty_base" in body:
                try:
                    base = max(1, min(5, int(float(body["adaptive_difficulty_base"]))))
                except (TypeError, ValueError):
                    pass
            if on != s.adaptive.enabled or base != s.adaptive.base_cfg:
                cfg.adaptive_difficulty = on            # 进程内 cfg 跟着走（落盘由客户端负责）
                cfg.adaptive_difficulty_base = base
                fn = getattr(s, "configure_adaptive", None)
                if callable(fn):
                    fn(on, base, cfg.adaptive_difficulty_spread)
        return ok()

    @app.post("/api/reveal")
    async def reveal():
        """由客户端在「落子宣告」的语音**开始播放**时调用：把待揭示的那一手真正画上棋盘。

        **硬约束**：揭示时机不许改——它由前端播放语音触发，不是后端合成完成时。
        没有待揭示的手时是空操作（``reveal_move`` 自己判）。
        """
        a().reveal_move()
        return ok()

    @app.post("/api/interaction")
    async def interaction(body: dict):
        """玩家亲密互动 ``{what}``（摸头等）：同步方法，只改情绪 / 惯性并推事件，不跑编排图。"""
        a().player_interaction(str(body.get("what", "")))
        return ok()

    @app.post("/api/idle")
    async def idle(body: dict | None = None):
        """闲置搭话 ``{mode?}``：拒绝顺序同 ``/api/move``，但**她自己不置 busy**（不锁棋盘）。

        回包后 ``_schedule_cross("idle")`` 在后台看一眼另一位助手的近况。
        """
        s = a()
        denied = review_gate()                  # 复盘先于 busy（V6）
        if denied is not None:
            return denied
        if s.busy:
            return {"ok": False, "busy": True, "state": s.st.payload()}
        await s.idle_remark(str((body or {}).get("mode", "game")))
        _schedule_cross("idle")
        return ok()

    @app.post("/api/peer")
    async def peer(body: dict):
        """窥屏搭话 ``{fg_title, ocr, vlm}``：屏幕内容是**不可信输入**，只当「看到什么」的参考。

        **硬约束**：隐私判定（密码 / 聊天 / 支付 / 手机号 / 邮箱）在 ``persona.is_private_text``，
        命中就整屏内容不进提示词、台词也不复述；客户端长时间无操作才会调用它。
        """
        s = a()
        denied = review_gate()                  # 复盘先于 busy（V6）
        if denied is not None:
            return denied
        if s.busy:
            return {"ok": False, "busy": True, "state": s.st.payload()}
        await s.peer_remark({
            "fg_title": body.get("fg_title", ""),
            "ocr": body.get("ocr", ""),
            "vlm": body.get("vlm", ""),
            "fast": bool(body.get("fast", False)),
        }, str(body.get("mode", "game")))
        _schedule_cross("peer")
        return ok()

    @app.post("/api/mood/tick")
    async def mood_tick():
        """情绪心跳：让三维值按时间常数向基线回落（前端定时调用）。

        **硬约束**：复盘模式下 ``agent.tick_mood`` 直接返回（不衰减、不发 ``mood``）——
        静音是复盘模式的硬规则之一。
        """
        a().tick_mood()
        return ok()

    @app.get("/api/mood")
    async def mood_snapshot():
        """当前三维情绪快照（桌宠用）：与 WS ``hello.mood`` 同一份字段。

        同一区域内的数值变化不一定发 ``mood`` 事件；桌宠点完 / 打开面板时主动拉一次，
        保证「情绪数值」在桌宠与对局之间看到的是同一份。
        """
        payload = dict(a().mood_payload())
        payload["ok"] = True
        return payload

    @app.get("/api/life")
    async def life_snapshot(limit: int = 20):
        """生命时间线快照（桌宠 / 调试）：状态 + 相对时间 + 最近事件。

        与围棋共用同一条后端时间线：桌宠启动时据此知道“上一回见到玩家是什么时候”，
        不必只依赖本地计时器。时间线未装配（测试装配 / 库不可用）时返回可读的空结果。
        """
        store = getattr(app.state, "life", None)
        if store is None:
            return {"ok": True, "available": False, "state": {},
                    "temporal": {}, "events": []}
        try:
            payload = dict(store.snapshot(now=time.time(),
                                          events_limit=max(0, min(int(limit), 200))))
        except Exception as e:                  # noqa: BLE001 —— 调试面绝不 500
            return JSONResponse(status_code=200,
                                content={"ok": False, "available": bool(getattr(store, "available", False)),
                                         "error": "时间线读取失败：%s" % e,
                                         "state": {}, "temporal": {}, "events": []})
        payload["ok"] = True
        return payload

    # ================= 资料箱 / 日程 =================

    @app.get("/api/files")
    async def files_list():
        """列出资料箱中的可处理文件（不读内容；桌宠面板打开时调用）。"""
        try:
            info = await asyncio.to_thread(file_service.list_files, cfg)
        except Exception as e:              # noqa: BLE001
            return {"ok": False, "folder": "", "files": [], "error": "资料箱读取失败：%s" % e}
        info["ok"] = bool(info.get("ok"))
        return info

    @app.post("/api/files/scan")
    async def files_scan(body: dict | None = None):
        """扫描资料箱：OCR/VLM 读文件 → LLM 提取日程 → 写共享日程与长期记忆。

        长任务，前端要放宽 HTTP 超时；同一时刻只允许一批。扫描期间不改棋局 / busy。
        """
        s = a()
        if s.busy:
            return {"ok": False, "busy": True, "error": "%s 正在对局或聊天，稍后再处理资料" % cfg.assistant_name}
        if file_scan_lock.locked():
            return {"ok": False, "busy": True, "error": "上一批资料还在处理中"}
        async with file_scan_lock:
            scan = await asyncio.to_thread(file_service.scan_files, cfg, 300.0)
            if not scan.get("ok"):
                return {"ok": False, "folder": scan.get("folder", ""),
                        "files": _public_file_list(scan),
                        "error": scan.get("error", "资料处理失败"),
                        "schedule": _schedule_payload()}
            text = schedule_mod.scan_text(scan)
            raw = await schedule_mod.extract_items(s.llm, text, now=time.time()) if text else []
            # v4.5.4：LLM 的日期对回源文件里的明确日期（防止把「10月31日（本周六）」算成下周）。
            raw = schedule_mod.reconcile_source_dates(raw, scan, now=time.time())
            # LLM 超时 / 漏掉聊天里的活动公告时，用规则补抽日期 + 时间 + 标题明确的条目。
            fallback = schedule_mod.fallback_event_items(scan, now=time.time())
            if fallback:
                before = len(raw)
                raw = schedule_mod.merge_event_fallback(raw, fallback)
                if len(raw) > before:
                    print("[Schedule] 规则补抽 %d 条活动公告" % (len(raw) - before))
            # 分组 / 分批到场时间合并回主活动，避免「第一小组…第九小组」占 9 条日程。
            raw = schedule_mod.collapse_group_items(raw)
            # 扫描器从 OCR 坐标直接还原出的课程表条目（星期 / 节次 / 教师 / 地点）：
            # 比 LLM 猜结构可靠，必须并入同一份日程；LLM 抽到的普通日程照常保留。
            table_items = []
            for f in scan.get("files", []) if isinstance(scan, dict) else []:
                if not isinstance(f, dict):
                    continue
                for it in f.get("table", []) or []:
                    if isinstance(it, dict):
                        got = dict(it)
                        got.setdefault("source", str(f.get("name", "")))
                        table_items.append(got)
            source = ",".join(str(f.get("name", "")) for f in scan.get("files", [])
                              if isinstance(f, dict))
            source = source[:200]
            # 顺序：几何还原的课程在前，LLM 的普通日程在后——同一格冲突时保留更可靠的课程表条目。
            items = schedule_mod.normalize_items(table_items + raw, source=source, now=time.time())
            # v4.5.4：过期公告（旧截图里昨天的活动）不再新建；课程表条目照常保留。
            before_drop = len(items)
            items = schedule_mod.drop_past_events(items, now=time.time())
            if len(items) != before_drop:
                print("[Schedule] 过期 / 只有日期的旧公告已过滤 %d 条" % (before_drop - len(items)))
            # 源文件层面的过期兜底：LLM 把「本周六」算成下周时，按源公告标题片段再挡一次。
            items = schedule_mod.drop_past_source_items(items, scan, now=time.time())
            life_store = getattr(app.state, "life", None)
            if life_store is not None and items:
                # 重扫同一批资料：先清掉这份来源的旧行（旧版本只存了文本日程），
                # 再用这次的结构化结果整体替换，避免「课表 + 旧文字条目」重复出现。
                old_sources = [str(f.get("name", "")) for f in scan.get("files", [])
                               if isinstance(f, dict)] + [source]
                await asyncio.to_thread(life_store.delete_schedule_source, old_sources)
            saved = await asyncio.to_thread(life_store.upsert_schedule, items, source) \
                if life_store is not None else []
            if life_store is None:
                saved = [dict(it, id=0, status="planned") for it in items]
            mem = getattr(app.state, "memory", None)
            mem_written = 0
            if mem is not None and bool(getattr(mem, "available", False)):
                for it in saved:
                    try:
                        await asyncio.to_thread(mem.remember_fact,
                                                schedule_mod.memory_text(it), "schedule",
                                                schedule_mod.memory_meta(it))
                        mem_written += 1
                    except Exception:       # noqa: BLE001
                        pass
            # 自动排班：新整理出的待定任务（以及之前自动排过的）按优先级 / 空闲时间重新落位。
            # 固定课程与用户已定时间的条目不动；LLM 失败也不影响扫描结果。
            plan_info = {"planned": 0, "unscheduled": 0, "stats": {}}
            if life_store is not None and bool(getattr(cfg, "auto_plan_enabled", True)):
                try:
                    pr = await _run_auto_plan(life_store, cfg)
                    plan_info = {"planned": len(pr.get("assignments", [])),
                                 "unscheduled": len(pr.get("unscheduled", [])),
                                 "stats": pr.get("stats", {})}
                except Exception as e:      # noqa: BLE001
                    print("[Schedule] 扫描后自动排班失败（已忽略）：%s" % e)
            # v4.7.0：扫描出的考试条目 → 复习规划（Azure 属性，可整组取消）。
            exam_info = {"groups": [], "items": [], "asked_scope": False}
            if life_store is not None and saved:
                exam_info = await _run_exam_plans(app, life_store, cfg, saved, now=time.time())
            files_n = len([f for f in scan.get("files", []) if isinstance(f, dict)])
            if life_store is not None and files_n > 0:
                # 另一位助手只看到「处理过几次资料」这类元数据，不写文件名或 OCR 正文。
                try:
                    await asyncio.to_thread(
                        life_store.touch, "files", source="scan",
                        summary="处理了 %d 份资料" % files_n, meta={"count": files_n})
                except Exception as e:      # noqa: BLE001 —— 元数据事件失败不影响扫描结果
                    print("[Cross] 资料处理事件写入失败（已忽略）：%s" % e)
            _sync_public_site("scan", {"count": len(saved)})
            return {"ok": True, "folder": scan.get("folder", ""),
                    "files": _public_file_list(scan),
                    "items": auto_plan.decorate_items(
                        saved, time.time(), _schedule_cfg(cfg)["lock_sec"]),
                    "memory_written": mem_written, "auto_plan": plan_info,
                    "exam_plan": exam_info,
                    "schedule": _schedule_payload()}

    def _public_file_list(scan):
        """API 不回传 OCR/VLM 原文（只给面板文件名 / 类型 / 错误）。"""
        out = []
        for f in scan.get("files", []) if isinstance(scan, dict) else []:
            if not isinstance(f, dict):
                continue
            out.append({
                "name": str(f.get("name", "")),
                "ext": str(f.get("ext", "")),
                "kind": str(f.get("kind", "")),
                "error": str(f.get("error", "")),
            })
        return out

    def _schedule_shared_items(limit=50, include_archived=False):
        """三位助手的日程**合并成一张表**。

        每位助手仍写自己的 life.db（心情 / 生命事件保持隔离），但日程读取时同时读
        ``data/life.db``（Azure）、``data/bordeaux/life.db``（Bordeaux）与
        ``data/snowink/life.db``（Snowink），按「日期 + 时段 + 标题」去重，保留更新时间较新的
        那条，并给每条加 ``assistant`` / ``assistant_name`` / ``editor`` 标签。
        """
        root = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "data")
        default_current = os.path.join(root, "life.db")
        current = os.path.abspath(str(getattr(cfg, "life_db_path", "") or default_current))
        paths = [(os.path.join(root, "life.db"), "azure"),
                 (os.path.join(root, "bordeaux", "life.db"), "bordeaux"),
                 (os.path.join(root, "snowink", "life.db"), "snowink")]
        # v5.0.8：**只有当前库确实是生产库时才合并两张生产表**。
        # 测试 / 自定义 `life_db_path` 注入的是临时库，若仍去读 `backend/data/*.db`，
        # 临时库里的 id 会和生产库的 id 撞车（同一个 id 出现两条，前端取第一条就取错）。
        # 判据用「注入的 LifeStore 自己的库路径」——cfg.life_db_path 在测试里仍是默认值，不可信。
        injected = getattr(app.state, "life", None)
        injected_path = os.path.abspath(str(getattr(injected, "_db_path", "") or ""))
        prod = any(os.path.abspath(p) == current for p, _ in paths)
        if not prod or (injected_path and injected_path != current):
            own = str(getattr(cfg, "assistant", "") or "azure").strip().lower() or "azure"
            paths = [(current, own)]
        cache = getattr(app.state, "schedule_shared_lives", None)
        if not isinstance(cache, dict):
            cache = {}
            app.state.schedule_shared_lives = cache
        merged = {}
        for path, owner in paths:
            ap = os.path.abspath(path)
            store = app.state.life if ap == current and getattr(app.state, "life", None) is not None \
                else cache.get(ap)
            if store is None:
                try:
                    store = LifeStore(ap)
                except Exception:           # noqa: BLE001
                    store = None
                if store is not None:
                    cache[ap] = store
            if store is None or not bool(getattr(store, "available", False)):
                continue
            try:
                rows = store.list_schedule(int(limit), include_archived=bool(include_archived),
                                           include_done=True)
            except Exception:               # noqa: BLE001
                rows = []
            for it in rows or []:
                if not isinstance(it, dict):
                    continue
                d = dict(it)
                d["assistant"] = owner
                d["assistant_name"] = config_mod.ASSISTANT_NAMES.get(owner, owner)
                d["editor"] = owner
                key = (str(d.get("date", "")), int(d.get("weekday", -1) or -1),
                       str(d.get("period", "")), str(d.get("start_time", "")),
                       str(d.get("title", "")))
                prev = merged.get(key)
                if prev is None:
                    d["assistants"] = [owner]
                    merged[key] = d
                else:
                    prev["assistants"] = sorted(set(list(prev.get("assistants", [])) + [owner]))
                    if float(d.get("updated_ts", 0) or 0) >= float(prev.get("updated_ts", 0) or 0):
                        d["assistants"] = prev["assistants"]
                        merged[key] = d
        items = list(merged.values())

        def _sort_key(d):
            """排序键：有 ``start_ts`` 的按时间升序在前，没有时间的（课程 / 长期条目）沉到最后；
            同一时刻按 ``id`` 降序（新条目在前）。

            ``9e18`` 是「没有开始时间」的哨兵——不能写 0，否则未排期的条目会挤到最前面。
            """
            try:
                start = float(d.get("start_ts", 0) or 0)
            except (TypeError, ValueError):
                start = 0.0
            return (start if start > 0 else 9e18, -int(d.get("id", 0) or 0))

        items.sort(key=_sort_key)
        return items[:max(0, min(int(limit), 200))]

    def _schedule_stores_other(current):
        """其余助手的**生产**日程库列表；当前库不是生产库（测试 / 自定义）时返回空列表。

        v5.0.9：共享表里可能混着三位助手的条目。B 看到 A 整理的日程后点「完成」，
        请求打到 B 的后端；如果只在 B 自己的库里找 id，就会回「日程不存在」。
        这里只在**生产库**之间做回退，测试注入的临时库永远碰不到真实数据。
        """
        root = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "data")
        paths = [os.path.abspath(os.path.join(root, "life.db")),
                 os.path.abspath(os.path.join(root, "bordeaux", "life.db")),
                 os.path.abspath(os.path.join(root, "snowink", "life.db"))]
        cur = os.path.abspath(str(getattr(current, "_db_path", "") or "")) if current else ""
        if cur not in paths:
            return []
        cache = getattr(app.state, "schedule_shared_lives", None)
        if not isinstance(cache, dict):
            cache = {}
            app.state.schedule_shared_lives = cache
        out = []
        for target in paths:
            if target == cur:
                continue
            store = cache.get(target)
            if store is None:
                try:
                    store = LifeStore(target)
                except Exception:               # noqa: BLE001
                    store = None
                if store is not None:
                    cache[target] = store
            if store is not None:
                out.append(store)
        return out

    async def _schedule_store_with_item(store, item_id):
        """按 id 在当前库找；找不到再依次回退到其余助手的生产库。"""
        if store is None:
            return None, None
        item = await asyncio.to_thread(store.get_schedule_item, item_id)
        if item:
            return store, item
        for other in _schedule_stores_other(store):
            item = await asyncio.to_thread(other.get_schedule_item, item_id)
            if item:
                return other, item
        return store, None

    def _schedule_payload(limit=50, include_archived=False):
        """给前端的日程载荷：合并三位助手 → 补 ``locked`` 等装饰字段（``auto_plan.decorate_items``）。

        **失败降级**：共享合并出错就只读当前助手自己的库（再出错返回空列表）——
        日程面板打不开远好过端点 500。
        """
        try:
            items = _schedule_shared_items(int(limit), bool(include_archived))
            return auto_plan.decorate_items(
                items, time.time(), _schedule_cfg(cfg)["lock_sec"])
        except Exception as e:              # noqa: BLE001
            print("[Schedule] 共享日程合并失败（回退当前助手）：%s" % e)
            store = getattr(app.state, "life", None)
            if store is None:
                return []
            try:
                items = store.list_schedule(int(limit), include_archived=bool(include_archived),
                                            include_done=True)
                return auto_plan.decorate_items(
                    items, time.time(), _schedule_cfg(cfg)["lock_sec"])
            except Exception:               # noqa: BLE001
                return []

    def _web_mood():
        """取当前情绪三维给网页留言用；未装配 / 读取失败按「无情绪」处理（不抛）。"""
        agent = getattr(app.state, "agent", None)
        try:
            m = agent.mood
            return {"v": float(m.v), "c": float(m.c), "a": float(m.a)}
        except Exception:                   # noqa: BLE001
            return None

    def _sync_public_site(event=None, detail=None, kind="schedule"):
        """把合并日程 + 留言写进网页目录；失败只打日志，不影响日程 API。

        v5.0.2：只允许**生产日程库**导出。测试 / 自定义 LifeStore 注入时，
        `app.state.life` 的路径不在 `backend/data` 下——如果照旧导出，跑一次
        `/api/schedule/auto_plan` 就会把测试里的单条日程写进用户的网页目录。

        v5.0.9：``event`` / ``detail`` 交给 ``prompts.web_note`` 按当前助手的口吻生成留言，
        并把当前情绪与上一条留言的间隔带进去——网页上读起来像她本人在记事，
        而不是同一套系统日志。任何口吻生成失败都退回旧文案。
        """
        try:
            root = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "data")
            allowed = {
                os.path.abspath(os.path.join(root, "life.db")),
                os.path.abspath(os.path.join(root, "bordeaux", "life.db")),
                os.path.abspath(os.path.join(root, "snowink", "life.db")),
            }
            store = getattr(app.state, "life", None)
            active = os.path.abspath(str(getattr(store, "_db_path", "") or "")) \
                if store is not None else ""
            if active not in allowed:
                print("[ScheduleExport] 非生产日程库（%s），跳过网页导出" % (active or "未装配"))
                return
            note = ""
            if event:
                site = schedule_export._site_dir(cfg)
                last = schedule_export.last_message(cfg.assistant_name, site_dir=site)
                gap = None
                if isinstance(last, dict):
                    try:
                        gap = max(0.0, time.time() - float(last.get("ts", 0) or 0))
                    except (TypeError, ValueError):
                        gap = None
                note = prompts.web_note(event, detail, mood=_web_mood(),
                                        last=last, gap_sec=gap)
            items = _schedule_shared_items(200)
            ok = schedule_export.sync_after_change(
                items, cfg=cfg, assistant_name=cfg.assistant_name,
                note=note, kind=kind)
            if ok:
                print("[ScheduleExport] 已同步网页：%s" % schedule_export._site_dir(cfg))
        except Exception as e:              # noqa: BLE001
            print("[ScheduleExport] 同步失败（已忽略）：%s" % e)

    # 模块级的聊天排程后台任务在 create_app 之外，通过 app.state 拿到这份闭包。
    app.state.sync_public_site = _sync_public_site

    @app.get("/api/schedule")
    async def schedule_list(limit: int = 50, include_archived: int = 0):
        """共享日程：已定日期按时间升序，待定项排后；默认不含归档。"""
        items = await asyncio.to_thread(
            _schedule_payload, max(0, min(int(limit), 200)), bool(include_archived))
        return {"ok": True, "items": items, "folder": file_service.inbox_dir(cfg)}

    @app.post("/api/schedule/status")
    async def schedule_status(body: dict):
        """标记日程完成 / 取消（右键面板后续可用；现在先留接口）。"""
        store = getattr(app.state, "life", None)
        if store is None:
            return {"ok": False, "error": "生命时间线未装配"}
        sid = body.get("id")
        store, item = await _schedule_store_with_item(store, sid)
        if not item:
            return {"ok": False, "error": "日程不存在", "items": _schedule_payload()}
        changed = await asyncio.to_thread(
            store.set_schedule_status, sid, str(body.get("status", "done")))
        # v4.3.0（F）：手动取消也要让旧记忆失效，避免之后聊天仍把这条当成有效安排。
        if changed and str(body.get("status", "done")) == "cancelled":
            mem = getattr(app.state, "memory", None)
            if mem is not None and bool(getattr(mem, "available", False)):
                try:
                    if isinstance(item, dict):
                        await asyncio.to_thread(mem.supersede_schedule_item, item)
                        await asyncio.to_thread(mem.remember_cancellation, item)
                except Exception as e:          # noqa: BLE001
                    print("[Schedule] 手动取消记忆更新失败（已忽略）：%s" % e)
        if changed:
            _sync_public_site("status", {"status": str(body.get("status", "done"))})
        return {"ok": bool(changed), "items": _schedule_payload()}

    @app.post("/api/schedule/auto_plan")
    async def schedule_auto_plan(body: dict | None = None):
        """自动排班：优先级 + James-Stein 收缩 + 空闲区间 best-fit（只动待定 / 自动排过的任务）。"""
        store = getattr(app.state, "life", None)
        if store is None:
            return {"ok": False, "error": "生命时间线未装配"}
        b = body or {}
        res = await _run_auto_plan(
            store, cfg,
            days=_int(b.get("days"), _schedule_cfg(cfg)["days"]),
            work_start=str(b.get("work_start") or auto_plan.DEFAULT_WORK_START),
            work_end=str(b.get("work_end") or auto_plan.DEFAULT_WORK_END))
        _sync_public_site("plan", {"count": len(res.get("assignments", []))})
        return {"ok": True, "planned": res["assignments"],
                "unscheduled": res["unscheduled"], "stats": res["stats"],
                "items": _schedule_payload()}

    @app.post("/api/schedule/plan")
    async def schedule_plan(body: dict | None = None):
        """手动触发一次考试复习规划（没有新考试时是空操作）。"""
        store = getattr(app.state, "life", None)
        if store is None:
            return {"ok": False, "error": "生命时间线未装配"}
        items = await asyncio.to_thread(store.list_schedule_plan, 200)
        info = await _run_exam_plans(app, store, cfg, items, now=time.time())
        return {"ok": True, "groups": info.get("groups", []),
                "items": _schedule_payload(), "asked_scope": info.get("asked_scope", False)}

    @app.post("/api/schedule/plan/cancel")
    async def schedule_plan_cancel(body: dict):
        """取消一组 Azure 规划（整组置 cancelled，保留审计）。"""
        store = getattr(app.state, "life", None)
        if store is None:
            return {"ok": False, "error": "生命时间线未装配"}
        group = str((body or {}).get("group") or "").strip()
        if group == "":
            return {"ok": False, "error": "缺少 group"}
        # 共享表里 A 的复习组可能在 B 的界面上被取消：按 group 找到真正持有它的库。
        try:
            found = await asyncio.to_thread(store.has_plan_group, group)
        except Exception:                   # noqa: BLE001
            found = False
        if not found:
            other = _schedule_store_other(store)
            if other is not None:
                try:
                    if await asyncio.to_thread(other.has_plan_group, group):
                        store = other
                except Exception:           # noqa: BLE001
                    pass
        count = await asyncio.to_thread(store.cancel_plan, group, time.time())
        return {"ok": True, "cancelled": count, "items": _schedule_payload()}

    @app.get("/api/schedule/associations")
    async def schedule_associations(limit: int = 12):
        """日程类别共现（只读）：support / confidence / lift；没有数据返回空列表。"""
        store = getattr(app.state, "life", None)
        if store is None:
            return {"ok": True, "items": []}
        try:
            items = await asyncio.to_thread(
                store.load_schedule_associations, max(1, min(int(limit), 50)))
        except Exception as e:              # noqa: BLE001
            print("[Schedule] 关联读取失败（已忽略）：%s" % e)
            items = []
        return {"ok": True, "items": items}

    @app.post("/api/schedule/archive")
    async def schedule_archive(body: dict | None = None):
        """留档：指定 id / 过期条目移入归档（不删除）；默认归档 7 天前的条目。"""
        store = getattr(app.state, "life", None)
        if store is None:
            return {"ok": False, "error": "生命时间线未装配"}
        b = body or {}
        ids = b.get("ids") if isinstance(b.get("ids"), list) else None
        now = time.time()
        before = b.get("before_ts")
        if before is None and not ids:
            # 手动「归档过期」默认按配置的留档天数（7 天），避免把本周还在看的课程归档掉。
            days = max(1, int(getattr(cfg, "schedule_archive_days", 7) or 7))
            before = now - days * 86400.0
        count = await asyncio.to_thread(store.archive_schedule, ids, before, now)
        return {"ok": True, "archived": count, "items": _schedule_payload()}

    @app.post("/api/schedule/cleanup")
    async def schedule_cleanup(body: dict | None = None):
        """清理：删除超过保留期的归档条目（可选连过期未归档一起删）。"""
        store = getattr(app.state, "life", None)
        if store is None:
            return {"ok": False, "error": "生命时间线未装配"}
        b = body or {}
        days = _int(b.get("days"), int(getattr(cfg, "schedule_retention_days", 30) or 30))
        removed = await asyncio.to_thread(
            store.cleanup_schedule, days, bool(b.get("include_unarchived", False)), time.time())
        return {"ok": True, "removed": removed, "items": _schedule_payload()}

    @app.post("/api/schedule/remind")
    async def schedule_remind(body: dict):
        """手动触发一次提醒（调试 / 面板预览）：把事务喂给 LLM，失败自动用模板气泡。"""
        store = getattr(app.state, "life", None)
        if store is None:
            return {"ok": False, "error": "生命时间线未装配"}
        store, item = await _schedule_store_with_item(store, _int(body.get("id"), 0))
        if not item:
            return {"ok": False, "error": "日程不存在"}
        now = time.time()
        text = await a().remind_schedule(item, now=now)
        await asyncio.to_thread(store.mark_reminded, item.get("id"), now)
        return {"ok": True, "text": text, "item": item}

    @app.post("/api/schedule/feedback")
    async def schedule_feedback(body: dict):
        """记录执行结果（done / deferred / skipped）：更新类别 EWMA 统计；推迟后立即重排。"""
        store = getattr(app.state, "life", None)
        if store is None:
            return {"ok": False, "error": "生命时间线未装配"}
        b = body or {}
        sid = _int(b.get("id"), 0)
        # 共享表：B 也可以标记 A 整理的日程；只在两位的生产库之间回退。
        store, item = await _schedule_store_with_item(store, sid)
        if not item:
            return {"ok": False, "error": "日程不存在"}
        outcome = str(b.get("outcome", "done")).strip().lower()
        if outcome not in ("done", "deferred", "skipped"):
            outcome = "done"
        now = time.time()
        try:
            actual = max(0.0, float(b.get("actual_min", 0) or 0))
        except (TypeError, ValueError, OverflowError):
            actual = 0.0
        if outcome == "done" and actual <= 0.0:
            # 面板没有耗时输入时：按「现在 - 开始时间」估实际耗时；刚开始就点完成则退回计划时长。
            try:
                started = float(item.get("start_ts") or 0.0)
            except (TypeError, ValueError, OverflowError):
                started = 0.0
            elapsed = (now - started) / 60.0 if started > 0.0 else 0.0
            actual = min(1440.0, elapsed) if elapsed >= 5.0 else float(
                item.get("duration_min") or 60)
        saved = await asyncio.to_thread(store.record_feedback, sid, outcome, actual, now)
        if not saved:
            return {"ok": False, "error": "执行结果写入失败"}
        saved = auto_plan.decorate_items(
            [saved], now, _schedule_cfg(cfg)["lock_sec"])[0]
        stats = await asyncio.to_thread(store.load_schedule_stats) \
            if callable(getattr(store, "load_schedule_stats", None)) else {}
        task_type = str(saved.get("task_type") or schedule_learning.infer_task_type(
            saved.get("title", ""), saved.get("kind", "task"), saved.get("notes", "")))
        new_stats = schedule_learning.update_stats(
            stats, task_type, actual,
            planned_min=float(saved.get("duration_min") or 0),
            outcome=outcome, now=now, alpha=_schedule_cfg(cfg)["alpha"])
        await asyncio.to_thread(store.save_schedule_stats, new_stats)
        replanned = None
        if outcome == "deferred" and bool(getattr(cfg, "auto_plan_enabled", True)):
            try:
                pr = await _run_auto_plan(store, cfg,
                                          days=min(3, _schedule_cfg(cfg)["days"]))
                replanned = {"planned": len(pr.get("assignments", [])),
                             "unscheduled": len(pr.get("unscheduled", []))}
            except Exception as e:          # noqa: BLE001
                print("[Schedule] 推迟后的重排失败（已忽略）：%s" % e)
        _sync_public_site(outcome if outcome in ("done", "deferred", "skipped") else "status",
                          {"title": str(saved.get("title", "")),
                           "status": str(outcome or "done")})
        return {"ok": True, "item": saved, "stats": new_stats.get(task_type, {}),
                "replanned": replanned, "items": _schedule_payload()}

    @app.get("/api/schedule/review")
    async def schedule_review(days: int = 7):
        """每周复盘：按类别的计划 / 实际耗时偏差与完成、推迟计数（只读）。"""
        store = getattr(app.state, "life", None)
        if store is None:
            return {"ok": False, "error": "生命时间线未装配"}
        now = time.time()
        span = max(1, min(365, int(days or 7)))
        history = await asyncio.to_thread(store.list_schedule_history, 500) \
            if callable(getattr(store, "list_schedule_history", None)) else []
        cutoff = now - span * 86400.0

        def _recent(it):
            """``updated_ts`` 是否落在统计窗口内（``cutoff`` 是闭区间左端）；脏值算「不在窗口内」。

            只用于 EWMA 的样本筛选——把脏行排除掉，比让它以 0 参与平均更安全。
            """
            try:
                return float(it.get("updated_ts") or 0.0) >= cutoff
            except (TypeError, ValueError, OverflowError):
                return False

        history = [it for it in history if _recent(it)]
        stats = await asyncio.to_thread(store.load_schedule_stats) \
            if callable(getattr(store, "load_schedule_stats", None)) else {}
        res = schedule_learning.review(history, stats, now=now)
        res["days"] = span
        return res

    # 复盘是**后端的模式**（只把前端棋盘设成只读挡不住她出声）：期间她不能开口——落子 / 聊天 /
    # 闲置 / 提示 / 分析一律可读拒绝，情绪心跳与语气词在 agent 侧冻结（V14）；回看只推 `state`
    # 事件（复用既有 payload 形状），不新增事件种类、不新增 LLM 调用。
    # 复盘**可进可出**且退出后回到进入前的状态：`goto` 只重放一份临时盘面，一个字都不改 `st`
    # （V7/V8），也**不碰** `st.finished` 的既有语义（「🏁 结束之后仍可继续落子」不变）。

    def review_gate():
        """复盘门禁（V6）：命中时返回**可读拒绝**，未命中返回 ``None``。

        判定顺序是**复盘先于 busy**：复盘期间本来就不该有在途回合，两个拒绝的形状刻意不同
        （复盘回 ``{"ok": False, "error": "复盘模式中"}``，busy 回 ``{"ok": False, "busy": True, …}``），
        前端据 ``error`` / ``busy`` 区分提示文案。**两种都不得触碰 ``busy``**。
        """
        if bool(getattr(a(), "review", False)):
            return {"ok": False, "error": "复盘模式中"}
        return None

    @app.post("/api/review")
    async def review(body: dict):
        """进入 / 退出复盘模式（本端点**自身不受**复盘门禁，否则进不去也出不来）。"""
        s = a()
        s.set_review(bool(body.get("on", False)))
        return {"ok": True, "on": bool(s.review)}

    @app.post("/api/review/goto")
    async def review_goto(body: dict):
        """回看第 ``n`` 手（含）的**只读**快照：重放临时盘面并推 `state`，**不改 ``st``**（V7）。

        ``n`` 越界夹到 ``[0, len(move_seq)]``（本任务钉住：不报错、不 500）；返回体回夹好的 ``n``，
        供前端知道实际落在第几手。
        """
        s = a()
        payload = s.review_snapshot(_int(body.get("n"), 0))
        s._emit(events.state(payload))
        return {"ok": True, "busy": s.busy, "n": payload["move_count"]}

    @app.get("/api/review/notes")
    async def review_notes():
        """本局逐手存档 + 亏损手账（V13 之后，悔掉的那几手已从两份账上消失）。

        形状＝ ``st`` 上那两份账的**副本**（空文本的 note **不过滤**——存档是原样回放，
        展示侧的取舍属于前端 D）。本端点同样不被复盘门禁挡（复盘期间正是要读它）。
        """
        s = a()
        return {"ok": True,
                "notes": [dict(n) for n in s.st.move_notes if isinstance(n, dict)],
                "losses": [dict(l) for l in s.st.losses if isinstance(l, dict)]}

    @app.post("/api/review/intro")
    async def review_intro():
        """普通复盘的开场白（**纯本地、零 LLM / 零 TTS**）。

        前端在 ``POST /api/review {"on": true}`` **之前**调用，拿到文字后在聊天区显示
        （只显示、不发声，保持「复盘期间静音」的既有约定）。文案只依据本局真实手数与
        亏损手账，不编造棋形。
        """
        s = a()
        if s.busy:
            return {"ok": False, "busy": True, "state": s.st.payload()}
        if bool(getattr(s, "review", False)):
            return {"ok": False, "error": "复盘模式中"}
        text = persona.review_intro(len(s.st.moves), list(s.st.losses or []))
        return {"ok": True, "text": text}

    # ================= 全盘 AI 复盘（v3.11.5，分段拉取） =================
    @app.post("/api/review/full/segment")
    async def review_full_segment(body: dict):
        """分析棋谱库里的一盘棋的 ``[from, to)`` 这一段，并让 Azure 用强思考点评。

        前端**按段拉取**：上一段的文字/语音播完再请求下一段（TTS 不堆积）。本端点不碰当前对局、
        不改 ``busy``；复盘期间（``review=true``）拒绝，避免两套「只读回看」叠在一起。
        """
        s = a()
        if s.busy:
            return {"ok": False, "busy": True, "state": s.st.payload()}
        if bool(getattr(s, "review", False)):
            return {"ok": False, "error": "先退出当前复盘，再开全盘复盘"}
        store = game_store_of()
        rec = await asyncio.to_thread(store.get_game, _int(body.get("game_id"), 0)) if store is not None else None
        if not rec:
            return JSONResponse(status_code=404, content={"ok": False, "error": "棋谱不存在"})
        # 上面的 to_thread 是一个 await 窗口：两次并发分段请求可能都通过了开头的 busy 检查。
        # 读库回来后再核一次（这一句与 _set_busy 之间没有 await，事件循环不会切走），
        # 否则第二个请求会与第一个共用 llm.think_mode / busy，跑成两段并行的「复盘」。
        if s.busy:
            return {"ok": False, "busy": True, "state": s.st.payload()}
        if bool(getattr(s, "review", False)):
            return {"ok": False, "error": "先退出当前复盘，再开全盘复盘"}
        moves = rec.get("moves") if isinstance(rec.get("moves"), list) else []
        n = len(moves)
        if n <= 0:
            return JSONResponse(status_code=400, content={"ok": False, "error": "这盘棋谱没有落子"})
        start = max(0, min(_int(body.get("from"), 0), n))
        end = max(start, min(_int(body.get("to"), start), n))
        if end <= start:
            return JSONResponse(status_code=400, content={"ok": False, "error": "这一段的起止手数无效"})
        if end - start > full_review.MAX_SPAN:
            end = start + full_review.MAX_SPAN              # 防单次请求把引擎拖太久
        # 这一段的引擎 / LLM / TTS 跑在 busy 里：前端照常「思考中」，且文字会等语音开播再显示。
        # 全盘复盘固定强思考：聊天里的 think_mode 覆盖只加预算，这里再把 llm 档位临时拨到 2
        # （让 `llm_think_extra_body` 这类扩展字段也一起进请求），结束后原样拨回。
        llm = getattr(s, "llm", None)
        prev_think = getattr(llm, "think_mode", 0)
        if hasattr(llm, "set_think_mode"):
            try:
                llm.set_think_mode(2)
            except Exception as e:              # noqa: BLE001 —— 档位切换失败不拖垮复盘
                print("[FullReview] 强思考档位切换失败（继续）：%s" % e)
        owner = s._set_busy(True)
        try:
            result = await full_review.comment_segment(
                s, rec, start, end,
                index=_int(body.get("index"), 0),
                total=max(1, _int(body.get("total"), 1)),
                previous=str(body.get("previous") or ""))
        finally:
            s._clear_busy(owner)
            if hasattr(llm, "set_think_mode"):
                try:
                    llm.set_think_mode(prev_think)
                except Exception:               # noqa: BLE001
                    pass
        return {"ok": True, **result}

    # ================= 棋谱库 + SGF（v3.11.5） =================
    # 只读写独立文件 ``games.db``，不碰当前对局、不碰复盘模式；列表 / 导入 / 导出 / 删除都
    # 不被 busy 门禁挡（它们本来就不改动棋局）。所有故障都回可读错误，绝不把端点打成 500。

    def game_store_of():
        """棋谱库实例；测试装配（``autostart=False`` 且未注入）时为 ``None`` → 各端点回空结果。"""
        return getattr(app.state, "game_store", None)

    def _with_date(rec: dict) -> dict:
        """给棋谱记录补一个 ``date``（本地时区的「YYYY-MM-DD HH:MM」）；``ts`` 脏值退空串。

        只做展示用格式化，**不改原始记录**（返回副本，``ts`` 仍保留给前端排序）。
        """
        rec = dict(rec)
        try:
            rec["date"] = time.strftime("%Y-%m-%d %H:%M", time.localtime(float(rec.get("ts") or 0)))
        except (TypeError, ValueError, OSError):
            rec["date"] = ""
        return rec

    @app.get("/api/games")
    async def games_list():
        """棋谱库列表；**库里一盘都没有时**先塞入内置示例局（首访即时可玩）。"""
        store = game_store_of()
        if store is None:
            return {"ok": True, "games": []}
        try:
            await asyncio.to_thread(store.ensure_demo)
            rows = await asyncio.to_thread(store.list_games)
        except Exception as e:                  # noqa: BLE001 —— 棋谱库故障只丢列表
            print("[Games] 列表读取异常（已忽略）：%s" % e)
            return {"ok": False, "error": "棋谱库读取失败", "games": []}
        return {"ok": True, "games": [_with_date(r) for r in rows if isinstance(r, dict)]}

    @app.get("/api/games/{game_id}")
    async def games_get(game_id: int):
        """一盘棋谱全文（moves / meta / notes / losses）；不存在回 404（可读错误，不抛）。"""
        store = game_store_of()
        rec = await asyncio.to_thread(store.get_game, game_id) if store is not None else None
        if not rec:
            return JSONResponse(status_code=404, content={"ok": False, "error": "棋谱不存在"})
        return {"ok": True, "game": _with_date(rec)}

    @app.get("/api/games/{game_id}/remark")
    async def games_remark(game_id: int):
        """棋谱库某局的「她的回忆」：纯本地短文案（零 LLM、零引擎）。

        只用记录里真实存在的日期 / 手数 / 黑方胜率 / 总结 / 来源，不编造对局内容；
        前端在载入某局后展示在详情页，不打断翻手与全盘复盘。
        """
        store = game_store_of()
        rec = await asyncio.to_thread(store.get_game, game_id) if store is not None else None
        if not rec:
            return JSONResponse(status_code=404, content={"ok": False, "error": "棋谱不存在"})
        return {"ok": True, "text": persona.library_remark(_with_date(rec), time.time())}

    @app.get("/api/games/{game_id}/sgf")
    async def games_sgf(game_id: int):
        """导出 SGF（``application/x-go-sgf`` 附件）；不存在回 404。

        ``sgf.to_sgf`` 是纯函数，只做字符串拼装，不读盘、不改记录。
        """
        store = game_store_of()
        rec = await asyncio.to_thread(store.get_game, game_id) if store is not None else None
        if not rec:
            return JSONResponse(status_code=404, content={"ok": False, "error": "棋谱不存在"})
        text = sgf.to_sgf(rec)
        return Response(content=text, media_type="application/x-go-sgf",
                        headers={"Content-Disposition": 'attachment; filename="azure_game_%d.sgf"' % game_id})

    @app.post("/api/games/import")
    async def games_import(body: dict):
        """导入 SGF：**逐手重放校验**后才入库；坏棋谱回可读 error（400）。"""
        raw = body.get("sgf")
        if not isinstance(raw, str) or raw.strip() == "":
            return JSONResponse(status_code=400, content={"ok": False, "error": "空棋谱"})
        parsed = await asyncio.to_thread(sgf.parse_sgf, raw)
        if not parsed.get("ok"):
            return JSONResponse(status_code=400,
                                content={"ok": False, "error": str(parsed.get("error") or "棋谱解析失败")})
        store = game_store_of()
        if store is None:
            return JSONResponse(status_code=503, content={"ok": False, "error": "棋谱库不可用"})
        rec = {
            "ts": time.time(),
            "moves": parsed["moves"],
            "move_count": len(parsed["moves"]),
            "final_black_wr": None,
            "final_score": None,
            "result": parsed.get("result") or "",
            "summary": parsed.get("summary") or "",
            "meta": {
                "black": parsed.get("black") or cfg.prompt_user_name,
                "white": parsed.get("white") or cfg.assistant_name,
                "source": "import",
                "sgf_date": parsed.get("date") or "",
                "notes": parsed.get("notes") or [],
                "losses": [],
            },
        }
        game_id = await asyncio.to_thread(store.add_game, rec)
        if not game_id:
            return JSONResponse(status_code=503, content={"ok": False, "error": "棋谱写入失败（库不可用）"})
        return {"ok": True, "id": int(game_id)}

    @app.delete("/api/games/{game_id}")
    async def games_delete(game_id: int):
        """删除一盘棋谱；不存在 / 库不可用回 404（**不碰当前对局**，只删库里的记录）。"""
        store = game_store_of()
        ok_del = await asyncio.to_thread(store.delete_game, game_id) if store is not None else False
        if not ok_del:
            return JSONResponse(status_code=404, content={"ok": False, "error": "棋谱不存在"})
        return {"ok": True}

    # ================= 云端语音（计划 05） =================
    # 对局中的台词由 WS 的 `speech` 事件驱动（前端据 id 来拉音频）；这里两个端点是**试听/手动用**的。
    # 任何合成失败都只回可读错误（409 / 404），绝不把端点打成 500、更不影响对局。

    def tts_of():
        """当前 TTS 客户端；未装配时为 ``None``（端点据此退化为可读错误）。

        名字与 lifespan 里的局部变量 ``tts_client`` 区分开，避免两个作用域同名造成误读。
        """
        return getattr(app.state, "tts", None)

    @app.post("/api/tts/speak")
    async def tts_speak(body: dict):
        """试听：``{text}`` → ``audio/wav``；合成不出音频（关闭 / 系统语音 / 空文本）→ 409。"""
        c = tts_of()
        raw = body.get("text")
        text = raw.strip() if isinstance(raw, str) else ""
        if c is None or text == "":
            return JSONResponse({"ok": False, "error": "没有可朗读的文本"}, status_code=409)
        try:
            res = await c.speak(text)
        except Exception as e:                  # noqa: BLE001 —— 合成异常只回可读错误
            print("[TTS] 试听合成失败：%s" % e)
            return JSONResponse({"ok": False, "error": "语音合成失败，请稍后再试"}, status_code=409)
        res = res if isinstance(res, dict) else {}
        if str(res.get("mode") or "none") != "openai":
            return JSONResponse({"ok": False, "error": "当前语音方式不产生音频（请在设置里改用云端语音）"},
                                status_code=409)
        try:
            blob = c.audio(str(res.get("id") or ""))
        except Exception as e:                  # noqa: BLE001
            print("[TTS] 试听取音频失败：%s" % e)
            blob = None
        if not blob:
            return JSONResponse({"ok": False, "error": "音频已过期，请重试"}, status_code=409)
        return Response(content=bytes(blob), media_type=_audio_media_type(bytes(blob)))

    @app.get("/api/tts/audio/{audio_id}")
    async def tts_audio(audio_id: str):
        """取一条已合成的音频（``speech`` 事件 ``mode=="openai"`` 时带的 id）；未命中 → 404。"""
        c = tts_of()
        try:
            blob = c.audio(audio_id) if c is not None else None
        except Exception as e:                  # noqa: BLE001 —— 取不到就 404，绝不上抛
            print("[TTS] 取音频失败：%s" % e)
            blob = None
        if not blob:
            return JSONResponse({"ok": False, "error": "音频不存在或已过期"}, status_code=404)
        return Response(content=bytes(blob), media_type=_audio_media_type(bytes(blob)))

    # ================= 长期记忆管理面 =================
    # 默认关闭（memory_enabled=false）时全部退化为可读的空结果：查询面可用、写入被拒。
    # 任何记忆故障（死库 / embedding 报错）都只打日志，绝不打成 500、也不影响对局。

    def mem_k(body: dict) -> int:
        """召回条数：显式 ``k`` 优先（≤0 ＝不召回），否则用配置的 ``memory_top_k``（原始值，0＝不召回）。

        不再把 0 兜底成 3：``memory_top_k=0`` 与出话路径的 ``recall_for`` 同一语义——
        记忆开着但不召回，管理面据此返回空列表。
        """
        raw = body.get("k")
        if raw is None:
            return max(0, int(getattr(cfg, "memory_top_k", 3) or 0))
        return max(0, _int(raw, 0))

    def mem_event(op, tag, text, score=0.0):
        """把一次记忆动作作为元数据推给客户端（不是台词；前端只记一行日志）。"""
        bus = getattr(a(), "bus", None)
        if bus is None:
            return
        try:
            bus.publish(events.memory(op, tag, text, score))
        except Exception as e:                  # noqa: BLE001 —— 推不出去不影响端点结果
            print("[Memory] 事件推送失败（已忽略）：%s" % e)

    @app.get("/api/boardgame/health")
    async def boardgame_health():
        """桌游联机探活：客户端用它确认另一位助手的后端是否在。"""
        return {"ok": True, "assistant": prompts.assistant_id,
                "assistant_name": prompts.assistant_name}

    @app.post("/api/boardgame/decide")
    async def boardgame_decide(body: dict):
        """桌游助手决策：客户端给「局面 + 候选行动」，这里只选下标。

        规则/状态在 Godot 客户端；本端点不保存会话，失败一律回退到 1 号（脚本推荐），
        绝不因为 LLM 慢或坏把整局卡住。
        """
        ag = a()
        if ag is None or getattr(ag, "llm", None) is None:
            return {"ok": False, "choice": 0, "line": "", "fallback": True}
        payload = dict(body or {})
        try:
            payload.setdefault("mood", ag._mood_axis())
            payload.setdefault("assistant_name", prompts.assistant_name)
            life = ag._life_fields()
            payload.setdefault("affinity", life.get("affinity", 0.35))
            payload.setdefault("trust", life.get("trust", 0.5))
        except Exception:                      # noqa: BLE001 —— 情绪取不到按平静
            pass
        return await boardgame.decide(ag, payload)

    @app.post("/api/boardgame/say")
    async def boardgame_say(body: dict):
        """桌游群聊：给一句符合人设的短台词；失败返回空串，客户端跳过即可。"""
        ag = a()
        if ag is None or getattr(ag, "llm", None) is None:
            return {"ok": False, "text": "", "fallback": True}
        payload = dict(body or {})
        try:
            payload.setdefault("mood", ag._mood_axis())
            payload.setdefault("assistant_name", prompts.assistant_name)
            life = ag._life_fields()
            payload.setdefault("affinity", life.get("affinity", 0.35))
            payload.setdefault("trust", life.get("trust", 0.5))
            # v6.0.0：只有玩家真的问了关系 / 提到别人 / 问输赢时才记一次好感事件，
            # 普通插话不刷好感。
            if str(payload.get("intent") or "") in ("team", "jealous", "win"):
                ag._life_touch("boardgame", source="boardgame",
                               summary=str(payload.get("trigger") or "")[:60])
        except Exception:                      # noqa: BLE001
            pass
        return await boardgame.say(ag, payload)

    @app.post("/api/boardgame/finish")
    async def boardgame_finish(body: dict):
        """一局结束：把桌游结果写进当前助手自己的记忆（失败不影响客户端）。"""
        ag = a()
        if ag is None:
            return {"ok": False}
        return await boardgame.finish(ag, dict(body or {}))

    @app.post("/api/memory/query")
    async def memory_query(body: dict):
        """检索长期记忆 → ``{"ok": True, "items": [{id,ts,kind,tag,text,score}]}``。

        召回走 ``asyncio.to_thread``：慢 embedding / 大库扫描不得冻住事件循环。
        """
        store = mem_store()
        items = []
        if store is not None:
            try:
                q = str(body.get("query", "") or "")
                try:
                    floor = max(0.0, min(1.0, float(getattr(cfg, "memory_min_score", 0.0) or 0.0)))
                except (TypeError, ValueError):
                    floor = 0.0
                try:
                    items = list(await asyncio.to_thread(
                        store.recall, q, mem_k(body), min_score=floor) or [])
                except TypeError:               # 旧替身只收 (query, k)
                    items = list(await asyncio.to_thread(store.recall, q, mem_k(body)) or [])
            except Exception as e:              # noqa: BLE001
                print("[Memory] 查询失败（已忽略）：%s" % e)
                items = []
        for it in items:
            if isinstance(it, dict):
                mem_event("recall", it.get("tag", ""), it.get("text", ""), it.get("score", 0.0))
        return {"ok": True, "items": items}

    @app.post("/api/memory/write")
    async def memory_write(body: dict):
        """手动写一条长期记忆 → ``{"ok": bool, "id": int|null}``（关闭 / 空文本被拒）。

        写入（含 embedding 往返）同样走 ``asyncio.to_thread``。
        """
        raw = body.get("text")
        text = str(raw).strip() if isinstance(raw, str) else ""
        tag = str(body.get("tag", "") or "")
        store = mem_store()
        if store is None or text == "":
            return {"ok": False, "id": None}
        try:
            mem_id = await asyncio.to_thread(store.write, text, kind="fact", tag=tag)
        except Exception as e:                  # noqa: BLE001
            print("[Memory] 写入失败（已忽略）：%s" % e)
            mem_id = None
        if mem_id is None:
            return {"ok": False, "id": None}
        mem_event("write", tag, text, 0.0)
        return {"ok": True, "id": mem_id}

    @app.get("/api/memory/stats")
    async def memory_stats():
        """长期记忆体量 → ``{"ok": True, "rows", "games", "has_vectors", "db"}``。"""
        store = mem_store()
        st = {}
        if store is not None:
            try:
                st = dict(store.stats() or {})
            except Exception as e:              # noqa: BLE001
                print("[Memory] 统计失败（已忽略）：%s" % e)
                st = {}
        return {"ok": True,
                "rows": _int(st.get("rows"), 0),
                "games": _int(st.get("games"), 0),
                "has_vectors": _int(st.get("has_vectors"), 0),
                "db": str(st.get("db", "") or "")}

    @app.post("/api/testing/reset")
    async def testing_reset(body: dict | None = None):
        """测试 / 一键重置：清空聊天 / 长期记忆 / episode，情绪与慢变量回到基线。

        默认不删除日程、课程、棋谱与画像（旧版行为不变）；请求体 ``{"all": true}`` 时
        追加清空全部日程 / 课程，并把空日程同步到共享日程网页。
        聊天正在生成时拒绝执行，避免旧回合写回清理后的库。
        """
        s = a()
        clear_all = bool((body or {}).get("all", False))
        if bool(getattr(s, "busy", False)):
            return {"ok": False, "busy": True}
        # 先取消还在排队 / 正在跑的后台感情小调用与聊天排程任务，防止它们补写记忆。
        try:
            cancel = getattr(s, "cancel_background_llm", None)
            if callable(cancel):
                cancel()
        except Exception:                   # noqa: BLE001
            pass
        for task in list(getattr(app.state, "chat_capture_tasks", set()) or []):
            try:
                task.cancel()
            except Exception:               # noqa: BLE001
                pass
        removed = 0
        store = mem_store()
        if store is not None:
            try:
                removed = int(store.forget(all=True) or 0)
            except Exception as e:          # noqa: BLE001
                print("[Memory] 测试清理失败（已忽略）：%s" % e)
        hist = getattr(getattr(s, "st", None), "chat_history", None)
        if isinstance(hist, list):
            hist.clear()
        # 清掉回忆链与聊天序号：下一句不会接着已删除的旧事。
        try:
            s._recall_chain = {}
            s._recall_chain_end_ts = 0.0
            s._chat_seq = 0
        except Exception:                   # noqa: BLE001
            pass
        life = getattr(app.state, "life", None)
        life_info = {}
        schedule_removed = 0
        if life is not None:
            try:
                life_info = life.reset_chat_state() or {}
            except Exception as e:          # noqa: BLE001
                print("[Life] 测试清理失败（已忽略）：%s" % e)
            if clear_all:
                try:
                    info = life.reset_all_schedule() or {}
                    schedule_removed = int(info.get("removed", 0) or 0)
                except Exception as e:      # noqa: BLE001
                    print("[Life] 一键重置日程失败（已忽略）：%s" % e)
        if clear_all:
            # 共享日程网页同步清空；失败只打日志，不影响重置结果。
            try:
                # 不传 event：重置不该在留言板留下「又推特了一条日程」这类误导留言。
                _sync_public_site(None, None)
            except Exception as e:          # noqa: BLE001
                print("[ScheduleExport] 重置后同步网页失败（已忽略）：%s" % e)
        try:
            s.mood.reset()
            s._lingering_mood = None
            s._mood_reason = ""
            s._mood_reason_until = -1
            s._mood_desc = ""
            s._soft_note = ""
            s._soft_note_turns = 0
            s.sync_mood(True)
            save_life = getattr(s, "save_life", None)
            if callable(save_life):
                save_life()
        except Exception as e:              # noqa: BLE001
            print("[Agent] 测试清理情绪失败（已忽略）：%s" % e)
        try:
            mood = s.mood_payload()
        except Exception:                   # noqa: BLE001
            mood = {}
        return {
            "ok": True,
            "removed": removed,
            "schedule_removed": schedule_removed,
            "chat_events": int((life_info or {}).get("events", 0) or 0),
            "mood": mood,
        }

    @app.post("/api/memory/forget")
    async def memory_forget(body: dict):
        """忘掉长期记忆 → ``{"ok": True, "removed": int}``（``{ids:[…]}`` 或 ``{all:true}``）。"""
        store = mem_store()
        if store is None:
            return {"ok": True, "removed": 0}
        ids = body.get("ids")
        if isinstance(ids, list):
            ids = [i for i in (_int(x, -1) for x in ids) if i >= 0]
        else:
            ids = None                          # 非列表（含缺省）＝不按 id 删
        try:
            removed = int(store.forget(ids, all=bool(body.get("all", False))) or 0)
        except Exception as e:                  # noqa: BLE001
            print("[Memory] 删除失败（已忽略）：%s" % e)
            removed = 0
        return {"ok": True, "removed": removed}

    @app.websocket("/ws")
    async def ws(sock: WebSocket):
        """事件通道：连接即收 ``hello``，随后持续转发总线上的一切事件（后端只推、不收）。

        **输出**：``hello``（快照 + 情绪 + busy，首屏对齐）→ 可能一条主动约战提醒（模板句、零 LLM）
        → 之后每条事件原样 ``send_json``（``message`` / ``state`` / ``speech`` / ``token`` …）。
        **硬约束**：① ``subscribe`` 与 ``finally`` 的 ``unsubscribe`` 必须成对，否则总线会一直
        往已死的队列里塞事件；② ``greet_with_context`` 失败只打日志，**绝不许**影响这条连接
        （它只是锦上添花的一条 message）；③ 本端点**不读**客户端消息，所有命令走 REST。
        """
        await sock.accept()
        s = a()
        q = s.bus.subscribe()
        try:
            await sock.send_json(events.hello(s.st.payload(), s.mood_payload(), s.busy))
            # v3.9.0（Q5）：玩家连上时的**主动约战提醒**——只读一次「距上次对局」挑一句模板台词
            # （零 LLM 调用），实例上的标记保证**跨重连不重复**。任何故障都不影响这条连接。
            try:
                await s.greet_with_context()
            except Exception as e:              # noqa: BLE001 —— 提醒失败绝不影响 WS
                print("[WS] 主动约战提醒失败（已忽略）：%s" % e)
            while True:
                event = await q.get()
                await sock.send_json(event)
        except WebSocketDisconnect:
            pass
        except Exception as e:
            print("[WS] 连接异常：%s" % e)
        finally:
            s.bus.unsubscribe(q)

    return app


app = create_app()


if __name__ == "__main__":
    import uvicorn
    _harden_stdout()                         # v3.9.0：日志编码不再把整回合打挂（见函数注释）
    # 双后端热切换（v5.0.2）：Azure 8000 / Bordeaux 8001 可同时常驻，切换只换前端端口。
    # 未设置 COMPASSISTANT_PORT 时保持旧行为（8000）。
    try:
        _port = int(os.environ.get("COMPASSISTANT_PORT", "8000") or "8000")
        if not (1024 <= _port <= 65535):
            _port = 8000
    except (TypeError, ValueError):
        _port = 8000
    print("%s 后端启动...（端口 %d；KataGo 走云服务，LLM 走云端）"
          % (app.state.cfg.assistant_name, _port))
    uvicorn.run(app, host="127.0.0.1", port=_port)

"""长期记忆服务：把配置变成 ``MemoryStore``，并负责召回文本与写入。

职责边界：
- ``memory_enabled=False`` 时**零开销**：不建数据库文件、不调任何接口（构造期直接返回）；
- embedding 由 ``build_embed_fn`` 按配置装配：**本地 GGUF（llama.cpp）/ OpenAI 兼容 HTTP /
  关闭**三态；本地加载失败可降级 HTTP，全部不可用则退回关键词检索（401 / 超时同样只影响
  检索质量，不影响出话）；
- ``recall_for`` 返回可直接注入提示词的文本（包装措辞在 ``prompts.long_term_note``）；
- ``EmbedProvider`` 带模型指纹、查询指令前缀、LRU 缓存与批量编码；``MemoryStore`` 的
  ``vectors`` 表按指纹隔离，启动后台回填当前模型向量；
- 数据库默认落在 ``<backend>/data/memory.db``（``backend/data/`` 已 gitignore，属运行产物），
  目录按需创建；路径留空也走这个默认值。

所有故障都不上抛：本模块只把 ``MemoryStore`` 的失败安全结果透传给编排层。
"""
# 【跨文件】上游：— ｜ 下游：association.py、lanes.py ｜ 总览：docs/PROJECT_MAP.md



import hashlib
import math
import os
import threading
import time
from collections import OrderedDict

from langchain_openai import OpenAIEmbeddings

from . import lanes
from . import association as assoc_mod
from .memory import MemoryStore, inject_text

# 默认库路径：<backend>/data/memory.db（backend/data/ 已 gitignore，属运行产物）
DEFAULT_DB_PATH = os.path.join(
    os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "data", "memory.db")

EMBED_TIMEOUT_SEC = 10.0        # 单次 embedding 超时（与工具层单次调用上限一致）；配置 embed_timeout 可收紧

# 本地 GGUF 模型按路径缓存（同一进程只加载一次；首次加载约 1 秒 / 609MB 模型）
_LOCAL_MODELS = {}
_LOCAL_LOCK = threading.Lock()


def _embed_timeout(cfg) -> float:
    """单次 embedding 超时：按 ``embed_timeout`` 收紧；缺字段 / 非正数 / 脏值退回 ``EMBED_TIMEOUT_SEC``。"""
    try:
        t = float(getattr(cfg, "embed_timeout", 0.0) or 0.0)
    except (TypeError, ValueError):
        return EMBED_TIMEOUT_SEC
    return t if t > 0.0 else EMBED_TIMEOUT_SEC


class EmbedProvider:
    """可调用的 embedding 提供者：``provider(text, query=False)``；可附带批量与模型指纹。

    ``model_id`` 写进向量表，用来防止「换了 embedding 模型仍拿旧向量召回」；
    ``query_prefix`` 只作用于查询（Qwen3-Embedding 之类的模型需要指令前缀时用）。
    """

    def __init__(self, fn, model_id="", query_prefix="", batch_fn=None, kind="http"):
        """包装一个**同步** embedding 函数，并带上「模型指纹 / 查询前缀 / 批量实现」。

        **输入**：``fn(text, query=False)`` 或旧的一参函数；``model_id`` 写进向量表用来防
        「换了模型仍拿旧向量召回」；``query_prefix`` 只作用于查询；``batch_fn`` 可选；
        ``kind`` 仅用于日志 / 排障（``local`` / ``http``）。
        **硬约束**：本对象是**同步可调用**，调用方必须放进 ``asyncio.to_thread``（见 ``memory.py``）。
        """
        self._fn = fn
        self.model_id = str(model_id or "")
        self.query_prefix = str(query_prefix or "")
        self._batch_fn = batch_fn
        self.kind = str(kind or "")

    def __call__(self, text, query=False):
        """算一条 embedding：``query=True`` 时拼上查询前缀；兼容只收一个参数的旧替身。"""
        prefix = self.query_prefix if query and self.query_prefix else ""
        try:
            return self._fn(prefix + str(text), query=query)
        except TypeError:                   # 旧替身只收一个参数
            return self._fn(prefix + str(text))

    def batch(self, texts, query=False):
        """批量 embedding；提供者没有批量实现时逐条回退。"""
        items = list(texts or [])
        if not items:
            return []
        prefix = self.query_prefix if query and self.query_prefix else ""
        if callable(self._batch_fn):
            try:
                return self._batch_fn([prefix + str(t) for t in items], query=query)
            except TypeError:
                return self._batch_fn([prefix + str(t) for t in items])
        return [self(t, query=query) for t in items]


def _resolve_local_embed_path(raw):
    """把本地 embedding 的配置路径解析成真实文件。

    v4.8.0：工作区可能被改名（KataGo → CompassistantGo），配置文件里留的是旧绝对路径。
    先在原路径找，再按文件名到仓库根 / 工作区根 / 两者的 models 目录找；
    找不到就原样返回，让上层打日志并降级（绝不抛）。
    """
    raw_s = str(raw or "").strip()
    if raw_s == "":
        return ""
    path = os.path.abspath(os.path.expanduser(raw_s))
    if os.path.isfile(path):
        return path
    name = os.path.basename(path)
    if not name:
        return path
    repo = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    roots = [repo, os.path.dirname(repo)]
    for root in roots:
        for sub in ("models", ""):
            cand = os.path.join(root, sub, name)
            if os.path.isfile(cand):
                return cand
    return path


def _make_local_provider(cfg):
    """本地 GGUF（llama.cpp）提供者：懒加载、L2 归一化、文本缓存、单模型锁。"""
    path = str(getattr(cfg, "embed_local_model", "") or "").strip()
    if path == "":
        return None
    path = _resolve_local_embed_path(path)
    if not os.path.isfile(path):
        print("[Memory] 本地 embedding 模型不存在（%s），降级为关键词 / HTTP" % path)
        return None
    try:
        from llama_cpp import Llama
    except Exception as e:                  # noqa: BLE001 —— 未安装依赖时不影响记忆功能
        print("[Memory] 未安装 llama-cpp-python，本地 embedding 不可用（可继续用关键词）：%s" % e)
        return None

    model_id = str(getattr(cfg, "embed_model", "") or "").strip() or (
        "local:" + os.path.basename(path))
    cache_size = max(0, int(getattr(cfg, "embed_cache_size", 0) or 0))
    threads = max(1, int(getattr(cfg, "embed_local_threads", 8) or 8))
    n_ctx = max(64, int(getattr(cfg, "embed_local_ctx", 512) or 512))
    n_batch = max(1, int(getattr(cfg, "embed_batch_size", 16) or 16))
    gpu_layers = int(getattr(cfg, "embed_local_gpu_layers", 0) or 0)

    with _LOCAL_LOCK:
        got = _LOCAL_MODELS.get(path)
        if got is None:
            try:
                got = Llama(model_path=path, embedding=True, n_gpu_layers=gpu_layers,
                            n_ctx=n_ctx, n_threads=threads, n_batch=n_batch, verbose=False)
                _LOCAL_MODELS[path] = got
                print("[Memory] 本地 embedding 已加载：%s（gpu_layers=%d）" % (path, gpu_layers))
            except Exception as e:          # noqa: BLE001
                print("[Memory] 本地 embedding 加载失败（降级关键词）：%s" % e)
                return None
    llm = got
    call_lock = threading.Lock()
    cache = OrderedDict()
    cache_lock = threading.Lock()

    def _norm(vec):
        """L2 归一化：余弦相似度在单位向量上退化成点积，检索时省一次开方。

        零向量用 ``or 1.0`` 兜底（不产生除零）；返回**新 list**，不共享调用方的对象。
        """
        arr = [float(x) for x in vec]
        n = math.sqrt(sum(x * x for x in arr)) or 1.0
        return [x / n for x in arr]

    def _cache_key(text):
        """缓存键：文本的 SHA-256（定长、避免超长文本当键；不做跨进程持久化）。"""
        return hashlib.sha256(str(text).encode("utf-8")).hexdigest()

    def _get_cached(text):
        """embedding 的 LRU 读：命中就移到队尾（最近使用），未命中返回 None。

        缓存键是文本的哈希（`_cache_key`），值是**归一化后的向量副本**——返回 list 拷贝，
        调用方改它不会污染缓存。`embedding_cache <= 0` 时整体关闭（零开销路径）。
        """
        if cache_size <= 0:
            return None
        key = _cache_key(text)
        with cache_lock:
            hit = cache.get(key)
            if hit is not None:
                cache.move_to_end(key)
            return list(hit) if hit is not None else None

    def _put_cached(text, vec):
        """embedding 的 LRU 写：插到队尾，超出 `embedding_cache` 就从队首淘汰。

        线程安全靠 `cache_lock`（`_embed_many` 会在线程池里并发跑）。
        """
        if cache_size <= 0:
            return
        key = _cache_key(text)
        with cache_lock:
            cache[key] = list(vec)
            cache.move_to_end(key)
            while len(cache) > cache_size:
                cache.popitem(last=False)

    def _embed_one(text):
        """单条 embedding：先查 LRU，再进 `call_lock` 调本地模型，结果归一化后回填缓存。

        `call_lock` 是**进程内**串行锁：llama-server 只有一个 embedding 槽位，
        并发调用会被服务端排队甚至取消（与生成槽位同理）。
        注意这里是**同步**函数，调用方必须把它放进 `asyncio.to_thread`（见 `_embed` 的包装）。
        """
        cached = _get_cached(text)
        if cached is not None:
            return cached
        with call_lock:
            out = llm.create_embedding(str(text))
        vec = _norm(out["data"][0]["embedding"])
        _put_cached(text, vec)
        return vec

    def _embed_many(texts):
        """批量 embedding：只把**缓存没命中**的文本发出去，再按 `index` 回填。

        为什么要批量：一次请求的 token 上限远大于单条文本，写入记忆（一次几十条）时
        逐条发会成倍拖慢（每次都要过一遍 `call_lock`）。
        返回顺序与入参**严格一致**（先查缓存、缺的再单条补），调用方可直接按下标对齐。
        """
        items = [str(t) for t in texts]
        missing = []
        for t in items:
            if _get_cached(t) is None and t not in missing:
                missing.append(t)
        if missing:
            with call_lock:
                out = llm.create_embedding(missing)
            for row in out.get("data", []):
                idx = int(row.get("index", 0))
                if 0 <= idx < len(missing):
                    _put_cached(missing[idx], _norm(row["embedding"]))
        return [_get_cached(t) or _embed_one(t) for t in items]

    return EmbedProvider(_embed_one, model_id=model_id,
                         query_prefix=str(getattr(cfg, "embed_query_prefix", "") or ""),
                         batch_fn=_embed_many, kind="local")


def _make_http_provider(cfg):
    """OpenAI 兼容 HTTP 提供者（也可以指向 llama-server / vLLM 的 /v1/embeddings）。"""
    url = str(getattr(cfg, "embed_base_url", "") or "").strip()
    model = str(getattr(cfg, "embed_model", "") or "").strip()
    key = str(getattr(cfg, "embed_api_key", "") or "").strip()
    if url == "" or model == "":
        return None
    if key == "":
        host = url.split("//", 1)[-1].split("/", 1)[0].split(":", 1)[0].lower()
        if host not in ("127.0.0.1", "localhost", "::1"):
            return None
        key = "sk-local"                     # 本机服务通常不校验 key，占位即可
    try:
        client = OpenAIEmbeddings(
            model=model,
            base_url=url,
            api_key=key,
            timeout=_embed_timeout(cfg),
            max_retries=0,
            check_embedding_ctx_length=False,
        )
    except Exception as e:                  # noqa: BLE001 —— 装配失败只降级，不抛回编排层
        print("[Memory] embedding 配置不可用（降级为关键词检索）：%s" % e)
        return None

    def embed(text, query=False):
        """HTTP 提供者的单条实现：``OpenAIEmbeddings.embed_query`` → ``list[float]``。

        ``query`` 参数在这里**不被使用**（前缀由外层 ``EmbedProvider`` 统一加），
        保留它只是为了与 ``EmbedProvider.__call__`` 的签名对齐。
        """
        return [float(x) for x in client.embed_query(str(text))]

    def embed_many(texts, query=False):
        """HTTP 批量实现（v6.0.5）：云端 embedding 按 ``embed_documents`` 一次发一批。

        API 版不再有本地 GGUF 的 0.1~0.4 秒/条速度；逐条回退会让启动回填与记忆写入变成
        N 次网络往返。``EmbedProvider.batch`` 优先走这里，整批一个请求、顺序按返回下标对齐。
        """
        items = [str(t) for t in texts]
        got = client.embed_documents(items)
        return [[float(x) for x in vec] for vec in got]

    return EmbedProvider(embed, model_id=model,
                         query_prefix=str(getattr(cfg, "embed_query_prefix", "") or ""),
                         batch_fn=embed_many, kind="http")


def build_embed_fn(cfg):
    """按配置装配 embedding 提供者；不可用时返回 ``None``（记忆退化为关键词检索）。

    模式（v4.3.1，参考 MaiBot 的「本地模型 + 可降级 + 模型一致性」思路）：
    - ``local``：本地 GGUF（llama.cpp，默认 CPU，不抢主 LLM 显存）；
    - ``http``：OpenAI 兼容 ``/v1/embeddings``；
    - ``auto``：本地模型文件存在就用本地，否则完整 HTTP 配置就用 HTTP；
    - ``off``：明确关闭向量，只走关键词。

    任何装配失败都只返回 ``None`` / 降级，绝不让记忆把后端拖垮。
    """
    mode = str(getattr(cfg, "embed_mode", "auto") or "auto").strip().lower()
    if mode not in ("auto", "local", "http", "off"):
        mode = "auto"
    if mode == "off":
        return None
    local_path = str(getattr(cfg, "embed_local_model", "") or "").strip()
    can_local = local_path != "" and os.path.isfile(_resolve_local_embed_path(local_path))
    if mode in ("auto", "local") and can_local:
        got = _make_local_provider(cfg)
        if got is not None:
            return got
    # local 模式加载失败 / 模型文件缺失时，只要 HTTP 三件套可用也允许降级；
    # 这样“配置写 local、实际没装 llama.cpp”不会把记忆直接退回关键词。
    got = _make_http_provider(cfg)
    if got is not None:
        return got
    return None


class MemoryService:
    """长期记忆的门面：配置 → ``MemoryStore``，对外只暴露召回与写入两个动作。"""

    def __init__(self, cfg):
        """按配置装配；``memory_enabled=False`` 时直接返回（不建库、不调 embedding）。

        **输入**：后端配置对象。读的键：``memory_enabled`` / ``memory_db_path`` /
        ``memory_top_k`` / ``memory_max_inject_chars`` / ``memory_min_score`` /
        ``cross_assistant_enabled`` / ``assistant_name`` / ``embed_*``。
        **输出**：无；成功后 ``self.store`` 非空（``available`` 为真）。
        **跨文件**：``build_embed_fn`` → 本文件；``MemoryStore`` → ``memory.py``（向量表按指纹隔离）；
        装配点 ``main.py`` 的 lifespan，测试注入 ``memory_db_path`` 指向临时库。
        **硬约束**：关闭时**零开销**（不 makedirs、不建库、不加载模型）；目录建不出来只打日志，
        由 ``MemoryStore`` 再兜一次；向量回填是**守护线程**，绝不阻塞启动与聊天。
        """
        self.store = None                   # MemoryStore | None：Task 4 的查询 / 统计 / 删除直接用它
        self.elements = None                # ElementMemory | None：元素 / 事件簇（v5.1.3）
        self.assistant_name = str(getattr(cfg, "assistant_name", "Azure") or "Azure")
        self.assistant_id = str(getattr(cfg, "assistant_id", "azure") or "azure").strip().lower()
        # v5.1.3：对外标签（情绪 + 一条自选记忆）默认开启；失败只打日志。
        self._status_enabled = bool(getattr(cfg, "status_card_enabled", True))
        self._data_root = ""
        self.cross_assistant_enabled = bool(getattr(cfg, "cross_assistant_enabled", True))
        self._other_note_text = ""
        self._other_note_ts = 0.0
        self.embed_provider = None          # EmbedProvider | None：本地 GGUF / HTTP / 关键词降级
        self._top_k = max(0, int(getattr(cfg, "memory_top_k", 0) or 0))
        self._max_chars = max(0, int(getattr(cfg, "memory_max_inject_chars", 0) or 0))
        try:
            self._min_score = max(0.0, min(1.0, float(getattr(cfg, "memory_min_score", 0.0) or 0.0)))
        except (TypeError, ValueError):
            self._min_score = 0.0
        if not bool(getattr(cfg, "memory_enabled", False)):
            return
        db = str(getattr(cfg, "memory_db_path", "") or "").strip() or DEFAULT_DB_PATH
        try:
            d = os.path.dirname(os.path.abspath(db))
            if d and not os.path.isdir(d):
                os.makedirs(d, exist_ok=True)
        except Exception as e:              # noqa: BLE001 —— 目录建不出来由 MemoryStore 再兜一次
            print("[Memory] 数据目录不可用：%s" % e)
        provider = build_embed_fn(cfg)
        self.embed_provider = provider
        model_id = str(getattr(provider, "model_id", "") or "")
        self.store = MemoryStore(db, embed_fn=provider, embed_model=model_id,
                                 assistant_name=self.assistant_name)
        try:
            from . import status_card
            self._data_root = status_card.shared_dir(db)
        except Exception as e:                  # noqa: BLE001
            print("[StatusCard] 共享目录解析失败（已忽略）：%s" % e)
            self._data_root = ""
        # v5.1.3：元素记忆 / 事件簇与旧库同目录、独立文件；失败时整层关闭，旧召回不受影响。
        try:
            from .element_memory import ElementMemory
            elements_db = os.path.join(os.path.dirname(os.path.abspath(db)), "elements.db")
            self.elements = ElementMemory(
                elements_db, embed_fn=provider, assistant_name=self.assistant_name,
                enabled=bool(getattr(cfg, "memory_elements_enabled", True)))
        except Exception as e:                  # noqa: BLE001
            print("[Elements] 装配失败（降级为不启用）：%s" % e)
            self.elements = None
        # v4.3.1（参考 MaiBot 的向量一致性 / 回填思路）：切到本地模型后，
        # 旧向量（别的模型 / 没向量）不算数；后台补齐当前模型的向量，不阻塞启动与聊天。
        if (provider is not None and self.store is not None
                and bool(getattr(cfg, "embed_backfill", True))):
            batch = max(1, int(getattr(cfg, "embed_batch_size", 16) or 16))
            t = threading.Thread(target=self._backfill_worker, args=(batch,),
                                 name="memory-embed-backfill", daemon=True)
            t.start()

    @property
    def available(self) -> bool:
        """功能是否启用（默认关闭时为 ``False``；库本身打不开时 store 内部还会降级）。"""
        return self.store is not None

    def other_note(self, ttl_sec: float = 60.0) -> str:
        """另一位助手的「存在 + 最近近况」短提示；关闭 / 无记录返回空串。

        只读 ``kind=other_assistant`` 的最新有效记忆，不碰聊天原文、日程或对方记忆库；
        TTL 缓存避免每轮 LLM 调用都查一次盘。Azure 无近况时仍返回「知道对方存在」的一行，
        让模型知道边界，但不会凭空编造对方在做什么。
        """
        if not self.cross_assistant_enabled or self.store is None:
            return ""
        now = time.time()
        if now - self._other_note_ts < float(ttl_sec) and self._other_note_text != "":
            return self._other_note_text
        rows = self.store.recent_by_kind("other_assistant", 1)
        latest = str(rows[0].get("text") or "").strip() if rows else ""
        other = ""
        if rows:
            meta = rows[0].get("meta") if isinstance(rows[0].get("meta"), dict) else {}
            other = str(meta.get("other_name") or "").strip()
        # 即使还没有近况记录，也要把「对方是谁」告诉模型：只给身份，不给细节。
        if other == "":
            try:
                from .cross_assistant import other_name as _other_name
                other = _other_name(str(self.assistant_name or "").strip().lower())
            except Exception:                     # noqa: BLE001 —— 近况提示失败开放
                other = "另一位助手"
        if latest == "":
            note = ("【另一位助手 · %s】你知道这台电脑上还有另一位助手 %s；"
                    "你只知道对方存在，看不到对方的聊天、记忆与日程细节，不要编造或替对方发言。"
                    % (other, other))
        else:
            who = other or "另一位助手"
            note = ("【另一位助手 · %s 的近况（只知道这些元数据）】\n%s\n"
                    "（你看不到对方的聊天、记忆与日程细节；不要追问玩家对方说过什么，也不要拿这些近况攀比。）"
                    % (who, latest))
        self._other_note_text = note
        self._other_note_ts = now
        return note

    def _backfill_worker(self, batch_size=16) -> None:
        """后台补齐当前 embedding 模型的向量；只打日志，绝不把异常抛回启动/聊天路径。"""
        if self.store is None:
            return
        try:
            with lanes.track(lanes.LANE_BACKGROUND):
                n = self.store.backfill_vectors(batch_size=batch_size)
            if n:
                print("[Memory] embedding 回填完成：%d 条" % n)
        except Exception as e:                  # noqa: BLE001
            print("[Memory] embedding 回填失败（已忽略，继续关键词检索）：%s" % e)

    def _event_memory_note(self, query: str, mood=None) -> str:
        """v5.1.7：事件记忆注入块——最多 5 条，带相对时间，情绪链作为补充候选。"""
        if self.elements is None:
            return ""
        try:
            primary = self.elements.recall_items(query, mood=mood, limit=5)
            chain = self.elements.emotional_chain(query, mood=mood, limit=3)
        except Exception as e:                  # noqa: BLE001
            print("[Memory] 事件记忆召回失败（已忽略）：%s" % e)
            return ""
        merged, seen = [], set()
        for it in list(primary or []) + list(chain or []):
            if not isinstance(it, dict):
                continue
            eid = int(it.get("id") or 0)
            if eid <= 0 or eid in seen:
                continue
            seen.add(eid)
            merged.append(it)
            if len(merged) >= 5:
                break
        if not merged:
            return ""
        try:
            from .element_memory import relative_time
        except Exception:                       # noqa: BLE001
            relative_time = lambda ts, now=None: "某天"   # noqa: E731
        lines = []
        for it in merged:
            summary = str(it.get("summary") or "").strip()[:80]
            if summary == "":
                continue
            rel = str(it.get("relative") or "") or relative_time(it.get("ts"))
            lines.append("- %s：%s" % (rel, summary))
        if not lines:
            return ""
        return ("【情景记忆 · 按相关 / 新鲜 / 重要挑出的旧事】\n" + "\n".join(lines)
                + "\n（只是参考；不要主动说“我记得 / 根据记忆”，只在自然相关时带一句，最多一条。）")

    def recall_for(self, query: str, k: int | None = None, mood=None) -> str:
        """召回最相关的几条记忆，拼成可注入的文本；关闭 / 无命中 / 任何故障返回 ``""``。

        ``k`` 缺省用 ``memory_top_k``（配置只能收紧）；召回在出话路径上，这里再兜一层
        异常保护——绝不让记忆把这一回合的 ``busy`` 卡住。``mood``（v4.3.0）会转给存储层，
        让「和此刻心情更接近的旧事」稍微靠前。
        """
        if self.store is None:
            return ""
        try:
            kk = self._top_k if k is None else max(0, int(k))
            if kk == 0:
                return ""
            old = inject_text(self.store.recall(query, kk, mood=mood, min_score=self._min_score),
                              self._max_chars)
            note = self._event_memory_note(query, mood)
            if not note:
                return old
            # 事件记忆是主块（最多 5 条）；旧扁平记忆只留一小段更早的概括。
            old_short = inject_text(
                self.store.recall(query, min(kk, 2), mood=mood, min_score=self._min_score),
                min(160, self._max_chars or 160))
            if old_short:
                return note + "\n\n【长期印象 · 更早的概括】\n" + old_short
            return note
        except Exception as e:              # noqa: BLE001
            print("[Memory] 召回失败（已忽略）：%s" % e)
            return ""

    def recall_items_for(self, query: str, k: int | None = None, mood=None) -> list:
        """召回原始条目（供主动回忆选具体旧事）；关闭 / 无命中 / 故障返回 ``[]``。

        ``k`` 缺省用 ``memory_top_k``；主动回忆需要看到 ``id`` / ``text`` / ``score``，
        不能只拿拼好的注入字符串，否则无法去重与判断“这条是否值得提”。
        ``mood`` / ``emo_v`` / ``emo_a`` / ``emo_tag``（v4.3.0）会一起返回，
        让主动回忆能挑「和此刻心情相合」的那一条。
        """
        if self.store is None:
            return []
        try:
            kk = self._top_k if k is None else max(0, int(k))
            if kk == 0:
                return []
            rows = self.store.recall(str(query or ""), kk, mood=mood, min_score=self._min_score)
            return list(rows or [])
        except Exception as e:              # noqa: BLE001
            print("[Memory] 主动回忆召回失败（已忽略）：%s" % e)
            return []

    def remember_game(self, moves: list, result: str, summary: str) -> None:
        """落一条对局归档，并把总结另存为可召回的记忆。

        ``MemoryStore.save_game`` 只写 ``games`` 归档、不写 ``memories``；要让这盘的总结
        下次能被想起来，必须再写一条 ``kind="game"`` 的记忆（同 tag + 同 text 自动去重）。
        ``moves`` 原样交给 ``save_game``（它自己带异常保护），这里不预转换。
        """
        if self.store is None:
            return
        text = " ".join(str(summary or "").split())
        self.store.save_game(moves, str(result or ""), text)
        if text != "":
            self.store.write(text, kind="game", tag="game")

    def remember_fact(self, text: str, tag: str = "", meta: dict | None = None) -> int | None:
        """写一条显式事实 /玩家偏好，返回记忆 id；关闭或写失败返回 ``None``。

        ``tag='schedule'`` 且 meta 带 ``title`` / ``start_ts`` 时（v4.3.0，F）：
        同一天、同一标题的旧日程记忆会被自动标为 superseded（改时间 / 重排），
        新记忆成为唯一有效的那条。不同日期的同名课程不受影响。
        """
        if self.store is None:
            return None
        m = meta if isinstance(meta, dict) else None
        mid = self.store.write(text, kind="fact", tag=str(tag or ""), meta=m)
        if mid is not None and str(tag or "") == "schedule" and m:
            try:
                self.store.supersede_schedule_conflicts(m, keep_id=mid)
            except Exception as e:              # noqa: BLE001
                print("[Memory] 日程记忆对照失败（已忽略）：%s" % e)
        return mid

    def supersede_schedule_item(self, item) -> int:
        """日程被取消时使对应旧记忆失效（v4.3.0，F）；关闭 / 故障返回 0。"""
        if self.store is None:
            return 0
        try:
            return int(self.store.supersede_schedule_item(item) or 0)
        except Exception as e:                  # noqa: BLE001
            print("[Memory] 取消日程记忆失效失败（已忽略）：%s" % e)
            return 0

    def remember_cancellation(self, item) -> int | None:
        """把「某条日程已取消」写成一条不可再被当成有效安排的记忆（tag 独立，便于审计）。"""
        if self.store is None:
            return None
        it = item if isinstance(item, dict) else {}
        title = str(it.get("title", "") or "").strip()
        if title == "":
            return None
        when = str(it.get("when_text", "") or "").strip()
        text = "日程已取消：%s%s" % (when + " " if when else "", title)
        try:
            return self.store.write(
                text, kind="fact", tag="schedule:cancelled",
                meta={"schedule_id": int(it.get("id", 0) or 0), "title": title,
                      "start_ts": float(it.get("start_ts", 0) or 0)})
        except Exception as e:                  # noqa: BLE001
            print("[Memory] 取消记忆写入失败（已忽略）：%s" % e)
            return None

    def remember_knowledge(self, text: str, tag: str, meta: dict | None = None) -> int | None:
        """写一条 ``kind=knowledge`` 的结构化知识记忆（v4.6.0）。"""
        if self.store is None:
            return None
        m = dict(meta) if isinstance(meta, dict) else {}
        try:
            return self.store.write(str(text or ""), kind="knowledge",
                                    tag=str(tag or ""), meta=m)
        except Exception as e:              # noqa: BLE001
            print("[Memory] 知识记忆写入失败（已忽略）：%s" % e)
            return None

    def knowledge_rows(self, limit: int = 20) -> list:
        """最近的结构化知识记忆（含 meta）；关闭 / 失败返回 ``[]``。"""
        if self.store is None:
            return []
        try:
            return list(self.store.recent_by_kind("knowledge", int(limit or 20)) or [])
        except Exception as e:              # noqa: BLE001
            print("[Memory] 知识记忆读取失败（已忽略）：%s" % e)
            return []

    def supersede_knowledge(self, tag: str, keep_id: int = 0) -> int:
        """同一知识话题刷新时让旧条目失效；返回失效条数。"""
        if self.store is None or str(tag or "") == "":
            return 0
        try:
            rows = self.store.recent_by_kind("knowledge", 40)
            ids = [int(r["id"]) for r in rows
                   if str(r.get("tag", "")) == str(tag) and int(r.get("id", 0)) != int(keep_id)]
            if not ids:
                return 0
            return int(self.store.supersede(ids, by_id=int(keep_id or 0),
                                            reason="knowledge_refresh") or 0)
        except Exception as e:              # noqa: BLE001
            print("[Memory] 知识记忆失效失败（已忽略）：%s" % e)
            return 0

    # —— 关联记忆（v4.7.0）：常一起出现的词元素，只是软提示 ——

    def observe_associations(self, text: str) -> int:
        """把一轮聊天里可共现的元素写进关联事务；不足两个 / 关闭 / 失败返回 0。"""
        if self.store is None or not self.available:
            return 0
        try:
            tokens = assoc_mod.tokens_from_text(text)
            if len(tokens) < 2:
                return 0
            return int(self.store.observe_association_turn(tokens) or 0)
        except Exception as e:              # noqa: BLE001
            print("[Memory] 关联事务写入失败（已忽略）：%s" % e)
            return 0

    def association_patterns(self, limit: int = 12) -> list:
        """已保存的关联（只读；关闭 / 失败返回 ``[]``）。"""
        if self.store is None:
            return []
        try:
            return list(self.store.association_patterns(int(limit or 12)) or [])
        except Exception as e:              # noqa: BLE001
            print("[Memory] 关联结果读取失败（已忽略）：%s" % e)
            return []

    def association_note(self, query: str, limit: int = 2) -> str:
        """当前话里提到的元素 → 「常一起提到」的软提示；没有命中返回空串。

        只匹配**当前话里真的出现过的元素**，不会主动把所有关联倒出来；不写
        支持度 / 置信度数字，避免被当成统计报告或刻板印象。
        """
        q = str(query or "")
        if q.strip() == "":
            return ""
        tokens = set(assoc_mod.tokens_from_text(q))
        if not tokens:
            return ""
        rows = [p for p in self.association_patterns(20)
                if isinstance(p, dict) and tokens & set(p.get("items") or [])]
        if not rows:
            return ""
        lines = []
        for row in rows[:max(1, int(limit or 2))]:
            items = [str(x) for x in row.get("items") or [] if str(x).strip()]
            if len(items) < 2:
                continue
            lines.append("常一起提到：" + "、".join(items))
        return "\n".join(lines)

    # —— 桌宠 / 围棋共用的事件记忆（MaiBot 式「episode + 可召回摘要」的轻量实现） ——

    def recent_chats(self, limit: int = 50) -> list:
        """最近聊天流水（启动恢复 / 桌宠聊天面板共用）；关闭或失败返回 ``[]``。"""
        if self.store is None:
            return []
        try:
            return list(self.store.recent_chats(int(limit or 50)) or [])
        except Exception as e:                  # noqa: BLE001
            print("[Memory] 最近聊天读取失败（已忽略）：%s" % e)
            return []

    def remember_chat(self, user_text: str, reply_text: str, mode: str = "", mood=None,
                      affinity=None) -> int | None:
        """记一轮聊天：写原文流水 + 一条可召回的 ``kind=chat`` 记忆。

        原文流水服务「最近聊了什么」的连续性；可召回记忆服务跨重启 / 跨模式的长期回忆。
        任何失败只打日志，绝不影响聊天回包。
        ``affinity``（v6.0.0）：高好感时给情景摘要 / 扁平记忆末尾加一句温暖注脚，
        **不改写原文、不编事实**；低好感不加工。
        """
        if self.store is None:
            return None
        u = " ".join(str(user_text or "").split())
        r = " ".join(str(reply_text or "").split())
        if u == "" and r == "":
            return None
        m = str(mode or "")
        warm = self._warm_note(affinity)
        self.store.append_chat(u, r, mode=m, mood=mood if isinstance(mood, dict) else {})
        try:
            self.store.append_episode_turn(m, u, r, mood=mood if isinstance(mood, dict) else {},
                                           warm=warm)
        except Exception as e:                  # noqa: BLE001
            print("[Memory] episode 归并失败（已忽略）：%s" % e)
        text = "玩家：%s；%s：%s" % (u[:100], self.assistant_name, r[:100])
        meta = {"mode": str(mode or ""), "mood": mood if isinstance(mood, dict) else {}}
        if warm:
            text = text + "；" + warm
            try:
                meta["affinity"] = round(float(affinity), 3)
            except (TypeError, ValueError):
                pass
        mid = self.store.write(text, kind="chat", tag="chat:%s" % str(mode or ""), meta=meta)
        # v5.1.3：元素 / 事件簇（独立库，失败只打日志）。
        if self.elements is not None:
            try:
                self.elements.remember_turn(u, r, mood=mood if isinstance(mood, dict) else {})
            except Exception as e:              # noqa: BLE001
                print("[Elements] 对话写入失败（已忽略）：%s" % e)
        self._refresh_status_card(mood)
        return mid

    @staticmethod
    def _warm_note(affinity) -> str:
        """高好感时给情景摘要的一句温暖注脚（v6.0.0；只加温度，不改事实）。

        ``>=0.85`` 明显一点，``>=0.70`` 很轻；未知 / 低好感返回空串。
        """
        try:
            a = float(affinity)
        except (TypeError, ValueError):
            return ""
        if a >= 0.85:
            return "（她记得那会儿你一直在，心里是暖的。）"
        if a >= 0.70:
            return "（那天你愿意多聊几句，她记下了。）"
        return ""

    def remember_boardgame(self, summary: str, faction: str = "", role: str = "",
                            mood=None, ts=None, affinity=None) -> int:
        """v5.3.0：把一局桌游写成**情景事件**（不可改写 episode），返回 episode id。

        与 ``remember_chat`` 的区别：不写聊天流水、不进聊天历史，只写一条带阵营 /
        角色的对局记录；规则抽不出元素时用 ``force=True`` 兜底，保证事件一定落库。
        ``affinity``（v6.0.0）：高好感时摘要末尾加一句温暖注脚，并把重要度抬 0.03~0.05。
        """
        text = " ".join(str(summary or "").split())
        if text == "":
            return 0
        head = "和玩家、朋友玩了一局《深海科考》"
        if faction:
            head += "，我是%s%s" % (faction, ("·" + role) if role else "")
        body = "%s：%s" % (head, text)
        warm = self._warm_note(affinity)
        if warm:
            body = body + "。" + warm
        m = mood if isinstance(mood, dict) else {}
        if self.store is not None:
            try:
                self.store.write(body, kind="event", tag="boardgame",
                                 meta={"mood": m})
            except Exception as e:              # noqa: BLE001
                print("[Memory] 桌游扁平记忆写入失败（已忽略）：%s" % e)
        # 元素记忆关闭 / 装配失败时，扁平记忆已经写好，不能连它一起跳过。
        if self.elements is None:
            self._refresh_status_card(m)
            return 0
        importance = 0.78
        try:
            a = float(affinity)
            importance = 0.82 if a >= 0.85 else (0.80 if a >= 0.70 else 0.78)
        except (TypeError, ValueError):
            pass
        try:
            eid = int(self.elements.remember_turn(
                body, "这局我记下了。", mood=m, ts=ts, force=True,
                importance=importance, min_importance=importance) or 0)
            self._refresh_status_card(m)
            return eid
        except Exception as e:                  # noqa: BLE001
            print("[Memory] 桌游情景写入失败（已忽略）：%s" % e)
            return 0

    def _refresh_status_card(self, mood=None):
        """v5.1.3：刷新自己的对外标签（情绪 + 一条 episode 摘要）；失败开放。"""
        if not self._status_enabled or self.store is None or self._data_root == "":
            return
        try:
            from . import status_card
            episodes = self.recent_episodes(12)
            # 事件簇里最近的高情绪 / 兴趣事件优先进入对外标签。
            if self.elements is not None:
                highlights = self.elements.recent_highlights(8)
                if highlights:
                    episodes = highlights + list(episodes)
            status_card.refresh(self._data_root, self.assistant_id, self.assistant_name,
                                mood=mood, episodes=episodes)
        except Exception as e:                  # noqa: BLE001 —— 标签失败不影响聊天
            print("[StatusCard] 刷新对外标签失败（已忽略）：%s" % e)

    def peers_status_note(self) -> str:
        """另外两位的公开标签（60 秒缓存）；关闭 / 无卡片返回空串。"""
        if not self._status_enabled or self._data_root == "":
            return ""
        try:
            from . import status_card
            return status_card.peers_note(self.assistant_id, self._data_root)
        except Exception as e:                  # noqa: BLE001
            print("[StatusCard] 读取同行标签失败（已忽略）：%s" % e)
            return ""

    def emotional_memory_chain(self, query, mood=None, limit=3) -> str:
        """情绪记忆链：相关情景 + 情绪矩阵接近的同伴，拼成一段短提示。

        只走情景层，不读聊天原文；最多 3 条，失败返回空串。
        """
        if self.elements is None:
            return ""
        try:
            items = self.elements.emotional_chain(query, mood=mood, limit=limit)
        except Exception as e:                  # noqa: BLE001
            print("[Memory] 情绪记忆链读取失败（已忽略）：%s" % e)
            return ""
        if not items:
            return ""
        try:
            from .cross_assistant import mood_label
        except Exception:                       # noqa: BLE001
            mood_label = lambda m: ""           # noqa: E731
        lines = []
        for it in items[:max(1, int(limit))]:
            summary = str(it.get("summary") or "").strip()
            if summary == "":
                continue
            label = mood_label({"v": it.get("valence", 0.5), "c": 0.5,
                                "a": it.get("arousal", 0.5)}) or "平静"
            lines.append("- %s（%s）：%s" % (
                str(it.get("date") or "某天"), label, summary[:90]))
        if not lines:
            return ""
        return ("【情绪记忆链 · 只作参考，不要逐条念】\n" + "\n".join(lines)
                + "\n（最多自然带一条；与眼前话题无关时，只让它影响语气。）")

    def own_status_card(self) -> dict:
        """自己的公开标签（设置面板 / 调试用）；无卡片返回 ``{}``。"""
        if self._data_root == "":
            return {}
        try:
            from . import status_card
            return status_card.read_card(self._data_root, self.assistant_id)
        except Exception:                       # noqa: BLE001
            return {}

    def recent_episodes(self, limit: int = 3) -> list:
        """最近 episode 摘要（启动 continuity / 调试查看用）；关闭或失败返回 ``[]``。"""
        if self.store is None:
            return []
        try:
            return list(self.store.recent_episodes(int(limit or 3)) or [])
        except Exception as e:                  # noqa: BLE001
            print("[Memory] episode 读取失败（已忽略）：%s" % e)
            return []

    def close_episode(self, source: str = "") -> None:
        """模式切换 / 退出前收束当前 episode，把这段相处写成可召回摘要。"""
        if self.store is None:
            return
        try:
            self.store.close_episode(str(source or ""))
        except Exception as e:                  # noqa: BLE001
            print("[Memory] episode 收束失败（已忽略）：%s" % e)

    def remember_event(self, kind: str, text: str, mode: str = "", mood=None, tag: str = "") -> int | None:
        """记一条桌宠 / 围棋的短事件（摸头、走神、窥屏搭话等）为可召回记忆。"""
        if self.store is None:
            return None
        body = " ".join(str(text or "").split())
        if body == "":
            return None
        tag2 = str(tag or ("%s:%s" % (kind, mode or "")))
        return self.store.write(
            body, kind=str(kind or "event"), tag=tag2,
            meta={"mode": str(mode or ""), "mood": mood if isinstance(mood, dict) else {}})

    def maintain(self, now=None) -> dict:
        """v5.1.7：Dream 维护（遗忘衰减 / dormant / 簇计数）；失败返回空 dict。"""
        if self.elements is None:
            return {}
        try:
            return self.elements.maintain(now)
        except Exception as e:                  # noqa: BLE001
            print("[Memory] Dream 维护失败（已忽略）：%s" % e)
            return {}

    def close(self) -> None:
        """关闭底层库；可重复调用。"""
        if self.elements is not None:
            try:
                self.elements.close()
            except Exception:                   # noqa: BLE001
                pass
            self.elements = None
        if self.store is not None:
            self.store.close()

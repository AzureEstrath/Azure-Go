"""后端配置（对应 ``AzureConfig.gd`` 中与后端相关的字段）。

前后端分离后，config.json 仍只有一份：客户端只读它需要的（渲染 / 语音 TTS / VRM 等），
后端只读引擎与 LLM、提示词自定义部分。这里只保留后端需要的字段，避免两边职责重叠。

KataGo 由独立的云服务提供（见 ``katago_service/``）：这里只存服务地址、鉴权 token 与超时，
不再解析引擎可执行文件 / 模型 / 配置的路径。
"""
# 【跨文件】上游：main.py ｜ 下游：— ｜ 总览：docs/PROJECT_MAP.md



import json
import os

# 情绪波动的「小概率」上限（v3.8.0 / 修复轮 1 / Minor #3）：`drift_max` **不许**开到 1.0——
# 它是 `p_drift` 的天花板，而阶梯是 `P(A)=1-p`、`P(B)=2p/3`、`P(C)=p/3`：`p ≥ 0.6` 时
# `P(A) ≤ P(B)`、`p = 1.0` 时她**恒偏航**，正是 spec §5-C 要防的「变成乱下」。
# 0.2 的余量：`P(A) ≥ 0.8 > P(B) ≤ 0.133`，且比默认 `drift_max=0.08` 宽一倍多，够用不越界。
DRIFT_MAX_LIMIT = 0.2

# —— 多助手（v4.8.0，v5.0.9 加入 Snowink）——
# 后端进程一次只服务一位助手：环境变量 `COMPASSISTANT_ASSISTANT`（兼容 `AZURE_ASSISTANT`）
# 优先，其次 `config.json` 的 `assistant_id`，缺省 azure。数据按助手分库，见 `_apply_assistant`。
ASSISTANT_NAMES = {"azure": "Azure", "bordeaux": "Bordeaux", "snowink": "Snowink"}
ASSISTANT_TAGS = {
    "azure": "温柔 · 含蓄 · 青蓝与宣纸",
    "bordeaux": "成熟 · 克制 · 酒红与暗金",
    "snowink": "温柔 · 平淡 · 素白与雨青",
}


def normalize_assistant(v) -> str:
    """助手 id 归一化：转字符串、去空白、转小写；空值 / 未知值一律退回 ``"azure"``。"""
    s = str(v or "").strip().lower()
    return s if s in ASSISTANT_NAMES else "azure"


def _backend_dir() -> str:
    """backend 目录的绝对路径（本文件位于 ``backend/app/``，取上级目录）。"""
    return os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def _repo_dir() -> str:
    """仓库根目录（``backend`` 的上一级）；共享日程网页在 ``<repo>/site``。"""
    return os.path.dirname(_backend_dir())



def _clamp01(v, fallback):
    """``[0, 1]`` 的安全取值：缺失 / 脏值 → ``fallback``（不抛，不因一个旋钮把启动搞崩）。"""
    try:
        return max(0.0, min(1.0, float(v)))
    except (TypeError, ValueError):
        return float(fallback)


def _int_clamped(v, fallback, lo, hi):
    """整数安全取值（嵌入线程 / 批大小 / 上下文等）：脏值退回 ``fallback``。"""
    try:
        return max(int(lo), min(int(hi), int(v)))
    except (TypeError, ValueError):
        return int(fallback)


class AzureConfig:
    def __init__(self):
        """构造默认配置：所有字段先填代码默认值，读盘与分库在 ``load`` 里完成。

        输出：可直接使用的配置对象（后端各模块按属性读取）。
        **硬约束**：构造期**不碰磁盘**——不读 config.json、不建 data 目录、不打开任何库；
        脏值兜底与夹紧统一在 ``_apply`` / ``_apply_assistant`` 侧处理。
        """
        self.assistant_id = "azure"              # 当前后端服务的助手；由启动环境变量 / 配置决定
        self.assistant_name = "Azure"
        self.assistant_tagline = ASSISTANT_TAGS["azure"]
        self.katago_url = "http://127.0.0.1:8100"   # KataGo 云服务地址（与 katago_service 默认端口一致）
        self.katago_token = ""                      # Bearer token；留空＝不鉴权（本机回环调试）
        self.katago_timeout_ms = 45000              # 单次 /analyze 超时（代码默认，v3.8.0：30000 → 45000，给深搜那一次留余量；随包 game/config.json 仍写 30000）
        self.max_visits = 500
        self.pv_max_visits = 150                    # 预测线 A/B/C 那一次分析的深度**下限**（只增不减，见 agent_graph._deep_visits）
        self.joseki_teach = True
        self.joseki_rate = 0.5                      # 定式提示频率（0~1）：与开关同一格；门控唯一路径 p=clamp(rate+adj,0,1)
        # —— 情绪波动（v3.8.0）：开启后她小概率走偏优解（默认关，关闭时行为与现状逐项一致）——
        self.emotion_drift = False
        self.drift_base = 0.03                      # 基础偏航概率（平静时的 p_drift）
        self.drift_max = 0.08                       # p_drift 上限
        self.pv_max_drop = 0.05                     # 偏航线与最优线的胜率差上限（超了整条不用）
        # 情绪棋风（v3.13.0）：心情好时在「差不多」的两手里选更锐的一手；默认关，随包配置打开。
        self.emotion_style = False
        # —— 聊天事件摘要（v3.8.0）：默认规则式（零 LLM）；开启后只在局末 / 空闲补做 LLM 分段 ——
        self.chat_digest_llm = False
        # ——玩家棋风画像 + 时间感知（v3.9.0，设计 §6.4）：两个开关**默认都关**（关掉＝现状）——
        #    关着时提示词里的画像块 / 时间块都不注入（与没有这两个功能逐字符同构）；
        #    读入口径与 `emotion_drift` / `chat_digest_llm` 同形：只认 JSON 的 true / false。
        self.profile_enabled = False
        self.time_aware_enabled = False
        # 人格化（关系阶段 / 情绪余温 / 小目标 / 夜間语气）：默认开；关掉＝提示词逐字符不变。
        # 与 `profile_enabled` 解耦：画像记棋风，人格化记「你们一起下过多少盘、她心里还留着什么」。
        self.persona_enabled = True
        # 审美（v4.6.1）：Azure 的基础眼光 + 从聊天里慢慢发展的偏好；默认开。
        # 与 persona_enabled 一起生效；任一关闭 ⇒ 聊天提示词不加审美段、不学新偏好。
        self.aesthetic_enabled = True
        # 关系阶段与称呼变化：**默认关**（称呼保持 prompt_user_name，默认玩家不变）。
        # 开启后才按局数推进称呼；`persona_address_name` 为空 ⇒ 即便开启也仍用原名。
        self.persona_relationship_enabled = False
        self.persona_address_name = ""
        # 画像库路径：留空＝<backend>/data/profile.db（由 profile_store.DEFAULT_DB_PATH 决定，
        # 已 gitignore、属运行产物）。与 memory_db_path 同一形状：只存路径、不在这里碰盘。
        self.profile_db_path = ""
        # 棋谱库路径（v3.11.5）：留空＝<backend>/data/games.db；与 profile / memory 一样只存路径。
        self.game_db_path = ""
        # 生命时间线（拟人化 P0）：留空＝<backend>/data/life.db；与其它库一样只存路径、不在这里碰盘。
        # 这条时间线始终装配（不受 memory_enabled 影响）——它是跨重启的“时间事实”，不是可选记忆。
        self.life_db_path = ""
        # 定式族计数库（v4.8.0 起可随助手隔离；留空＝<backend>/data/joseki_progress.db）
        self.joseki_db_path = ""
        # —— 另一位助手的近况（v4.8.0）——
        # 只读对方的 persona / 棋谱索引 / 生命事件元数据，写进自己的长期记忆；默认开。
        # 间隔 / 情绪阈值 / 重复写入冷却都在 cross_assistant 模块内再夹一次。
        self.cross_assistant_enabled = True
        self.cross_assistant_interval_min = 20      # 活动变化后的最短写入间隔（分钟）
        self.cross_assistant_mood_interval_min = 45 # 只有情绪变化时的最短写入间隔
        self.cross_assistant_mood_delta = 0.12      # 情绪三维的最大变化阈值（低于它不重写）
        # 资料箱：桌宠右键「资料与日程」扫描的文件夹；留空＝<repo>/assistant_files/inbox。
        self.assistant_inbox = ""
        # 自动排班 / 到点提醒 / 留档（v4.1.0）：自动排班只管待定与之前自动排过的任务。
        self.auto_plan_enabled = True
        self.auto_plan_days = 7
        # 聊天里由 Azure 自己判断是否排入日程（v4.2.0）；关闭时聊天与旧版逐字一致。
        self.schedule_chat_enabled = True
        # v5.0.2：共享日程网页同步目录（每次扫描 / 排班 / 反馈后写 schedule.json + messages.json）
        # v5.1.0：网页已并入仓库 site/；仍可用 config.json 的 schedule_site_dir 覆盖。
        self.schedule_site_dir = os.path.join(_repo_dir(), "site")
        self.schedule_reminder_enabled = True
        self.schedule_archive_days = 7
        self.schedule_retention_days = 30
        # —— 考试复习规划（v4.7.0）：Azure 自己排的复习条目（owner="azure"），可整组取消 ——
        # 范围不明确时先按整体排，调用方只问一次；用户不答就算了，不反复追问。
        self.exam_plan_enabled = True
        self.exam_plan_weeks = 3           # 规划窗口（周）；实际不晚于考试前一天
        self.exam_plan_max_sessions = 6    # 每场考试最多几次复习
        self.exam_plan_duration_min = 50   # 单次复习时长（分钟）
        # —— 知识查证（v4.6.0）：遇到不懂的知识，用网页版 DeepSeek 查一次并写成结构化记忆 ——
        # 默认 provider 走网页版；没有 token / cookie 时服务不可用，不会产生任何网络请求。
        # token / cookie 建议用环境变量 DEEPSEEK_WEB_TOKEN / DEEPSEEK_WEB_COOKIE，避免写进仓库。
        self.knowledge_enabled = True
        self.knowledge_provider = "deepseek_web"     # deepseek_web / llm / off
        self.knowledge_llm_fallback = False          # 网页版失败时是否允许本地 LLM 兜底（会占生成槽）
        self.deepseek_web_url = "https://chat.deepseek.com/api/v0/chat/completion"
        self.deepseek_web_create_url = "https://chat.deepseek.com/api/v0/chat_session/create"
        self.deepseek_web_token = ""
        self.deepseek_web_cookie = ""
        self.deepseek_web_session_id = ""
        self.deepseek_web_timeout_sec = 30.0
        self.knowledge_lookup_cooldown_sec = 600
        self.knowledge_max_chars = 420
        self.knowledge_confidence_min = 0.55
        # v4.1.1 动态排程：每日集中缓冲 / 已承诺窗口 / 机会约束 / EWMA 学习速度。
        self.schedule_buffer_min = 45       # 每天工作窗口末尾预留的弹性时间（分钟）
        self.schedule_lock_hours = 12       # 自动安排在未来多少小时内不再移动
        self.schedule_risk_z = 0.84         # 机会约束：mean + z·σ（0.84 ≈ 80% 完成概率）
        self.schedule_ewma_alpha = 0.35     # 真实耗时 EWMA 的更新速度
        # v4.1.2 日程分级 / 真实手感：课程与约定不移动，任务按 :00/:30 对齐并留切换时间。
        self.schedule_transition_min = 10   # 课程 / 约定前后的通勤与切换留白（分钟）
        self.schedule_align_min = 30        # 普通任务开始时间的对齐粒度（分钟）
        # —— 自适应难度（v3.11.5）：默认关；基线 1 入门 … 5 严苛，局内最多在基线 ±spread 档内调整 ——
        self.adaptive_difficulty = False
        self.adaptive_difficulty_base = 3
        self.adaptive_difficulty_spread = 1
        self.llm_base_url = "https://api.deepseek.com/v1"   # 云端 OpenAI 兼容地址（与 game/config.json 模板一致）
        self.llm_model = "deepseek-chat"
        self.llm_api_key = ""
        self.llm_think_mode = 1          # 默认中等（0 快速 / 1 中等 / 2 强思考）：棋评保持语言质量
        # 单次 LLM 请求的硬超时（v4.2.8）：本地模型偶发卡住时，不让请求占着生成槽位几十秒。
        self.llm_timeout_sec = 45.0
        # 说话详略（v3.11.1）：0=精简（1 句 / 20 字，默认——与旧「短回复」开关的默认 true 一致）
        # 1=适中（不加额外约束）2=详细（2~3 句 / 80 字内）。
        # 与旧字段 `tts_limit_len`（布尔）同一件事的扩档：文件里两个键都在时以 `reply_style` 为准，
        # 只有旧键时按旧语义迁移（true → 0 精简 / false → 1 适中）。
        self.reply_style = 0
        # —— 请求体扩展字段（透传给 OpenAI 兼容服务，如 top_k / reasoning_effort）——
        self.llm_extra_body = {}            # 始终并入
        self.llm_think_extra_body = {}      # 仅思考档位开启（think_mode > 0）时并入
        # —— 发言侧工具（她自己查盘/复算/查定式；只影响怎么说，不影响下哪里）——
        self.tools_enabled = False          # 默认关闭：行为与没有工具时完全一致
        self.max_tool_calls = 2             # 一次发言的工具次数上限（agent 侧还有硬上限）
        # —— 流式输出（默认关闭）：开启后 speak 阶段逐块推 `token` 事件，最终仍以完整 message 收口 ——
        self.stream_tokens = False
        # —— 长期记忆（跨局记得玩家；默认关闭，关闭时不建库、不调 embedding）——
        self.memory_enabled = False
        self.memory_db_path = ""            # 留空＝<backend>/data/memory.db（由 memory_service 决定）
        # —— embedding（v4.3.1）：本地 GGUF 为本机默认路线，HTTP 兼容服务为可选项 ——
        # embed_mode: auto / local / http / off。auto=本地模型存在就本地，否则完整 HTTP 配置就 HTTP。
        self.embed_mode = "auto"
        self.embed_base_url = ""            # HTTP OpenAI 兼容 embedding 地址
        self.embed_model = ""               # HTTP 模型名 / 本地模型的向量指纹（留空=按文件名）
        self.embed_api_key = ""             # 本机 HTTP 服务可空（占位 key 由客户端补）
        self.embed_local_model = ""         # 本地 GGUF 路径（如 D:\CompassistantGo\models\qwen3-Embedding.gguf）
        self.embed_local_gpu_layers = 0     # 0=CPU（不与主 LLM 抢显存）；-1=全部层上 GPU
        self.embed_local_threads = 8
        self.embed_local_ctx = 512
        self.embed_batch_size = 16          # 回填 / 批量 embedding 的单批条数
        self.embed_backfill = True          # 启动后后台补齐缺失向量（旧库切模型时自动重建）
        self.embed_cache_size = 512         # 单进程 embedding 文本缓存条数（0=关闭）
        self.embed_query_prefix = ""        # 可选：Qwen3-Embedding 之类模型的查询指令前缀
        self.memory_top_k = 3               # 每次召回条数上限
        self.memory_max_inject_chars = 240  # 注入提示词的总字数上限（单条另截到 120 字）
        self.memory_min_score = 0.45        # 向量召回的最低余弦（低于它的“语义无关”旧事不注入）
        self.embed_timeout = 10.0           # 单次 embedding 超时（秒）；HTTP 模式用它装配客户端
        # —— 云端语音合成（后端合成 + 缓存；Task 2 起）：默认关闭、默认系统语音兜底 ——
        self.tts_enabled = False            # 关闭时零开销：不发请求、不发 speech 事件，文字照常
        self.tts_mode = "system"            # "openai"＝云端合成；"system"＝让前端用系统语音念
        self.tts_base_url = ""              # 云端 OpenAI 兼容地址；留空＝不试云端
        self.tts_model = "tts-1"
        self.tts_api_key = ""               # 留空＝不带 Authorization（本机回环调试）
        self.tts_voice = ""
        self.tts_speed = 1.0
        self.tts_volume = 1.0
        self.tts_timeout_sec = 30           # 云端单次合成超时；超时整条降级
        self.tts_long_chunk = False         # 打开后单块字数上限放宽（templates 里该键已在）
        # 桌宠聊天语音（v4.2.5）：默认只用预制音，不调 CosyVoice 合成整句；
        # 服务照常由启动流程拉起（这里只决定聊天这条链路是否合成）。
        self.pet_chat_tts_prebuilt = True
        # 桌宠聊天思考档（v4.2.9）：0 无 / 1 低（默认）/ 2 中 / 3 强；只影响聊天，不影响棋评。
        self.pet_chat_think_level = 1
        # —— 本地语音：tts_mode=local 时只走它（失败回落系统语音）；tts_mode=openai 时非空则先试它，
        #    失败再试云端 tts_base_url，最后系统语音（旧配置兼容）——
        self.tts_local_base_url = ""        # 本地 OpenAI 兼容地址（如 http://127.0.0.1:9880/v1）
        self.tts_local_model = ""           # 留空沿用 tts_model
        self.tts_local_api_key = ""         # 留空沿用 tts_api_key
        self.tts_local_voice = ""           # 留空沿用 tts_voice
        self.tts_local_timeout_sec = 120    # 本地模型冷启动较慢；0 / 脏值 → 沿用 tts_timeout_sec
        # —— 阿里云 Voice Studio 实时语音合成（tts_mode="aliyun"；WebSocket 流式）——
        # 与上面的 openai 三件套互不影响：切换模式只改 tts_mode，两套配置各留各的。
        self.tts_aliyun_ws_url = ""         # 留空＝官方固定地址（见 tts_aliyun.WS_URL）
        self.tts_aliyun_api_key = ""        # Voice Studio 签发的 Key（sk-…）；百炼原生 Key 会被 401
        self.tts_aliyun_voice = ""          # 平台音色 ID（UUID）；留空则退回 tts_voice
        self.tts_aliyun_format = "pcm"      # mp3 / pcm / wav / opus（pcm 自己补 WAV 头，最稳）
        self.tts_aliyun_sample_rate = 24000   # CosyVoice3 系引擎的 mp3 只认 24000（22050 会被 400 拒）
        self.tts_aliyun_volume = 50         # 0~100，合成侧音量（播放音量是客户端的 tts_volume）
        self.tts_aliyun_tn = True           # 文本归一化：把「12345」读成口语，默认开
        # —— 窥屏 / 资料扫描的视觉能力（v6.0.5：API 版把本地 VLM/OCR 全部换成云端 API）——
        # 本机版：vlm_base_url 留空、vlm_auto_start=True → 由 peek/start_vlm_server.py 拉起 llama-server；
        # API 版：vlm_base_url 填云端 OpenAI 兼容地址、vlm_auto_start=False、vlm_api_key/vlm_api_model 填好；
        # OCR 走本地 RapidOCR/PaddleOCR（API 版默认也保留本地：硬件压力小）；可选 ocr_mode=api 交给云端 VLM 读屏。
        self.vlm_enabled = True
        self.vlm_base_url = ""
        self.vlm_auto_start = True
        self.vlm_port = 8090
        self.vlm_exe = ""
        self.vlm_model = ""                 # 本机 llama-server 的 GGUF 路径（local 模式）
        self.vlm_mmproj = ""
        self.vlm_api_key = ""               # 云端 VLM 的 API Key（支持环境变量 AZURE_VLM_API_KEY）
        self.vlm_api_model = ""             # 云端 VLM 模型 id（local 模式留空，payload 用 "vlm"）
        self.vlm_local_fallback = True      # 云端 VLM 失败时是否允许回退本地 CPU llama_cpp（API 版关掉）
        self.ocr_mode = "local"             # local / api / off（API 版默认保留本地 OCR：硬件压力小）
        self.vlm_timeout_sec = 120.0
        # —— 提示词自定义（留空则用内置 Azure 人设）——
        self.prompt_system = ""
        self.prompt_user_name = "玩家"
        self.prompt_phase_notes = {}

        self._path = ""
        self._raw = {}

    @classmethod
    def load(cls, path=None):
        """读 config.json 并返回装配好的配置对象。

        输入：可选路径；缺省依次看环境变量 ``AZURE_CONFIG`` → ``<当前工作目录>/config.json``
        → ``<backend>/config.json``，取第一个存在的文件。
        输出：:class:`AzureConfig` 实例；文件缺失 / 解析失败 / 顶层不是对象时保留全部代码默认值。
        跨文件：``main.py`` 启动时调用；``_apply`` 逐项读字段，``_apply_assistant`` 定助手与分库路径。
        硬约束：读盘失败只降级、不抛异常；无论有没有配置文件，最后都会跑一次 ``_apply_assistant``。
        """
        c = cls()
        if path is None:
            env = os.environ.get("AZURE_CONFIG", "")
            if env and os.path.isfile(env):
                path = env
            else:
                for cand in (os.path.join(os.getcwd(), "config.json"),
                             os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "config.json")):
                    if os.path.isfile(cand):
                        path = cand
                        break
        if path and os.path.isfile(path):
            try:
                with open(path, "r", encoding="utf-8") as f:
                    d = json.load(f)
            except Exception:
                d = {}
            if isinstance(d, dict):
                c._path = path
                c._raw = d
                c._apply(d)
        c._apply_assistant(c._raw)
        return c

    def _apply_assistant(self, d=None):
        """按助手应用默认值、配置覆盖与分库路径（只改路径字段，不碰磁盘）。"""
        d = d if isinstance(d, dict) else {}
        env = os.environ.get("COMPASSISTANT_ASSISTANT", "") or os.environ.get("AZURE_ASSISTANT", "")
        raw = env or d.get("assistant_id", self.assistant_id)
        self.assistant_id = normalize_assistant(raw)
        self.assistant_name = ASSISTANT_NAMES[self.assistant_id]
        self.assistant_tagline = ASSISTANT_TAGS[self.assistant_id]
        one = {}
        all_asst = d.get("assistants")
        if isinstance(all_asst, dict):
            maybe = all_asst.get(self.assistant_id)
            if isinstance(maybe, dict):
                one = maybe
        if self.assistant_id == "azure":
            prompt = one.get("prompt_system", d.get("prompt_system", self.prompt_system))
        else:
            # 全局 prompt_system 是用户给 Azure 的定制；不能套到 Bordeaux 身上。
            prompt = one.get("prompt_system", "")
        self.prompt_system = str(prompt or "")
        if one.get("tts_voice") is not None:
            self.tts_voice = str(one.get("tts_voice"))
        if one.get("tts_local_voice") is not None:
            self.tts_local_voice = str(one.get("tts_local_voice"))
        if one.get("tts_pitch") is not None:
            try:
                self.tts_pitch = float(one.get("tts_pitch"))
            except (TypeError, ValueError):
                pass
        elif self.assistant_id == "bordeaux":
            # 全局 tts_local_voice 是 Azure 的音色（通常是 azure 克隆）；Bordeaux 默认换一个，
            # 避免两位助手用同一条声线。要改就在 assistants.bordeaux.tts_local_voice 覆盖。
            self.tts_local_voice = "中文女"
            self.tts_pitch = 0.98
        elif self.assistant_id == "snowink":
            # Snowink 用轻量女声里更平的一条；音高略低，避免听起来像 Bordeaux。
            self.tts_local_voice = "nvsheng"
            self.tts_pitch = 0.99
        # 思维与说话长度也按助手给默认（v5.0.9）：Snowink 温柔平淡、围棋是副业，
        # 默认「适中」长度；Azure / Bordeaux 保持全局配置（旧行为不变）。
        if one.get("think_mode") is not None:
            try:
                self.llm_think_mode = max(0, min(2, int(float(one.get("think_mode")))))
            except (TypeError, ValueError):
                pass
        elif self.assistant_id == "snowink":
            self.llm_think_mode = 1
        if one.get("reply_style") is not None:
            try:
                self.reply_style = max(0, min(2, int(float(one.get("reply_style")))))
            except (TypeError, ValueError):
                pass
        elif self.assistant_id == "snowink":
            self.reply_style = 1
        # 身份隔离：azure 继续用旧的 backend/data/*.db；其余助手用 backend/data/<id>/*.db。
        if self.assistant_id != "azure":
            base = os.path.join(_backend_dir(), "data", self.assistant_id)
            if not str(self.memory_db_path or "").strip():
                self.memory_db_path = os.path.join(base, "memory.db")
            if not str(self.life_db_path or "").strip():
                self.life_db_path = os.path.join(base, "life.db")
            if not str(self.profile_db_path or "").strip():
                self.profile_db_path = os.path.join(base, "profile.db")
            if not str(self.game_db_path or "").strip():
                self.game_db_path = os.path.join(base, "games.db")
            if not str(self.joseki_db_path or "").strip():
                self.joseki_db_path = os.path.join(base, "joseki_progress.db")


    def _apply(self, d):
        """把配置字典逐项写进本对象（``load`` 内部调用，也可单独用于热更新）。

        输入：已解析的 JSON 字典（调用方保证是 dict）。输出：就地修改属性，无返回值。
        跨文件：字段名与 ``game/config.json`` 模板、前端 ``AzureConfig.gd`` 保持同名。
        硬约束：脏值一律退回 ``__init__`` 的默认值或夹到安全区间、不抛；
        布尔开关**只认 JSON 的 true / false**——字符串 ``"false"`` 按脏值处理（保留默认）。
        """
        self.katago_url = (str(os.environ.get("AZURE_KATAGO_URL", "") or "").strip()
                           or str(d.get("katago_url", self.katago_url)))
        self.katago_token = (str(os.environ.get("AZURE_KATAGO_TOKEN", "") or "").strip()
                             or str(d.get("katago_token", self.katago_token)))
        self.katago_timeout_ms = int(d.get("katago_timeout_ms", self.katago_timeout_ms))
        self.max_visits = int(d.get("max_visits", self.max_visits))
        # 预测线 A/B/C 那一次分析的深度**下限**（修复轮 1 起**只增不减**）：调用点取
        # ``max(pv_max_visits, 引擎的 max_visits)``——随包模板 max_visits=100 时 150 是加深；
        # 代码默认 max_visits=500 时那一次照旧 500（绝不被砍浅：那同一次分析的产物还是
        # 「玩家这手亏没亏」的判据源）。脏值保留 ``__init__`` 的默认（不因一个旋钮把启动搞崩）。
        try:
            self.pv_max_visits = max(1, int(d.get("pv_max_visits", self.pv_max_visits)))
        except (TypeError, ValueError):
            pass
        self.joseki_teach = bool(d.get("joseki_teach", self.joseki_teach))
        try:
            self.joseki_rate = max(0.0, min(1.0, float(d.get("joseki_rate", self.joseki_rate))))
        except (TypeError, ValueError):     # 脏值退回默认：不因一个旋钮把启动搞崩
            self.joseki_rate = 0.5
        # 情绪波动（v3.8.0）：开关**只认 JSON 的 true / false**——字符串 `"false"` / 数字 / null
        # 一律当脏值 → 默认关（修复轮 1 / Minor #7：`bool("false")` 是 True，会把脏值读成「开」）。
        v = d.get("emotion_drift")
        self.emotion_drift = v if isinstance(v, bool) else self.emotion_drift
        # 三个数值：脏值退回默认；`drift_max` 再夹到「小概率」上限 `DRIFT_MAX_LIMIT`（不是 1.0），
        # `drift_base` 夹到 `[0, drift_max]`（修复轮 1 / Minor #3）。
        self.drift_max = min(_clamp01(d.get("drift_max"), 0.08), DRIFT_MAX_LIMIT)
        self.drift_base = min(_clamp01(d.get("drift_base"), 0.03), self.drift_max)
        self.pv_max_drop = _clamp01(d.get("pv_max_drop"), 0.05)
        v = d.get("emotion_style")
        self.emotion_style = v if isinstance(v, bool) else self.emotion_style
        # 聊天事件摘要（v3.8.0）：开关**只认 JSON 的 true / false**（与 `emotion_drift` 同一口径，
        # 字符串 `"false"` 是脏值 → 保留默认关）。
        v = d.get("chat_digest_llm")
        self.chat_digest_llm = v if isinstance(v, bool) else self.chat_digest_llm
        # 画像 / 时间感知开关（v3.9.0）：同样**只认 JSON 的 true / false**（字符串 `"false"` /
        # 数字 / null 是脏值 → 保留默认关）。
        v = d.get("profile_enabled")
        self.profile_enabled = v if isinstance(v, bool) else self.profile_enabled
        v = d.get("time_aware_enabled")
        self.time_aware_enabled = v if isinstance(v, bool) else self.time_aware_enabled
        v = d.get("persona_enabled")
        self.persona_enabled = v if isinstance(v, bool) else self.persona_enabled
        v = d.get("aesthetic_enabled")
        self.aesthetic_enabled = v if isinstance(v, bool) else self.aesthetic_enabled
        # 另一位助手近况（v4.8.0）：开关只认 JSON true/false；三个阈值夹到安全区间。
        v = d.get("cross_assistant_enabled")
        self.cross_assistant_enabled = v if isinstance(v, bool) else self.cross_assistant_enabled
        try:
            self.cross_assistant_interval_min = max(5, min(720, int(
                d.get("cross_assistant_interval_min", self.cross_assistant_interval_min))))
        except (TypeError, ValueError):
            pass
        try:
            self.cross_assistant_mood_interval_min = max(15, min(1440, int(
                d.get("cross_assistant_mood_interval_min", self.cross_assistant_mood_interval_min))))
        except (TypeError, ValueError):
            pass
        try:
            self.cross_assistant_mood_delta = max(0.05, min(0.50, float(
                d.get("cross_assistant_mood_delta", self.cross_assistant_mood_delta))))
        except (TypeError, ValueError):
            pass
        v = d.get("persona_relationship_enabled")
        self.persona_relationship_enabled = v if isinstance(v, bool) else self.persona_relationship_enabled
        v = d.get("persona_address_name")
        if isinstance(v, str):                  # null / 数字 / 对象都是脏值：保留默认空串
            self.persona_address_name = v.strip()[:16]
        self.profile_db_path = str(d.get("profile_db_path", self.profile_db_path))
        self.game_db_path = str(d.get("game_db_path", self.game_db_path))
        self.life_db_path = str(d.get("life_db_path", self.life_db_path))
        self.assistant_inbox = str(d.get("assistant_inbox", self.assistant_inbox))
        v = d.get("schedule_site_dir")
        if isinstance(v, str) and v.strip() != "":
            self.schedule_site_dir = v.strip()
        v = d.get("auto_plan_enabled")
        self.auto_plan_enabled = v if isinstance(v, bool) else self.auto_plan_enabled
        try:
            self.auto_plan_days = max(1, min(30, int(d.get("auto_plan_days", self.auto_plan_days))))
        except (TypeError, ValueError):
            pass
        v = d.get("schedule_chat_enabled")
        self.schedule_chat_enabled = v if isinstance(v, bool) else self.schedule_chat_enabled
        v = d.get("schedule_reminder_enabled")
        self.schedule_reminder_enabled = v if isinstance(v, bool) else self.schedule_reminder_enabled
        v = d.get("exam_plan_enabled")
        self.exam_plan_enabled = v if isinstance(v, bool) else self.exam_plan_enabled
        try:
            self.exam_plan_weeks = max(1, min(8, int(d.get(
                "exam_plan_weeks", self.exam_plan_weeks))))
            self.exam_plan_max_sessions = max(2, min(12, int(d.get(
                "exam_plan_max_sessions", self.exam_plan_max_sessions))))
            self.exam_plan_duration_min = max(30, min(120, int(d.get(
                "exam_plan_duration_min", self.exam_plan_duration_min))))
        except (TypeError, ValueError):
            pass
        try:
            self.schedule_archive_days = max(1, min(365, int(
                d.get("schedule_archive_days", self.schedule_archive_days))))
            self.schedule_retention_days = max(1, min(3650, int(
                d.get("schedule_retention_days", self.schedule_retention_days))))
            self.schedule_buffer_min = max(0, min(240, int(
                d.get("schedule_buffer_min", self.schedule_buffer_min))))
            self.schedule_lock_hours = max(0, min(72, int(
                d.get("schedule_lock_hours", self.schedule_lock_hours))))
            self.schedule_risk_z = max(0.0, min(2.0, float(
                d.get("schedule_risk_z", self.schedule_risk_z))))
            self.schedule_ewma_alpha = max(0.05, min(0.95, float(
                d.get("schedule_ewma_alpha", self.schedule_ewma_alpha))))
            self.schedule_transition_min = max(0, min(60, int(
                d.get("schedule_transition_min", self.schedule_transition_min))))
            self.schedule_align_min = max(1, min(60, int(
                d.get("schedule_align_min", self.schedule_align_min))))
        except (TypeError, ValueError):
            pass
        v = d.get("knowledge_enabled")
        self.knowledge_enabled = v if isinstance(v, bool) else self.knowledge_enabled
        prov = str(d.get("knowledge_provider", self.knowledge_provider) or "").strip().lower()
        self.knowledge_provider = prov if prov in ("deepseek_web", "llm", "off") else "deepseek_web"
        v = d.get("knowledge_llm_fallback")
        self.knowledge_llm_fallback = v if isinstance(v, bool) else self.knowledge_llm_fallback
        self.deepseek_web_url = str(d.get("deepseek_web_url", self.deepseek_web_url))
        self.deepseek_web_create_url = str(d.get(
            "deepseek_web_create_url", self.deepseek_web_create_url))
        # token / cookie 优先读环境变量（配置文件里留空时也不会把环境变量顶掉）。
        self.deepseek_web_token = str(
            os.environ.get("DEEPSEEK_WEB_TOKEN", "")
            or d.get("deepseek_web_token", self.deepseek_web_token) or "")
        self.deepseek_web_cookie = str(
            os.environ.get("DEEPSEEK_WEB_COOKIE", "")
            or d.get("deepseek_web_cookie", self.deepseek_web_cookie) or "")
        self.deepseek_web_session_id = str(d.get(
            "deepseek_web_session_id", self.deepseek_web_session_id))
        try:
            self.deepseek_web_timeout_sec = max(5.0, min(120.0, float(d.get(
                "deepseek_web_timeout_sec", self.deepseek_web_timeout_sec))))
            self.knowledge_lookup_cooldown_sec = max(60, min(86400, int(d.get(
                "knowledge_lookup_cooldown_sec", self.knowledge_lookup_cooldown_sec))))
            self.knowledge_max_chars = max(120, min(1200, int(d.get(
                "knowledge_max_chars", self.knowledge_max_chars))))
            self.knowledge_confidence_min = max(0.0, min(1.0, float(d.get(
                "knowledge_confidence_min", self.knowledge_confidence_min))))
        except (TypeError, ValueError):
            pass
        v = d.get("adaptive_difficulty")        # 只认 JSON true / false（与 profile_enabled 同口径）
        self.adaptive_difficulty = v if isinstance(v, bool) else self.adaptive_difficulty
        try:
            self.adaptive_difficulty_base = max(1, min(5, int(d.get("adaptive_difficulty_base", 3))))
        except (TypeError, ValueError):
            self.adaptive_difficulty_base = 3
        try:
            self.adaptive_difficulty_spread = max(0, min(2, int(d.get("adaptive_difficulty_spread", 1))))
        except (TypeError, ValueError):
            self.adaptive_difficulty_spread = 1
        # 环境变量优先（部署 API 版时不把 Key 写进 config.json；变量不存在时照常读文件）。
        def _env(name, key, fallback=""):
            return str(os.environ.get(name, "") or "").strip() or str(d.get(key, fallback))

        self.llm_base_url = _env("AZURE_LLM_BASE_URL", "llm_base_url", self.llm_base_url)
        self.llm_model = _env("AZURE_LLM_MODEL", "llm_model", self.llm_model)
        self.llm_api_key = _env("AZURE_LLM_API_KEY", "llm_api_key", self.llm_api_key)
        if "llm_think_mode" in d:
            self.llm_think_mode = max(0, min(2, int(d.get("llm_think_mode", self.llm_think_mode))))
        else:
            self.llm_think_mode = 2 if bool(d.get("llm_think_strong", False)) else 0   # 旧键（bool）迁移
        try:
            self.llm_timeout_sec = max(5.0, min(300.0, float(d.get(
                "llm_timeout_sec", self.llm_timeout_sec))))
        except (TypeError, ValueError):
            self.llm_timeout_sec = 45.0
        # 说话详略：`reply_style` 优先（脏值退回默认 0 = 精简）；只有旧键 `tts_limit_len` 时按旧语义迁移。
        if "reply_style" in d:
            try:
                self.reply_style = max(0, min(2, int(float(d.get("reply_style")))))
            except (TypeError, ValueError):     # 脏值退回默认：不因一个旋钮把后端启动搞崩
                self.reply_style = 0
        elif "tts_limit_len" in d:
            self.reply_style = 0 if bool(d.get("tts_limit_len")) else 1
        else:
            self.reply_style = 0                # 两个键都没有：与客户端旧默认（短回复开）一致
        eb = d.get("llm_extra_body")
        if isinstance(eb, dict):
            self.llm_extra_body = dict(eb)
        tb = d.get("llm_think_extra_body")
        if isinstance(tb, dict):
            self.llm_think_extra_body = dict(tb)
        self.tools_enabled = bool(d.get("tools_enabled", self.tools_enabled))
        self.max_tool_calls = max(0, int(d.get("max_tool_calls", self.max_tool_calls)))
        self.stream_tokens = bool(d.get("stream_tokens", self.stream_tokens))
        self.memory_enabled = bool(d.get("memory_enabled", self.memory_enabled))
        self.memory_db_path = str(d.get("memory_db_path", self.memory_db_path))
        mode = str(d.get("embed_mode", self.embed_mode) or "auto").strip().lower()
        self.embed_mode = mode if mode in ("auto", "local", "http", "off") else "auto"
        self.embed_base_url = _env("AZURE_EMBED_BASE_URL", "embed_base_url", self.embed_base_url)
        self.embed_model = _env("AZURE_EMBED_MODEL", "embed_model", self.embed_model)
        self.embed_api_key = _env("AZURE_EMBED_API_KEY", "embed_api_key", self.embed_api_key)
        self.embed_local_model = str(d.get("embed_local_model", self.embed_local_model))
        self.embed_query_prefix = str(d.get("embed_query_prefix", self.embed_query_prefix))
        self.embed_local_gpu_layers = _int_clamped(
            d.get("embed_local_gpu_layers", self.embed_local_gpu_layers), self.embed_local_gpu_layers, -1, 999)
        self.embed_local_threads = _int_clamped(
            d.get("embed_local_threads", self.embed_local_threads), self.embed_local_threads, 1, 64)
        self.embed_local_ctx = _int_clamped(
            d.get("embed_local_ctx", self.embed_local_ctx), self.embed_local_ctx, 64, 4096)
        self.embed_batch_size = _int_clamped(
            d.get("embed_batch_size", self.embed_batch_size), self.embed_batch_size, 1, 256)
        self.embed_cache_size = _int_clamped(
            d.get("embed_cache_size", self.embed_cache_size), self.embed_cache_size, 0, 4096)
        v = d.get("embed_backfill")
        self.embed_backfill = v if isinstance(v, bool) else self.embed_backfill
        self.memory_top_k = max(0, int(d.get("memory_top_k", self.memory_top_k)))
        self.memory_max_inject_chars = max(0, int(d.get("memory_max_inject_chars", self.memory_max_inject_chars)))
        self.memory_min_score = _clamp01(d.get("memory_min_score", self.memory_min_score),
                                         self.memory_min_score)
        try:
            self.embed_timeout = max(0.0, float(d.get("embed_timeout", self.embed_timeout)))
        except (TypeError, ValueError):     # 脏值退回默认：不因一个旋钮把启动搞崩
            self.embed_timeout = 10.0
        self.tts_enabled = bool(d.get("tts_enabled", self.tts_enabled))
        self.tts_mode = str(d.get("tts_mode", self.tts_mode))
        self.tts_base_url = _env("AZURE_TTS_BASE_URL", "tts_base_url", self.tts_base_url)
        self.tts_model = _env("AZURE_TTS_MODEL", "tts_model", self.tts_model)
        self.tts_api_key = _env("AZURE_TTS_API_KEY", "tts_api_key", self.tts_api_key)
        self.tts_voice = str(d.get("tts_voice", self.tts_voice))
        try:
            self.tts_speed = max(0.0, float(d.get("tts_speed", self.tts_speed)))
        except (TypeError, ValueError):     # 脏值退回默认：不因一个旋钮把后端启动搞崩
            self.tts_speed = 1.0
        try:
            self.tts_volume = max(0.0, float(d.get("tts_volume", self.tts_volume)))
        except (TypeError, ValueError):
            self.tts_volume = 1.0
        try:
            self.tts_timeout_sec = max(1.0, float(d.get("tts_timeout_sec", self.tts_timeout_sec)))
        except (TypeError, ValueError):
            self.tts_timeout_sec = 30.0
        self.tts_long_chunk = bool(d.get("tts_long_chunk", self.tts_long_chunk))
        self.pet_chat_tts_prebuilt = bool(d.get(
            "pet_chat_tts_prebuilt", self.pet_chat_tts_prebuilt))
        try:
            self.pet_chat_think_level = max(0, min(3, int(d.get(
                "pet_chat_think_level", self.pet_chat_think_level))))
        except (TypeError, ValueError):
            self.pet_chat_think_level = 1
        self.tts_local_base_url = str(d.get("tts_local_base_url", self.tts_local_base_url))
        self.tts_local_model = str(d.get("tts_local_model", self.tts_local_model))
        self.tts_local_api_key = str(d.get("tts_local_api_key", self.tts_local_api_key))
        self.tts_local_voice = str(d.get("tts_local_voice", self.tts_local_voice))
        try:
            self.tts_local_timeout_sec = max(0.0, float(d.get("tts_local_timeout_sec",
                                                              self.tts_local_timeout_sec)))
        except (TypeError, ValueError):
            self.tts_local_timeout_sec = 120.0
        self.tts_aliyun_ws_url = str(d.get("tts_aliyun_ws_url", self.tts_aliyun_ws_url))
        self.tts_aliyun_api_key = _env("AZURE_TTS_ALIYUN_API_KEY", "tts_aliyun_api_key",
                                       self.tts_aliyun_api_key)
        self.tts_aliyun_voice = str(d.get("tts_aliyun_voice", self.tts_aliyun_voice))
        self.tts_aliyun_format = str(d.get("tts_aliyun_format", self.tts_aliyun_format))
        try:
            self.tts_aliyun_sample_rate = int(d.get("tts_aliyun_sample_rate",
                                                    self.tts_aliyun_sample_rate))
        except (TypeError, ValueError):
            self.tts_aliyun_sample_rate = 24000
        try:
            self.tts_aliyun_volume = int(d.get("tts_aliyun_volume", self.tts_aliyun_volume))
        except (TypeError, ValueError):
            self.tts_aliyun_volume = 50
        self.tts_aliyun_tn = bool(d.get("tts_aliyun_tn", self.tts_aliyun_tn))
        # —— 窥屏 / 资料扫描（v6.0.5）：以前后端 config 没读 vlm_*，file_service 永远当成「本机自启」，
        #    即使 config.json 写了云端 vlm_base_url 也会去拉本地 llama-server；这里补齐同一套字段。 ——
        v = d.get("vlm_enabled")
        self.vlm_enabled = v if isinstance(v, bool) else self.vlm_enabled
        v = d.get("vlm_auto_start")
        self.vlm_auto_start = v if isinstance(v, bool) else self.vlm_auto_start
        v = d.get("vlm_local_fallback")
        self.vlm_local_fallback = v if isinstance(v, bool) else self.vlm_local_fallback
        self.vlm_base_url = _env("AZURE_VLM_BASE_URL", "vlm_base_url", self.vlm_base_url).strip()
        self.vlm_port = _int_clamped(d.get("vlm_port", self.vlm_port), self.vlm_port, 1024, 65535)
        self.vlm_exe = str(d.get("vlm_exe", self.vlm_exe)).strip()
        self.vlm_model = str(d.get("vlm_model", self.vlm_model)).strip()
        self.vlm_mmproj = str(d.get("vlm_mmproj", self.vlm_mmproj)).strip()
        self.vlm_api_key = _env("AZURE_VLM_API_KEY", "vlm_api_key", self.vlm_api_key).strip()
        self.vlm_api_model = _env("AZURE_VLM_MODEL", "vlm_api_model", self.vlm_api_model).strip()
        om = str(d.get("ocr_mode", self.ocr_mode) or "local").strip().lower()
        self.ocr_mode = om if om in ("local", "api", "off") else "local"
        try:
            self.vlm_timeout_sec = max(5.0, min(300.0, float(d.get(
                "vlm_timeout_sec", self.vlm_timeout_sec))))
        except (TypeError, ValueError):
            self.vlm_timeout_sec = 120.0
        self.prompt_system = str(d.get("prompt_system", self.prompt_system))
        self.prompt_user_name = str(d.get("prompt_user_name", self.prompt_user_name))
        pn = d.get("prompt_phase_notes")
        if isinstance(pn, dict):
            self.prompt_phase_notes = dict(pn)

    def has_katago(self) -> bool:
        """是否**显式配置**了 KataGo 服务地址（判据：``katago_url`` 非空）。

        注意「留空」不等于「不接入」：引擎客户端会把空地址回退到 ``DEFAULT_URL``
        （``http://127.0.0.1:8100``，见 ``engine.py``），装配处照样会构造它并 ``start()``。
        所以本判据只回答「用户有没有写地址」，**不代表** KataGo 相关功能已关闭。
        """
        return bool(self.katago_url)

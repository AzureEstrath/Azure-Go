# 项目全景图（PROJECT_MAP）

> 这份文档回答三个问题：**谁在跑**、**一次点击/一句话经过了哪些文件**、**要改某处该动哪个文件**。
> 每个源码文件顶部都有一行 `【跨文件】上游：… ｜ 下游：…`，指向这里；两边的清单应当一致。
>
> 维护约定：新增/移动源码文件时，同时更新本文「文件职责表」与文件头的导航行。
> 本文件只描述结构，不写版本变更史（变更看 `README.md`，硬规则看 `AGENTS.md`）。

---

## 1. 一页速览

```
┌──────────────────────────── Windows 桌面 ────────────────────────────┐
│                                                                       │
│  Azure.exe / Godot ── game/                                          │
│    ├─ Launcher.tscn ── scripts/app/Launcher.gd  （选助手 / 选窗口）   │
│    │     ├─ AssistantSelect.gd   选 Azure / Bordeaux / Snowink          │
│    │     ├─ PetShell.gd          桌宠窗口（常驻主程序）                │
│    │     └─ Main.gd（Main.tscn） 围棋窗口（桌宠另开的进程）            │
│    └─ NetClient.gd ── HTTP + WebSocket ──┐                            │
│                                          │                            │
│  dev_local.ps1（隐藏启动器，VBS 拉起）   │                            │
│    ├─ llama-server    :8080  本地 35B（单槽位）                        │
│    ├─ katago_service  :8100  KataGo analysis 常驻                      │
│    ├─ azure_tts_server:9880  CosyVoice / sherpa（可选）                │
│    ├─ backend azure   :8000  FastAPI（COMPASSISTANT_ASSISTANT=azure）  │
│    ├─ backend bordeaux:8001  FastAPI（同一份代码、独立数据库）          │
│    └─ backend snowink :8002  FastAPI（同一份代码、独立数据库）          │
│                                          │                            │
└──────────────────────────────────────────┼────────────────────────────┘
                                           ▼
                         backend/app/main.py（唯一对外接口）
                           REST 53 个端点 + WS /ws（13 类事件）
                                           │
        ┌──────────────────────────────────┼───────────────────────────┐
        ▼                                  ▼                           ▼
   agent.py / agent_graph.py          prompts.py / llm*.py       memory / schedule /
   （LangGraph 编排）                  （提示词 + 模型）           review / aesthetics …
```

**两条硬边界**

1. `game/` 里**没有**编排、没有规则判定、没有模型调用——它只发命令、收事件、画界面。
2. `backend/` 是唯一权威：棋局状态、情绪、记忆、日程、提示词全在这里；`katago_service/` 只是它连的一个 HTTP 服务。

---

## 2. 进程与端口

| 进程 | 端口 | 谁拉起 | 作用 | 代码 |
| --- | --- | --- | --- | --- |
| Azure 后端 | 8000 | `dev_local.ps1` | 助手 Azure 的全部 REST/WS | `backend/app/main.py` |
| Bordeaux 后端 | 8001 | 同上 | 同一份代码，`COMPASSISTANT_ASSISTANT=bordeaux`，五库落 `backend/data/bordeaux/` | 同上 |
| Snowink 后端 | 8002 | 同上 | 同一份代码，`COMPASSISTANT_ASSISTANT=snowink`，五库落 `backend/data/snowink/` | 同上 |
| 本地 LLM | 8080 | `tools/start_llm_server.py` | llama-server，Qwen3.6-35B，`-np 1` 单槽位 | `tools/start_llm_server.py` |
| KataGo 服务 | 8100 | `dev_local.ps1` | `katago analysis` 常驻 + `/analyze` | `katago_service/server.py`、`proc.py` |
| 语音服务 | 9880 | 同上（可选） | CosyVoice / sherpa 合成（`server/`，上游代码不进本仓库改动范围） | `server/azure_tts_server.py` |
| VLM（窥屏） | 8090 | `peek/start_vlm_server.py` | Qwen2.5-VL-3B，按需一跑一停 | `peek/` |

**为什么是三个后端**：切换助手时只换前端连的端口，不杀进程（详见 `AGENTS.md` 的「多后端热切换」）。三个后端共享同一个 LLM 进程，各自的生成锁是**进程内**的，所以真正的串行只能靠单槽位本身 + 请求侧重试。

---

## 3. 前端启动链路

```
Launcher.tscn
  └─ Launcher.gd
       ├─ should_select()        --assistant= / --from-pet / 截图 / 无头 时跳过选择页
       ├─ _play_launch()         启动动效（v5.0.6）：先摆好窗口 → 播放 LaunchScreen
       │    └─ _kick_services()  同一时刻隐藏拉起 dev_local.ps1 -NoGame -NoWaitTts
       │         · 轮询 /api/health 直到目标助手就绪（最短 1.1s / 最长 6s / 任意键跳过）
       │         · 成功后置 AZURE_SERVICES_MANAGED=1，桌宠/围棋窗口不再重复拉起
       ├─ AssistantSelect.gd     白底卡片 + 人物立绘，选完写 config.json（assistants.<id>）
       │    └─ motif = 启动动效的风格（ink / orbit / press）：右上角母题纹样跟着走
       ├─ 桌宠模式 → PetShell.gd（同进程）
       └─ 围棋模式 → Main.tscn / Main.gd（另起进程，桌宠最小化）
```

**启动动效的取舍**：它不改变服务启动逻辑，只把「等后端」的那段空白变成可见的唤醒；
所有等待都有上限（6 秒），且任意键 / 点击可跳过——绝不允许动画把启动拖慢。
`--no-launch` 关闭，`--launch=breath|ribbon|ribbon_light|crystal` 临时覆盖，长期选择写 `config.json` 的 `launch_style`（默认 `ribbon_light`）。
三套风格与围棋无关（程序醒来 ≠ 棋局），选择页右上角只延续一枚很小的母题签名，并做 70ms 错峰淡入。

- **Launcher.gd 的职责**：窗口尺寸/居中（`select_size_for`）、命令行解析、把 `--assistant` 传给下游、托管模式下调 `dev_local.ps1 -SwitchOnly` 让对应后端就位。
- **PetShell.gd 的职责**：桌宠主程序。建 UI（`PetView.gd`）→ 起服务（`_service_root()` 找 `dev_local.ps1`）→ 连后端（`NetClient.gd`）→ 身份闸（`_verify_backend_identity`）→ 聊天/走神/窥屏/摸头/情绪。
- **Main.gd 的职责**：围棋窗口。3D 棋盘（`Board3D.gd`）+ 侧栏 + 主界面（`TitleScreen.gd`）+ 设置面板 + 复盘 + 聊天气泡队列 + 语音配对。
- 两个进程**共用**后端状态：棋局、情绪、记忆、日程都在后端，前端只是两个视图。

前端内部的关键交集：

| 概念 | 定义处 | 使用处 | 说明 |
| --- | --- | --- | --- |
| `busy` | 后端 `agent.py` | 前端 `Main.gd` 的 `review_lock_state` | 后端这一轮在跑；前端据此锁棋盘 |
| `turn_id` / `seq` | 后端 `agent._new_turn` / `_next_speech_seq` | 前端 `SpeechPairing.gd` | `message` 与紧随的 `speech` 靠它配对 |
| `pending_reveal()` | 前端 `SpeechPairing.gd` | `Main.gd` 棋盘锁 | 她的落子未揭示前不放行 |
| `_online` | `PetShell.gd` | 所有聊天动作 | 「WS 已连 **且** 后端身份核对通过」 |
| `_recent_ai_texts` | `Main.gd` | 气泡去重 | 只兜 WS 重连后的乱序，真正闸门在后端 |
| `tts_enabled` | `AzureConfig.gd` | 后端 `/api/config`、TTS | 关闭时后端零合成、零 `speech` |

---

## 4. 后端请求链路（四个高频场景）

### 4.1 聊天（桌宠输入框 → 气泡）

```
POST /api/chat {text, mode}
  └─ main.chat()
       ├─ agent.chat(text, mode)
       │    ├─ 情绪事件 + 历史追加（user）
       │    ├─ begin_epoch()（看门狗代数）
       │    └─ agent_graph._turn(PHASE_CHAT)
       │         ├─ prepare : prompts.life_context_block(...)  ← 长期记忆 / 时间 / 画像 / 日程 / 审美
       │         ├─ decide  : （工具轮，chat 默认不启用）
       │         ├─ speak   : _speak_chat → _say → llm.chat / 流式
       │         │              失败重试 → 复读重答 → 日程核对 → 私人事实核对 → 审美守卫
       │         └─ finalize: busy=False → 写历史/记忆（失败或复读则不写）→ message 事件 → 情绪精修（后台）
       ├─ _start_chat_schedule(...)  后台：从话里抽日程
       └─ _start_chat_knowledge(...) 后台：明确知识问句才查
```

关键文件：`agent.py`（公共方法 + 状态 + 历史）、`agent_graph.py`（阶段节点 + 守卫）、`prompts.py`（提示词拼装）、`llm.py`/`llm_chain.py`（请求与清洗）。

### 4.2 落子（玩家下一手 → 她应一手）

```
POST /api/move {x, y}
  └─ agent.player_move()
       ├─ PHASE_AFTER_PLAYER : KataGo 分析 → 定式识别（joseki.py）→ 情绪 → 点评
       ├─ PHASE_OWN_TURN     : 选点（pv_lines / adaptive / 工具候选）→ 提交落子 → ai_move + speech
       └─ PHASE_JUST_MOVED   : 形势解读 + 感想 + 定式收尾
```

三次 `ainvoke` 共用一个 `TurnState["data"]`，`busy` 只由 `player_move` 拥有，节点内不重复归位。

### 4.3 闲置 / 窥屏

```
前端计时器 → POST /api/idle 或 POST /api/peer
  └─ agent.idle_remark() / peer_remark()
       └─ PHASE_IDLE / PHASE_PEER → ai_idle 事件（不进 busy，玩家一有动作可整批作废）
```

### 4.4 复盘

```
POST /api/review {on:true} → review_gate() 之后所有落子/聊天/提示被拒（形状与 busy 不同）
GET  /api/review/notes    → 逐手存档（state.note_move 的 aim/review）
POST /api/review/goto{n}  → 只读重放，推一份临时 state，不改 st
```

---

## 5. WebSocket 事件契约（`backend/app/events.py`）

| type | 何时发 | 前端消费 |
| --- | --- | --- |
| `hello` | 连接建立 | 同步棋局、情绪、busy |
| `message` | 台词（`kind`: ai / ai_comment / ai_move / ai_idle / ai_notice） | 气泡；`ai_move` 立即显示 |
| `speech` | 紧随 `message`（TTS 开启时） | 取音频并配对 |
| `state` | 棋局变化 | 重画棋子 |
| `info` | 形势变化 | 胜率 / 目差（前 10 手不显示） |
| `estimate` / `ownership` | 点目 / 领地 | 棋盘标记层 |
| `busy` | 回合开始/结束 | 棋盘锁 |
| `mood` | 情绪变化 | 表情 / 语气词 |
| `joseki` | 定式识别 | 参考图卡片 |
| `tool` | 工具轮 | 状态栏小字 |
| `token` | 流式（默认关） | 打字机 |
| `memory` | 记忆写入/召回 | 日志 |
| `difficulty` | 难度调整 | 状态栏 |

---

## 6. 文件职责表

> 「上游」= 谁调用/依赖它；「下游」= 它依赖谁。名字省略目录，含义见分组标题。

### 6.1 `backend/app/` —— 编排与模型

| 文件 | 职责（算法 / 约定） | 上游 → 下游 |
| --- | --- | --- |
| `main.py` | `create_app(autostart)` 装配一切；53 个 REST + `/ws`；后台任务（日程/知识/跨助手）在此起 | → agent, llm, engine, memory_service, life, profile_store, tts |
| `agent.py` | `AzureAgent`：公开方法（chat/player_move/hint/analyze/idle/summarize/review）、状态、历史、去重窗口、兜底判据、记忆注入 | main / agent_graph → prompts, persona, aesthetics, pv_lines, recall_chain |
| `agent_graph.py` | LangGraph 状态机：prepare → decide →（tools）→ speak → finalize；每个阶段一个节点 + 守卫 | agent → actions, estimate, personal_facts, decay |
| `actions.py` | 台词收口：`naturalize`（JSON→人话）、`looks_structured`、行为标签剥离 | 被 agent / agent_graph 调用 |
| `llm.py` | `LLMClient`：生成锁、超时、预算、扩展字段、失败文案；`mood_delta` 纯文本小调用 | main → llm_chain, emotion |
| `llm_chain.py` | `ChatOpenAI` 唯一装配点；`content_of` / `content_text_of` / `ThinkStream`（推理段剥离） | 被 llm / agent_graph 调用 |
| `prompt_chains.py` | 七阶段 `ChatPromptTemplate` 链 | → prompts |
| `prompts.py` | 全部提示词与上下文块（人设、铁律、记忆、时间、画像、日程、事件表） | 被 agent / llm / tools / main 调用 |
| `board.py` / `coords.py` / `state.py` | 规则棋盘（提子/打劫/禁着）、GTP 坐标、`TurnState`（棋谱/存档/历史/情绪） | state → board → coords |
| `katago` 客户端 | `engine.py`：只发 HTTP，不拉进程 | main |
| `joseki.py` | 定式识别：把棋谱前缀与库比对，产出进入/分岔/收尾/走错 | agent / tools → board, coords |
| `joseki_gate.py` | 定式讲解频率门控（只决定说不说、不碰棋盘） | agent |
| `joseki_progress.py` | 定式族计数（SQLite，运行产物） | main |
| `pv_lines.py` | 从一次分析的 `moveInfos` 抠 A/B/C 三条预测线（纯函数） | agent |
| `adaptive.py` | 让子/难度自适应：在合法候选里挑「不更强」的点 | agent → coords |
| `emotion.py` | 三维情绪（愉悦/好奇/唤醒）到区域、语气词、表情的映射 + 增量解析 | llm / life / persona |
| `persona.py` | 关系阶段、称呼、情绪余温、小目标、夜间节奏 | agent / agent_graph / main |
| `aesthetics.py` | 八维审美基线 + 从对话学习（只改自己的轴线） | agent / agent_graph |
| `profile.py` / `profile_store.py` | 棋风画像（四维 EMA）与落盘；`time_ctx.py` 时间事实 | agent / main |
| `event_log.py` / `decay.py` | 局内事件表 + 衰减窗口（进提示词） | agent_graph / prompts |
| `memory.py` | SQLite 记忆库：memories / vectors / chat_history / episodes / 关联挖掘 | memory_service, association |
| `memory_service.py` | 记忆的业务面：召回、写入、episode 收束、跨助手近况 | main → memory, association |
| `association.py` | FP-Growth 风格共现挖掘（有门槛，只作软提示） | life / memory / main |
| `cross_assistant.py` | 只读对方的元数据（局数/情绪），写「另一位近况」 | main |
| `schedule.py` / `schedule_chat.py` / `schedule_facts.py` / `schedule_learning.py` | 日程模型、聊天抽条、事实核对、习惯学习 | main / exam_plan / auto_plan |
| `exam_plan.py` / `auto_plan.py` | 考试复习计划、空闲时段排班（硬约束 + 软加分） | main |
| `schedule_export.py` | 把两张 life.db 的日程/留言导出成网页 JSON | main |
| `life.py` | 生活时间线：精力/无聊/好感/信任/支配 + 事件 | main → emotion |
| `state.py` 里的 `note_move` | 逐手存档（aim/review），只追加，悔棋才裁剪 | agent_graph |
| `full_review.py` | 局后整盘复盘的分段讲解 | main → actions, prompts |
| `knowledge.py` | 网页版 DeepSeek 查证 → `kind=knowledge` 记忆 | main |
| `file_service.py` | 资料箱扫描/摘要（只读文件元数据） | main |
| `tts.py` / `tts_aliyun.py` / `speech_text.py` | 语音合成与清洗（分句/分块/标记剥离/缓存） | main → speech_text |
| `lanes.py` | 生成通道（前台/后台）计量，避免后台小调用饿死聊天 | agent / main / memory_service |
| `events.py` | WS 事件构造（唯一格式来源） | agent / agent_graph / main |
| `config.py` | 后端配置对象（LLM / KataGo / TTS / 记忆 / 人格开关） | main |

### 6.2 `game/scripts/` —— 前端

| 文件 | 职责 | 上游 → 下游 |
| --- | --- | --- |
| `app/Launcher.gd` | 入口：窗口尺寸、命令行、助手选择、启动桌宠/围棋；**启动动效 + 提前拉起服务**也在这里（`_play_launch` / `_kick_services`） | → LaunchScreen, AssistantSelect, PetShell |
| `ui/LaunchScreen.gd` | 启动动效（breath / ribbon / ribbon_light / crystal，纯 `_draw` 程序化绘制、无贴图、**不含围棋语汇**）；播放期间服务在后台启动，就绪后淡出 | 被 Launcher |
| `app/AssistantSelect.gd` | 选择页（白底卡片 + 立绘 + 主题） | 被 Launcher |
| `app/PetShell.gd` | 桌宠主程序：起服务、连后端、身份闸、聊天/走神/窥屏/摸头 | → PetView, NetClient, TTSClient, ChoiceDialog |
| `app/PetView.gd` | 桌宠 UI：气泡、聊天面板、思考档、输入框 | 被 PetShell |
| `ui/Main.gd` | 围棋窗口主场景：接线、气泡队列、棋盘锁、复盘、设置 | → NetClient, Board3D, TitleScreen, PetMode |
| `ui/Board3D.gd` | 3D 棋盘：落子、悬停、取景、视线、棋子动画 | 被 Main |
| `ui/PetMode.gd` | 围棋窗口内嵌的「桌宠化」表现层 | 被 Main |
| `ui/TitleScreen.gd` / `ModeTransition.gd` | 主界面纸幕 / 桌宠⇄对弈转场 | 被 Main, PetShell |
| `ui/GufengTheme.gd` | 唯一配色源（5 套主题 + 语义 token） | 被所有 UI |
| `ui/AzureAvatar.gd` / `Ambience.gd` | VRM 化身（表情/视线/自发光）/ 环境氛围 | 被 Main |
| `ui/JosekiCard.gd` / `GameLibrary.gd` / `GameReport.gd` / `MiniBoard.gd` | 定式卡片 / 棋谱库 / 战报 / 小棋盘 | 被 Main |
| `ui/ChoiceDialog.gd` | 纸感二选一对话框（启动询问） | 被 Main, PetShell |
| `net/NetClient.gd` | REST + WS 客户端（唯一网络出口） | 被 Main, PetShell |
| `net/ChatQueue.gd` | 忙时聊天排队（FIFO + 上限） | 被 Main |
| `services/SpeechPairing.gd` | `message`↔`speech` 配对状态机（不变量：必显示一次） | 被 Main |
| `services/TTSClient.gd` | 纯播放器（音频/系统语音），不做清洗 | 被 Main, PetShell |
| `services/SfxPlayer.gd` | 落子/提子/虚着音效 | 被 Main |
| `core/AzureConfig.gd` | 配置读写（exe 同目录优先）、`effective_backend_url()`（8000→各自 backend_port） | 被所有 |
| `core/AssistantProfiles.gd` | 多助手注册表（名字/色块/VRM/主题/问候语/主动发言节奏） | 被 UI |
| `core/Coords.gd` / `GameReplay.gd` | 坐标换算 / 棋谱重放 | 被 UI |

### 6.3 其他

| 文件 | 职责 |
| --- | --- |
| `dev_local.ps1` | 本地一键启动：LLM / TTS / KataGo / 双后端 / 游戏；`-Stop` / `-SwitchOnly` / `-Tests` |
| `tools/start_llm_server.py` | 拉起并守护 llama-server（锁 + 健康检查 + 崩溃重试 + 游戏存活判断） |
| `tools/run_hidden_dev_local.vbs` | 完全隐藏地拉起 `dev_local.ps1` |
| `tools/joseki_extract.py` | 从 SGF 挖定式库 |
| `tools/vercel_api_proxy.py` | 网页留言板的转发代理 |
| `katago_service/server.py` / `proc.py` | KataGo 云服务：常驻 analysis 子进程 + `/analyze` + `/health` |
| `peek/azure_peek.py` | 窥屏：前台窗口截图 → RapidOCR → VLM → 文本 |
| `peek/azure_files.py` / `start_vlm_server.py` | 资料箱摘要 / VLM 拉起 |
| `backend/tests/` | 后端门卫（标准库 unittest，`golden/prompts.json` 锁定提示词逐字符） |
| `game/tests/` | 前端门卫（Godot headless 脚本） |

---

## 7. 跨文件概念对照（最容易踩的）

| 概念 | 谁定义 | 谁读 | 不能违反的约束 |
| --- | --- | --- | --- |
| `busy` | `agent._set_busy` | 前端棋盘锁、`/api/*` 的忙拒绝 | 由公开方法拥有，`try/finally` 必归位；节点内位置按阶段编码 |
| `epoch` / `turn_id` | `agent.begin_epoch` / `_new_turn` | `agent_graph._alive`、`events` | 旧一代的写操作全部作废 |
| `speech` 配对 | `agent._next_speech_seq` + `events.speech` | `SpeechPairing.gd` | `message` 后紧跟 `speech`；失败必须降级 `system`，不留悬空 |
| 去重窗口 | `agent._recent_lines`（8 条） | `_emit_deduped`、前端同名常量 | 只挡「一字不差」；被挡的句子**不进历史**（v5.0.5） |
| 兜底线 | `agent.FALLBACK_TEXTS` / `_fallback_line` | `_llm_failed`、`_finalize_chat` | 兜底句一律判失败、不入历史/记忆/召回 |
| `_online` | `PetShell.gd` | 所有桌宠动作 | = WS 已连 **且** `/api/health.assistant` 与本地助手一致 |
| `pending_reveal` | `SpeechPairing.gd` | `Main.review_lock_state` | 她的落子未揭示前棋盘必须锁 |
| 提示词 golden | `backend/tests/golden/prompts.json` | `test_prompts` 系列 | 「空段 ⇒ 逐字符不变」，新内容只能插在铁律段之前 |
| 本地化开关 | `config.py` 的 `memory_enabled` 等 | `agent` | 关闭时零开销、提示词逐字符不变 |
| 单槽位 | `start_llm_server.py` 的 `-np 1` | 两个后端 | 不允许改成 `-np 2`（实测更慢）；冲突靠请求侧重试 |

---

## 8. 数据落盘

| 路径 | 内容 | 是否入库 |
| --- | --- | --- |
| `backend/data/memory.db` | Azure 的记忆 / 向量 / 聊天流水 / episode | 否（运行产物） |
| `backend/data/life.db` | Azure 的日程 / 生活时间线 | 否 |
| `backend/data/games.db` | 对局记录 | 否 |
| `backend/data/profile.db` | 画像 / 人格 / 审美 | 否 |
| `backend/data/joseki_progress.db` | 定式族计数 | 否 |
| `backend/data/bordeaux/*` | 以上五个库的 Bordeaux 版本 | 否 |
| `backend/data/snowink/*` | 以上五个库的 Snowink 版本 | 否 |
| `backend/logs/*.log` | 后端 / LLM / KataGo 日志（`-u` 无缓冲） | 否 |
| `game/config.json` | 客户端配置（模板随包） | 是 |
| `build/` | 导出包 | 否 |

---

## 9. 改代码时的最小验证

| 你改了什么 | 至少跑什么 |
| --- | --- |
| 任何后端 Python | `cd backend && python -m unittest discover -s tests`（当前 1324 项） |
| 提示词 / 上下文块 | 上面全量（`golden/prompts.json` 会锁逐字符差异） |
| 任何 GDScript | `godot --path game --headless --check-only --script res://scripts/…` + 对应 `game/tests/test_*.gd` |
| 主题 / 颜色 | `test_theme.gd`（50 项对比度） |
| 语音链路 | 后端 `test_tts_backend.py` / `test_speech_text.py`，前端 `test_tts.gd` / `test_speech_pairing.gd` |
| 启动脚本 | PowerShell 解析自检 + `dev_local.ps1 -Stop` 清理后重跑；`dev_local.ps1` 必须保持**恰好一个 UTF-8 BOM** |
| 导出 | `docs/PROJECT_MAP.md` 第 10 节 |

---

## 10. 导出 Windows exe

1. 先跑测试（上一节）。
2. 确认 `game/export_presets.cfg` 的预设名与输出路径（默认 `build/Azure-Go-vX.Y.Z-win64/Azure.exe`）。
3. 导出：
   ```powershell
   & "d:\Godot\Godot_v4.6.3-stable_win64.exe" --headless --path game `
       --export-release "Windows Desktop" "build\Azure-Go-v5.0.5-win64\Azure.exe"
   ```
4. 包内放 `Azure.exe` + `Azure.vrm` + `Bordeaux.vrm` + `Snowink.vrm` + `config.json` + `LICENSE` + `README.txt`；
   后端与 `dev_local.ps1` 仍在仓库侧（exe 通过 `_service_root()` 向上找 3 层）。
5. 压缩 + `Get-FileHash -Algorithm SHA256` 写入 `build/SHA256SUMS.txt`。

# 项目理解与升级指南

> 面向「想读懂 / 想改 / 想做大」的人。**不按课时排，按能力排**：每一节都给出「学到什么程度就算够用」的验收标准。
> 结构上的「谁调用谁」看 [`PROJECT_MAP.md`](PROJECT_MAP.md)；不能破坏的硬规则看 `AGENTS.md`。

---

## 0. 先用一句话理解这个项目

> 一个**桌面 AI 陪练**：Godot 做界面与 3D 棋盘，本地 Python 后端做全部编排（棋局、情绪、记忆、日程、提示词），
> KataGo 负责算棋，本地大模型负责说话，TTS 负责出声。

三条边界决定了整个代码结构：

1. **前端不思考**：`game/` 里没有规则判定、没有提示词、没有模型调用，只发命令、收事件、画界面。
2. **后端是唯一权威**：棋局状态、情绪、记忆、日程、谁在说话，全在 `backend/`；桌宠窗口和围棋窗口只是它的两个视图。
3. **能力全部可降级**：缺 LLM、缺 KataGo、缺 TTS 都不能崩，只能「少说一句 / 少一个数字 / 少一段语音」。

---

## 1. 三层结构（先建立地图）

```
表现层   game/（GDScript）
         窗口 / 棋盘 / 气泡 / 设置 / 主题 / 语音播放
            │  HTTP + WebSocket（NetClient.gd 是唯一出口）
            ▼
编排层   backend/app/（Python / FastAPI）
         main.py 收请求 → agent.py + agent_graph.py 跑状态图 → prompts.py 拼提示词 → llm.py 调模型
            │  HTTP
            ▼
能力层   KataGo 服务(:8100) / 本地 LLM(:8080) / TTS(:9880) / VLM(:8090) / SQLite
```

**读代码的顺序建议**（每步只读一个文件的主干，不要一上来读 3000 行的 `agent.py`）：

1. `game/scripts/app/Launcher.gd` —— 程序怎么起来的
2. `game/scripts/app/PetShell.gd` 的 `_ready` —— 桌宠怎么连后端
3. `game/scripts/net/NetClient.gd` —— 前后端怎么说话（REST 命令 + WS 事件）
4. `backend/app/main.py` 的 `create_app` + `/api/chat` —— 一个请求怎么进门
5. `backend/app/agent_graph.py` 的 `_turn` 与四个阶段 —— 一次回合怎么走
6. `backend/app/prompts.py` 的 `life_context_block` / `context_block` —— 提示词是怎么拼的
7. `backend/app/llm.py` + `llm_chain.py` —— 请求怎么发、脏输出怎么洗

---

## 2. 语言与技术清单

每一项给三档：
- **能改**（必须）：能看懂并在现有结构里做小改动；
- **能扩**（进阶）：能新增模块 / 新增事件 / 换实现；
- **能造**（深入）：能改架构、能定位底层问题。

### 2.1 GDScript + Godot 4（前端）

| 用在哪 | 场景树、信号（signal/await）、`Control` 布局、`Tween`、`CanvasLayer` 层级、Shader、VRM/glTF、`FileAccess`、`OS.get_executable_path()` |
| --- | --- |
| 能改 | 看懂 `extends Node3D` / `_ready` / `signal` / `connect`；能改文案、颜色、按钮、气泡；知道 `res://` 与 exe 目录的区别 |
| 能扩 | 能写新的 `Control` 面板并用 `anchors` 自适应；能用 `Tween` 做转场；能接一个新 WS 事件并画出来；能写 `tests/test_xxx.gd` 纯函数门卫 |
| 能造 | 理解 `CanvasLayer` 排序与后处理、`SubViewport`、`MultiMesh`；能改渲染管线（屏幕空间后处理）、能自己写 `shader` |

**验收**：不看教程，能在一个新场景里做出「可滚动、窄窗口不裁字、深浅主题都可读」的侧栏。

### 2.2 Python 3（后端）

| 用在哪 | `backend/` 全部；`asyncio` 事件循环、`asyncio.to_thread`、`dataclass` 风格的值对象、标准库 `unittest` |
| --- | --- |
| 能改 | 看懂 `async def` / `await`；知道「同步阻塞调用不能直接放进 `async def`」（本项目所有读库都走 `to_thread`）；能改一个函数里的判断与文案 |
| 能扩 | 能加一个新模块并写门卫；能用 `try/finally` 保证 `busy` 归位；能处理「失败开放」（出错只打日志、不影响主流程） |
| 能造 | 能设计并发边界（哪些进 `to_thread`、哪些进后台任务）、能读懂 `asyncio.Lock` / 任务取消 / 超时 |

**验收**：能解释「为什么 `memory.recall_for` 必须 `await asyncio.to_thread(...)`」，并能找出项目里所有同类调用点。

### 2.3 FastAPI + WebSocket + uvicorn

| 用在哪 | `main.py` 的 53 个 REST 端点、`/ws` 单通道事件、`lifespan` 启动预热 |
| --- | --- |
| 能改 | 能加一个 `@app.get/post`；能改返回结构；知道 `app.state` 存了什么 |
| 能扩 | 能加一个 WS 事件类型（`events.py` 定义 + 前端消费）；能写后台任务并在退出时取消 |
| 能造 | 理解「单事件循环 + 大量 `to_thread`」的并发模型；能定位「接口 200 但前端没反应」这类事件顺序问题 |

**验收**：能自己加一条 `/api/ping` + 一个 `ping` WS 事件，并在前端正确显示。

### 2.4 HTTP / JSON / WebSocket 协议基础

- 能改：看懂请求体/响应体，能用 `curl` 或 PowerShell `Invoke-RestMethod` 调 `/api/health`。
- 能扩：理解「命令走 REST、结果走 WS」的设计；知道消息是有序的、重连会重放 `hello`。
- 能造：能自己写一个 WS 探针脚本抓事件序列（本项目排障最有效的手段）。

### 2.5 LLM 应用（LangChain / ChatOpenAI / 提示词工程）

| 用在哪 | `llm.py`（客户端）、`llm_chain.py`（唯一装配点）、`prompt_chains.py`、`prompts.py` |
| --- | --- |
| 能改 | 能改提示词并理解 `tests/golden/prompts.json` 为什么锁「逐字符」；知道 `max_tokens` 与推理预算的关系 |
| 能扩 | 能用纯文本让模型输出结构化标记（本项目情绪小调用就是这样，不用 `tool_choice`）；能加「失败重试 / 复读重答 / 自然化」这类守卫 |
| 能造 | 能设计多阶段编排（LangGraph 状态机）、能控制输出清洗（`content_of` / `ThinkStream`）、能处理推理段与工具调用残形 |

**验收**：能解释「为什么本地模型会吐出 `<tool_call>…`」以及本项目三层剥离分别在哪。

### 2.6 本地推理（llama.cpp / GGUF / 量化 / ROCm）

| 用在哪 | `tools/start_llm_server.py`、`models/*.gguf` |
| --- | --- |
| 能改 | 知道 `-ngl / -c / -np / -fa / --cache-type-k/v` 各自是什么；会看 `.llm_server.log` 的 `prompt eval / eval time` |
| 能扩 | 能根据显存调参；能判断「慢」是 prompt 太长、还是槽位冲突、还是 GPU 掉驱动 |
| 能造 | 理解 MoE 显存与并行槽位的代价（本项目实测 `-np 2` 反而把延迟拖到 45 秒以上） |

**验收**：看到「聊天回兜底」，能按 `/api/health.llm_ok` → LLM 日志 → 请求耗时三步定位。

### 2.7 KataGo 与围棋规则

| 用在哪 | `backend/app/board.py`（规则）、`coords.py`（坐标）、`engine.py`（客户端）、`katago_service/`（引擎服务） |
| --- | --- |
| 能改 | 知道 GTP 坐标（A..T 跳过 I、行号上大下小）；能读懂 `moveInfos` 的 `winrate / scoreLead / pv` |
| 能扩 | 能理解 `reportAnalysisWinratesAs = SIDETOMOVE` 与「换黑方视角」的换算；能改动 `pv_lines` 这类纯函数 |
| 能造 | 能写规则（打劫/禁着/提子）、能设计引擎服务的预热与降级 |

**验收**：能解释「为什么胜率要按手数奇偶翻转」，并在 `to_black_perspective` 里指出来。

### 2.8 SQLite 与轻量检索

| 用在哪 | `memory.py`（记忆/向量/聊天流水/episode）、`profile_store.py`、`life.py`、`games.db` |
| --- | --- |
| 能改 | 会用 `sqlite3` 读表；知道运行产物在 `backend/data/`、不入库 |
| 能扩 | 能加一张表并写好「失败只打日志」；能理解「关键词补齐向量召回」的两级检索 |
| 能造 | 能设计记忆分层（流水 / episode / 摘要 / 关联）与遗忘策略 |

### 2.9 PowerShell 5.1 + VBS（Windows 工程）

| 用在哪 | `dev_local.ps1`、`tools/run_hidden_dev_local.vbs`、`*_server.bat` |
| --- | --- |
| 能改 | 能读脚本、知道 `Start-Process -WindowStyle Hidden` 与 `-RedirectStandardOutput`；知道本项目**不用 `param` 块** |
| 能扩 | 能加一个开关、能按端口/进程收尾、能等端口真正释放（`Get-NetTCPConnection`） |
| 能造 | 能处理 Windows 的编码陷阱（PowerShell 5.1 + 中文 ⇒ **必须恰好一个 UTF-8 BOM**）、能设计「不重复拉起」的锁 |

**验收**：把 `dev_local.ps1` 存成无 BOM 后，能立刻说会出现什么现象，并知道怎么修。

### 2.10 测试与工程习惯

- **能改**：会跑 `python -m unittest discover -s tests`、`godot --path game --headless --script res://tests/xxx.gd`。
- **能扩**：改行为时同步新增门卫；理解 `golden` 测试锁的是「行为边界」而不是「实现细节」。
- **能造**：能设计「纯函数抽取 + 依赖注入（随机数、时钟）」让逻辑可测（本项目 `joseki_gate` / `time_ctx` 都是这么做的）。

### 2.11 选学（想做网页端 / 语音时）

- **前端网页**：`schedule_export.py` 导出 `schedule.json` + `messages.json`，`tools/vercel_api_proxy.py` 转发留言 —— 需要一点 HTML/JS 与 Vercel 部署常识。
- **语音合成**：`server/azure_tts_server.py`（CosyVoice / sherpa）+ `backend/app/tts.py`（清洗、分句、缓存、降级）。需要知道 WAV/MP3 头、采样率、以及「合成失败必须降级系统语音」。

---

## 3. 按目标选择学习路线

| 你的目标 | 先学 | 再学 | 跳过 |
| --- | --- | --- | --- |
| 只调性格 / 台词 | 提示词工程 + `prompts.py` + golden 测试 | 情绪 / 人设模块（`emotion.py` / `persona.py`） | 前端渲染、KataGo |
| 改界面 / 交互 | GDScript + Godot `Control` 布局 + `GufengTheme.gd` | 信号与 `Tween`、`CanvasLayer` 层级 | 后端编排 |
| 加一个后端能力 | FastAPI 路由 + `events.py` + 前端消费 | 后台任务与取消、`busy` 纪律 | 渲染、量化 |
| 换模型 / 提速 | llama.cpp 参数 + `llm.py` 预算 + `/api/health` | 提示词瘦身、记忆召回裁剪 | 前端 |
| 产品化（安装包 / 多机） | PowerShell + 导出流程 + 配置优先级 | 服务化部署（KataGo / LLM 单独机器） | 具体棋理 |

---

## 4. 必须理解的 8 个机制（每个都能一句话说清）

1. **`busy`**：后端「这一轮在跑」的唯一标志；前端据此锁棋盘。任何异常都必须 `try/finally` 归位。
2. **事件顺序**：命令走 REST，结果走 WS；`message` 后面紧跟 `speech`，靠 `turn_id + seq` 配对。
3. **去重窗口**：最近 8 条原话不重复；被拦下的句子**不进历史**（否则模型会照抄）。
4. **兜底与失败**：`FALLBACK_TEXTS` 里的句子一律判失败，只给玩家看、不写记忆。
5. **代际（epoch）**：超时后旧回合的写入全部作废，避免「半截状态」污染新回合。
6. **语音配对不变量**：任何已登记的台词最终一定显示一次（语音失败就退回系统语音或纯文字）。
7. **记忆分层**：流水（最近聊了什么）→ episode（一段相处）→ 摘要（跨局印象）→ 关联（常一起出现），越往上越慢、越抽象。
8. **单槽位**：本地模型一次只能生成一条；两个后端抢槽位时靠「拿不到就重试一次」退让，不靠加槽位。

---

## 5. 排障技能（比读代码更常用）

| 现象 | 先看 | 常见原因 |
| --- | --- | --- |
| 前端说「在线」但聊天没反应 | `/api/health` 的 `llm_ok`、`backend/logs/backend_*.out.log` | LLM 没起 / 被抢占超时 / 复读被去重 |
| 回的总是兜底句 | 日志里的 `[Chat] LLM 失败`、聊天历史库 | 历史被兜底句污染（v5.0.5 已修，旧库需重启一次） |
| 棋盘锁死 | `busy` 事件最后一条是不是 `false` | 某条异常路径没归位 |
| 语音不播 / 抢话 | `speech` 事件、`SpeechPairing` 日志 | 配对 TTL、取音频失败、`tts_enabled` |
| 前端连不上后端 | 端口监听、`config.json` 的 `backend_url` | 后端起不来 / B 应该连 8001 |
| 启动脚本报奇怪的语法错 | 文件头 BOM | PowerShell 5.1 + 中文 |

**通用手法**：写 10 行 Python 连 `ws://127.0.0.1:8000/ws`，然后 `POST /api/chat`，把收到的事件按时间打出来。比猜快得多。

---

## 6. 升级时可以走的四个方向（以及需要补的能力）

1. **表现层升级**（更精致的 3D / 更自然的表演）：Godot 渲染与动画、BlendShape、后处理、音频同步。
2. **对话层升级**（更长记忆、更少幻觉）：记忆检索（embedding / 重排）、提示词分层、评测集。
3. **性能升级**（更快首字）：流式、KV 缓存、上下文裁剪、把后台小调用合并或延迟。
4. **产品化**（别人也能装）：安装包、配置迁移、远程服务化、崩溃上报。

---

## 7. 不要做的事（摘自 `AGENTS.md`，改之前先读原文）

- 不要把编排搬进前端；不要把本地模型拉起逻辑塞进后端进程。
- 不要改「空段 ⇒ 提示词逐字符不变」的约定。
- 不要为了「更聪明」在回合里新增 LLM / 引擎调用。
- 不要把 `-np` 改成 2（实测更慢）；不要恢复 `llm_watchdog.py`。
- 不要在 `dev_local.ps1` 里用 `param` 块；不要弄丢那一个 BOM。
- 不要让兜底句 / 复读句写进历史与长期记忆。

---

## 8. 能力自测清单

- [ ] 能画出「一次聊天」从输入框到气泡的完整链路（含后台任务）。
- [ ] 能说出 `busy` / `turn_id` / `epoch` / `speech.seq` 各自的作用与归属文件。
- [ ] 能在不改提示词的前提下，新增一个 WS 事件并在前端显示。
- [ ] 能解释为什么兜底句不能进历史，并指出三处拦截点。
- [ ] 能定位「LLM 掉线」与「被另一个后端抢占」的区别。
- [ ] 能安全地改一个算法文件（如 `pv_lines.py`）并补一条纯函数门卫。
- [ ] 能独立导出一次 exe，并说明包内为什么没有后端。

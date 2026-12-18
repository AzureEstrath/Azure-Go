# 全项目实现方法清单（v6.0.5）

> 目的：把本项目**每一处实现方法**（无论是否创新）按模块列全：方法名、文件/行号、核心逻辑与关键参数；
> 能在 `INNOVATION.md` / README / 代码注释里确认的原创做法标【创新】并说明创新点，其余常规工程实现标【常】。
> 行号以 v6.0.5 仓库为准；本清单由三部分拼接：后端核心、后端功能、前端与服务层。
> 相关文档：`README.md`、`TECHNICAL.md`、`INNOVATION.md`、`docs/PROJECT_MAP.md`、`docs/API_MODE.md`。
>
> **这份文档写给两种人看：**
> - **不懂技术也能读**：先看下面的「阅读指南」「通俗导读」「术语表」「模块速查表」；正文里每个模块标题下都有一句「大白话：……」，只看这句也能知道它在干嘛。所有代码行号、公式、英文缩写都可以跳过。
> - **懂技术的人**：直接看每个条目里的「文件:行号 / 逻辑 / 备注」；需要背景时再回来看术语表和导读。两种信息写在同一份文档里，不会互相干扰。

## 图例

- **【创新】**：项目自创或明确改进的机制（提示词结构、算法、状态机、交互/编排等），后续写清"创新在哪 + 逻辑"。
- **【常】**：常规工程实现（路由、存储、客户端播放、配置读取等），同样给出逻辑与文件位置。
- **文件:行号**：均为仓库内相对路径，便于直接跳转核对；重构后以函数名搜索为准。
- **大白话**：每个 `##` 模块标题下的一行生活化解释；`通俗导读` 把整个项目讲成一个"小团队"。

---

## 阅读指南：两种读者怎么用这份文档

### 给不懂技术的读者：三步看懂

1. **先把它当成一个"小团队"**（见下一节「通俗导读」）：桌面窗口是前台，后端是办公室管家，大模型是"嘴和脑子"，KataGo 是围棋顾问，窥屏脚本是眼睛，语音服务是嗓子，数据库是档案柜。
2. **想知道某个文件/模块在干嘛**：直接看正文里每个标题下的 `> 大白话：……`，或者查后面的「模块速查表」。例如：
   - `state.py` → 棋局进度本与"悔棋照片"
   - `memory.py` → 长期记忆仓库
   - `tts.py` → 把文字变成声音的"播音员"
3. **看到技术条目别慌**：例如
   - 标题 `GameState.make_snapshot【常】`：这是一件叫"做快照"的具体工作；【常】表示常规做法，【创新】表示项目自己设计的做法。
   - `backend/app/state.py:66-81`：这件事写在哪个文件的哪几行，相当于"页码"，可以跳过。
   - 下面的圆点段落：它具体怎么做（技术细节，可跳过）。
   - `备注`：为什么这么做、要注意什么（相当于"工作交接备注"，可挑着看）。

**一条技术条目翻译成人话的示例：**

> `GameState.make_snapshot【常】`
> - 文件：`backend/app/state.py:66-81`
> - 逻辑：在玩家落子前深拷贝棋盘、落子记录和记忆日志，供"俗手回档"用；一些备注类的记账故意不拷贝，由回档逻辑按手数裁剪。
> - **人话翻译**：怕这一步走错没法后悔，所以每走一步之前先拍一张"局面照片"；退回哪一步，就恢复到那张照片。照片只保存棋局本身，不保存旁边的笔记。

### 给懂技术的人：四层信息

本清单每个方法条目统一为：**标题（方法名 + 创新/常规标记）→ 代码位置 → 核心逻辑 → 备注**。
`通俗导读` 与 `模块速查表` 是索引，不会改变技术细节；遇到"这个模块为什么存在"的问题时可以先查速查表定位，再读对应条目。
文中的"门控/阈值/滞回/降级"等词在术语表里有简短定义；具体常量、公式以代码和条目正文为准。

---

## 通俗导读：用生活化的话看懂整个项目

### 一句话认识这个项目

**Azure · 桌宠围棋助手**是一个住在 Windows 桌面上的虚拟伙伴：她会陪你下围棋、点评每一手、聊天、陪你玩桌游《深海科考》、帮你把课表和待办排进日历、提醒你做事；她还会悄悄记得你们聊过什么、下过多少盘棋，并且有三个不同性格的助手（Azure / Bordeaux / Snowink）可以选。

### 它是一个"小团队"，每个成员负责什么

| 角色 | 日常说法 | 在项目里对应什么 | 你能感知到 |
| --- | --- | --- | --- |
| 前台 / 展厅 | 你看到的窗口、棋盘、气泡、按钮 | 前端客户端（Godot 程序，`game/`） | 桌面宠物、围棋窗口、桌游、设置面板、动画与主题 |
| 后台管家团队 | 记规则、查记忆、排日程、决定下一步做什么的办公室 | 后端服务（Python，`backend/app/`） | 棋局判定、AI 回复内容、日程、记忆、复盘报告 |
| 语言大脑 | 负责"把话说得像人"的写手 | 大模型 LLM（本地 Qwen 或云端 API） | 她的聊天、棋评、讲解和安慰 |
| 围棋顾问 | 棋力很高但不负责说话的专家 | KataGo 引擎服务 | 胜率、目差、推荐落点、后续变化图 |
| 眼睛 | 看你在干嘛、识别屏幕文字 | 窥屏与资料扫描脚本（`peek/`，OCR + VLM） | 桌宠主动搭话、扫描课表/公告图片 |
| 嗓子 | 把文字读出来 | 语音合成 TTS（本地 CosyVoice 或云端 API） | 她会用语音说话、聊天和点评 |
| 档案柜 | 记住以前的事 | 一组 SQLite 数据库文件（记忆、画像、棋谱、日程等） | 她记得你下过多少盘、聊过的偏好 |
| 电工 / 启动器 | 开机时把大家叫起来、按需关掉 | `dev_local.ps1` / `dev_api.ps1` / 打包脚本 | 一键启动本地版或 API 版服务 |

### 一次"落子—点评"是怎么发生的（不懂技术版）

1. 你在棋盘上点了一个位置，前台窗口把这一步发给后台管家。
2. 后台先让围棋顾问 KataGo 看一看：现在谁领先、下哪里好、有哪些后续变化。
3. 管家翻翻你们之前的记忆、你的棋风画像和当前情绪，决定这次用什么语气、要不要讲一个定式。
4. 如果需要说话，管家把"她的性格 + 现在的局面 + 记忆提示"整理成一段说明，交给语言大脑（大模型）。
5. 语言大脑写出一句点评；管家检查一下有没有说错事实、有没有把内部指令念出来，再交给前台。
6. 前台把文字显示成气泡，同时让嗓子（语音合成）读出来；棋局、复盘和记忆被存进档案柜。
7. 你觉得这手没下好？可以点"俗手回档"退回到落子前——因为每步之前都拍过"局面照片"。

### 一次"普通聊天"是怎么发生的

1. 你在桌宠右键聊天框里说一句话，前台发给后台。
2. 后台顺手判断：这是在聊日常，还是在问棋？需不需要翻长期记忆、查日程/知识、或联想到以前的事？
3. 管家把相关记忆（但不能把隐私或别人的事乱拿出来）和当前时间、心情整理成背景材料，交给语言大脑。
4. 语言大脑按她的性格生成回复；如果开启了流式输出，文字会一个字一个字蹦出来；随后语音（或预制情绪音）播放。
5. 聊天里提到的"明天下午提醒我交作业"会被另一条后台流水线识别成待办，帮你排进日程；聊到的偏好会慢慢写进记忆和审美小本本。

### 它有哪些主要本领（功能地图）

| 本领 | 用大白话说 |
| --- | --- |
| 围棋陪练 | 你下棋她点评；会按你的水平调整难度，偶尔故意走次优解让棋更有"人味"；可以退回到某一步重下；整盘棋能导出棋谱、做分段复盘。 |
| 棋风画像 | 从你下过的棋里慢慢看出你的习惯（爱进攻还是求稳、喜欢占角还是扩张），点评时更懂你。 |
| 定式导学 | 你走出常见定式时，她会像老师一样弹出卡片讲解；会不会讲由频率、你的水平、当前心情和"刚讲过没"共同决定。 |
| 情绪与人格化 | 她有开心/平静/低落等情绪，而且情绪会慢慢消退、会受你影响；语气、表情、语音音高甚至选点风格都会跟着变。 |
| 长期记忆 | 记得你们聊过什么、一起下过多少盘；会合并重复、忘掉过旧的，也会从一件事联想到另一件事；"回忆链"让她像人一样突然想起旧事。 |
| 陪伴与窥屏 | 你切去别的窗口时，她会"看"一眼屏幕（识别文字与画面），在你忙时不打扰，在合适时搭话或递一句关心。 |
| 桌游《深海科考》 | 内置一个轻松的文字桌游，可和三位助手一起玩/讨论，也会把过程写进记忆。 |
| 日程管理 | 丢给她一张课表截图或一段文字，她能提取时间地点、提醒你到点做事，并按你的实际完成情况自动调整之后的安排。 |
| 资料箱与共享网页 | 把资料图片/文档丢进指定文件夹，她扫描整理；日程会导出到一个可分享的网页，还能看你留的言。 |
| 本地版 / API 版 | 本地版把"大脑/嗓子/眼睛"都养在自己电脑里（需要较好显卡/内存）；API 版把它们换成云端服务，开箱更省硬件，而记忆向量和屏幕文字识别这类轻量部分仍保留在本地。 |

### 项目的创新点主要在解决什么

（详细的技术写法在各条目的【创新】里，这里先给非技术读者一个总印象。）

- **让情绪像真的在流动，而不是随机开关**：情绪分三档并带"防抖"（快到边界时不来回跳），会慢慢消退、带余温，还会影响说话语气、表情和选点。对应 `emotion.py`、`persona.py`、`agent.py`。
- **让记忆像人脑一样分层**：有按关键词和语义找的长期记忆、有按"谁/哪里/发生了什么/什么感受"拆开的情景记忆、有词与词之间的联想网络，还有回忆链和"做梦式"整理遗忘。对应 `memory.py`、`element_memory.py`、`association.py`、`recall_chain.py`。
- **让 AI 说话有分寸、有依据**：用多阶段提示词把"人设 + 阶段任务 + 记忆 + 盘面"分层组装；会核对"你昨天吃了什么"这类没证据的个人事实，避免瞎编；还会慢慢学你的审美偏好。对应 `prompts.py`、`prompt_chains.py`、`personal_facts.py`、`aesthetics.py`。
- **让围棋教学不打扰对局**：定式讲解有五道门（资格、概率、冷却、水平/心情微调等）控制时机；难度在有限范围内自适应；有俗手回档和全盘分段复盘。对应 `joseki_gate.py`、`adaptive.py`、`agent.py`、`full_review.py`。
- **让日程规划像私人助理**：能从聊天/图片里提取日程，用 EWMA 学习你实际耗时、用"机会约束"给任务留安全余量，再自动重排未来安排。对应 `schedule.py`、`schedule_learning.py`、`auto_plan.py`。
- **同一套代码两种运行方式**：本地模型版和云端 API 版共用同一份客户端与后端逻辑，只通过配置切换，并在 API 版里保留轻量的本地 embedding/OCR。对应 `game/config.json`、`game/config.api.json`、`dev_local.ps1`、`dev_api.ps1`。

---

## 术语表（说人话）

| 术语 | 一句话解释 | 在本项目里指什么 |
| --- | --- | --- |
| 前端 / 客户端 | 用户直接看到的界面部分 | Godot 写的桌面宠物、棋盘窗口、按钮和动画 |
| 后端 / 服务端 | 在幕后算逻辑、存数据、调模型的部分 | Python FastAPI 服务，默认端口 8000/8001/8002 |
| API | 程序之间打招呼、递数据的接口约定 | 前端调后端的 `/api/...` 接口；也指云端大模型服务 |
| 本地模型 / 云端 API | 前者是模型跑在自己电脑，后者是租用别人服务器的模型 | 本地版用 llama-server/CosyVoice 等；API 版用 DeepSeek/OpenAI 兼容接口 |
| LLM（大语言模型） | 能读懂并生成自然语言的 AI 模型 | 负责她的聊天、棋评、讲解文字 |
| 提示词 / System Prompt | 给大模型看的"工作说明 + 角色设定 + 背景材料" | 决定她是 Azure 还是 Bordeaux、用什么语气、记住哪些事 |
| Token | 模型计费/计算时的文字小单位，也是流式输出的小碎片 | `stream_tokens` 打开时文字逐块显示 |
| Embedding（向量） | 把一句话变成一串数字，意思越近数字越像 | 长期记忆按"意思相近"搜索时用；本地版用 GGUF 小模型，API 版也可调云端 |
| 余弦相似度 | 用两个数字串的夹角判断它们像不像（越接近 1 越像） | 记忆检索打分、语义去重 |
| 词法 / 关键词检索 | 按字面词是否出现来找内容 | 记忆搜索的"字面通道" |
| 混合检索 | 关键词找 + 向量语义找，再合并排序 | `memory.py` 的长期记忆召回 |
| OCR | 从图片里把文字认出来 | 窥屏和资料扫描认屏幕/课表文字；本地版用 RapidOCR/PaddleOCR |
| VLM（视觉语言模型） | 能看图并回答问题的多模态模型 | 窥屏描述画面、资料图片理解；API 版换成云端视觉接口 |
| TTS | 文字转语音（播音员） | 本地 CosyVoice 或云端语音 API；`tts.py` 统一调度 |
| 音色 / voice | 说话的声音样式 | Azure/Bordeaux/Snowink 各自配置或预制情绪音 |
| KataGo | 开源围棋 AI 引擎 | 通过 `katago_service` 提供胜率、推荐点、后续变化分析 |
| 胜率 / 目差 | 谁更可能赢、大概领先多少目 | 棋盘分析结果，用于点评、难度和形势展示 |
| PV / 预测线 | 引擎给出的"接下来可能这样下"的一串变化 | `pv_lines.py` 提取 A/B/C 几条线，情绪偏航时从里面挑 |
| 定式 | 围棋里常见的开局固定走法组合 | `joseki.py` 识别，`joseki_gate.py` 决定讲不讲 |
| 俗手回档 | 对局中把某一手撤销重下 | `GameState.make_snapshot` 拍快照、`undo` 恢复 |
| 门控 / Gate | 用若干条件共同决定"这件事要不要发生" | 如定式提示频率、回忆链触发、窥屏时机 |
| 阈值 / 滞回 | 过线才切换；滞回是跨线时多留一点间隔防抖 | 情绪分带不来回闪、自适应难度不乱跳 |
| 降级 / 兜底 | 主方案失败时换一个简单可靠的退路 | 语音失败换系统音、LLM 超时换短请求、云端失败可回退系统兜底 |
| 缓存 | 把算过/拿过的结果先存着，下次直接用 | 语音音频、embedding 文本、健康检查结果缓存 |
| 数据库 / SQLite | 一个存在本地文件里的小型表格数据库 | 记忆、画像、棋谱、日程、生命时间线等档案柜 |
| 环境变量 | 操作系统层面传给程序的键值设置，常放密钥 | `AZURE_LLM_API_KEY` 等，优先于配置文件以保护 Key |
| REST / WebSocket | 两种程序通信方式：一问一答 / 保持连线持续推送 | 普通请求走 REST；棋局事件、流式文字走 WebSocket |
| JSON | 像"带字段名的清单"一样的文本数据格式 | 配置文件、接口返回数据都用它 |
| 状态机 | 用有限几个状态和切换条件来描述流程 | 引擎预热/就绪/断开、助手忙碌/空闲等 |
| 并发 / 锁 / 槽位 | 同时只能有一个任务用某个资源，避免打架 | 大模型一次只生成一条，其他请求排队 |
| EWMA | 指数加权移动平均：新的数据权重大、旧数据慢慢淡出 | 学你实际做任务要多久、调整后续排程 |
| 机会约束 | 不追求 100% 准，而是保证大概率能按时完成 | 排任务时按"平均耗时 + 安全余量"预留时间 |
| FP-Growth / DBSCAN | 两种常见算法：找常一起出现的组合 / 把相似点自动聚成堆 | 词联想挖掘 / 情景记忆聚类 |
| 守护线程 / 看护循环 | 后台定期检查某项服务还活着没的小工 | LLM 掉线看护、提醒循环、VLM 预热 |

---

## 模块速查表（每个模块在干嘛）

> 详细条目在正文对应标题下；每个模块标题下也重复了一句 `> 大白话：……`，方便就地阅读。这一张表给想先"看全局"的读者。

### 第一部分 · 后端核心（陪练与记忆的大脑零件）

| 模块 | 一句话大白话 |
| --- | --- |
| `state.py` | 棋局进度本 + 悔棋快照；重开一局不会忘掉长期记忆 |
| `board.py` | 围棋棋盘规则的裁判：气、提子、禁入点、打劫 |
| `decay.py` | 旧事淡化时间表：越久以前的提示说得越含糊 |
| `emotion.py` | 情绪天气系统：分档、防抖、消退，并驱动表情和语气 |
| `engine.py` | 连接 KataGo 棋力顾问的管道，取回胜率与推荐点 |
| `persona.py` | 关系感与说话分寸：熟悉程度、情绪余温、没聊完的问题 |
| `aesthetics.py` | 审美小本本：从聊天里学你喜欢什么，并审查回复品味 |
| `memory.py` | 长期记忆仓库：写入、去重、混合检索、情景整理与淘汰 |
| `association.py` | 词语联想网：常一起出现的词连成线，帮助触景生情 |
| `element_memory.py` | 细粒度情感记忆：实体—感受图、聚类、按情绪线索找回 |
| `memory_service.py` | 记忆总管：什么时候记、捞哪些记忆放进提示词 |
| `recall_chain.py` | 回忆链：聊着天突然想起旧事，但有五道门防没完没了 |
| `profile_store.py` | 玩家画像的数据库存取与异常兜底 |
| `game_store.py` | 棋谱档案柜：存棋局、查棋局、示例棋局 |
| `knowledge.py` | 查不懂的知识并整理成记忆卡片；没配置就不联网 |
| `personal_facts.py` | 事实核对员：没证据的"你昨天吃了啥"不瞎编 |
| `events.py` | 事件消息总线：把棋局、心情、语音等消息递给前端 |
| `life.py` | 生命时间线：跨天记录作息、关系、日程与互动反馈 |
| `adaptive.py` | 自适应难度：按表现小幅调节，不忽难忽易 |
| `joseki_gate.py` | 定式讲解开关门：频率、水平、心情、冷却一起决定讲不讲 |
| `joseki_progress.py` | 定式学习进度本：避免同一条反复讲 |
| `pv_lines.py` | 预测线挑选：从引擎结果里选几条后续变化备用 |
| `coords.py` | 围棋坐标翻译：A1/T19 与程序 (x,y) 互转 |
| `estimate.py` | 地盘估算：猜双方大致围了多少目 |
| `tools.py` | 助手的发言小工具：查盘、查定式、复算胜率 |
| `actions.py` | 清理模型输出里的内部动作/代码，避免念出来 |
| `event_log.py` | 事件小账本，供调试和回放 |
| `lanes.py` | 任务车道计时统计，防止互相堵车 |
| `joseki.py` | 定式字典：旋转/镜像匹配棋盘，认出当前定式 |
| `profile.py` | 棋风画像算法：从多盘棋提取并融合你的下棋习惯 |
| `agent.py` | 围棋陪练主脑：分析、选点、偏航、定式、存档一条龙 |
| `agent_graph.py` | 流程总导演：决定这一步先查什么、再说什么 |

### 第二部分 · 后端功能（管家的日常业务）

| 模块 | 一句话大白话 |
| --- | --- |
| `main.py` | 后端总入口：启动服务、开放接口、分发棋局/聊天/日程/桌游请求 |
| `config.py` | 配置读取与防呆：读文件、纠脏值、隔离三位助手 |
| `llm_chain.py` | 大模型连接器：组装请求、流式接收、清理"思考段" |
| `llm.py` | 大模型调度：控制字数/时间预算、排队与失败降级 |
| `prompt_chains.py` | 提示词流水线：按阶段拼装人设、规则、记忆和盘面 |
| `prompts.py` | 人设与话术库：三位助手的性格、话术、记忆/时间注入段 |
| `speech_text.py` | 语音稿清洗：去符号、分短句，读起来更顺 |
| `tts.py` | 语音总管：本地/云端语音合成调度、缓存与兜底 |
| `tts_aliyun.py` | 阿里云语音合成通道（WebSocket） |
| `schedule.py` | 日程解析：从图片/文字里抽出时间和事项并统一格式 |
| `schedule_chat.py` | 聊天里顺手记日程、取消日程 |
| `schedule_facts.py` | 时间事实核对："后天"换算成具体日期并检查 |
| `schedule_learning.py` | 日程学习：统计实际耗时与拖延，改进以后排程 |
| `auto_plan.py` | 自动排程器：按截止时间、优先级和余量把任务排进空档 |
| `exam_plan.py` | 考试复习规划：拆成几次复习并留考前余量 |
| `schedule_export.py` | 导出共享日程网页所需的数据与留言板 |
| `boardgame.py` | 桌游《深海科考》规则判定、决策与群聊记忆 |
| `chat_desire.py` | 聊天欲望路由：用规则决定说不说、说多长、什么方向 |
| `status_card.py` | 三位助手的公开标签文案 |
| `cross_assistant.py` | 让助手知道另一位助手的近况（只读、有限度） |
| `file_service.py` | 资料箱管家：扫描文件夹并调度 OCR/VLM 提取信息 |
| `sgf.py` | 标准围棋棋谱 .sgf 的导入导出 |
| `full_review.py` | 长棋局切段复盘再汇总 |

### 第三部分 · 前端与服务层（用户看得到的外壳与技术工人）

| 模块组 | 一句话大白话 |
| --- | --- |
| `game/scripts/app` | 启动画面、助手选择、桌宠窗口、右键菜单与聊天/窥屏调度 |
| `game/scripts/core` 与 `net` | 读配置、坐标/棋谱小工具、和后端收发消息与排队 |
| `game/scripts/services` | 声音播放：语音、嘴型配对、落子音效 |
| `game/scripts/ui` | 主界面与视觉：棋盘、聊天栏、复盘报告、定式卡、主题、虚拟形象、动画 |
| `game/scripts/minigame` | 桌游小游戏界面与桌游内对话/交互 |
| `peek/` | 眼睛：截屏、识别屏幕文字、理解画面、扫描资料图片 |
| `tools/` 与 `katago_service/` | 外围工具：本地模型启动、定式提取、网页发布、KataGo 独立服务 |
| `site/` 与 `dev_local.ps1` | 共享日程网页 + 本地版一键启动脚本（API 版用 `dev_api.ps1`） |

---

## 0. v6.0.5 新增与修复的实现（API 版）

### API 版配置与启动编排【常】
- 文件：`game/config.api.json`、`dev_api.ps1`、`game/scripts/core/AzureConfig.gd`（`load_config` / `save` / `vlm_key_effective`）
- 逻辑：新增 API 配置模板：`llm_base_url=https://api.deepseek.com/v1` + `llm_api_key`、`tts_mode=openai` 且
  `tts_local_base_url=""`、`vlm_base_url=https://api.openai.com/v1` + `vlm_api_model` + `vlm_api_key` +
  `vlm_auto_start=false` + `vlm_local_fallback=false`；按用户口径 **embedding（`embed_mode=local`）与 OCR（`ocr_mode=local`）保留本地**（硬件压力小）。
  `dev_api.ps1` 只起 KataGo（可选）+ 三个后端（`AZURE_CONFIG=game\config.api.json`），客户端用
  `AZURE_GAME_CONFIG` 读取同一份配置；本地版 `game/config.json` + `dev_local.ps1` 完全不变。
- 备注：`AzureConfig.vlm_key_effective()` 让环境变量 `AZURE_VLM_API_KEY` 优先于配置文件，避免 Key 进仓库/安装包。

### 后端配置补齐与环境变量优先【常/修 bug】
- 文件：`backend/app/config.py`（`__init__` 新增 vlm 字段；`_apply` 中 `_env` 辅助与字段读取）
- 逻辑：修此前 **config.py 从未读取 `vlm_*`** 的缺陷（`file_service.ensure_vlm` 永远把云端地址当成空、尝试拉起本地
  llama-server）。新增 `vlm_api_key` / `vlm_api_model` / `vlm_local_fallback` / `ocr_mode` / `vlm_timeout_sec`；
  LLM / embedding / TTS / 阿里云 / VLM / KataGo 的 base_url、model、key/token 均支持 `AZURE_*` 环境变量覆盖（环境变量非空时优先），
  使 API 版可以把密钥放在进程环境而不写文件。

### 云端 VLM 与 API 读屏 OCR【常】
- 文件：`peek/azure_peek.py`（`run_vlm_api`、`OCR_PROMPT`、`main`）、`peek/azure_files.py`（`_image_text`、`_wait_vlm`、`parse_args`）
- 逻辑：`run_vlm_api` 新增 `api_key`（有值时带 `Authorization: Bearer`）与 `model`（空时回落 `"vlm"` 兼容本机 llama-server）；
  `--ocr-mode api` 时不再加载本地 RapidOCR/PaddleOCR，而是用 `OCR_PROMPT` 调云端 VLM 逐行读屏文字；
  `--no-local-fallback` 时云端失败不回退 `llama_cpp` CPU；外部/云端 VLM 跳过本地 `/models` 预热等待（`--vlm-wait 0`）；
  `azure_files.py` 把 `--vlm-key/--vlm-model/--ocr-mode/--no-local-fallback` 贯通到图片提取。

### 客户端设置面板与窥屏子进程透传【常】
- 文件：`game/scripts/ui/Main.gd`（设置面板 `le_vlm_key` / `le_vlm_model`、`_apply_setup`、`_start_peek`）、
  `game/scripts/app/PetShell.gd`（`_start_peek`）
- 逻辑：设置面板新增「VLM API Key / API 模型 id」并提示云端截图会上传；填了外部/云端 `vlm_base_url` 时自动
  `vlm_auto_start=false`、`vlm_local_fallback=false`；`_start_peek` 透传 `--vlm-key/--vlm-model/--no-local-fallback/--ocr-mode`。

### 云端 embedding 批量入口【优化】
- 文件：`backend/app/memory_service.py`（`_make_http_provider.embed_many`）
- 逻辑：`embed_mode=http` 时给 `EmbedProvider` 注入 `batch_fn=embed_many`，使用 `OpenAIEmbeddings.embed_documents`
  按 `embed_batch_size` 整批请求（此前逐条 `embed_query`，云端网络往返会被放大 N 倍）。

### 云端 LLM 健康检查【常/优化】
- 文件：`backend/app/main.py`（`create_app._llm_alive`）
- 逻辑：本机地址仍只做 TCP 探活（避免请求 `/v1/models` 抢单槽位）；非回环云端地址改为带 `Authorization` 的
  轻量 `GET /models`（2s 超时、15s 缓存），401/403 判不可用，404 视为服务可达。

### v6.0.5 新增测试【常】
- 文件：`backend/tests/test_api_mode.py`、`game/tests/test_config.gd`
- 逻辑：覆盖 API 模板合法性（重型走云端、embedding/OCR 保留本地）、`AZURE_*` 环境变量优先级、脏值回落、
  `run_vlm_api` 的 Authorization/model payload、`file_service.scan_files` 参数拼装、HTTP embedding 批量、CLI 参数解析、
  GDScript 新字段读写/回写/环境变量优先。

---

# 第一部分 · 后端核心模块

> **【大白话 · 第一部分】** 这一部分是陪练与记忆的"大脑内部零件"：棋局怎么记、规则怎么判、情绪怎么流动、记忆怎么存和找、定式怎么认、画像怎么攒、每一步由谁来决定。不懂技术的读者只需看每个文件标题下的"大白话"一句，知道每个零件负责什么即可；懂技术的读者继续看下面的方法条目。

# 全项目实现方法清单 · backend 核心模块

> 范围：`backend/app` 下 32 个核心模块。判定依据：`INNOVATION.md`、代码注释、`README/TECHNICAL`。
> 标记：【创新】= 仓库明确主张/自研的机制（多基于论文做工程改造，注明创新点）；【常】= 常规工程实现。
> 每条格式：文件:行号 / 逻辑 / 备注。

## state.py

> 大白话：棋局进度本和"悔棋照片"：记住下到哪、每手备注、哪里下亏了，随时能退回之前某步。
### GameState.make_snapshot【常】
- `backend/app/state.py:66-81`
- 在玩家落子前深拷贝可恢复状态：`board.clone()`、`moves`、`move_seq`、`memory_log`、`joseki_log`、`joseki_counted/dropped`、`player_ranks`。`move_notes/losses` 故意不入快照，由 `agent.undo` 按 `move_no` 裁剪。
- 备注：俗手回档的唯一还原点；字段集合与 `undo` 强绑定。
### GameState.payload【常】
- `backend/app/state.py:90-104`
- 输出前端权威快照：`stones`（`board.stones_list(last_played_xy())` 给最近一手打 `last`）、`move_count`、`move_seq`、`bad_moves`、`allow_pass`。
- 备注：热路径，不放内部字段、不做耗时计算；改字段即改 WS 契约。
### GameState.log_memory / record_bad_move【常】
- `backend/app/state.py:106-130`
- `log_memory` 追加 `{tag(E|A), move_no, text}`，单条截断 80 字，滚动保留最近 18 条（`pop(0)` 淘汰）；`record_bad_move` 追加 `{turn_index, move_no, gtp, reason}`，滚动保留最近 3 条。
- 备注：`memory_log` 是思考前回忆的滚动摘要；`bad_moves` 只服务右侧「俗手回档」候选，`turn_index` 指向 `snapshots` 下标。
### GameState.note_move / record_loss【常】
- `backend/app/state.py:132-157`
- `note_move` 纯追加 `{move_no, kind(aim|review), side(E|A), text}`，不截断；`record_loss` 只有胜率损失 `drop = winrate_before - after_black_wr > 0.10` 才入 `losses`（不截断），`drop==0` 的「只掉名次不掉胜率」不入账。
- 备注：逐手存档与亏损账是复盘闭环的原始数据源，悔棋时按 `move_no <= len(moves)` 裁剪。
### GameState.reset / add_move / last_played_xy【常】
- `backend/app/state.py:57-64,83-88,159-181`
- `add_move` 保证 `moves` 与 `move_seq` 同步追加；`last_played_xy` 从 `move_seq` 末尾向前跳过 `pass` 取坐标；`reset` 清空所有局内字段但保留长期记忆/情绪/画像/日程（“重开一局≠忘掉这个人”）。
- 备注：`coords`、前端、`board_summary` 都按 `move_seq` 下标对齐手数。

## board.py

> 大白话：围棋规则裁判：数气、提子、判断禁入点和打劫，保证棋盘判定不出错。
### GoBoard._group_and_liberties【常】
- `backend/app/board.py:57-79`
- 从 `(x,y)` 用栈做四邻 DFS，返回整块同色坐标 `group` 与气数计数 `libs`（共享气只数一次：遇 `EMPTY` 即 +1）。斜向不计连，复杂度 O(块大小)，只读。
- 备注：气/提子/自杀判定共用的唯一底层。
### GoBoard.play【常】
- `backend/app/board.py:81-116`
- 顺序即规则：① 越界/已有子/`ko_point` 直接拒绝；② 先放子，四邻敌块 `libs==0` 的整块提掉；③ 己方块无气且未提子→撤子判自杀；④ 仅当「提 1 子 + 己方单子 + 仅 1 气」时置 `ko_point=captured[0]`，否则清空 `KO_NONE`。返回 `{ok, captured, err}`。
- 备注：`captured` 供前端提子动画。
### GoBoard.is_legal / clone【常】
- `backend/app/board.py:118-141`
- `is_legal` 在 `clone()` 的副本上跑一次完整 `play`，保证「判定与真实落子同一段代码」不漂移；`clone` 逐列复制 `grid` 与 `ko_point`，不带任何棋谱/统计。
- 备注：微秒级克隆换一致性；`review_snapshot`、`board_query` 也复用 `clone`。
### GoBoard.stones_list / count / pass_move【常】
- `backend/app/board.py:127-166`
- `stones_list(last_point)` 以 y 外 x 内遍历非空点输出 `{x,y,c,last?}`；`count` 统计黑白子数；`pass_move` 仅清空 `ko_point`。
- 备注：`stones_list` 直接进 `GameState.payload`。

## decay.py

> 大白话：旧事淡化时间表：越久以前发生的事，在用的时候说得越含糊，避免 AI 老翻旧账。
### level【常】
- `backend/app/decay.py:47-61`
- 纯函数：`d = now_move_no - event_move_no`，`DECAY_SPAN=[1,3,6]` 累计上界 → 档 1(d≤1)/档 2(d≤3)/档 3(d≤6)/档 4(d≤12)，超过 12 返回哨兵 `DECAY_DROPPED=0`；脏值或 `d<0`（悔棋后手数回缩）也返回 0，不抛异常。
- 备注：权重只决定「淡化持续多少步」，淡化程度固定 4 档；悔棋期间旧事件暂时隐身、重走后恢复。
### bad_move_phrase / corner_word【常】
- `backend/app/decay.py:64-112`
- 四档信息量递减模板：档 1「第 n 手，影响了 X 导致 Y」、档 2「第 n 手，目前因为那一步 X」、档 3 只报事实「第 n 手下错一手」、档 4 只留方位「在左上/右上/左下/右下下错过一手」（不带「角」字）。缺数据逐档降级；`corner_word` 以 `mid=9` 做象限判定，`x==9` 或 `y==9` 正行列返回空串即不说方位。
- 备注：`subject="我"` 时档 1 追加「我要进行微量的情绪平衡来调整」；`subject="你"` 供 `player_bad` 事件。

## emotion.py

> 大白话：情绪天气系统：开心/平静/低落等情绪会分档、防抖、慢慢消退，并影响表情、语气和语音音高。
### EmotionModel._band / _region_of（三维分带滞回）【创新】
- `backend/app/emotion.py:345-378`（常量 21-30）
- 每维三带（`BAND_LO=1/3`、`BAND_HI=2/3`），`region = band(v)*9 + band(c)*3 + band(a)` → 27 区域（索引表 `REGIONS` 53-93 给 morphs/filler/pitch/burst）。分带带滞回 `HYST=0.035`：相邻跨带须越过边界 `edge±HYST` 才切换，一次跨两带直接接受。
- 创新点：滞回让情绪值贴边界时表情不来回闪，区域索引直接驱动头像持续层/一次性 burst、语气词与 TTS 音高。
### _decay（双速懒衰减 + 粘性）【创新】
- `backend/app/emotion.py:324-343`
- 懒结算：`dt` 内 `k_fast=exp(-dt/150)`（arousal，快变量 150s）、`k_slow=exp(-dt/1800)`（valence/curiosity，慢变量 30min），`v += (baseline-v)*(1-k_slow)`、`a += (baseline-a)*(1-k_fast)`。事件后 `EMOTION_STICKY_SEC=20s` 粘性窗口内不衰减（`now < _hold_until_ms` 直接返回）；不衰减到每帧路径。
- 创新点：把「刚被夸完有余温但已不激动」建成快慢两个闭式时间常数 + 粘性，而非单一半衰期。
### apply_delta / apply_event / EVENT_DELTAS【常】
- `backend/app/emotion.py:96-124,255-272`
- `apply_event(ev, scale)` 查 25 条本地事件增量表（如 `player_bad=(-0.09,0.05,0.10)`、`patted=(0.12,-0.02,0.10)`、`jealous=(-0.07,0.10,0.10)`），乘 `scale * event_scale` 后走 `apply_delta`；单次增量先夹 `±DELTA_MAX=0.4`，总量夹 `[0,1]`，并刷新粘性截止时刻。`event_scale` 夹 `[0.5,2.0]`，三助手各有 `baseline/event_scale`（36-40，Azure 含蓄、Bordeaux 1.25 倍、Snowink 0.95 倍）。
- 备注：增量表刻意偏小，避免情绪跳变；`BASELINE=(0.58,0.55,0.30)` 是唯一数字来源。
### carry / reset / parse_delta / think_hint【常】
- `backend/app/emotion.py:238-315`
- `carry(mood, keep=0.5)`：新局三维 `b + (x-b)*keep`，把上一局余温带进新局；`reset` 直接回基线不走滞回；`parse_delta` 用正则 `[[mood:v,c,a]]`（兼容全角冒号/逗号）解析 LLM 增量；`think_hint` 按 arousal/curiosity 分带给思考风格半句。
- 备注：`parse_delta` 是 `EmotionModel` 与 `LLMClient.mood_delta` 结构化输出的回退路径。

## engine.py

> 大白话：连接 KataGo 围棋顾问的管道：把棋盘送去分析，拿回胜率、推荐点和后续变化，掉线会重试。
### KataGoEngine.start / 状态机（warming/ready/dead）【常】
- `backend/app/engine.py:104-141`（`_health_state` 36-47，`_record_error/_fail` 156-174）
- 轮询 `GET /health`：只认 `state` 字段（`warming` 继续按 `READY_POLL_SEC=1s` 轮询，总预算 `READY_TIMEOUT_MS=180000ms`；`ready` 成功；`dead` 置 `_dead`）；连接/超时置死，响应形状异常只记错不判死。`_record_error` 只更新 `last_error`，`_fail` 才置 `_dead=True`。
- 备注：服务化后本类只是 HTTP 客户端；503 预热/401/超时属可恢复错误，不判死。
### KataGoEngine.analyze（重试 1 次 + 深度覆盖）【常】
- `backend/app/engine.py:189-234`（`_resolve_visits` 50-64）
- 请求体固定 `rules=chinese`、`komi=7.5`、19 路、`includeOwnership=True`；`maxVisits = _resolve_visits(max_visits, self.max_visits)`（单次覆盖，非数值/≤0 静默回退，绝不抛）。连接/超时在本次调用内重试 1 次（不产生两次缓存写入）；`httpx.TransportError` 置 `_dead=True`，超时与 HTTP 状态码不置死；失败统一返回 `{"error": 文案}`。
- 备注：预测线 A/B/C 复用既有 `moveInfos` 零额外调用；只有「玩家落子后局面」那次按需加深、只增不减。
### KataGoEngine._parse_reply / shutdown【常】
- `backend/app/engine.py:236-261,176-181`
- 200 解析 JSON：若含引擎自报 `error` 只记录；成功则清 `_dead` 与 `_last_error` 实现自愈。非 200 取 `body.error` 或 `HTTP <code>` 记错。`shutdown` 仅关闭 `httpx.AsyncClient`，不杀引擎进程。
- 备注：`agent.py` 靠 `"error" in analysis` 判定失败。

## persona.py

> 大白话：关系感与说话分寸：把你们的熟悉程度、刚刚的情绪余温、还没聊完的问题变成说话方式。
### relationship_stage / relationship_note【常】
- `backend/app/persona.py:29-83`
- 关系分 `score = games_total + min(INTERACTION_CAP=6, interactions_total // 8)`，按门槛 `STAGES`（0 初识 / 3 熟悉 / 10 熟络 / 30 老搭档）取阶段；`relationship_note` 输出语气指令（<3 盘或初识未下棋为空串），熟络/老搭档且配置了 `address_name` 才允许改用昵称。
- 备注：互动加成封顶 6，防止狂点摸头刷满关系。
### mood_after_break（情绪余温半衰）【创新】
- `backend/app/persona.py:88-118`
- 跨局情绪回复：`keep = 0.5 ** (elapsed_hours / MOOD_HALF_LIFE_H=30)`，三维 `x' = base + (x-base)*keep`（clamp 0~1）；刚结束几乎原样、一天约剩 40%、三天基本平静；缺值/非有限数返回 `{}`。
- 创新点：把「上一局余温」按墙钟半衰带入下一局，与 `EmotionModel.carry(keep=0.5)` 配合成跨局情绪残留。
### emotion_language_note / chat_budget【常】
- `backend/app/persona.py:137-178,473-497`
- 保守阈值把情绪翻译成语速/句长指令：`v≤0.38` 低落、`v≥0.70` 明亮、`a≥0.68` 活跃、`a≤0.24` 安静、`c≥0.68 且 v≥0.55` 好奇，最多取 3 条，基线附近返回空串。`chat_budget` 默认 400 tokens，低落/没精力 → 340，`v≥0.70 且 a≥0.55` → 460，`c≥0.68` → 440。
- 备注：关开关时输出空串/400，提示词逐字符不变。
### emotion_policy（情绪→对话动作 softmax）【创新】
- `backend/app/persona.py:190-370`
- 标准化偏离：`z_v=(v-0.58)/0.20`、`z_c=(c-0.55)/0.18`、`z_a=(a-0.30)/0.22`；六个动作 logits：`ask=+z_c, share=+z_v, hold=-z_v, push=+z_a, quiet=-z_a, neutral=0`，softmax 得概率，`excess=(p-p_neutral)/(1-p_neutral)`，仅 `excess≥_POLICY_MARGIN=0.08` 的动作入选，取前 2；若 `hold` 入选则剔除 `ask`（先接住对方）；`ask_budget=min(2, ceil(2*excess_ask))`。
- 创新点：情绪三维不做 if-else 硬分流，而是作为对话动作的对数几率经 softmax 路由（单次 <1ms 的规则版 MoE）。
### update_open_questions / question_fragments / answers_question / same_question【创新】
- `backend/app/persona.py:198-411`
- 状态机维护 `[{q, pressure}]`：玩家已答（话题二元组重合 / 焦点字命中 / 是非问句收到短答 / 明确回避 `_REFUSE_RE`）即移出；未答则 `pressure *= 0.45 + 0.35*excess_ask`，低于 `_REASK_FLOOR=0.18` 淘汰；被换说法重问时 `pressure = min(压力, ask)*0.5`（`_REASK_SATIATION`），新问题仅 `ask≥0.18` 才入账；保留最新 2 条。
- 创新点：以「追问压力」的指数衰减 + 再问减半代替「最多问两次」的硬计数，回带旧问题还占问句预算。
### reply_direction_note【创新】
- `backend/app/persona.py:414-470`
- 由 `emotion_policy` 的 acts + 未答问题压力拼「这句往哪儿说」：`ask` 且预算>0 给问句件数（旧问题占 1 个额度并提示换说法带回一次），`share/hold/push/quiet` 各给一句方向约束，最多 3 条；基线无倾向返回空串。
- 创新点：与 `emotion_language_note`（怎么说）解耦成「往哪儿聊」，压力值统一驱动。
### pick_intent / night_note / adaptive_soft_note【常】
- `backend/app/persona.py:502-578`
- `pick_intent` 以 0.25 概率从 4 个小目标（quiet/curious/focused/playful）抽一个；`night_note` 23:00–5:00 深夜、5–7 点清晨给语气提示；`adaptive_soft_note` 仅在难度降低时给一句「慢一点」的心里话（升高/不变为空串）。
- 备注：每局大多没有小目标，避免刻意扮演。
### library_remark / review_intro / when_phrase【常】
- `backend/app/persona.py:583-691`
- `when_phrase` 按天数分「今天/昨天/前几天/上个月/去年/更早以前」；`library_remark` 只用记录真实字段（手数、`final_black_wr ≥0.62/≥0.45` 分档评语、`summary` 首句）生成 1–2 句回忆；`review_intro` 取 `losses` 中 `drop` 最大一手，`pct=max(1, round(drop*100))` 生成复盘开场。
- 备注：纯本地、零模型调用、不编造棋形。
### is_private_text（窥屏隐私过滤）【常】
- `backend/app/persona.py:697-715`
- 命中 `PRIVATE_MARKERS`（密码/验证码/身份证/银行卡/聊天记录等）或正则手机号 `1[3-9]\d{9}`、邮箱、8 位以上长数字串即判私密；命中后整屏不带标题/OCR/画面描述。
- 备注：语义过滤在 `agent_graph` 窥屏链路，这里只提供共用词表。

## aesthetics.py

> 大白话：审美小本本：从聊天中慢慢记住你喜欢什么棋风与表达，回复跑偏时会重写。
### 状态归一 sanitize / default_state / _clamp【常】
- `backend/app/aesthetics.py:94-99,168-239`
- 八维 `AXES`（mood/craft/structure/gentleness/story/quiet/novelty/liveliness），三助手各有基线（Azure 重意境克制、Bordeaux 偏明快新奇、Snowink 偏温柔安静）。`sanitize`：轴值夹 `[AXIS_MIN=0.15, AXIS_MAX=0.95]`、作品按 `(owner,name)` 去重、`verdict` 夹 `[-1,1]`、`tags` 最多 4、按时间倒序保留 `MAX_WORKS=40`；脏值不抛。
- 备注：失败开放；所有纯规则零 LLM 调用。
### merge_user_evidence（玩家偏好证据抽取）【常】
- `backend/app/aesthetics.py:366-411`
- 扫最近 16 条聊天中 user 消息，三类证据记 `owner="user"`：① `_LIKE_RE` 明确句式「我/自己+喜欢/选…+对象」（过滤「东西/风格」等空泛词）；② 已知作品出现在短答（≤14 字且非问句）中；③ 已知作品 ±24 字窗口情感词（先判负 `_NEG_WORDS` 再判正 `_POS_WORDS`）；`verdict` 归一 -1/0/+1，只记不改变 Azure 轴线。
- 备注：紧接的助手上一句若是偏好题，已知对象直接被记为喜欢。
### learn_from_reply / _apply_axis（审美轴线学习）【创新】
- `backend/app/aesthetics.py:420-497`
- 只从 Azure 自己的回复学习：已知作品情感判断 / 明确选择 / 未知新作品（`_explicit_objects`）→ `_merge_work(owner="azure")`，再 `_apply_axis`：正向 `v ← v + 0.055*(1-v)`、负向 `v ← v - 0.055*v`（`LEARN_RATE=0.055`），结果夹回 [0.15,0.95]；无具体对象时退而对泛化维度词（`TAG_WORDS`）学习。无变化不写库（`events/updated_ts` 只在 learned>0 更新）。
- 创新点：基线固定 + 极小学习率的轴线可发展偏好，玩家证据不污染自身轴线，且同一判断重复出现不重复计数。
### taste_note（审美提示段）【常】
- `backend/app/aesthetics.py:508-590`
- `_axis_phrases`：`v≥0.62` 取高的前 4 个维度名、`v≤0.38` 取低的前 2 个，不暴露数值；拼接自有喜欢/不喜欢、玩家偏好（仅当当前话题涉审美才带），若是偏好问句追加「先说标准再举例、不用热度销量作理由、没接触过直说」；总长截断到 `MAX_NOTE_CHARS=460`。
- 备注：空内容返回空串，提示词逐字符不变。
### needs_taste_retry / retry_prompt / taste_fallback【创新】
- `backend/app/aesthetics.py:603-653`
- 仅在偏好问句时启用：回复去掉 `[[...]]` 后若无 `_TASTE_MARKERS`（意境/留白/笔触等）且命中 `_POPULARITY_MARKERS`（很火/销量/顶流等）或抛作品名或长度 ≤12 → 判不合格触发重答；重答仍不合格用 `taste_fallback` 确定性兜底（按当前 `axes` 高维前 3 拼「我更看重…，对…不太来电」，不硬选作品）。
- 创新点：不是固定模板——兜底与提示随长期审美轴线变化，针对「模型报热门名/反问玩家」的实机反馈。
### strip_echo_question / fit_score【常】
- `backend/app/aesthetics.py:656-683`
- `strip_echo_question`：玩家已有偏好时，正则删句尾「你呢/你最喜欢哪个」类空洞反问（只动句尾、保留句首 ≥6 字，否则原样）；`fit_score`：未知作品返回 `None`，已知作品取标签维度轴值均值（0~1）。
- 备注：`has_known_user` 由 `has_user_preference` 决定。

## memory.py

> 大白话：长期记忆仓库：把聊天和棋局写成记忆，按字面关键词和语义找回来，会去重、归并、淘汰旧条目。
### MemoryStore.write（去重 + 情绪落库 + 淘汰）【常】
- `backend/app/memory.py:447-536`（`_evict` 431-443）
- 单条截 `MAX_TEXT_LEN=200`；`(tag, text)` 相同视为重复：返回既有 id，若旧行已 `superseded` 则重新激活，有 meta/情绪则更新；新行附 `emo_v/emo_a/emo_tag`（由 `memory_semantics.emotion_of_mood` 转二维矩阵，缺失写 -1 不伪造 0）与 `meta.somatic_charge`；向量写 `vectors(mem_id, vec, model, dim)`；超 `MEMORY_MAX_ROWS=2000` 按 `ts,id` 升序淘汰最旧并连带删向量。embedding 调用在锁外，写库失败只打日志返回 `None`。
- 备注：SQLite + 纯 Python 余弦，不引入 numpy/faiss。
### _keywords / cosine / inject_text【常】
- `backend/app/memory.py:207-264`
- `_keywords`：ASCII 取长度≥2 的词、CJK 按二元组（单字退化为单字），过滤 `_QUERY_STOP_TERMS`（玩家/我们/什么/今天等 24 个通用词）；`cosine` 纯 Python，空向量/维数不一致/零范数返回 0.0；`inject_text` 逐条截 `MAX_INJECT_ITEM_CHARS=120`，分隔符「；」也计入 `max_chars` 预算，剩余 ≤1 字即停。
- 备注：避免「玩家最近…」把整库都关键词命中。
### MemoryStore.recall（混合两级检索 + 情绪偏置排序）【创新】
- `backend/app/memory.py:669-786`（依赖 `memory_semantics.blended_rank` / `retention_penalty`）
- 只取 `status='active'` 行；有向量时按余弦排序（与当前 `embed_model` 一致、维度一致，低于 `min_score` 不进），不足 `k` 条时用关键词从尚未命中的行补齐（配了 embed 且查询词≥3 时要求至少命中 2 个不同词）；排序分 `rank = base + 情绪相似度×w + charge×0.10` 再由 `retention_penalty(meta)` 给低巩固旧摘要轻微降权，`w` 随情绪偏离基线由 0.25 升到 0.40，语义差 >0.40 时语义仍主导；给了 mood 时向量命中与关键词补齐合并重排。
- 创新点：向量+关键词混合补齐（无向量旧行不被压掉）；情绪只作加性偏置、永不压过语义；按 model 指纹隔离跨模型向量。
### append_episode_turn / close_episode / _write_episode_summary（情景分割与巩固提升）【创新】
- `backend/app/memory.py:1017-1135`（`_episode_salience` 307-343，常量 38-48）
- 同一 source 的进行中 episode 满足任一即收束：空档 >`EPISODE_GAP_SEC=900s`、轮数≥`EPISODE_MAX_TURNS=6`、摘要+新轮 >`EPISODE_MAX_CHARS=620`、效价跳变 `|v1-v2|≥EPISODE_VALENCE_JUMP=0.30`；每轮 `piece` 截 90/110 字。收束时算巩固分 `salience = 0.55×peak_charge + 0.30×min(1, turns/6) + 0.15×recency`，`≥0.55` 写 `kind='episode_promoted'`，否则 `episode`（召回吃保留惩罚），`tag='episode:<source>'`；`somatic_charge=|v-0.5|+|a-0.5|`。
- 创新点：规则式事件分割 + 巩固分分级（参考 ZifaMem/MaiBot 的 session→episodic 提升），零 LLM 调用；`warm` 高好感注脚只追加在摘要末尾不改写原文。
### supersede / supersede_schedule_item / supersede_schedule_conflicts【常】
- `backend/app/memory.py:852-949`
- `supersede` 把行标 `status='superseded'`、记 `superseded_by/ts/reason`，不物理删除；`supersede_schedule_item` 取消日程时按 `meta.schedule_id` 精确匹配，旧库退化为「标题+开始时刻都在原文」；`supersede_schedule_conflicts` 对同日同标题旧日程失效（`day_key(start_ts)` 相同，排除 `keep_id`），原因分别 `schedule:cancelled/updated`。
- 备注：事实变更走失效标记，召回只取 active；重新安排同 tag+text 会重新激活旧行。
### append_chat / recent_chats【常】
- `backend/app/memory.py:953-1013`
- 原文流水表 `chat_history`：玩家句截 `MAX_CHAT_USER_LEN=240`、回复截 `MAX_CHAT_REPLY_LEN=360`，超 `CHAT_MAX_ROWS=1000` 按时间淘汰最旧；`recent_chats` limit 夹 `[1,200]`，倒序取后反转成正序并解析 mood JSON。
- 备注：与可召回 `memories` 解耦；共享聊天流水也作为个人事实守卫的 user_text 证据来源。
### observe_association_turn / refresh_associations【创新】
- `backend/app/memory.py:563-643`（配套 `association.py`）
- 每轮把去重后的词元素（<2 个不写）追加为一条事务 `memory_assoc_turns`，只保留最近 `ASSOC_MAX_TURNS=300` 轮（按 `id<=max_id-300` 删除）；每 `ASSOC_REFRESH_EVERY=6` 轮用最近 200 条事务重挖关联，upsert 到 `memory_assoc_patterns(items, support, confidence, lift)`，默认门槛 `min_support=3, min_confidence=0.65, lift≥1.05`。
- 创新点：把 FP-Growth 弱偏好关联挖掘放进长期记忆（见 association.py）。

## association.py

> 大白话：词语联想网：统计哪些词经常一起出现，让助手能从一件事自然联想到另一件事。
### tokens_from_text【常】
- `backend/app/association.py:24-55`
- 按 `LEXICON`（约 70 个日常元素：食物/学习/活动）长度降序做子串命中，再加 3 字符以上 ASCII 词，小写去重，截断 `limit=20`；不足 2 个 token 返回 `[]`（无共现）。
- 备注：非分类器，词表外的自由文本不进关联库。
### FP-Growth：_freq_items / _build_tree / _mine_tree / mine【创新】
- `backend/app/association.py:71-193`
- 标准 FP-Growth 纯 Python 实现：两遍扫描统计频次并过滤 `min_support`；按「频次降序、同频按键名」插入共享前缀树，header 维护同项节点链；后序递归构建条件模式基与条件 FP-tree，生成长度 `2..max_len=3` 的频繁项集；`max_items=20` 限制参与挖掘的 token 数，事务 < `min_support` 直接返回 `[]`。
- 创新点：把 FP-Growth 用于陪伴场景的「弱偏好」——只给很小加分，绝不覆盖玩家明确优先级（非典型推荐系统用法）。
### patterns / category_bonus【常】
- `backend/app/association.py:196-270`
- `patterns`：对每个频繁项集尝试「去掉一个元素作后件」，取置信度 `sup/sup(ante)` 最高者；过滤 `confidence≥0.65`、`lift = conf / P(consequent) ≥1.05`、`support≥3`，按 `(-support,-confidence,items)` 排序取 `limit=12`。`category_bonus`：`bonus[item] = max(gain×confidence)`，`gain` 夹 `[0,1.5]` 默认 0.08。
- 备注：默认门槛与 `MemoryStore.refresh_associations` 一致。

## element_memory.py

> 大白话：细粒度的情感记忆：把"谁、在哪、发生什么、什么感受"拆成小卡片连成图，按情绪线索找回并定期整理遗忘。
### extract_elements / classify_clause / _importance【常】
- `backend/app/element_memory.py:88-140,199-238,319-359`
- 规则抽元素：每方按标点切句取 6–80 字短句、双方各最多 4 句、总上限 `MAX_ELEMENTS_PER_TURN=6`（玩家优先）；`classify_clause` 按正则优先级判 preference/plan/feeling/fact；`_importance` 基准 0.40（偏好/计划 0.60、情绪 0.55），命中承诺/考试/deadline → 0.85，强情绪 → 0.62，兴趣线索 +0.05，`+0.05*clamp(a)`，夹 `[0.2,1.0]`。valence 以对话 mood 为底，正/负情绪词分别夹到 `≥0.68 / ≤0.32`，arousal 强烈词 `≥0.72`、疲惫词 `≤0.32`。`_entities_from_text` 抽固定词表/《书名》/三位助手名/英文专名最多 8 个。
- 备注：零 LLM 抽取；元素自带情绪是情景情绪的主信号。
### ElementMemory.remember_turn（不可改写情景）【创新】
- `backend/app/element_memory.py:430-521`
- `source_hash = hash(u, r)` 唯一约束：完全重复回合直接 NOOP；摘要 `_summary` 截 160 字（玩家首句；助手首句），写 `episodes` 后不可改写；情景效价 `v = 0.7*mean(元素 valence) + 0.3*mood.v`（玩家明说情绪为主、助手心情只是底色）；重要性取元素最大并可按 `min_importance` 抬高；`force=True` 无元素时补一条 `kind='event'`；随后挂实体边、话题簇、情绪链接并增量重聚类。
- 创新点：episode 正文永不合并改写（vs 旧版 15 分钟合并摘要），簇只是索引；情绪 70/30 混合避免助手情绪抹平玩家情绪。
### _attach_cluster（索引簇挂载）【创新】
- `backend/app/element_memory.py:533-590`
- 扫最近 `CANDIDATE_CLUSTERS=300` 个 active 簇：有向量时 `sim≥0.80`，或 `sim≥0.65 且共享关键词≥2`；无向量时 `共享词≥2 且 overlap≥0.25`（score=0.5+0.5*ov）。命中则更新簇：质心 `(old*count+emb)/(count+1)` 增量均值、关键词去重合并截 40 个、重要性取 max、valence 取均值、`episode_count+1`；否则新建簇。写 `cluster_members(weight=1.0)`。
- 备注：簇有标题/质心/关键词/成员数，但永不拼摘要；阈值保守宁可多建簇。
### _graph_walk（情景-实体图 BFS）【创新】
- `backend/app/element_memory.py:633-684`（`_link_entities_locked` 592-609，`_backfill_entities_locked` 611-631）
- 以向量/关键词前 20 个情景为种子，沿「情景→实体→情景」BFS 最多 `GRAPH_MAX_DEPTH=4` 步、最多补 `ENTITY_GRAPH_MAX=30` 个 active 情景。只把出现在 ≥2 条情景的实体当桥（`mention_count>=2`），且排除枢纽实体：`mention_count > max(10, 0.25×活跃情景总数)` 不展开、`kind='person'` 不展开。旧库启动时按时间倒序给无实体边情景补边最多 500 条。
- 创新点：双门槛实体过滤 + 枢纽实体剪枝，避免助手名等高频词把整张图连成一片。
### _dbscan_2d / _recluster_emotions_locked / _link_emotion_locked【创新】
- `backend/app/element_memory.py:270-316,686-747`
- 纯 Python 二维 DBSCAN（欧氏距离 `hypot ≤ eps`），`eps=0.10`、`min_samples=2`，只取最近 `EMOTION_WINDOW=120` 条情景的 (v,a)；前 8 条每轮重算、之后每 `EMOTION_RECLUSTER_EVERY=4` 条重算一次，整表重写 `emotion_clusters`（簇 id 为标签、记质心均值）并回写 `episodes.emo_cluster`（噪声 -1）。未分簇的另做近邻链接：距离 `(|Δv|+|Δa|)/2 ≤ 0.10`，最多 3 条、双向写 `emotion_links`、`weight=1-d`。
- 创新点：DBSCAN 只用于「情绪记忆链」检索，不参与话题聚类、不改写原文；允许噪声。
### recall_items（四步检索 + 三因子打分）【创新】
- `backend/app/element_memory.py:874-1000`
- ① 相似簇：簇相关 `rel≥0.35` 取前 3 簇、各取最近 40 个成员并入候选（关键词兜底 `max(jaccard, 0.9*overlap)` 防 30 词 vs 2–3 词被稀释）；② 候选 = 最近 `200` 条 active 情景 + 簇成员，按语义/关键词取前 `VECTOR_TOP=20` 为种子再图谱游走；③ 打分：`rel_eff=0.90*rel + 0.10*情绪一致`（情绪一致 `=1-(|Δv|+|Δa|)/2`），`score = 0.65*rel_eff + 0.20*freshness + 0.15*importance`，`freshness=1`（前 `GRACE_DAYS=7` 天）否则 `exp(-(天数-7)/30)`，`score≥RECALL_MIN_SCORE=0.46` 才入选；④ 取前 `limit`（注入 5 条、520 字）并附前 2 条高重要元素、更新 `access_count/last_access_ts`。
- 创新点：语义+图谱双路召回、情绪并入相关项只占 10%、新颖度宽限+指数衰减。
### emotional_chain / maintain（Dream 遗忘）【创新】
- `backend/app/element_memory.py:749-830,1038-1079`
- `emotional_chain`：以 `recall_items(limit=1)` 结果为种子，优先在同 `emo_cluster` 成员中按情绪距离与时间取同伴（种子为噪声/无簇时退回 `emotion_links` 近邻），最多 `limit=3` 形成短链，避免「难过」链串到「开心」旧事。`maintain`（每 6 小时）：`retention = importance × freshness`，`<DORMANT_BELOW=0.20` 的 active 情景标 `dormant`、清其 `cluster_members` 与 `emotion_links`、重算簇 `episode_count`；休眠不物理删除。
- 创新点：遗忘建模为状态迁移（可恢复），情绪链只走同情绪簇/近邻。

## memory_service.py

> 大白话：记忆总管：决定什么时候记、记什么、把哪些记忆放进提示词，也负责跨助手近况和情景记忆的统一入口。
### EmbedProvider / _make_local_provider / _make_http_provider / build_embed_fn【常】
- `backend/app/memory_service.py:44-320`
- `EmbedProvider` 带 `model_id`（向量指纹）、`query_prefix`（仅查询加前缀）、`batch_fn`；本地 GGUF 提供者懒加载 `llama_cpp.Llama`，L2 归一化（余弦退化点积）、文本 SHA-256 作键的 OrderedDict LRU（容量 `embed_cache_size`）、进程内 `call_lock` 串行、批量只发未命中项并按 `index` 回填；HTTP 提供者走 OpenAI 兼容 `/v1/embeddings`（`max_retries=0`，本机无 key 用 `sk-local` 占位，支持 `embed_documents` 批量）。`build_embed_fn` 按 `embed_mode`（auto/local/http/off）装配，本地失败可降级 HTTP，全失败返回 `None`（退回关键词检索）。
- 备注：任何装配失败只降级不抛；单次 embedding 超时由 `embed_timeout` 控制。
### other_note（跨助手只读近况）【常】
- `backend/app/memory_service.py:399-435`
- 仅在 `cross_assistant_enabled` 时读 `kind='other_assistant'` 最新一条记忆，60s 缓存；无记录时只告知「存在另一位助手」及名字（`cross_assistant.other_name`），绝不读取对方聊天、记忆正文或日程明细。
- 备注：跨助手可信边界的实现点。
### _event_memory_note / recall_for（情景优先的两级召回注入）【创新】
- `backend/app/memory_service.py:449-515`
- 主块 = `elements.recall_items(limit=5)` + `emotional_chain(limit=3)` 去重合并最多 5 条，写成「- 21天前：摘要」并附「只是参考，不要主动说『我记得』，最多一条」；若事件记忆存在，扁平旧记忆只保留最多 2 条、160 字作为「【长期印象 · 更早的概括】」短附段；`k` 默认 `memory_top_k`，`min_score` 传存储层，异常一律返回空串。
- 创新点：情景记忆为主、扁平印象为辅的分层注入与显式反客服腔措辞。
### remember_chat / _warm_note / remember_boardgame【创新】
- `backend/app/memory_service.py:697-797`
- 一轮聊天四写：`append_chat` 原文流水 → `append_episode_turn`（带 warm）→ `MemoryStore.write(kind='chat', tag='chat:<mode>')` 扁平记忆（玩家/助手各截 100 字）→ `elements.remember_turn` 不可改写情景；最后 `_refresh_status_card`。`_warm_note(affinity)`：`≥0.85` 加「她记得那会儿你一直在…」、`≥0.70` 加「那天你愿意多聊几句…」，否则空串（只加温度不改事实）。`remember_boardgame`：写 `kind='event', tag='boardgame'` 扁平记忆 + `force=True` 情景，重要性 0.78/0.80/0.82 随好感 0.70/0.85 抬升；不进聊天流水。
- 创新点：三层记忆写入分工；高好感温暖注脚只追加摘要末尾。
### association_note / observe_associations【常】
- `backend/app/memory_service.py:638-683`
- `observe_associations`：`association.tokens_from_text(text)` 不足 2 个返回 0，否则写入事务并由存储层每 6 轮重挖；`association_note(query)`：只匹配当前话里真的出现过的 token，取 `association_patterns(20)` 前 `limit=2` 条渲染「常一起提到：A、B」，不暴露 support/confidence 数字。
- 备注：软提示，不替玩家下结论。
### _refresh_status_card / peers_status_note / emotional_memory_chain【创新】
- `backend/app/memory_service.py:799-857`
- `_refresh_status_card`：取最近 12 条 episode + 元素层 `recent_highlights(8)`（近 7 天且 `valence≥0.55` 或含兴趣词）交给 `status_card.refresh` 写公开标签（仅摘要，不暴露原文）；`peers_status_note` 读另外两位的公开标签（60s 缓存）；`emotional_memory_chain` 把情绪链 3 条渲染为「日期（情绪名）：摘要 90 字」并提示最多自然带一条。
- 创新点：公开标签只从摘要挑、可读不可写对方私密内容，构成「愿意让对方知道的一小部分」的信任边界。

## recall_chain.py

> 大白话：回忆链：聊着聊着触发"突然想起一件旧事"，但设了五道门槛，不会没完没了地跑题。
### max_depth / start / advance（回忆链状态）【创新】
- `backend/app/recall_chain.py:20-24,131-172`
- 链字典 `{topic, depth, max_depth, start_ts, last_ts, mood{v,a}, source, ids}`；`max_depth`：v≤0.38 或 a≤0.24 → 1（短链）；亲近 `affinity≥0.65` 且 `v≥0.62 且 a≥0.35` → `MAX_DEPTH_CAP=3`；其余 2。`advance` 返回新字典（深度+1、刷新 last_ts、ids 保留最近 8 条）。
- 创新点：主动回忆建成「可长可短、有生死条件的联想链」，长度随情绪与好感伸缩而非固定条数。
### should_start / should_continue（五道门）【创新】
- `backend/app/recall_chain.py:175-223`（阈值 20-24，`mood_shifted` 122-128，`topic_shifted` 106-119）
- 开始：已有链不新开；玩家明确提旧事（`_CUE_RE`：上次/还记得/那时候）只需过 `CUE_COOLDOWN_SEC=3min` 冷却且不掷概率；走神主动提需过 `CHAIN_COOLDOWN_SEC=10min` 且 `roll < idle_recall_chance`。延续五道门：距上次 ≤`CHAIN_WINDOW_SEC=20min`、`≥min_gap`（聊天 90s）、`depth < max_depth`、情绪跳变 `(|Δv|+|Δa|)/2 ≤ MOOD_SHIFT_MAX=0.32`、话题未换（明确换题词 `_SHIFT_RE` 或长度≥3 话题词且与链话题零重合；短接话不算换题；cue 场景可 `check_topic=False`）。
- 创新点：结束条件全部由话题/情绪/时间决定，不靠随机无限延长。
### tokens / topic_overlap / chain_query / prompt_hint【常】
- `backend/app/recall_chain.py:35-103,226-241`
- CJK 二元组 + ≥2 字符 ASCII 去停用词（≤24 个）；`topic_overlap = |交集|/min(|A|,|B|)`；`chain_query` 拼链话题 + 当前话题供召回；`prompt_hint(continued)` 续链时要求「补一个细节或感受、别复读原句」，新链时提示「自然接得上才带半句、不要提记忆/数据库、不要编造」。
- 备注：纯逻辑无 IO，时钟/随机/情绪由调用方注入。

## profile_store.py

> 大白话：玩家画像存档：保存你下棋习惯和长期人设字段的数据库，读写失败时会安全降级。
### ProfileStore._open / _degrade（降级收口）【常】
- `backend/app/profile_store.py:336-370`
- 每次调用自开自关一条 sqlite 连接（`timeout=LOCK_TIMEOUT_SEC=3.0`，不跨线程共享），幂等执行 `_SCHEMA` 三表（games/profile/persona）；仅写路径 `create=True` 才建目录。任何异常由 `_degrade(action, err, fallback)` 捕获：同类原因本实例只打一行日志，返回 `0/None/[]/{}`，绝不抛。
- 备注：同步阻塞，调用方必须 `asyncio.to_thread`；构造期不碰磁盘。
### add_game / games / last_game_ts / recent_game_ts【常】
- `backend/app/profile_store.py:122-216`
- `games` 表一局一行、只增不减：`moves/per_move_ms/joseki_families/chat_topics` 四列 JSON 文本化（序列化失败退回 `[]`），缺 `ts` 用当前时钟、缺 `move_count` 用 `len(moves)`；`games(n)` 按 `ts DESC, id DESC` 最新在前并解析 JSON 列（坏值原样返回文本）；`recent_game_ts(n)` 只查 `ts` 一列给「连续下棋天数」用，避免解析长 JSON。
- 备注：写入点只在 `summarize()`，回合内零写入。
### get_profile / upsert_axes / get_persona / set_persona【常】
- `backend/app/profile_store.py:218-332`
- `profile` 表每维一行 `(axis, value, confidence, n_games, updated_ts)`，`upsert_axes` 接受 `{axis: value}` 或 `{axis: {value, confidence, n_games}}`，`ON CONFLICT(axis) DO UPDATE`，空轴名/None 跳过，返回写入维数；`persona` 表键值对，值 `json.dumps` 文本化、读取 `json.loads` 还原（脏值原样文本），`set_persona` 返回写入键数。
- 备注：`blunder.top_type`、`persona.address_pref` 非数值维存字符串；profile 与 memory 库互不依赖。

## game_store.py

> 大白话：棋谱档案柜：保存、读取、删除下过的棋局，还会放一盘示例棋局。
### _clean_moves / _num / _json / _load（棋谱清洗与防毒化）【常】
- `backend/app/game_store.py:26-27,89-154`
- `_clean_moves` 把 `[[color,gtp]]` / `{color,gtp}` 归一为 `[["black","Q16"],...]`（颜色认 b/black/黑、w/white/白，空坐标写 `pass`，超 `MAX_MOVES=1000` 截断，坏条目跳过）；`_num` 把 None/脏值/NaN/inf 一律转 `None`（区分「没量过」与 0.0，避免 NaN 毒化列表 JSON 序列化）；`_json/_load` 容错序列化与解析。
- 备注：入库与 SGF 导出共用同一套颜色口径。
### GameStore.add_game / list_games / get_game / delete_game【常】
- `backend/app/game_store.py:180-347`
- `_connect` 按需建目录、`timeout=3.0`、`PRAGMA journal_mode=WAL`、`synchronous=NORMAL` 并幂等建表；`add_game` 要求清洗后 moves 非空，`summary` 截 `SUMMARY_KEEP=4000`、`result` 截 64，`notes/losses` 收进 `meta`，`demo` 标记 0/1；`list_games` 只返回元数据（不含 moves，summary 截 160，limit 夹 `[1,1000]`）；`get_game` 解出 moves/meta/notes/losses；`delete_game` 按 id 删除返回 rowcount>0。全部方法异常只 `_warn` 一次并返回降级值。
- 备注：落子回合内零写入，写点只在 `summarize()` 与 `/api/games/import`。
### GameStore.ensure_demo（示例棋局一次性播种）【常】
- `backend/app/game_store.py:49-86,349-382`
- 记录级锁 `_demo_lock` 内做「检查→写入」原子化：若库为空且 `meta.demo_seeded != '1'` 才写入 24 手分投示例（`DEMO_RECORD`：标题、黑白双方、4 条 notes），成功后写 `meta.demo_seeded='1'`；用户删除示例后不会再复活，整库删除才重新播种。
- 备注：避免前端并发刷新两次各塞一条示例。

## knowledge.py

> 大白话：查知识的小助手：遇到不懂的知识点去查一次并整理成记忆卡片，没配置网络就不查、不打扰。
### need / query_of / parse_structured（查证门控与结构化）【常】
- `backend/app/knowledge.py:56-166`
- `need(text, reply)`：长度<6 或命中 `_BLOCK_RE`（日程/棋局/作业等）或 `_PERSONAL_RE`（私人吃睡语境）直接不查；命中 `_QUESTION_RE`（什么是/为什么/原理/查一下…）或她上一句露怯（`_UNCERTAIN_RE`）且含疑问词/长度≥10 才触发。`query_of` 剥称呼、客套前缀、句末语气词并截 `MAX_QUERY=120`。`parse_structured`：用括号配对找第一个合法 JSON，取 `topic/summary/facts/confidence`（默认 0.55），摘要截 `max_chars`，facts 去重最多 `MAX_FACTS=4` 每条 90 字；非 JSON 回答只当 `confidence=0.5` 低置信摘要；`conf < min_confidence=0.55` 返回 `None`。
- 备注：置信不足不写记忆；只存结构化摘要不存网页原文/token/cookie。
### DeepSeekWebClient / _extract_web_text / KnowledgeService.lookup_async【常】
- `backend/app/knowledge.py:249-399,445-544`
- `DeepSeekWebClient`：`configured` 要求有 url 且 token/cookie 至少一项（否则零请求）；`_ensure_session` 递归找响应中第一个 id；`ask` 串行调用 completion 端点（`search_enabled=True, thinking_enabled=False`），提示词要求严格输出 JSON。`_extract_web_text` 兼容 SSE（`data:` 行累积，增量/累积全文去重拼接）与普通 JSON（递归收集字符串字段取最长）。`KnowledgeService`：冷却键 `query_of(q).lower()`，成功冷却 `cooldown=600s`、失败只 `FAIL_COOLDOWN_SEC=60s`；`lookup_async` 网页走 `asyncio.to_thread`，失败可 `knowledge_llm_fallback` 走本地 LLM（260 tokens、`think_mode=0`）。
- 备注：后台任务，不阻塞聊天回包/不占 busy。
### remember / render_note / note_for（知识记忆写入与注入）【常】
- `backend/app/knowledge.py:169-232,546-637`
- `memory_text` 写成拟人化「她查过「topic」：summary 要点：…」；`topic_tag = 'knowledge:' + slug(前 36 字)`；`remember` 写 `kind=knowledge` 后 `supersede_knowledge(tag, keep_id)` 使同话题旧条目失效。`render_note` 以 query 归一化后的二元组集合与 topic|summary 的二元组重合数打分，同分取新，取前 `limit=2`、总长 ≤440 字，每条附最多 2 条要点（各 60 字）。
- 备注：下一轮相关话题才注入。

## personal_facts.py

> 大白话：事实核对员：防止 AI 随口编造"你昨天吃了什么"这类没证据的个人事实。
### collect_evidence（证据边界）【创新】
- `backend/app/personal_facts.py:26-168`
- 证据只收玩家亲口原话：`history` 中 `role=='user'` + `recent_chats` 的 `user_text` + 当前句，去重保序（新→旧）；问句（`_QUESTION_RE`）不算证据；`_user_ate` 要求陈述句含「吃/喝+了/过/完/好/饱」且提到该餐次词或「饭」，同一句含 `_MEAL_NEG_RE`（饿了/没吃/退掉）则作废；`_user_said` 要求含「我/咱」。反向线索只看最近 `_NEG_WINDOW=8` 条。
- 创新点：助手旧回复永远不算证据，防「上次编过这次接着编」。
### _claim_meal / _claim_other / unsupported（断言抽取与核对）【创新】
- `backend/app/personal_facts.py:171-265`
- 把回复按中文句末标点切句，逐句判「替玩家断言」：餐次类需非问句、非否定、有完成态动词，且主语（只取动词前文本）显式含「你/您/玩家」，否则若含「我(?!们)」或当前句与玩家无关则跳过；其余三类 `_WORK_RE/_SLEEP_RE/_HEALTH_RE` 需出现「你/您/玩家」。`unsupported` 返回第一句无证据断言；原因码 `_reason`：非餐次 `no_source`；餐次反向线索 `negative`、当前小时不在 `_MEAL_WINDOWS`（早 5-11/午 10-15/晚 16-23/夜 21-24）为 `time`、否则 `no_source`。
- 创新点：出话后确定性四类（餐/工作/睡眠/生病）核对，时间只用于归因不用于证明。
### correction_prompt / fallback_reply【常】
- `backend/app/personal_facts.py:268-330`
- 首次编造：按原因码给一句事实核对提示让模型按事实重答（保留原语气、不提系统/记忆/核对）；仍失败用确定性兜底句：按餐次与小时（晚 <17/<21、午 <11/<15、早 <6/<11）给不编事实的建议或反问；取消外卖场景用 `_MEAL_CANCEL_RE` 区分「外卖取消了」与「还没吃」。
- 备注：假事实不写聊天历史与长期记忆。

## events.py

> 大白话：事件消息总线：把"该你下了、形势变了、她在思考、语音片段"等消息打包送往界面。
### 事件构造器族（message/state/info/estimate/ownership/difficulty/busy/mood）【常】
- `backend/app/events.py:57-217`
- 统一 `{"type": ...}` 协议：`message(kind,text,move)` 是唯一进气泡的台词（kind：ai/ai_notice/ai_comment/ai_move/ai_idle/ai_review/ai_remind/ai_schedule）；`state` 并入 `GameState.payload`；`info` 只给右栏两数字；`estimate` 清洗点目载荷（cells 只留合法坐标/颜色、去重、≤361 条，`lead` 非有限数→None，komi 缺省 7.5）；`ownership` 逐点归属转 float 脏值退 0；`difficulty` 档位/基线夹 `[1,5]` 缺省 3；`busy` 必须与加解锁成对；`mood` 原样并入，复盘期间不发。
- 备注：`estimate/ownership/tool/memory` 只是给玩家/日志看，绝不进 LLM 上下文。
### joseki / _joseki_mistake / tool / token / speech / memory【常】
- `backend/app/events.py:220-353`
- `joseki` 兼容旧字段并补齐卡片字段 `family/name/k/line/candidates/show_card/mistake`，缺省安全降级；`_joseki_mistake` 仅 `is_mistake is True`（或无该键）才认，四数值各自容错，没亏的永不标红；`tool` 只带模型参数不含引擎对象；`token` 仅 content 通道增量（think 段由 `llm_chain.ThinkStream` 剥离）；`speech` 带 `audio_id/mode(openai|system)/tone/pitch/turn_id/seq/text`，与 `message` 按 `turn_id+seq` 配对；`memory` 记 write/recall 元数据。
- 备注：`AI_NOTICE/AI_REMIND/AI_SCHEDULE` 不发 speech，避免占语音配对位。
### EventBus / RecordingBus【常】
- `backend/app/events.py:361-429`
- `EventBus(maxsize=256)` 每订阅者一个 `asyncio.Queue`，`publish` 非阻塞入队（满则丢最旧/跳过），`subscribe/unsubscribe` 管理队列；`RecordingBus` 测试替身保存事件并提供 `of_type/messages/clear`。
- 备注：WS 事件分发基础设施。

## life.py

> 大白话：生命时间线：跨天记录你们的作息、关系、日程和互动反馈，让助手知道你多久没来、今天大概在忙什么。
### _evolve_locked / _apply_interaction_locked（五维慢变量）【创新】
- `backend/app/life.py:41-50,183-200,1618-1664`
- 无互动时按真实流逝小时 `dt_h` 做闭式指数推演：`energy → ENERGY_FLOOR(0.12)+(energy-0.12)*exp(-dt_h/8h)`；`boredom → 1-(1-boredom)*exp(-dt_h/3h)`；`affinity/trust/dominance` 以 72h/120h/48h 时间常数回基线（0.35/0.50/0.50）。互动事件按 `_INTERACTION_EFFECTS` 加小增量（五元组 energy/boredom/affinity/trust/dominance），如 `chat=(0.080,-0.180,0.012,0.004,0.010)`、`praised=(0.060,-0.060,0.045,0.020,0.015)`、`jealous` 只影响 boring/dominance 不扣好感；全部夹 `[0,1]`；时钟倒退跳过。
- 创新点：PAD 慢变量由闭式时间常数 + 小步事件增量驱动，单次互动抹不平疲惫/无聊，避免函数式桌宠感。
### temporal_facts / _day_phase（四尺度时间上下文）【常】
- `backend/app/life.py:346-365,445-483`
- 从 `life_state` 读 `last_interaction_ts/last_proactive_ts/last_chat_ts/last_game_ts`，仅当存在且 ≤now 时产出 `since_*_sec = now-ts`（不存在不补 0）；另给 `day_phase(hour)`、`hour`、`is_weekend(wday≥5)`，以及 `next_schedule` 的标题/时间/倒计时。零 IO（读已载入快照）、零 LLM。
- 备注：进程不在时 `_load` 启动即调 `_evolve_locked` 结转到当前。
### upsert_schedule（日程写入/原地细化/去重）【常】
- `backend/app/life.py:633-840`
- 课程条目去重键：有 `date_text` 按 `(date, period, title)`、否则 `(weekday, period, title)`；普通条目按 `(start_ts, title)`（不再含 source，换图重扫不重复插入）；命中则合并 source、缺失字段（教师/地点/notes）保留旧值，Azure 规划不被用户来源覆盖。`refine_id>0` 走原地细化：课程/非用户条目拒绝改写；新条目无时间则沿用旧 `start_ts/when_text`，只补日期时用 `_combine_ts` 把旧时刻挪到新日期，标题更泛时保留更具体的旧标题，notes 合并截 300 字，priority 取大，`status/created_ts` 不动。
- 备注：字段全部容错夹取（priority `[0,100]`、duration `[5,1440]`）；失败回滚返回 `[]`。
### refresh_schedule_associations / record_feedback / update_schedule_plan【创新】
- `backend/app/life.py:1009-1195`
- 关联挖掘：按「同一天出现的非课程任务类别」建 transaction（组内≥2 类），调用 `association.patterns(min_support≥3, min_confidence=0.65, min_lift=1.05, max_len=2, limit=12)` 写入 `schedule_assoc`（先清空），`maybe_refresh` 默认 6 小时刷新一次。`record_feedback`：done 写 `actual_min/completed_ts`；deferred 清 `start_ts` 回待定、`auto_planned=0`、重置 `reminded_ts`、`defer_count+1`；skipped 置 cancelled。`update_schedule_plan`：写入排班结果并置 `auto_planned=1`、重置提醒标记。
- 创新点：FP-Growth 类别共现只给排班「很弱的排序偏好」，不覆盖玩家明确优先级；执行反馈沉淀为真实耗时样本（供 schedule_learning 的 EWMA/变更点检测）。
### LifeStore._load / reset_chat_state / _open【常】
- `backend/app/life.py:52-163,485-505,1490-1515`
- SQLite 单文件 `life.db`：`life_state` 单行(id=1) 存慢变量+情绪 JSON，`life_events` 事件表（`_trim_events_locked` 只保留最近 `MAX_EVENTS` 条），`schedule_items` 32 列（`_migrate_schedule_locked` 按需 ALTER 补列，`_dedupe_schedule_locked` 去重）；`_load` 读不到退回 `_default_state` 并立即 `_evolve_locked` 结转；`reset_chat_state` 只清对话事件并复位慢变量，不动日程/课程。
- 备注：全部失败开放；WAL 等 PRAGMA 在 `_open` 里设置。

## adaptive.py

> 大白话：自适应难度：根据你的胜率和聊天信号在有限范围内微调棋力，太简单加一点、太难松一点，不会乱跳。
### profile_adj / chat_signal / performance_signal（三路输入）【常】
- `backend/app/adaptive.py:30-114`
- 画像：`blunder.rate` 置信度 `<0.30` 不用；`value≥0.20` → -1 档、`≤0.05` → +1 档。聊天 `chat_signal`：先查 `HARDER_WORDS`（认真点/太简单/别放水…）→ +1，再查 `EASIER_WORDS`（太难/让着我/放水…）→ -1（避免「别放水」被误判）。表现：最近 `WINDOW=6` 手中 rank（-1 记 6）、drop、black_wr；吃力条件 `avg_rank≥2.5`、`avg_drop≥0.07`、`wr≤0.36` 满足任意两条 → -1；压制要求 `avg_rank≤1.2 且 avg_drop≤0.025 且 wr≥0.64` 三条全满足 → +1；样本<3 不判。
- 备注：全部零额外引擎/LLM 调用。
### AdaptiveDifficulty._apply / note_move / note_chat（有边界调节）【创新】
- `backend/app/adaptive.py:23-32,117-212`
- 档位 1..5，`level` 始终夹在 `[base-spread, base+spread]`（spread 默认 1，夹 `[0,2]`）与 1..5；每 `COOLDOWN=4` 手最多调一次，聊天与表现共用冷却；`reset` 时 `base = clamp(配置基线 + profile_shift)`、回基线、清样本与冷却。
- 创新点：把难度关进「基线 ±1 档 + 4 手冷却」的笼子，有边界微调而非橡皮筋。
### AdaptiveDifficulty.choose（档位弱化落点）【创新】
- `backend/app/adaptive.py:31-32,214-268`
- 关闭或档位 5 直接返回 fallback（与未开启逐字一致）；按 `WEAKEN_PROB`（1→0.55, 2→0.38, 3→0.22, 4→0.10）决定是否真的弱化；候选须合法、非禁止 pass、且 `loss = base_wr - wr` 满足 `0-1e-9 ≤ loss ≤ TOLERANCE[level]`（0.18/0.12/0.07/0.03）——不许变强也不许超容差；权重 `1+3*(1-loss/tol)` 按比例轮盘抽选；返回 `[gtp, x, y]`。
- 创新点：只弱化不强化，胜率损失容差 + 概率双门控。

## joseki_gate.py

> 大白话：定式讲解的开关门：结合频率、你的水平、当前心情和冷却时间，决定什么时候适合弹出讲解卡片。
### eligible（资格层）【创新】
- `backend/app/joseki_gate.py:28-41,101-118`
- `teach_on=False` 一律无资格；只认 `STRUCTURE_KINDS=('entered','branch','formed')` 或 `'deviated'`（中段推进无资格）；`mistake=True`（真亏且偏离库线）直接有资格，绕过频率层与冷却；否则族历史计数 `seen < FREE_TEACH_TIMES=3` 才有资格（前 3 次免费讲，第 4 次起只有走错才教）。
- 创新点：把「教过几次」按族跨局计数（`joseki_progress.db`）并入资格层，避免玩家每次被当成不会。
### decision / should_show / probability + 冷却【创新】
- `backend/app/joseki_gate.py:29-32,123-166`
- `p = clamp(rate + skill_adj + mood_adj, 0, 1)`；走错必讲（不掷骰，`roll=None`）；同族最近 `COOLDOWN_MOVES=8` 手内已讲过（`0 ≤ move_no-last < 8`）按未命中；`p≤0` 不掷、`p≥1` 直接命中，否则 `roll < p`。rng 由调用方注入，取不到时 `_roll` 返回 1.0（保守不讲）。
- 创新点：频率层只在结构点生效，纠错时刻优先级高于概率与冷却。
### skill_adj / mood_adj（±10% 调节）【创新】
- `backend/app/joseki_gate.py:32,45-56,171-201`
- `skill_adj`：本局玩家不在前 5 的占比 `off`，`raw=(off-0.5)*0.16`（全生疏 +0.08、全熟练 -0.08）；该族未见 `+0.04`、少于 3 次 0、≥3 次 `-0.04`；夹 `±ADJ_LIMIT=0.10`。`mood_adj`：按当前情绪区域名查 `_MOOD_RAW`（好奇/兴奋/惊喜 +0.12~0.18，落寞/难过/惊慌 -0.12~-0.16，中性 0），夹 ±0.10。
- 创新点：只吃局内既有 rank 与情绪快照、不新增持久化，把棋力与情绪做成 ±10% 的轻度偏置。

## joseki_progress.py

> 大白话：定式学习进度本：记录哪些定式已经见过、讲过，避免同一条反复讲。
### JosekiProgress.seen / bump / unbump / forget_all【常】
- `backend/app/joseki_progress.py:40-117`
- 单表 `joseki_seen(family PRIMARY KEY, count, last_ts)`；`bump` 用 UPSERT `count+1` 并更新 `last_ts`；`unbump` 执行 `count = MAX(0, count-1)` 且不改 `last_ts`（行不存在不新建）；`forget_all` 先 COUNT 再 DELETE 返回清掉族数。`_change` 写失败返回写前旧值，`seen` 读不到返回 0（=第 1 次）。
- 备注：计数只在门控命中、真的讲了时 `bump`（走错必讲照旧计数），跨局存活；每次调用自开自关连接、异常只打一次日志。

## pv_lines.py

> 大白话：预测线挑选器：从引擎结果里挑出最有代表性的几条后续下法，供讲解或情绪偏航使用。
### extract_lines（从单次分析提取 A/B/C 预测线）【创新】
- `backend/app/pv_lines.py:50-114`
- 线 A = `move_infos[0]` 首手 + `pv` 剥掉重复首手后的前 `pv_len-1` 手（默认 5 手）；B/C 在前 `candidates=10` 个候选中依次取满足「与已选每条线逐手差异 `_diff ≥ diverge_min=2`（只比到较短长度）」且「与 A 胜率差 `|wr-wr_a| ≤ max_drop=0.05`」的候选；凑不齐有多少用多少；`drop=|wr_a-wr_b|`，B/C 附 `diff_from_a/diff_from_b`。
- 创新点：零额外 KataGo 调用，复用同一次 `moveInfos` 的 pv 取多条可比较线，供不完美棋风在 A/B/C 间阶梯挑选；脏候选不抛。

## coords.py

> 大白话：围棋坐标翻译：把 A1/T19 这类坐标和程序内部用的 (x,y) 互相转换并检查合法性。
### gtp_to_xy / xy_to_gtp / valid / letter【常】
- `backend/app/coords.py:12-70`
- 列字母 A–T 跳过 I（`letter(i)` 当 `i≥8` 后移一位；反向 `col≥8` 减一）；行 `y = 19 - row`（内部 y=0 为顶行）；`pass`/空串/越界返回哨兵 `(-1,-1)` 不抛；`xy_to_gtp` 不校验边界（调用方先过 `valid`）；`_to_int` 复刻 GDScript 前导整数解析。

## estimate.py

> 大白话：地盘估算：根据棋子分布猜双方大概围了多少目，用于形势判断和点目展示。
### build / _flat / _stones_map（点目归属收敛）【创新】
- `backend/app/estimate.py:24-121`
- 纯函数复用 analyze 的 `ownership`（扁平 361 点，`index=y*19+x`，兼容 19×19 嵌套），逐个夹 `[-1,1]`；只输出 `|ownership| ≥ SHOW_THRESHOLD=0.5` 的「定了的点」：归属与棋子同色 ⇒ 活子不标，异色 ⇒ 死子标在棋子上；`cells=[[x,y,side]]`，`black/white` 只数标出的点，`lead` 与右栏目差同源（`prompts.to_black_perspective` 黑视角，正=黑领先）；`komi=7.5`。无有效 ownership 返回 `None`。
- 创新点：点目只标确定点、活子不标死子标、与右栏数字同源不打架；不进台词与 LLM 上下文。

## tools.py

> 大白话：助手发言前的小工具箱：可以自己查盘面、查定式、复算胜率，让说的话有依据。
### katago_analyze / joseki_lookup / board_query（发言侧工具）【常】
- `backend/app/tools.py:24-91`
- LangChain `@tool` 三件套：`katago_analyze` 调 `engine.analyze(moves)` 返回黑胜率/目差/Top5 候选（`TOP_MOVES=5`）；`joseki_lookup` 先精确后子串宽松匹配 `JosekiData.LIST` 返回定式要点，未命中列出库名；`board_query` 把棋谱画成紧凑盘面图与坐标清单。所有异常转成 `FAIL_PREFIX="工具执行失败："` 前缀的可读中文，`failed(text)` 据此判 `ok=False`。
- 备注：工具只影响她怎么说，不影响落点；输出永不直接当台词。

## actions.py

> 大白话：动作清理：把大模型输出里像代码或内部指令的内容剥掉/改写成自然语言，避免念给用户听。
### strip_actions / clean_actions / looks_structured / naturalize【常】
- `backend/app/actions.py:19-163`
- `_TAG_RE` 匹配 `{...}`（1–16 字）；`strip_actions` 删除全部标签供 TTS；`clean_actions` 仅保留 `ALLOWED` 白名单（笑/大笑/得意/惊讶/担心/难过/脸红/思考及同义词→前端动作键），最多 `limit=2` 个，多余与未知标签删除，折叠多余空格。`looks_structured` 判断整条回复是否 JSON（排除句首短动作标签 `{笑}`）；`naturalize` 解析 JSON 中的 items/schedule 等列表，含日程条目时返回「嗯，记下了。」，无法识别的 JSON 返回空串（绝不把半截 JSON 进气泡）。
- 备注：白名单刻意很小，防止模型自造前端演不出的动作。

## event_log.py

> 大白话：事件小账本：按顺序记下发生过的事件，用于调试与回放。
### EventLog.add / all / reset【常】
- `backend/app/event_log.py:21-85`
- 局内内存事件表 `{move_no, ts, kind, text, detail}`，只增不减、不随悔棋回退（「发生过就是发生过」）；去重键 `(kind, 折叠空白去首尾的 text)`，命中返回 `None`；`EVENT_KINDS` 含 ai_bad/ai_style/player_bad/player_good/chat/joseki（joseki 预留），未知 kind 不丢；`reset` 清空事件与去重集合。
- 备注：事件原文只给模型当素材，永不进台词。

## lanes.py

> 大白话：任务车道计时统计：给同时进行的任务分车道，防止一件事堵住所有工作。
### begin / end / track / snapshot（任务车道统计）【常】
- `backend/app/lanes.py:13-80`
- 三条车道 foreground/persona/background；每次 `begin` 递增 active 并返回 `time.monotonic()`，`end` 计算毫秒耗时累计 `count/total_ms/max_ms/last_ms`，线程锁保护、失败安全；`track(lane)` 上下文管理器；`snapshot` 深拷贝、`reset` 清空。参考多层反馈队列但**不改变执行顺序**，仅可观测与预留路由入口。
- 备注：统计永远不影响主流程。

## joseki.py

> 大白话：定式字典：内置常见定式形状，用旋转/镜像去匹配当前棋盘，认出你走的是哪一套。
### JosekiData / _norm / _opp / _pat_line（定式库与角部归一化）【常】
- `backend/app/joseki.py:26-179,182-220,264-273`
- `LIST` 为约 24 条入门定式（星位/小目/三三），每条 `seq=[[col, nx, ny],...]`（col 0=先落子方、1=另一方；归一化坐标：星位 (3,3)、小目 (3,2)、三三 (2,2)），来自本地 KataGo（b18c384nbt，400 visits）自对弈实测提取（2026-10）；`family` 为跨局计数键（star_33/komoku_tsuke 等）。`_norm` 把四角映射到左上归一化坐标，`_denorm` 逆映射回真实棋盘高亮，`_pat_line` 把库线落到真实坐标与颜色。
- 备注：star_33 / sansan_kakari 显式写两条对称线用于判 branch，不可当重复清理。
### JosekiRecognizer.scan（四变换最长前缀 + 四态分类）【创新】
- `backend/app/joseki.py:182-184,223-303,306-452`
- ① 取最新非 pass 手的归一化切比雪夫距离 `max(nx,ny)` 定所属角（距角 `<REGION=8` 否则空）；② 收集该角全部着子序列（≥2 手）；③ 每条库线在 4 组变换（2 朝向 tr ∈{原样,对角镜像} × 2 换色 same）下算最长前缀吻合 `k`，评分 `[完整匹配?, k, len(pat)]` 取最优；④ 共享前缀集合 = 吻合 ≥k 且映射回真实棋盘前 k 手逐手一致者；⑤ 偏离：k≥`MIN_PREFIX=4`、玩家刚在角内落子（`len(seq)=k+1` 且非库线下一手）则 `expect` = 库中正解点；⑥ 显示线：偏离取含正解的条目，否则取 shared 中最短（核心手顺）；⑦ 候选：与显示线共享前 k 手、第 k+1 手同颜色且落点不同的其他线（按点去重）；⑧ 分类优先级：`k==2 且 len(seq)==2` → entered；完整走完 → formed；有 expect → deviated；k≠len(seq) → 空；有候选 → branch；否则（中段推进）→ 空（沉默）。side 以角内最后一手颜色定 player/azure。
- 创新点：纯本地零引擎；进入优先于 formed/branch，中段推进刻意沉默；候选锚定同色防自相矛盾；输出 kind/family/name/k/line/points/candidates/expect 直接喂定式卡片与门控。

## profile.py

> 大白话：棋风画像算法：从多盘棋里提取你的习惯（进攻/稳健/爱占角等），按可信度慢慢融合，越下越准。

### extract_axes（对局记录→画像特征提取）【创新】
- `backend/app/profile.py:38-75,200-366`
- 只读 `game_rec` 十列：① 开局：玩家前 `OPENING_MOVES=12` 手在四角 `CORNER_BOX=6` 方框内最早一手，按归一化偏移分类（(3,3) 星 / (2,3)(3,2) 小目 / (2,2) 三三 / (2,4)(4,2) 目外），值=该类角数/有子角数；② `open.favorite_kakari` = 族名含 `kakari` 占 `kakari+shimari` 比例；③ `style.aggression` = 玩家落子正交接触对方子的手数占比，`style.tenuki` = 与最近一手切比雪夫距离 `≥TENUKI_DIST=4` 的占比，`style.territory_vs_influence` = 每手到四边最小距离/18 的均值（实际约 [0,0.5]）；④ 有逐手 `drop` 信号才产出失误组：`blunder.rate` = 玩家真亏手（`drop>0.10`）/玩家手数，`blunder.top_type` = 亏最多一手的几何分型（正交邻白→无理；两格内白子≥2→深入；否则方向），`weak.corner_*` = 象限真亏数/玩家该象限落子数；⑤ `persona.topic.*` = chat_topics 段数占比；⑥ `persona.address_pref` 仅当显式 `address_pref` 非空才产出。
- 创新点：缺信号维直接不产出（缺键≠0），避免把「没量到」渲染成「他爱先守角/很少脱先」；失误组分子分母同源只算玩家。

### confidence_of / steady_alpha / alpha_of（样本置信与衰减步长）【创新】
- `backend/app/profile.py:440-490`
- `confidence = 1 - 0.5^(n_games/HALF_LIFE)`，`HALF_LIFE=20`；`steady_alpha = 1 - 0.5^(1/HALF_LIFE)`（≈0.0341）；单局权重 `n=0 → 1.0`（首样本即初始化），`n≥1 → α = min(ALPHA_CAP=0.25, max(1/(n+1), steady_alpha))`，随样本单调不增并在半衰期稳态步长处封底，形成有效窗口≈20 局的指数遗忘。
- 创新点：α 上限防一局爆冷改写画像，下限 `steady_alpha` 让旧画像持续缓慢遗忘而非无限僵死。

### merge（指数衰减融合）【创新】
- `backend/app/profile.py:492-590`
- 逐轴输出 `{value, confidence, n_games}`：数值维 `v ← v*(1-α)+x*α`（首样本 α=1）夹 [0,1]；`x` 中**缺键原样带过**（不衰减、不涨 n_games、不改 confidence）；非数值维（`blunder.top_type`/`persona.address_pref`）最近非空覆盖、空跳过；`n_games` 只在真的更新该维时 +1；样本数取值优先级 显式按维 dict > prev 记录 n_games > 标量 > 0。
- 备注：纯函数不改入参；`prev` 兼容 `{axis:{...}}` 与 `{axis: 值}` 两种形状（`_prev_records` 566-586）。

## agent.py

> 大白话：围棋陪练主脑：把分析、情绪偏航、选点、定式讲解、复盘存档串成完整的一手流程。
### AzureAgent.begin_epoch / _turn_guard / _set_busy / _turn（回合代数与看门狗）【创新】
- `backend/app/agent.py:657-790,1006-1030`
- 每次新动作 `begin_epoch()` 自增 `_epoch`；`_turn_guard(coro, token)` 用 `asyncio.wait_for` 包住整回合（默认 `turn_timeout`），超时即 `_watchdog_fire` 推进代数并解锁 busy；所有写状态/发事件处先 `epoch_ok(token)`；`_set_busy` 成对加解锁；`_new_turn` 生成 turn_id 供 token/speech 配对。
- 创新点：用「代际编号」作废超时在途回合的一切副作用，旧回合迟到结果无法污染新局。
### _pick_ai_move / _candidate_from_text / _resolve_ai_move（落点三边界）【常】
- `backend/app/agent.py:3051-3084,3370-3450`
- `_pick_ai_move`：候选按引擎顺序取首个合法点，允许虚着才接受 `pass`；全非法时在最近落点周围找任意合法点，保证 Azure 必落子。`_candidate_from_text` 从模型原话认 GTP 坐标或「虚着」；`_resolve_ai_move` 三条不可回退边界：候选合法才用、否则回退默认落点、虚着仅在 `allow_pass` 时成立（工具轮只影响怎么下，仍须过棋盘合法性）。
- 备注：工具/模型报点与默认落点共用同一 `is_legal` 判据。
### emotion_bias / _drift_probability / _maybe_drift / _drift_pick / _line_usable【创新】
- `backend/app/agent.py:362-397,3088-3230`
- 情绪偏移 `score=0.45*(0.58-v)+0.20*(c-0.55)+0.35*(a-0.30)`，负/零取 0，归一 `DRIFT_SCORE_FULL` 后乘 `drift_max`（默认 0.03，上限 0.2，故 `P(A)≥0.8`）；`p=clamp(drift_base+bias,0,drift_max)`。`r < p*2/3` 取 B、`r < p` 取 C，否则 A；线不可用/胜率差超 `pv_max_drop`/首手非法一律 `C→B→A` 回落；`_drift_pick` 只吃同一回合 `moveInfos`（`pv_lines.extract_lines`，默认 5 手），开关关闭原样返回 `pick`，待记账信息暂存 `_drift_pending` 由提交后的 `_record_drift` 写 `ai_bad` 事件。
- 创新点：情绪低落/好奇/激动时小概率偏离优解（情绪波动），但胜率损失硬上限 + 概率上界 + 逐级回落 + 落定才记账，确保事件与真实落点一致。
### _style_letter（情绪棋风）【创新】
- `backend/app/agent.py:3176-3204`
- 与「走偏」分开的**她自愿**风格选择：要求 B 线可用且 `drop ≤ STYLE_MAX_DROP`（只在她也觉得差不多的手上试）、`v ≥ STYLE_MIN_V` 且 `a ≥ STYLE_MIN_A`，概率 `p=min(STYLE_MAX_P, 0.04+0.20*max(0,v-0.58)+0.12*max(0,a-0.30))`，命中取 B，讲 `ai_style` 事件；冷却 `STYLE_COOLDOWN_MOVES` 手（`_style_until_move`），低落/平静恒走 A。
- 创新点：心情好时主动选一手更锐的 B 线，与低落偏航分属两种事件类型，安全回落一致。
### idle_recall_chance / idle_memory_query / idle_memory_hint（走神回忆链接入）【创新】
- `backend/app/agent.py:1382-1500`
- 概率 `p=clamp(0.10+0.14*boredom+0.07*affinity+0.03*trust + (v≥0.62?0.03:0) - (energy≤0.32?0.04:0), 0.03, 0.30)`，无记忆库为 0；`idle_memory_query` 按情绪/好感选主题词串（开心/温暖、难过/陪伴、好奇/近况等）；`idle_memory_hint` 走 `recall_chain.should_start/should_continue` 维持 1–3 步链，召回 `k=5` 并排除 `IDLE_RECALL_AVOID_SEC=30min` 内已用条目。
- 备注：主动回忆概率是规则不是 LLM；链状态加锁保存，失败返回 `{}` 提示词不变。
### _joseki_check / _joseki_emit / joseki_show_card / joseki_gate_show / joseki_count_entry / _unbump_offloop【创新】
- `backend/app/agent.py:2048-2318`
- `_joseki_check` 调 `JosekiRecognizer.scan`，按 kind 分键去重（进入 `E:角:族`、分岔 `B:角:族`、成型 `F:角:类` 各每角每族/类一次；偏离 `D:角` 每角一次且全局最多 2 次），写 `st.joseki_log`；`_joseki_emit` 发事件（偏离只点 `expect`，透传 `show_card/mistake`，带 epoch 守卫）。门控顺序：`_joseki_eligibility`（先读族计数 `seen` 再按 `is_joseki_mistake` 重算走错）→ `joseki_gate.decision(rate+skill_adj+mood_adj, 冷却 8 手、走错必讲)` → 命中才写 `_joseki_taught[family]`（to_thread 后再核 epoch）；`joseki_count_entry` 只在真的讲了时把族落 `st.joseki_counted`（同局同族最多 1 次）并 `bump` 持久计数；悔棋 `_unbump_offloop` 去重后逐个 `unbump`（无 loop 同步、有 loop 丢线程池），旧代不回退计数。
- 创新点：资格层（跨局「教过」计数）+ 频率层（情绪/熟练 ±10% 与冷却）+ 纠错必讲三层门控，且全部代数守卫、失败开放。
### _persist_persona / _game_record / _per_move_ms / _joseki_families_played / _persist_game / _write_game_record / _persist_library【常】
- `backend/app/agent.py:2609-2840`
- 局末 `_persist_persona` 写 `games_total/first_game_ts/last_game_ts/last_result/streak/mood/interactions_total/aesthetic`，按 Azure 视角 `wr<0.5` 胜、`>0.5` 负，胜负连击同号累加否则归 ±1。`_game_record` 组装 `move_count/final_black_wr/final_score/result/moves/per_move_ms/joseki_families/chat_topics/summary`，只给玩家（B）每手填 `drop`（来自 `st.losses`，缺省 0.0）；`_per_move_ms` 求相邻落手到达间隔（ms，首手不計、NaN/≤0 忽略）；`_joseki_families_played` 只收玩家 B 手走出且键为 E/B 的族。`_write_game_record` 写对局记录并 `profile.merge(prev, profile.extract_axes(rec), 0)` 融合画像（缺键原样带过）；`_persist_library` 与画像开关无关，按 `(手数,末手)` 签名防重复归档到 `game_store`，失败总结不写 `summary`。
- 备注：落子回合内零写入，写入点只在 `summarize()`。
### _record_chat_events / _record_digest_lines / _digest_chat_llm（聊天事件与降级）【常】
- `backend/app/agent.py:3268-3368`
- 默认零 LLM：`chat_topics(chat_history)` 规则分段 → 逐段 `event_log.add("chat", 当前手数, "主题：摘要")`（事件表去重，重复主题不反复写）。可选 `chat_digest_llm` 只在局末/走神补做：取最近 `CHAT_DIGEST_MAX_MSGS` 条拼提示词要「主题：摘要」，`asyncio.wait_for(..., CHAT_DIGEST_TIMEOUT_SEC)`、`CHAT_DIGEST_MAX_TOKENS`；失败文案（`_llm_failed`）整段与单行都挡掉，写表前再核 `epoch_ok(token)`，异常只打日志返回 0。
- 备注：事件原文是喂模型素材，永不进台词；旧段补写用手数记当前手数。
### clean_reply / _long_term / chat_recall_hint / _remember_chat_turn / _pat_scale / _remember_game / life_note / profile_facts / persona_note / _update_open_questions / undo / summarize / review_snapshot【常】
- `backend/app/agent.py:1035-1060,1303-1320,1530-1620,1613-1660,1810-1885,1867-1890,1741-1810,2378-2400,2564-2600,3609-3720,3805-3830`
- `clean_reply` 去推理段/动作标签/包裹空白等后处理；`_long_term/chat_recall_hint` 取长期记忆与回忆链短文本供提示词；`_remember_chat_turn` 一轮四写（原文流水/情景/扁平/元素，见 memory_service）；`_pat_scale` 摸头情绪倍率 = `linspace(1.3,0.2,5)[count]`，难过（v<0.45）时 `×1.25`，烦躁/委屈域 `×0.35`，再按已摸次数 `×0.65^n` 夹 `[0.2,1.3]`；`_remember_game` 写终局 `event/boardgame` 记忆；`life_note`/`persona_note`/`profile_facts` 组慢变量、关系与画像提示块；`_update_open_questions` 在收尾推进未答问题状态机；`undo` 按快照恢复并裁剪 `move_notes/losses` 到 `move_no≤len(moves)`、回退族计数与情绪；`summarize` 产出复盘总结并触发画像/棋谱/记忆/审美学习唯一写入点；`review_snapshot` 提供第 n 手局面回看。
- 备注：各提示段在开关关闭时返回空串，提示词逐字符不变；`_pat_scale` 常量见 `PAT_BASE`。

## agent_graph.py

> 大白话：流程总导演：用流程图决定每一步先查记忆、查日程、分析棋盘还是说话，再把结果送给界面。
### _chat_think_params / _chat_timeout_for_level / _chat_effective_level / _chat_demote / _llm_port_alive（聊天思考档与降档）【创新】
- `backend/app/agent_graph.py:91-181`
- 档位 0..3 → `(think_mode, no_think)`：0→(0,True)、1→(0,False)、2→(1,False)、3→(2,False)；超时 `{0:12s, 1:15s, 2:CHAT_HIGH_BUDGET_SEC(20s), 3:CHAT_HIGH_STRONG_SEC(24s)}`（替代旧 50/95 秒）；`_chat_effective_level` 只降不升：降档冷却期内或 `energy≤0.32` → 1；`_chat_demote` 写内存解禁时刻（不写 config）；`_llm_port_alive` 对 `127.0.0.1/localhost/::1` 做 `0.35s` TCP 探活，不可达直接返回可读提示，非本机地址返回 True。`_prepare/_speak` 超时即降档重答。
- 创新点：本地单槽位模型的思考预算按档位封顶、超时立刻降档重试 + 精力/探活热调节，避免聊天等 90 秒。
### _alive / is_joseki_mistake / self_move_event / _record_player_event / _deep_visits（纯函数判定）【创新】
- `backend/app/agent_graph.py:222-333`
- `_alive`：取 `data["epoch"]` 核 `agent.epoch_ok`，无 token 直接 True。`is_joseki_mistake`：玩家正落在库线上 `player_on_line=True` 恒 False；仅 `kind=='deviated'` 再按「不在前 5（`not rank_ok`）或 `drop>0.10`」判真亏。`self_move_event`：她一手前后黑胜率 `d=after-before`，`d≤-0.06→self_good`、`d≥0.08→self_blunder`、`d≥0.04→self_bad`，否则空串。`_record_player_event` 只写 `player_good/player_bad`（常态 `player_ok/off` 不写防噪），坏手用 `decay.bad_move_phrase(1, subject="对面")` + `corner_word`，好手注明定式/最优手/前 5。`_deep_visits` 返回 `max(pv_max_visits, 引擎 max_visits)`，只增不减避免覆盖降级。
- 创新点：走错判定防「照书下被骂」，情绪事件阈值保守，且玩家落子后分析深度只增不减。
### _prepare_after_player / _prepare_own_turn / _joseki_own_move / _prepare_just_moved / _prepare_observe / _prepare_analyze / _prepare_idle【创新】
- `backend/app/agent_graph.py:397-826`
- `after_player`：KataGo 深度用 `_deep_visits` 分析玩家落子后局面，比较落子前后胜率得 `drop` 与 rank，触发情绪事件（player_bad/good/ok/off 等）、写 `st.losses/note` 与定式识别/门控、备坏手档位短语；`own_turn` 首次进入时 `_pick_ai_move` 选默认落点、写「用意」提示与可走偏的候选 A/B/C，`_joseki_own_move` 对她自己一手做定式识别；`just_moved` 用前后胜率 `self_move_event` 生成感想、给 `line/hint` 与情绪 `mood`；`observe/analyze/idle` 分别备提示/分析/走神提示词，`_prepare_idle` 接入 `idle_memory_hint` 回忆链。
- 备注：所有 prepare 只算数据写 `data`，不发话不落子；短回复/详略档位（brief 0/normal 1/verbose 2、`LEN_NOTE/LEN_VERBOSE_NOTE/LEN_TEACH_NOTE`）只拼在提示词尾部。
### _prepare_chat / _schedule_facts_for / _personal_evidence_for / _chat_about_go / _prepare_summary / _prepare_peer / _peer_lookup / _prepare_analyze【常】
- `backend/app/agent_graph.py:841-1300`
- `_prepare_chat` 组装聊天上下文：历史窗口、`other_note`、`chat_recall_hint`、关联提示、日程事实（`hours=48, limit=8`）、个人事实证据（`personal_facts.collect_evidence`）、审美提示（`aesthetics.taste_note`）与思考档参数；`_chat_about_go` 判断是否聊棋；`_prepare_summary` 备 `game_rec` 与 `profile_prev`（未开画像时两格都不存在）；`_prepare_peer`/`_peer_lookup` 处理窥屏：`persona.is_private_text` 命中即整屏不带标题/OCR，否则取另一助手公开标签只读。
- 备注：聊天默认 `memory`/profile 开关关闭时零磁盘/零 LLM，提示词逐字不变。
### route_after_decide / _decide_node / _decide_own_turn / _decide_tool_round / _settle_tool_final / _tool_round_ready / _tools_node【常】
- `backend/app/agent_graph.py:1348-1588`
- `route_after_decide(state, max_calls)`：`wants_tools` 且 `tool_calls < max_calls(默认 2)` → `tools`，否则 `speak`（`.get` 读取，首调 `max_calls=agent.max_tool_calls`）。`_decide_node` 首次进入本阶段取应手/建提示词（按 `phase` 打标防串阶段），工具轮返回时接续并执行 `data["pending_tool_calls"]`。`_decide_tool_round`：`max_tokens=80(own_turn)/300`，`_bind_tools` 后调链；有工具请求且预算内 → 记 pending 进 `tools` 节点，否则 `clean_reply` 入 `tool_final`；异常吞成空串。`_tool_round_ready` 要求 chain 可用且 `max_tool_calls>0`，否则回 `speak` 的 `_tool_loop`/`_reply`。`_settle_tool_final`：own_turn 解析候选经 `_resolve_ai_move` 定案，observe 写 `reply`。
- 创新点：工具轮做成 LangGraph 条件边循环（同构 `agent._tool_loop`，硬上限 `MAX_TOOL_ROUNDS=12`、单工具超时 10s），且只影响怎么说/候选落点。
### _speak_after_player / _speak_chat / _fix_personal_claim / _guard_aesthetic_reply / _streamed_text / _consume_stream / _say / _emit_speech / _emit_line / _emit_deduped / _flush_pending_speech【创新】
- `backend/app/agent_graph.py:1589-2280`
- `_speak_chat` 走 `_say`，出话后依次过 `_fix_personal_claim`（`personal_facts.unsupported` 有空依据断言 → 发一次 240-token `no_think` 事实重答，仍假用 `fallback_reply` 收口）与 `_guard_aesthetic_reply`（`needs_taste_retry` → 260-token 重答，仍不合格用 `taste_fallback`；有玩家偏好则 `strip_echo_question` 删句尾反问）。流式 `_consume_stream` 用 `ThinkStream` 跨块剥推理段与标签，`_emit_deduped` 前缀扣留：可见文本仍是历史某句前缀时扣增量，分叉即按序补发，整句复读一条不发；流式失败返回 None 退回非流式；`_say` 统一出口（`naturalize=False` 跳过人话化），`_emit_speech` 先 `strip_actions` 去动作标签再 TTS，发 `speech` 与 `message` 按 `turn_id+seq` 配对，`_emit_line` epoch 守卫，`_defer_speech/_flush_pending_speech` 支持延后补发。
- 创新点：流式输出仍保证推理段不外泄、定稿与整条原文同构、复读不落气泡；事实/审美两道出话后核对形成「生成-自检-重答-确定性兜底」闭环。
### _finalize_after_player / _finalize_own_turn / _finalize_just_moved / _finalize_observe / _finalize_chat / _finalize_idle / _finalize_peer / _finalize_summary / build_graph【创新】
- `backend/app/agent_graph.py:2221-2462`
- finalize 统一收尾：写逐手存档（review/aim/感想）、事件表、情绪与 `mood` 事件、归位 busy。`_finalize_chat` 先 `_set_busy(False)`，`naturalize` 兜二次，失败/复读句不写聊天历史与记忆（`_is_repeat`），成功则追加 history、推进 `_update_open_questions`、`_learn_and_save_aesthetics`、`_remember_chat_turn`（四写）、`observe_associations`，`pet` 模式用预制音跳过 TTS，最后后台 `spawn_mood_refine`；`_finalize_summary` 置 `st.finished`、发「📋 对局总结」、仅真总结（非 `failed`）写 `_remember_game`、解锁。`build_graph` 总装 `prepare → decide → (tools ↔ decide) → speak → finalize` 条件边与全部阶段。
- 创新点：所有终态副作用（历史/记忆/画像/学习/情绪精修）集中在 finalize 且受 epoch 守卫，失败/复读不回流防自增强循环；后台情绪精修让 `/api/chat` 立即回包。

---

# 第二部分 · 后端功能模块

> **【大白话 · 第二部分】** 这一部分是"管家的日常工作手册"：前端发来的请求由谁接、话怎么说、语音怎么合成、日程怎么从一句话/一张图里抽出来并自动排好、桌游怎么玩、资料怎么扫描、棋谱怎么导出和复盘。可按"聊天、语音、日程、桌游、资料"这几个主题跳读。

# 后端功能模块实现方法清单（backend/app）

> 说明：每条按「方法名【创新|常】/ 文件:行号 / 核心逻辑 / 备注」记录；【创新】依据 `INNOVATION.md`、`README.md`/`TECHNICAL.md` 与代码内注释中的设计说明。所有路径相对仓库根 `AzureGo-Creative/`。

## main.py — 应用装配、生命周期、路由与会话编排

> 大白话：后端总入口：把各项服务装配起来，开放网页接口，接收前端请求并分发给棋局、聊天、日程、桌游等模块。
### lifespan 装配与收口【常】
- 文件：`backend/app/main.py:712-915`
- 逻辑：`prompts.configure` 最先 → 依次构造 MemoryService / LifeStore / CrossAssistantService / TTS / JosekiProgress / ProfileStore / GameStore / AzureAgent / KnowledgeService；`autostart=False` 时不触真实库；`yield` 后取消 `llm_guard_task` / `reminder_task` / `chat_capture_tasks` / `cross_tasks`，保存生命状态、关库、关 TTS/httpx/KataGo。
- 备注：装配顺序有硬依赖（人设先于 agent）；测试 seam 通过 `memory/engine/llm/agent/tts/game_store/life/knowledge` 注入。
### REST 统一应答与复盘门禁【常】
- 文件：`backend/app/main.py:935-946, 2071-2080`
- 逻辑：`ok()` 恒返回 `{ok:true,busy,state:payload()}`；`review_gate()` 先判 `agent.review` 返回 `{ok:false,error:"复盘模式中"}`，再判 `busy` 返回 `{ok:false,busy:true,state}`；拒绝时不触碰 busy。
- 备注：「复盘先于 busy」是 `/api/move、/api/chat、/api/hint、/api/analyze、/api/idle、/api/peer` 的统一拒绝顺序。
### 对话后置三后台任务【创新】
- 文件：`backend/app/main.py:1113-1137, 291-314, 329-357, 921-933`
- 逻辑：`/api/chat` 先 `await s.chat()` 经 WS 推送回复并 `ok()` 返回；之后以 `asyncio.create_task` 启动日程判断 `_start_chat_schedule`、知识查证 `_start_chat_knowledge`（仅 `knowledge.need(query, last_reply)` 命中时）、近况观察 `_schedule_cross("chat")`，三类任务登记进 `chat_capture_tasks`/`cross_tasks`。
- 备注：INNOVATION 第 18 条：判断/查证/观察都在回包后跑，不占 `busy`、不拖慢聊天。
### 聊天→日程后台闭环 `_capture_chat_schedule`【创新】
- 文件：`backend/app/main.py:386-513`
- 逻辑：`chat_capture_lock` 串行；先 `_capture_plan_scope` 处理考试范围补充 → `cancel_background_llm()` 让出本地单槽 → 读现有日程 → `schedule_chat.extract_cancellations` 先取消（写 `cancelled` + 记忆 supersede + 审计记忆 + `AI_SCHEDULE` 事件）→ `schedule_chat.extract` 抽取（带最近对话与 `refine_candidates`）→ `life.upsert_schedule` → 无明确时刻且 `auto_plan_enabled` 时 `_run_auto_plan` → 重读得最终行 → `mem.remember_fact(memory_text,memory_meta)` → `AI_SCHEDULE` 确认文案 → `sync_public_site("plan",{count})` → `_run_exam_plans`。
- 备注：INNOVATION 第 15 条；后台锁防两条聊天同时触发全量重排；任务失败只打日志。
### 事务提醒/留档/重排循环 `_schedule_reminder_loop`【创新】
- 文件：`backend/app/main.py:536-628`
- 逻辑：每 15 秒轮询：① 每小时 `life.auto_archive(now,7天)`；② 每天 `cleanup_schedule(30天)`；③ 每 6 小时 `mem.maintain(now)`（Dream 休眠）；④ `agent.busy` 则跳过；⑤ 每 5 分钟跑 `auto_plan.should_replan`，`trigger` 且指纹 `_plan_sig` 变化且距上次 ≥15 分钟才 `_run_auto_plan(days=min(3,...))`，重排后重算指纹防重复；⑥ `life.due_reminders(now,600,60)` 取 10 分钟窗内/提前 60 秒到点项，逐条 `agent.remind_schedule` + `mark_reminded`。
- 备注：INNOVATION 第 14/18 条；事件驱动重排 + 15 分钟冷却；异常只记录、循环不退出。
### LLM 掉线看护 `_llm_guard_loop` 与端口探活【常】
- 文件：`backend/app/main.py:638-694, 962-983`
- 逻辑：`_local_llm_port` 解析 `llm_base_url`（仅 127.0.0.1/localhost 有效）→ 每 20 秒 `socket.create_connection(port, 0.5)`；掉线且距上次 ≥60 秒则 `subprocess.Popen(tools/start_llm_server.py --port --threads 16)`；健康面 `_llm_alive` 同样只做 TCP 探活并缓存 15 秒。
- 备注：只在 `COMPASSISTANT_PORT=8000` 主后端启动；不请求 `/v1/models`，避免抢本地单槽。
### 资料扫描主流水线 `/api/files/scan`【创新】
- 文件：`backend/app/main.py:1502-1609`
- 逻辑：`busy` 与 `file_scan_lock` 双重拒绝 → `file_service.scan_files` → `schedule.scan_text` 拼接文本 → `extract_items`（LLM）→ `reconcile_source_dates` → `fallback_event_items` + `merge_event_fallback` → `collapse_group_items` → 并入扫描器 `table` 课程 → `normalize_items(table+raw)`（课程优先占格）→ `drop_past_events` → `drop_past_source_items` → `delete_schedule_source` 清旧源 → `upsert_schedule` → `remember_fact` → `_run_auto_plan` → `_run_exam_plans` → `life.touch("files",...)` 元数据 → `_sync_public_site("scan")`。
- 备注：INNOVATION 第 16 条；API 回包用 `_public_file_list` 隐藏 OCR/VLM 原文。
### 共享日程合并 `_schedule_shared_items` / `_schedule_payload`【常】
- 文件：`backend/app/main.py:1625-1776`
- 逻辑：依次打开 `data/life.db`（azure）、`data/bordeaux/life.db`、`data/snowink/life.db`，逐行加 `assistant/assistant_name/editor`，按 `(date,weekday,period,start_time,title,...)` 去重保留较新；非生产库注入时只读当前库；`_schedule_payload` 再 `auto_plan.decorate_items` 补 `grade/grade_label`；合并失败回退当前助手库，再失败返回空列表。
- 备注：生命状态分库、日程读取合表；错误永不 500。
### 共享网页同步 `_sync_public_site`【创新】
- 文件：`backend/app/main.py:1787-1831`
- 逻辑：校验当前 LifeStore 路径属于三份生产库白名单（否则跳过，防测试注入污染）→ 有 `event` 时取 `schedule_export.last_message` 与时间间隔 → `prompts.web_note(event,detail,mood,last,gap)` 按助手口吻/情绪生成留言 → `schedule_export.sync_after_change(items,note,kind)` 写 `schedule.json`+`messages.json`。
- 备注：INNOVATION 第 16 条；无 LLM、零随机（稳定哈希选句）。
### 日程反馈学习闭环 `/api/schedule/feedback`【创新】
- 文件：`backend/app/main.py:1978-2034`
- 逻辑：取条目（跨生产库 `_schedule_store_with_item`）→ 规整 `outcome∈{done,deferred,skipped}`；`done` 且无 `actual_min` 时用 `以现在-开始时间估算`（≥5 分钟）否则计划时长 → `life.record_feedback` → `store.load_schedule_stats` → `schedule_learning.update_stats(alpha)` EWMA/变更点 → `save_schedule_stats` → 若 `deferred` 且自动排班开启即重排未来 ≤3 天 → `_sync_public_site`。
- 备注：INNOVATION 第 14 条；估计实际耗时按 `min(1440, elapsed)` 封顶。
### 复盘模式门禁、只读回看与开场白【常】
- 文件：`backend/app/main.py:2065-2127`
- 逻辑：`POST /api/review` 切换 `agent.review`；`/api/review/goto` 调 `review_snapshot(n)` 重放临时盘面只推 `state`，不改 `st`；`/api/review/notes` 返回 `move_notes/losses` 副本；`/api/review/intro` 调 `persona.review_intro(手数, losses)` 生成纯本地、零 LLM/零 TTS 开场白，已处于复盘或 busy 时拒绝。
- 备注：复盘期间情绪心跳与语气词在 agent 侧冻结（静音硬规则）。
### 全盘复盘分段端点 `/api/review/full/segment`【创新】
- 文件：`backend/app/main.py:2130-2187`
- 逻辑：读库前 `busy/review` 检查 → `to_thread` 读 `game_store.get_game` 后**再次**检查（防 await 窗口并发）→ 夹取 `[from,to)` 且单段 ≤`MAX_SPAN=48` → 临时 `llm.set_think_mode(2)`、`s._set_busy(True)` → `full_review.comment_segment(...)` → `finally` 恢复 busy 与 think_mode。
- 备注：INNOVATION 第 4 条；前端逐段拉取防 TTS 堆积。
### 棋谱库与 SGF REST 端点【常】
- 文件：`backend/app/main.py:2193-2301`
- 逻辑：`GET /api/games` 首次 `ensure_demo` 塞示例局；`GET /api/games/{id}` 返回全文；`/remark` 调 `persona.library_remark` 本地短文案；`/sgf` 用 `sgf.to_sgf` 导出附件；`POST /import` 用 `sgf.parse_sgf` 校验后才 `add_game`（400/503 可读错误）；`DELETE` 404 可读。
- 备注：棋谱端点不受复盘/busy 门禁；`_with_date` 只补展示日期副本。
### TTS 试听/取音频端点与 MIME 嗅探【常】
- 文件：`backend/app/main.py:98-119, 2307-2351`
- 逻辑：`_build_tts` 按 `is_aliyun_mode(cfg)` 选 `AliyunTTSClient`/`TTSClient`；`_audio_media_type` 读 RIFF/WAVE、ID3/MP3 帧、OggS 魔数；`POST /api/tts/speak` 要求 `mode=="openai"` 且 `audio(id)` 命中否则 409；`GET /api/tts/audio/{id}` 未命中 404。
- 备注：异常全部降级成可读错误，绝不上抛。
### 桌游三端点 `/api/boardgame/*`【创新】
- 文件：`backend/app/main.py:2378-2433`
- 逻辑：`health` 回助手身份；`decide` 注入 `mood=ag._mood_axis()`、`affinity/trust=ag._life_fields()` 后调 `boardgame.decide`；`say` 在 `intent∈{team,jealous,win}` 时 `ag._life_touch("boardgame",summary=trigger[:60])` 再 `boardgame.say`；`finish` 写桌游独立情景记忆。
- 备注：INNOVATION 第 19 条；无会话状态，规则在 Godot 客户端。
### 长期记忆管理面与一键重置【常】
- 文件：`backend/app/main.py:2357-2606`
- 逻辑：`/api/memory/query` 以 `store.recall(q,k,min_score=memory_min_score)` 走 `to_thread` 并推 `memory` 元数据事件；`/write` 写 `kind=fact`；`/stats` 回行数/归档/向量数；`/forget` 按 ids/all 删；`/api/testing/reset` 先 `cancel_background_llm` + 取消聊天任务，再 `forget(all=True)`、清 `chat_history` 与回忆链/聊天序号、`life.reset_chat_state()`，`all=true` 时 `reset_all_schedule()` 并空日程同步网页，最后 `mood.reset()`。
- 备注：默认重置保留日程/课程/棋谱/画像；`busy` 时拒绝执行。
### WebSocket 事件通道【常】
- 文件：`backend/app/main.py:2608-2637`
- 逻辑：`accept` → `bus.subscribe()` → 发 `events.hello(state.payload(), mood_payload(), busy)` → `greet_with_context()`（跨重连只提示一次的约战模板句，零 LLM）→ 循环 `await q.get()` 转 `send_json`；`finally` 必 `unsubscribe`。
- 备注：只推不收，命令全走 REST。
### 配置热切换 `/api/config` 与端口启动【常】
- 文件：`backend/app/main.py:1234-1380, 2645-2658`
- 逻辑：逐键检查 `allow_pass/reply_style/think_mode/joseki_*/emotion_drift/drift_*/tools_enabled/profile_enabled/adaptive_*/tts_*` 等；数值转换失败保留原值；`think_mode` 同时改 `llm.set_think_mode` 与 `cfg`；`tts_enabled` 同步改 TTS 客户端 `cfg`；启动按 `COMPASSISTANT_PORT`（默认 8000）钳制端口 run uvicorn。
- 备注：漂移参数先夹 `drift_max≤DRIFT_MAX_LIMIT` 再夹 `drift_base≤drift_max`。
### 调度配置快照 `_schedule_cfg` 与日志加固 `_harden_stdout`【常】
- 文件：`backend/app/main.py:135-159, 516-533`
- 逻辑：`_schedule_cfg` 用 `_i/_f` 把 `days/buffer_min/lock_sec/risk_z/alpha/transition_min/align_min` 夹到安全区间；`_harden_stdout` 只把 `sys.stdout` 的 `errors` 设为 `replace` 并带 `hasattr` 守卫。
- 备注：配置只能收紧；防 cp936 控制台因 emoji 日志抛 `UnicodeEncodeError`。

## config.py — 配置加载、容错与多助手隔离

> 大白话：配置读取与防呆：读 config.json、纠正不合理数值、支持环境变量密钥和三位助手各自隔离的数据。
### `AzureConfig.load` 路径发现与降级【常】
- 文件：`backend/app/config.py:267-299`
- 逻辑：构造默认值（不碰盘）→ 优先级 `AZURE_CONFIG` → `cwd/config.json` → `backend/config.json` → JSON 解析失败/非 dict 保留默认 → 最后无条件 `_apply_assistant(raw)`。
- 备注：任何读盘异常只降级不抛。
### `_apply` 脏值钳制与布尔严格化【常】
- 文件：`backend/app/config.py:370-671`
- 逻辑：布尔开关只接受 JSON `true/false`（`isinstance(v,bool)`），其余保留默认；数值用 `try/int/float` + `max/min` 夹区间；`reply_style` 优先，旧键 `tts_limit_len=true→0/false→1` 迁移；`llm_think_mode` 缺省时由旧 `llm_think_strong` 迁移；`_env(name,key,fallback)` 让 `AZURE_LLM_*`、`AZURE_EMBED_*`、`AZURE_TTS_*`、`AZURE_VLM_*`、`DEEPSEEK_WEB_*` 环境变量覆盖文件。
- 备注：密钥不写进仓库；`embed_mode`/`ocr_mode`/`knowledge_provider` 白名单归一。
### 多助手身份与分库隔离 `_apply_assistant`【创新】
- 文件：`backend/app/config.py:301-367`
- 逻辑：`COMPASSISTANT_ASSISTANT`/`AZURE_ASSISTANT` 环境变量优先于 `assistant_id`；`normalize_assistant` 归一；读 `assistants.<id>` 覆盖 `prompt_system/tts_voice/tts_local_voice/tts_pitch/think_mode/reply_style`；非 azure 助手默认 `memory/life/profile/games/joseki_progress` 路径改为 `backend/data/<id>/*.db`；Bordeaux/Snowink 各自默认声线与音高；非 azure 不继承全局 `prompt_system`。
- 备注：INNOVATION 第 17 条；后端进程一次只服务一位助手。
### 情绪偏航上限 `DRIFT_MAX_LIMIT`【创新】
- 文件：`backend/app/config.py:16-20, 399-405`
- 逻辑：`drift_max = min(_clamp01(v,0.08), 0.2)`、`drift_base = min(_clamp01(v,0.03), drift_max)`；约束保证 `P(A)=1-p ≥0.8 > P(B)≤0.133`。
- 备注：INNOVATION 第 6 条：防止 `p≥0.6` 时阶梯颠倒成恒偏航。

## llm_chain.py — LangChain 模型构造与推理段剥离

> 大白话：调用大模型的连接器：组装请求发给本地或云端模型，并把流式文字和模型"思考过程"清理干净。
### `build_chat_model` / `merge_extra_body`【常】
- 文件：`backend/app/llm_chain.py:59-95`
- 逻辑：`llm_extra_body` 打底，`think_mode>0` 合入 `llm_think_extra_body`；`ChatOpenAI(model,base_url,api_key or "EMPTY", temperature=0.7, top_p=0.9, frequency_penalty=0.4, presence_penalty=0.2, timeout=默认120s, max_retries=0, http_client/http_async_client)`，扩展字段为空时不传 `extra_body`。
- 备注：空 key 推迟到请求期；`max_retries=0` 防止 SDK 默认重试拖住 busy。
### `_strip_think` / `content_text_of` / `content_of`【常】
- 文件：`backend/app/llm_chain.py:98-151`
- 逻辑：五步正则/字符串：去成对 `<｜begin▁of▁thinking｜>…<｜end▁of▁thinking｜>`；截断未闭合 begin 之后；只余 end 则取其右；去成对 `<think>…</think>`；去 `<tool_call>…</tool_call>`、`<function…>` 与残缺标签；`content_text_of` 对残留未闭合 `<think>` 返回空串。
- 备注：推理段永不进台词；单槽强制工具语法残留的 XML 也整段丢弃。
### `ThinkStream` 跨块流式剥离【创新】
- 文件：`backend/app/llm_chain.py:169-237`
- 逻辑：维护 `_raw`（累计原文）与 `_out`（已发可见正文）；每块 `feed` 累加后 `_visible_now = _strip_think(_hold_partial_tag(_raw))` 并截掉未闭合开标签之后的文本；仅当新可见文本以 `_out` 为前缀时发出差量 `vis[len(_out):]`；`_hold_partial_tag` 遍历 `_THINK_TOKENS` 最长前缀扣留尾部可能被切块的标签（`<thi`、`<｜beg` 等）。
- 备注：保证标记不外发、最终 `message` 与 `content_text_of(整条)` 同构；未闭合开标签一类仅保证最终干净。

## llm.py — LLM 薄适配、预算与降级矩阵

> 大白话：大模型调度员：控制一次生成能花多少字/多少时间，管理单槽位排队和失败时的降级方案。
### 情绪增量模型与 `_clamp_delta` / `_delta_of`【常】
- 文件：`backend/app/llm.py:48-96`
- 逻辑：`MoodDelta(dv,dc,da)` 三float不加 pydantic 边界；`_clamp_delta` 非有限归 0、夹 ±0.40（`DELTA_MAX`）；`_delta_of` 先 `EmotionModel.parse_delta` 解析 `[[mood:...]]`，失败再正则 `<parameter=dv>` 形态拼 `{dv,dc,da}`。
- 备注：宽容解析，绝不因模型超界/NaN 让情绪变 NaN。
### 预算计算 `_budget` / `budget_for`【创新】
- 文件：`backend/app/llm.py:248-276`
- 逻辑：`no_think` 时只给台词预算；否则 `台词 + REASON_HEADROOM_DEFAULT(4096) +` 档位 1 加 160 / 档位 2 加 800；`think_mode` 可按调用覆盖（全盘复盘固定 2）。
- 备注：推导抑制推理型模型 `finish_reason=length` 空回；`budget_for` 供工具轮/流式复用同一入口。
### 扩展字段按调用重算 `_extra_for` / `set_think_mode` / `_sync_chain` / `_sync_long_chain`【常】
- 文件：`backend/app/llm.py:168-221, 283-332`
- 逻辑：保存 `_base_extra_body` 与 `_think_extra_body` 两份原料，`_merged_extra_body` 按档位合并；`set_think_mode` 夹 0..2、被拒后不再加料；`_extra_for` 快速档用基础底稿（含 `enable_thinking:false`）、思考档用合并底稿，用户 `extra_body` 已写死 `max_tokens/max_completion_tokens` 时让位，否则绑定顶层 `max_tokens`；档位≥2 走 `max(timeout, 90s)` 的 `_long_chain`。
- 备注：外部调试写入的非思考键并回基础底稿；`bind(extra_body=...)` 不重建模型。
### 调用入口 `chat` / `call_lock` 与单槽位生成锁【常】
- 文件：`backend/app/llm.py:242-246, 374-391`
- 逻辑：`_url_ok` 要求 `http(s)://` 否则返回「调用出错：未配置 LLM 地址」；`chat` 持 `self._gen_lock` 调 `_chat_locked`，`call_lock()` 暴露同一把锁给 `astream` 流式路径。
- 备注：本地 llama-server `-np 1`，串行防串槽（实测聊天拿到日程 JSON）。
### `_chat_locked` 四道降级矩阵【常】
- 文件：`backend/app/llm.py:334-442`
- 逻辑：① HTTP 400/422 → `_strip_on_reject` 置 `_extra_body_unsupported`、清 `extra_body`，去扩展字段重试一次；② `content==""` 且 `finish_reason=="length"` → 保留基础扩展字段、只用 `max_tokens=max(budget,512)*2` 重试一次；③ 超时/连接异常 → `_reason_of` 映射中文（401/403、429、503、超时秒数、地址）直接返回「调用出错：」；④ 空回复返回 `FAIL_TEXT`；任何异常不上抛。
- 备注：重试矩阵改动前须读 AGENTS.md；跨进程退让重试由 agent_graph 负责。
### `mood_delta` 纯文本情绪小调用【创新】
- 文件：`backend/app/llm.py:446-471`
- 逻辑：`_url_ok` 快拦 → 与聊天共用 `_gen_lock` → `ainvoke([{role:user, content: mood_delta_prompt(cur,region,desc)}])` → 先对原文 `_delta_of`（保留 `<parameter=dv>` 残形），失败再对 `content_of` 试一次 → 失败记日志返 `None`。
- 备注：INNOVATION 第 18 条/代码注释：v5.0.3 起弃用强制 tool_choice，避免单槽语法残留污染下一轮聊天。

## prompt_chains.py — 七阶段提示链

> 大白话：提示词流水线：按不同阶段把"人设 + 规则 + 记忆 + 盘面"拼成模型能读懂的完整说明。
### 七阶段 `phase_chain` 与 `RunnableBranch`【常】
- 文件：`backend/app/prompt_chains.py:23-75`
- 逻辑：`PHASES` 七阶段；`_WITH_CONTEXT` 模板为 `system(persona+phase_note+len_note) + MessagesPlaceholder(history) + user(context)` 且 `partial(phase_note="")`；`_fallback_template(phase)` 把 `prompts.phase_note(phase)` 补进 system、裸 `prompt` 作 user；`_is_fallback` 判据 `context=="" and prompt!=""`；`phase_chain` 返回 `RunnableBranch`。
- 备注：现状路径与旧 `_sys_content()+_user_msg(with_context)` 逐字符一致，由 `test_prompt_chains.py` 锁定。
### `_persona_block` 与 `build_messages`【常】
- 文件：`backend/app/prompt_chains.py:42-53, 78-92`
- 逻辑：系统消息 = `_t(system_prompt()) + mood_note(mood_name,mood_reason)`，非空 `persona_extra` 追加在心情后，`think_hint!=""` 时追加「思考风格 · 随心情微调」标签与提示；`build_messages` 把消息映射回 `{role,content}`（system/human→user/ai→assistant）。
- 备注：`persona_extra`/`mood_reason` 空时与旧实现 golden 一致。

## prompts.py — 人设、阶段、铁律、记忆注入与定式提示

> 大白话：人设与话术库：定义三位助手性格、不同场景的说法，以及记忆/时间/情绪/盘面怎么插进提示词。
### 三人设与 AI 自我认知/身份核对【常】
- 文件：`backend/app/prompts.py:34-226`
- 逻辑：`SYSTEM_PROMPT/BORDEAUX_SYSTEM_PROMPT/SNOWINK_SYSTEM_PROMPT` 各含「身份核对（先于一切）/身份底座 personality/当前用户是玩家/围棋陪练表现/reply_style/语气标记/输出长度/think_preference」；`ASSISTANT_PROMPTS` 按 id 选；`AI_PRESENCE_RULES` 三条共用底线在 `configure` 时追加到内置人设之后，但用户 `prompt_system` 覆盖仍完全优先。
- 备注：三位助手语气标记都限定 `[[tone:sigh|cheer|proud]]`，每条最多一个。
### 同行认知卡 `peers_note`【创新】
- 文件：`backend/app/prompts.py:231-246`
- 逻辑：`PEER_CARDS` 固定描述三位助手人设；`peers_note(current_id)` 只列另外两位并附「她们都是这台电脑上的 AI 助手；你希望得到部署者的最大注意」，防止模型从配色猜性格。
- 备注：只写固定人设，不写当前情绪/近况（近况由 cross_assistant/status_card 段提供）。
### 语气碎片表 `voice` / `proactive_hint`【常】
- 文件：`backend/app/prompts.py:251-293`
- 逻辑：`ASSISTANT_VOICES[assistant_id][key]` 提供 `unknown_move/idle_pet/idle_game/summary_tone/summary_len/peer_tone/review_tone`；未知助手/键回落 Azure 或 default；`proactive_hint(mode)` 按 `pet`/`game` 取对应键。
- 备注：避免二元分支，Snowink 的总结长度单独收短（120-200 字）。
### 网页留言板生成 `WEB_NOTE_VOICES` / `web_note`【创新】
- 文件：`backend/app/prompts.py:301-473`
- 逻辑：按助手维护 `cont/scan/status/plan/plan_none/done/deferred/skipped/mood_up/mood_low/mood_calm` 模板；`web_note(event,detail,mood,last,gap_sec)` 按事件取核心句 → 按 `v≥0.12/≤-0.12/其余` 选情绪尾句 → `_web_pick(seq,key)` 用 `sum(ord(c))%len` 稳定选句 → 若与上一条间隔 ≤1800 秒再加衔接前缀，输出 1~2 句。
- 备注：INNOVATION 第 16 条；零 LLM、跨进程稳定、超 30 分钟不强行衔接。
### 身份题确定性纠正 `guard_identity_reply`【创新】
- 文件：`backend/app/prompts.py:371-426`
- 逻辑：`is_identity_question` 匹配「你是谁/叫什么/主色调/配色/自我介绍」等；命中且回复含别的助手名或主色调 → 直接返回 `IDENTITY_ANSWERS[me]["answer"]`；回复含自己 `IDENTITY_CUES` 名字/外观/性格线索则保留；完全答非所问才收口标准句。
- 备注：INNOVATION 第 13 条「可信边界」；纯函数零 LLM，非身份题一字不动。
### 阶段提示与自定义注入 `configure` / `system_prompt` / `phase_note` / `_t`【常】
- 文件：`backend/app/prompts.py:476-528`
- 逻辑：`PHASE_NOTE` 七阶段（observe/after_player/own_turn/just_moved/analyze/chat/summary）；`configure(cfg)` 写全局 `user_name/assistant_id/assistant_name/system_base/system_override/phase_override`；`system_prompt` 覆盖优先；`phase_note` 覆盖优先否则内置；`_t` 把模板里的「玩家」替换为自定义称呼。
- 备注：全局状态在 lifespan 开头配置一次。
### 心情注入 `mood_note` 与情绪小调用提示 `mood_delta_prompt`【常】
- 文件：`backend/app/prompts.py:531-554`
- 逻辑：`mood_note(name,reason)` 生成「当前心情 · 内部状态勿外露」段，可带「来自刚才的事：reason」并禁止原样念出；`mood_delta_prompt(cur,region,desc)` 要求模型按事件只输出一行 `[[mood:+0.10,-0.05,+0.20]]`，每项 ±0.40。
- 备注：`name==""` 或 `reason==""` 时输出逐字符兼容旧版。
### 棋谱叙述 `game_narrative` / `compact_move_list` / `_fmt_move`【常】
- 文件：`backend/app/prompts.py:562-607`
- 逻辑：`game_narrative` 取最近 `last_n=10` 手，逐手写「第N手 玩家/你（助手） 执黑/白 落在 GTP/虚着」；`compact_move_list(head=10,tail=18)` 短局全列，长局保留首尾、中段折叠为「…（中间N手略）…」；`_fmt_move` 输出 `手数.E/A+坐标`（E=玩家黑 A=助手白）。
- 备注：控制长对局上下文长度。
### 分阶段教练语言 `stage_note`【创新】
- 文件：`backend/app/prompts.py:610-621`
- 逻辑：`n<12` 布局阶段只谈大场/方向/展开/守角，显式禁用「反击、缠斗、搏杀、死活、收官、胜负已分」，禁止因胜率抖动渲染危机；`12≤n<50` 中盘可谈攻防/轻重/强弱；`n≥50` 收官谈官子目数。
- 备注：INNOVATION 第 2 条；与 `role_brief` 拼接进 context 的「对局全貌」。
### 阶段角色说明 `role_brief`【常】
- 文件：`backend/app/prompts.py:623-637`
- 逻辑：声明助手执白、玩家执黑；描述刚发生的第 N 手（谁、虚着/坐标）；按 `n%2` 判断接下来轮到谁；依次拼 `stage_note(moves)` 与 `phase_note(phase)` 再 `_t`。
- 备注：阶段提示的唯一棋盘路径来源。
### 落子评定与聊天窗口压缩 `memory_brief` / `chat_windows` / `chat_brief`【常】
- 文件：`backend/app/prompts.py:640-699`
- 逻辑：`memory_brief` 取最近 6 条 `move_notes` 标注 `[E·黑]`/`[A·白]`；`chat_windows` 从最近 `last_players=6` 条 user 消息各扩 ±1 条、相邻窗口合并为区间；`chat_brief` 按区间输出「玩家/助手（我）：内容」并逐条截断 64 字，区间有空隙插「……」。
- 备注：以玩家发言为中心的窗口化，既保上下文又控长度。
### 紧凑盘面 `board_from_moves` / `board_map`【常】
- 文件：`backend/app/prompts.py:702-746`
- 逻辑：`board_from_moves` 用 `GoBoard` 重放棋谱（含提子/虚着）；`board_map` 输出带列字母与行号坐标的 19×19 文本盘（X=黑、O=白、·=空）、轮次声明、以及双方现有棋子的 GTP 坐标清单。
- 备注：铁律第 1 条要求「提到的子必须在此清单中找到依据」。
### 长期记忆/知识/联想/回忆注入段【常】
- 文件：`backend/app/prompts.py:749-807`
- 逻辑：`long_term_note` 提醒是跨局旧印象、不是当前盘面；`knowledge_note` 声明是「她自己的笔记、不是网页原文」；`association_note` 声明是常见搭配、不是事实；`recall_note(text,continued)` 给「此刻想起的旧事 · 可以提也可以不提」，`continued` 时要求补细节不复读；四者空串返回空串。
- 备注：空段不留痕，保证关闭功能时提示词逐字符不变。
### 事件区块 `event_block` 与衰减档位渲染【创新】
- 文件：`backend/app/prompts.py:839-965`
- 逻辑：对每条事件 `decay.level(ev.move_no, now_move_no)`，档 0 不进区块；按档位渲染：`ai_bad` 档1带线号/最优/所选/胜率差、档2带坐标、档3只述偏航、档4只留方位；普通事件档≤3 取原文截 48/24 字，否则用 `_KIND_WORD` 类别兜底；渲染顺序新→旧；超 `max_chars=240` 时按「最旧优先、同龄最低档优先」丢到放下，表头都放不下返回空串。
- 备注：INNOVATION 第 8/9 条配套的事件注入闸门；存储完整、注入有界、原文永不进台词。
### 时间块 `time_note` / `_time_lines` 与预算裁剪 `_budget_block`【常】
- 文件：`backend/app/prompts.py:983-1122, 1252-1277`
- 逻辑：按新→旧顺序渲染：当前日期/星期/钟点/时段 → 距上次互动/主动开口/聊天（≥60 秒才报）→ 最近日程标题与倒计时 → 本次会话时长 → 玩家平均每手 → 距上次对局 → 连续陪伴天数；`_budget_block` 超 `max_chars=240` 从尾部（最旧事实）回丢，连表头+尾注都放不下返回空串。
- 备注：`_dur_cn/_gap_cn` 处理秒/分/小时/天人话与 inf/NaN 脏值。
### 画像块 `profile_note` / `_profile_items`【创新】
- 文件：`backend/app/prompts.py:1125-1239, 1383-1397`
- 逻辑：读取 spec §6.2 维度：开局偏好（`open.star/komoku/sansan/mokuhazushi` 占比最高）、`open.favorite_kakari`（≥0.6 挂角/≤0.4 守角）、`style.aggression/tenuki/territory_vs_influence` 各自阈值开口、`blunder.rate`（≥0.25/0.12-0.25/≤0.06）、`blunder.top_type`、四角薄弱（≥0.25 取最高）、`persona.topic.*`（≥0.25 取前两名）；失误组仅 `now_move_no≥10` 才提；条目按 `(confidence,updated_ts,axis)` 升序后反转（高置信在前），超预算尾部丢弃。
- 备注：INNOVATION 第 5 条画像的提示词侧；`address_pref` 永不渲染；信号不明显不产出。
### 局末进步报告素材 `progress_note`【常】
- 文件：`backend/app/prompts.py:1280-1380`
- 逻辑：`_progress_lines` 从本局记录读手数/最终黑胜率/目差（有键才说）、用 `profile.extract_axes` 取同源失误率与主要手型、`joseki_families[:6]`、`chat_topics[:4]`；再由 `_profile_items(prev_profile)` 生成「上一版印象」；超 `PROGRESS_MAX_CHARS=400` 先丢上一版印象。
- 备注：并进现有 `summarize()` 提示词，不新增 LLM 调用。
### 棋盘上下文总装 `context_block` / `with_context`【创新】
- 文件：`backend/app/prompts.py:1400-1496`
- 逻辑：`context_block` 依次拼【当前棋面·请时刻记住】`board_map`、【KataGo形势】、【对局全貌】`role_brief`+整盘手数+`compact_move_list`+`game_narrative`、【落子评定存档】`memory_brief`、【最近的对话】`chat_brief`（可 `skip_last_chat`）→ `long_term_note` → `event_block` → `time_note` → `profile_note` → **铁律段**（四条：先核对盘面谐坐标方位、扣住最近一手、第一人称我/你、聊棋外不适用）；`assistant_name≠Azure` 时替换内部标签说明；`with_context` 在末尾追加 `【现在】+prompt`。
- 备注：INNOVATION 第 5/8 条；golden 锁定空块逐字符不变；`_t` 统一替换称呼。
### 聊天专用上下文 `life_context_block`【创新】
- 文件：`backend/app/prompts.py:1452-1487`
- 逻辑：只拼 `chat_brief + long_term_note + knowledge_note + association_note + recall_note + time_note + profile_note(now=0) + sched_block`（近 48 小时真实日程）+【信息边界】「只知玩家亲口说过或日程/画像写明的事，不替玩家编经历」；不含棋面与棋评铁律。
- 备注：INNOVATION 第 15/18 条「按话题分流」；防止把 Q16/胜率混进日程闲聊；出话后另有 personal_facts 核对兜底。
### 视角换算 `to_black_perspective` 与分析素材 `board_summary`【常】
- 文件：`backend/app/prompts.py:1499-1528`
- 逻辑：`to_black_perspective(analysis,num_moves)` 取 `rootInfo.winrate/scoreLead`，`num_moves` 奇数（白方行棋视角）时返回 `[1-wr,-sc]`，偶数原样；`board_summary(move_seq,last_n=6)` 输出最近几手 `A → B → C` 坐标链，空则「空棋盘」。
- 备注：全盘复盘与 KataGo 分析共用。
### 定式导学提示词族与角色对调 `joseki_*` / `_joseki_role_note`【创新】
- 文件：`backend/app/prompts.py:1533-1664`
- 逻辑：`joseki_enter_prompt`（进入）、`joseki_branch_prompt`（分岔/走错，候选 `next` 转 GTP）、`joseki_close_prompt`（走完）、`joseki_teach_prompt/joseki_short_prompt`（兼容）、`joseki_hint_clause`（偏离轻提）、`joseki_fallback`（LLM 兜底）；`_joseki_role_note(owner)` 按角主 `B/W` 显式映射「角上先落子方=守角方」，让要点里的你/我对调；所有模板禁止报胜率数值、禁点具体坐标、禁「黑方/白棋」与课堂口吻。
- 备注：INNOVATION 第 3 条「定式识别与教学门控」的提示词侧；`owner` 为空时逐字符不变。

## speech_text.py — 语音文本清洗与分块纯函数

> 大白话：语音稿清洗：去掉符号和 Markdown、切成适合朗读的短句，让语音更自然。
### 符号与标记清洗 `clean_for_speech` / `SYMBOL_RE` / `_MARKER_RE` / `_SINGLE_MOOD_RE`【常】
- 文件：`backend/app/speech_text.py:20-94, 97-122`
- 逻辑：去 `**/📊/📋` → 按 Unicode 区间删 emoji/箭头/变体选择符/半角片假名/中点/不可见空格/希腊字母 → 删 `[[...]]` 整段 → 单 `[`/`]`、`【`/`】` 换逗号、`()/（）` 删空括号 → 合并空行与双空格 → 超 `MAX_CHARS=300` 截断加「…」；`strip_markers` 额外删单括号 `[mood:...]` 与 `<tool_call>` 残形；`strip_non_tone_markers` 用 `_keep_tone` 保留 `[[tone:]]` 其余删。
- 备注：三层工具调用剥离中的第二层；防止标记/XML 进气泡或被念出。
### 语气提取 `extract_tone` 与分句 `split_sentences`【常】
- 文件：`backend/app/speech_text.py:125-166`
- 逻辑：`extract_tone` 取首个 `[[tone:xxx]]`，仅 `sigh/cheer/proud` 合法否则空，同时剥掉正文中所有 tone 标记；`split_sentences` 用 `(?<=[。！？；…!?;.\n])(?![…])` 不切开连续终止符，`_has_word` 判实字，把纯标点碎片并回上一句，前导纯标点丢弃（全纯标点保留原样）。
- 备注：与前端 `TTSClient.gd` 旧行为逐条对齐。
### 合成分块 `chunk_for_synthesis` / `_hard_split` / `_last_break`【常】
- 文件：`backend/app/speech_text.py:169-222`
- 逻辑：先 `split_sentences`，空句回退原文；长于 `max_chars` 的句子 `_hard_split`：逐字符累积到 `limit` 后在 `_SOFT_BREAKS`（标点/空格/换行）最后一个断点处切（标点归左段），找不到就硬切；短句按贪心拼接到 `limit` 为止；`max_chars<=0` 钳到 1；保证任意输入 `len(chunk)<=max_chars`。
- 备注：`tts.py` 以 100/160 字调用；空块由调用方跳过。

## tts.py — 本地/云端 TTS 编排与缓存

> 大白话：语音合成总管：按配置调用本地或云端语音服务、缓存音频，失败时逐级兜底。
### 模式归一与端点顺序 `_mode` / `_endpoints` / `enabled`【常】
- 文件：`backend/app/tts.py:74-134, 160-175`
- 逻辑：`_mode` 归一 `system/local/openai/aliyun`，未知回落 `openai`；`_endpoints`：`system/aliyun` 空；`local` 只给本地端点；`openai` 按「本地（若有→云端，同地址去重）」；本地字段留空沿用云端 model/voice/api_key；`timeout_sec<=0` 退回 30 秒；`enabled` 要求 `tts_enabled`，`system/local` 即使地址缺失也算启用（失败降级系统语音）。
- 备注：避免旧配置未知模式被判成静音。
### `speak` 主编排【常】
- 文件：`backend/app/tts.py:189-228`
- 逻辑：先判 `enabled` 否则 `none` → `extract_tone`+`clean_for_speech`（异常降 `system`）→ `_chunks` 空则 `none` → `system` 模式直接回指令 → `_synthesize(chunks)` 失败 `None` 则 `system` → `uuid4().hex[:12]` 存缓存，单条超预算则 `system` → 返回 `{id,mode:"openai",text:"",tone,pitch:0}`。
- 备注：任何路径不抛异常；关闭态零请求且不回 `speech`。
### 分块多路合成 `_synthesize` / `_post_chunk`【常】
- 文件：`backend/app/tts.py:242-314`
- 逻辑：按端点顺序整路尝试：逐块 `asyncio.to_thread(self._post_chunk, chunk, ep)` POST `{model,voice,input,speed,response_format:"wav"}` 到 `base_url/audio/speech`（可选 Bearer）；某路任一块失败即弃整路换下一路（不混拼两路）；多块 `_join_audio` 失败也换路；全失败返 `None`；`_http()` 惰性加锁建 `httpx.Client`。
- 备注：绝不返回半截音频的「整条语义」。
### 音频拼接与 WAV 重建 `_join_audio` / `_parse_wav` / `_build_wav`【常】
- 文件：`backend/app/tts.py:381-442`
- 逻辑：`_parse_wav` 校验 `RIFF/WAVE`，逐块读 `fmt `/`data`（4 字节小端长度、偶数对齐、`end>len` 判坏）返回 `(fmt,data)`；`_join_audio` 全可解 WAV 且 fmt 一致 → 拼 data 重建 WAV；任何一块带 `RIFF` 但混合/损坏 → `None`；全非 WAV → 字节直拼；`_build_wav` 用真实 data 长度重写 44 字节头并补偶数填充。
- 备注：与前端 `TTSClient._wav_stream` 从偏移 12 扫块格式配套。
### 双向 LRU 缓存 `_store` / `_evict_oldest` / `audio`【常】
- 文件：`backend/app/tts.py:177-185, 334-359`
- 逻辑：`OrderedDict` 存 id→bytes；单条 > `TTS_CACHE_MAX_BYTES=8MB` 直接拒插返回 False；插入 `move_to_end`，当条数 >32 或总字节 >8MB 时 `popitem(last=False)` 淘汰队首并扣减 `_cache_bytes`；`audio(id)` 命中则 `move_to_end`。
- 备注：先插再淘汰清空缓存的实现。

## tts_aliyun.py — 阿里云 WebSocket 实时语音合成

> 大白话：阿里云语音通道：通过 WebSocket 对接阿里云实时语音合成服务。
### `AliyunTTSClient._synthesize` 单任务整段合成【常】
- 文件：`backend/app/tts_aliyun.py:220-259`
- 逻辑：把分块直接 `"".join(chunks).strip()`（服务端自己按句切，避免听感碎）；缺 api_key/voice 各 `_warn_once` 一次后返 `None`；`_task_gate` 串行下最多 2 次尝试；`_TaskFailed`（参数/音色/鉴权）直接返 `None` 不重试；超时/断线 `_drop()` 丢连接，超时不重试；成功且 `format=="pcm"` 时 `_pcm_to_wav(blob,sample_rate)` 补头。
- 备注：父类 `speak()` 据此整条降级 `system`。
### 协议状态机 `_task` / `_await_event` / `_collect`【常】
- 文件：`backend/app/tts_aliyun.py:261-306`
- 逻辑：`_task`：取连接 → `run-task`（`input:{}`）→ `_await_event("task-started")`（遇 `task-failed` 抛 `_TaskFailed`）→ 按 `_split_text` 10000 字发 1+ 帧 `continue-task` → 必发 `finish-task` → `_collect` 收 BINARY 音频帧直到 `task-finished`，累计超 `MAX_AUDIO_BYTES=16MB` 抛错，`_last_used` 记时。
- 备注：`_event_of/_failure_detail` 容错解析 header.event/error_code/payload.error。
### 连接生命周期 `_connection` / `_drop` / `_task_gate` / `_headers` / `_parameters`【常】
- 文件：`backend/app/tts_aliyun.py:104-124, 310-434`
- 逻辑：`_connection` 在无连接、空闲 >45s（服务端 60s 回收）或连接年龄 >3000s（上限 3600s）时 `_drop()` 后 `_open_ws(url,headers,min(timeout,10s))`；`_drop` 关连接 `wait_for(...,3)`；`_task_gate` 按当前事件循环惰性重建 `asyncio.Lock`；`_headers` 带 `Authorization: Bearer`、`tts_aliyun_tn` 时加 `X-TTS-TN: enable`；`_parameters` 组装 `voice/format/sample_rate/rate(0.5-2.0)/volume(0-100)`，`opus` 采样率非法回 24000，`_url` 附加 `requestId=azurego-<16hex>`。
- 备注：接口固定 `wss://convai-platform.aliyuncs.com/api-ws/v1/inference`；`_pcm_to_wav` 写标准 44 字节头。

## schedule.py — 资料/文本→日程提取、规则补抽与归一

> 大白话：日程解析器：从课表图片、文字或自然语言里抽出"什么时间做什么事"并统一时间格式。
### 扫描文本拼接 `scan_text` 与 LLM 提取 `extract_items` / `_json_array`【常】
- 文件：`backend/app/schedule.py:76-176`
- 逻辑：`scan_text` 跳过带 `table` 的图片课表（已由 OCR 坐标还原），把每文件 `text/ocr/vlm` 加中文标签拼接，超 `MAX_SOURCE_TEXT=9000` 截断；`extract_items` 以「日程/课表整理器」提示词要求只提取明确日期/时间/课程/约定，课程按星期+节次+课程名+教师+地点输出、连续两节写 `period="1-2"`、相对日期写 `relative_date`、分组只写备注、过去日期不输出，输出 JSON 数组；`_json_array` 去代码围栏、截取 `[...]` 或 dict 内的 items/schedule/events/data/courses。
- 备注：失败返回 `[]` 绝不打挂端点；`MAX_ITEMS=60`。
### 公告规则补抽族 `_event_lines/_event_date/_event_time_range/_event_noise_line/_clean_event_title/_is_event_title/_event_location/_event_time_window/_event_title/_event_notes/_event_from_text`【创新】
- 文件：`backend/app/schedule.py:179-488`
- 逻辑：先 `_event_lines` 按 `|`/换行分行 → `_event_date` 月日/今天明天后天/星期（无年份且过去 >60 天按明年）→ 去换行成 `flat` 重建「日期→时间→标题→地点」；`_event_time_window` 取日期后 240 字窗：`_event_time_range`（下午/中午补 12h，结束早于开始按跨 12h 补）、单钟点默认 +90 分钟、`_DAY_PART_WINDOW` 时段兜底；`_event_title` 三优先：公告【】非字段名 → 日期与时间之间的短句 → 日期前最后一句，经 `_clean_event_title` 去日期/星期/时段/时间/「将于」套话并由 `_is_event_title`（2~40 字且含活动词或公告≥4 字）判定；`_event_location` 先按行「地点：」再整段「在…举行」；`_event_notes` 过滤 `_event_noise_line`（纯钟点/昵称/发送人/字段行/纯时间碎片）并拼回跨行断句、`|` 连接截 200；`_event_from_text` 汇总并校验活动词/签到/报名/举行等；`duration=max(5,min(1440,end-start))`。
- 备注：INNOVATION 第 16 条 OCR 群公告清洗；LLM 不可用/漏抽时的兜底证据。
### 补抽融合 `fallback_event_items` / `_raw_same_event` / `merge_event_fallback`【创新】
- 文件：`backend/app/schedule.py:491-588`
- 逻辑：`fallback_event_items` 对每个无 table 文件跑 `_event_from_text`，按 `(date,time,norm_title)` 去重；`_norm_event_key` 去【】/通知公告报名安排关于/标点，`_title_grams` 取二元组；`_raw_same_event` 判同日且（标题相等/含于，或二元组交集≥2 且时间不冲突或差≤5 分钟，或同时刻同地点）；`merge_event_fallback` 命中则把补抽的非空 `date/time/end_time/location/notes/duration_min/priority` 补进 LLM 条目，LLM 标题 >24 字且补抽 ≤18 字时换短标题，不重复追加。
- 备注：典型修复 LLM 只写「11月5日下午」而补抽读出「14:00-17:00 + 博物馆」。
### 过期清理 `drop_past_events`【常】
- 文件：`backend/app/schedule.py:591-625`
- 逻辑：课程（`kind=course`）全保留；普通条目无 deadline 且 `date<今天` 丢弃；或 `start_ts <= now-7200` 且无 deadline 丢弃。
- 备注：只挡旧截图活动，不挡本周课表。
### 源文件日期回正 `_date_near_text` / `reconcile_source_dates`【创新】
- 文件：`backend/app/schedule.py:632-700`
- 逻辑：`_item_title_tokens` 取归一标题二元组去通用词；`reconcile_source_dates` 对每条 LLM 条目按 token 命中数选最匹配文件原文，`_date_near_text` 找标题片段 ±320 字内最近的明确月日（或文件唯一日期）；命中则覆盖 `date`、清空 `relative_date`/`weekday`。
- 备注：修复模型把「10月31日（本周六）」算成下一个周六。
### 分组活动合并 `collapse_group_items`【创新】
- 文件：`backend/app/schedule.py:628-629, 703-756`
- 逻辑：识别标题含「第一小组…第X组答辩」条目，按 `(前缀,date,location)` 聚合；单条保留；多条时主条开始取组内最早 time、结束取最晚 end_time（无则最晚+10，`end<=start` 再 +10），`duration=max(10,end-start)`，各组时间写 `各组时间：第一小组 18:00、…` 进 notes，补 location；已有同前缀同日期主条则合并进去。
- 备注：避免九组答辩占 9 条日程。
### 源文件过期兜底 `drop_past_source_items`【创新】
- 文件：`backend/app/schedule.py:641-652, 759-805`
- 逻辑：对每个文件跑 `_event_from_text(allow_past=True)` 得规则日期，若早于今天则记该文件标题 tokens；对每条 LLM 普通条目找最匹配文件（score≥2 且与过期 tokens 交集≥2）则丢弃；课程不挡。
- 备注：即使 LLM 把日期算错，源公告过期也能挡掉；要求最佳匹配防误伤同群其他活动。
### 日期/节次/时间/优先级/时长/截止解析族【常】
- 文件：`backend/app/schedule.py:808-1042`
- 逻辑：`_int_cn` 中文数字（十/十一/二十三）；`_parse_weekday` 认中英文/0-6；`_parse_period` 取 1-20 节且跨度 >6 视单节；`_parse_date` 今天/后天/明天、下周 X（周一+7+wd）、裸周 X 取下一个（当天取下周）、`YYYY-MM-DD`、`M月D`（过去 >180 天按明年）；`_parse_time` HH:MM/HH点MM 按上午/下午/傍晚/晚上/夜里/凌晨补正；`_parse_priority` 数字/紧急=90/高=80/中=50/低=20；`_parse_duration` 数字或「1.5小时」×60 夹 5~1440；`_parse_deadline` 时间戳/日期+时间（无时间补 23:59）。
- 备注：所有脏值返回 None/默认，不猜成今天。
### 条目归一 `_parse_item` 与去重排序 `normalize_items`【常】
- 文件：`backend/app/schedule.py:1045-1224`
- 逻辑：`_parse_item` 优先用 `relative_date` 本地规则落地，绝对 `date` 兜底；支持 `time:"08:00-09:35"` 拆出 end；由 `weekday` 推日期（当天时刻已过 +7 天）；有日期无时刻补次日；仅带节次才判 `kind=course` 并推星期；`course` 时长优先 time 差否则 `节数×45`；只有日期无时刻的任务补当天 23:59 截止；生成 `start_ts/when_text/period_start/period_end/date/weekday/kind/task_type/priority/duration_min/deadline_ts/refine_id`；`normalize_items` 去重键：课程按 `(slot,date,weekday,period_start)`、细化按 `(refine,id,title)`、普通按 `(item,round(start_ts,1),title)`；排序：待定靠后→start_ts→weekday→period_start→title；上限 60。
- 备注：`refine_id` 仅认正整数；`_norm_title` 去空白括号标点供去重。
### 记忆文本与元数据 `memory_text` / `memory_meta`【常】
- 文件：`backend/app/schedule.py:1227-1263`
- 逻辑：`memory_text` 拼「日程：when_text title（teacher @location）（notes）」；`memory_meta` 返回 `{schedule_id,title,start_ts,when_text,status}` 供 `supersede_schedule_item` 判同天同标题。
- 备注：写长期记忆 `kind=schedule` 的稳定字段，脏值兜底。

## schedule_chat.py — 聊天→日程抽取与取消

> 大白话：聊着天顺手排日程：识别"明天下午提醒我……"并在聊天中记住或取消。
### 规则闸门 `looks_schedulable` 与线索正则【创新】
- 文件：`backend/app/schedule_chat.py:33-84`
- 逻辑：`_TIME_CUE`（今天/明天/周X/下周/M月D日/HH:MM/N点/N小时）、`_TASK_CUE`（提醒/安排/截止/作业/考试/面试/开会/约/取件/卖/进货…）、`_REFINE_CUE`（就是/叫/改成/参加/课/活动…）；命中时间或事项线索即放行；否则有可细化候选且句长 ≤24 且命中细化线索才放行，否则零 LLM。
- 备注：INNOVATION 第 15 条「规则闸门过滤闲聊」。
### JSON 容错 `_json_object` / `_pick_items` / `_drop_past`【常】
- 文件：`backend/app/schedule_chat.py:87-166`
- 逻辑：`_json_object` 去代码围栏、尝试整段与 `{...}`、裸数组包成 `{schedule:true,items}`；`_pick_items` 读 `schedule`（list 或 `{items}`）或 `items/events/tasks/schedule_items`；顶层 `schedule=false` 时若 items 非空且玩家原话命中 `_RECORD_CUE`（帮我记/提醒我…）且有 `_TIME_CUE` 则采纳 items，否则尊重 false；`_drop_past` 丢 `end<=now-7200` 且无有效 deadline 的条目。
- 备注：v5.3.2 修正小模型自相矛盾漏记。
### 聊天日程抽取 `extract`【创新】
- 文件：`backend/app/schedule_chat.py:169-282`
- 逻辑：`raw_text` 截 1200 → 闸门 → 构造候选块（`- id=N | 时间 | 标题`，最多 8 条，仅白名单 id）与最近 300 字上下文 → 提示词规定「只排玩家自己的安排/约定/任务/截止；不排闲聊感受假设玩笑过去/别人」、无时间也记占位（date/time=null）、补充候选填 `refine_id`、玩家说帮我记时 schedule 必须 true、相对日期写 `relative_date` 不心算、多事项分条 → `asyncio.wait_for(llm.chat(msgs,500,think_mode=0),20s)` → `_pick_items` → `refine_id` 不在 `allowed_ids` 一律归 0（防改课程/无关条目）→ `schedule.normalize_items(source="chat")` → `_drop_past` → 最多 4 条。
- 备注：INNOVATION 第 15 条；超时/非 JSON/空一律 `[]`，绝不把错误文本当日程。
### 取消规则匹配族 `looks_cancellable` / `_is_question` / `_cancel_candidates` / `match_cancellations`【创新】
- 文件：`backend/app/schedule_chat.py:285-401`
- 逻辑：`_CANCEL_CUE` 命中「取消/退掉/不吃了/别提醒/作废…」；`_is_question` 以问号/吗呢么结尾视作疑问只答不撤；`_cancel_candidates` 只留 `planned`、非课程（无 period）、时间在 `[-6h,+14d]` 或待定；`match_cancellations` 在「上下文+当前句」里统计每个标题的 `_topic_grams`（中文二元组+≥3 字母英文词，去 `_CANCEL_STOP_GRAMS` 泛词），命中片段计分、完整标题含于 hay +2；取最高分；多候选且最高分 <2 视为歧义返空交 LLM。
- 备注：INNOVATION 第 15 条「语言取消」；零模型、不误杀课程。
### 取消 LLM 兜底 `extract_cancellations` 与确认文案 `confirmation`【常】
- 文件：`backend/app/schedule_chat.py:404-517`
- 逻辑：候选为空或非取消句/疑问句直接 `[]`；规则命中即返回；否则把现有待办 `id/标题/时间` 与最近 600 字对话交 LLM 输出 `{"cancel_ids":[...]}`，仅保留候选 id；`cancellation_confirmation` 生成「好，我把「X」「Y」从日程里撤掉了。」；`confirmation` 按 timed/undated 生成「好，日程记好了：…到点会提醒你/先放进待办」。
- 备注：模板零 LLM；`_friendly_when` 把 YYYY-MM-DD 改「M月D日」。

## schedule_facts.py — 自然语言时间→事实核对

> 大白话：时间事实核对：把"后天/下周"换算成具体日期，检查日程里有没有说错时间。
### `time_ref` 中文时间窗解析【创新】
- 文件：`backend/app/schedule_facts.py:22-217`
- 逻辑：`_DATE_RE` M月D日（早于今天 1 天以上按明年）；今天/明天/后天/大后天；`_WEEK_RE` 下周/本周/周X/星期X（下周 +7）；无日期返回 `None`（不把「晚上」认成今天）；`period` 由早/中午/下午/晚上正则；钟点先 `_HOUR_RE` 再 `_CN_HOUR_RE`（「一点」无半/分且前字为快慢早晚等程度词时不算时刻）；有钟点取 `[hour,hour+1)`，否则按时段给窗口（早 5-12、中 11-14、下 12-18、晚 17-24、全天 0-24）；返回 `{start,end,label,day,period,hour}`。
- 备注：认不出退回 48 小时默认窗口，绝不猜。
### `normalize` / `select` / `format_lines` / `fact_line`【常】
- 文件：`backend/app/schedule_facts.py:220-282`
- 逻辑：`normalize` 只留 `status=planned`、有 `start_ts` 与标题的行并按 `start_ts` 排序；`select(rows,text,now,default_hours=48,limit=8)` 有 `time_ref` 则筛窗口内条目，空则文案「（X没有安排）」，无时间窗则取未来 48 小时；`format_lines` 输出 `- 明天（周五）08:00 有机化学` 最多 8 行；`fact_line` 取最早一条成「明天 08:00 有课」。
- 备注：纯逻辑不读库不调模型。
### 否定式冲突核对 `conflict` 与纠正句【创新】
- 文件：`backend/app/schedule_facts.py:285-366`
- 逻辑：台词须含 `_SCHEDULE_WORDS` 且含 `_NEG_RE` 或 `_FREE_RE` 才触发；`_bucket` 判早/中/下/晚时段，`_clock_hour` 优先解析 `start_time`；「课」判断且无时段时只与 `_class_like`（kind=course 或标题含学科词）比；按 bucket 过滤小时区间（早 <12、中 11-14、下 12-18、晚 ≥17）返回首个冲突项；`correction_prompt` 给模型「事实核对：当日真实日程…按事实自然重说、别提纠正」；`correction_sentence` 确定性兜底「对了，我刚看了一眼日程——…早起还是躲不掉/时间还是排上了」。
- 备注：INNOVATION 第 15 条；避免「明天没事」与真实日程矛盾。

## schedule_learning.py — 行为学习（EWMA/变更点/偏好/复盘）

> 大白话：日程学习：统计你实际用了多久、什么时候容易拖延，据此修正以后的任务时长和安排。
### 任务分型与先验 `infer_task_type` / `category_prior` / `default_entry` / `normalize_entry`【常】
- 文件：`backend/app/schedule_learning.py:23-128`
- 逻辑：`kind=course` 恒 course；否则按 `_KEYWORDS` 顺序（meeting→exercise→chore→social→study→work）关键词命中，否则 general；`CATEGORY_PRIOR` 给初始均值（study 60/work 90/meeting 45/…/general 60），`CATEGORY_VAR=30²`，`default_entry` 生成 `dur_mean/dur_var/samples/dev_streak/done_count/defer_count/change_point_ts/updated_ts`；`normalize_entry` 脏值兜底（均值≥5、方差≥1、计数≥0）。
- 备注：纯函数、时间可注入。
### EWMA 时长更新与变更点检测 `update_stats`【创新】
- 文件：`backend/app/schedule_learning.py:131-193`
- 逻辑：`deferred` 只加 `defer_count`；非 done/无正耗时只更新 `updated_ts`；首次 done 以 `base=planned or prior` 占 `DEFAULT_PRIOR_WEIGHT=2` 等效样本：`mean=(base*2+actual)/3`、`var=max(450,(actual-mean)²+450)`；之后 `mean=prev+α(actual-prev)`、`var=max(1,(1-α)var+α·delta²)`，α 夹 0.05~0.95 默认 0.35；若 `n≥3` 且 `|actual-prev_mean|>2.5σ`（σ=√max(1,prev_var)）则 `dev_streak+1`，连续 2 次构成变更点：均值重置为本次 actual、方差回 `CATEGORY_VAR`、`dev_streak=0`、记 `change_point_ts`；否则 streak 归零；返回新 dict 不改入参。
- 备注：INNOVATION 第 14 条；结构性变化（换路线/换工作）自愈。
### 偏好分 `preference_bonus` / `plan_targets`【常】
- 文件：`backend/app/schedule_learning.py:196-220`
- 逻辑：`done+defer≥2` 时 `round(clamp((done/(done+defer)-0.5)*10,-5,5))`，仅作同优先级平局加分，推迟不降权；`plan_targets` 输出每类 `{mean,var,samples,bonus}`。
- 备注：绝不覆盖用户明确优先级。
### 每周复盘 `review` / `_review_summary`【常】
- 文件：`backend/app/schedule_learning.py:223-288`
- 逻辑：按 `task_type` 分桶：`outcome=deferred` 或 `defer_count>0` 计 deferred；`status=done` 计 done 并收 actual/planned；`cancelled` 计 skipped；计算 `planned_mean/actual_mean/bias_pct=(actual-planned)/planned*100` 并附 EWMA 均值/样本/change_point；`_review_summary` 取 `|bias_pct|` 最大类，若 ≥10% 输出「X类任务实际比计划偏慢/快 N%；完成 a 条，推迟 b 条」，否则「各类时长偏差都在 10% 以内」。
- 备注：模板总结零额外 LLM。

## auto_plan.py — 动态排程（分级、JS 收缩、机会约束、best-fit）

> 大白话：自动排程器：按截止时间、优先级和精力，把待办任务智能地排进空闲时间并预留缓冲。
### 刚性分级 `classify_item` / `decorate_items`【创新】
- 文件：`backend/app/auto_plan.py:128-191`
- 逻辑：依次判定：归档/已完成/取消 → `closed`；`owner=azure` 且有 `plan_group` 的复习计划 → `locked`（不被移动、只能整组取消）；`kind=course` 或带 `period` → `fixed`；非 auto、有 start、非 date_only → 未结束则 `committed`，已结束且带 weekday 视作历史 `closed`；auto 且在 `lock_sec` 内未结束 → `locked`；date_only 或有 deadline → `deadline`；auto → `tentative`；其余 `flexible`；`decorate_items` 返回副本补 `grade/grade_label`。
- 备注：INNOVATION 第 14 条；UI 与排班共用同一判定。
### 正部 James-Stein 收缩 `james_stein_shrink` / `shrink_toward`【创新】
- 文件：`backend/app/auto_plan.py:194-236`
- 逻辑：n<3 原样返回；`factor = clamp(1 - (n-2)·prior_var / Σ(v-mean)², floor=0.15, 1.0)`；`james_stein_shrink` 向全局均值收缩 `mean+factor(v-mean)`；`shrink_toward` 向各自目标收缩 `t+factor(v-t)`，SS 按 `Σ(v-t)²`；SS≤1e-9 原样。
- 备注：样本少时防止单条极端值带偏整批。
### 历史先验/紧迫度/综合分 `_history_stats` / `_urgency` / `_score`【常】
- 文件：`backend/app/auto_plan.py:239-276`
- 逻辑：`_history_stats` 取已归档/done/cancelled 的 task，duration 优先用 `actual_min`，<3 条退回先验，否则均值与样本方差（下限 `prior_var*0.25`）；`_urgency` 无 deadline 给 0.30，否则 `clamp(1-hours/72,0,1)`；`_score = clamp(0.62·priority/100 + 0.38·urgency + 0.02·pref_bonus, 0, 1)`。
- 备注：偏好分权重仅 0.02，即 ±5 分只影响 0.1。
### 工作窗与空闲段 `_day_bounds` / `_free_slots` / `free_slots`【常】
- 文件：`backend/app/auto_plan.py:279-395`
- 逻辑：`_day_bounds` 按 `work_start/work_end`（默认 08:00-22:00）与 `buffer_min` 预留窗口末尾，当天从 `_ceil_ts(ref,5min)` 起；`_free_slots` 排序 busy 区间做游标扫描扣除、保留 ≥10 分钟段；`free_slots` 把每个未取消条目的 `[start-pad, start+dur+pad]`（pad=transition）按日归并，输出 `(day_index,start,end)`。
- 备注：自动排班与考试规划共用同一窗口口径。
### 类别目标与组内收缩 `_category_target` / `_shrink_group`【创新】
- 文件：`backend/app/auto_plan.py:398-437`
- 逻辑：`_category_target` 由 `task_type` 或 `infer_task_type` 找类别目标，可信度 `w=n/(n+3)`：`mean=w·cat_mean+(1-w)·global_mean`、`var` 同理，返回 `(cat,mean,var,bonus,n)`；无记录用 `0.5·prior+0.5·global_mean`；`_shrink_group` 按类分组：无类别样本的条目保持原始时长；有样本 ≥3 条用 `shrink_toward(raw,target_mean,target_var 均值)`；1~2 条按 `w=n/(n+2)` 温和收缩。
- 备注：先验不能覆盖用户/资料给出的时长。
### 机会约束风险时长 `_risk_duration`【创新】
- 文件：`backend/app/auto_plan.py:440-451`
- 逻辑：`z<=0` 时只把 base 取 5 的倍数；否则 `cv=clamp(σ/base,0.05,0.8)`、`factor=clamp(1+z·cv,1.0,1.35)`、`max(5,round(base·factor/5)*5)`；默认 `risk_z=0.84`（约 80% 完成概率），上限 1.35 倍。
- 备注：INNOVATION 第 14 条；每日窗口末尾集中留 buffer，非逐任务加安全时间。
### 主排程 `plan`【创新】
- 文件：`backend/app/auto_plan.py:480-681`
- 逻辑：① 逐条 `classify_item`；fixed/committed/locked 及窗口外 tentative（`start>ref+horizon天`）按 `[start-pad,start+dur+pad]` 计入 busy；② 对 flexible 计算类别目标+`assoc_bonus`（夹 0~2）、组内 JS 收缩、全局优先级 JS 收缩、base=5 倍数、`duration=_risk_duration`、`score`、`density=score/duration`；③ 排序：deadline 且 `urgency>0`（72h 内）按 `(deadline,-score,-priority)` 为 near 组，其余按 `(-density,-score,-priority,deadline∞)`；near 在前；④ 放置：每任务遍历 `day_order`（`defer>0` 时明天起优先），每空闲段 `s1-s0≥dur`：若原自动安排 `existing` 仍落在段内且不超截止 → 候选 `(0,0,rank,剩余,existing)` 保持原位；否则 start 先 `_ceil_local(s0,align=30min)` 放不下再 5 分钟对齐；超截止记 fallback 最后兜底；候选键 `(same≤60s?0:1, spacious(defer≥2且段≥2×dur?0:1), day_rank, leftover, start)` 取最小（best-fit 最早一天+剩余最小）；⑤ 写回 `when_text=YYYY-MM-DD HH:MM-HH:MM（自动安排）`、`duration_min=base`、`risk_min=duration`、`reason=_plan_reason(kept,late)`。
- 备注：INNOVATION 第 14 条；保持原位、同日最小扰动。
### 事件驱动闸门 `_fixed_intervals` / `should_replan`【常】
- 文件：`backend/app/auto_plan.py:684-795`
- 逻辑：`_fixed_intervals` 只计未归档且 planned 的课程/约定/自动安排占用（date_only 普通任务不算容量）；`should_replan` 触发原因：① 有未定时刻任务（含优先级≥85 或 24h 内截止标 `urgent_unplanned` 否则 `unplanned`）；② 已超 `start+dur+grace(10min)` 且优先级≥70 或延误 > max(30,buffer) 分钟记 `overdue`；③ 未来 horizon 天空闲×capacity_ratio(0.85) < 需求（未定任务时长 + 高优/逾期任务时长）；返回 `{trigger,reasons,unplanned_ids,overdue_ids,free_min,demand_min,...}`。
- 备注：main 的提醒循环每 5 分钟调用，指纹+冷却防抖。

## exam_plan.py — 考试复习规划

> 大白话：考试复习计划：把复习拆成几次小任务排进日历，并在考试前留出余量。
### 识别与范围解析 `is_exam` / `exam_ts` / `plan_group` / `scope_text` / `scope_parts`【常】
- 文件：`backend/app/exam_plan.py:23-88`
- 逻辑：`EXAM_RE` 匹配标题/备注（考试/测验/期末/期中/结业/补考/考核/exam/quiz），排除 `kind=course` 或带 `period`；`exam_ts` 优先 `deadline_ts` 再 `start_ts`；`plan_group` 稳定为 `exam:<id>`（无 id 用 `exam:<ts>`）；`scope_text` 用 `SCOPE_RE` 从备注抽「范围：…」；`scope_parts` 按顿号/逗号/分号/斜杠/换行切，保留 2~24 字片段，≥2 个才返回（最多 8）。
- 备注：范围读不到就不猜。
### 时间槽挑选 `_day_types` / `_assoc_day_bonus` / `_pick_slots`【创新】
- 文件：`backend/app/exam_plan.py:118-217`
- 逻辑：`_day_types` 统计每天已有任务类别（排除同组与课程）；`_assoc_day_bonus` 若共现规则含 `study` 且与当天类别相交返回 `min(0.25,0.08·confidence)`；`_pick_slots` 过滤空档 ≥`min(duration,30)` 分钟，把可用日期均匀取 `n=min(count,len(days))` 个（`round((i+0.5)*len/n-0.5)` 并冲突回退），每天在空档里：若空档跨 18:00 且 18:00 后仍有 duration 则从 18:00 起，计算与 18:00-21:00 重叠小时数 + 关联加分取最高，时长 `min(duration,剩余)` 且 <30 分钟跳过。
- 备注：INNOVATION 第 15 条；不是从明天起每天一次，均匀采样且偏好晚间。
### 计划生成 `build_plan` / `_focus_list`【常】
- 文件：`backend/app/exam_plan.py:220-304`
- 逻辑：非考试/距今 ≤1 小时/`days_to_exam<2` 返回空；夹 `weeks∈[1,8]`、`max_sessions∈[2,12]`、`duration∈[30,120]`；`horizon=min(weeks*7, days_to_exam-1)`；`count=min(max_sessions, weeks*2, horizon)`；`free_slots(...)` → `_pick_slots`；`_focus_list` 拆出范围则轮转「重点：X」，否则通用四阶段「通读→做题→回看错题→模拟」；生成条目 `kind=task,task_type=study,priority=60,owner=azure,plan_group,auto_planned=True,source=azure_plan,deadline_ts=考试时间,notes=…规划·第i/n次；重点/范围`。
- 备注：`_ceil_5` 向上取整 5 分钟；`_fmt` 写 `YYYY-MM-DD HH:MM-HH:MM（助手 规划）`。
### 补排与防重 `ensure`【常】
- 文件：`backend/app/exam_plan.py:307-375`
- 逻辑：开关关闭/store 空返回空；加载共现规则；只处理 `owner=user` 且 `is_exam` 的条目；`has_plan_group/group` 已存在则跳过（取消后不自动重建）；`build_plan` → `store.upsert_schedule(plan,"azure_plan")`；把新条目 extend 进 `working` 让同批第二场考试避让；返回 `{groups:[{group,exam_id,title,count,scope_known}],items,asked_scope:any(!scope_known)}`。
- 备注：失败只打日志返回空，不拖累聊天/扫描。

## schedule_export.py — 共享网页导出与留言板

> 大白话：共享网页数据出口：把日程和留言写成网页能读的文件，供日程网页展示。
### 日程清理与导出 `_clean_item` / `publish_schedule`【常】
- 文件：`backend/app/schedule_export.py:67-113`
- 逻辑：`_clean_item` 白名单字段（id/title/date/weekday/period/start_time/end_time/location/teacher/notes[:240]/status/kind/start_ts/editor/editor_name/assistants）；`publish_schedule` 写 `{updated_ts,updated,assistant,count,items}` 到 `site/schedule.json`，UTF-8 不转义两空格缩进；目录创建/写入失败只日志返回 False。
- 备注：默认 `DEFAULT_SITE_DIR=<repo>/site`，可 `schedule_site_dir` 覆盖。
### 留言板 `append_message` / `last_message` / `_mirror_legacy` / `sync_after_change`【常】
- 文件：`backend/app/schedule_export.py:116-203`
- 逻辑：`_read_messages` 兼容 `[...]` 与 `{"messages":[...]}`；`last_message(author)` 取指定作者或任一最新一条；`append_message` 压空白截 300 字，同作者同文本直接返回 True 去重，新消息 insert(0) 带 `author_id/text/kind/ts/time`，保留前 80 条；`_mirror_legacy` 复制 schedule.json/messages.json 到旧 Downloads 目录；`sync_after_change` 发布日程 + 追加留言 + 镜像。
- 备注：只写两个白名单文件；重复重排/重试不刷屏。

## boardgame.py — 桌游《深海科考》决策与群聊

> 大白话：桌游《深海科考》的规则裁判与 AI：判定阵营胜负、给桌面游戏出题、组织三位助手讨论并写入记忆。
### 情绪→决策映射 `mood_intensity` / `mood_advice` / `mood_delay`【创新】
- 文件：`backend/app/boardgame.py:87-120`
- 逻辑：`mood_intensity=(|v-.5|+|c-.5|+|a-.5|)/1.5`；`mood_advice` 按 c≥.62 探索/≤.32 保守、v≤.38 保守/≥.68 主动、a≥.68 多步/≤.32 简洁生成建议句；`mood_delay = clamp(0.9+(1-c)*0.7+(1-a)*0.5 - [v≤.32]0.2, 0.65, 2.2)`。
- 备注：INNOVATION 第 19 条；情绪是调制信号。
### 行动类型/阵营偏好与提示 `_kind_bias` / `_faction_bias` / `faction_note` / `affinity_note`【创新】
- 文件：`backend/app/boardgame.py:123-230`
- 逻辑：`_kind_bias` 按好奇/低落/心情好/精神足/累给 `sub_move/dock_out/outside_move/seize/jam/marker/outside_return/sub_stay/end_turn` ±0.10~0.30；`_faction_bias` 科考偏 `outside_return/dock_out` +0.12、抢/干扰 -0.08，海盗偏 `seize/jam/marker` +0.12；`faction_note` 根据 `players[].faction` 列队友/对手并写「这是桌游、不人身攻击；队友泄气要接住」；`affinity_note` 仅在载荷带 `affinity` 时：≥0.85 可轻撒娇/吃醋但不质问、≥0.70 放松开玩笑、≤0.25 保持分寸，trust≤0.30 追加「别替玩家做决定」。
- 备注：只在回退与提示词里用，不覆盖 LLM 选择。
### 候选排序与回退 `rank_actions` / `fallback_choice`【创新】
- 文件：`backend/app/boardgame.py:233-261`
- 逻辑：`rank_actions` 对每个候选 `score+_kind_bias(kind,mood)+_faction_bias(kind,faction)` 降序得 `[(adjusted,idx)]`；`fallback_choice` 取最优；若次优存在，以 `p=0.04+0.10·mood_intensity` 随机（情绪越强越易偏航）选次优，但要求分差 ≤0.6，否则仍选最优。
- 备注：INNOVATION 第 19 条；LLM 不可用时按情绪+阵营回退。
### 决策消息与解析 `build_decide_messages` / `parse_decision` / `decide`【常】
- 文件：`backend/app/boardgame.py:314-404, 561-582`
- 逻辑：`_system` 在 `prompts.system_prompt()` 后追加桌游场合规则；`build_decide_messages` 分块给全局局势/阵营/聊天区聊天链/自己聊天链/最近行动/自己最近行动/候选/状态/情绪影响，要求只输出 `{"choice":N,"line":"≤30字"}` 且台词描述选中的候选；`parse_decision` 依次从 JSON `choice/index/action/pick`、正则 `choice|index|选择...数字`、首个数字、默认 1 取 1-based 并夹 `[0,count-1]`，`_clean_line` 清标记引号截 48；`decide` 先算 fallback/delay，`wait_for(llm.chat(...,140,no_think=True,think_mode=0),12s)`，`valid_line` 不合格清空台词，异常返 `{ok:false,choice:fallback,line:"",fallback:true,delay}`。
- 备注：决策只选候选下标不发明行动。
### 群聊提示 `build_say_messages` / `parse_say` / `valid_line`【创新】
- 文件：`backend/app/boardgame.py:407-558`
- 逻辑：按 `intent` 分支注入专项要求：`win` 说胜负态度不报坐标、`teammate` 先叫名字接住泄气/轻轻反驳、`team` 回应同阵营关系且对手多人用统称、`jealous`（affinity≥0.65）轻表达吃醋不威胁离开、`continue` 续自己思路不复述、`addressed` 点名必答先说明在听；拼 `reply_to` 引用、`memory` 旧事、`fact_hint` 可引用事实；七条硬要求：只引真实层/位置/样本/得分、不照抄事实、不重复自己/别人、8~28 字、行动链是唯一事实来源、延续自己思路但先接新话题、被问是否做过某行动先查自己行动链没有就说没做；`parse_say` 从 JSON `text/say` 或压缩换行后正则抓引号文本，半截 JSON 返回空串；`valid_line` 挡 `_BAD_FRAGMENTS`、纯标点与 <3 字非 `_SHORT_OK` 碎片。
- 备注：INNOVATION 第 19 条 v5.5.x 意图细化；防客服腔/说明文腔。
### 群聊执行 `say`、情绪线 `_touch_mood`、记忆 `_memory_note`、收尾 `finish`【创新】
- 文件：`backend/app/boardgame.py:585-683`
- 逻辑：`_memory_note` 给查询加「桌游《深海科考》：」前缀调 `agent._long_term`（2 秒 `wait_for`）；`say` 生成后若无效或与 `last_self` 相同/前 10 字相同（均 ≥8 字）判复读返回空；`_touch_mood`：`teammate` 加 `apply_delta(0.03,0.01,0.02)`、`intent` 走 `apply_event("chat_question")`、否则 `chat_normal`，并 `sync_mood(False)`；`finish` 调 `mem.remember_boardgame(summary[:180],faction,role,mood,affinity)`，旧实现回退 `remember_chat("（桌游记录）…","这局我记下了。","boardgame")`。
- 备注：INNOVATION 第 19 条：局末独立情景记忆、不进聊天流水；情绪只小步推进失败静默。

## chat_desire.py — 四层语言欲望（规则路由）

> 大白话：聊天欲望路由：按当前情境判断她有多想主动开口、说多长、往什么方向聊。
### 关键词与重合 `_keywords` / `_overlap`【常】
- 文件：`backend/app/chat_desire.py:31-76`
- 逻辑：中文按 `[\u4e00-\u9fff]` 连续段切二元组并去 `_STOP_GRAMS`、英文取 ≥3 字母词，最多 20 个；`_overlap = |A∩B|/min(|A|,|B|)`；`_user_texts` 取最近 8 条 user，`_assistant_questions` 统计最近 6 条 assistant 以问号/吗呢结尾条数。
- 备注：纯规则零 IO。
### 四层权重与分寸 `analyze`【创新】
- 文件：`backend/app/chat_desire.py:102-215`
- 逻辑：`novelty=1-overlap(当前关键词, 历史关键词并集)`；从最近 user 反推话题连续轮数（重合 ≥0.18 累计、最多 8 轮），`saturated = topic_turns≥3 and novelty≤0.35`；`act` 六分类（question→ack→greeting→emotional→short(≤8字且无请求)→statement）；`mood_intensity=max(|v-.5|,|c-.5|,|a-.5|)*2`；`ask_budget=0` 若饱和否则 `max(0,1-已问数)`，好奇 c≤0.40 归零、≤0.55 最多 1；`extreme_emotion = intensity≥0.75 且 v≤0.20/≥0.80 或 a≤0.15/≥0.85`；初始权重 `{empty:.25,topic:.45,emotion:.18,memory:.12}` 后按 act/饱和/记忆线索/情绪强度/极端情绪调整（如饱和 empty+.22 memory+.16 topic-.32；极端 emotion+.45 topic-.24），截非负后归一。
- 备注：INNOVATION 第 11 条（DST+分层上下文+MoE 规则路由）；不把权重数字交给模型。
### 回复预算与提示生成 `adjust_budget` / `note`【常】
- 文件：`backend/app/chat_desire.py:218-291`
- 逻辑：`adjust_budget` 对 ack/short/greeting 收至 ≤180、饱和 ≤260、下限 120；`note` 把分析压成「【这一轮的分寸 · 四层欲望只影响怎么接，不要念出来】」逐层建议（短句/答问/接情绪/聊尽换角度/极端情绪先说自己一两句后还回/记忆最多一条/好奇低或预算 0 不追问、否则最多 1 个问题），不含可照抄例句。
- 备注：异常返回空串即提示词不变。

## status_card.py — 助手公开标签

> 大白话：助手公开名片：给三位助手准备展示给用户的身份与性格小标签。
### 路径与清洗 `shared_dir` / `_clean_text` / `_highlight_text`【常】
- 文件：`backend/app/status_card.py:53-115`
- 逻辑：`shared_dir` 把任意 memory.db 路径归一到 `data/public`；`_clean_text` 压一行去三种 tone 标记，<8 字返回空，截 60 字；`_highlight_text` 把 episode 摘要按 `；` 拆玩家/助手侧，去角色前缀，`usable` 要求 ≥8 字、不命中 `_META_RE`（身份题/寒暄/评价/提问）与 `_GENERIC_RE`、非问句；玩家侧可用返回「最近记着：X」，其次助手侧「最近在想：X」。
- 备注：绝不暴露聊天原文/日程明细。
### 高亮打分与挑选 `_highlight_score` / `pick_highlight`【创新】
- 文件：`backend/app/status_card.py:81-158`
- 逻辑：`_recency = 0.5**(age/(7天))`；`_highlight_score` 无兴趣线索且 `v<0.62` 直接 0，否则 `0.45v + 0.25·interest + 0.20·recency + 0.10·length(len/48封顶)`；`pick_highlight` 排除历史高亮（原文或已格式化均可归一），取 `score≥0.55` 且最高的一条。
- 备注：参考 Generative Agents 的 recency×importance×relevance 与 MemoryBank 情绪权重（文件头注释）。
### 卡片刷新与同行注入 `refresh` / `peers_note`【常】
- 文件：`backend/app/status_card.py:175-259`
- 逻辑：`refresh` 读旧卡取 `recent_highlights` 作排除 → `pick_highlight`（无新则沿用旧 highlight）→ `mood_label` 压情绪标签 → 构造 `{assistant,name,updated_ts,updated,mood{label,v,c,a},highlight,recent_highlights[:3]}` 写入 `.tmp` 后 `os.replace` 原子替换，清缓存；异常返回旧卡/空 dict；`peers_note(current_id,data_root)` 读另两位卡片生成「- Name：最近心情「X」；最近在意「Y」（时间）」段落，60 秒 TTL 缓存。
- 备注：INNOVATION 第 13 条「公开标签与可信边界」。

## cross_assistant.py — 另一位助手的只读近况

> 大白话：跨助手近况：让一位助手适度知道另一位最近在做什么，但不越权读取私密内容。
### 只读连接与元数据读取 `other_id` / `data_dir` / `_ro_connect` / `_read_persona` / `_read_games` / `_read_life` / `read_observation`【创新】
- 文件：`backend/app/cross_assistant.py:32-70, 102-257`
- 逻辑：`OTHER_IDS={azure:bordeaux,bordeaux:azure,snowink:azure}`；`_ro_connect` 以 `file:<path>?mode=ro` URI 只读打开（路径 `quote` 转义，超时 2s）；`_read_persona` 只 SELECT `persona(key,value,updated_ts)`；`_read_games` 只做 `COUNT/SUM(move_count)/MAX(ts)` 与最新一行；`_read_life` 只读 `life_state.state` 取创建/更新/互动时间与 mood(v,c,a 钳 0~1)、`life_events GROUP BY kind` 计数；`read_observation` 合并并判「有增长」（局数/互动/文件/创建时间/情绪任一项非空）否则返回 `{}`。
- 备注：INNOVATION 第 17 条：绝不打开对方 memory.db，不读聊天原文/日程明细/棋谱 summary。
### 近况人话与情绪标签 `mood_label` / `format_summary`【常】
- 文件：`backend/app/cross_assistant.py:260-341`
- 逻辑：`mood_label` 由 v/c/a 生成最多两个形容词（v≥.62 愉悦/≤.38 有点低落/否则平静；c≥.62 且 v≥.55 好奇；a≤.28 偏疲惫/≥.66 有精神）；`format_summary` 拼「从 X 起陪着你已 N 天、累计互动、下过 N 局（合计 M 手，最近…）、处理过 N 次资料、最近心情…」，结尾声明「只是大概，不含聊天/记忆/日程细节」。
- 备注：写给当前助手自己读的第一人称记忆文本。
### 指纹去重与写入 `_compact` / `fingerprint` / `mood_distance` / `maybe_observe`【创新】
- 文件：`backend/app/cross_assistant.py:344-495`
- 逻辑：`_compact` 取定长计数与取整时间戳（默认含四舍五入 1 位的 mood，`mood_ts` 刻意排除）；`fingerprint` 对排序键 JSON 取 sha1 前 16 位；`mood_distance=max|a_k-b_k|`，缺侧返 1.0；`maybe_observe`：开关/最小 60 秒检查 → `to_thread(read_observation)` → 与最近 8 条 `other_assistant` 记忆比较：全指纹相同跳过；活动指纹相同且情绪差 < `mood_delta(0.12)` 跳过；冷却 `mood_interval_sec(45min)`（仅情绪变）或 `interval_sec(20min)`（活动变）→ `format_summary` 非空才写入 `kind=other_assistant,tag=other:<id>,meta{ fingerprints,mood,metadata_only}` → 旧条目 `store.supersede(old_ids,new_id,"other:updated")`。
- 备注：INNOVATION 第 17 条；失败只日志返回 None。

## file_service.py — 资料箱与扫描器/VLM 进程编排

> 大白话：资料箱管家：扫描你放进指定文件夹的图片和文档，调度 OCR/VLM 提取信息，供日程或记忆使用。
### 资料箱与扫描器定位 `inbox_dir` / `list_files` / `_find_scanner`【常】
- 文件：`backend/app/file_service.py:37-107`
- 逻辑：`inbox_dir` 取 `assistant_inbox` 否则 `<repo>/assistant_files/inbox`；`list_files` 自动建目录、按 mtime 倒序列出 `SUPPORTED_EXTS`（图片/PDF/Office/文本/配置等）且跳过 `.` 开头与非常规文件；`_find_scanner` 按 `peek/` → `D:/CompassistantGo/peek` 找 `azure_files.py`，再按 `.venv/Scripts/pythonw.exe→python.exe`（含仓库同级 `peek/.venv`）选解释器，找不到返回三个空串。
- 备注：后端不引入 OCR/VLM 重依赖。
### VLM 就绪探测与按需拉起 `_vlm_ready` / `_vlm_url` / `ensure_vlm`【常】
- 文件：`backend/app/file_service.py:110-179`
- 逻辑：`_vlm_ready` 1.5 秒 GET `<url>/models` 判 200；`_vlm_url` 优先 `vlm_base_url` 否则 `http://127.0.0.1:<vlm_port|8090>/v1`；`ensure_vlm` 手动地址直接返回；未就绪且 `vlm_auto_start` 时加 `_VLM_LOCK`，距上次启动 <30 秒直接返回（可能仍在加载），否则用 `pythonw/python` 拉 `start_vlm_server.py --port [--exe --model --mmproj]`，隐藏窗口，`wait` 秒内每 1.5 秒轮询就绪。
- 备注：失败不反复刷进程。
### 扫描子进程 `scan_files`【常】
- 文件：`backend/app/file_service.py:182-232`
- 逻辑：确保 inbox 存在 → `_find_scanner` 失败返还错误 → 若存在视觉后缀（图片/PDF）才 `ensure_vlm` 并把 `--vlm-url/--vlm-wait 60` 传给扫描器 → `tempfile.mkstemp` 临时输出路径 → `subprocess.run(argv,cwd,timeout,creationflags=CREATE_NO_WINDOW)` → 校验产出文件为 dict 并 `setdefault(folder)`；超时/缺失/非 JSON 均返回 `{ok:false,error}`，finally 清理输出与 `.log`。
- 备注：主流程只做进程编排与结果读取。

## sgf.py — SGF 导入导出

> 大白话：棋谱文件读写：导入/导出标准的 .sgf 围棋棋谱。
### 导出 `_escape` / `_notes_of` / `to_sgf` / `_to_sgf_point`【常】
- 文件：`backend/app/sgf.py:30-132`
- 逻辑：`_escape` 反斜杠加倍、`]` 转义；`_to_sgf_point` 将 GTP 经 `coords.gtp_to_xy` 转 `chr(97+x)+chr(97+y)`，pass/非法返空；`_notes_of` 把 `notes` 按 `move_no` 聚合为 `你：…`/`白方名：…`；`to_sgf` 输出 `(;GM[1]FF[4]CA[UTF-8]AP[AzureGo:3.12.0]SZ[19]KM[7.5]DT[..]PB[]PW[]RE[])`，可选 `GC[summary]`，逐手 `;B[xx]`/`;W[xx]`（虚着空）并附 `C[点评]`。
- 备注：纯文本拼装不抛。
### 解析子集与校验 `_read_value` / `_skip_tree` / `_walk` / `_sgf_point` / `_comment_note` / `parse_sgf`【创新】
- 文件：`backend/app/sgf.py:140-357`
- 逻辑：`_read_value` 按 SGF 规范处理 `\` 转义与软换行、读到 `]`；`_skip_tree` 跳过整棵变体子树（不误算属性值内括号）；`_walk` 只取主树节点为 `{PROP:[values]}`；`parse_sgf` 去 BOM、限 200000 字、校验 `GM=1`、`SZ=19`、禁用 `AB/AW/AE` 摆子；逐节点认 B/W，校验黑白交替、`_sgf_point`（`""/tt` 为 pass，坐标 0..18）与 ≤1000 手；`C` 用 `_comment_note` 按 `Azure：/Bordeaux：/你：` 前缀判 side，无着手节点注释挂到上一手；最后用 `GoBoard` 逐手 `play/pass_move` 重放校验提子/打劫/自杀/占点，非法即返回可读 error；返回 `{ok,moves,notes,summary,result,black,white,date}`。
- 备注：INNOVATION 第 4 条「棋谱进 SQLite、只读复盘」；只认主变化、坏棋谱绝不入库。

## full_review.py — 全盘分段复盘

> 大白话：全盘分段复盘：整盘棋太长时切成几段分别点评，再汇总成完整报告。
### 分段规划 `plan_segments`【创新】
- 文件：`backend/app/full_review.py:30-47`
- 逻辑：`count=max(1,min(8,ceil(n/12)))` 再 `max(count, ceil(n/48))`；`divmod(n,count)` 均分，前 `extra` 段 +1 手，输出 `[[start,end),...]`；n≤0 返回空。
- 备注：INNOVATION 第 4 条：最多 8 段、每段 12~48 手。
### 段内前缀分析 `analyze_segment` / `_visits`【创新】
- 文件：`backend/app/full_review.py:58-126`
- 逻辑：`_visits` 取引擎 `max_visits` 夹 `[20,120]`；对 `prefix=start..end` 每次 `engine.analyze(moves[:prefix], max_visits)` 并 `prompts.to_black_perspective` 得 `(wr,score)`，失败保留已算部分置 `engine_ok=False` 并 break；对每手 `loss = wr_before - wr_after`（黑）/ 反向（白），生成 `rows{move_no,color,gtp,wr_before,wr_after,score_after,loss}`；`key_moves` 取 `loss≥0.03` 的前 2 大、`good_moves` 取 `loss≤-0.05` 最小 1 条；返回 `wr_start/wr_end` 等。
- 备注：每段 N+1 次分析、深度压到 120 visits、不碰当前对局。
### 点评素材与兜底 `_quality` / `_notes_in_range` / `build_messages` / `fallback_text` / `comment_segment`【常】
- 文件：`backend/app/full_review.py:136-317`
- 逻辑：`_quality` 按 loss ≥0.08「明显亏了」/≥0.03「有点亏」/≤-0.05「好棋」/其余「还稳」；`_notes_in_range` 取 `(start,end]` 已有 notes 最多 4 条与 losses 最多 6 条；`build_messages` 拼本段覆盖手数/形势/棋谱与胜率/值得点的地方/已有记录/局后总结/上一段（截 220）并要求用 `prompts.voice("review_tone")` 口吻 2~4 句 ≤110 字、可插 `actions.PROMPT_TAGS` 行为标签、末段给建议前段留伏笔；`fallback_text` 按 `wr_start/wr_end` 差 ≥±3% 说走势 + 最大 loss 手点评；`comment_segment`：`analyze_segment` → `llm.chat(msgs,500,think_mode=2)` → `actions.naturalize(clean_actions(agent.clean_reply(reply)))` → `_usable` 否则兜底 → `agent._new_turn()` + `_emit_line(AI_REVIEW,text)` → 返回 `{from,to,text,...seg}`。
- 备注：引擎/LLM/播报任一失败均有可读兜底，绝不卡死。

---

# 第三部分 · 前端（Godot）与服务层

> **【大白话 · 第三部分】** 这一部分是"用户看得见摸得着的外壳 + 技术工人"：桌宠窗口和棋盘界面怎么画、声音怎么播、桌游页面怎么交互、屏幕怎么被"看"、服务怎么被启动。不懂技术的读者可把它当成"遥控器、显示器、眼睛和电工"的说明书。

# 全项目实现方法清单 · 前端（Godot/GDScript）与服务层（Python/网页/编排）

> 来源：逐文件阅读 `game/scripts/**`、`peek/*.py`、`tools/*`、`katago_service/*.py`、`site/index.html`、`dev_local.ps1`，并与 `INNOVATION.md`、`docs/PROJECT_MAP.md` 对照。
> 标注：【创新】＝能在 INNOVATION.md 找到对应条目、或属于代码注释/文档明确声明的原创做法；【常】＝常规工程实现。
> 行号以当前仓库为准，形如 `文件:起始行`。

## game/scripts/app —— 启动器与桌宠外壳

> 大白话：启动画面、助手选择页、桌面宠物窗口和右键菜单：负责把用户带进游戏，并调度聊天、待机与窥屏。

### Launcher._play_launch / _kick_services【创新】
- 文件：`game/scripts/app/Launcher.gd:69`（动效） / `Launcher.gd:113`（服务）
- 逻辑：开屏先播纸幕动效，同时旁路拉起 `dev_local.ps1` 后端；有 `AUTOSTART_SKIP_MS=1100`、`AUTOSTART_DEADLINE_MS=6000` 两个阈值，服务先就绪则提前结束，最长 6s，任意键/点击可跳过，`_autostart_done` 防止重复触发。
- 备注：INNOVATION「交付体验」——动效与服务冷启动并行，不让用户干等；`_service_root`（`:158`）从 exe 向上找 3 层定位 `dev_local.ps1`。

### Launcher._ready / _start_selection / _switch_backend_assistant【创新】
- 文件：`game/scripts/app/Launcher.gd:28` / `:319` / `:340`
- 逻辑：`pick_mode`（`:422`）与 `should_select`（`:438`）是纯函数（便于测试）；多助手档案时先出选择页，选定后写 `AzureConfig` 再决定进桌宠/PetMode；`_switch_backend_assistant` 换助手时把配置写入并只切换温度/后端，不重建共享设置。
- 备注：与 INNOVATION「多助手隔离」对应，端口由 `effective_backend_url` 推导；`_backend_assistant_at`（`:380`）只读判断当前后端归属，避免误判。

### PetShell._verify_backend_identity【常】
- 文件：`game/scripts/app/PetShell.gd:385`
- 逻辑：用 `GET /health` 返回的助手标识与本地配置比对，不匹配则给出走错端口的提示，避免「A 助手外观 + B 助手记忆」的串台。
- 备注：网络失败静默放过，不阻塞桌宠启动。

### PetShell.humanized_idle_delay_sec / idle_mood_scale / _peek_delay_ms / peek_mood_scale【创新】
- 文件：`game/scripts/app/PetShell.gd:1115` / `:1163` / `:1184` / `:1211`
- 逻辑：每档助手有 `HUMANIZED_IDLE` 参数表（基础间隔、抖动、连发衰减、倍率），再按当前情绪愉悦度/唤醒度缩放；窥屏节奏同理有 `PEEK_BASE_SEC` 基线、按情绪缩短或拉长，并用 `_peek_delay_ms()` 返回下一次轮询等待。
- 备注：代码注释称「人格化节奏＝规则读空气」，与 INNOVATION「人格化」「节奏」呼应，属于体验层原创规则而非通用定时器。

### PetShell._start_peek / _tick_peek / _peek_available / _ensure_vlm_url【常】
- 文件：`game/scripts/app/PetShell.gd:1225` / `:1253` / `:1296` / `:1321`
- 逻辑：以 `OS.create_process`/`execute` 调 `peek/azure_peek.py`，子进程输出经轮询读取；超过 `PEEK_TIMEOUT_MS`（约 4 分钟）终止；解析出「时段名/待办/情绪」后更新桌宠情绪与对话素材，并把结果 POST 给后端 `/peer`；无 VLM 端口时 `_ensure_vlm_url` 回落到本地规则。
- 备注：`_scan_files`（`:698`）/`_auto_plan_files`（`:726`）走 `azure_files.py` 扫描资料与共享网页日程，与窥屏同属「被动感知」链路。

### PetShell._launch_game / _open_boardgame / _restore_after_game【常】
- 文件：`game/scripts/app/PetShell.gd:1401` / `:1356` / `:1463`
- 逻辑：`_launch_game` 用 `OS.create_process` 起新 Godot 实例跑 `Main.tscn`，启动前 `save_position`、创建 `ModeTransition` 纸幕再放行；`_open_boardgame` 用独立 `Window` 承载小游戏并保留节点实例以便秒开；退出后 `restore_after_game` 重建窗口位置与大小。
- 备注：子进程而非切场景，保证桌宠状态与后端连接不丢。

### PetShell._on_message / clean_display_text / _on_mood / _on_life / away_notice【常】
- 文件：`game/scripts/app/PetShell.gd:504` / `:598` / `:440` / `:458` / `:484`
- 逻辑：`clean_display_text` 剥离后端情绪标签与动作括号、压缩空白；`_on_mood` 把三维情绪写入 PetMode 光环与表情；`away_notice` 根据系统空闲判定「离开/回来」并触发一句欢迎或留白，不主动刷屏。
- 备注：`_on_interact`（`:1019`）走 `SpeechPairing` 的显示队列，与主界面共用配对逻辑。

### PetView 拖动与惯性【常】
- 文件：`game/scripts/app/PetView.gd:2751`（`_tick_drag`）/ `:2782`（`_start_inertia`）/ `:2790`（`_process`）
- 逻辑：拖动中记录速度采样，松手按采样速度启动惯性衰减（每帧乘阻尼系数，低于阈值停止），期间把窗口位置限制在屏幕可用区；惯性滚动时同步 `_update_particles` 的位移。
- 备注：`is_pet_click` 判定短距离为摸头（见 PetMode）。

### PetView 日历月/周视图与课表还原【创新】
- 文件：`game/scripts/app/PetView.gd:1383`（`_render_schedule`）/ `:1590`（`_render_month`）/ `:1859`（`_render_week`）/ `:2124`（`_build_timetable`）/ `:1928`（`_dedupe_courses`）
- 逻辑：`_build_timetable` 把日程条按星期+节次映射为网格坐标；`_dedupe_courses` 按「课程名+星期+起止节」去重合并；`_event_block`/`_add_timetable_block` 生成可点击块并有 `_grade_tag`/`_reason_text` 标注来源；月视图画 6×7 格并高亮今天，周视图按当前时间画红线。
- 备注：数据来自 `azure_files.py` 的 `timetable_from_ocr`（见服务层）；INNOVATION「资料扫描与共享网页」的展示端。

### PetView 聊天/文件/卡片与气泡特效【常】
- 文件：`game/scripts/app/PetView.gd:557` / `:707` / `:937` / `:2967` / `:3008` / `:2900` / `:2928` / `:2944` / `:2959`
- 逻辑：聊天行按角色左右对齐并保留历史（`set_chat_history`）；文件卡片显示扫描结果与计划按钮；`play_pat_effect` 按情绪生成心形/星屑/涟漪三类粒子，`_spawn_*` 只追加到数组、`draw_fx` 统一衰减绘制；`_relayout_bubble` 按文本长度自动折行与限宽。
- 备注：气泡停留时长由 `PetMode.bubble_ttl` 计算。

### AssistantSelect.PaperWash._draw / _play_entrance / _card【常】
- 文件：`game/scripts/app/AssistantSelect.gd:44` / `:96` / `:211`
- 逻辑：`PaperWash` 用多层正弦噪声程序化画宣纸纤维纹；`_card` 构造助手卡片（头像、简介、标签、快捷键）；`_play_entrance` 让卡片以 70ms 错峰淡入上浮；`_apply_page_margins`（`:464`）按窗口比例给页面留白。
- 备注：选择页是「多助手隔离」的入口。

### GeneralSettings._save / _reset_all / _reset_one / _wipe_local_db / _write_empty_site_schedule【创新】
- 文件：`game/scripts/app/GeneralSettings.gd:231` / `:274` / `:313` / `:344` / `:358`
- 逻辑：`_save` 汇总三位助手的开关、TTS、模型、端口写回 `AzureConfig`；`_reset_all` 逐个调用后端 `POST /forget` 清记忆、再清日程与情绪，但**不删棋谱/定式/进度**；`_wipe_local_db` 只清 `site/` 下共享内容；`_write_empty_site_schedule` 写入空 `schedule.json` 使共享页立即空白；`_reset_one` 支持单助手重置。
- 备注：INNOVATION「交付体验」明确「一键重置保留棋谱定式进度画像」。

## game/scripts/core 与 net —— 配置、坐标、棋谱、网络

> 大白话：基础工具箱：读取配置、坐标和棋谱的小工具、与后端收发消息以及消息排队。

### AzureConfig.load_config / effective_backend_url / tts_route_label【创新】
- 文件：`game/scripts/core/AzureConfig.gd:171` / `:331` / `:417`
- 逻辑：统一从 `user://azure_config.json` 读取并按端口归属拆分到 `assistants` 分节；`effective_backend_url` 让 8000→8001/8002 映射（主后端兼任 8001/8002 时自动改写，见 `_replace_url_port`（`:395`））；`tts_route_label` 给出 TTS 走远端/本地/系统的可读标签；`_apply_assistant`（`:290`）切换当前档案并广播。
- 备注：与 INNOVATION「多助手同时常驻与热切换」对应；`save`（`:561`）合并 `_raw` 保留未知字段，`cli_locked` 时跳过被锁项。

### AzureConfig._normalize_* 系列【常】
- 文件：`game/scripts/core/AzureConfig.gd:438`–`:558`
- 逻辑：对 bool/float/int/端口/URL/枚举逐字段夹值与类型纠正，保证脏配置不崩；端口夹在 1024–65535，URL 去尾斜杠并补协议。
- 备注：与前端「脏输入不抛」约定一致。

### AssistantProfiles.profile / proactive【常】
- 文件：`game/scripts/core/AssistantProfiles.gd:24` / `:142`
- 逻辑：`profile(id)` 返回内置助手档案（名字、配色、声线、人格参数），未知 id 回落到主助手；`proactive(assistant, minutes)` 按配置与时间窗返回是否允许主动发言及冷却。
- 备注：配置与代码档案做合并，代码缺省兜底。

### Coords.gtp_to_xy / xy_to_gtp【常】
- 文件：`game/scripts/core/Coords.gd:14` / `:27`
- 逻辑：GTP 坐标跳过字母 `I`（`letter`（`:10`）），列号 1–19 转 0–18 索引；反向同样跳 I。
- 备注：全前端坐标换算唯一点。

### GameReplay.stones_at / _group / _liberties【常】
- 文件：`game/scripts/core/GameReplay.gd:15` / `:57` / `:74`
- 逻辑：从落子序列重放到第 N 手；`_group` 用四邻 BFS 找同色连通块，`_liberties` 统计气为 0 时整体提子；用于复盘回放与报告小棋盘。
- 备注：与后端盘面一致性的前端最小复刻。

### NetClient._connect_ws / _schedule_retry / _handle_packet【常】
- 文件：`game/scripts/net/NetClient.gd:237` / `:246` / `:270`
- 逻辑：WebSocket 连接失败按 1s 起指数退避、上限 8s 重连；`_handle_packet` 按 `type` 分发 `state`/`chat`/`info`/`joseki`/`speech`/`review` 等；`_ws_url`（`:259`）由 http(s) 推导 ws(s)。
- 备注：连接状态通过信号通知 Main，由 Main 显示「已连接/重连中」。

### NetClient.chat / _can_send_now / _send_chat_now / flush_queued_chat【常】
- 文件：`game/scripts/net/NetClient.gd:357` / `:369` / `:394` / `:417`
- 逻辑：发送前检查 busy/正在生成/是否重复，不满足时入 `ChatQueue`（`_enqueue_chat`（`:385`））；`flush_queued_chat` 在状态变空闲后取队首补发；回包用 `_chat_reply_ok`（`:407`）按请求 id 去重。
- 备注：与后端「单并发」约束配套，避免多请求撞车。

### NetClient._push_settings / _flush_settings / set_joseki / set_drift / set_persona_all / set_adaptive【常】
- 文件：`game/scripts/net/NetClient.gd:581` / `:665` / `:591` / `:600` / `:628` / `:652`
- 逻辑：所有设置变更走同一个原子入口：合并脏字段、串行 `POST /settings`，失败保留待发队列下次补发；`set_profile`（`:618`）切换档案并复位对局态。
- 备注：避免多个设置请求乱序覆盖。

### NetClient.fetch_bytes / _post / _fetch_json / peer_remark【常】
- 文件：`game/scripts/net/NetClient.gd:713` / `:697` / `:685` / `:482`
- 逻辑：HTTP 请求统一加超时与错误封装；`fetch_bytes` 拉音频/文件二进制；`peer_remark`（POST `/peer`）、`scan_assistant_files`（`:517`）、`auto_plan_schedule`（`:521`）是桌宠侧向后端提交感知结果的专用接口。
- 备注：`player_move`（`:329`）发送落子并在 `move_rejected` 时回滚界面。

### ChatQueue.enqueue / push_front / should_flush / _compact【常】
- 文件：`game/scripts/net/ChatQueue.gd:16` / `:29` / `:69` / `:57`
- 逻辑：队列上限 5（超出丢最旧并保留 `hint_text` 提示）；`push_front` 用于打断后把当前句放回队首；`should_flush` 统一判断是否可发送；`_compact` 合并连续相同文本。
- 备注：保证玩家连点不刷屏、不丢最新意图。

## game/scripts/services —— 语音与音效

> 大白话：声音输出层：播放语音、让气泡文字和声音配对、播放落子/提子等音效。

### SpeechPairing.register / accept_speech / arm / should_wait_voice【创新】
- 文件：`game/scripts/services/SpeechPairing.gd:76` / `:104` / `:130` / `:147`
- 逻辑：文本到达时 `register` 建条目并记录显示时刻；`accept_speech` 把后端音频 id 配对到条目；`arm` 在收到「语音即将到来」信号后置等待态，`should_wait_voice` 在 `VOICE_WAIT_MS`（约 900ms）窗口内为真，让文字暂缓显示等同句语音，超时则纯文本放行。
- 备注：INNOVATION「双模式与音画同步」——前端音画配对状态机是核心原创点。

### SpeechPairing.display / flush_pending / pending_reveal / take_text_only_mark【创新】
- 文件：`game/scripts/services/SpeechPairing.gd:153` / `:162` / `:183` / `:94`
- 逻辑：`display` 判断该条应立刻显示还是进 pending；`flush_pending` 在窗口到期或音频先到时统一放出；`pending_reveal` 返回待放文本，`take_text_only_mark` 标记「纯文本」防止后续音频误配；`mark_text_only`（`:87`）写标记。
- 备注：与 `Main._on_speech_event`/`_pair_facts` 联动。

### SpeechPairing.finish / prune / prune_expired / resolve_fetch / release_stale / forget_idle / busy【创新】
- 文件：`game/scripts/services/SpeechPairing.gd:194` / `:206` / `:223` / `:247` / `:263` / `:289` / `:307`
- 逻辑：`finish` 在音频播完时释放条目；`prune_expired` 用 TTL（约 30s/60s 两级）清过期；`resolve_fetch` 等音频获取完成后放行；`release_stale` 处理后端重连后遗留的等待态；`forget_idle` 空闲时清理；`busy`/`audio_in_flight`/`hold_active` 给 Main 判断是否可打断。
- 备注：状态机边界都有超时兜底，防止卡在「等语音」永不显示。

### TTSClient.play_filler / interrupt_for_move / play_welcome / _load_fillers【常】
- 文件：`game/scripts/services/TTSClient.gd:102` / `:138` / `:191` / `:87`
- 逻辑：`_load_fillers` 预载本地预制语气词文件（`FILLER_FILES`（`:74`））；`play_filler` 按冷却与思考预算播放，避免重复；`interrupt_for_move` 在落子时淡出当前语音并在短延迟后恢复；`play_welcome` 启动问候。
- 备注：思考期用本地语气词填补延迟，不等远端 TTS。

### TTSClient.play_audio / _pump / _queue_cap / _enforce_cap / _play_stream / _wav_stream / _make_stream【常】
- 文件：`game/scripts/services/TTSClient.gd:222` / `:376` / `:267` / `:271` / `:390` / `:455` / `:443`
- 逻辑：`play_audio` 接收后端音频 id 后拉流入队；`_make_stream` 区分 mp3/wav（WAV 由 `_wav_stream` 解析头部），`_pump` 顺序播放并在播放完发 finished；`_enforce_cap` 截断队列防止积压；`stop`/`cancel_kind`（`:284`/`:303`）支持按类型打断。
- 备注：`is_slow_engine`（`:332`）在慢引擎下降低预取量。

### TTSClient.speak_system / _speak_system / set_mood_pitch【常】
- 文件：`game/scripts/services/TTSClient.gd:245` / `:407` / `:185`
- 逻辑：系统 TTS 走 PowerShell 调用 Windows SAPI，把文本包进 SSML `prosody` 节点，按情绪调 rate/pitch；进程结束回调释放；不可用时静默跳过不报错。
- 备注：零依赖兜底档，对应「语音四档」的最低档。

### SfxPlayer._ready / play / db_for【常】
- 文件：`game/scripts/services/SfxPlayer.gd:30` / `:55` / `:51`
- 逻辑：4 个 `AudioStreamPlayer` 轮转避免同音重叠截断；预载 `SOUND_FILES`（`:11`）落子/提子/胜负等音效；`GAIN`（`:18`）按音效调分贝，`db_for` 做线性转分贝。
- 备注：落子声由 `Main._play_move_sfx` 按提子数选音效。

## game/scripts/ui —— 主界面与视觉组件

> 大白话：主界面与视觉：棋盘、聊天栏、复盘报告、定式讲解卡、主题皮肤、虚拟形象和转场动画。

### Main._ready / _boot_common / _boot_pet / _boot_game / should_start_in_pet_mode【常】
- 文件：`game/scripts/ui/Main.gd:310` / `:321` / `:340` / `:351` / `:403`
- 逻辑：通过命令行参数区分桌宠/对局/普通三态；`_boot_common` 先建 NetClient、TTSClient、SfxPlayer 与主题，再按模式建界面；`should_start_in_pet_mode` 综合配置与参数决定是否显示桌宠覆盖层；`_enter_game_window`（`:470`）与 `_return_to_pet`（`:553`）负责窗口形态切换。
- 备注：`_handle_cli`（`:6617`）处理截图/自检参数，便于自动化验证。

### Main._maybe_start_local_services / _prewarm_local_services / _maybe_ask_cosyvoice / _wait_local_tts_ready【常】
- 文件：`game/scripts/ui/Main.gd:904` / `:971` / `:1005` / `:1048`
- 逻辑：启动时探测本地 8000/8001/8002 与 TTS 端口，缺失则通过 `dev_local.ps1` 后台拉起（带隐藏窗口参数）；`_wait_local_tts_ready` 轮询等待 CosyVoice 就绪，超时降级到系统 TTS；`_try_restart_backend`（`:3689`）在断线时重拉。
- 备注：与 Launcher 的 `_kick_services` 共用脚本但避免重复启动（锁文件）。

### Main._add_msg / message_needs_speech / _pump_msg_queue / _director_hesitation / _deliver_msg / _flush_batch / _release_batch【常】
- 文件：`game/scripts/ui/Main.gd:2690` / `:2765` / `:2866` / `:2886` / `:2903` / `:2957` / `:2964`
- 逻辑：所有聊天消息进 msg 队列，`_pump_msg_queue` 节流放出；`message_needs_speech` 过滤纯系统提示不朗读；`_director_hesitation` 按句长/标点给 0.2–0.6s 的思考停顿，使台词有呼吸感；`_flush_batch`/`_release_batch` 配合打字机批量投递；`_strip_tone`（`:2820`）/`_strip_actions`（`:2836`）剥标签与动作。
- 备注：`_start_typing`/`_tick_typing`（`:3060`/`:3098`）按字数推进逐字显示。

### Main._on_token_event / _show_thinking / _update_thinking / parse_thinking_lines / pick_thinking_index【常】
- 文件：`game/scripts/ui/Main.gd:2774` / `:3175` / `:3218` / `:4225` / `:4308`
- 逻辑：思考期把后端下发的候选思考句按情绪分组（`parse_thinking_moods`（`:4267`）、`thinking_group_for_mood`（`:4297`）），轮播时 `next_thinking_index`（`:4253`）避免重复；流式 token 到达即切到正式回答。
- 备注：慢思考期间的占位内容，不阻塞主流程。

### Main.review_lock_state / review_can_enter / full_review_segments / review_step_target【创新】
- 文件：`game/scripts/ui/Main.gd:3287` / `:3310` / `:3315` / `:3334`
- 逻辑：`review_lock_state` 给出复盘按钮三态（可进/进行中/锁定）；`full_review_segments` 把整盘按「每 12 手、最多 48 手」切成 8 段以内（与后端 `full_review_segments` 同一公式的前端镜像）；`review_step_target` 计算分段推进目标手。
- 备注：INNOVATION「复盘与诊断闭环」明确前后端同公式、前端不漂移。

### Main._fr_next_segment / _fr_wait_then_next / _exit_full_review / _enter_review / _reveal_move / _render_bad_moves【创新】
- 文件：`game/scripts/ui/Main.gd:4050` / `:4095` / `:4139` / `:5823` / `:3340` / `:3391`
- 逻辑：整盘复盘逐段请求并逐手落到棋盘；`_fr_wait_then_next` 等**当前段语音播完**（看 `SpeechPairing`/TTS 状态）再请求下一段，避免 TTS 排队；越界即 `_exit_full_review`；`_render_bad_moves` 把亏损手标红并画方块。
- 备注：INNOVATION「复盘」原文要求「前端等前一段语音播完再请求下一段」。

### Main._on_info_changed / score_band / winrate_band / score_phrase / _on_ownership_changed / _on_estimate【创新】
- 文件：`game/scripts/ui/Main.gd:5177` / `:5305` / `:5319` / `:5336` / `:5213` / `:5221`
- 逻辑：`_on_info_changed` 在前 `INFO_MIN_MOVES`（10）手不显示胜率，只显示「布局中」；之后按 `winrate_band`（优/均/劣）与 `score_band`（按目差区间）出标签；`score_phrase` 同时看胜率与目差，取更保守的一侧措辞；`_on_ownership_changed`/`_on_estimate` 把后端领地与目差转给 Board3D。
- 备注：INNOVATION「分阶段教练语言」——前 10 手不报胜率，且双信号取保守。

### Main._on_state_changed / _play_move_sfx / _on_busy_changed / _on_joseki_event / joseki_points / _on_head_patted / _on_intersection_clicked【常】
- 文件：`game/scripts/ui/Main.gd:5108` / `:5154` / `:5355` / `:4920` / `:4937` / `:4989` / `:5038`
- 逻辑：`_on_state_changed` 同步盘面、手数、提子；`_play_move_sfx` 按是否提子选音效；`_on_busy_changed` 驱动按钮禁用与打字状态；`_on_joseki_event` 把库线/偏离事件交给 `JosekiCard`；`joseki_points` 把路线坐标转棋盘点；`_on_intersection_clicked` 在复盘/自由摆子时把点击转成落子请求。
- 备注：`joseki_anchor`（`:1590`）与 `_board_cell_rects`（`:6139`）给卡片做避让矩形。

### Main._tick_joseki_card / joseki_anchor / _board_cell_rects【常】
- 文件：`game/scripts/ui/Main.gd:6114` / `:1590` / `:6139`
- 逻辑：每帧算棋盘落点热区 + 鼠标附近小方块 + 展开侧栏三个矩形喂给 `JosekiCard.set_panel_overlap`；`_tick_joseki_card` 推进卡片的兜底 TTL；`joseki_anchor` 找卡片锚点，避开棋盘。
- 备注：对应 `JosekiCard` 注释「几何计算在 Main」。

### Main.parse_thinking_moods / _build_setup_panel / _apply_setup / _on_mood_changed / _maybe_semantic_filler【常】
- 文件：`game/scripts/ui/Main.gd:4267` / `:4352` / `:4607` / `:4829` / `:4850`
- 逻辑：`_build_setup_panel` 造对局设置面板（让子、贴目、难度、执黑/白、教练模式）；`_apply_setup` 组装 `/new_game` 负载并复位；`_on_mood_changed` 把后端情绪映射到化身与气泡；`_maybe_semantic_filler` 在等待回答时插一句与当前话题相关的本地短句。
- 备注：设置项与 `AzureConfig` 共享字段名。

### Main._send_chat / _tick_chat_queue / _interrupt_speech_for_move / _cancel_idle_speech / _on_report_request / _build_and_save_report / _load_review_notes / review_note_lines【常】
- 文件：`game/scripts/ui/Main.gd:5615` / `:5640` / `:5658` / `:5679` / `:5749` / `:5765` / `:5962` / `:5983`
- 逻辑：玩家发言前若正在念长句先 `_interrupt_speech_for_move` 截断；`_tick_chat_queue` 定时尝试冲刷 `NetClient.flush_queued_chat`；`_build_and_save_report` 写本地报告文件并弹 `GameReport`；`_load_review_notes`/`review_note_lines` 读取后端点评并限制条数。
- 备注：`_on_report_request` 只在有对局时可用。

### Main._on_speech_event / _pair_facts / _pump_speech_fetch / _on_utterance_started / _on_speech_skipped / _preview_tts【创新】
- 文件：`game/scripts/ui/Main.gd:6495` / `:6474` / `:6533` / `:6404` / `:6421` / `:6594`
- 逻辑：后端 `speech` 事件带来「哪句话对应哪条音频」，`_pair_facts` 生成配对所需事实（字幕 id、音频 id、时长），`_pump_speech_fetch` 定量拉取音频字节并交给 `TTSClient`；`_on_utterance_started` 在音频真正出声时点亮当前字幕行，`_on_speech_skipped` 处理跳过/失败时的文字补偿；`_preview_tts` 设置页试听。
- 备注：INNOVATION「音画同步」主链路；字幕高亮由音频开始事件驱动，而不是等音频播完。

### Main.idle_talk_delay / _process【常】
- 文件：`game/scripts/ui/Main.gd:6035` / `:6066`
- 逻辑：`idle_talk_delay` 由 `PetShell.humanized_idle_delay_sec` 同源参数生成本地主动搭话间隔；`_process` 汇总每帧计时器：打字机、卡片 TTL、聊天队列、空闲阀值。
- 备注：主动发言须同时满足后端允许与用户最近无操作。

### Board3D.fly_ease / fly_to / _step_fly / fly_to_corner / corner_yaw_deg / view_state【常】
- 文件：`game/scripts/ui/Board3D.gd:75` / `:80` / `:113` / `:145` / `:134` / `:150`
- 逻辑：`fly_to` 用缓动（`fly_ease`，ease-out cubic 风格）在两机位间插值相机位置与朝向；`corner_yaw_deg` 把四个角换算成偏航角，`fly_to_corner` 在定式提示时把镜头偏到对应角；`view_state` 导出当前机位供测试断言。
- 备注：与 `_step_panel_bias`（`:277`）叠加侧栏避让偏移。

### Board3D.ownership_color / set_ownership / set_stones / add_optimistic / _apply / highlight_points / set_move_seq【常】
- 文件：`game/scripts/ui/Board3D.gd:393` / `:404` / `:515` / `:520` / `:526` / `:618` / `:567`
- 逻辑：`ownership_color` 把领地值映射为冷暖色（黑/白各半透明混合，透明度 ∝ |值|×0.5）；`add_optimistic` 在请求往返期间先摆上玩家落子，失败由 `_apply` 覆盖回滚；`highlight_points` 画候选点/推荐点圆环；`set_move_seq` 记录手顺供 `move_no_in_seq`（`:586`）定位。
- 备注：`EST_MARK`（`:664`）与幽灵子用于目差估计标记；`PAT_HOLD_MS`（`:169` 附近常量区）定义摸头按住阈值。

### MiniBoard / GameLibrary / GameReport【常】
- 文件：`game/scripts/ui/MiniBoard.gd:21` / `game/scripts/ui/GameLibrary.gd:276`（`set_games`）`/ :365`（`_update_detail`）`/ :407`（`_step_by`） / `game/scripts/ui/GameReport.gd:48`（`pick_notes`）`:68`（`pick_losses`）`:94`（`move_strip`）`:138`（`_rebuild_text`）`:222`（`_draw_board`）
- 逻辑：`MiniBoard._draw` 纯 `_draw` 绘制 19 路缩略盘（不建子节点，省渲染）；`GameLibrary` 管理本地棋谱列表、选中详情与步进回放；`GameReport` 用纯函数挑「点评最多 4 条（取最近的）」「亏损手按 `drop` 降序取前 2」「最近 14 手手顺」，并因中文字体问题把文字用 `Label` 叠加而非 `draw_string`。
- 备注：`pick_notes`/`pick_losses` 对脏数据逐项类型检查、不抛异常。

### JosekiCard.apply_event / set_panel_overlap / clear / view_window / _tick / _draw【常】
- 文件：`game/scripts/ui/JosekiCard.gd:103` / `:142` / `:155` / `:213` / `:252` / `:344`
- 逻辑：`apply_event` 解析后端 `joseki` 事件：`formed` 表示库线走完直接 `clear`；`deviated` 不算收尾，只有 `mistake` 非空才上卡；`show_card=false` 不上卡；玩家手动关掉同 `name+kind` 的不再自动弹；`set_panel_overlap` 命中矩形即淡出、离开恢复；`_tick` 兜底 TTL 收起；`view_window` 把库线前后 2 手窗口映射到卡片网格。
- 备注：注释强调「脏输入绝不抛」，参数用无类型 `Array` 以兼容旧后端混跑。

### LaunchScreen.normalize_style / set_progress / close / _draw_breath / _draw_ribbon / _draw_crystal / _draw_footer【常】
- 文件：`game/scripts/ui/LaunchScreen.gd:41` / `:70` / `:79` / `:147` / `:192` / `:258` / `:314`
- 逻辑：`STYLES`（`:36`）定义多套纸幕风格，`normalize_style` 脏值回落默认；`_draw` 按时间分层画呼吸底光、飘带、晶体与进度页脚，全部在 `_draw` 内完成，不依赖贴图；`set_progress` 更新环形进度；`close` 触发淡出并 `queue_free`。
- 备注：由 Launcher 动效与对局开场共用。

### TitleScreen.set_restart_mode / set_resume_mode / fade_out / fade_in / open / set_alpha【常】
- 文件：`game/scripts/ui/TitleScreen.gd:233` / `:241` / `:266` / `:275` / `:284` / `:258`
- 逻辑：标题页按当前对局态显示「重新开始/继续」；`set_alpha` 统管整体透明度，`fade_in/out` 用 Tween 控制；`open` 播入场。
- 备注：`entry_needs_restart`（`Main.gd:3660`）决定主按钮文案。

### GufengTheme.PALETTES / apply_preset / contrast_ratio / font / display_font / build_theme / panel【创新】
- 文件：`game/scripts/ui/GufengTheme.gd:18` / `:242` / `:303` / `:320` / `:336` / `:734` / `:412`
- 逻辑：`PALETTES` 内置 5 套国风配色（墨/宣/青瓷/朱砂/夜读等），`apply_preset` 写入当前色板并重建 StyleBox 缓存；`relative_luminance`（`:299`）/`contrast_ratio`（`:303`）按 WCAG 公式校验正文与背景对比度（门卫阈值 ≥4.5:1）；`font()`/`display_font()` 懒加载并缓存字体资源；`build_theme` 产出整棵 `Theme`。
- 备注：INNOVATION「主题」原文即「五套主题配语义 token 与 WCAG 对比度门卫」，`theme_options`（`:281`）供设置页列出。

### AzureAvatar.vrm_candidates / _load / _parse_springs / _build_rig / _rest_global / _bone_axis_world / _cur_global_xform【常】
- 文件：`game/scripts/ui/AzureAvatar.gd:129` / `:169` / `:275` / `:307` / `:321` / `:331` / `:371`
- 逻辑：`vrm_candidates` 按平台给出候选 VRM 路径，`_load` 失败逐个回退并在全失败时退到占位体；`_parse_springs` 读取 VRM 弹簧骨定义用于头发/裙摆物理；`_rest_global`/`_cur_global_xform` 缓存骨骼静止姿态与世界变换，`_bone_axis_world` 取骨轴构造局部坐标系，供 `_aim` 指向。
- 备注：`_collect_glow`（`:228`）/`glow_energy`（`:250`）解析自发光材质强度。

### AzureAvatar._set_pose / _aim / _pose_w_sit / _pose_skirt / _set_rig【常】
- 文件：`game/scripts/ui/AzureAvatar.gd:381` / `:386` / `:409` / `:456` / `:307` 附近
- 逻辑：`_aim` 用双骨骼解析 IK 让上臂/大腿指向目标方向；`_pose_w_sit` 是鸭子坐/坐姿的固定骨角组合（膝、踝、脚背），`_pose_skirt` 让裙摆骨骼随坐姿外张避免穿模；`_set_pose` 统一套用并缓存。
- 备注：程序化摆姿不依赖额外动画资产。

### AzureAvatar._build_chains / _chain_wind / _animate_sway / _animate_blink / _animate_face / _animate_tilt【常】
- 文件：`game/scripts/ui/AzureAvatar.gd:539` / `:578` / `:721` / `:753` / `:643` / `:800`
- 逻辑：`_build_chains` 从弹簧定义构造发/裙摆骨链；`_chain_wind` 每帧对每条链在链根位置采样 `Ambience.wind_at`，不同位置受风相位不同产生「阵风掠过」效果；`_animate_face` 驱动口型/表情 blendshape，`_animate_blink` 随机眨眼间隔，`_animate_sway` 呼吸摆动，`_animate_tilt` 摸头时歪头。
- 备注：注释说明「风的可视化完全由布料/头发物理响应体现，不用粒子」。

### AzureAvatar.set_mood / _mood_parts / MOOD_PART_MAP / play_expression / _expr_steps_for / _animate_expression / _animate_blend【常】
- 文件：`game/scripts/ui/AzureAvatar.gd:898` / `:884` / `:873` / `:938` / `:958` / `:993`
- 逻辑：`MOOD_PART_MAP` 把情绪名映射到表情 blendshape 组合并按愉悦度调强度；`play_expression` 把后端的表情关键帧序列（`_expr_steps_for`）按时间插值到当前混合权重（`_animate_blend`），播完回落中性；找不到目标表情时退回开心/点头等通用组合。
- 备注：`set_blush`（`:850`）与 `_update_night`（`:932`）负责害羞与夜间降低亮度。

### PetMode.mood_band / mood_color / reaction_lines / pick_reaction / bubble_ttl / clamp_menu_position / is_pet_click【常】
- 文件：`game/scripts/ui/PetMode.gd:755` / `:781` / `:769` / `:773` / `:795` / `:799` / `:805`
- 逻辑：`mood_band` 先把情绪名分到 low/high/curious，未收录则按愉悦度 `v` 分档（<0.42 low，>0.62 high）；`mood_color` 用愉悦/好奇/唤醒三维在三色间 `lerp` 出光环色；`bubble_ttl` = clamp(2.5+0.075×字数, 3, 9) 秒；`is_pet_click` 以 `DRAG_CLICK_MAX` 区分摸头与拖动。
- 备注：`REACTIONS`（`:47`）为各情绪分组的摸头台词表。

### PetMode.set_mood / play_pat_effect / _on_pet_input / _process / draw_fx / ChoiceDialog / ModeTransition【常】
- 文件：`game/scripts/ui/PetMode.gd:398` / `:447` / `:490` / `:561` / `:626`；`game/scripts/ui/ChoiceDialog.gd:31`；`game/scripts/ui/ModeTransition.gd:62`（`alpha_at`）`:84`（`cover`）`:99`（`reveal`）
- 逻辑：`_on_pet_input` 按下记录位置与时间，松开若位移 < `DRAG_CLICK_MAX` 则触发 `play_pat_effect` 并取对应分组台词，否则交 `PetView` 惯性；`ChoiceDialog` 用 `await finished` 让调用方同步拿选择结果；`ModeTransition.alpha_at` 计算纸幕进度曲线，`cover/reveal` 负责切换场景前后的遮罩。
- 备注：过渡遮罩由 PetShell 在拉起对局子进程前调用。

### Ambience._process / wind_at / wind【常】
- 文件：`game/scripts/ui/Ambience.gd:17` / `:24` / `:37`
- 逻辑：风向由两个低频正弦叠加缓慢偏转（0.083Hz 与 0.031Hz）；`wind_at(pos)` 计算阵风包络（0.31Hz，带 x/z 位置相位差）×慢包络 + 三维湍流正弦，风速 0.55+1.7×gust×slow，返回向量场；`wind()` 返回原点参考风。
- 备注：自用版去掉地面/护栏/山水，仅保留风场供化身采样。

## game/scripts/minigame —— 桌游小游戏

> 大白话：桌游《深海科考》的界面与交互：棋盘格子、点击操作、桌游内对话展示。

### board_game_brain.state_summary / table_summary / candidates / _add_inside / _add_outside / apply / recommended【常】
- 文件：`game/scripts/minigame/board_game_brain.gd:75` / `:116` / `:150` / `:169` / `:280` / `:315` / `:350`
- 逻辑：本地参考层把局面转成文字摘要（自身状态、各回合行动、公开日志）；`candidates` 先收集回合内可行行动（`_add_inside` 场上/任务，`_add_outside` 舱外移动与返航），按行动类型与阵营偏好打分排序并返回权重；`apply` 把选定行动落到 `GameState` 并断言合法；`recommended` 与 `candidates_text`（`:358`）给模型提示提供候选文本。
- 备注：模型不可用时前端用最高分候选回退，保证小游戏仍可玩。

### board_game_chat.is_meaningful / add / _too_similar / _same_head / recent / recent_by / mark_spoke / mention_targets / choose_responders / pick_reactor【创新】
- 文件：`game/scripts/minigame/board_game_chat.gd:33` / `:52` / `:84` / `:96` / `:104` / `:128` / `:159` / `:171` / `:185` / `:228`
- 逻辑：`is_meaningful` 过滤纯标点/单字噪声；`add` 入滚动记录并去重（`_too_similar` 字符重合率、`_same_head` 同开头）；`mention_targets` 从文本里抽「@/点名/阵营词」；`choose_responders` 用 `pick_reactor` 按「被点名优先、情绪/阵营权重、冷却、随机」选出 0–2 个发言者，并记录谁刚说过话避免连刷。
- 备注：INNOVATION「小游戏」相关条目所述「群聊式桌上对话」在本文件实现调度。

### board_game_talk.pick / intent / answer / cooldown_ms【创新】
- 文件：`game/scripts/minigame/board_game_talk.gd:49` / `:74` / `:104` / `:180`
- 逻辑：`intent` 按关键词判定玩家在问位置/下一步/任务/氧气/道具等；`answer` 直接读 `GameState` 填模板回答（不调模型），保证事实准确；`pick` 从模板池随机挑一句不重复；`cooldown_ms` 按回答长度给冷却避免刷屏。
- 备注：INNOVATION「小游戏」写明「问位置/下一步/任务/多大氧时直接读局面回答」。

### board_game_view._valid_teams / _toggle_invite / _players_payload / _build_lobby【常】
- 文件：`game/scripts/minigame/board_game_view.gd:471` / `:554` / `:619` / `:310`
- 逻辑：大厅里自由勾选本局参与的助手与阵营；`_valid_teams` 校验队伍有效（每队人数/阵营不冲突）；`_players_payload` 生成 `/boardgame/start` 负载；`_build_lobby` 程序化建卡片与规则说明。
- 备注：参与者记在 `_participants`，影响后续 AI 行动与聊天频率。

### board_game_view._run_ai_turn / _delay_for / _base_url_for / _post_json / needs_force_end_turn / _begin_turn【创新】
- 文件：`game/scripts/minigame/board_game_view.gd:1057` / `:1199` / `:1209` / `:1222` / `:1053` / `:1024`
- 逻辑：AI 回合先由 `brain.candidates` 算本地候选并重排，再 POST 到当前助手后端的 `/boardgame/decide` 让模型在候选里选行动，模型超时/出错则回退本地最高分；`_delay_for` 按行动类型与性格给 0.8–2.6s 不等的拟人延迟；`needs_force_end_turn` 在行动耗尽或超过步数上限（`FORCE_END_STEPS=80`）时强制结束回合防死循环。
- 备注：每个 AI 用 `_base_url_for(assistant)` 路由到各自后端，实现不同人格同桌。

### board_game_view._handle_player_chat / _enqueue_chat / _pump_chat / _ask_say / _claims_past_action / _action_chain_text【创新】
- 文件：`game/scripts/minigame/board_game_view.gd:2106` / `:2073` / `:2095` / `:2339` / `:2407` / `:2500`
- 逻辑：玩家发言先 `_enqueue_chat` 串行入队，`_pump_chat` 一次只处理一条并带消息 id 防过期；`_handle_player_chat` 拼装局面摘要 + 行动链 + 候选意图，POST 各助手 `/boardgame/chat` 拿选择与台词；`_claims_past_action` 检测模型是否在编造没做过的行动并纠正；`_action_chain_text` 生成「我上一轮做了什么」的事实文本。
- 备注：INNOVATION「小游戏」v5.3.9「玩家发言串行入队」在这里落地。

### board_game_view._pick_jealous / _continue_thought / _maybe_banter / _same_faction_mate / _speak_local / _refresh_all【常】
- 文件：`game/scripts/minigame/board_game_view.gd:2175` / `:2213` / `:2227` / `:2263` / `:2306` / `:1242`
- 逻辑：`_pick_jealous` 按角色关系挑可能「吃醋/回怼」的助手；`_continue_thought` 让刚发言的助手接着说半句；`_maybe_banter` 在回合间隙按概率触发同阵营互损；`_speak_local` 走前端 TTS 播报（先字幕后语音），`_refresh_all` 统一刷新棋盘、行动条、日志与状态。
- 备注：台词由后端 `say` 返回的动作+文本组成，前端解析后决定气泡/语音。

### board_game_view._player_action / _on_hud_action / _modal 系列 / _show_card_detail / _show_question / _show_result / _send_finish / _post_finish【常】
- 文件：`game/scripts/minigame/board_game_view.gd:1736` / `:1596` / `:1774` / `:1854` / `:1956` / `:2009` / `:2023` / `:2037`
- 逻辑：`_player_action` 校验合法性后调 `GameState` 并把行动结果记入公开日志；HUD 按钮按阶段启用；`_show_question` 为答题卡给选项与倒计时；终局 `_send_finish` 收集名次/称号/事件，`_post_finish` 逐助手 POST 终局总结，让记忆里留下「和谁玩过、发生了什么」。
- 备注：终局记忆是后端「小游戏记忆」的入口。

### engine/game_state._setup_players / _build_decks / completion_rate / start_phase / _begin_round / _advance_turn / _end_phase / check_phase_task【常】
- 文件：`game/scripts/minigame/engine/game_state.gd:63` / `:140` / `:236` / `:387` / `:474` / `:495` / `:553` / `:571`
- 逻辑：开局按阵营发座位/角色/物品牌；`completion_rate` 用已揭晓任务数÷总数计进度；阶段机：`start_phase` 进入下一区段，`_begin_round` 重置行动点与标记，`_advance_turn` 轮转且跳过离线/眩晕，`_end_phase` 结算（缺氧/弃任务/进入下一段），`check_phase_task`/`_spec_met`（`:592`）判定阶段任务条件是否满足。
- 备注：所有阶段切换带日志事件供 UI 与聊天摘要使用。

### engine/game_state.act_dock_out / act_outside_move / act_outside_return / _settle_outside_cell / _apply_effect / act_sub_move / _apply_marker_penalty / act_board_seize / act_board_jam / act_switch_sub / act_use_item / answer_question / act_end_turn【常】
- 文件：`game/scripts/minigame/engine/game_state.gd:787` / `:875` / `:981` / `:1021` / `:1092` / `:1276` / `:1335` / `:1513` / `:1546` / `:1566` / `:1604` / `:1673` / `:1692`
- 逻辑：舱外探索按 `map_model` 的可通行格与步数移动，落格后 `_settle_outside_cell` 触发事件并 `_apply_effect` 结算（氧气/物品/标记）；舱内会战提供「夺取/干扰」两种对抗动作按对抗值比较；`_apply_marker_penalty` 在携带阻碍标记时扣行动/氧；答题 `answer_question` 判对错并回行动点。
- 备注：动作统一返回 `{ok, msg, events}` 供 UI 展示。

### engine/game_state._advance_tracks / _complete_batch / steps_home / task_info / _draw_card【常】
- 文件：`game/scripts/minigame/engine/game_state.gd:1716` / `:1733` / `:338` / `:273` / `:662`
- 逻辑：`_advance_tracks` 推进氧气/时间/腐蚀等全局轨道，跨阈值触发事件与失败条件；`_complete_batch` 一次性完成同批任务并计分；`steps_home` 用 `map_model.distance_map` 返回到最近安全点/母船的步数（用 AI 与 `board_game_talk` 回答）；`task_info` 输出任务文本与完成度。
- 备注：`distance_map` 为 BFS 距离场，见 `map_model`。

### engine/rules.constants / TASKS / SUBMERSIBLES / SEATING / CREATURES【常】
- 文件：`game/scripts/minigame/engine/rules.gd:6`–`:70` / `:262` / `:349` / `:379` / `:70`
- 逻辑：集中定义盘面规格（区段与带）、任务卡、可下潜器、座位顺序、生物/事件表；`SEATING` 固定玩家轮转次序，`SUBMERSIBLES` 定义载具移动与搭乘限制。
- 备注：纯数据表，便于平衡调整与测试。

### engine/ai.take_action / _act_outside / _home_steps / _act_inside【常】
- 文件：`game/scripts/minigame/engine/ai.gd:6` / `:21` / `:78` / `:105`
- 逻辑：`take_action` 是本地启发式代理：`_act_outside` 优先向未完成目标/氧气补给点移动，`_home_steps` 估算回家步数，`_act_inside` 按任务需要选会战/答题/用道具；固定 0.75 概率直接采用最优，其余随机扰动，制造可被识破的「性格选择」。
- 备注：LLM 不可用时的兜底，也用于回归测试。

### engine/map_model.band_of / layer_of / neighbors / passable / step_targets / distance_map【常】
- 文件：`game/scripts/minigame/engine/map_model.gd:81` / `:96` / `:126` / `:150` / `:161` / `:174`
- 逻辑：`band_of(x,z)` 用对角划分把方格映射到带区（`(x+z)` 与 `(x-z)` 过阈值），`layer_of` 判层；`neighbors` 给四邻并去越界，`passable` 按地形/标记判可通行；`distance_map` 从源点做 BFS 返回全盘步数场，`step_targets` 取下一步可走格。
- 备注：`board_game_talk` 的「下一步/我在哪」与 AI 寻路都依赖此模块。

### minigame/ui 组件（程序化绘制）【常】
- 文件：`game/scripts/minigame/ui/board_view.gd`（带区棋盘绘制）/ `area_view.gd` / `board_actors.gd`（`sync`、`play`）/ `action_bar.gd` / `info_bar.gd` / `public_ledger.gd` / `telemetry_panel.gd` / `card_detail.gd` / `log_window.gd` / `task_title.gd` / `ui_meter.gd` / `ui_theme.gd`
- 逻辑：全部在 `_draw` 里绘制，不建子节点；`board_view` 用 `map_model.band_of` 画斜带底色并叠加高亮格；`board_actors` 的 `sync` 把逻辑玩家位置对齐到格心，`play` 用 Tween 做移动/受击动画；`ui_meter` 用 22 段分段条显示数值并随阈值变色；`ui_theme` 集中色值；`task_title` 自绘标题避免中文字体缺字。
- 备注：`board_game_view.gd:1-120` 的组件清单与事件回调（`_on_hud_action` 等）是这些组件的装配处。

## peek/ —— 桌宠窥屏与资料扫描

> 大白话：项目的"眼睛"：截取屏幕、识别屏幕文字、理解画面内容；也负责扫描资料文件夹里的图片。

### azure_peek.foreground_window / find_behind_window【常】
- 文件：`peek/azure_peek.py`（对应函数）
- 逻辑：用 Win32 `GetForegroundWindow`/`GetWindowText` 取前台窗口标题与进程名；`--peek-behind` 模式下 `find_behind_window` 忽略桌宠自身与白名单窗口，找桌宠后面那一层真实窗口；隐蔽模式下调整窗口透明度抓图。
- 备注：抓屏前会检查窗口矩形非空，失败返回空结果不抛异常。

### azure_peek.load_ocr / run_ocr_items / run_ocr【创新】
- 文件：`peek/azure_peek.py`（`load_ocr`/`run_ocr_items`/`run_ocr`）
- 逻辑：优先加载 RapidOCR，缺失时回落 PaddleOCR 并用 monkeypatch 屏蔽依赖检查；`run_ocr_items` 逐框输出文本+坐标+置信度；`run_ocr` 按 `round(y/12)` 分行再按 x 排序，拼成带换行的正文字符串并保留原始条目。
- 备注：OCR 文本足够时跳过 VLM 是 INNOVATION「资料扫描」双通道的窥屏版；不固定窗口标题，适配任意窗口。

### azure_peek.run_vlm_api / run_vlm_cpu / main（快速模式与原子写）【创新】
- 文件：`peek/azure_peek.py`（`run_vlm_api`/`run_vlm_cpu`/`main`）
- 逻辑：`run_vlm_api` 走 OpenAI 兼容 `/chat/completions` 把截图 base64 发给本地 VLM；`run_vlm_cpu` 是 llama.cpp server 的纯 HTTP 回退；`main` 先 OCR，若识别正文 `>=24` 字直接走快速路径发文本，否则才调 VLM；结果先写临时文件再 `os.replace` 原子落盘，并把运行日志写文件便于排查。
- 备注：对应 INNOVATION「图片先走 OCR，正文足够就跳过 VLM」；`--peek-behind`/`--fast` 等参数由 PetShell 传入。

### azure_files.timetable_from_ocr / _merge_courses / _cell_parts / _clean_course_title / _mmdd_date【创新】
- 文件：`peek/azure_files.py`（`timetable_from_ocr` 约 `:205` 起；辅助函数在其前后）
- 逻辑：把 OCR 条目按几何位置还原成课程表：先按 x 聚成列（星期几）与行（节次），用坐标距离阈值判断落在哪个格子，再 `_cell_parts` 拆「课程名/教室/教师」，`_clean_course_title` 去掉周次/学分等噪声，`_merge_courses` 合并跨节次同名课并记录起止节；`_mmdd_date` 解析月日生成具体日期。
- 备注：输出结构化 `courses` 写 `schedule.json`，由 PetView 日历与 `site/index.html` 消费；为 INNOVATION「资料扫描与共享网页」的核心算法。

### azure_files._read_docx / _pptx / _pdf / _xlsx / _image_text / _process / main【创新】
- 文件：`peek/azure_files.py`（同名函数）
- 逻辑：按扩展名分派解析：docx 解析 `document.xml`、pptx 取各页 `a:t`、pdf 用 PyMuPDF 抽文本、xlsx 用 openpyxl 读共享字符串；图片走双通道（先 OCR 正文，`>=24` 字就跳过 VLM，否则调 VLM 图片接口）；`_process` 汇总文本/日程/课程并写 `schedule.json` 与统计信息；`main` 支持文件清单/单目录参数。
- 备注：INNOVATION「资料扫描」明确此双通道策略；解析失败单文件跳过不影响整批。

## tools/ 与 katago_service/ —— 后端工具与服务化

> 大白话：外围工具：本地大模型启动器、定式提取、网页发布代理，以及独立运行的 KataGo 服务。

### start_vlm_server.main（锁、健康检查、参数组装）【常】
- 文件：`peek/start_vlm_server.py` 主函数
- 逻辑：以文件锁防重复启动；先访问 `GET /health`，已有健康服务直接退出；按硬编码模型路径/端口/GPU 层数拼 llama-server 参数（`-ngl`、上下文、线程、量化），子进程独立日志；启动后轮询健康检查，超时杀进程并返回错误码。
- 备注：与 `start_llm_server.py` 同构，供窥屏/资料扫描调用。

### start_llm_server._generation_ok / _pid_on_port / _image_of / _restart_stuck / _launching_other / _game_alive / _spawn / main【创新】
- 文件：`tools/start_llm_server.py`（对应函数）
- 逻辑：`_pid_on_port` 用 netstat/tasklist 定位占端口的 PID 与进程映像；`_generation_ok` 发一个极短最小生成请求并校验是否返回有效 token（识别「进程活着但只会吐 EOS」的卡死）；不健康且是自家 llama-server 时 `_restart_stuck` 杀旧进程再 `_spawn`；`_launching_other` 检测另一助手是否正在启动，避免同时抢同一模型槽位；`main` 循环重试并写锁/日志，`_game_alive` 判断是否还有前端在跑。
- 备注：`_spawn` 的 `--reasoning-format`、`--no-mmap`、jinja 模板等参数按后端配置生成；对应 INNOVATION「本地优先」「单槽位串行」的稳定性实现。

### joseki_extract.corner_normalize / dedupe_lines / _play_line / to_entry / extract【创新】
- 文件：`tools/joseki_extract.py`（对应函数约 `:31`–`:520`）
- 逻辑：从 KataGo 分析 JSON 中筛出高分候选，`_play_line` 沿 Top-1 主线逐手推演（靠 `ownership`/`moveInfos` 的 order），`corner_normalize` 把角部坐标归一化到 0–3 象限，`dedupe_lines` 按对称变换去重近似定式，`to_entry` 生成 `{name, corner, line, candidates, k}` 条目，`extract` 汇总写题库文件。
- 备注：INNOVATION「定式题库」说明题库来自本地 KataGo 自对弈实测提取而非背诵，本脚本即提取器。

### publish_site.Test-VercelApiDirect / proxy / deploy / verify / cleanup【常】
- 文件：`tools/publish_site.ps1`
- 逻辑：脚本无 `param()` 块、手写参数解析（便于 `-File` 调用）；`Test-VercelApiDirect` 探测直连 Vercel API 是否可用，不可用则设 `HTTPS_PROXY` 走本地代理；部署后轮询部署状态并校验线上 URL 返回 200；`finally` 清理临时环境变量与临时目录。
- 备注：配合 `vercel_api_proxy.py` 解决本机网络无法直连的问题。

### vercel_api_proxy._handle / _pipe / CONNECT 重写【常】
- 文件：`tools/vercel_api_proxy.py`
- 逻辑：本地 HTTP 代理监听回环端口，把发往 Vercel API 的 `CONNECT` 主机名重写为可达地址，双向 `_pipe` 转发数据并处理半关闭；只允许白名单主机，其他直接拒绝。
- 备注：仅本机回环可用，进程随部署脚本生命周期退出。

### katago_service.server：状态机 warming/ready/dead + 后台预热【创新】
- 文件：`katago_service/server.py`（`lifespan`、`/health`、`/analyze`、鉴权与锁）
- 逻辑：应用启动时在后台线程起 KataGo 子进程并预热，状态先 `warming` 后 `ready`，子进程异常退出置 `dead` 并写最后错误；`/health` 返回状态与后端标识；`/analyze` 在非 `ready` 时立即 503，否则加请求锁做「分析一帧」；用共享 token 做请求鉴权（`X-Azure-Token`/HMAC 比较），并限定允许的 CORS 来源。
- 备注：INNOVATION「KataGo 也服务化：常驻 analysis 子进程、warming/ready/dead 状态机、非 ready 立即 503、token 鉴权」即指此文件。

### katago_service.proc.KatagoProcess【创新】
- 文件：`katago_service/proc.py`
- 逻辑：`start` 起 `katago analysis` 子进程并绑定 stdout/stderr 读取线程；`drain_stderr` 持续读错误输出并滚动保存最后若干行，避免管道写满阻塞；`analyze` 为每个请求分配自增 id、写入查询行、用 `Future` 等待对应回包并按超时返回；`warmup` 发一个空盘小预算分析确认就绪；`STREAM_LIMIT` 等常量限制单行长度防脏数据撑爆内存；退出时 `terminate` 后兜底 `kill`。
- 备注：异步 `id → Future` 映射保证多请求不串包，是状态机 `ready` 判定的基础。

## site/ 与 dev_local.ps1 —— 共享网页与服务编排

> 大白话：共享日程网页，以及本地版一键启动脚本（把本地大模型、语音、KataGo 和后端都拉起来）。

### site/index.html：日程分组排序、留言合并与本地缓存【创新】
- 文件：`site/index.html`（`<script>` 段约 `:244` 起）
- 逻辑：页面单文件无构建；加载 `schedule.json` 后按日期分组排序渲染时间轴与课程表，空数据时显示占位提示；留言来自后端生成的 `messages.json`（页面上无「后端 LLM 代写」，仅展示 + 留言表单走静态接口），前端把已读状态/昵称存在 `localStorage`，拉取用 `fetch(url, {cache:"no-store"})` 防止缓存旧内容；失败时保留上次缓存并显示离线提示。
- 备注：对应 INNOVATION「资料扫描与共享网页」——导出 `schedule.json`/`messages.json` 后页面自动更新；留言正文生成在后端，不在前端。

### dev_local.ps1：参数解析、Asset-Path、Start-Backend 身份校验与启动锁【常】
- 文件：`dev_local.ps1`（`Start-Backend`、`TtsDetection`、`Asset-Path`、参数解析段）
- 逻辑：无 `param()` 块，按 `$args` 手写解析 `-SwitchOnly`/`-Assistant`/`-Stop` 等；`Asset-Path` 用仓库根拼相对资源路径；`Start-Backend` 起后端前先读 `user://azure_config.json` 的端口映射判断后端身份，并在 `.dev_state` 写 PID/启动锁，防止并发拉起重复进程；探测 TTS 端口后设「TTS 检测锁」决定是否拉起 CosyVoice。
- 备注：脚本头部约 `:1-120` 定义路径解析、PID 文件与端口常量。

### dev_local.ps1 四步编排、配置回写、-Stop 与托管标记【常】
- 文件：`dev_local.ps1`（后半段约 `:450` 起）
- 逻辑：按「KataGo 服务 → 主后端 8000 → 副后端 8001/8002 → TTS/VLM」顺序拉起，每步先健康检查已就绪则跳过；启动成功后用正则只更新配置文件中被拉起的 URL/端口字段，保留其余内容；`-Stop` 读 PID 文件逐个结束并删锁；脚本设置 `AZURE_SERVICES_MANAGED` 环境变量表明服务由编排脚本托管，后端据此决定退出时是否自清理。
- 备注：与 `Launcher.gd:_kick_services`、`Main._maybe_start_local_services` 共用同一入口，锁与幂等检查避免三处重复拉起。


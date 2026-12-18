# Azure · 全量项目文档（v5.0.2）

> 本文件是**完整项目地图**：系统架构、人格化 / 日程 / 记忆三条主通路、代码量审计结果、
> 每个第一方文件的作用、配置与测试入口、维护约定。
> 快速上手看 [README.md](README.md)；深度实现细节看 [TECHNICAL.md](TECHNICAL.md)。

---

## 1. 系统总览

Azure 是「桌宠为主程序、围棋为独立窗口」的本地优先桌面 AI 助手。同一套人格、情绪、
时间线、记忆与日程在桌宠、围棋窗口、后端重启之间保持连续。

```text
Godot 客户端（桌宠 / 围棋）
   │  HTTP + WebSocket（/api/*、/ws）
   ▼
FastAPI 后端（backend/app；Azure 8000 / Bordeaux 8001 双实例）
   ├── KatagoEngine ────── HTTP ──────> KataGo 云服务（katago_service，端口 8100）
   ├── LLMClient ───────── OpenAI 兼容 ─> 本地 llama-server（端口 8080）或云端 LLM
   ├── MemoryService ───── llama.cpp ───> qwen3-Embedding.gguf（后端进程内，CPU）
   ├── TTS ─────────────── HTTP ───────> CosyVoice（端口 9880）/ 阿里云 / 系统语音
   └── 资料箱 / 窥屏 ────── Python ─────> PaddleOCR + Qwen2.5-VL（peek/、端口 8090）
```

### 1.1 运行进程

| 进程 | 启动方 | 作用 |
| --- | --- | --- |
| Godot 桌宠 / 围棋窗口 | `game/Launcher.tscn` | UI、棋盘、拖动、聊天面板、TTS 播放 |
| FastAPI 后端 | `dev_local.ps1` / `backend/run_server.bat` | 编排、LLM、记忆、日程、WS 事件 |
| llama-server | `tools/start_llm_server.py` | 本地大模型（Qwen3.6 GGUF） |
| KataGo 服务 | `dev_local.ps1` / `katago_service/run_server.bat` | 常驻分析、候选点、胜率 |
| CosyVoice | `dev_local.ps1` / `server/start_tts_server.bat` | 本地语音合成 |
| VLM / OCR | `peek/start_vlm_server.py` 或外部服务 | 窥屏与资料箱识别 |
| 本地 embedding | **后端进程内**（`llama_cpp`） | 长期记忆向量；默认 CPU，不抢主 LLM 显存 |

### 1.2 数据文件

| 文件 | 内容 |
| --- | --- |
| `backend/data/life.db` | Azure 的慢变量、情绪快照、生命事件、日程 `schedule_items`、类别耗时 `schedule_stats` |
| `backend/data/bordeaux/life.db` | Bordeaux 的同构数据；日程读取时会与 Azure 合并成一张共享表 |
| `backend/data/memory.db` | `chat_history`、`episodes`、`memories`、`vectors`、`games` 归档 |
| `backend/data/profile.db` | 棋风画像、每局记录、persona 表（关系 / 情绪余温 / 互动数） |
| `backend/data/games.db` | 棋谱库、逐手、总结、注记 |
| `backend/data/joseki_progress.db` | 定式族出现计数 |
| `site` | 共享日程网页（`index.html` + 后端导出的 `schedule.json` / `messages.json`），已并入仓库 |

以上数据库均在 `.gitignore` 内，**不入库、不推送**。网页目录是运行产物，只由后端导出，
网页不得反写；每次资料处理 / 排班 / 状态 / 反馈后由 `schedule_export.py` 同步。

---

## 2. 人格化逻辑通路

这是「情绪 → 记忆 → 语言 → 表现」的完整闭环，按时间顺序如下：

1. **事件进入情绪**
   - `agent._mood_event(ev, reason)` 查 `emotion.EVENT_DELTAS` 立即结算三维情绪
     （愉悦度 `v` / 好奇度 `c` / 唤醒度 `a`），20 秒粘性窗口防止下一帧弹回。
   - 事件来源：落子、好手 / 俗手、聊天、摸头、走神、窥屏、悔棋、局末、提醒等。
   - 慢变量（精力 / 无聊 / 亲密 / 信任 / 掌控感）由 `life.py` 持久化，
     `agent._life_fields()` 读取；启动时按真实流逝时间结转。
2. **情绪小调用（可选）**
   - `agent._mood_llm_refine()` 在后台小调用里让模型给三维增量；
     v4.2.8 起 6 秒超时、可被下一句聊天取消，绝不占用聊天生成槽位。
3. **记忆写入**
   - 聊天 / 事件 / 日程 / 对局总结写入 `memory_service`。
   - `memory.py` 把三维情绪压成**二维情绪矩阵**（`emo_v` × `emo_a`）与九格标签
     （低落 / 不安 / 焦躁 / 淡然 / 平静 / 振奋 / 惬意 / 开心 / 兴奋）。
   - 向量由 `memory_service.EmbedProvider` 计算，带模型指纹与维度写入 `vectors`。
4. **提示词装配**
   - `agent._sys_msg()` / `_phase_messages()` → `prompt_chains.build_messages()`：
     人设 + `mood_note` + `persona_extra` + 长度约束。
   - `persona_extra` 依次是：关系阶段 / 最近胜负 / 夜間节奏 / 今天的小心思 /
     情绪语言节奏（`persona.emotion_language_note`）/ 慢变量语气（`agent.life_note`）。
   - **基线附近情绪语言节奏为空**，提示词逐字符不变；明显偏离时只给句长、问句、
     快慢的软约束，并保留「仍是 Azure、克制不卖萌」的人设边界。
   - **v4.5.0 · 情绪也决定方向**：`persona.emotion_policy` 把三维相对基线的标准化偏离经
     softmax 得到「追问 / 分享 / 收住 / 推进 / 安静」的相对压力；只有明显偏离才产出
     `reply_direction_note` 与问句预算（`ceil` 好奇压力，最多 2），基线时注段为空。
     未答问题按轮衰减、换说法再问打对折，降到地板自动移出，不会反复追问。
5. **语言参数**
   - `agent.chat_budget()` → 340 / 400 / 440 / 460 tokens；由 `agent_graph._prepare_chat`
     放进 `data["chat_budget"]`，`_speak_chat` 使用。
   - 不直接改人设文本，只改长度与节奏；棋评仍走全局 `llm_think_mode`。
6. **记忆召回**
   - `agent._long_term()` → `MemoryService.recall_for(query, mood=当前情绪)`。
   - 排序 = 语义余弦 + 情绪相似度 × 动态权重（0.25 → 0.40，随偏离基线放大）；
     加性偏置保证语义差距 > 0.40 时语义仍主导。
   - `memory_min_score=0.45` 过滤语义无关向量；关键词查询过滤“玩家 / 最近”等通用词，
     多词查询至少命中两个不同词，避免每句话都翻出全部旧事。
7. **主动回忆链**
   - 走神：`agent.idle_memory_hint()`，概率门 `idle_recall_chance()`；
   - 聊天：`agent.chat_recall_hint()`，只有明确「上次 / 还记得 / 之前」才开链；
   - 链状态在 `recall_chain.py`：1~3 步、20 分钟窗口、10 分钟链间冷却、
     聊天步间 90 秒、情绪跳变 / 换话题 / 到上限即收束；
   - 提示词里只是「此刻想起的旧事 · 可以提，也可以不提」，不强制提。
8. **表现层**
   - `message` 事件带文本；`speech` 事件带 `pitch`（当前情绪区域音高）；
   - 前端 `Main.gd` / `PetShell.gd` 播放 TTS 或预制语气音，`PetView.gd` 显示聊天气泡；
   - 头像 morphs / burst 由客户端按 `mood` 事件渲染。
   - **v4.5.0 同步语义**：只有落子宣告（`reveal`）严格等语音开口；点评 / 聊天 /
     闲置搭话文字先到、语音随后播，积压时按到达顺序等（不抢位）。

---

## 3. 日程逻辑通路

### 3.1 资料箱 → 课表 / 日程

1. `main._scan_files` → `file_service` 扫描资料箱；
2. 图片 / PDF 走 `peek/azure_files.py`：PaddleOCR + VLM；课表由 OCR 坐标还原；
3. `schedule.normalize_items`：
   - LLM 只负责抽取；**绝对日期由 Python 规则落地**：
     `relative_date`（明天 / 下周三 / M月D日）优先，LLM 的 `date` 只作兜底；
   - `day_part`（早上 / 中午 / 下午 / 晚上）补正「8:00 → 08:00 或 20:00」；
   - 课程保留星期 / 节次 / 教师 / 地点；同日期 + 时刻 + 标题去重；
4. `LifeStore.upsert_schedule` 写 `life.db`；
5. `auto_plan` 按优先级、EWMA 类别时长、James-Stein 收缩、机会约束、缓冲与锁定窗排班；
6. 每条例程写一条 `tag='schedule'` 长期记忆（meta 带 `schedule_id / title / start_ts`）；
7. **共享视图与网页（v5.0.2）**：`main._schedule_shared_items` 同时读 Azure / Bordeaux 的
   `life.db`，按日期 + 时段 + 标题去重，保留较新一条并加 `assistant_name` / `editor`；
   任何写日程的入口结束后调 `_sync_public_site`，由 `schedule_export.py` 写
   `schedule.json` / `messages.json` 到 `schedule_site_dir`。前端资料面板与网页都按
   `[Azure]` / `[Bordeaux]` 标签显示来源，留言板记录「这次谁处理了什么」。

### 3.2 聊天 → 日程 / 取消

1. `/api/chat` 回复完成后，`main._capture_chat_schedule` 起后台任务；
2. 先跑 `schedule_chat.extract_cancellations`（规则 + 必要时 LLM）：
   - 课程等固定项不取消；疑问句不取消；规则命中不调 LLM；
3. 取消：`LifeStore.set_schedule_status(..., "cancelled")`；
   `MemoryService.supersede_schedule_item` 让旧日程记忆失效，
   并写一条 `schedule:cancelled` 审计记忆；
4. 新增：`schedule_chat.extract`（v4.5.0 起带最近对话与 `refine_candidates`）→
   `schedule.normalize_items`（可带 `refine_id`）→ `LifeStore.upsert_schedule`
   → 按需 `auto_plan` → 写 memory → `ai_schedule` 只作面板刷新信号，不单独播报；
   - **隐式记录 / 原地细化**：玩家提到「有活动 / 要卖东西」但没给时间时，先写一条
     `when_text="待定"`、`start_ts=0` 的占位，不编造时刻；之后补充「活动是心理课」，
     模型用 `refine_id` 指回同一条，`upsert_schedule` 只补标题 / 备注 / 时间，不新建重复条目。
     细化目标只认本轮给模型看过的候选 id（`extract` 会把编造的 id 归零）；
     `upsert_schedule` 的细化查询还排除课程行——宁可新建，也不改课表。
5. 同一标题 + 同一天的新日程会让旧记忆 `supersede`（不删除，保留审计）。

### 3.3 聊天时的日程事实

1. `agent_graph._prepare_chat` 调 `schedule_facts.select(rows, 用户原话)`：
   - `time_ref` 认今天 / 明天 / 后天 / 周X / 下周X / M月D日 / 时段 / 整点（含中文数字）；
   - 有明确时间窗就只给该窗口条目；窗口为空明确给「没有安排」；
   - 认不出才退回未来 48 小时；
2. 注入 `prompts.life_context_block` 的【近期真实日程】段；
3. 出话后 `schedule_facts.conflict(reply, rows)`：
   - 只对「不用 / 没有 / 没事 / 有空」等否定式日程判断触发；
   - 「没有课」只与课程类条目比较，避免把晚上的电影误判成课；
   - 冲突时给模型一次按事实重说的机会，仍失败用确定性事实句收口。

### 3.4 玩家私人事实（v4.3.3）

1. `agent_graph._prepare_chat` 的非棋话题分支收集证据：
   - `agent.st.chat_history` 中 `role=user` 的原话；
   - `MemoryStore.recent_chats()` 里的 `user_text`；
   - 当前这句。
   助手旧回复**不进证据**，时间只用来判断合不合理。
2. 出话后 `personal_facts.unsupported(reply, evidence)` 逐句检查餐次 / 工作 / 睡眠 / 身体：
   - 只认动词之前的主语；「你呢」这类句末反问不算对玩家的断言；
   - 玩家问「我吃过了吗」不算证据；
   - 反向线索（饿了 / 没吃 / 外卖退掉）优先判定错误。
3. 命中后 `_fix_personal_claim` 让模型带一句事实核对重答一次；仍无依据或返回 JSON 时用
   `fallback_reply` 确定性收口，假事实不写聊天历史 / 长期记忆。

---

## 4. 记忆逻辑通路

### 4.1 写入

| 来源 | kind / tag | 情绪 |
| --- | --- | --- |
| 聊天 | `chat` / `chat:<mode>` | 当前三维情绪 → 二维矩阵 + 标签 |
| 走神 / 窥屏 | `event` | 当前情绪 |
| 日程 | `fact` / `schedule` | 无（日程事实不伪造情绪） |
| 取消日程 | `fact` / `schedule:cancelled` | 无 |
| 对局总结 | `game` | 无 |

- 单条上限 200 字，同 tag + 同 text 去重；重复写入复用同一行并更新 meta / 情绪标签。
- episode：6 轮 / 620 字 / 15 分钟空档 / 效价跳变 0.30 自动收束成摘要。

### 4.2 向量与召回

- 本地 `qwen3-Embedding.gguf`（1024 维）默认 CPU 编码；L2 归一化、LRU 缓存、批量编码。
- `EmbedProvider` 三态：`local` / `http` / `off`；本地失败可降级 HTTP，仍失败退回关键词。
- `vectors` 表存 `model` 指纹 + `dim`；召回只比较同模型、同维度的向量。
- 启动后台 `backfill_vectors()` 补齐当前模型的向量；没有向量时关键词召回。
- 排序：`语义分 + 情绪相似 × w`；`w = 0.25 + 0.20 × 平均偏离`，上限 0.40。
- 门槛：`memory_min_score=0.45`（向量）；关键词查询过滤通用词并要求多词命中。

### 4.3 supersede（事实失效）

- `status='active' / 'superseded'`；失效不删除，保留审计。
- 同一天 + 同标题新日程 → 旧日程记忆失效；
- 日程取消 → 按 `schedule_id` 失效；旧库无 meta 时按标题 + 时刻文本兜底；
- 重新写回同一条事实 → 自动重新激活，不会永远停在失效状态。

### 4.4 玩家私人事实守卫（v4.3.3）

- 只把玩家原话当证据；助手旧回复不算，避免长期记忆里「Azure 说她刚吃完晚饭」反过来
  证明这件事。
- 时间判断只用于合理性：15:59 说「刚吃完晚饭」按 `time` 处理；即使到了晚饭点，没有原话
  仍然按 `no_source` 处理。
- 检测范围：吃饭（早 / 午 / 晚 / 夜宵）、下班 / 忙完 / 到家、睡眠、感冒 / 不舒服。
- 失败开放：读聊天流水失败只退回内存历史，核对异常不影响正常出话。

### 4.5 记忆代谢与任务车道（v4.4.0）

- **episode 巩固-结晶**：收束时按「情绪峰值 × 0.55 + 轮数占比 × 0.30 + 近因 × 0.15」
  算巩固分；超过 0.55 写成 `episode_promoted`，普通聊天仍写 `episode`，都不删除。
- **低显著保留惩罚**：`salience < 0.35` 的旧摘要召回排序减 0.05，仍可被召回，但让位给
  更高显著的记忆。
- **somatic_charge**：编码时二维情绪离 `(0.5, 0.5)` 的绝对距离；召回排序第三项，
  权重 0.10（上限 0.12），不依赖当前心情。
- **任务车道**：`foreground / persona / background` 只计数与耗时，不排队、不改变顺序；
  `GET /api/lanes` 返回只读快照。

### 4.6 强思考与排程优先（v4.4.1）

- **强思考长超时链**：`LLMClient` 为档位 2 单独建一条超时 90 秒起的链，档位 0/1 仍用
  `llm_timeout_sec`（默认 45 秒）；强思考聊天关闭 token 流式，改走非流式长链；
  聊天出话等待档位 3 为 95 秒。
- **排程优先**：`main._capture_chat_schedule` 在判断前取消后台情绪小调用；后台日程判断
  上限从 10 秒放宽到 20 秒。本地单槽模型忙时，不会再出现“聊天正常但日程静默漏记”。
- **多事项提取**：同一句话里多个带时间的安排（“有活动”+“我打算先去某处”）分别输出，
  不再只保留其中一个；实测可同时得到 08:00 文创摊位与 09:50-11:25 心理团辅。

### 4.7 测试数据清理（v4.4.2）

- 右键菜单「清理测试」：第一次点击进入确认，4 秒内第二次点击才发请求。
- `POST /api/testing/reset` 清空 memories / vectors / chat_history / episodes、内存聊天历史、
  回忆链与聊天序号；取消后台情绪与聊天排程任务；`busy` 时拒绝执行。
- `life.reset_chat_state()` 删除 chat/idle/peer/greet 生命事件，并把慢变量与情绪时间戳
  重置到默认；`agent.mood.reset()` 后强推一次 `mood` 事件。
- 不删除日程、课程、棋谱与画像；菜单黑色压暗层与 Godot 默认黑底 tooltip 一并移除。

### 4.8 情绪方向 / 提速（v4.5.0）

- **情绪 → 回复方向（算法，不写死台词）**：`persona.emotion_policy` 用
  `(v, c, a)` 相对基线 `(0.58, 0.55, 0.30)` 的标准化偏离做 softmax，
  得到 `ask / share / hold / push / quiet / neutral` 的相对压力；只有超过
  `_POLICY_MARGIN=0.08` 的显著项才产出注段，问句预算 `ceil(_ASK_MAX * excess.ask)`（最多 2）。
  注段追加在系统消息末尾，**为空时提示词逐字符不变**（golden 提示词仍锁定）。
- **未答问题压力**：`agent._open_questions` 逐轮按 `0.45 + 0.35*ask` 衰减；
  换说法再问乘 `_REASK_SATIATION=0.5`；低于 `_REASK_FLOOR=0.18` 自动移出。
  已答的问题临时过滤，不会在同一回合被重复带回。
- **细化防误伤**：`schedule_chat.extract` 只接受候选列表里的 `refine_id`（模型编造的 id
  归零当新建）；`life.upsert_schedule` 的细化查询排除课程行，聊天补充永远不会改写课表。
- **语音提速**：`agent_graph._finalize_after_player` 的点评语音用 `defer_speech=True`
  丢到后台合成，与 own_turn 的引擎分析 / 模型出话重叠；下一处 `_emit_line` 在发
  `message` 之前 `_flush_pending_speech`，保证 `message → speech` 顺序与 `seq` 不错位；
  `player_move` 的 `finally` 收口时再 flush 一次，绝不留到下一回合。
  `_speak_own_turn` 的落子宣告改走 `no_think=True`（短宣告不需要推理预算，也不走流式）。
- **前端等待语义**：`SpeechPairing.should_wait_voice` 只在「要揭示棋子（reveal）」或
  「前面还有未显示台词（保序）」时等；点评 / 聊天 / 闲置 / 非法手提示文字立即显示，
  `turn_active` 不再扣住文字。「同步说话」开关的提示文案同步更新。

### 4.9 细化防误伤（v4.5.1）

- **只认候选 id**：`schedule_chat.extract` 把模型给的 `refine_id` 限定在本轮
  `refine_candidates` 里（空候选就全部归零）；编造的 id 当新建，不会改到别的日程。
- **课程只读**：`life.upsert_schedule` 的细化查询排除 `kind=course / period` 的行，
  聊天补充永远不改课表；目标查不到时退回普通插入（宁可多一条，不误伤课表）。
- **端到端用例**：先写「有个活动 / 卖东西」两条待定占位，再补充「活动是参加心理课」，
  断言同一条 id 被细化、总数仍为 2、`start_ts` 仍为 0。

### 4.10 周表恢复 + 清单紧凑（v4.5.2）

- **周表恢复**：撤销 v4.5.0 的连续时间轴 / 重叠分栏，回到 7 天 × 12 节网格——
  课程按起止节次占格；定时约定落到对应节次，同格多个约定合并成「N 项约定」块；
  与课程同格时改为课程块底部窄条，不遮课程标题。教师 / 地点 / 分级 / 理由仍在悬停卡。
- **表上方清单紧凑**：按天分组（`10-28 周三`），每条只占一行——左侧固定「时:分」列，
  标题单行省略（`clip_text + OVERRUN_TRIM_ELLIPSIS`），分级只留一个短标签；
  优先级 / 地点 / 理由移到悬停卡；已结束条目不再显示完成 / 推迟按钮。
- **为什么**：原先的清单把「完整日期 + 分级 + 优先级 + 两个按钮」都塞进一行，长标题还会
  折成两三行，十几条就成了一堵字墙、把周表挤到面板下方；紧凑后同一批条目少占一半高度。

### 4.11 短回答 / 主动提问 / 短补充（v4.5.3）

- **短回答算答过**：`persona.answers_question` 对问「什么 / 哪 / 怎么」的问句，接受 ≤6 字、
  含实际内容词、非反问的短回答（「手作」「心理课」「红色」）；纯是非问句仍只认明确的
  嗯 / 是 / 没有。已答的问题不会再被换个说法重问。
- **主动提问也记账**：`_finalize_idle` / `_finalize_peer` 把主动开口 / 窥屏时问过的问题交给
  `_update_open_questions`；下一轮聊天能自然接上，答了就收，没答按压力衰减。
- **短补充放行**：`schedule_chat.looks_schedulable(text, has_candidates)` 在有可细化候选时，
  允许 ≤24 字的短补充（「心理课 / 参加心理课」）进入抽取；没有候选时保持原闸门，
  避免为普通闲聊多发 LLM 调用。

### 4.12 资料扫描数据清洗（v4.5.4）

- **VLM 闸门**：`azure_files._ocr_is_rich` 判定 OCR 正文足够（≥80 字且含日期 / 时间 / 活动词）
  时不再调用本地 VLM；VLM API 失败也只为「OCR 读不出内容」的图回退 CPU，避免整批卡 300 秒。
- **公告重建**：`schedule._event_from_text` 把 OCR 的换行先拼回整段再解析——标题按
  「【公告标题】→ 日期与时间之间的短句 → 日期前最后一句」取，地点支持「地点：/ 在…举行 / 到…参观」，
  只有「下午 / 晚上」时用默认时段；已经过去的公告不再新建。
- **日期对齐 / 去重**：`reconcile_source_dates` 按标题片段对齐源文件里的明确日期（修正
  「本周六 → 下周」、11-04/11-05 这类误读）；`collapse_group_items` 把「第一小组…第九小组」
  的分批到场时间合并成一条主活动；`merge_event_fallback` 命中同一事件时补时间 / 地点 /
  备注，并把过长引文标题换回公告短标题。
- **过期过滤**：`drop_past_events` 只挡过期普通条目，课程表条目照常保留（补看过去几天的课）。
- **课程名清洗**：`_cell_parts` / `_clean_course_title` 归一全半角括号、去掉截图省略号与
  混进课程名的教师姓氏（「体育足球（男孙)」+ 孙峰 → 「体育足球（男）」）；
  `_merge_courses` 合并同日期 + 同节次 + 同名的重复课程块并补齐缺失字段。

### 4.13 资料重扫补漏（v4.5.5）

- **合并来源清理**：`delete_schedule_source` 从「source 精确匹配」改为「source 包含任一
  扫描文件名」；旧图留下的 `a.jpg,b.jpg` 合并来源行不会在重扫后残留、和新的结构化结果重复。
- **源文件过期兜底**：`drop_past_source_items` 先用规则抽取出每个文件的公告日期与标题；
  若源公告已过期，而 LLM 把「本周六」算成下周，就按「条目最匹配的文件 + 标题二元组重叠 ≥2」
  挡掉该条；同一群里另一条未来考试不会因为共享「77期党校初级班」被误伤。

### 4.14 知识查证与窗口转场（v4.6.0）

- **触发规则**：`knowledge.need(text, reply)` 是纯函数——排除日程 / 棋局 / 私人话题；明确知识
  问句（什么是 / 为什么 / 怎么 / 原理 / 区别…）或她上一句露怯（「我不确定」）时触发。
  查证是后台任务，不占 `busy`、不拖慢 HTTP 回包。
- **网页查证**：`DeepSeekWebClient` 用用户自己的 token / cookie 走网页版会话：先
  `chat_session/create`，再 `chat/completion`；兼容 SSE 增量 / 累积全文与普通 JSON。
  超时、协议变化、空结果一律返回空串，只打日志。
- **结构化**：`parse_structured` 只接受 `topic / summary / facts / confidence`；没有按 JSON
  回答的正文只当 0.5 低置信（默认阈值 0.55 下不写）；置信度不足不写记忆。
- **记忆**：写入 `memories(kind="knowledge")`，`meta` 保留完整结构；同一 `topic_tag` 刷新时
  旧条目 supersede（保留审计、不删除）；`render_note` 按 query 二元组重叠选最多 2 条注入。
- **注入**：只插在聊天 `life_context_block` 的长期记忆段之后；空串时输出逐字符不变；
  标题是「她查过的资料」，要求不念出处、不背全文。`knowledge_enabled=false` 时不读不写。
- **窗口转场**：`ModeTransition` 纸张覆盖层（0.22s 盖 / 0.28s 揭，smoothstep 纯函数）；
  桌宠先盖纸、等 0.35s 给子进程建窗后再最小化；新窗口第一帧 `cover_now`，棋盘 / 侧栏建好
  就 reveal，不把「等 CosyVoice」的对话框挡在纸下面。`Launcher` 按 `--pet-x/y` 选屏并居中，
  `Main._enter_game_window` 对 `--from-pet` 不再抢回主屏；快速退出不会把桌宠留在最小化。
- **API**：`POST /api/knowledge/search`、`GET /api/knowledge/recent`；`/api/health` 增
  `knowledge_available`，不返回 token / cookie。

### 4.15 审美基线与发展（v4.6.1）

- **基础眼光**：`app/aesthetics.py` 的 `BASELINE` 定义八个维度（情绪与余韵 / 笔触与手作感 /
  骨气与结构 / 温柔与含蓄 / 叙事与留白 / 安静与日常感 / 新奇与实验 / 热闹与明快），
  初始值重前六项、轻热闹；不是按热度投票，也不是写死的作品答案。
- **玩家偏好**：`merge_user_evidence` 从最近对话识别「我 / 自己 + 喜欢 / 选 …」、已知作品的
  短答与正负情感，写成 `owner="user"` 的条目；**不改 Azure 的轴线**，只用来接住对方说过的话。
- **自己的发展**：`learn_from_reply` 只学 Azure 自己的明确好恶；新判断才按 `LEARN_RATE`
  微调轴线（同一判断重复出现不重复学习）；作品去重、上限 40 条，状态写进
  `profile.db` 的 `persona` 表 `aesthetic` 键，跨重启恢复。
- **聊天接线**：`agent.aesthetic_note()` 生成「你的审美」段，只在非棋闲聊里追加到系统消息；
  `_guard_aesthetic_reply` 在偏好题上检查回答是否带自己的判断（只报热门名 / 空短答会重答一次，
  仍不合格就用「只讲标准、不硬选作品」的 `taste_fallback`），并在玩家已说过偏好时删掉句尾
  「你呢 / 你最喜欢哪个」这类空洞反问。
- **关闭**：`aesthetic_enabled=false` 或 `persona_enabled=false` 时提示词不加审美段、不学习、
  不清理反问（与没有这个功能时逐字符同构）。

### 4.16 考试复习规划与关联挖掘（v4.7.0）

- **规划生成**：`app/exam_plan.py` 只对聊天 / 资料扫描新增的考试条目（考试 / 测验 / 期末 /
  结业 / 补考…）工作；`auto_plan.free_slots` 用与自动排班同一套日内窗口 / 缓冲 / 切换留白
  找未来空闲段，规划避开课程、约定和已有任务，按可用日期均匀分布（近考试更密），
  单次默认 50 分钟、最多 6 次；时间偏好 18:00 后，短空档仍按可用起点。
- **范围**：从备注里读「范围 / 考点 / 章节 / 单元 / 单词 / 语法 / 阅读 / 听力 / 写作」；
  读得到就按「、，；」拆成每次重点，读不到就按「通读 → 做题 → 错题 → 模拟」通用阶段，
  并让调用方问一次；`app.state.exam_plan_pending` 只保留到下一轮聊天，用户不答自动清掉。
- **属性**：`schedule_items.owner="azure"` + `plan_group`；自动排班把这类条目标成 `locked`，
  不会在下一轮重排时挪走；`LifeStore.has_plan_group` 防止重复生成，取消后不会自动重建。
- **显示 / 取消**：月历 / 周表 / 清单都显示，窄条带「规划·」、清单带 `[规划]`；
  每条可完成，整组「取消」走 `POST /api/schedule/plan/cancel`，只动 Azure 规划条目。
- **关联挖掘**：`app/association.py` 是纯标准库 FP-Growth + 日常词抽取；日程按「同一天出现的
  类别」挖掘，结果存 `life.db.schedule_assoc`，`auto_plan.plan(assoc_bonus=…)` 只加很小的
  排序分；聊天按「每轮的可共现元素」挖掘，结果存 `memory.db.memory_assoc_*`，
  相关话题只注入「常一起提到」软提示。
- **防过拟合**：支持度 ≥3、置信度 ≥0.65、提升度 ≥1.05（日程 / 记忆同一口径），单次出现不成立；
  上限 12 条；提示词明确「只是常见搭配，不是事实，别替对方做决定」，当前聊天没提就不主动倒出来。

---

## 5. 代码量与结构审计（v4.7.0）

### 5.1 体量最大的文件

| 行数 | 文件 | 说明 |
| --- | --- | --- |
| ~6291 | `game/scripts/ui/Main.gd` | 围棋窗口 UI / 设置 / 服务状态 / 窥屏 / TTS 播放 |
| ~3496 | `backend/app/agent.py` | 公开动作、情绪、记忆、工具、看板、TTS 桥接、未答问题压力 |
| ~3136 | `backend/tests/test_agent.py` | Agent 全链路回归 |
| ~2681 | `game/scripts/app/PetView.gd` | 桌宠视图、聊天面板、月历 / 周表、紧凑日程清单 |
| ~2006 | `backend/app/agent_graph.py` | LangGraph 六节点编排与全部提示词装配（含延后语音 / `no_think`） |
| ~1756 | `backend/app/main.py` | FastAPI 生命周期 / REST / WS / 日程后台任务 / 知识查证接线 |
| ~1409 | `backend/app/life.py` | 生命时间线 / 慢变量 / 日程持久化（含原地细化） |
| ~1159 | `game/scripts/app/PetShell.gd` | 桌宠外壳、服务拉起、聊天 / 窥屏 / 情绪同步、窗口转场 |
| ~534 | `backend/app/knowledge.py` | 网页版知识查证 / 结构化解析 / 知识记忆注入（v4.6.0） |
| ~600 | `backend/app/aesthetics.py` | 审美基线 / 玩家偏好提取 / 自己好恶的长期学习（v4.6.1） |
| ~360 | `backend/app/exam_plan.py` | 考试复习规划：空闲段分布 / 范围切分 / Azure 属性（v4.7.0） |
| ~270 | `backend/app/cross_assistant.py` | 另一位助手近况：只读元数据 / 指纹去重 / 隐私边界（v4.9.0） |
| ~270 | `backend/app/association.py` | FP-Growth 频繁项集 / 日常词抽取 / 弱偏好加分（v4.7.0） |
| ~300 | `backend/app/personal_facts.py` | 玩家私人事实守卫（纯逻辑） |
| ~93 | `game/scripts/ui/ModeTransition.gd` | 桌宠 ⇄ 对弈纸张转场（v4.6.0） |
| ~70 | `backend/app/lanes.py` | 任务车道统计（纯标准库） |

### 5.2 已做的收敛

- v4.5.0 情绪方向只是**一条可选的系统消息尾注**（`persona.emotion_policy` 纯函数 +
  softmax），基线附近为空、提示词逐字符不变；未答问题压力留在 `agent._open_questions`
  内存里，不新增表、不新增 LLM 调用。
- v4.5.0 提速走「同一条链路少等一次」：点评语音延后到后台合成、落子宣告走 `no_think`
  快速档、前端只有揭示棋子与保序才等语音——三句分工、去重窗口、`message → speech`
  顺序一条没动。
- v4.5.5 只改重扫清理与过期兜底：`delete_schedule_source` 改「source 包含文件名」匹配，
  `drop_past_source_items` 按源公告标题 / 日期挡过期条；不新增表、不新增 LLM 调用。
- v4.6.0 知识查证走**后台任务**，不占 `busy`、不新增回合内 LLM 调用；网页失败 / 低置信 /
  未配置都只当没查到。知识记忆复用既有 `memories` 表（`kind="knowledge"` + `meta`），
  **不新增表**；同话题用 supersede 收敛。转场只是 `CanvasLayer` 覆盖层 + 纯时间函数，
  不改窗口生命周期、不碰服务与 `busy`。
- v4.6.1 审美是**纯规则 + 低频写库**：基线 / 偏好提取 / 回答检查都不调 LLM；只有偏好题
  缺少自己的判断时多一次短重答（超时 10 秒），失败就用确定性兜底。自己好恶只在
  判断真的变化时写 `persona`，同一句重复不会反复写库；玩家偏好单独记 `owner="user"`，
  不参与轴线更新。
- v4.7.0 规划复用自动排班的空闲段 / 缓冲 / 切换留白，不新增引擎或 LLM 调用；关联挖掘是
  纯标准库 FP-Growth，只在自动排班前按需刷新（默认 6 小时一次）与每 6 轮聊天重挖一次，
  原始事务上限 300 / 200，模式上限 12；写库全部在线程里，失败只打日志。
- v4.5.4 资料扫描只改「读图 → 提取 → 入库」之间的清洗：OCR 足够时不调 VLM、
  公告按去换行整段重建、日期对回源文件、分组时间折叠、过期条目过滤；
  不新增表、不新增常驻 LLM 调用，课程表仍按 OCR 坐标直接入库。
- v4.5.3 只改规则层：未答问题判定、主动开口记账、日程闸门，不新增表、不新增常驻 LLM 调用；
  只有「存在待定条目 + 短补充」时才多一次后台抽取。
- v4.5.2 周表恢复原分节网格（撤销真实时间轴与分栏），只重排表上方的清单：
  按天分组、单行省略、去掉优先级标签与已结束条目的按钮位；数据来源与 `/api/schedule`
  契约不变，测试改为按标题定位清单行。
- v4.4.2 测试清理只做「删对话 / 回基线」，日程、课程、棋谱与画像保持不动；菜单按钮
  二次确认，避免误触。
- v4.4.1 强思考只换请求超时，不换模型 / 预算 / 提示词；排程优先只取消后台情绪任务，
  不改变聊天本身的出话链路。
- v4.4.0 把「记忆代谢」集中到 `memory.py` 的 episode 收束边界与 `memory_semantics.py`
  的排序纯函数；没有新增表、没有新增 LLM 调用。
- v4.4.0 聊天面板只在 `PetView` / `GufengTheme` 内重构，窗口尺寸、拖动、面板互斥与
  `PetShell` 服务生命周期保持不动。
- v4.3.3 把「玩家私人事实」核对拆成独立纯逻辑模块 `personal_facts.py`，不读库、不调模型，
  `agent_graph` 只负责收集证据与重答；兜底句不依赖 LLM。
- v4.3.2 删除了情绪语言提示里与 `life_note` 重复的「精力不足」段（一处提示只由
  一个模块负责），并同步简化 `persona.emotion_language_note` 参数。
- 记忆关键词检索增加查询侧停用词与多词命中门槛，减少无效召回，减少注入长度。
- 重复记忆写入合并为一条 UPDATE 路径，减少两次写库与 meta 漂移。
- 日程提取把「日期算术」从 LLM 移到规则层，减少重试与错误纠正成本。

### 5.3 观察到但**未做**的大重构

- `Main.gd` 与 `PetShell.gd` 有约 10 个同名服务生命周期函数（VLM 拉起、窥屏 tick、
  TTS 状态、服务构建等）。可抽成共享 `ServiceTasks.gd`，但两者状态机与 UI 回调不同，
  属高风险 UI 重构；本版只审计、不合并，避免回归。
- `agent.py` 的公开动作与内部工具方法很长，但边界已被测试锁定；拆文件收益低、风险高。
- `server/` 是 CosyVoice 上游代码，保持原样，不参与本项目的代码量优化。

原则：**先保证行为与测试稳定，再做可验证的收敛**；不为行数牺牲可读性与回归安全。

---

## 6. 文件清单（第一方）

### 6.1 根目录

| 文件 | 作用 |
| --- | --- |
| `README.md` | 产品说明、快速开始、配置表、测试与发布 |
| `TECHNICAL.md` | 深度技术文档、模块契约、测试与设计边界 |
| `PROJECT_FULL.md` | 本文件：全量项目地图与逐文件说明 |
| `LICENSE` | Apache License 2.0 |
| `AGENTS.md` | 给编码 Agent 的项目约定与工作方式 |
| `dev_local.ps1` | 一键拉起 LLM / TTS / KataGo / 后端 / 前端 |
| `run_test_env.bat` | 后端 + KataGo + 前端全量测试入口 |
| `Azure.vrm` | Azure 人物模型（已入库） |
| `assistant_files/README.md` | 资料箱使用说明 |
| `assistant_files/inbox/.gitkeep` | 资料箱空目录占位；实际文件被 gitignore |
| `game/config.json` | 唯一配置模板（前端 + 后端共用） |
| `game/project.godot` | Godot 项目配置 |
| `game/export_presets.cfg` | Windows 导出预设 |
| `game/scenes/Launcher.tscn` | 启动场景（桌宠 / 围棋分流） |
| `game/scenes/Main.tscn` | 围棋主窗口场景 |

### 6.2 `backend/app/` 逐文件

| 文件 | 作用 |
| --- | --- |
| `__init__.py` | 包标记与版本元信息 |
| `actions.py` | 模型输出自然化：从 JSON / 日程结构转回人话 |
| `adaptive.py` | 1~5 档自适应难度、局内冷却与基线约束 |
| `agent.py` | `AzureAgent`：公开动作、情绪结算、记忆、工具、TTS 桥、看门狗、消息窗口 |
| `agent_graph.py` | LangGraph 六节点编排：prepare → decide → tools → decide → speak → finalize；点评语音延后合成、落子宣告 `no_think` 快速档 |
| `auto_plan.py` | 自动排班：优先级、James-Stein、EWMA、机会约束、缓冲、锁定窗、最小扰动 |
| `board.py` | 围棋棋盘、落子 / 提子 / 气 / 复制 / 文本棋盘 |
| `config.py` | 后端配置读取与夹取（LLM、embedding、记忆、日程、TTS、提示词） |
| `coords.py` | GTP 坐标 ↔ x/y、列字母、方位词 |
| `decay.py` | 事件衰减、坏手短语、档位与方位表达 |
| `emotion.py` | 三维情绪模型、27 区表情 / filler / pitch、事件增量 |
| `engine.py` | KataGo analysis HTTP 客户端（超时、错误、候选 / ownership） |
| `estimate.py` | 点目与形势估算 |
| `event_log.py` | 局内事件表（好手 / 坏手 / 偏航 / 定式），供情绪与提示词 |
| `events.py` | WebSocket 事件构造与录制总线 |
| `file_service.py` | 资料箱扫描、VLM 拉起、文件列表编排；OCR 正文足够时跳过 VLM |
| `full_review.py` | 全盘复盘：分段、逐段讲解、语音出口 |
| `game_store.py` | 棋谱库：归档、查询、导入导出、逐手 / 总结 / 注记 |
| `joseki.py` | 定式识别、分支、族命名与讲解素材 |
| `joseki_gate.py` | 定式提示门控：技能 / 情绪 / 冷却 / 概率 |
| `joseki_progress.py` | 定式族出现计数与复习优先级 |
| `knowledge.py` | 知识查证（v4.6.0）：网页版 DeepSeek 客户端、结构化解析、知识记忆写入 / 注入、冷却 |
| `aesthetics.py` | 审美（v4.6.1）：基础眼光、作品标签、玩家偏好提取、自己好恶学习、偏好题检查 / 重复反问清理 |
| `exam_plan.py` | 考试复习规划（v4.7.0）：空闲段分布、范围切分、Azure 规划组 / 取消 |
| `association.py` | 关联挖掘（v4.7.0）：FP-Growth 频繁项集、日常词抽取、类别弱偏好加分 |
| `lanes.py` | 任务车道统计：`foreground` / `persona` / `background` 计数与耗时，只观测 |
| `life.py` | 生命时间线：慢变量、情绪快照、事件、日程（含 `refine_id` 原地细化）、类别耗时、统计、测试清理基线 |
| `llm.py` | `LLMClient`：LangChain 链、按调用思考档 / `no_think`、超时、失败映射 |
| `llm_chain.py` | ChatOpenAI 装配、`extra_body` 合并、流式、content / think 剥离 |
| `main.py` | FastAPI：生命周期、REST、WebSocket、聊天排程（带最近对话与细化候选）、资料扫描清洗、提醒循环、记忆 API |
| `memory.py` | 长期记忆存储：聊天流水 / episode / 记忆 / 向量 / supersede / 回填 |
| `memory_semantics.py` | 记忆二维情绪矩阵、九格标签、情绪相似度、动态权重、变更线索 |
| `memory_service.py` | 记忆门面：`MemoryStore` + `EmbedProvider`（本地 GGUF / HTTP）+ 回填 |
| `persona.py` | 人格化纯逻辑：关系阶段、情绪余温、小目标、旧局回忆、情绪语言节奏、聊天预算、情绪方向压力（`emotion_policy` softmax + 问句预算 / 未答问题衰减） |
| `personal_facts.py` | 玩家私人事实守卫：只认玩家原话，核对吃饭 / 下班 / 睡眠 / 身体，出话后重答或兜底 |
| `profile.py` | 棋风画像计算与文本化（布局 / 战斗 / 官子 / 薄弱方位） |
| `profile_store.py` | 画像库与 persona 表持久化 |
| `prompt_chains.py` | 七阶段提示链（ChatPromptTemplate + RunnableBranch） |
| `prompts.py` | 全部提示词：人设、上下文、长期记忆、回忆、日程、画像、时间、定式 |
| `pv_lines.py` | 预测线 A / B / C 提取与胜率差 |
| `recall_chain.py` | 主动回忆链：开始 / 延续 / 终止条件、话题与情绪门 |
| `schedule.py` | 日程 / 课表抽取、确定性日期归一化、无日期占位（`when_text="待定"`）、`refine_id` 细化、公告日期对齐 / 分组折叠 / 过期过滤、去重、任务分类、记忆文本 / meta |
| `schedule_chat.py` | 聊天日程判断（带最近对话与 `refine_candidates`）、取消规则 + LLM fallback、JSON 解析 |
| `schedule_facts.py` | 日程事实：时间指代、窗口选条、格式化、出话冲突核对 |
| `schedule_learning.py` | 类别 EWMA 时长、变更点、偏好、反馈与复盘 |
| `sgf.py` | SGF 导入 / 导出 |
| `speech_text.py` | `[[tone:...]]` 语气标记提取 / 剥离 |
| `state.py` | 对局状态、棋谱、记忆窗口、逐手注记、快照回滚 |
| `time_ctx.py` | 绝对 / 相对 / 昼夜时间事实 |
| `tools.py` | 发言侧工具定义（查盘 / 复算 / 定式 / 资料） |
| `tts.py` | TTS 后端：本地 / 云端 / 系统降级、缓存、批量 |
| `tts_aliyun.py` | 阿里云 Voice Studio WebSocket 流式合成 |

**backend 根文件**：

| 文件 | 作用 |
| --- | --- |
| `requirements.txt` | 后端依赖；`llama-cpp-python` 为可选本地 embedding 依赖 |
| `run_server.bat` | Windows 后端启动脚本 |
| `data/` | 运行产物（SQLite / WAL / 备份，gitignore） |
| `logs/` | 后端运行日志（gitignore） |

### 6.3 `backend/tests/`

| 文件 | 覆盖 |
| --- | --- |
| `helpers.py` | 假引擎 / 假 LLM / 固定随机源 / Agent 工厂 |
| `golden/*.json` | 棋盘 / 坐标 / 情绪 / 定式 / 提示词 / 状态黄金样本 |
| `test_actions.py` | 输出自然化 |
| `test_adaptive.py` | 自适应难度 |
| `test_agent.py` | Agent 全链路：聊天 / 情绪 / 记忆 / 提醒 / 工具 / 去重 / 日程冲突 |
| `test_agent_graph.py` | LangGraph 阶段、工具轮、看门狗、流式、去重、延后语音顺序 |
| `test_auto_plan.py` | 排班算法与触发闸门 |
| `test_board.py` / `test_coords.py` | 棋盘与坐标 |
| `test_config.py` | 配置默认值 / 夹取 / embedding 字段 |
| `test_decay.py` / `test_emotion.py` | 衰减与三维情绪 |
| `test_engine.py` | KataGo 客户端 |
| `test_estimate.py` / `test_pv_lines.py` | 点目 / 预测线 |
| `test_event_log.py` / `test_events.py` | 事件表与 WS 事件 |
| `test_full_review.py` / `test_full_review_api.py` | 全盘复盘与 API |
| `test_game_store.py` / `test_games_api.py` / `test_sgf.py` | 棋谱库、API、SGF |
| `test_joseki*.py` | 定式识别 / 提取 / 门控 / 族计数 |
| `test_life.py` | 生命时间线与日程持久化、`refine_id` 原地细化、合并来源重扫清理、测试清理基线 |
| `test_lanes.py` | 任务车道统计 / 未知车道安全 / 重置 |
| `test_llm.py` / `test_llm_chain.py` | LLM 客户端、思考档、流式、降级 |
| `test_main.py` | FastAPI 端点 / 生命周期 / 运行期配置 / 记忆 API / 测试清理 |
| `test_memory.py` / `test_memory_semantics.py` | 记忆存储、向量指纹、回填、阈值、情绪矩阵、supersede、巩固分、somatic_charge |
| `test_mood_delta.py` | 情绪小调用解析与限频 |
| `test_persona.py` / `test_profile*.py` | 人格化、情绪方向压力 / 问句预算、未答问题衰减、短回答判定、画像、画像库 |
| `test_personal_facts.py` | 玩家私人事实守卫：截图晚饭场景、原话证据、反向线索、问句、兜底句 |
| `test_prompt_chains.py` / `test_prompts.py` / `test_prompts_long_term.py` | 提示链、黄金提示词、注入段 |
| `test_recall_chain.py` | 回忆链开始 / 延续 / 终止 |
| `test_schedule*.py` | 日程抽取（无日期占位 / 细化候选 / 细化 id 校验 / 短补充放行）、公告多行重建 / 日期对齐 / 分组折叠 / 过期过滤 / 源文件过期兜底、消息合并去重、归一化、聊天排程、取消、API（含原地细化）、学习 |
| `test_speech_text.py` | 语气标记 |
| `test_state.py` | 对局状态 |
| `test_time_ctx.py` | 时间事实 |
| `test_timetable.py` | 课表几何还原、课程名清洗（括号 / 省略号 / 教师姓氏残片） |
| `test_knowledge.py` | 知识查证：触发规则 / 结构化解析 / SSE / 记忆写入与同话题失效 / 冷却 / API（v4.6.0） |
| `test_aesthetics.py` | 审美：基线 / 玩家偏好 / 自己好恶学习与落盘 / 偏好题重答 / 重复反问清理（v4.6.1） |
| `test_exam_plan.py` | 考试复习规划：空闲段 / 范围 / Azure 属性 / 整组取消 / API（v4.7.0） |
| `test_association.py` | FP-Growth / 记忆关联 / 日程类别共现 / 防过拟合门槛（v4.7.0） |
| `test_tools.py` | 发言侧工具 |
| `test_tts*.py` | TTS 文本 / 缓存 / 阿里云 / 链路 |
| `test_agent_graph.py` / `test_agent.py` 中的 v4.4.x / v4.5.0 用例 | 回忆链、日程事实、动态情绪权重、embedding、私人事实重答、聊天 UI 适配、情绪方向、隐式日程、延后语音顺序、`no_think` 三阶段、主动提问记账 |

### 6.4 `game/scripts/`

| 文件 | 作用 |
| --- | --- |
| `app/Launcher.gd` | 启动分流：助手选择页 / 桌宠 / 围棋 / 命令行覆盖；选完通知后端切换助手 |
| `app/AssistantSelect.gd` | 启动选择页：Azure / Bordeaux 双白底档案卡、A/B 快捷键、右侧人物上半身背景；<560px 切紧凑卡（未 import 的 PNG 可直读，v5.0.2） |
| `app/PetShell.gd` | 桌宠外壳：服务拉起、窗口拖动、聊天 / 窥屏 / 情绪 / TTS 状态 |
| `app/PetView.gd` | 桌宠视图：圆形头像、聊天气泡 / 时间 / 分段思考、资料 / 月历 / 周表（分节网格）、表上方按天分组的紧凑清单 |
| `core/AzureConfig.gd` | 前端配置读写（保留未知后端键，`_raw` 原样写回；按助手应用 VRM / 主题 / 音色；`effective_backend_url()` 本机 8000→Bordeaux 8001） |
| `core/AssistantProfiles.gd` | 双助手注册表：名字 / 色块 / VRM / 主题 / 音色 / 问候语（v4.8.0） |
| `core/Coords.gd` | 前端坐标换算 |
| `core/GameReplay.gd` | 棋谱重放 |
| `net/ChatQueue.gd` | busy 时聊天排队 |
| `net/NetClient.gd` | REST / WS 客户端、设置推送、聊天 / 记忆 / 日程接口、测试清理请求 |
| `services/SfxPlayer.gd` | 落子 / 提子 / 终局音效 |
| `services/SpeechPairing.gd` | `turn_id + seq` 语音与气泡配对；只有揭示棋子与保序才等语音 |
| `services/TTSClient.gd` | 前端 TTS 播放（系统 / 后端音频） |
| `ui/Ambience.gd` | 背景氛围 |
| `ui/AzureAvatar.gd` | VRM 头像、表情 morph、burst、视线（旋转时看玩家眼睛高度）、自发光 emission（`avatar_glow`） |
| `ui/Board3D.gd` | 3D 棋盘、落子、悬停、坐标；右键旋转时 `gaze_target()` 指向玩家相机 |
| `ui/GameLibrary.gd` | 棋谱库面板 |
| `ui/GameReport.gd` | 局末报告 / 复盘报告 |
| `ui/GufengTheme.gd` | 六套明亮纸感主题 / 语义 token（含 `HEADER_BG·FG·MUTED`）/ WCAG 对比度 / Poppins·Lora display 字体（v5.0.0） |
| `ui/AssistantSelect.gd` / `core/AssistantProfiles.gd` | 启动助手选择页（浅色横向档案卡 / 可滚动 / 自适应窗口 / 通用设置入口）与三位助手注册表（v5.0.9） |
| `scripts/app/GeneralSettings.gd` | 启动选择页的通用设置浮层：主题 / 自发光 / 思考模式 / 语音 / LLM / 窥屏，只写 config.json（v5.0.9） |
| `shaders/selection_art_fade.gdshader` | 选择页人物上半身背景的水平淡入 / 淡出 |
| `tests/test_theme.gd` | 六套主题的 token 完整性与 WCAG 对比度门卫（v5.0.0） |
| `ui/JosekiCard.gd` | 定式教学卡片 |
| `ui/Main.gd` | 围棋主窗口：对局、聊天、设置、资料、日程、服务状态 |
| `ui/MiniBoard.gd` | 小棋盘预览 / 复盘缩略 |
| `ui/ModeTransition.gd` | 桌宠 ⇄ 对弈纸张转场（覆盖 / 揭开曲线，纯时间函数） |
| `ui/PetMode.gd` | 桌宠模式切换与独立窗口 |
| `ui/TitleScreen.gd` | 标题页 |
| `addons/azure_dev/plugin.gd` | 开发期 Godot 编辑器插件（一键自检 / 开发辅助） |

**资源与场景**：`game/assets/azure_pet.png`（Azure 桌宠贴图）、`game/assets/bordeaux_pet.png`
（Bordeaux 2D 头像，桌宠 / 聊天标题共用）、`game/assets/azure_roster.png` / `bordeaux_roster.png`
（选择页人物上半身背景）、`AzureGo2.0.png`（标题图）、
`sfx/*.wav`（落子 / 提子 / 终局音效）、`voice/filler_*.wav`（情绪预制语气音）；
`game/scenes/Launcher.tscn` / `Main.tscn` 为启动与围棋主场景；`.import` / `.uid` 为 Godot
自动生成的资源索引，随源文件一起保留。

### 6.5 `game/tests/`

23 个门卫脚本，覆盖：配置、聊天队列、网络聊天、桌宠模式 / 外壳、
头像路径 / 自发光、棋盘估算、定式卡片 / 等级、新局、复盘、报告、点目短语、
音效、语音配对、思考台词、标题页、TTS、视图 helper、五套主题对比度、
启动选择页、桌宠 ⇄ 对弈转场。

具体清单：`test_avatar_path.gd`、`test_chat_queue.gd`、`test_config.gd`、
`test_estimate.gd`、`test_joseki_card.gd`、`test_joseki_level.gd`、`test_net_chat.gd`、
`test_new_game.gd`、`test_pet_mode.gd`、`test_pet_shell.gd`、`test_replay.gd`、
`test_report.gd`、`test_review_mode.gd`、`test_score_phrase.gd`、`test_sfx.gd`、
`test_speech_pairing.gd`、`test_thinking_lines.gd`、`test_title_screen.gd`、
`test_tts.gd`、`test_view_helpers.gd`、`test_theme.gd`、`test_assistant_select.gd`、
`test_mode_transition.gd`。
`test_pet_shell.gd` 也覆盖圆形遮罩、四档思考、气泡去重、月历 / 周表（分节网格、
同格约定合并 / 底部窄条）与表上方清单（按天分组、单行省略、已结束行无按钮）。

### 6.6 `katago_service/`

| 文件 | 作用 |
| --- | --- |
| `server.py` | 常驻 KataGo 分析 HTTP 服务（端口 8100） |
| `proc.py` | KataGo 子进程生命周期、健康检查、日志 |
| `run_server.bat` | Windows 启动脚本 |
| `requirements.txt` | 服务依赖 |
| `tests/` | 进程与服务测试 |

### 6.7 `peek/`

| 文件 | 作用 |
| --- | --- |
| `azure_files.py` | 资料箱图片 / PDF：OCR、VLM（OCR 正文足够时跳过）、课表几何还原、课程名清洗与同格合并 |
| `azure_peek.py` | 窥屏：截图、隐私过滤、OCR / VLM 描述 |
| `start_vlm_server.py` | 本地 llama-server VLM 拉起（Qwen2.5-VL） |

### 6.8 `tools/`

| 文件 | 作用 |
| --- | --- |
| `start_llm_server.py` | 本地 LLM llama-server 拉起 / 锁 / 自愈重试 |
| `joseki_extract.py` | 定式库提取工具 |
| `run_hidden_dev_local.vbs` | 无窗口启动开发服务 |

### 6.9 `docs/`

`docs/plans/` 与 `docs/superpowers/` 保存历史设计与实施计划（远程化、KataGo 云服务、
LangChain / LangGraph、长期记忆、TTS、聊天队列、定式 / 画像 / 事件 / UX）。
`frontend-redesign-options.html` 是 v4.4.0 的 A/B/C/D 四案可视预览（A · 雾窗已落地）。
这些是**历史设计记录**，不是当前行为契约；当前契约以 README / TECHNICAL / 测试为准。

### 6.10 `server/`（CosyVoice，第三方）

这是 CosyVoice 上游代码与本地语音服务，**不作为第一方模块维护**：

| 子路径 | 作用 |
| --- | --- |
| `azure_tts_server.py` | Azure 本地 TTS HTTP 服务（`/v1/audio/speech`、健康检查、三级降级） |
| `cosyvoice/` | CosyVoice 模型 / 前端 / flow / hifigan / LLM / tokenizer |
| `runtime/` | FastAPI / gRPC / Triton / TensorRT-LLM 运行示例 |
| `third_party/` | Matcha-TTS、OpenVoice 等上游依赖 |
| `examples/` | 训练 / GRPO / 数据集示例 |
| `asset/`、`voices.json`、`sherpa_voices.json` | 音色与提示音频 |
| `start_tts_server*.bat`、`run_hidden.vbs` | Windows 启动 |
| `README.md`、`FAQ.md`、`LICENSE` | 上游说明与许可 |

---

## 7. 配置地图（关键字段）

| 组 | 字段 |
| --- | --- |
| 后端 / 服务 | `backend_url`（本机 8000 时 Bordeaux 自动用 8001）、`assistants.<id>.backend_url`、`auto_start_services`、`katago_url`、`katago_token`、`katago_timeout_ms` |
| LLM | `llm_base_url`、`llm_model`、`llm_api_key`、`llm_think_mode`、`llm_timeout_sec`、`pet_chat_think_level` |
| Embedding | `embed_mode`、`embed_local_model`、`embed_local_gpu_layers`、`embed_local_threads`、`embed_local_ctx`、`embed_batch_size`、`embed_cache_size`、`embed_backfill`、`embed_query_prefix`、`embed_base_url/model/api_key`、`memory_min_score` |
| 记忆 / 画像 | `memory_enabled`、`memory_top_k`、`memory_max_inject_chars`、`profile_enabled`、`time_aware_enabled` |
| 日程 | `auto_plan_enabled`、`auto_plan_days`、`schedule_chat_enabled`、`schedule_reminder_enabled`、`schedule_*` 算法参数 |
| 语音 | `tts_enabled`、`tts_mode`、`tts_local_*`、`tts_aliyun_*`、`pet_chat_tts_prebuilt` |
| 视觉 | `vlm_enabled`、`vlm_auto_start`、`vlm_base_url`、`vlm_port` |
| 人格化 | `persona_enabled`、`persona_relationship_enabled`、`persona_address_name`、`emotion_style` |
| 界面 | `pet_enabled`、`pet_height`、`ui_theme`、`reply_style`、`avatar_glow`、`cross_assistant_enabled` |

完整读取与夹取规则见 `backend/app/config.py` 与 `game/scripts/core/AzureConfig.gd`。

---

## 8. 测试与运行

```powershell
# 后端全量（当前 1316 tests OK）
cd backend
python -m unittest discover -s tests -q

# 前端全量（23 个脚本）
Get-ChildItem game\tests\test_*.gd | ForEach-Object {
  & 'D:\Godot\Godot_v4.6.3-stable_win64_console.exe' --headless --path game `
    --script ("res://tests/{0}.gd" -f $_.BaseName)
}

# 一键：后端 + KataGo + 前端
run_test_env.bat tests
```

前端门卫重点：

- `test_pet_shell.gd`：圆形遮罩、四档思考、气泡去重、迟到回复、预制音、月历 / 周表
  （同格约定合并、课程与约定同格时不遮挡）、表上方清单（按天分组 / 单行省略 / 已结束行无按钮）。
- `test_config.gd`：配置默认值 / 夹取 / 保存 / 设置推送 / 双后端端口映射。
- `test_net_chat.gd` / `test_chat_queue.gd`：WS 聊天、busy 排队。
- `test_speech_pairing.gd`：`turn_id + seq` 语音配对；只有 `reveal` 与保序才等语音。
- `test_pet_mode.gd` / `test_avatar_path.gd`：桌宠切换、头像路径与自发光能量曲线。
- `test_theme.gd`：五套主题语义 token 与 WCAG 对比度。
- `test_assistant_select.gd`：启动选择页白卡 / 双助手头像与人物背景 / 对比度 / 可滚动 / 选择信号。

---

## 9. 维护约定 / 扩展点

1. **空则逐字符不变**：所有提示词注入段（记忆 / 事件 / 时间 / 画像 / 日程 / 回忆）
   为空时不得改变原有输出；黄金测试守着这条。
2. **LLM 只做语义，规则做算术**：日期、时长、权限、阈值、状态机由 Python 决定；
   LLM 输出不直接写库。
3. **失败开放，不失败关闭**：记忆 / 画像 / 日程 / embedding / TTS 任一故障都只降级，
   不得打挂聊天或对局；`busy` 必须有兜底归位。
4. **单槽位生成**：后台情绪 / 日程判断不得长时间占用 `_gen_lock`；超时 / 取消必须释放。
5. **隐私**：窥屏只给短描述，不念窗口标题 / 聊天内容；资料箱本地处理，不上传；
   `backend/data/`、`assistant_files/inbox/*`、`build/`、模型权重不推送。
6. **新增记忆字段**：先改 `memory.py` 的 `_SCHEMA` / `_COLUMNS`（旧库自动迁移），
   再改 `memory_service` / `memory_semantics`，最后补测试与文档。
7. **新增日程逻辑**：纯规则放 `schedule.py` / `schedule_facts.py`；LLM 判断放
   `schedule_chat.py`；写库 / 排班 / 记忆联动放 `main.py`，不要把三件事混在一个函数里。
8. **新增人格化提示**：只写「语气 / 节奏 / 分寸」，不写数值、不写状态名；
   基线附近返回空串，避免每句话都在演状态。

---

## 10. 数据、隐私与推送

- 不推送：`backend/data/`（SQLite / WAL / 备份）、`backend/logs/`、`assistant_files/inbox/*`、
  `build/`、`dist/`、模型权重（`*.gguf` 等）、`peek/*.log`、锁文件、`.env`。
- `game/config.json` 只含服务地址与参数模板，不含个人密钥 / 本地资料；
  实际个人配置放同目录 `config.json` 或环境变量 `AZURE_CONFIG`。
- 提交前用 `git status` 与 `git ls-files` 复核，确认没有个人图片 / 数据库 / 日志进入索引。

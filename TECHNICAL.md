# Azure · 桌宠围棋助手 — 详细技术文档

> 适用分支：`personal`（自用版）；本地工作目录 `AzureGo-Creative`。
> 本文描述当前代码的真实实现，配置默认值以 `game/config.json` 与 `backend/app/config.py` 为准。
> **v4.0.0 起：桌宠是主程序，围棋是它打开的独立窗口。** 本文主体仍侧重围棋后端 / 客户端细节；
> 桌宠外壳、共享生命时间线、双速情绪与主动回忆见 `README.md`、`game/scripts/app/` 与 `backend/app/life.py`。
> **v4.1.0：资料箱 OCR 周课表、自动排班（优先级 + 正部 James-Stein 收缩 + best-fit 空闲区间）、
> 到点事务提醒（LLM 文本 / 离线模板气泡）、归档与清理、课表格子悬停展开。**
> **v4.1.1：类别 EWMA 时长学习、变更点检测、事件驱动滚动重排（1~3 天 + 15 分钟冷却 + 12 小时锁定窗）、
> 每日集中缓冲、机会约束 `mean + z·σ`、完成 / 推迟反馈与按类别复盘。**
> **v4.1.2：日程自动分级（固定课程 / 已约定 / 锁定 / 截止 / 可调 / 待排）、任务整点半点对齐、
> 课程与约定前后通勤留白、旧自动安排优先保位。**
> **v4.1.3：资料 / 日程面板紧凑化（544×520）与响应式操作区；窄窗口折叠按钮、聊天面板随视口收窄，
> 关闭 / 收起按钮始终可达。**
> **v4.1.4：资料扫描稳健化——课程表整表不再喂 LLM；聊天活动公告由 LLM + 规则补抽双保险；
> 只有星期没有节次的条目按普通约定处理。**
> **v4.1.5：周表窄窗口优先完整显示 7 天；有明确时刻的约定按开始时间画进对应节次；
> 日程 / 约定列表移到周表上方，避免被长表埋住。**
> **v4.1.6：日程悬停只保留一张自绘卡（移除默认黑底 tooltip）；自动安排带可解释理由；
> 连续推迟 ≥ 2 次优先大段空闲。**
> **v4.1.7：重扫去重（课程按日期 + 节次 + 标题，启动清理历史重复）；群公告事件不再误判成课程；
> 进行中的约定保持「已约定」；已结束的星期型事件标为「已结束」；同一格多个约定合并显示。**
> **v4.2.0：聊天 → 日程（规则闸门 + LLM 判断 + 后台落库 / 排班 / 记忆 + `ai_schedule` 补充）；
> 资料面板默认月历（7×6、年月翻页、今天高亮），点日期进入该周，周视图可前后翻周 / 回本月 / 回月历。**
> **v4.2.1：周表只显示所属周的课程（不再每周套同一张基底课表）；已结束的约定仍留在本周周表。**
> **v4.2.2：聊天历史/记忆只存可读台词（`[[tone:...]]` 不落库、不显示）；窄窗口周表宽度预留滚动条；
> 切月 / 切周后回到顶部，周标题与表头不会被滚动位置藏住。**
> **v4.2.3：完成的任务保留在日历/周表（`/api/schedule` 对展示面 include_done=True，标「已完成」）；
> 聊天默认思考档位改为中等（`llm_think_mode=1`），思考扩展字段随档位启用。**
> **v4.2.4：聊天排程不再单独播报（`ai_schedule` 只作面板刷新信号）；日程 JSON 误输出只回
> 「嗯，记下了。」；聊天流水 / 聊天类长期记忆已清空后重启（日程事实保留）。**
> **v4.2.5：聊天提示词加入「自然接话 / 可换话题」段；结构化 JSON 回复用 `think_mode=0`
> 快速重答一次；前端 `_chat_awaiting` 让 60 秒超时后的迟到回复仍进面板；桌宠聊天默认跳过
> CosyVoice 整句合成（`pet_chat_tts_prebuilt=true`，聊天面板可切回），服务照常启动。**
> **v4.2.6：聊天历史改为合并（空响应绝不清空当前面板）；默认思考档位降到快速
> （`llm_think_mode=0`）；与课程同格的约定在周表课程块底部画窄条，满课日的约定在月历
> 日格优先显示。**
> **v4.2.7：桌宠改为圆形头像（方形容器 + 圆形遮罩 shader）；聊天按话题分流上下文——
> 非棋话题不再注入当前盘面 / KataGo 形势，聊棋才给完整棋面；聊天 / 待机固定快速档、
> 棋评保持中等档；日程支持规则 + LLM 的**语言取消**（“不吃了 / 退掉了”会撤掉对应条目）；
> 围棋端不再显示 `ai_schedule` 模板确认。**
> **v4.2.8：聊天快速档按调用回退到基础 `extra_body`（`enable_thinking:false`），不再被
> 全局棋评档的思考字段拖慢；情绪精修改后台并可被下一句聊天取消（6 秒上限）；日程判断
> 10 秒、LLM 请求 45 秒、聊天 20 秒硬超时，卡住时释放单槽位并走兜底。**
> **v4.2.9：聊天上下文注入未来 48 小时真实日程（`_upcoming_schedule_text` →
> `prompts.life_context_block` 的【近期真实日程】段），回答不再与课表冲突；相邻同角色同文本
> 回复不再重复成两个气泡；桌宠聊天面板新增无 / 低 / 中 / 强四档思考（`pet_chat_think_level`），
> 按档位决定 `think_mode` / `no_think` 与出话超时。**
> **v4.3.0：记忆写入二维情绪矩阵（`emo_v` / `emo_a` / `emo_tag`）并按当前情绪偏置召回；
> 情绪翻译成语言节奏与聊天预算；主动回忆改为有开始 / 延续 / 终止条件的回忆链；
> 日程事实按时间指代收窄并出话后核对；旧事实用 supersede 失效（取消 / 改时间联动记忆）。**
> **v4.3.1：日程提取只让 LLM 给原话日期短语，绝对日期 / 时段由 Python 规则落地；
> 情绪召回权重随偏离基线动态放大（0.25→0.40）；本地 qwen3-Embedding GGUF 启用
> （llama.cpp CPU、文本缓存、向量模型指纹、后台回填、余弦门槛）。**
> **v4.3.2：全量审计——记忆关键词停用词与多词命中、回忆链旧消息误判、`没有课` 不误判
> 非课程条目、embedding 本地失败降级 HTTP、重复写入更新 meta；新增 PROJECT_FULL.md 全量文件地图。**
> **v4.3.3：玩家私人事实守卫——出话后核对「玩家吃过晚饭 / 下班 / 睡好 / 生病」等私人经历，
> 只认玩家原话证据；无依据先重答一次，仍编造就用确定性兜底，假事实不写历史与记忆。**
> **v4.4.0：桌宠聊天按 A · 雾窗方案精修（头像标题条 / 本地时间 / 轻气泡 / 底部 dock /
> 极窄适配）；记忆新增 episode 巩固-结晶与 somatic_charge 体感标记，后台任务加
> foreground / persona / background 车道统计，不改变执行顺序。**
> **v4.4.1：强思考使用单独的长超时链（90 秒起，出话等待 95 秒）；聊天排程先取消后台
> 情绪小调用，后台日程判断上限放宽到 20 秒，避免本地单槽模型忙时“思路断了 / 漏记日程”。**
> **v4.4.2：右键菜单加入测试数据清理（二次确认），清空聊天 / 记忆 / episode / 对话类生命事件
> 并让情绪与慢变量回基线；去掉菜单黑色压暗层，tooltip 改为雾纸卡片。**
> **v4.5.0：三维情绪用 softmax 相对压力驱动回复方向（追问 / 分享 / 收住 / 推进 / 安静，
> 基线时注段为空、提示词逐字符不变），未答问题逐轮衰减、最多按人设追一两次；
> 围棋链路提速（点评语音延后合成 + 落子宣告 `no_think`，前端只对揭示棋子与保序等语音）；
> 聊天里没说时间的安排先留「待定」占位，补充信息按 `refine_id` 原地细化；
> 周表临时改为连续真实时间轴（v4.5.2 已恢复原分节网格）。**
> **v4.5.1：细化防误伤——`refine_id` 只认本轮候选（编造的 id 当新建），课程行不被聊天细化
> 改写；新增「先记待定占位 → 补充心理课」的端到端用例。**
> **v4.5.2：周表恢复 7×12 节次网格（撤销连续时间轴与重叠分栏）；表上方清单按天分组、
> 单行紧凑（时间只留时:分、标题省略、已结束条目不再占完成 / 推迟按钮）。**
> **v4.5.3：短回答判定（问「什么 / 哪」时「手作」「心理课」也算答过）、主动开口 / 窥屏
> 问过的问题也记入未答问题、有候选时短补充（「心理课」）也放行到日程细化。**
> **v4.5.4：资料扫描数据清洗——OCR 正文足够时跳过 VLM；公告按去换行整段重建标题 / 日期 /
> 地点；LLM 日期按标题片段对回源文件；分组到场时间合并；过期公告过滤；课程名清掉截图省略号 /
> 半角括号 / 教师姓氏残片并合并同格重复课程。**
> **v4.5.5：重扫清理按「source 包含文件名」匹配旧合并来源；新增 `drop_past_source_items`
> 按源公告标题 / 日期挡掉 LLM 误算成下周的过期活动，且不会误伤同群里的未来考试。**
> **v4.6.0：新增网页版 DeepSeek 知识查证 + 结构化 `kind="knowledge"` 记忆；后台任务不占
> busy，网页失败 / 低置信 / 未配置都只当没查到；桌宠 ⇄ 对弈新增 `ModeTransition` 纸张转场。**
> **v4.6.1：Azure 有基础审美（意境 / 笔触 / 骨气 / 温柔 / 安静，轻热闹与跟风），自己明确的
> 好恶按小学习率沉淀到 persona 表；偏好题先给标准再举例，只报热门名 / 没判断会重答一次；
> 玩家已说过偏好时删掉句尾「你呢」这类空洞反问。**
> **v4.7.0：考试复习规划（owner=azure + plan_group，避开已有日程、范围未知只问一次、整组可取消）
> 与 FP-Growth 关联挖掘（日程类别弱偏好 + 记忆常见搭配软提示，支持度 / 置信度 / 提升度门槛）。**
> **v4.8.0：双助手——启动选择页；Azure / Bordeaux 各自 VRM、酒红暗金主题、默认音色与独立人设；
> 后端按 `COMPASSISTANT_ASSISTANT` 一次服务一位，情绪 / 记忆 / 日程 / 棋谱 / 定式进度按助手分库。**
> **v4.9.0：UI 重设计（品牌暖纸 / 编辑部排版 / Poppins·Lora display 字体）+ VRoid 漫画滤镜
> （`game/shaders/manga_filter.gdshader`，CanvasLayer 0 只覆盖 3D）+ 另一位助手近况
> （`app/cross_assistant.py`：只读元数据、活动指纹去重、情绪阈值与冷却，绝不读对方聊天 / 记忆 / 日程）。**
> **v5.0.0：五套主题全量提亮（暖杏 / 宣纸 / 瓷白 / 夜航 / 香槟），默认瓷白主面板改为纯白；
> 标题条 / 聊天层改用随主题明暗的语义 token；启动选择页改为 800×620 横向档案卡 + 自适应窗口 +
> 滚动兜底，Bordeaux 接入 2D 头像；漫画滤镜改为明亮版（保留原色、纸白更亮、弱化墨线 / 网点）。
> 新增 `test_theme.gd` 的 WCAG 对比度门卫，并修复深色主题浅底浅字、侧栏收起阴影竖带与设置
> 面板小窗裁切。**
> **v5.0.1：漫画滤镜改为清晰线稿版（白底 / 1px 细墨线 / 保留原色，去网点与 mipmap 模糊）；
> 启动选择页用人物上半身图做右侧渐显背景；双助手切换增加 `/api/health` 身份核对，
> 修掉「A 显示 B 的聊天记录」竞态与 `[[mood:...]]` 标记泄漏。**
> **v5.0.2：选择页人物背景资源改为 `load()` 失败时直读 PNG（未 import 也能显示）；
> 卡片宽度 <560px 自动切紧凑布局（编号 / 人物背景 / 右侧药丸隐藏，启动提示移到正文下方），
> 360px 编辑器嵌入窗口不再裁切；右键旋转视角时化身注视玩家相机眼睛高度并在旋转后锁定 1 秒；
> 新增人物自发光 `avatar_glow`（0..1，设置面板 / 右侧抽屉滑块，只叠 VRM emission）；
> 另一位助手即使没有近况记录也会报出姓名与存在，启动 + 每次聊天后触发元数据观察。
> 服务启动默认不等 CosyVoice（原来最多 300 秒）；后端改为**双实例热切换**（Azure 8000 /
> Bordeaux 8001 同时常驻，前端 `effective_backend_url()` 按助手选端口），切换不再杀进程重启；
> 选择页 / 桌宠不再显示「正在切换到 X…」小字。
> **对局反馈**：`_speak_own_turn` 先提交落子并推 `state`，再发 `ai_move` / `speech`，棋子不再等 TTS；
> 前端 `ai_move` 立即显示并刷新「第 N 手 · 刚落谁 · 轮到谁 / 她正在思考」；布局前 10 手隐藏胜率 /
> 目差，前 8 手提示词只谈方向、不评价好坏。
> **语音默认静音**：`tts_enabled=false`；右侧 ⚙ 与桌宠「预制音」热切换，客户端把 `tts_enabled` /
> `tts_mode` 推到 `/api/config`，关闭时后端零合成、不发 `speech`。（v5.0.9 起朗读开关移到选择页
> 「通用设置」，`Main` 不再二次询问。）
> **共享日程 + 网页**：`main._schedule_shared_items` 合并 `data/life.db` 与 `data/bordeaux/life.db`，
> 按日期 / 时段 / 标题去重并加 `assistant_name` / `editor`；`schedule_export.py` 在资料处理 / 排班 /
> 状态 / 反馈后写 `schedule.json` + `messages.json` 到 `schedule_site_dir`（默认
> `<repo>\site`，网页已并入仓库），网页按 `[Azure]` / `[Bordeaux]` 标签显示并带留言板。
> B 在共享表里对 A 的条目点完成 / 推迟、或取消 A 的复习组时，按 id / group **回退到真正
> 持有它的生产库**；`_sync_public_site` 只允许 `backend/data` 下的两张生产库导出，测试注入的
> 临时 LifeStore 一律跳过，避免跑测试把单条测试日程写进用户网页。
> **B 的差异化**：`EmotionModel` 用更高的事件幅度、`aesthetics.BASELINE_BORDEAUX` 更明快 / 热闹 /
> 新奇；人设改为「外表端庄、反差萌、直白可爱、小太阳、有一点呆萌但棋上不糊涂」，主动搭话 / 窥屏 /
> 总结 / 复盘语气按助手分流。**KataGo 视角**：部署 cfg 固定
> `reportAnalysisWinratesAs = SIDETOMOVE`，与 `to_black_perspective` 的换边规则一致；服务预热补全
> `boardXSize / boardYSize / rules / komi / includeOwnership`，不再卡在 `warming`。
> **v5.0.3：本地模型可用性**：`/api/health` 增 `llm_ok`（0.4s TCP 探活、缓存 15s），
> 桌宠聊天面板据此提示「本地模型未就绪，正在自动重试」。（当时的 `tools/llm_watchdog.py`
> 已删除：会留孤儿进程，LLM 改由 `dev_local.ps1` / 下次启动拉起。）
> **工具调用原文不进气泡**：情绪小调用改走纯文本（不再强制 `tool_choice`），
> `llm_chain.content_text_of` / `speech_text` / `PetView._clean_chat_text` 三层整段剥掉
> `<tool_call>…</tool_call>`。**启动询问改纸感对话框**：`ChoiceDialog.gd` 取代原生
> `ConfirmationDialog`（语音朗读 / 等待 CosyVoice），窄窗口不裁字。
> **v5.0.5：聊天只会回兜底台词**：兜底句被当成正常发言写进历史 / 记忆后，模型会照抄，
> 形成「越聊越只会说兜底句」的自增强循环（Bordeaux 尤其明显）。现在兜底句一律判失败、
> 不入历史 / 记忆；`load_recent_chat_history` 与 `_long_term` 注入前都会清掉旧库里的残留；
> 复读时摘掉锚点重答一次。**双后端抢单槽位**：保持 `-c 8192 -np 1`（实测 `-np 2` 在 ROCm + MoE
> 上单条延迟 45 秒以上），改成聊天拿不到台词时 0.5 秒后重试一次。**后端日志**改用 `python -u`。
> 最后更新：2026-11-08。
>
> **v5.0.9：第三位助手 Snowink（雪墨）**——`AssistantProfiles` 注册表扩到三位（`azure` / `bordeaux` /
> `snowink`），独立 `Snowink.vrm`、素白 / 雨青主题、`backend/data/snowink/` 五库与 8002 端口；
> 人设「桌面伴侣为主、围棋为辅」，提示词小标题与另两位严格对称，`prompts.guard_identity_reply`
> 在出话后纠正身份串味；网页留言按助手口吻 + 当前情绪 + 上一条留言间隔生成（`prompts.web_note`，零 LLM）。
> **漫画滤镜整体移除**：`game/shaders/manga_filter.gdshader`、`manga_filter_enabled` 配置键、
> 设置抽屉开关与 `--manga` / `--no-manga` CLI 全部删除，旧配置键在 `AzureConfig.save()` 中 `erase`；
> **头像与嘴型**：三张 `*_pet.png` 统一 512×512 且角色内容左下对齐（Snowink 用 `Snowink2.0` 去绿底版）；
> `AzureAvatar._update_baseline` 改为闭嘴基线（`Fcl_MTH_Neutral + Fcl_MTH_Up`），后端情绪层的
> `Fcl_ALL_Fun/Joy/Surprised` 经 `MOOD_PART_MAP` 拆成眼 / 眉 / 嘴小幅度分量，张嘴类一次性表情按
> `AssistantProfiles.mouth_open_scale` 缩放（Snowink = 0.4，摸头笑不再张大嘴）；
> **通用设置前移**：界面主题 / 自发光 / 思考模式 / 语音朗读 / LLM / 窥屏集中到启动选择页的
> 「通用设置」浮层（`GeneralSettings.gd`，只写 config.json、不拉服务），`Main` 不再开局自动弹
> 「出发前的准备」、也不再二次询问朗读；`--setup` 仅作截图调试入口。
>
> **v5.1.7：情景记忆检索按「召回 → 游走 → 打分 → 注入」四步重做**——向量 / 关键词先取前 20，
> 再沿情景-实体图最多走 4 步、最多补 30 个事件节点；只保留 active 事件节点并按
> `0.65×相关 + 0.20×新鲜 + 0.15×重要` 打分；得分最高的 5 条带相对时间（「21天前」）以系统
> 提示词口吻悄悄注入，旧扁平记忆降为 ≤2 条 / 160 字的「长期印象」补充。相关项里含 10% 情绪
> 一致；新鲜度前 7 天不衰减、之后 `e^(-(天-7)/30)`，留存低于 0.20 只休眠、不物理删除。
> 同时补：旧情景实体边回填、助手名等「枢纽实体」不参与游走、情绪 DBSCAN 轻聚类、四层语言欲望。
> 参考 MaiBot / Generative Agents / Mem0 / A-MEM / Graphiti-Zep / MemoryBank 的公开方法，
> 落地差异见 §6.11。
>
> **v5.2.0：第二个娱乐功能「深海科考」**——桌宠侧栏进入，邀请 1~3 位助手组成 2~4 人局；
> 规则引擎移植 HeartOfMariana（`rules` / `map_model` / `game_state` / `ai` 四个 RefCounted
> 脚本，无 UI 依赖）；助手回合先等 1.4~3.8 秒，再由各自后端从规则脚本算出的候选行动里选一个，
> LLM 超时 / 失败回退推荐解；局内群聊按「@ 必答 + 概率 + 冷却 + 最多 2 人」调度；
> 新增 `/api/boardgame/{health,decide,say}`。详见 §6.12。

---

## 目录

1. [项目定位](#1-项目定位)
2. [总体架构](#2-总体架构)
3. [技术栈](#3-技术栈)
4. [仓库结构](#4-仓库结构)
5. [客户端（Godot）](#5-客户端godot)
6. [后端（FastAPI + LangGraph）](#6-后端fastapi--langgraph)
7. [配置系统](#7-配置系统)
8. [数据与持久化](#8-数据与持久化)
9. [运行、部署与打包](#9-运行部署与打包)
10. [测试体系](#10-测试体系)
11. [关键设计取舍](#11-关键设计取舍)
12. [已知限制与注意事项](#12-已知限制与注意事项)
13. [扩展与维护指南](#13-扩展与维护指南)
14. [附录：REST / WS 速查](#14-附录rest--ws-速查)

---

## 1. 项目定位

Azure · 围棋陪练是一个 **本地优先的 AI 围棋陪练**：

- 棋力由 KataGo 提供，后端通过独立的 KataGo 云服务调用 analysis 协议；
- 对话、讲解、定式教学与复盘由 LLM 驱动，支持任意 OpenAI 兼容服务（云端 DeepSeek 或本机 llama.cpp）；
- 语音支持系统语音、本地 CosyVoice/MeloTTS、云端 OpenAI 兼容 TTS、阿里云 Voice Studio 四档；
- 客户端为 Godot 3D 界面：程序化 19×19 棋盘、VRM 化身、情绪表情、领地热力图、定式卡片、棋谱库、全盘复盘与战报；
- 前端只做渲染、输入与音频播放，**对局编排与所有模型调用都在后端进程**；本地服务链由 `dev_local.ps1` 代办，客户端启动时可自动触发。只要游戏会接管本地语音，客户端会在主界面 / 设置面板期间先用 `dev_local.ps1 -TtsOnly -QualityTts` 预热 CosyVoice（不写配置、不起其他服务），进对局时不再阻塞等待；加载期客户端压掉系统语音降级（只显示文字），就绪后自动换回 Azure 克隆音色。本地音色在左侧栏下拉里直接选（运行期只推 `/api/config` 改后端内存，不重启、不丢棋局）。

> 全量项目地图与逐文件作用见 [PROJECT_FULL.md](PROJECT_FULL.md)。

### 1.1 当前分支布局

| 分支 | 本地目录 | 用途 |
| --- | --- | --- |
| `main` | — | 对外发布快照，保持冻结，不接收日常提交 |
| `personal` | `AzureGo-Creative` | 当前开发线，本文档描述的对象 |
| `classic` | `AzureGo-classic` | 历史存档，只读为主 |

日常开发只在 `personal`。

### 1.2 代码规模

| 部分 | 规模 |
| --- | --- |
| 后端 `backend/app` | 约 22,100 行 Python |
| 前端 `game/scripts` | 约 16,900 行 GDScript |
| 后端测试 | 1192 个用例（53 个测试文件） |
| KataGo 服务测试 | 36 个用例 |
| 前端 headless 测试 | 23 个脚本 |

---

## 2. 总体架构

```text
┌──────────────────────────────┐
│ Godot 客户端（game/）         │
│ 3D 棋盘 / UI / VRM / 音频播放 │
│ 只连后端；可代办拉起服务       │
└──────────────┬───────────────┘
               │ REST 命令 + WebSocket 事件
               │ http://127.0.0.1:8000
┌──────────────▼───────────────┐
│ FastAPI 后端（backend/）      │
│ 对局编排 / LangGraph / LLM   │
│ 情绪 / 定式 / 复盘 / TTS 合成 │
└───┬───────────┬───────────┬──┘
    │           │           │
    │ HTTP      │ OpenAI    │ HTTP / WebSocket
    │ /analyze  │ 兼容 API  │ /audio/speech、/health
┌───▼───────┐ ┌─▼─────────┐ ┌▼────────────────────┐
│ KataGo 云 │ │ LLM       │ │ TTS 服务            │
│ 服务 :8100│ │ 云端/本机  │ │ 本地 :9880 / 云端   │
│ analysis  │ │ :8080     │ │ 阿里云 Voice Studio │
└───────────┘ └───────────┘ └─────────────────────┘
```

### 2.1 进程与端口

| 进程 | 默认端口 | 启动方 | 职责 |
| --- | --- | --- | --- |
| Godot 客户端 | — | 玩家 / `dev_local.ps1` | 渲染、输入、播放语音与音效 |
| 后端 FastAPI | 8000（Azure）/ 8001（Bordeaux） | `backend/run_server.bat` / `dev_local.ps1` | 唯一编排权威：REST + `/ws`；两位助手各一实例，前端按助手选端口 |
| KataGo 云服务 | 8100 | `katago_service/run_server.bat` / `dev_local.ps1` | 常驻 `katago analysis`，暴露 `/health`、`/analyze` |
| LLM（本机） | 8080 | `tools/start_llm_server.py` | llama.cpp / OpenAI 兼容服务 |
| 本地 TTS | 9880 | `dev_local.ps1`（`server/azure_tts_server.py`） | CosyVoice/MeloTTS 语音合成 |
| 阿里云 TTS | 远端 WebSocket | 后端 `tts_aliyun.py` | 流式语音合成 |

### 2.2 一条完整回合

```text
玩家点击交叉点
  → 客户端乐观落子，POST /api/move
  → 后端校验并交给 Agent（LangGraph）
  → KataGo /analyze（局面与候选点）
  → LLM 决定应手 + 台词（可调用发言侧工具）
  → 生成 speech 事件（TTS 合成或系统语音指令）
  → WS 推送 message / state / info / busy / mood / joseki ...
  → 客户端在落子宣告语音开始时 POST /api/reveal，才真正显示 AI 那一手
```

棋谱、记忆、画像、定式计数都在局末或显式请求时写入 SQLite，落子回合内零数据库写入。

---

## 3. 技术栈

| 层 | 技术 |
| --- | --- |
| 客户端 | Godot 4.6.x（本机 4.6.3）、GDScript、Forward+、1280×800、MSAA 3D 2× |
| 后端 | Python、FastAPI、uvicorn、websockets、httpx、LangChain 1.x、LangGraph 1.x、SQLite |
| 棋力 | KataGo `analysis` 模式，独立 FastAPI 云服务封装 |
| LLM | OpenAI 兼容 Chat Completions；默认 DeepSeek 云端，可切本机 llama.cpp（Qwen 系列 gguf） |
| TTS | 系统语音 / CosyVoice 3·MeloTTS·sherpa 本地服务 / OpenAI 兼容 / 阿里云 Voice Studio WebSocket |
| 人物 | VRM（`Azure.vrm`），程序化表情、视线与风场 |
| 测试 | `unittest`（后端/KataGo 服务）+ Godot headless 脚本 |
| 开发脚本 | PowerShell 5.1、Windows 批处理 |

后端依赖（`backend/requirements.txt`）：`fastapi>=0.110`、`uvicorn>=0.27`、`websockets>=12`、`httpx>=0.27`、`langchain-core>=1.0,<2.0`、`langchain-openai>=1.0,<2.0`、`langgraph>=1.0,<2.0`。

KataGo 服务只依赖 `fastapi`、`uvicorn`（`httpx` 仅测试用）。

---

## 4. 仓库结构

```text
.
├─ Azure.vrm                    人物模型（约 14MB，随仓库提供）
├─ TECHNICAL.md                 本文档
├─ README.md                    使用说明、配置字段与接口契约
├─ AGENTS.md                    开发约定与测试清单
├─ game/                        Godot 工程
│  ├─ scenes/Main.tscn          主场景（仅一个 Node3D 根节点）
│  ├─ scripts/
│  │  ├─ ui/                    Main / Board3D / AzureAvatar / GufengTheme /
│  │  │                        TitleScreen / JosekiCard / GameLibrary /
│  │  │                        GameReport / MiniBoard / Ambience
│  │  ├─ services/              TTSClient / SpeechPairing / SfxPlayer
│  │  ├─ core/                  AzureConfig / Coords / GameReplay
│  │  └─ net/                   NetClient / ChatQueue
│  ├─ assets/                   voice（27 个 wav）、sfx（棋子/提子/终局/虚着）
│  ├─ data/thinking_lines.json  思考短句解析工具的数据（当前运行路径不轮播）
│  ├─ tests/                    23 个 headless 测试脚本
│  ├─ config.json               客户端配置模板（前后端共读）
│  └─ export_presets.cfg        Windows Desktop 导出预设
├─ backend/
│  ├─ app/                      FastAPI 应用与全部编排逻辑
│  ├─ tests/                    1192 个用例
│  ├─ data/                     运行产物（gitignore）：memory/profile/games/joseki_progress.db
│  ├─ logs/                     dev_local 日志与 PID 文件（gitignore）
│  ├─ requirements.txt
│  └─ run_server.bat
├─ katago_service/              KataGo 云服务（server.py / proc.py / tests）
├─ server/                      自建语音服务（azure_tts_server.py、OpenVoice、sherpa）
├─ tools/                       start_llm_server.py、joseki_extract.py
├─ peek/                        VLM 窥屏脚本（azure_peek.py 截图/OCR/VLM、start_vlm_server.py 拉起服务）
├─ docs/                       设计文档与实施计划
├─ dev_local.ps1                本机一键开发启动/停止
└─ run_test_env.bat             全栈启动与全量测试入口
```

---

## 5. 客户端（Godot）

### 5.1 启动流程

`game/scenes/Main.tscn` 只有一个 `Node3D` 根节点，界面、棋盘、化身全部由 `Main.gd` 程序化构建。`Main._ready()` 的顺序：

1. `AzureConfig.load_config()` 读取配置；
2. `_apply_cli_overrides()` 处理命令行覆盖；
3. `GufengTheme.apply_preset(cfg.ui_theme)`：**先落主题，再建任何控件**；
4. 构建语音配对状态机、音效播放器、CJK 字体；
5. `_build_world()`：世界环境、方向光、风场、VRM 化身；
6. `_build_board()`：3D 棋盘与交互信号；
7. `_build_ui()`：左右栏、设置、定式卡片、点目面板等；
8. 读取思考台词，构建纸幕封面 `TitleScreen`；
9. 首次启动等待「开始对局」；
10. 可选显示启动设置面板；
11. 若 `auto_start_services=true` 且后端在本机，按 `dev_local.ps1` 拉起服务：默认**不等**语音，
    `-TtsOnly -QualityTts` 预热时仍可等；完整启动只有显式 `-WaitTts` 才轮询 `/health`；
12. `_begin_new_game_on_entry()` 先立「等 reset」闸，避免上一局迟到的 `hello/state` 闪出；
13. `_build_services()` 装配 `NetClient`，`_start_launch_game()` 保证空局；
14. `_greet()` 播放入场欢迎语。

所有控件都是运行时 `new()` 出来并挂在 `CanvasLayer` 下，没有大量 `.tscn` 资源，因此改 UI 主要改 `Main.gd` 与 `GufengTheme.gd`。

### 5.2 界面与功能

| 模块 | 职责 |
| --- | --- |
| `TitleScreen` | 纸幕封面：开始对局 / 棋谱库 / 设置 / 退出 |
| 左侧栏 | 朗读方式（四档）、阿里云配置（仅 aliyun 模式显示）、对局开关、提示/分析按钮 |
| 右侧栏 | 胜率/目差、聊天、状态栏、棋谱库入口 |
| 设置面板 | LLM 地址/模型/Key、思考档位、TTS、界面主题、棋盘与音效开关 |
| `JosekiCard` | 定式名称、手顺、变化候选、走错提示 |
| 点目面板 | `estimate` 事件的目差与逐点归属统计 |
| `GameLibrary` | 棋谱列表、导入 SGF、删除、打开棋谱 |
| `GameReport` | 局末战报：手数、胜率曲线、提子、定式统计 |
| 复盘模式 | 上一手/下一手、只读重放、逐手注记、全盘 AI 复盘分段 |
| `MiniBoard` | 棋谱库/复盘中的缩略图 |

### 5.2.1 桌宠聊天（v4.4.0，A · 雾窗）

聊天面板全部由 `PetView._build_chat` 程序化构建，不新增 `.tscn`：

- 标题条：30px 圆形头像（复用 `_circle_mask_shader` 与 `azure_pet.png`）+ `Azure · 聊天` +
  “● 在线 · 雾蓝” + 关闭；下面是 1px 分隔线。
- 消息行：`HBox(spacer / VBox / spacer)`，AI 靠左、玩家靠右；气泡内是 `BubbleText`，
  下方是本地 `ChatTime`（`ts<0` 用当前时间，历史无 ts 则不显示）。气泡圆角按左右分角，
  AI 左侧 3px 青绿边、玩家右侧 3px 青绿边，阴影降到 0.04~0.045。
- 底部 dock：`ChatDock`（浅雾底 + 顶部细线）内两层——第一层 `预制音` + 四档思考分段按钮，
  第二层输入框 + 发送。思考档不再用下拉框，`_think_level` / `Think0..3` 是唯一状态。
- 窄窗适配：`cw < 210` 时隐藏头像副标题与“思考”标签、预制音只留勾选框、按钮缩到 21px；
  输入框 10px、发送最小 44px，保证 180px 宽的聊天面板仍可用。

---

### 5.3 3D 棋盘（`Board3D.gd`）

- 19×19 交叉点、星位、坐标标签，全部程序化生成；
- `_world()` 把棋盘坐标映射到 3D 空间；相机根据侧栏展开状态偏移视点；
- 左键落子，右键拖拽旋转，滚轮缩放，Home 回正，C 键平滑转到下一个角（0.35s smoothstep；飞行期间视角输入让路）；
- 右键旋转期间（以及结束后 1 秒）`gaze_target()` 直接返回玩家相机眼睛高度，角色正对玩家而不是低头看盘面；
- 棋盘点击信号 `intersection_clicked`、摸头信号 `head_patted`、视角变化 `view_changed`；
- `ownership` 事件用 19×19 半透明贴图绘制领地热力图，可开关；
- `joseki` 事件绘制定式轨迹与高亮；
- 悬停显示坐标与手数；落子、提子、终局、虚着触发 `SfxPlayer` 音效；
- 当前客户端删除了山水背景板、圆形木地板与护栏，只保留主题底色与风场。

### 5.4 化身与环境

`AzureAvatar.gd` 加载 `Azure.vrm`，负责：

- 视线：默认看鼠标落点；右键旋转视角时看玩家眼睛高度（`Board3D._player_eye()`，旋转后锁定 1 秒），
  `PITCH_BIAS` 整体抬高约 11.5°，不再长时间低着视线；
- 自发光：`avatar_glow`（0..1）复制 VRM 材质并设置 `emission_enabled / emission_texture /
  emission_energy_multiplier`（1.0 ≈ 1.6 能量）；只影响 3D 人物，0 即关闭；
- 表情与情绪：由 `mood` 事件驱动（愉悦度、好奇度、唤醒度）；
- 风场摆动：采样 `Ambience.wind()`；
- 摸头交互：点击头部附近触发回应；
- 语音口型/节拍由 `speech` 事件与播放进度驱动。

`Ambience.gd` 只剩风场计算，不再有地板、侧壁与环形护栏。

### 5.5 主题系统（`GufengTheme.gd`）

五套预设，均在运行时切换静态色板：

| id | 名称 | 风格 |
| --- | --- | --- |
| `warm` | 暖杏 · 陶土橙 | 米白纸 + 陶土橙、无衬线 |
| `classic` | 宣纸 · 松绿 | 米黄纸 + 松绿、楷体 |
| `mist` | 瓷白 · 天蓝（默认） | 纯白面板 + 冷灰蓝、无衬线 |
| `dark` | 夜航 · 杏橙 | 抬高中灰的深底 + 亮杏橙 |
| `bordeaux` | 香槟 · 酒红金 | 香槟粉纸 + 酒红 + 暗金、衬线 |

- `PALETTES` 定义 paper / ink / accent / 字体等；`apply_preset()` 写入静态变量；
- `font()` 根据 `FONT_SERIF` 选楷体或无衬线；
- 面板、气泡、输入框、滑杆、按钮、标题、棋子提示均读取同一套主题色；
- 图标（滑杆 grabber、复选勾）改为程序化绘制，不再依赖 png；
- 主题写入 `config.json` 的 `ui_theme`，**切换后重启生效**；
- 命令行 `--theme=warm|classic|mist|dark` 可临时覆盖。

### 5.6 配置（`AzureConfig.gd`）

配置字段分组：

| 组 | 字段 |
| --- | --- |
| 后端 | `backend_url`（基地址；本机 8000 时 Bordeaux 自动用 8001）、`assistants.<id>.backend_url`、`auto_start_services` |
| LLM | `llm_base_url`、`llm_model`、`llm_api_key`、`llm_think_mode`、`llm_timeout_sec`、`pet_chat_think_level`、`extra_body` |
| Embedding | `embed_mode`、`embed_local_model`、`embed_local_gpu_layers`、`embed_local_threads`、`embed_local_ctx`、`embed_batch_size`、`embed_backfill`、`embed_cache_size`、`embed_query_prefix`、`embed_base_url/model/api_key`、`memory_min_score` |
| 棋力 | `max_visits`、`katago_url`、`katago_token`、`katago_timeout_ms` |
| 教学 | `joseki_teach`、`joseki_rate`、`adaptive_difficulty` 系列 |
| 情绪 | `emotion_drift`、`drift_base`、`drift_max` |
| 记忆/画像 | `memory_enabled`、`memory_*`、`profile_enabled`、`time_aware_enabled` |
| 知识查证 | `knowledge_enabled`、`knowledge_provider`、`knowledge_llm_fallback`、`deepseek_web_url/create_url/token/cookie/session_id/timeout_sec`、`knowledge_lookup_cooldown_sec`、`knowledge_confidence_min`、`knowledge_max_chars`（token / cookie 优先读环境变量 `DEEPSEEK_WEB_TOKEN` / `DEEPSEEK_WEB_COOKIE`） |
| 审美 | `aesthetic_enabled`（与 `persona_enabled` 一起生效；任一关闭 ⇒ 不加审美段、不学习、不清理反问） |
| 考试规划 | `exam_plan_enabled`、`exam_plan_weeks`、`exam_plan_max_sessions`、`exam_plan_duration_min` |
| 语音 | `tts_enabled`、`tts_mode`、`tts_local_*`、`tts_aliyun_*`、`tts_speed/pitch/volume`、`tts_sync_speak/batch_speak/long_chunk` |
| 视觉 | `ui_theme`、`vrm_path`、`ownership_enabled`、`avatar_glow` |
| 音效 | `sfx_enabled`、`sfx_volume` |
| 提示词 | `prompt_system`、`prompt_user_name`、`prompt_phase_notes` |

命令行覆盖（只影响本次运行，不写回配置）：`--backend-url=`、`--llm=`、`--model=`、`--key=`、`--theme=`。

`save()` 只覆盖改动项，保留文件里的相对路径与其他字段。

### 5.7 网络层（`NetClient.gd`）

- 连接 `base_url`，HTTP 自动推导 `ws://` 或 `wss://` 的 `/ws`；
- 重连退避 1s → 8s；连接超时 8s；REST 超时 30s；
- 服务端事件按 `type` 分发为 GDScript 信号（见附录 B）；
- **命令走 REST，事件走 WS**：WS 是单向推送，客户端不通过 WS 发命令；
- 聊天在忙碌时进入 `ChatQueue`，空闲后由 `flush_queued_chat()` 续发；发送失败有 2s 重试闸；
- 设置类字段（定式、情绪、画像、自适应）采用批量写入，只推一次 `/api/config`；
- 落子采用乐观更新：先落子，后端拒绝时用 `move_rejected` 的权威快照回滚；
- `reset_game()` 返回 `bool`，供重开竞态时判断后端是否真的受理。

### 5.8 语音链路

```text
后端 message（带 turn_id）
  → 后端 speech 事件（同 turn_id + seq；mode=openai/local/aliyun 时带 audio id，system 时带 text）
  → NetClient 转发给 SpeechPairing
  → SpeechPairing 决策：文字是否等语音、是否超时、是否乱序、是否缺音频
  → TTSClient 取音频（GET /api/tts/audio/{id}）或调用系统语音
  → 音频播放与气泡显示同步
```

关键点：

- `ai_notice` 明确声明「这条没有语音」，不登记配对，避免挤掉后续真语音；
- 语音缺失/超时不会锁死棋盘，配对状态机有超时兜底；
- 预制开场欢迎语；情绪语气词只在「Azure 思考中…」占位出现的**思考节点**插入，候选音优先匹配上一句的 `[[tone]]` / `{行为}`，频率由当前情绪强度决定（语义匹配约 8%~50%，纯情绪约 2%~22%，另有 2 节点 + 6 秒连播闸）；思考、逐句 tone、落子打断都不插；摸头保留一声 `pat` 反应；
- `tts_sync_speak` 只决定「要不要等语音」：开启时**落子宣告（`reveal`）**严格等语音开口，
  前面还有没显示的台词时按到达顺序等；点评 / 聊天 / 闲置搭话文字先到、语音随后播
  （`turn_active` 不再扣住文字）。关闭时所有文字立即显示。`tts_batch_speak` 控制多条消息
  是否合并朗读。

### 5.9 前端测试

`game/tests/` 下 23 个 headless 脚本，覆盖：配置读写、标题屏、新局、视角与悬停、定式卡片与档位、聊天队列、语音配对、TTS、口语化目差、复盘、战报、棋谱回放、点目、形象路径、音效、思考短句解析工具、桌宠外壳与周表、五套主题对比度、启动选择页与双助手身份闸。运行方式见第 10 节。

---

## 6. 后端（FastAPI + LangGraph）

### 6.1 应用生命周期

`backend/app/main.py::create_app()`：

1. 读取 `AzureConfig`（环境变量 `AZURE_CONFIG` 优先；否则当前目录 `config.json` → `backend/config.json`）；
2. lifespan 内构造 `MemoryService`、TTS 客户端、`JosekiProgress`、`ProfileStore`、`GameStore`；
3. 构造 `KataGoEngine`、`LLMClient`、`AzureAgent`，把记忆、TTS、定式计数、画像库、棋谱库挂到 Agent；
4. `autostart=True` 时等待 KataGo 云服务就绪（最长 180s），失败只打印横幅，不阻止后端运行；
5. 退出时依次关闭记忆库、TTS、KataGo、LLM。

注意：**后端在等待 KataGo 预热期间不监听 8000 端口**，客户端会显示「未连接后端」，预热完成后自动重连。

### 6.2 REST API

| 方法 | 路径 | 作用 |
| --- | --- | --- |
| GET | `/api/health` | 后端、KataGo、LLM、记忆库健康状态 |
| GET | `/api/state` | 当前棋局权威快照 |
| GET | `/api/profile` | 玩家棋风画像（只读，功能关时为空） |
| POST | `/api/move` | 玩家落子 |
| POST | `/api/hint` | 求提示 |
| POST | `/api/analyze` | 局面分析 + 点目注记 |
| POST | `/api/chat` | 聊天；回复后在后台判断排入 / 取消日程，变更后推 `ai_schedule` |
| POST | `/api/summarize` | 结束对局并总结、归档棋谱 |
| POST | `/api/undo` | 撤销到指定手 |
| POST | `/api/reset` | 开新局 |
| POST | `/api/config` | 运行时改设置（朗读详略、思考档位、定式、情绪、画像、自适应等） |
| POST | `/api/reveal` | 语音开始时揭示 AI 已下的一手 |
| POST | `/api/interaction` | 玩家互动（摸头等） |
| POST | `/api/idle` | 空闲搭话（普通走神） |
| POST | `/api/peer` | 窥屏搭话（前台窗口 + OCR + VLM 画面描述） |
| POST | `/api/mood/tick` | 情绪自然衰减/波动 |
| POST | `/api/review` | 进入/退出局后复盘 |
| POST | `/api/review/intro` | 复盘开场白（纯本地，只显示不发声） |
| POST | `/api/review/goto` | 复盘只读重放到第 N 手 |
| GET | `/api/review/notes` | 逐手注记 + 真亏手账 |
| POST | `/api/review/full/segment` | 全盘 AI 复盘（按段） |
| GET | `/api/games` | 棋谱库列表 |
| GET | `/api/games/{id}/remark` | 某局的「她的回忆」（纯本地短文案） |
| GET | `/api/games/{id}` | 单局详情 |
| GET | `/api/games/{id}/sgf` | 导出 SGF |
| POST | `/api/games/import` | 导入 SGF |
| DELETE | `/api/games/{id}` | 删除棋谱 |
| POST | `/api/tts/speak` | 试听合成 |
| GET | `/api/tts/audio/{audio_id}` | 取已合成音频 |
| POST | `/api/memory/query` | 查询长期记忆 |
| POST | `/api/memory/write` | 手动写入记忆 |
| GET | `/api/memory/stats` | 记忆库体量 |
| POST | `/api/memory/forget` | 删除记忆 |
| POST | `/api/knowledge/search` | 手动查一次知识并写结构化记忆（未配置 / 低置信返回 `ok=false`） |
| GET | `/api/knowledge/recent` | 最近的结构化知识记忆 |
| GET | `/api/schedule` | 共享日程列表 |
| POST | `/api/schedule/auto_plan` | 自动排班（分层收缩 + 机会约束 + 每日缓冲 + best-fit） |
| POST | `/api/schedule/plan` | 手动触发一次考试复习规划 |
| POST | `/api/schedule/plan/cancel` | 取消一组 Azure 复习规划 |
| GET | `/api/schedule/associations` | 日程类别共现关联（只读） |
| POST | `/api/schedule/feedback` | 完成 / 推迟 / 跳过反馈 → EWMA 学习；推迟后立即重排 |
| GET | `/api/schedule/review` | 按类别复盘计划 / 实际耗时偏差 |
| POST | `/api/schedule/archive` | 归档过期 / 指定日程 |
| POST | `/api/schedule/cleanup` | 清理超过保留期的归档 |
| POST | `/api/schedule/remind` | 手动触发一次事务提醒 |
| GET | `/api/files` | 资料箱文件列表 |
| POST | `/api/files/scan` | OCR / VLM / 文档读取 → 提取日程 → 自动排班 |
| WS | `/ws` | 服务端事件推送 |

### 6.3 WebSocket 事件协议

`/ws` 是**单向推送**：连接后先收 `hello`，之后持续接收事件。客户端命令全部走 REST。

| type | 关键字段 | 说明 |
| --- | --- | --- |
| `hello` | `state`、`mood`、`busy` | 连接同步 |
| `message` | `kind`、`text`、`move?` | `kind`：`ai` / `ai_notice` / `ai_comment` / `ai_move` / `ai_idle` / `ai_remind` / `ai_schedule` / `ai_review` / `difficulty` / `user` / `system` |
| `state` | 棋盘、手数、提子等 | 权威快照 |
| `info` | `winrate`、`score` | 右栏数字 |
| `estimate` | `komi`、`move_count`、`lead`、`black`、`white`、`cells` | 点目注记，不进 LLM |
| `ownership` | `values`、`move_count` | 361 点逐点归属 |
| `busy` | `busy` | 她是否正在应手 |
| `mood` | 三维情绪 | 表情、语气、音高 |
| `joseki` | `kind`、`corner`、`points`、`family`、`name`、`k`、`line`、`candidates`、`show_card`、`mistake` | 定式轨迹与卡片 |
| `tool` | `phase`、工具名 | 发言侧工具进度，只喂状态栏 |
| `token` | `turn_id`、`delta` | 可选流式增量，默认关闭 |
| `speech` | `turn_id`、`seq`、`mode`、`id`/`text` | 语音指令 |
| `memory` | `op` 等 | 记忆元数据，只记日志 |
| `difficulty` | 档位、基线、原因 | 自适应难度变化 |

`ai_move` 额外带 `move`；客户端在对应语音开始时才 `POST /api/reveal`，实现「先说话、后落子」的音画同步。

### 6.4 LangGraph 编排

图结构（`agent_graph.py::build_graph`）：

```text
START → prepare → decide ──(需要工具且未超预算)──→ tools → decide
                     └────(否则)────→ speak → finalize → END
```

`TurnState` 字段：`phase`、`moves`、`messages`、`reply`、`tool_calls`、`wants_tools`、`move`、`turn_id`、`data`。

- `prepare`：构造本回合上下文（棋局、分析、情绪、记忆、画像、时间、定式、复盘资料）；
- `decide`：调用 LLM，决定台词、是否用工具、是否落子；
- `tools`：执行发言侧工具（查盘、复算、查定式），结果只回模型，不进台词；
- `speak`：清洗台词、分块、TTS、发 `message`/`speech`；
- `finalize`：落子、更新状态、写日志、收尾。

入口方法：`player_move`、`hint`、`analyze_position`、`chat`、`summarize`、`greet_with_context`；`undo`、`reset_game` 为同步控制。

可靠性机制：

- `busy` 有看门狗，回合异常也会归位，避免棋盘锁死；
- `turn_id` / epoch 防止迟到的旧回合台词或事件回填；
- LLM/TTS 失败都有可读兜底，不把异常抛给上层；
- 玩家落子被拒绝时返回权威快照，客户端回滚乐观落子。

### 6.5 Agent 能力

| 能力 | 模块 | 说明 |
| --- | --- | --- |
| 对局 | `agent.py` / `agent_graph.py` | 应手、提示、分析、聊天、总结 |
| 棋力 | `engine.py` | KataGo analysis 客户端 |
| 情绪 | `emotion.py`、`decay.py` | 三维情绪、自然衰减、小概率偏航 |
| 定式 | `joseki.py`、`joseki_gate.py`、`joseki_progress.py` | 识别、族计数、提示门控、教学卡片 |
| 复盘 | `full_review.py`、`pv_lines.py`、`estimate.py` | 分段全盘复盘、预测线、点目 |
| 记忆 | `memory.py`、`memory_service.py`、`memory_semantics.py`、`element_memory.py` | 旧扁平长期记忆（可选 embedding）+ v5.1.x 情景记忆：不可改写 episode、话题簇索引、情绪簇 / 实体图、四步检索打分（见 §6.11） |
| 画像 | `profile.py`、`profile_store.py` | 棋风画像、时间感知，默认关 |
| 人格化 | `persona.py`、`profile_store.py`（persona 表） | 关系阶段（默认关，可开关并自选称呼名）、情绪余温、今天的小心思、旧局回忆、夜間节奏；`persona_enabled=false` 时零变化 |
| 事实守卫 | `personal_facts.py` | 玩家私人事实核对：只认玩家原话，防止编造吃饭 / 下班 / 睡眠 / 生病；出话后重答或确定性兜底 |
| 车道 | `lanes.py` | `foreground / persona / background` 计数与耗时统计；只观测，不改变执行顺序 |
| 自适应 | `adaptive.py` | 1~5 档，局内 ±spread |
| 棋谱 | `game_store.py`、`sgf.py` | SQLite 棋谱库、SGF 导入导出 |
| 语音 | `tts.py`、`tts_aliyun.py`、`speech_text.py` | 四档 TTS、文本清洗与分块、缓存 |
| 提示词 | `prompts.py`、`prompt_chains.py` | 人设、阶段提示、长度约束 |

### 6.6 LLM 层

- `llm_chain.py`：用 LangChain `ChatOpenAI` 装配模型，合并 `extra_body`，解析内容；
- `llm.py`：`chat()` 薄适配器，负责输出预算、错误中文化、参数被拒后的降级重试；
- 思考档位：0 快速 / 1 中等（+160 token 推理预算）/ 2 强思考（+800），另有 4096 常态推理余量；
- 强思考请求走单独的长超时链（`STRONG_TIMEOUT_FLOOR=90` 秒，普通链仍是 `llm_timeout_sec`）；
  档位 3 同时关闭 token 流式（流式路径用普通链），改走非流式长链；
  `agent_graph._chat_timeout_for_level(3)=95` 秒，保证 35B 本地模型的强思考不会在 45 秒被切断；
- 推理段永不显示给玩家，只取 `content`；
- 支持流式 `astream`（`stream_tokens` 默认关）；
- 情绪增量用结构化输出 `MoodDelta`，超界裁剪、NaN 归零；
- 网络失败、空回复、服务端拒绝都有兜底台词，不阻塞回合。

### 6.7 KataGo 接入

后端只做 HTTP 客户端，不再拉起子进程：

- `GET /health` → `state` 为 `warming` / `ready` / `dead`；就绪判定只认 `state`，不认 `ok`；
- `POST /analyze` → 引擎原文；请求含 `moves`、`rules`、`komi`、`boardXSize/YSize`、`maxVisits`、`includeOwnership`；
- 传输层失败才置 `katago_dead`；超时/503/401/500 只刷新 `katago_error`；
- 一次成功分析会清除 `dead`，服务重启后可自愈；
- `max_visits` 默认 500（代码），随包 `config.json` 为 100；玩家落子后的那次分析取 `max(pv_max_visits, max_visits)`，只增不减。

KataGo 服务（`katago_service/server.py`）：

- FastAPI lifespan 先置 `warming`，后台预热，完成后置 `ready`/`dead`；
- 常驻 `katago analysis` 子进程，`proc.py` 持续排空 stderr、64MB 读行缓冲；
- Bearer token 鉴权；未配 token 仅允许回环调试；
- `/analyze` 在非 ready 时立即回 503 可读错误，避免客户端超时。

### 6.8 TTS 后端

统一入口 `app/tts.py`，四档模式：

| 模式 | 行为 |
| --- | --- |
| `system` | 不请求合成，只发 `mode=system` 的文本指令，交给 Windows 语音 |
| `local` | 只试 `tts_local_base_url`（CosyVoice/MeloTTS），失败回落系统语音 |
| `openai` | 有本地地址时本地优先，再试云端 `tts_base_url`，最后系统语音 |
| `aliyun` | 由 `AliyunTTSClient` 走 Voice Studio WebSocket，失败整条降级 |

合成流程：

1. `speech_text`：提取语气、清洗文本、按 100/160 字分块；
2. 同步 `httpx.Client` 经 `asyncio.to_thread` 发出，避免冻住事件循环；
3. 单块原样缓存；多块 WAV 重建头，多块 MP3 直接拼接；
4. 缓存按条数（32）与字节数（8MB）双向 LRU 淘汰；
5. 任一环节失败**整条**降级为系统语音，绝不返回半截音频，也绝不抛异常卡死回合。

本地语音服务（`server/azure_tts_server.py`）兼容 CosyVoice 3/2、MeloTTS、sherpa，提供 `/inference_sft`、`/v1/audio/speech`、`/health`、`/voices`、`/v1/models`；`voices.json` 与 `sherpa_voices.json` 定义音色。

本地服务按 `tts_local_voice` 选择引擎：`melo` / `xiaoya` / `shaonv` / `nvsheng` 等走 sherpa 轻量 VITS；`azure`（及 SFT 预设音色）才走 CosyVoice。**即使 CosyVoice 已加载，`tts_local_voice=xiaoya` 仍会合成轻量声线**；要质量音色必须把 voice 设为 `azure`，并让后端在配置写入后重启。

CosyVoice3 的 zero-shot 对个别短句可能产出空音频（服务端 `no audio produced`）。本地服务内部按 `cross-lingual → SFT 预设 → sherpa 轻量` 三级兜底，保证本地始终有声音；只有服务不可达或三级都失败时，后端才按 fail-closed 整条降级为系统语音。

**桌宠聊天预制音（v4.2.5）**：`pet_chat_tts_prebuilt=true`（默认）时，`agent_graph._finalize_chat`
对 `mode=pet` 的聊天回复跳过 `_emit_speech`（`_emit_line(..., with_speech=False)`），只发 `message`；
前端 `PetShell` 收到后播一句按情绪选的预制语气音。CosyVoice 服务仍由 `dev_local.ps1` 照常拉起，
围棋 / 试听等路径不受影响；聊天面板的「聊天只用预制音」可即时切回整句合成（写回 config.json 并
`POST /api/config` 更新后端 agent）。

### 6.9 后端测试

`backend/tests` 共 **1400** 个用例，覆盖：

- 配置、事件、引擎、棋盘、坐标、状态；
- Agent 与 LangGraph 各阶段、工具循环、看门狗、忙闲；
- 提示词、LLM 链、流式、降级；
- 情绪、衰减、偏航、自适应；
- 定式识别、门控、族计数、教学卡片；
- 点目、预测线、全盘复盘、SGF；
- 棋谱库、记忆、画像、时间感知；
- TTS 文本、缓存、阿里云协议、语音链路；
- 动态日程：James-Stein / EWMA / 变更点 / 机会约束 / 缓冲 / 锁定窗口 / 触发闸门 / 反馈与复盘；
- 聊天排程：规则闸门 / JSON 解析 / 规范化 / 过去事件过滤 / 面板刷新信号 / 开关 / `ai_schedule` 事件；
- 玩家私人事实守卫：截图场景（15:59 说刚吃完晚饭）/ 时间段合理但无原话 / 玩家原话支持 /
  反向线索 / 问句不算证据 / 重答失败兜底；
- 记忆代谢与车道：episode 巩固分 / 高显著提升 / 低显著保留惩罚 / somatic_charge 排序 /
  `foreground` `persona` `background` 统计与 `/api/lanes`；
- 情景检索（v5.1.7）：不可改写 / 去重 / 簇索引 / 主题隔离 / DBSCAN 情绪簇 / 情绪链不跨簇 /
  重要性分档 / 新鲜度 / 实体抽取 / 图谱游走 / 枢纽实体排除 / 旧库补边 / 相对时间 / 5 条注入 / Dream 休眠；
- FastAPI 端点与 WebSocket 事件。

KataGo 服务测试 36 个，用假引擎，不依赖真实 KataGo。

### 6.10 动态日程排程（v4.1.1 ~ v4.2.0）

`auto_plan.py`（纯逻辑）+ `schedule_learning.py`（纯学习）+ `life.py`（持久化）分工：

0. **日程自动分级（v4.1.2）**：`classify_item()` 是 UI 与排班共用的唯一判定：
   - `fixed`：课程（`kind=course`，或带节次）——自动排班永不移动；
   - `committed`：有明确开始时间且非自动排、**还没结束（含正在进行）**——用户定下的约定，不移动；
   - `locked`：自动安排且在未来 `schedule_lock_hours` 内——本次重排不移动；
   - `deadline`：没有固定时间但有截止时间——时间可动，截止不可动；
   - `tentative`：自动安排且锁定窗外——可重排，但原时间仍可行时优先保持原位；
   - `flexible`：完全待定；`closed`：已完成 / 取消 / 归档，或已结束的星期型事件（不再自动重排）。
   `/api/schedule` 返回时统一补 `grade` / `grade_label`；面板日程行与悬停卡显示分级。
1. **时长估计**：`schedule_stats` 按类别保存 EWMA 均值 / 方差 / 样本数。
   `update_stats()` 收到完成反馈后更新；连续两次偏差 > 2.5σ 且样本 ≥ 3 ⇒ 变更点，均值重置到本次实际值。
2. **分层收缩**：`plan()` 先按类别可信度 `n/(n+3)` 把类别均值与全局均值混合，类别无记录时
   用「类别先验 0.5 + 全局均值 0.5」；同类别 ≥ 3 条走 `shrink_toward()`（向各自目标的正部 JS），
   1~2 条按 `n/(n+2)` 温和收缩；类别没有完成样本时完全相信本次声明时长。
3. **机会约束**：`risk_min = mean + z·σ`（上限 1.35 倍），`z` 由 `schedule_risk_z` 配置
   （0.84 ≈ 80% 完成概率）。每日 `buffer_min` 在窗口末尾集中预留，不逐任务加安全时间。
4. **放置与排序**：**72 小时内到期**的任务走 EDF；更远的截止任务按优先级密度参与常规排序，
   避免下周才到期的小任务抢占今天；其余按综合分 / 时长（优先级密度）降序。
   best-fit 选「最早一天 + 剩余最小」的空闲段；推迟过的任务优先排到明天。
   连续推迟 ≥ 2 次的任务，优先放进至少两倍时长的连续空档，不再死磕碎片时间。
5. **真实手感（v4.1.2）**：普通任务按 `schedule_align_min`（默认 30 分钟）对齐到本地
   :00/:30；若对齐后放不进空档，才退回 5 分钟粒度。课程 / 约定 / 锁定项前后各加
   `schedule_transition_min`（默认 10 分钟）通勤与切换留白，避免任务紧贴上课时间。
6. **滚动重排**：`should_replan()` 只在新增待定 / 关键任务逾期 / 容量不足时返回 `trigger=True`；
   后台循环每 5 分钟检查、两次重排至少隔 15 分钟，只排未来 1~3 天；
   `lock_sec`（默认 12 小时）内的自动安排与窗口外的自动安排都视为已承诺，不移动。
7. **反馈闭环**：`/api/schedule/feedback` 写回状态与实际耗时 → 更新类别统计 →
   推迟时立即按 1~3 天重排；`/api/schedule/review` 汇总各类别计划 / 实际偏差与完成、推迟、跳过计数。
   偏好分只做同优先级平局加分，不覆盖用户明确给出的优先级。
8. **可解释性（v4.1.6）**：每条 assignment 带 `reason`（截止优先 / 优先级 / 大段空闲 /
   风险缓冲 / 保持原位）；前端悬停只显示一张自绘卡，并移除 Godot 默认黑底 tooltip。
9. **重扫去重与事件分级（v4.1.7）**：`upsert_schedule()` 的课程键改为
   「日期（或星期）+ 节次 + 标题」，不再带 `source`；命中后合并来源与缺失的教师 / 地点 / 备注。
   启动时 `_dedupe_schedule_locked()` 清理旧版留下的重复行。只有带节次的条目才是课程，
   群公告里的比赛 / 活动按普通约定处理；同一格多个约定在周表合并为「N 项约定」块。
10. **聊天排程（v4.2.0）**：`schedule_chat.py` 先用 `looks_schedulable()` 规则闸门过滤
   明显没有时间 / 事项线索的闲聊（不发起 LLM 调用），再让模型输出
   `{"schedule": bool, "items": [...]}`；`schedule.normalize_items()` 规范化后过滤已彻底过去的事件。
   `main.py` 在 `/api/chat` 回复完成后用**后台任务**（`app.state.chat_capture_tasks`，退出时取消）
   写库 → 按 `auto_plan_enabled` 自动排班 → 写长期记忆 → 推 `ai_schedule`。
   不 await 后台任务，避免长判断拖慢 HTTP 回包、被客户端误判为「没发出去」而重复排队。
   **v5.3.2 漏记修复**：模型偶尔输出自相矛盾的结果——`schedule=false`，但 `items` 已正确
   列出「明天 19:00-20:00 的活动」（实测 Snowink 把「你帮我记一下吧」理解成「问她自己的事」）。
   提示词现在明确区分「让你记录他的安排」与「问你自己的事」，并要求 items 非空时必须
   `schedule=true`；解析层 `_pick_items(data, text)` 再加一道兜底——玩家亲口说「帮我记一下 /
   提醒我」且句子里有时间线索时，以 items 为准。三位助手共用同一判断模块，修复对 Azure /
   Bordeaux / Snowink 同时生效。
   前端 `PetShell` 只把 `ai_schedule` 当数据刷新信号：资料面板开着时重拉日程，不显示额外播报、
   不碰 `_chat_busy`；`Main.message_needs_speech("ai_schedule")` 恒为 false，且 v4.2.7 起
   `Main._add_msg` 直接丢弃它（围棋聊天不再出现模板确认）。
   **语言取消（v4.2.7）**：同一后台任务先跑 `extract_cancellations()`——`_CANCEL_CUE` 认出
   “不吃了 / 退掉 / 取消 / 别提醒”，再用「最近对话 + 现有标题二元组」规则匹配（课程与
   时间窗外条目直接排除）；规则歧义时才把候选清单交给 LLM 输出 `{"cancel_ids":[...]}`。
   命中后 `LifeStore.set_schedule_status(id, "cancelled")`，展示面立即消失，`ai_schedule` 只刷新面板。
11. **月历 / 周视图（v4.2.0，纯前端）**：`PetView` 保存一份 `_schedule_items`，按 `_schedule_view`
   重画。月历以周一为第一列、42 个日格；课程按 `date` 只落在它真实的那一天（没有日期的
   旧条目先只在本周显示），普通条目按 `date` / `start_ts` 落到具体日期；点日格
   `show_week_for_date()` 以该周周一为锚点进入周表。周表只收 `date` 落在选中周的课程与
   定时约定（周表不再每周套同一张基底课表）；无日期 / 无星期的条目进入「待安排」。
   前后端职责刻意分开：判断与存储全在后端，日历只消费 `/api/schedule`。
12. **同格显示与聊天面板持久（v4.2.6，纯前端）**：日格只有两行，先列约定 / 事务、再列课程，
   满课日的会议不再被挤进「+N」；周表中与课程同格的约定改为课程块底部窄条（`compact`），
   仍可悬停展开完整信息。`PetView.set_chat_history()` 只做合并：空响应直接返回，
   非空历史按「角色 + 文本」计数去重，未落库的当前消息接在末尾；`_on_chat_opened`
   仍会拉一次历史，但不会再擦掉用户眼前的聊天。
13. **聊天上下文分流与圆形桌宠（v4.2.7，纯逻辑 / 前端）**：`agent_graph._prepare_chat`
   用 `_chat_about_go(text)` 规则分流——`mode=pet` 或非棋话题走 `prompts.life_context_block`
   （对话 / 长期记忆 / 时间 / 画像），明确聊棋才走原 `context_block`（盘面 + KataGo + 铁律）。
   `_speak_chat` 在 v4.2.7 固定 `think_mode=0`；v4.2.9 起由桌宠面板的
   `pet_chat_think_level`（0 无 / 1 低 / 2 中 / 3 强）决定档位与超时；棋评阶段仍用配置档位
   （默认 1 中等）。
   `PetView` 的桌宠容器改为正方形，`_circle_mask_shader()` 在 fragment 里按 UV 圆裁切、
   透明处补纸色圆底并画淡墨描边；`STRETCH_KEEP_ASPECT_CENTERED` 保证不拉伸变形。
14. **聊天速度与生成槽位（v4.2.8，后端 / LLM 客户端）**：`LLMClient._extra_for()` 按每次调用
   的 `think_mode` / `no_think` 重算扩展字段——快速档回到**基础** `llm_extra_body`
   （`enable_thinking:false`），不是简单删除思考键（删掉会回到服务端默认模板、继续思考）。
   情绪精修从 `_finalize_chat` 的 await 改为 `spawn_mood_refine()` 后台任务：下一句
   `chat()` 先 `cancel_background_llm()` 取消它，`_mood_llm_refine` 自身 6 秒超时；
   日程判断 `asyncio.wait_for(10s)`、聊天 `20s`、LLM 请求 `llm_timeout_sec=45` 硬上限。
   所有取消都经 `async with _gen_lock` 释放单槽位生成锁，超时按空回复走兜底台词。
15. **聊天日程事实与四档思考（v4.2.9）**：`agent_graph._prepare_chat` 的非棋话题分支先
   `_upcoming_schedule_text()`（`life.list_schedule` 走 to_thread，失败返回空串）取未来 48 小时
   `status=planned` 的条目，压成「今天 / 明天 / 后天 / 周X + 时刻 + 标题」注入
   `prompts.life_context_block` 的【近期真实日程 · 回答时以此为准，别编造】段——模型不再
   靠日期推算「明天有没有早八」。`PetView.append_chat()` 对紧邻同角色同文本直接 return
  （历史重建 `_chat_rebuilding` 时不触发），解决 DB 历史与 WS `message` 各追加一次；
  历史合并与空响应不清屏保持不变。桌宠面板 `OptionButton`（无 / 低 / 中 / 强）→
  `think_level_selected` → `AzureConfig.pet_chat_think_level` 持久化 + `/api/config` 推后端；
  `_chat_think_params()` 映射 (0,no_think) / (0,False) / (1,False) / (2,False)，
  `_chat_timeout_for_level()` 为 15 / 20 / 35 / 50 秒；棋评仍走全局 `llm_think_mode`。
16. **情绪 × 记忆 × 语言共作（v4.3.0，A/C/D/E/F）**：新增四个纯逻辑模块，存储与副作用
   留在原处——
   - `memory_semantics.py`（A/F）：三维 mood → 二维 `(valence, arousal)` 九格标签；
     召回排序 `语义 × 0.75 + 情绪相似 × 0.25`；`has_change_cue` 与 `day_key` 只做规则，
     不做 LLM 判断。`memories` 补列 `emo_v / emo_a / emo_tag / status / superseded_by /
     superseded_ts / superseded_reason`（旧库自动 ALTER）；`recall()` 只取 `status='active'`，
     `supersede(ids, by_id, reason)` 失效但不删除。
   - `persona.py`（C）：`emotion_language_note` 只在明显偏离基线时给出句长 / 问句 / 快慢提示，
     `chat_budget` 返回 340 / 400 / 440 / 460；`AzureAgent.emotion_language_note()` 并进
     `_extra_note()`，`chat_budget()` 由 `agent_graph._prepare_chat` 写入 `data["chat_budget"]`
     并供 `_speak_chat` 使用。基线附近两者都为空 / 400，提示词逐字符不变。
   - `recall_chain.py`（D）：链状态 `{topic, depth, max_depth, start_ts, last_ts, mood, ids}`；
     `should_start` 区分走神概率门与明确提旧事（短冷却、免概率），`should_continue`
     同时检查链长、20 分钟窗口、v/a 跳变、换话题与聊天最小间隔（90 秒）；
     `agent.idle_memory_hint()` 与新增 `agent.chat_recall_hint()` 共用同一份链状态，
     `prompts.recall_note()` 只把选中的一条旧事作为**可选**提示。
   - `schedule_facts.py`（E）：`time_ref` 认今天 / 明天 / 后天 / 周X / 下周X / M月D日 /
     早上 / 中午 / 下午 / 晚上 / 八点（含中文数字）；`select` 按时间窗挑条目，窗口内为空
     时明确给「没有安排」；`conflict` 只对否定式日程判断触发，`correction_prompt` 给模型事实、
     `correction_sentence` 给确定性兜底。`agent_graph` 保存 `schedule_rows/ref` 供出话后核对。
   - `memory_service.MemoryService`（F）：`remember_fact(tag='schedule', meta=...)` 写后调用
     `supersede_schedule_conflicts`（同一天 + 同标题）；取消日程（聊天语言 / 手动状态接口）
     调用 `supersede_schedule_item`（按 `meta.schedule_id`，旧库退化为标题 + 时刻文本匹配），
     并写一条 `tag='schedule:cancelled'` 的审计记忆。
17. **确定性时间归一化与本地 embedding（v4.3.1）**：
    - `schedule.py`：`_parse_date` 先认「下周X」（按当前周周一 + 7 + 星期索引），再认裸
      「周X / 今天 / 明天 / 后天 / M月D日」；`_parse_item` 优先使用 LLM 的 `relative_date`
      原话短语，`_day_part_of` 从原话 / `day_part` 识别早上 / 中午 / 下午 / 晚上，
      `_adjust_time_for_day_part` 把「8:00 + 晚上」补成 20:00。LLM 的绝对 `date` 只作兜底。
      提取提示词同步要求 `relative_date` / `day_part`，不再要求模型心算绝对日期。
    - `memory_semantics.state_emotion_weight`：`w = 0.25 + 0.20 × (|v-v0| + |a-a0|)/2`，
      上限 0.40；`blended_rank` 改为 `语义分 + affinity × w` 的**加性**偏置，保证语义差距
      > 0.40 时语义仍主导。
    - `memory_service`：`EmbedProvider` 统一「本地 GGUF / HTTP / 关键词」三态；
      本地模式用 `llama_cpp.Llama(embedding=True, n_gpu_layers=0)` 懒加载，L2 归一化、
      LRU 文本缓存、单模型调用锁、批量编码；模型指纹写进 `model_id`。
      `MemoryStore` 的 `vectors` 表补 `model` / `dim`，召回只取同指纹且同维度的向量；
      `backfill_vectors()` 在后台为旧记忆补齐当前模型向量；`memory_min_score` 过滤低余弦的
      语义无关旧事（关键词命中不受影响）。HTTP 模式保持 OpenAI 兼容 `/v1/embeddings` 兼容。
18. **玩家私人事实守卫（v4.3.3）**：`personal_facts.py` 是纯逻辑模块（不读库、不调模型）。
    - **证据只认玩家原话**：`collect_evidence` 收 `chat_history` 的 `role=user`、共享聊天流水的
      `user_text` 与当前这句；助手旧回复不进证据，避免「她上次说过，于是这次接着编」。
      问句（“我吃过了吗”）不算证据。
    - **三类判定**：餐次（早饭 / 午饭 / 晚饭 / 夜宵）、工作（下班 / 忙完 / 到家）、
      睡眠 / 身体（睡醒 / 感冒 / 不舒服）。只核对**动词之前**的主语，避免把句末反问
      「你呢」当成对玩家的断言；「我刚吃完」是 Azure 自己，不触发。
    - **reason**：`negative`（玩家刚说饿了 / 没吃 / 外卖退掉）优先于 `time`（当前时刻不在
      该餐次窗口，如 15:59 不是晚饭时间）优先于 `no_source`；时间只加权，不证明。
    - **出话后处理**：`agent_graph._fix_personal_claim` 在日程冲突核对之后调用；先让模型带
      一句事实核对提示重答（快速档），返回仍无依据或结构化 JSON 时用 `fallback_reply`
      确定性收口。`prompts.life_context_block` 另加【信息边界】软约束，但不依赖它兜底。

19. **记忆代谢与任务车道（v4.4.0）**：
    - **episode 巩固-结晶**：`memory._episode_salience()` 用「情绪峰值 × 0.55 + 轮数占比 × 0.30 +
      近因 × 0.15」算 0~1 的巩固分；`episodes.meta` 记录 `peak_charge / somatic_charge / salience`。
      收束时超过 `EPISODE_PROMOTE_SCORE=0.55` 写 `kind="episode_promoted"`，其余仍写普通
      `episode`；两者都保留，不删除。低巩固分记忆在召回时吃 `-0.05` 的加性保留惩罚。
    - **somatic_charge 体感标记**：`memory_semantics.somatic_charge()` 用编码时二维情绪离
      `(0.5, 0.5)` 的绝对距离算电荷；`blended_rank()` 变为「语义 + 情绪 × 动态权重 +
      电荷 × 0.10」。电荷权重上限 0.12，保证语义差距大时仍由语义主导。旧记忆没有
      `meta.somatic_charge` 时按 `emo_v / emo_a` 现算。
    - **任务车道**：新增纯标准库模块 `lanes.py`，`foreground` 覆盖 `AzureAgent.chat` 的整段
      生成，`persona` 覆盖情绪精修，`background` 覆盖 embedding 回填；只累计 count / total_ms /
      max_ms / last_ms，不排队、不改变执行顺序。`GET /api/lanes` 暴露只读快照。
    - **前端 A · 雾窗**：`PetView._build_chat` 改成「头像标题条 → 细线 → 聊天滚动区 → 状态 →
      雾色 dock」；消息行从「单气泡」变为「气泡 + 本地时间」，气泡圆角按 AI/玩家左右分角；
      思考档从 `OptionButton` 改为 4 个 `apply_seg_button` 分段按钮；`_layout` 在
      `cw < 210` 时收起预制音文字与“思考”标签、缩小按钮，保证极窄视口输入 / 发送不越界。

20. **强思考长超时与排程优先（v4.4.1）**：
    - `LLMClient._sync_long_chain()` 只在档位 2 使用，超时为 `max(llm_timeout_sec, 90)` 秒；
      档位 0/1 仍用普通链，快问快答不会被长超时拖慢；档位 3 的聊天同时关闭 token 流式，
      避免流式路径继续用普通链的 45 秒超时。
    - `_chat_timeout_for_level(3)` 提到 95 秒；实测本地 35B 强思考一次约 43~52 秒，原 45 秒
      请求超时会把整句变成「唔…思路断了」。
    - `main._capture_chat_schedule` 在判断前调用 `agent.cancel_background_llm()`：日程写入是
      用户能看见的结果，优先于后台情绪精修，避免单槽模型被小调用占住后静默漏记。
    - `schedule_chat.LLM_TIMEOUT_SEC` 从 10 秒放宽到 20 秒；实测空闲时约 3.4 秒完成，
      20 秒只作为忙时的安全余量。
    - 日程提取提示词要求「同一句话里有多个日期 / 时刻事项时分别输出」，并把
      “明天有 X 活动”与“我打算先去某处”一起列出；实测原话可同时得到 08:00 文创摊位
      与 09:50-11:25 心理团辅两条。
21. **测试数据清理与菜单视觉（v4.4.2）**：
    - `POST /api/testing/reset`：`MemoryStore.forget(all=True)` 清空 memories / vectors /
      chat_history / episodes；清空 `agent.st.chat_history`、回忆链与聊天序号；取消后台
      情绪任务与聊天排程任务；拒绝在 `busy` 时执行，避免旧回合写回清理后的库。
    - `LifeStore.reset_chat_state()`：删除 `kind in (chat/idle/peer/greet)` 的生命事件，
      把 `life_state`（精力 / 无聊 / 亲密 / 信任 / 掌控感 / 情绪 / 时间戳）重置为默认基线；
      不删除日程、课程、棋谱、画像。`agent.mood.reset()` 后强推一次 `mood` 事件。
    - 桌宠右键菜单：`PetMenuVeil` 改为全透明命中层（只负责点空白收起，不再压黑背景）；
      `TooltipPanel/TooltipLabel` 主题改为雾纸卡片，替代 Godot 默认黑底 tooltip。
    - “清理测试 / 退出桌宠”同一行，按钮第一次点击变为「再点一次确认」，4 秒内第二次点击
      才发请求；`PetView.clear_chat()` 强制清空面板（后端空历史本身不会清屏）。
22. **情绪方向 / 提速 / 隐式日程 / 周表（v4.5.0）**：
    - `persona.emotion_policy`：`(v, c, a)` 相对基线 `(0.58, 0.55, 0.30)` 的标准化偏离做
      softmax，得到 `ask / share / hold / push / quiet / neutral` 的相对压力；只有超过
      `_POLICY_MARGIN = 0.08` 的显著项才产出 `reply_direction_note`，问句预算
      `ceil(_ASK_MAX * excess.ask)`（最多 2）。基线时注段为空，提示词逐字符不变。
    - `agent._open_questions`：未答问题每轮按 `0.45 + 0.35 * ask` 衰减；换说法再问乘
      `_REASK_SATIATION = 0.5`；低于 `_REASK_FLOOR = 0.18` 自动移出，已答的当回合过滤。
    - 提速：点评语音用 `defer_speech=True` 丢后台合成，与 own_turn 的引擎分析 / 出话重叠；
      下一处 `_emit_line` 在发 `message` 之前 `_flush_pending_speech`，`player_move` 的
      `finally` 再 flush 一次；落子宣告改走 `no_think=True`（短宣告不需要推理预算，也不走流式）。
    - 前端 `SpeechPairing.should_wait_voice(sync, env, reveal)` 只在 `reveal` 或
      `has_pending()` 时为真；`turn_active` 仅用于 `release_stale`。
    - 日程：`schedule_chat.extract(..., context_text, candidates)` 带最近对话与
      `refine_candidates`；`refine_id` **只认候选列表里给模型看过的 id**（编造的 id 归零当新建）；
      `schedule._parse_item` 输出 `refine_id`，无日期写 `when_text="待定"`、`start_ts=0`；
      `life.upsert_schedule` 按 `refine_id` 原地细化，保留旧时间 / 状态 / `auto_planned`，
      且细化查询排除 `kind=course / period`，课程不会被聊天改写（宁可新建也不动课表）。
    - 周表（v4.5.2 已恢复原网格）：`PetView._build_timetable` 一度改为连续真实时间轴
      （默认 08:00–22:00，半小时 14px）、`_assign_lanes` 对同一天重叠的块贪心分栏；
      后来按用户反馈撤销，回到 7×12 节次网格。
23. **细化防误伤（v4.5.1）**：
    - `schedule_chat.extract` 的 `refine_id` 只认本轮 `refine_candidates` 里的 id
      （`candidates=[]` ⇒ 全部归零），模型编造的 id 当新建，不会改到别的日程。
    - `life.upsert_schedule` 的细化查询排除 `kind=course / period` 的行，课程表始终只读；
      目标查不到时退回普通插入。
    - 新增端到端用例：先记「有个活动 / 卖东西」两条待定占位 → 再补充「活动是参加心理课」，
      断言同一条 id 被细化、总数仍为 2、`start_ts` 仍为 0。
24. **周表恢复 + 清单紧凑（v4.5.2）**：
    - 周表回到 v4.4.2 的 7×12 节次网格（课程按起止节次占格、同格约定合并成「N 项约定」、
      与课程同格时画底部窄条）；`_item_minutes_range` / `_assign_lanes` 等真实时间轴代码撤销。
    - `PetView._build_agenda` 改为按天分组 + 单行：左侧 60px 时间列只留 `HH:MM` 或范围，
      标题 `clip_text + OVERRUN_TRIM_ELLIPSIS` 单行省略，分级只留一个短标签；
      优先级 / 地点 / 理由进悬停卡，已结束条目不显示完成 / 推迟按钮。
    - 这样表上方清单从「完整日期 + 分级 + 优先级 + 按钮 + 折行标题」的一堵字墙，
      变成按天分组的两三行短列表，周表重新回到面板可见区域。
25. **短回答 / 主动提问 / 短补充（v4.5.3）**：
    - `persona.answers_question`：问「什么 / 哪 / 怎么」的问句，≤6 字、含实际内容词、
      非反问的短回答（「手作」「心理课」「红色」）也算答过；纯是非问句仍只认明确的
      嗯 / 是 / 没有；反问 / 追问（「真的吗」「为什么」）不算。
    - `_finalize_idle` / `_finalize_peer` 把主动开口 / 窥屏时问过的问题交给
      `_update_open_questions`：下一轮聊天能自然接上，玩家答了就收，没答按压力衰减。
    - `schedule_chat.looks_schedulable(text, has_candidates)`：有可细化候选时，≤24 字的
      短补充（「心理课 / 参加心理课」）放行给抽取模型；没有候选时维持原闸门。
      只为「存在待定条目」的场景多一次后台抽取，不为普通闲聊加调用。
26. **资料扫描数据清洗（v4.5.4）**：
    - `peek/azure_files._ocr_is_rich`：OCR ≥80 字且含日期 / 时间 / 活动词时，`_image_text`
      不再调用 VLM；VLM API 失败也只对 OCR 贫瘠图启用 CPU 回退，避免整批卡 300 秒超时。
    - `_cell_parts` / `_clean_course_title` / `_merge_courses`：课程名归一全半角括号、
      去掉截图省略号与混入的教师姓氏残片（「体育足球（男孙)」+孙峰→「体育足球（男）」）；
      同日期 + 同节次 + 同名课程块合并并补齐教师 / 地点。
    - `schedule._event_from_text`：先 `"".join(lines)` 去换行重建整段；标题按
      「【公告标题】→ 日期与时间之间短句 → 日期前最后一句」，地点按
      「地点：/ 在…举行 / 到…参观」，只有「下午 / 晚上」时用 `_DAY_PART_WINDOW` 默认时段；
      已经过去的公告直接跳过。
    - `reconcile_source_dates`：按标题内容二元组找到最匹配的资料文件，用标题附近（或文件唯一）
      的明确日期覆盖 LLM 的误读；`collapse_group_items`：把「第一小组…第九小组」的分批到场
      时间合并回一条主活动，分段时间进备注。
    - `merge_event_fallback`：同日期 + 同事件（标题二元组重叠 ≥2，且时间相同或有一方缺失）时
      不重复添加，并把补抽多出的时间 / 地点 / 备注填进 LLM 条目；过长引文标题换回公告短标题。
    - `drop_past_events`：开始超过 2 小时且无截止时间的普通条目不入库；课程表条目照常保留。
27. **资料重扫补漏（v4.5.5）**：
    - `LifeStore.delete_schedule_source`：由 `source IN (...)` 改为「source LIKE 包含任一
      扫描文件名」，旧图留下的「a.jpg,b.jpg」合并来源行在重扫时也会清掉。
    - `schedule.drop_past_source_items`：规则抽取每个文件的公告标题与日期；
      源公告已过期时，按「条目最匹配的文件 + 标题二元组重叠 ≥2」挡掉 LLM 误算成下周的条目；
      文件匹配用 token 得分，避免同群另一条未来考试被「77期党校初级班」这类公共片段误伤。
28. **知识查证 + 窗口转场（v4.6.0）**：
    - `app/knowledge.py`：`need` / `query_of` / `parse_structured` / `render_note` 是纯函数；
      `DeepSeekWebClient` 先建 session 再 completion，`_extract_web_text` 兼容 SSE 增量 /
      累积全文与普通 JSON；`KnowledgeService.lookup_async` 把网页请求放线程、LLM 兜底留在
      当前事件循环（生成锁绑在循环上，不能在新线程里 `asyncio.run`）。
    - 写入：`MemoryService.remember_knowledge` → `memories(kind="knowledge", tag=topic_tag,
      meta=结构化条目)`；`supersede_knowledge` 让同话题旧条目失效（保留审计）。
    - 触发 / 注入：`main._start_chat_knowledge` 在 `/api/chat` 回包后起后台任务（与聊天排程
      共用 `chat_capture_tasks`，退出时一并取消）；`agent_graph._prepare_chat` 用
      `asyncio.to_thread(agent.knowledge_note, text)` 取注入正文，空串时 `life_context_block`
      输出逐字符不变。失败冷却 60 秒、成功冷却 `knowledge_lookup_cooldown_sec`。
    - 转场：`game/scripts/ui/ModeTransition.gd` 是 `CanvasLayer` 纸面覆盖层；
      `PetShell._launch_game` 先 `cover()`、等 0.35 秒再最小化，并在最小化前复核
      「这一局还在跑」，避免快速退出把桌宠留在最小化；`Main` 在 `_from_pet` 时第一帧
      `cover_now()`，棋盘 / 侧栏建好就 `reveal()`；`Launcher` 用 `--pet-x/y` 选屏，
      `Main._enter_game_window` 对 `--from-pet` 不再按当前屏幕重新居中。
29. **基础审美与长期偏好（v4.6.1）**：
    - `app/aesthetics.py`：`BASELINE` 八维（情绪 / 笔触 / 结构 / 温柔 / 叙事 / 安静 /
      新奇 / 热闹），`KNOWN_TAGS` 只用于认作品、不用于写死答案；`merge_user_evidence`
      把玩家明确喜欢 / 不喜欢 / 提过的作品记成 `owner="user"`，**不改 Azure 轴线**；
      `learn_from_reply` 只从 Azure 自己的明确好恶学习，按 `LEARN_RATE` 微调并写
      `owner="azure"` 条目；同一判断重复出现不重复学习 / 不写库。
    - 提示词：`agent.aesthetic_note()` 生成「你的审美」段，仅在非棋闲聊时追加到系统消息；
      偏好题额外要求「先说标准、再举例，不用热度 / 销量作理由，没接触过就直说，网页资料也要
      先过自己的审美」，并把玩家已说过的偏好列出来、要求接着说不反问。
    - 回答检查：`agent_graph._guard_aesthetic_reply` 对偏好题调用
      `aesthetics.needs_taste_retry`；只报热门名 / 作品名或没有审美词的极短回答，给模型一次
      10 秒短重答；仍不合格用 `taste_fallback`（只讲标准、不硬选作品）。玩家已说过偏好时，
      `strip_echo_question` 删掉句尾「你呢 / 你最喜欢哪个」这类空洞反问，真正的新问题不动。
    - 落盘：`Agent._learn_and_save_aesthetics` 在聊天 finalize 里 `await asyncio.to_thread`
      写 `profile.db` 的 `persona` 表 `aesthetic` 键；`load_persona` 启动恢复；只有当判断真的
      变化时才写（普通聊天不会因为扫历史而每轮写库）。任何故障只打日志，聊天照常。
    - 关闭：`aesthetic_enabled=false` 或 `persona_enabled=false` ⇒ 提示词不加段、不学习、
      不清理反问；既有 prompt golden 不受影响（审美段只在聊天系统消息里，且为空时逐字符不变）。
30. **考试复习规划与关联挖掘（v4.7.0）**：
    - `app/exam_plan.py`：`is_exam` 只认标题 / 备注里的考试词（课程表不算）；`scope_text` /
      `scope_parts` 从备注读范围；`build_plan` 用 `auto_plan.free_slots`（与自动排班同一套
      日内窗口 / 缓冲 / 训练留白）选未来空闲段，避开已有条目，按可用日期均匀取点、
      近考试更密，单次默认 50 分钟、最多 12 次（配置默认 6）；长空档优先 18:00 后。
    - 属性：规划条目 `owner="azure"` + `plan_group="exam:<id>"`；`auto_plan.classify_item`
      对这类条目返回 `locked`（后续重排不移动）；`LifeStore.has_plan_group` 防止重复生成，
      取消后不自动重建；`cancel_plan` 整组置 cancelled（保留审计）。
    - 范围：`main._run_exam_plans` 生成后把未读到的规划放进 `app.state.exam_plan_pending`；
      `_capture_plan_scope` 在下一轮聊天只处理一次，识别「范围 / 考点 / 单元 / Unit / 语法…」
      就 `update_plan_notes`，不识别也清掉，不反复追问。
    - `app/association.py`：纯标准库 FP-Growth（`mine` / `patterns`），每轮聊天用
      `tokens_from_text` 抽日常元素（词表 + ASCII 词），写入 `memory.db.memory_assoc_turns`；
      每 6 轮重挖一次（最近 200 轮），结果存 `memory_assoc_patterns`，支持度 ≥3、
      置信度 ≥0.65、提升度 ≥1.05、上限 12；`MemoryService.association_note` 只匹配当前话里
      出现过的元素，提示词明确「只是常见搭配，不是事实」。日程侧按「同一天出现的类别」
      挖到 `life.db.schedule_assoc`，`auto_plan.plan(assoc_bonus=…)` 只加很小的排序分；
      原始 / 结果表都有限量，失败只打日志。

未采用（缺少数据源或收益不足）：数字孪生 / Pareto 预演、手机行为信号触发、夜间消息 / 邮件事实抽取。

### 6.11 记忆系统：情景、情绪与检索打分（v5.1.7）

记忆分两层，互不替代：

| 层 | 文件 | 作用 |
| --- | --- | --- |
| 旧扁平记忆 | `backend/data/memory.db` | 早期的「一句话事实」；仍参与召回，但降为补充材料 |
| 情景记忆 | `backend/data/elements.db` | 每轮对话的不可改写情景 + 元素 + 话题簇 + 情绪簇 + 实体图 |

**数据结构**（`element_memory.py`）：

- `episodes`：一条情景 = 一次完整回合的摘要（`玩家：…；助手：…`），写入后**不可改写**；
  `source_hash` 唯一索引让完全重复的回合 NOOP；`status` 为 `active` / `dormant`。
- `episode_elements`：从回合里抽出的元素（玩家优先，最多 6 条），各带 `kind`、情绪
  `valence/arousal`、`importance`、关键词。
- `clusters` + `cluster_members`：**只做索引**。相似情景共享一个簇，但正文永不合并——
  这是「借书」和「火锅」不会串成一段的根本原因。
- `emotion_links` + `episodes.emo_cluster`：情绪相近的轻量链接 / 簇号。
- `entities` + `episode_entities`：情景 → 实体边，供检索第 ② 步游走；启动时会给没有边的
  旧情景补边（最多 500 条，失败只打日志）。

#### 6.11.1 检索四步（怎么想起来）

以玩家说「今天面试，外面还下着雨」为例：

1. **向量召回**：查询 → embedding（默认本地 `qwen3-Embedding` GGUF，1024 维；也可在
   `embed_base_url` / `embed_model` 配任意 OpenAI 兼容服务，如 bge-m3）。候选池是
   「最近 200 条 active 情景 + 相似话题簇成员」，按余弦 / 关键词重合取最接近的 **前 20 条**
   （`VECTOR_TOP=20`）。embedding 不可用时自动退化为关键词，不影响出话。
2. **图谱游走**：以 20 条为种子，沿 `episode → entity → episode` 做 BFS，最多 **4 步**
   （`GRAPH_MAX_DEPTH=4`）、最多补 **30 个事件节点**（`ENTITY_GRAPH_MAX=30`）。
   只有出现在 ≥2 条情景里的实体才当桥；助手名（`kind='person'`）与出现在
   `max(10, 总数×25%)` 条以上情景的「枢纽实体」不展开，避免全库互相连通。
3. **过滤与打分**：只保留 `status='active'` 的事件节点，按下列公式排序：

   ```text
   rel   = 0.90 × 语义/关键词相似度 + 0.10 × 情绪一致度
   得分  = 0.65 × rel + 0.20 × 新鲜度 + 0.15 × 重要性
   ```

   - 情绪一致度 = `1 - (|Δvalence| + |Δarousal|) / 2`；情绪**不单独占权重**，只并入相关项。
   - 新鲜度：前 7 天 `1.0`，之后 `e^(-(天数-7)/30)`。
   - 重要性：日常 0.40；偏好 / 计划 0.60；强情绪 0.62；承诺、面试、考试、截止等提到 ≥0.85。
   - 门槛 `RECALL_MIN_SCORE=0.46`；不相关的情景（例如问天气）直接不返回。
4. **注入上下文**：取得分最高的 **5 条**，每条写成 `- 21天前：摘要（≤80 字）`，
   总预算 520 字，以系统提示词口吻放进对话上下文，并明确「只是参考；不要主动说
   『我记得 / 根据记忆』，只在自然相关时带一句，最多一条」。旧扁平记忆只在事件块存在时
   保留 ≤2 条 / 160 字，标为「长期印象 · 更早的概括」。

注入在 `agent_graph._prepare_chat` 的 `lt` 里完成（`MemoryService.recall_for`）；
事件记忆与情绪链已合并去重，**不会重复注入**。整条链路 fail-open：embedding、图谱、
打分任一环节异常都只少召回，不阻塞回合。

#### 6.11.2 情绪与记忆的互作

- **轻量聚类**：只用最近 120 条情景的二维情绪矩阵跑 DBSCAN（纯 Python O(n²)，
  `eps=0.10`、`min_samples=2`，每 4 条重算）。允许噪声，不强行把所有记忆分完。
- **情景情绪** = 元素自带情绪 70% + 对话心情 30%：玩家明确说出的「难过 / 开心」是主信号，
  助手全局心情只做底色，避免情绪惯性把相反情绪抹平。
- **情绪链**：种子所在簇优先取同簇同伴；种子是噪声时才退回 `emotion_links` 近邻，
  不跨簇串联。
- **语言欲望四层**（`chat_desire.py`，规则路由、零 LLM）：留白层 → 当前话题层 →
  当天情绪层 → 相关记忆层；输出「这一轮的分寸」并给出 120~260 字预算。极端情绪
  （强度 ≥0.75 且 valence/arousal 触顶或触底）允许短暂抢话题；好奇度低（c≤0.40）问句预算
  归零、c≤0.55 最多 1 个问句，避免连续追问。

#### 6.11.3 遗忘（Dream 维护）

`main._schedule_reminder_loop` 每 6 小时调用一次 `MemoryService.maintain`：

- `retention = importance × freshness`；低于 `0.20` 的情景标记 `dormant`；
- 同时清掉它的簇成员关系与情绪链接，并重算 `clusters.episode_count`；
- **不做物理删除**：休眠情景仍可审计，也不会把玩家说过的事彻底抹掉。

#### 6.11.4 参考方法与本项目落地

| 参考 | 借鉴点 | 本项目落地 / 差异 |
| --- | --- | --- |
| MaiBot（情景记忆 / 记忆簇） | 情景不可改写、簇只做索引 | 同一原则；本项目用规则抽元素，不引入 LLM 事件抽取，写入零额外调用 |
| Generative Agents（Park et al., 2023） | recency / importance / relevance 加权召回 | 采用同构三因子，权重按本场景调成 0.65 / 0.20 / 0.15；recency 用 7 天宽限 + 30 天指数衰减 |
| Mem0（2025） | 向量 + 图混合检索、增量记忆 | 借鉴混合召回；保持单文件 SQLite、无外部服务，图谱只做 4 步 / 30 节点轻量游走 |
| A-MEM（2025） | Zettelkasten 式链接与记忆演化 | 只借链接思想；情景正文**不演化、不改写**，相似内容共享簇 |
| Graphiti / Zep（2025） | 时序知识图谱、多跳检索 | 用 episode-entity 二部图替代完整时序 KG；牺牲部分推理能力换零依赖与低延迟 |
| MemoryBank | 遗忘曲线 | 前 7 天不衰减、之后指数衰减；低留存只休眠不删除 |
| DBSCAN（Ester et al., 1996） | 密度聚类、允许噪声 | 只对 120 条二维情绪点做轻聚类，纯 Python 实现，不引入 sklearn |
| DST / MoE 路由 | 按状态选择「这一轮说什么」 | 四层语言欲望用规则路由，不做模型路由，避免多一次 LLM 调用 |

#### 6.11.5 验证

- `backend/tests` 全量 **1400 passed / 408 subtests**，其中 `test_element_memory.py` 覆盖
  去重、簇索引、主题隔离、DBSCAN、情绪链、重要性分档、新鲜度、实体抽取、图谱游走、
  枢纽实体排除、旧库补边、相对时间与 5 条注入。
- 实机（Azure，2026-11-09）：问「你还记得我借的那本书吗？今天面试，外面还下着雨」，
  注入 5 条（含「今天：今天去图书馆借了一本《有机化学》…」），回复自然带出
  「那本厚厚的大部头」并接住面试 / 下雨；只问天气类问题时为空注入，不编造旧事。

### 6.12 深海科考桌游（v5.2.0）

第二个娱乐功能：桌宠右键侧栏 →「深海科考」，邀请 1~3 位助手组成 2~4 人局，
玩家可选科考队 / 海盗团；从哪位助手开启都可以邀请另外两位。

**窗口（v5.3.2）**：Godot 默认 `display/window/subwindows/embed_subwindows=true`，
会把 1500×920 的桌游 `Window` 嵌进 240×280 的桌宠窗口并裁成左上角。项目已改为
`display/window/subwindows/embed_subwindows=false`：桌游与语音询问窗都是独立原生窗口，
按屏幕可用区居中；打开桌游时隐藏桌宠视图，关闭后恢复。v5.3.2 exe 实机（Snowink）
窗口 1516×959，大厅 / 棋盘 / 侧栏完整显示。

**页面结构（v5.3.6）**：完整移植原项目 `AreaView` / `InfoBar` / `ActionBar` /
`TelemetryPanel` / `PublicLedger` / `LogWindow` / `CardDetail`，只替换为纸感配色：
上（玩家 0）/ 右（玩家 1）/ 下（玩家 2）/ 左（玩家 3）四条个人牌区围绕棋盘；
顶部任务条显示阶段、回合、任务与双阵营完成度；棋盘下侧当前行动条；底部指挥台
包含船员读数、指挥区、分组行动按钮与「日志 / DEBUG」；右下角常驻公开读数；
右侧遥测台旁边新增「队伍频道」聊天区。原项目组件脚本位于
`game/scripts/minigame/ui/`，`ui_theme.gd` 只改了色板，组件布局与交互保持原样。

**潜艇名与行动动画（v5.3.6）**：新增 `ui/board_actors.gd`（`BoardActors`），作为棋盘
上方的透明表现层，不改规则：

- 每艘潜艇按玩家色绘制，艇下常显「坐标 · 玩家名」；同格多人合成一条标签并横向错开，
  避免起始海角两艘潜艇的名字重叠；
- 移动时潜艇缓动滑行并留下尾迹；海表↔棋盘、出舱/收舱冒气泡；掠夺/干扰/布雷/道具/
  得分/取样有一次性的脉冲、菱形标记或浮字；当前行动者外圈呼吸；
- 棋盘抬头右侧显示「轮到 X」「Azure 潜航 → 透光层 R2·C6」等行动浮字；格子有潜艇时
  让出中心文字，坐标并入潜艇名条，避免两层字叠在一起；
- 无潜艇的格子仍显示层名与坐标；水雷/检查点画成右上角小菱形。

**自由组队（v5.3.6）**：大厅第②段改成「你 + 三位助手」四张组队卡，每人可在
科考 / 海盗之间换边，未邀请的助手显示为灰条；支持 1v3 / 2v2 / 3v1，但每边至少 1 人
（会让一边清空的换边会被撤销并提示）。`GameState._init` 新增可选 `seat_factions`：
按座位顺序直接接收每人的阵营，合法且双方都有人时采用，否则回退到 `Rules.SEATING`；
`human_faction` 仍保留为旧入口的座位旋转。引擎自检覆盖 1v3 / 3v1 / 非法全同阵营回退。

**四阶段台词兜底（v5.3.7 / v5.3.8）**：AI 不再因为 LLM 超时 / 空回 / 碎片而整局不说话。
新增 `board_game_talk.gd`（`BoardGameTalk`），按「行动前 / 行动中 / 行动后 / 空闲 /
被点名」准备本地短句，并按助手、行动类型和上一句轮换：

- 行动前：`_run_ai_turn` 进入 AI 回合先补一句「轮到我，我先看看局面」；
- 行动中：decide 返回的 `line` 为空或被复读过滤时，按 `act.kind` 补一句
  （出舱 / 收舱 / 掠夺 / 干扰 / 布雷 / 换艇 / 道具 / 移动…）；
- 行动后：仍没有说话时补一句「嗯，继续」；得分 / 取样事件另有「分数到手」
  「样本到手」的短反应；
- 空闲：安静 12 秒后，每 18~32 秒由未刚说过话的助手主动开口；
- 被点名：`@` 立刻用本地句接住（不再等 16 秒 HTTP 超时），本地句写不进去才回退后端。
  普通问句若无回应者也会强制选一位；后端 `say` 的超时从 16 秒降到 9 秒，失败即本地补位。

**局面问答（v5.3.8）**：玩家问「我在哪 / 下一步怎么走 / 任务是什么 / 还剩多少氧 / 谁和谁
一队」时，`BoardGameTalk.answer()` 直接读 GameState 回答：位置读 `pos` / `outside_pos_text`，
资源读 AP / O2，推荐动作读 `BoardGameBrain.recommended()`，任务读 `task_info()` /
`task_text()`。这类问题由 `BoardGameTalk.answer()` 算出事实，v5.3.9 起把事实块交给
LLM 用自己的话回答，LLM 失败/答偏才回退事实原句；`looks_like_question()` 同时用于强制选一位
回应者。问句或 `@` 点名时只让该答的人答，第三人不再插一句无关的 idle 台词。

**群聊上下文与串行队列（v5.3.9）**：参考 MaiBot 的群聊处理，解决「多人同时回复、
答非所问、日志错位」：

- 玩家消息进入 `_chat_queue` 串行队列，一次只处理一条；处理中再发消息只保留最新一条
  待回复，避免多条 async 回复交错。空闲/行动台词在聊天处理中让位。
- `_send_chat` 在消息入队时抓一份 `chat.recent(12)` 快照；`_ask_say` 把快照作为
  `recent` 传给后端，后端 prompt 明确「从旧到新，最后一条是玩家刚发的」。
- 后端 `build_say_messages()` 新增【最近行动】与【可直接引用的事实】块，并注入
  「玩家点名了你，必须先直接回答」；要求 LLM 用自己的话转述事实、不要编造地点、
  不要复述别人。位置类回复必须包含事实块里的坐标，否则客户端回退本地精确回答。
- 回复者选择：`@`/名字必答且只让被点名者答；普通消息最多 1 人；问句强制 1 人；
  问句/点名不再触发第三人 reactor。这样一条玩家消息最多对应一条助手回复。
- 当前本地 LLM 偶发空回复（`finish_reason=stop`、completion_tokens=1，与提示词无关）
  时，本地事实回答兜底，问答仍然准确；LLM 恢复后自动改用它自己的措辞。

**回复轮换与朋友语气（v5.4.0）**：解决「B 助手一直不回复、三位说话像客服」：

- `BoardGameChat` 记录每位助手的 `_spoke_at`；普通消息也保证有一位接话，并按「最久没
  说话」轮换（30% 概率让第二久没说话的人接），`mark_spoke` 在同一毫秒内也保持严格递增。
  `@`/名字仍只让被点名者答，冷却只挡频繁刷屏，不再让 Bordeaux 一晚上插不上嘴。
- 意图识别从「含『哪』就算位置」收紧为 `BoardGameTalk.intent()`：`在哪 / 哪里 / 位置 /
  坐标 / 哪层` 才是位置题；`谁会赢 / 哪个阵营会赢` 是看法题，`answer()` 返回空事实块，
  由 LLM 或本地 `opinion()` 说态度，避免把坐标塞进意见回答后又被 LLM 复述。
- 本地台词改成朋友口吻：`IDLE` / `REPLY` 重写，新增 `TEASE`（互损、搭话）与 `OPINION`
  （胜负态度）；互损句里的 `%s` 会替换成场上另一位助手的名字，缺席者不会出现。
  `_handle_player_chat` 在回复后按 12% / 32% 概率让另一位接一句互损，旁白不抢主回复。
- 后端 `_system()` 增加三位助手的语气说明（Azure 稳、Bordeaux 好胜、Snowink 温和直白），
  明令禁止「我建议 / 我的判断 / 根据当前局面 / 有人吗 / 我这边还行」等客服腔，允许
  轻轻互损但不骂人、不贬低游戏；`build_say_messages()` 收到 `intent=win` 时要求只谈态度、
  不报坐标，并强调先回应【触发】的最后一句，群聊上下文只用来接语气。
- `BoardGameChat.add()` 增加跨助手同开头去重（前 6 个有效字相同即丢弃），修掉截图里
  两位助手同时说「人齐了，开局吧」的复读。
- v5.4.1：Snowink 不参与互损。她的 `IDLE / REPLY / TEASE / OPINION` 本地句改成温和、
  直白的短句，去掉「鱼都跑了」「答案在海上」「我只是路过」这类比喻与损人表达；
  后端人设改为「温和、安静、慢半拍；说话直白不绕弯，不拿别人开玩笑」。
- v5.4.2：队友接话走「关系 + 上下文」，不做关键词检测。`BoardGameView._same_faction_mate()`
  找同阵营、最久没说话的队友；`_maybe_banter()` 把队友刚说的原句交给后端，
  `intent=teammate` 让 LLM 自己判断是不是泄气 / 捧对手，再决定打气、反驳或普通搭话。
  本地 `TEAMMATE` 句只做不会误伤的兜底。`boardgame._touch_mood()` 让桌游台词也推进
  情绪线：队友接话小幅正向，提问 / 闲聊沿用 `chat_question` / `chat_normal`，下一次发言
  的 `_mood_note` 会反映变化。同时移除「绝对不要」式禁词清单，改成朋友口吻的行为描述。
- v5.5.0：聊天更像 QQ 群。
  · `BoardGameChat.add()` 支持 `reply_to`，消息里保存被引用的原句；聊天气泡先画一行
    浅色「回复 你：…」，`recent()` 也带引用信息，后续 LLM 能看出谁在回谁。
  · `_handle_player_chat()` 改为按顺序处理 1~2 位回应者：@/名字必回，普通消息至少一位，
    问句/长句 55% 概率多一位；全在冷却时让最久没说话的那位在 2.5 秒后接住。
  · 被 @ 的助手答完后，`_continue_thought()` 再请她「接着你刚才那句…往下想一句」，
    `intent=continue` 让模型明确知道自己刚说了什么、干了什么，不重复原句。
  · 减少格式化台词：AI 回合不再固定报「轮到我」，LLM 的 decide 台词不再按 15% 丢弃；
    主动开话题改为先让 LLM 说，失败才用本地句。
- v5.5.1：修截图里的两个细节。
  · 「和我同阵营你想说什么」不再塞阵营名单事实（名单已在 `state_summary` 里），
    交给 LLM 自己回应关系，避免答成「科考队 你、Snowink；海盗团 …」；
    `intent=team` 新增提示：先回应队友，再说感受或打算，不要念名单、不要转去说别人位置。
  · 引用行改为「Snowink 回复 你：…」，带上回复者名字，避免看起来像系统消息。
- v5.5.2：同阵营兜底按真实人数说话。`BoardGameTalk.team_reply()` 统计同阵营 / 对面人数：
  对面 ≥2 时用「他们 / 海盗团」统称，只有 1 人时才点名；LLM 失败时
  `_speak_local("reply", p, "team")` 走这条，不再出现「只面对 Bordeaux」却漏掉 Azure 的句子。
  后端 `intent=team` 也要求对手不止一人时用统称，不点单人。
- v6.0.0：同阵营回答再收一层口语：`intent=team` 要求「说感受或具体打算，不把人说成
  『人手 / 资源 / 战斗力』」；新增 `affinity_note()` 与 `intent=jealous`——好感 ≥0.65 才允许
  轻轻吃醋，低好感只听着、不比较；`/api/boardgame/say` 从 `agent._life_fields()` 注入
  `affinity` / `trust`，玩家问关系 / 提到别人 / 问输赢时记一次 `boardgame` 好感事件。
- v6.0.1：群聊提示词拆成「全局局势 / 聊天区聊天链 / 自己的聊天链 / 真实行动链」四块。
  `BoardGameBrain.table_summary()` 从说话者视角列出所有人；`BoardGameView._action_history`
  只记 `apply` 成功的行动；`build_say_messages` / `build_decide_messages` 都带自己的
  聊天链与行动链，并明确「行动链是唯一事实来源」；客户端丢弃「我刚…」但行动链里
  没有的台词，decide 台词在行动发生前禁止过去时。
- v6.0.2：修 `scripts/minigame/ui/telemetry_panel.gd` 开头两个 UTF-8 BOM 导致的
  `Could not parse global class "TelemetryPanel"`；同时把真实对话实测暴露的问题收口：
  宽松 JSON 解析（模型把 key 拆成换行也能恢复台词）、「你是不是…」类行动指控必须按
  行动链否认、位置以全局局势里标「（你）」的行为准、吃醋禁止用「我先走了 / 回舱了」逃避。
- v6.0.3：玩家 @ 的消息改为队首优先且不会被普通消息挤掉（`BoardGameView._enqueue_chat`，
  队列满时只丢最旧的普通消息）；同时按「少兜底、少通用回复」收口聊天层：
  `_handle_player_chat` / 主动开话题 / 队友接话 / 互损全部只认 LLM 原话，
  生成失败就安静，不再用预制句补位；被 @ 失败时只重试一次，仍失败也不换行动句。
  `BoardGameTalk` 删除 `REPLY / TEASE / IDLE / TEAMMATE / OPINION` 等聊天池
  （包括「我走这边」），只保留与真实行动类型绑定的行动台词和局面事实问答；
  `build_say_messages` 的被点名提示同步要求先回应玩家、禁止行动句或敷衍句。
- v6.0.4：修「@Snowink 没回复」：客户端 `/say` 超时从 9 秒提到 20 秒（后端自身
  上限是记忆 2 秒 + 生成 15 秒，旧值会先超时丢掉已经生成好的台词）；
  `_ask_say` 改用处理时的最新聊天上下文而不是入队快照；`valid_line` / `is_meaningful`
  放行「我在 / 在呢 / 听着」等自然短句，并允许 3 字短句，避免 Snowink 的短回答
  被当成碎片过滤；@ 仍保留一次重试，失败会打印原因便于排查。
- v6.0.5：API 版全链路 + 优化 / 修 bug（本地版 `game/config.json` + `dev_local.ps1` 保持不变）：
  - 新增 `game/config.api.json` + `dev_api.ps1`：LLM / TTS / 窥屏 VLM 全部走 OpenAI 兼容云端 API；
    embedding 与 OCR 按用户要求保留本地（硬件压力小；也可切 `embed_mode=http` / `ocr_mode=api`）。
  - 修 `backend/app/config.py` 从未读取 `vlm_*` 字段的 bug（资料扫描永远误判为本机自启 VLM）；
    补齐 `vlm_api_key` / `vlm_api_model` / `vlm_local_fallback` / `ocr_mode` / `vlm_timeout_sec`，
    并为 LLM / embedding / TTS / 阿里云 / VLM / KataGo 的地址、模型、Key 增加 `AZURE_*` 环境变量覆盖。
  - `peek/azure_peek.py` / `peek/azure_files.py`：云端 VLM 支持 `--vlm-key`（Bearer）与 `--vlm-model`；
    新增 `--ocr-mode {local,api,off}`（api = 云端 VLM 读屏文字）与 `--no-local-fallback`（API 版不碰本地 CPU 模型）；
    云端 VLM 跳过本地 `/models` 预热等待。
  - 客户端 `AzureConfig.gd` 读取 `AZURE_GAME_CONFIG`；`Main.gd` 设置面板新增 VLM API Key / 模型 id；
    `Main/PetShell` 给窥屏子进程透传新参数；健康检查对云端 LLM 改为带 Key 的轻量 `GET /models`。
  - `memory_service` 的 HTTP embedding 提供 `embed_documents` 批量入口，云端 embedding 不再逐条往返。
  - 文档：`docs/API_MODE.md`、`docs/IMPLEMENTATION_METHODS.md`（全项目实现方法清单 + 创新标注）。
  - 测试：新增 `backend/tests/test_api_mode.py`；后端与前端（25 个 Godot 测试脚本）全过。

**群聊降噪（v5.3.4 / v5.3.6）**：回应基线 0.34→0.18、冷却 10→18 秒、最多 3→2 人、
助手互接话 0.32→0.12；v5.3.7 起主动开话题改为安静 12 秒后 18~32 秒一次；
刚说过的那位下一轮先歇（玩家点名除外）。`BoardGameChat.add()` 对同一助手的完全重复 /
前十字重复直接丢弃；v5.3.6 增加 `is_meaningful()`：故障兜底句（「脑子有点转不过来」/
「调用出错」）、单字碎片（「棋」「这」）、两字碎片（「还是」）与纯标点一律不显示，
只放行「嗯 / 有意思 / 不知道」等短反应。后端 `parse_say()` 丢弃半截 JSON，
`say()` 用同一套 `valid_line()` 再挡一次；实测截图里的复读 / 碎片不再出现。

**回合卡死守卫（v5.3.3）**：海表↔棋盘的上浮下潜不耗 AP，模型若反复选免费移动，
回合会永远不结束（实测 Bordeaux 连续返回免费移动后卡住）。`_run_ai_turn` 现在统计
同一行动者的连续行动次数与连续免费动作次数：`same_count >= 8` 或 `free_streak >= 3`
时强制 `act_end_turn()`；候选为空时也会先答题再结束回合，避免白循环。`same_count` /
`free_streak` 的判定抽成 `BoardGameView.needs_force_end_turn()`，有 headless 断言。

**规则引擎（移植，不改规则）**：`game/scripts/minigame/engine/`

| 文件 | 作用 |
| --- | --- |
| `rules.gd` | 常量、37 种生物、事件 / 答题 / 道具 / 任务 / 潜艇 / 人物数据 |
| `map_model.gd` | 10×6 对角层棋盘、礁石、隧道、海表、邻接与可达 |
| `game_state.gd` | 对局状态机：阶段 / 回合 / AP / 氧 / 牌区 / 分析轨 / 计分 / 动作 API |
| `ai.gd` | 原版启发式 AI（保留作参考；桌游用 `BoardGameBrain` 的候选层） |

四个脚本都是 `RefCounted`、零 UI 依赖，可被 headless 直接驱动。`GameState._init` 增加
可选 `human_faction`：只旋转座位顺序，让 0 号位落在玩家选择的阵营，双方人数不变；
v5.3.6 再增加可选 `seat_factions`（按座位顺序给出每人阵营，供大厅自由组队 1v3 / 3v1）。

**参考层**：`board_game_brain.gd`

- `state_summary()` 把局面压成中文摘要（阶段 / 任务 / AP / 氧 / 载位 / 随身 / 分析轨 / 对手）；
- `candidates()` 枚举当前合法行动（移动、出舱、舱外走位、收舱、掠夺、干扰、标记、换艇、
  道具、答题、结束回合），每条带建议分与理由；
- `apply()` 统一分发到 `GameState` 的动作方法；候选按分数降序，1 号即「脚本推荐解」。

**助手回合**：`board_game_view.gd`

- 轮到助手：先显示「X 正在想…」，按人设等 1.4~3.8 秒（Bordeaux 快、Snowink 慢）；
- 把局面 + 候选 + 最近群聊 POST 到该助手后端的 `/api/boardgame/decide`；
- 后端只返回候选下标与一句台词；LLM 超时 / 坏 JSON / 服务不在 → 回退 1 号推荐解，
  对局继续，不会卡死；
- **情绪决策（v5.3.0）**：后端把三维情绪翻译成决策倾向（好奇→探索、低落→保守、
  精神足→敢抢），按「脚本建议分 + 行动类型偏好」重排候选；LLM 不可用时按这个排序回退，
  情绪越强越可能小概率选次优（偏航上限 0.6 分）；响应里的 `delay` 用于微调回合节奏；
- 玩家回合：点棋盘高亮格移动，底部按钮做出舱 / 收舱 / 掠夺 / 干扰 / 标记 / 道具 / 结束回合；
  答题卡弹窗二选一。

**自由聊天室（v5.3.0）**：`board_game_chat.gd`

- 回应基线从 0.18 提到 0.34，最多 3 人同时接话，冷却 10 秒；@ 仍必答；
- 助手之间接话概率 0.32；安静 18~32 秒后随机一位主动开话题；阶段结束会请一位助手
  说感受；
- 群聊台词会召回该助手自己的长期记忆（`_long_term`，2 秒封顶），并明确「这是自由聊天室，
  不是正式发言」；
- 一局结束调用 `/api/boardgame/finish`，把结果写进每位受邀助手自己的记忆（`mode=boardgame`）。

**阵营对抗（v5.3.1）**

- 大厅新增阵营预览：按 `Rules.SEATING` 算出「你 / 队友 / 对手」再开局；
- 每次 decide / say 都带 `faction` / `faction_name` / `role` / `players`；后端
  `faction_note()` 明确写出「你是哪边、队友是谁、对手是谁」，并提示「可以争、可以嘴硬、
  可以试探合作，但这是桌游，别上升为人身攻击」；
- 回退排序加入阵营偏好：科考偏「回舱 / 出舱」，海盗偏「掠夺 / 干扰 / 布雷」；
- 对局结束的 `finish()` 走 `MemoryService.remember_boardgame()`：写一条**独立情景事件**
  （`force=True` + `min_importance=0.78`，不进聊天流水 / 聊天历史），摘要形如
  「和玩家、朋友玩了一局《深海科考》，我是海盗团·船长：……」。三名助手分别写入
  自己的 `elements.db`，实机验证 episode importance = 0.78。

**后端**：`backend/app/boardgame.py`

- `decide()`：人设（`prompts.system_prompt`）+ 局面 + 候选 + 情绪倾向 → 只选下标；
  `think_mode=0`、140 token、12 秒超时；返回 `delay` 给客户端微调节奏；
- `say()`：局面 + 最近聊天 + 触发者 + 相关旧事 → 一句 ≤40 字台词；120 token、15 秒超时；
- `finish()`：一局结束把结果写进当前助手自己的记忆（失败只打日志）；
- 解析容错：JSON → `choice/index/action` → 正则数字 → 情绪排序回退；台词剥掉 `[[...]]` / 标签；
- 端点在 `main.py`：`GET /api/boardgame/health`、`POST /api/boardgame/decide`、
  `POST /api/boardgame/say`、`POST /api/boardgame/finish`；不保存会话，规则状态始终在客户端。

**验证**：`game/tests/test_board_game.gd` 25 项（阵营旋转、候选排序、摘要、1200 步连续对局、
回合卡死守卫、群聊 @ / 冷却 / 复读过滤 / 两轮聊天流程 / 降噪后的自由聊天基线）；
`backend/tests/test_boardgame.py` 25 项（解析、提示词、情绪/阵营排序、超时回退、记忆注入、
finish 写情景事件、last_self 去重）；桌游弹窗（任务卡 / 遥测 / 日志 / 公开读数 / 样本档案）
另有 headless 构建检查；v5.3.3 exe 实机验证桌游原生窗口 1516×959。

### 6.13 好感、吃醋与陪伴模式（v6.0.0）

**好感慢变量（复用 `life.py` 的 `affinity`）**

- 仍然是「规则层慢变量」：基线 0.35，72 小时半衰；单次互动只加很小一截，不靠 LLM 改写。
- `_INTERACTION_EFFECTS` 新增四类事件：`boardgame`（桌游里问关系 / 问输赢 / 提到别人）、
  `companion`（陪伴模式快速看一眼屏幕）、`praised`（玩家夸她，涨幅明显一点）、
  `jealous`（吃醋）。**吃醋只影响情绪，不扣好感**，避免「表达在意 → 好感下降」的负反馈。
- `emotion.py` 新增 `affection`（被夸 / 亲近）与 `jealous`（有点酸、好奇又醒）两个事件；
  桌宠聊天里玩家提到别的助手、且好感 ≥0.65 时触发一次 `jealous`。
- 语气分三档：`agent.life_note()` 与 `boardgame.affinity_note()` 都在 ≥0.85 时允许更直接地
  表达在意 / 轻轻撒娇或吃醋，0.70~0.85 放松亲近，≤0.25 保持分寸；高好感也明确「别黏人、
  别把玩家当私人物品」。
- 情景记忆微量美化：`MemoryService._warm_note()` 只在高好感时给摘要末尾加一句温暖注脚
  （`episode` 存在 `meta.warm`，收束时才拼进摘要，**不改写原文**）；桌游 episode 的
  importance 从 0.78 抬到 0.80~0.82，低好感不加工。
- UI：日程手账封面新增「今日摘要 + 一条很细的好感纸尺」（0~100 + 数值），数据由
  `/api/mood` / `/api/life` 回填；240×280 窄窗自动隐藏封面，优先保证日程与按钮不被裁切。
  手账只换一套版式、不另起色板：Azure 用青蓝、Bordeaux 用暗金、Snowink 用雨青，
  书脊 / 日期印章 / 今天格 / 好感尺 / 周表今天列都跟着当前助手的强调色走。

**陪伴模式**

- 配置：`companion_enabled`（默认关）/ `companion_pace`（`quiet` / `normal` / `active`），
  右键菜单勾选「陪伴」即可开关；开启后桌宠先看一眼屏幕，气泡「我陪你一会儿」。
- 节奏：`PetShell._peek_delay_ms()` 在陪伴模式下改为 45~140 秒（active 更快、quiet 更慢），
  仍受 `vlm_enabled`、面板关闭、agent 不忙、隐私过滤约束。
- 更快 OCR / VLM：`peek/azure_peek.py --fast` 把长边降到 512、VLM 限 64 token；
  OCR 已读到 ≥24 字时直接跳过 VLM（VLM 是主要耗时），API 失败也不做 CPU 慢回退；
  结果 JSON 增加 `fast` / `ocr_ms` / `vlm_ms`。
- 未知游戏 / 应用：`agent_graph._prepare_peer()` 第一次见到某标题时先用朋友口吻搭话
  （「这游戏怎么玩，教我两招？」），并后台调用
  `knowledge.lookup_and_remember_async("游戏/应用「<title>」是什么，怎么玩")`；
  成功摘要缓存在 `agent._peer_learned`，同标题 15 分钟内只问一次，下次直接用缓存接话。
  查证失败静默回退，不阻塞本次搭话；隐私窗口照旧不猜内容。

**验证**：`game/tests/test_pet_shell.gd` 184 项、`test_board_game.gd` 72 项、
`test_config.gd` 246 项全部通过；后端 `test_boardgame / test_life / test_memory /
test_agent / test_emotion / test_main / test_agent_graph` 共 424 项通过；
本地 LLM 实测 2v2 同阵营回答不再出现「人手 / 资源」，高好感吃醋句点到为止。

**聊天连续性（v6.0.1）**

- 群聊发言不再只给「最后一句」，而是四块：`【全局局势】`（所有人位置 / 状态）、
  `【聊天区聊天链 · 群聊上下文】`、`【你自己的聊天链】`（她最近 3 句）、
  `【最近行动】/【你自己最近的行动】`（真实 `apply` 成功的行动）。
- 行动幻觉门卫：`_claims_unreal_action()` 只挡「过去时 + 行动词」的硬声称——
  「我刚把样本送回舱了」若行动链里只有「潜航移动」，这句直接丢弃，不写进聊天；
  decide 台词在行动发生前出现「我刚…」也一律清空，交给本地短句补位。
- 全局局势修正：以前 say 复用 `state_summary()`（从当前行动者视角），不是当前行动者的
  助手会把自己的位置说成别人的；v6.0.1 改用 `table_summary(viewer_pid)`，每人一行。 

---

## 7. 配置系统

只有一份 `config.json`：前端读视觉、语音、VRM、后端地址等；后端读引擎、LLM、提示词、记忆、画像、TTS 与教学开关。

读取优先级：

1. 环境变量 `AZURE_CONFIG` 指向的文件；
2. 当前工作目录 `config.json`；
3. `backend/config.json`（后端）或可执行文件同目录（客户端打包后）。

后端在**启动时**读取配置；改 LLM 地址/Key、KataGo 地址、TTS 模式等需要重启后端。前端设置面板里部分运行时字段（朗读详略、思考档位、定式、情绪、画像、自适应）通过 `/api/config` 即时生效。

### 7.1 关键环境变量

| 变量 | 作用 |
| --- | --- |
| `AZURE_CONFIG` | 指定配置文件 |
| `AZURE_TTS_DIR` | 本地 TTS 目录 |
| `KATAGO_EXE` / `KATAGO_MODEL` / `KATAGO_CONFIG` | KataGo 部署路径 |
| `KATAGO_HOST` / `KATAGO_SERVICE_TOKEN` | KataGo 服务监听地址与令牌 |
| `GODOT_EXE` | Godot 可执行文件 |

---

## 8. 数据与持久化

| 文件 | 位置 | 内容 | 写入时机 |
| --- | --- | --- | --- |
| `memory.db` | `backend/data/` | 长期记忆与可选向量（`vectors.model` / `vectors.dim` 指纹）；v4.6.0 起含 `kind="knowledge"` 的结构化知识条目；v4.7.0 起含 `memory_assoc_turns`（最近聊天元素事务）与 `memory_assoc_patterns`（FP-Growth 结果） | 记忆写入/局末/知识查证/每轮聊天 |
| `elements.db` | `backend/data/` | 情景记忆：`episodes`（不可改写）、`episode_elements`、`clusters` / `cluster_members`、`emotion_links` / `emotion_clusters`、`entities` / `episode_entities`；检索打分见 §6.11 | 每轮聊天写入；每 6 小时 Dream 维护 |
| `profile.db` | `backend/data/` | 玩家棋风画像、每局记录、人格化状态（关系 / 情绪余温 / 互动数）与审美状态（`persona.aesthetic`：轴线 / 自己与对方的作品偏好） | `summarize()`；画像总开关关着时不写画像，人格化仍按 `persona_enabled` 写 persona 表；审美在聊天里判断变化时低频写 |
| `games.db` | `backend/data/` | 棋谱库、逐手、总结、注记 | 局末归档 / 导入 |
| `joseki_progress.db` | `backend/data/` | 定式族出现计数 | 定式命中时 |
| `life.db` | `backend/data/` | 生命时间线、慢变量、共享日程（`schedule_items`，含 `owner` / `plan_group`）与类别耗时统计（`schedule_stats`）；v4.7.0 起含日程类别关联 `schedule_assoc` | 互动 / 日程写入 / 执行反馈 / 规划生成 |
| `thinking_lines.json` | `game/data/` | 思考短句解析工具的数据（当前运行路径不轮播） | 只读 |
| `assets/voice` | `game/assets/` | 27 条预制语音 | 只读 |
| `backend/logs` | `backend/logs/` | 服务日志、PID 文件、TTS 探针 | 运行时 |
| 事件日志 | 内存 | 每局逐手事件、注记 | 对局中，随复盘读取 |

> **v4.8.0 分库，v5.0.9 起三位**：上面六个库（memory / elements / profile / games /
> joseki_progress / life）在 Bordeaux 下统一落到 `backend/data/bordeaux/`、在 Snowink 下落到
> `backend/data/snowink/`；Azure 保持 `backend/data/` 旧路径不变。
> 路径由 `config._apply_assistant` 按 `COMPASSISTANT_ASSISTANT` 决定，**不复制、不迁移、不串库**。

所有 SQLite 存储层都采用 **fail-open**：库被删、只读、损坏时只打印一行日志并返回空结果，不影响对局。

---

## 9. 运行、部署与打包

### 9.1 本机一键开发（`dev_local.ps1`）

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File dev_local.ps1          # 起服务 + 游戏
powershell ... -File dev_local.ps1 -NoGame                                 # 只起服务
powershell ... -File dev_local.ps1 -Tests                                  # 跑全量测试
powershell ... -File dev_local.ps1 -Stop                                   # 停止
```

启动顺序：

1. 本机 LLM（8080，`tools/start_llm_server.py`）；
2. 本地 TTS（9880，若找到 `.venv` 与 `azure_tts_server.py`）：`.tts_server.lock` 防重复、轮询 `/health`、就绪后才把 `game/config.json` 的 `tts_mode` 写为 `local`，并重启后端使配置生效；`-QualityTts` 用 CosyVoice（`--cosyvoice 1`），`-NoWaitTts` 时先继续起后端、让 CosyVoice 在后台加载；
3. KataGo 云服务（8100），轮询 `/health` 到 `ready`；
4. 后端（8000），轮询 `/api/health`；
5. Godot 客户端。

客户端从 Godot 编辑器或 `dev_local.ps1` 启动时：若 `auto_start_services=true`、`backend_url` 与 `tts_local_base_url` 都是本机、且源码目录存在 `dev_local.ps1`，会先读一次 TTS `/health`：CosyVoice 已就绪则直接沿用；未就绪则弹窗询问是否等待。选择等待时用 `dev_local.ps1 -QualityTts -NoGame` 拉起并轮询 `/health`（最长 300 秒）；选择不等时用 `-QualityTts -NoWaitTts` 让 CosyVoice 后台加载，先用轻量 / 系统语音，起好后后端下一次合成自动接上。由 `dev_local.ps1` 拉起游戏时设置了 `AZURE_SERVICES_MANAGED=1`，客户端不重复拉起基础服务；但若当前仍是轻量引擎，仍会询问是否切换。无头测试、截图模式和导出包均跳过。

停止时按 PID 文件与端口清理进程。

### 9.2 手动启动

```text
katago_service\run_server.bat      → 127.0.0.1:8100
dev_local.ps1 -NoGame              → 后端 8000（Azure）+ 8001（Bordeaux）
backend\run_server.bat             → 127.0.0.1:8000（单后端，仅 Azure）
Godot --path game                  → 客户端
```

`run_test_env.bat` 提供全栈、仅服务、全量测试、停止、还原 `project.godot` 五种模式。

### 9.3 模型与资产

仓库**不包含**：`katago.exe` / DLL、KataGo 权重、analysis 配置、CosyVoice 权重、OpenVoice `.pth`、LLM gguf。

仓库**包含**：`Azure.vrm`（约 14MB）、`Bordeaux.vrm`（约 18MB）、预制语音与音效、全部源码与测试。

本机默认路径（`dev_local.ps1` 的 `$AssetRoot` 默认取**仓库上一级**，`AZURE_ASSET_ROOT` 可覆盖；
下面以当前工作区 `D:\KataGo` 为例）：

- `<AssetRoot>\bin\katago\katago.exe`
- `<AssetRoot>\models\model-b18c384nbt.bin.gz`
- `<AssetRoot>\bin\katago\analysis_example.cfg`
- `<AssetRoot>\models\Qwen3.6-35B-A3B-UD-Q4_K_XL.gguf`
- `<AssetRoot>\cosyvoice`（CosyVoice 运行环境）

`game\config.json` 里遗留的旧绝对路径不会阻止启动：`memory_service._resolve_local_embed_path`
会按文件名回退到仓库 / 工作区的 `models/`，找不到才降级关键词。

### 9.4 打包

`game/export_presets.cfg` 提供 Windows Desktop 预设，可用 Godot 编辑器导出 PCK 或可执行文件。`config.json` 放在可执行文件同目录即可覆盖包内默认值；`Azure.vrm` 与 exe 并列。

---

## 10. 测试体系

### 10.1 后端

```powershell
cd backend
python -m unittest discover -s tests        # 1375 个用例
```

### 10.2 KataGo 服务

```powershell
cd katago_service
python -m unittest discover -s tests        # 36 个用例，假引擎
```

### 10.3 前端 headless

```powershell
godot --path game --headless --script res://tests/test_config.gd
```

或直接 `run_test_env.bat tests`，它会依次跑后端全量、KataGo 服务全量、23 个前端脚本，并做 `--headless --quit` 自检，最后还原 `game/project.godot`。

> 测试脚本可能使用 Godot 4.7.1 运行并改写 `project.godot` 的 `config/features`；`run_test_env.bat tests` 会自动还原，手动跑脚本后如发现工程版本被改，执行 `run_test_env.bat restore`。

---

## 11. 关键设计取舍

1. **后端是唯一编排权威**：前端不内嵌模型、不做对局逻辑，只渲染和播放；本地模型链由 `dev_local.ps1` 代办，客户端只负责触发启动器。这样换前端、做 Web 版或多端时不复制编排。
2. **REST 命令 + WS 事件单向推送**：命令有明确返回值与错误处理，事件只负责广播；避免双向 WS 的请求/响应配对复杂度。
3. **音画同步在客户端完成**：AI 已算好落点，但等「落子宣告」语音开始才 `reveal`，保证「先说话、后落子」。
4. **TTS fail-closed 到系统语音**：合成失败绝不给半截音频、绝不抛异常，防止 `busy` 卡死。
5. **乐观落子 + 权威回滚**：客户端立即显示玩家落子，后端拒绝时用 `move_rejected` 快照撤回幽灵子。
6. **SQLite fail-open**：记忆、画像、棋谱、定式计数任一库损坏都不影响对局。
7. **默认关闭重型功能**：记忆、画像、工具、流式、情绪偏航、自适应默认关，关闭时行为与旧版逐项一致，避免无意增加延迟与费用。
8. **本地优先、云端可选**：默认本地 LLM/TTS；所有云端地址都可替换为任意 OpenAI 兼容服务。
9. **程序化 UI**：只保留一个空场景，UI 全部代码生成，主题与布局集中，便于统一改版；代价是 `Main.gd` 很大。
10. **安全边界**：KataGo 服务默认只监听回环；跨机部署必须配 token 并放在内网/TLS 反代后。
11. **记忆宁缺毋滥**：情景写入后不可改写，相似内容只共享索引簇；检索按
    `0.65 相关 + 0.20 新鲜 + 0.15 重要` 打分，只注入前 5 条并明确「仅供参考、不要主动说记得」；
    低留存情景只休眠、不物理删除。

---

## 12. 已知限制与注意事项

- 开发脚本（`dev_local.ps1`、`run_test_env.bat`）是 **Windows / PowerShell 5.1** 专用；其他平台需手动起服务。
- 后端启动时会等待 KataGo 就绪，最长 180 秒；预热期间 8000 端口不监听，属于正常现象。
- 后端配置在启动时读取；改 LLM、KataGo、TTS 端点后需重启后端。
- 界面主题切换需要重启客户端。
- 本地 TTS 冷启动较慢，首次合成可能数十秒；v5.0.2 起 `dev_local.ps1` **默认不等** `/health`，后端起好、语音后台加载；需要等语音就绪时显式加 `-WaitTts`。
- 双后端热切换：Azure 8000 / Bordeaux 8001 同时常驻，切换只换前端端口（`AzureConfig.effective_backend_url()`），不再杀进程。只有手动单后端模式（`backend\run_server.bat` 仅 8000）才需要在 `assistants.bordeaux.backend_url` 写 8000 退回。
- 阿里云 TTS 需要 Voice Studio 签发的 Key（`sk-…`），百炼原生 Key 会 401。
- 流式输出默认关闭；开启后仍以最终 `message` 为准。
- 长期记忆的 embedding 三件套任一为空时退化为关键词检索。
- `peek/` 的窥屏脚本由客户端在「长时间无操作且游戏窗口不在前台」时拉起：截图 + RapidOCR + 本机 VLM 后 POST `/api/peer`；缺 Python/模型/服务时自动退回普通走神搭话。
- 仓库没有 CI；测试需本地手动运行。
- `Main.gd`、`agent.py`、`agent_graph.py`、`prompts.py` 体积较大，修改时优先定位函数与阶段，避免全文件重排。
- 自动拉起本地服务只在源码目录、`backend_url` 与 `tts_local_base_url` 均为本机、`auto_start_services=true` 时生效；导出包没有 `dev_local.ps1` 时静默跳过。
- CosyVoice 询问只在上述条件且 CosyVoice 未就绪时出现；已就绪则不再询问。等待超时为 300 秒。
- 无头测试与截图模式不会拉起服务或弹窗。

---

## 13. 扩展与维护指南

### 13.1 新增一个后端能力

1. 在 `backend/app` 对应模块实现逻辑（纯函数优先，便于单测）；
2. 在 `main.py` 增加 REST 端点，保持返回 `{"ok": bool, ...}` 形状；
3. 如需推送，在 `events.py` 增加事件构造器与类型说明；
4. 在 `NetClient.gd` 增加信号与分发；
5. 在 `Main.gd` 接线到 UI；
6. 后端补 `backend/tests/test_*.py`，前端补 `game/tests/test_*.gd`。

### 13.2 新增一个 UI 主题

1. 在 `GufengTheme.PALETTES` 增加色板；
2. 在 `theme_options()` 增加显示名；
3. 在 `AzureConfig.UI_THEMES` 增加 id；
4. 检查面板、气泡、按钮、滑杆、棋盘标签、提示文字在浅色/深色下的对比度；
5. 补配置测试。

### 13.3 新增一个 WS 事件

1. `events.py` 写构造器与字段说明；
2. `main.py` 在合适阶段 `bus.emit`；
3. `NetClient.gd` 增加信号并在 `_handle_packet` 分发；
4. `Main.gd` 消费；
5. 更新本文附录 B 与 README 接口契约。

### 13.4 分支与提交

- 日常开发：`personal`（`AzureGo-Creative`）；
- 历史存档：`classic`（`AzureGo-classic`），只读为主；
- 对外发布：`main` 保持冻结，不直接提交；
- 提交信息建议：`feat(personal): …`、`fix(personal): …`、`docs(personal): …`。

---

## 14. 附录：REST / WS 速查

### 14.1 常用请求

```http
POST /api/move        {"x": 3, "y": 15}
POST /api/chat        {"text": "这手怎么样？"}
POST /api/hint        {}
POST /api/analyze     {}
POST /api/summarize   {"note": "…"}
POST /api/config      {"reply_style": 1, "think_mode": 2}
POST /api/reveal      {}
POST /api/reset       {"silent": true}
GET  /api/games
GET  /api/games/1/sgf
POST /api/review/full/segment  {"game_id": 1, "from_move": 0, "to_move": 50}
```

### 14.2 事件示例

```json
{"type":"message","kind":"ai_move","text":"我下这里。","move":{"x":3,"y":15,"gtp":"Q16","pass":false}}
{"type":"speech","turn_id":"t-12","seq":0,"mode":"openai","id":"a-…"}
{"type":"estimate","komi":7.5,"move_count":42,"lead":3.2,"black":38,"white":35,"cells":[[3,15,"black"]]}
{"type":"joseki","kind":"hit","corner":"upper_right","points":[[15,3]],"family":"…","name":"…","show_card":true}
{"type":"difficulty","level":3,"base":3,"reason":"player_streak"}
```

### 14.3 术语

| 术语 | 含义 |
| --- | --- |
| `busy` | Azure 正在思考/应手，玩家落子会被拒绝或排队 |
| `turn_id` | 一轮发言的标识，用于台词、语音、流式增量配对 |
| `epoch` | 对局代次，用于丢弃旧局迟到的事件 |
| `ownership` | KataGo 逐点归属，正值黑、负值白 |
| `pv` | 预测线（principal variation） |
| `joseki` | 定式 |
| `estimate` | 点目/形势判断 |
| `fail-open` | 存储故障时降级放行，不影响主流程 |
| `fail-closed` | 语音失败时整条降级为系统语音，不返回半截结果 |

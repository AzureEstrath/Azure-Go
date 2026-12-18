Azure · 桌宠围棋助手 v6.0.5（API 版 · Windows x86_64 可执行版）

本包是 API 版客户端：LLM / TTS / 窥屏 VLM 全部改走云端 API，不启动本地重型模型；
embedding 与 OCR 硬件压力小，按用户要求保留本地（也可切云端，见 docs/API_MODE.md）。
本地版（game/config.json + dev_local.ps1）仍使用本地模型，不受本包影响。

包含文件
  Azure.exe       主程序（PCK 已嵌入，含资源与脚本；不含 tests/）
  Azure.vrm       Azure 人物模型
  Bordeaux.vrm    Bordeaux 人物模型
  Snowink.vrm     Snowink 人物模型
  config.json     配置（= game/config.api.json 的 API 模板；与 exe 同目录时优先生效）
  LICENSE         Apache License 2.0
  README.txt      本说明
  INNOVATION.md   创新设计文档（Markdown 版）
  TECHNICAL.md    详细技术文档
  docs/API_MODE.md                API 版配置、环境变量与部署说明
  docs/IMPLEMENTATION_METHODS.md  全项目实现方法清单（创新标注 + 逻辑）

运行前置
  1. 本包只含客户端，仍需可运行的 Python 后端（backend/）与 KataGo 服务：
     - 源码仓库运行：设置 Key 后执行 dev_api.ps1（只起 KataGo + 三个后端，不启动本地模型）
     - 或把 backend 部署到服务器，将 config.json 的 backend_url 改为远端地址
       （非 127.0.0.1 / localhost 时客户端不自动拉起本地服务）
  2. API Key 推荐用环境变量（不要写进要分享的 config.json）：
       AZURE_LLM_API_KEY     聊天 / 棋评 LLM
       AZURE_TTS_API_KEY     云端 TTS（OpenAI 兼容 /audio/speech）
       AZURE_VLM_API_KEY     云端窥屏 VLM / 资料图片理解
       AZURE_EMBED_API_KEY   仅切到 embed_mode=http 时需要
       AZURE_KATAGO_TOKEN    仅远端 KataGo 需要（配 AZURE_KATAGO_URL）
     也可以直接把 Key 填进 config.json 的 llm_api_key / tts_api_key / vlm_api_key。
  3. 云端端点默认示例：LLM https://api.deepseek.com/v1 + deepseek-chat；
     TTS https://api.openai.com/v1 + tts-1 + alloy；VLM https://api.openai.com/v1 + gpt-4o-mini。
     换服务商只改 config.json 或对应 AZURE_* env，按服务商文档核对模型名与音色。

运行
  1. 先启动服务（dev_api.ps1 或远端后端），确认 /api/health 就绪。
  2. 双击 Azure.exe：启动页之后出现助手选择页，选 Azure / Bordeaux / Snowink 后进入桌宠；
     桌宠右键菜单可聊天 / 打开围棋陪练 / 打开桌游 / 资料与日程。
  3. config.json 与三个 .vrm 必须和 exe 放在同一目录。
  4. 关闭桌宠：右键菜单「退出桌宠」。

隐私与边界
  · 窥屏 / 资料扫描在 API 版会把截图 / 图片发送到 vlm_base_url 指向的云端视觉接口；
    不窥屏、不扫描资料时不会上传。
  · 本包不包含 KataGo 引擎 / 权重、LLM / TTS 模型权重、embedding GGUF、OCR 模型与个人数据库；
    本地 embedding / OCR 仍需从源码仓库要求的本机路径加载（找不到时分别降级关键词 / 跳过 OCR）。
  · 本地版功能完全保留：仓库 game/config.json + dev_local.ps1 仍拉起本地 LLM / TTS / VLM / embedding / OCR。

v6.0.5 主要变化
  · 新增 API 版全链路：配置模板 game/config.api.json + dev_api.ps1；后端补齐 vlm_* 配置读取，
    支持 AZURE_* 环境变量覆盖 Key / 端点；云端 VLM 支持 Bearer Key 与模型 id；新增 API OCR 选项
    （ocr_mode=api）与 --no-local-fallback；HTTP embedding 改为 embed_documents 批量请求。
  · 修复：backend/app/config.py 此前未读取 vlm_* 导致资料扫描误判本机自启 VLM；云端 LLM 健康检查
    改为带鉴权的轻量 GET /models；客户端设置面板新增 VLM API Key / API 模型 id；窥屏子进程透传新参数。
  · 文档：docs/API_MODE.md、docs/IMPLEMENTATION_METHODS.md（全项目实现方法清单 + 创新标注）。
  · 测试：后端 1438 tests、Godot 25 个测试脚本（config 259 项等）全部通过。

文档
  docs/API_MODE.md                API 配置 / 环境变量 / 部署 / 隐私说明
  docs/IMPLEMENTATION_METHODS.md  全项目每一处实现方法（标【创新】/【常】+ 相关逻辑）
  docs/PROJECT_MAP.md             跨文件结构与调用链路
  docs/LEARNING_AND_UPGRADE.md    技术栈与升级指南
  TECHNICAL.md                    详细技术文档
  INNOVATION.md                   创新设计文档

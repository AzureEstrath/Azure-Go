# API 版与本地版（v6.0.5）

本项目同时提供两条运行路线，共用同一套客户端、后端与数据：

| 能力 | 本地版（默认，`game/config.json` + `dev_local.ps1`） | API 版（`game/config.api.json` + `dev_api.ps1`） |
| --- | --- | --- |
| 聊天 / 棋评 LLM | 本机 llama-server（`http://localhost:8080/v1`，qwen3.6） | OpenAI 兼容云端 API（默认示例 DeepSeek） |
| 语音合成 TTS | 本机 CosyVoice / Melo（`http://127.0.0.1:9880/v1`） | OpenAI 兼容 `/audio/speech`（或阿里云 Voice Studio） |
| 窥屏 VLM | 本机 llama-server（`127.0.0.1:8090`，自动拉起） | OpenAI 兼容视觉接口（`vlm_api_model` + `vlm_api_key`） |
| 屏幕 OCR | 本地 RapidOCR / PaddleOCR | **保留本地**（硬件压力小；也可设 `ocr_mode=api` 交给云端 VLM 读屏） |
| 长期记忆 embedding | 本地 GGUF（llama-cpp） | **保留本地**（也可设 `embed_mode=http` 走云端 embedding，支持批量） |
| KataGo | 本地 `katago_service`（8100） | 本地 `katago_service` 或远端服务（`katago_url` + `katago_token`） |
| 服务编排 | `dev_local.ps1` 拉起 LLM/TTS/VLM/KataGo/后端 | `dev_api.ps1` 只拉起 KataGo（可选）+ 后端，不碰任何本地重型模型 |

> 用户口径：**embedding、OCR 这类硬件压力小的可以带着（保留本地）**；LLM / TTS / 窥屏 VLM 这些重型本地模型在 API 版全部换成 API。若希望 embedding / OCR 也上云，下面给了开关。

---

## 1. 快速启动（源码）

1. 准备 Python 环境与依赖（与本地版相同：`pip install -r backend/requirements.txt`，窥屏脚本需要 `peek/requirements.txt` 中的 Pillow / httpx 等；OCR 本地模型可选）。
2. 设置 API Key（推荐环境变量，不写进仓库/压缩包）：

```powershell
$env:AZURE_LLM_API_KEY = "sk-..."
$env:AZURE_TTS_API_KEY = "sk-..."     # 使用云端 TTS 时
$env:AZURE_VLM_API_KEY = "sk-..."     # 使用云端窥屏 / 资料扫描时
# 可选：走远端 KataGo 服务
# $env:AZURE_KATAGO_URL = "https://katago.example.com"
# $env:AZURE_KATAGO_TOKEN = "..."
```

3. 启动 API 版服务链并进入游戏：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\dev_api.ps1
# 只起服务（不启动游戏）：
powershell -NoProfile -ExecutionPolicy Bypass -File .\dev_api.ps1 -NoGame
# 不起本地 KataGo（已配远端 AZURE_KATAGO_URL 时）：
powershell -NoProfile -ExecutionPolicy Bypass -File .\dev_api.ps1 -NoKataGo
# 停止：
powershell -NoProfile -ExecutionPolicy Bypass -File .\dev_api.ps1 -Stop
```

`dev_api.ps1` 做四件事：
- 设置 `AZURE_CONFIG=game\config.api.json` 给三个后端（8000 Azure / 8001 Bordeaux / 8002 Snowink）；
- 设置 `AZURE_GAME_CONFIG=game\config.api.json` 给客户端（`AzureConfig.load_config()` 优先读它，其次 exe 同目录 `config.json`，最后 `res://config.json`）；
- 不再启动 `start_llm_server.py`、TTS 服务、`start_vlm_server.py`（`auto_start_services=false`，客户端也不会再拉起 `dev_local.ps1`）；
- KataGo 仍可用本地 `katago_service`（默认 8100），或通过 `AZURE_KATAGO_URL` 指向远端。

> 注意：本地版与 API 版不要同时占同一组端口。切换前先 `dev_local.ps1 -Stop` 或 `dev_api.ps1 -Stop`；如果 8000 上已经有本地版后端在跑，`dev_api.ps1` 会复用它会话，导致 API Key 不生效。

---

## 2. 配置字段说明（`game/config.api.json`）

| 字段 | API 版取值 | 说明 |
| --- | --- | --- |
| `llm_base_url` | `https://api.deepseek.com/v1` | OpenAI 兼容地址；换服务商只改这里 |
| `llm_model` | `deepseek-chat` | 云端模型 id |
| `llm_api_key` | `""` | 留空则用 `AZURE_LLM_API_KEY`；也可直接填 |
| `llm_extra_body` / `llm_think_extra_body` | `{}` | 本地 llama.cpp 的 `chat_template_kwargs` 不发给云端；需要 `reasoning_effort` 等服务商参数时填这里 |
| `tts_enabled` | `true` | 启用后端语音合成 |
| `tts_mode` | `openai` | `local` 只走本地；`openai` 本地优先再云端（API 版把本地地址清空即只走云端）；`aliyun` 走 Voice Studio |
| `tts_base_url` / `tts_model` / `tts_voice` / `tts_api_key` | `https://api.openai.com/v1` / `tts-1` / `alloy` / `""` | 云端 TTS 参数按服务商文档修改 |
| `tts_local_base_url` | `""` | **清空**，保证不会优先调用本地 CosyVoice |
| `vlm_enabled` | `true` | 启用窥屏 / 资料扫描视觉能力 |
| `vlm_base_url` | `https://api.openai.com/v1` | 云端视觉 OpenAI 兼容地址 |
| `vlm_api_model` | `gpt-4o-mini` | 云端视觉模型 id（本地版 `vlm_model` 是 GGUF 路径，两者分开避免混淆） |
| `vlm_api_key` | `""` | 留空则用 `AZURE_VLM_API_KEY` |
| `vlm_auto_start` | `false` | 不再拉起本地 llama-server |
| `vlm_local_fallback` | `false` | 云端 VLM 失败时不回退本地 llama_cpp（`--no-local-fallback`） |
| `ocr_mode` | `local` | `local`=本地 OCR；`api`=云端 VLM 读屏文字；`off`=不识别文字 |
| `embed_mode` | `local` | `local`=本地 GGUF；`http`=OpenAI 兼容 embedding API（需 `embed_base_url` / `embed_model` / `embed_api_key`） |
| `embed_local_model` | `D:\CompassistantGo\models\qwen3-Embedding.gguf` | 本地版同路径；找不到时会尝试仓库/models 下的同名文件 |
| `auto_start_services` | `false` | 客户端不自动拉起本地模型服务 |
| `katago_url` / `katago_token` | `http://127.0.0.1:8100` / `""` | 可改为远端 `katago_service` 地址（Docker/服务器部署见 README「KataGo 服务部署」） |

### 2.1 环境变量（后端优先读环境变量）

| 环境变量 | 对应字段 |
| --- | --- |
| `AZURE_LLM_BASE_URL` / `AZURE_LLM_MODEL` / `AZURE_LLM_API_KEY` | LLM |
| `AZURE_EMBED_BASE_URL` / `AZURE_EMBED_MODEL` / `AZURE_EMBED_API_KEY` | embedding（切到 `http` 时） |
| `AZURE_TTS_BASE_URL` / `AZURE_TTS_MODEL` / `AZURE_TTS_API_KEY` | 云端 TTS |
| `AZURE_TTS_ALIYUN_API_KEY` | 阿里云 Voice Studio |
| `AZURE_VLM_BASE_URL` / `AZURE_VLM_MODEL` / `AZURE_VLM_API_KEY` | 云端 VLM（后端与客户端窥屏都支持 `AZURE_VLM_API_KEY` 优先） |
| `AZURE_KATAGO_URL` / `AZURE_KATAGO_TOKEN` | KataGo 服务 |
| `AZURE_GAME_CONFIG` | 客户端指定配置文件路径（`dev_api.ps1` 用） |
| `AZURE_SERVICES_MANAGED=1` | 告知客户端/后端外部已托管服务，不再自动拉起 |

`dev_local.ps1`（本地版）不设置这些变量时行为与旧版逐项一致；本地版仍读 `game/config.json`（LLM/TTS/VLM/embedding 全本地）。

---

## 3. 云端 VLM 与 API OCR 行为

- `peek/azure_peek.py`、`peek/azure_files.py` 新增 `--vlm-key`、`--vlm-model`、`--ocr-mode {local,api,off}`、`--no-local-fallback`。
- 云端调用走 `POST {vlm_base_url}/chat/completions`，`model` 用 `vlm_api_model`；有 key 时带 `Authorization: Bearer <key>`；请求体与本地 llama-server 完全相同，因此同一份截图 JSON 协议无需改动。
- `ocr_mode=local`（默认）：仍加载本地 RapidOCR/PaddleOCR；`ocr_mode=api`：用 `OCR_PROMPT` 让云端 VLM 逐行读屏文字（陪伴模式 `--fast` 下读到 ≥24 字即跳过第二次描述调用）；`ocr_mode=off`：不识别文字。
- `--no-local-fallback`（API 模板 `vlm_local_fallback=false`）：云端 VLM 失败时不回退 `llama_cpp` CPU 推理，避免 API 版偷偷加载本地模型。
- 资料扫描 `backend/app/file_service.py` 会按配置把上述参数传给 `azure_files.py`；外部云端 VLM 不再等待 `/models` 预热（`--vlm-wait 0`）。
- **隐私提示**：本地版截图/OCR/描述都不出本机；API 版的窥屏截图与资料图片会发送到所配置的云端 VLM 接口。不要指向不可信的第三方地址；不窥屏时不会上传。

---

## 4. Embedding 与 OCR（保留本地的原因）

- 本地 embedding 由 llama-cpp 加载 GGUF，CPU 线程数 8，内存占用小；API 版默认 `embed_mode=local`。
- 如果部署机器没有 GGUF，可切云端：
  ```json
  "embed_mode": "http", "embed_base_url": "https://<provider>/v1",
  "embed_model": "<embedding-model>", "embed_api_key": ""
  ```
  此时 `_make_http_provider` 会提供批量入口（`OpenAIEmbeddings.embed_documents`），启动回填/记忆写入按 `embed_batch_size` 整批请求，不再逐条往返。
- OCR 同理：本地模型小、快、隐私更好；没有本地 OCR 模型时 `ocr_mode=api` 让云端 VLM 同时负责读图文字与描述，资料扫描可继续工作（只是不再有按坐标还原课程表的 `table` 路径）。

---

## 5. API 版打包物与部署

- `build/Azure-Go-v6.0.5-api-win64/`（及同名 zip）：`Azure.exe`、三个 `.vrm`、`config.json`（= API 模板，已填好云端端点示例）、`LICENSE`、`README.txt`、`INNOVATION.md`、`TECHNICAL.md`、`docs/IMPLEMENTATION_METHODS.md`、`docs/API_MODE.md`。
- 导出包**只含客户端**：仍需可运行的 Python 后端（`backend/`）+ KataGo 服务（本地或远端）。后端进程读取 `config.json`（与 exe 同目录）或 `AZURE_CONFIG`；API Key 推荐放在后端进程环境变量里。
- 远端后端模式：把 `backend_url` 指到你的后端地址（非 `127.0.0.1` / `localhost` 时客户端不会自动拉起任何本地服务），`auto_start_services=false`。
- 本地版不变：仓库 `game/config.json`、`dev_local.ps1`、`tools/start_llm_server.py`、本地 TTS/VLM/embedding 路径全部保留原样。

---

## 6. 测试

```powershell
cd backend
python -m unittest discover -s tests -q
# 新增覆盖：tests/test_api_mode.py（配置模板/环境变量/云端 VLM 参数/OCR CLI/HTTP 批量 embedding）
```

```powershell
D:\Godot\4.6.3\Godot_v4.6.3-stable_win64_console.exe --headless --path game --script res://tests/test_config.gd
# 覆盖：vlm_api_key/vlm_api_model/vlm_local_fallback/ocr_mode 读写、脏值、AZURE_VLM_API_KEY 优先、save() 回写
```

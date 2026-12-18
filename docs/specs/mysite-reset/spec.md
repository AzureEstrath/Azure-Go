# Spec：my site 整合 · 选择页白底 · 一键重置

- 状态：待批准
- 日期：2026-11-08
- 范围：`AzureGo-Creative`（Godot 前端 + FastAPI 后端 + 共享日程网页）

## 1. 目标

1. 把 `C:\Users\ROG\Downloads\my site` 并入项目仓库，成为项目内受版本管理的 `site/` 目录；后端导出、发布脚本、文档全部改指向项目内路径。
2. 启动选择页背景改为纯白。
3. 在选择页「通用设置」面板左下角加入「一键重置」：二次确认后清空三位助手的全部长期记忆、日程与情绪，并同步清空共享日程网页数据。

## 2. 非目标

- 不修改网页本身的视觉与交互（除 json 数据来源路径）。
- 不删除棋谱（`games.db`）、定式进度（`joseki_progress.db`）、用户画像（`profile.db`）。
- 不改聊天、围棋、TTS 等既有功能。
- 验证阶段不对用户真实数据执行重置（只用临时目录测试库）。

## 3. 决策

### 3.1 my site 整合

- 新建 `D:\KataGo\AzureGo-Creative\site\`，复制：
  - `index.html`
  - `messages.json`
  - `schedule.json`
  - `vendor/three.module.js`（随站保留，当前 index.html 未引用，不删）
  - `.vercel/project.json`（发布链路需要）
  - `.gitignore`（内容 `.vercel`）
  - 不复制空的 `新建 文本文档.txt`。
- 默认导出目录改为项目内 `site/`：
  - `backend/app/config.py`
    - 新增 `_repo_dir()`：`backend` 的上一级（即仓库根）。
    - `self.schedule_site_dir = os.path.join(_repo_dir(), "site")`（原 `C:\Users\ROG\Downloads\my site`）。
  - `backend/app/schedule_export.py`
    - 新增 `_repo_dir()`；`DEFAULT_SITE_DIR = os.path.join(_repo_dir(), "site")`。
    - `_site_dir(cfg)` 逻辑不变：`cfg.schedule_site_dir` 非空优先，否则回落 `DEFAULT_SITE_DIR`。
  - `tools/publish_site.ps1`
    - `$SiteDir` 默认值改为 `(Join-Path $PSScriptRoot "..\site")`。
- 文档中的旧路径统一改为 `AzureGo-Creative\site\`：
  - `README.md`（约 94–97 行、653 行）
  - `TECHNICAL.md`（约 118 行）
  - `PROJECT_FULL.md`（约 126 行）
  - `AGENTS.md`（约 48 行）
  - 其余 grep 到 `Downloads\my site` 的说明文件一并替换。

### 3.2 选择页纯白

- `game/scripts/app/AssistantSelect.gd` → `_build()`：`bg.color = Color(1, 1, 1)`（原 `GufengTheme.PAPER`）。保留 `PaperWash`（透明度极低）与卡片阴影。
- `game/scripts/app/Launcher.gd` → `_prepare_select_window()`：`RenderingServer.set_default_clear_color(Color(1, 1, 1))`，避免首帧闪出旧纸色。

### 3.3 一键重置

#### 后端

- `backend/app/life.py` 新增：

```gdscript
def reset_all_schedule(self, now=None) -> dict:
    """一键重置日程：删除全部日程 / 课程与关联表，保留画像与棋谱。返回 {"removed": int}。"""
```

  - 锁内执行：`SELECT COUNT(*) FROM schedule_items` → `DELETE FROM schedule_items` → 尝试 `DELETE FROM schedule_assoc`（失败只打日志）→ `commit`。
  - 任何异常只打日志并返回已删除数量，不上抛。

- `backend/app/main.py` → `POST /api/testing/reset`：
  - 签名改为 `async def testing_reset(body: dict | None = None)`。
  - 原行为（聊天 / 长期记忆 / episode / 情绪基线）保持不变。
  - `body.get("all") is True` 时：
    - 调用 `life.reset_all_schedule()`；
    - 调用 `_sync_public_site("reset", {...}, kind="reset")` 把空日程写回 `site/schedule.json`；
    - 返回体新增 `"schedule_removed": int`。
  - 不传 body / `all` 为假时，响应结构与旧版兼容。

#### 前端

- `game/scripts/app/GeneralSettings.gd`：
  - 新增 `_status: Label`（动作区上方一行小字）与 `_reset_btn: Button`。
  - 动作行 `actions` 改为：`一键重置` + 弹簧 `Control(SIZE_EXPAND_FILL)` + `取消` + `保存`，使重置固定在左下。
  - `_reset_btn.text = "一键重置"`；tooltip：`清空三位助手的全部长期记忆、日程与情绪；不可撤销`；使用 `GufengTheme.apply_button()`，字体色改为警示红。
  - 新增 `_confirm_reset_all()`：用 `ChoiceDialog` 二次确认（标题「一键重置」，正文列出三位助手与不可撤销，确认键「全部重置」）。
  - 新增 `_reset_all()`（async）：
    - 依次对 `AssistantProfiles.all()` 的 `backend_port`（8000 / 8001 / 8002）POST `{"all": true}` 到 `/api/testing/reset`，超时 30s。
    - 成功的助手计入 `ok`，累加 `removed` / `schedule_removed`。
    - 请求失败（连接拒绝 / 超时）视为「该后端未运行」：调用 `_wipe_local_db(id)` 删除该助手磁盘上的 `life.db*`、`memory.db*`。
    - 全部结束后把仓库 `site/schedule.json` 写成空表（`count: 0, items: []`）。
    - `_status` 显示：`已重置 N/3 位助手 · 记忆 X 条 · 日程 Y 条`；失败项附「（未运行，已清本地库）」。
    - 运行期间禁用重置按钮，结束恢复。
  - 新增 `_project_root()`：从 `ProjectSettings.globalize_path("res://")` 与 `OS.get_executable_path().get_base_dir()` 向上最多 4 层，找到同时存在 `backend/app` 的目录；找不到返回空串。
  - 新增 `_wipe_local_db(id)`：
    - azure → `<root>/backend/data/`；bordeaux / snowink → `<root>/backend/data/<id>/`。
    - 删除 `life.db`、`life.db-wal`、`life.db-shm`、`memory.db`、`memory.db-wal`、`memory.db-shm`；不删 `profile.db` / `games.db` / `joseki_progress.db`。
- 重置按钮不写 `config.json`，不关闭设置面板。

## 4. 安全与失败处理

- 重置是破坏性操作：必须二次确认；文案明确「不可撤销」。
- 所有后端 / 文件操作失败都不得抛异常中断设置面板；失败写入 `_status`。
- 只在「端口无响应」时才删本地库，避免删除正在运行后端的打开文件。
- 自动验证只使用临时目录数据库；不调用真实 8000/8001/8002 的重置接口。

## 5. 验证

1. 后端单测：
   - 新增 `backend/tests/test_reset_all.py`：
     - `schedule_export.DEFAULT_SITE_DIR` 以 `site` 结尾且位于仓库内；
     - 临时 `LifeStore` 写入 2 条日程后 `reset_all_schedule()` 返回 `removed == 2`，再查为空；
     - 重复调用返回 `removed == 0`。
   - 运行：`python -m pytest backend/tests/test_schedule.py backend/tests/test_reset_all.py -q`。
2. 前端门卫：按项目既有方式跑 `test_assistant_select.gd`、`test_config.gd`，确认无回归。
3. 截图：`Azure.exe -- --shot-select=build/shots/spec_select_white.png --launch=ribbon_light`，确认：
   - 背景为纯白；
   - 「通用设置」内左下出现「一键重置」。
4. 导出：重新 `--import` + `--export-release`，更新 `build/SHA256SUMS.txt`。

## 6. 涉及文件清单

- 新增：`site/index.html`、`site/messages.json`、`site/schedule.json`、`site/vendor/three.module.js`、`site/.vercel/project.json`、`site/.gitignore`
- 修改：`backend/app/config.py`、`backend/app/schedule_export.py`、`backend/app/life.py`、`backend/app/main.py`
- 修改：`game/scripts/app/GeneralSettings.gd`、`game/scripts/app/AssistantSelect.gd`、`game/scripts/app/Launcher.gd`
- 修改：`tools/publish_site.ps1`、`README.md`、`TECHNICAL.md`、`PROJECT_FULL.md`、`AGENTS.md`
- 新增测试：`backend/tests/test_reset_all.py`

## 7. 批准点

执行前需用户确认：
1. `my site` 以「复制进仓库 `site/`，默认导出改项目内」的方式整合；
2. 「一键重置」作用于三位助手全部记忆 / 日程 / 情绪，保留棋谱与画像；
3. 是否需要在完成后重新导出 exe 与分享 zip。

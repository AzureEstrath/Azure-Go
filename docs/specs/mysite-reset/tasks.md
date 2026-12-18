# Tasks：my site 整合 · 选择页白底 · 一键重置

> 依赖：`spec.md` 获批后开始。按顺序执行，每完成一项就更新状态。

- [x] T1 复制 `C:\Users\ROG\Downloads\my site` → `AzureGo-Creative\site\`
  - 文件：`index.html`、`messages.json`、`schedule.json`、`vendor\three.module.js`、`.vercel\project.json`、`.gitignore`
  - 验收：`site\index.html` 存在，`site\schedule.json` 保留当前内容
- [x] T2 后端默认导出目录改项目内
  - `backend\app\config.py`：新增 `_repo_dir()`；`schedule_site_dir = <repo>\site`
  - `backend\app\schedule_export.py`：新增 `_repo_dir()`；`DEFAULT_SITE_DIR = <repo>\site`
  - 验收：`python -c "from app import schedule_export; print(schedule_export.DEFAULT_SITE_DIR)"` 输出 `...\AzureGo-Creative\site`
- [x] T3 发布脚本默认目录改项目内
  - `tools\publish_site.ps1`：`$SiteDir = Join-Path $PSScriptRoot "..\site"`
  - 验收：脚本无语法错误（`powershell -NoProfile -Command "Get-Command -Syntax"` 或直接读取确认）
- [x] T4 文档旧路径替换
  - `README.md`、`TECHNICAL.md`、`PROJECT_FULL.md`、`AGENTS.md` 中 `C:\Users\ROG\Downloads\my site` → `AzureGo-Creative\site`
  - 验收：全仓 grep 不再命中旧路径（除历史变更记录）
- [x] T5 选择页纯白
  - `AssistantSelect.gd` → `bg.color = Color(1, 1, 1)`
  - `Launcher.gd` → `_prepare_select_window()` 清屏色改纯白
  - 验收：截图背景为 `#FFFFFF`
- [x] T6 后端「一键重置」能力
  - `life.py` 新增 `reset_all_schedule()`
  - `main.py` `/api/testing/reset` 接受 `{"all": true}`，清日程、同步空网页、返回 `schedule_removed`
  - 验收：新增单测通过
- [x] T7 前端「一键重置」按钮
  - `GeneralSettings.gd`：左下按钮 + 二次确认 + 并发调用 8000/8001/8002 + 未运行后端删本地库 + 状态文案 + 写空 `site/schedule.json`
  - 验收：截图可见按钮；点击路径无脚本错误
- [x] T8 测试
  - 新增 `backend\tests\test_reset_all.py`
  - 运行：`python -m pytest backend/tests/test_schedule.py backend/tests/test_reset_all.py -q`
  - 运行前端既有门卫：`test_assistant_select.gd`、`test_config.gd`
- [x] T9 截图验证
  - `Azure.exe -- --shot-select=build/shots/spec_select_white.png --launch=ribbon_light`
  - 验收：白底 + 左下「一键重置」
- [x] T10 导出与校验
  - `--import` + `--export-release` → `build\Azure-Go-v5.0.9-win64\Azure.exe`
  - 重新压缩 zip，更新 `build\SHA256SUMS.txt`
  - 验收：新 exe / zip 哈希写入文件

## 回滚

- 代码改动均为独立小步：`git checkout -- <file>` 可回滚。
- `site\` 为新增目录，删除即可；后端配置有 `cfg.schedule_site_dir` 覆盖，旧路径仍可手动指回。

# hardware-skills

面向嘉立创 EDA 专业版（EasyEDA Pro / `.eprj3` + CLI）的统一硬件工程 Agent Skills 仓库。

以 **嘉立创官方最新 5 个技能** 为核心，叠加 **4 个自研/收拢的工程门控与辅助链路技能**（共 9 个受管技能），作为本机全局与新机项目初始化的单一真理源（Single Source of Truth）。

---

## 目录与受管技能一览（共 9 个）

### 一、嘉立创官方上游技能（5 个，锁定于 `upstream.manifest.json`，拉取至 `vendor/`）

| 技能名 | 上游仓库 | 技能子路径 | 依赖 | 职责 |
|---|---|---|---|---|
| `easyeda-cli` | `easyeda/easyeda-cli-skill` | `.` | 无 | 通过桌面端内置 CLI 驱动嘉立创 EDA 专业版（客户端探测、Source API、`doc` 渐进查询、导出、格式校验） |
| `easyeda-schematic-review` | `easyeda/easyeda-schematic-review-skill` | `.` | 无（Node 18+） | 基于 `.enet` / CLI / Live Bridge 执行只读原理图规则与 AI 审查，产出离线 HTML 报告 |
| `easyeda-api` | `easyeda/easyeda-api-skill` | `.` | `ws` | 编辑器内 JS / 扩展开发与 WebSocket Bridge 实时调试（作为 CLI 之外的兼容兜底） |
| `easyeda-eprj3` | `easyeda/easyeda-eprj3-skill` | `.` | 无（Node 18+） | 离线/半离线 `.eprj3` 工程构建、增量记录编辑、本地 ERC/DRC/网表核对与客户端桥接 |
| `easyeda-format` | `easyeda/easyeda-format-skill` | `skill_zh-cn` | `ajv`, `ajv-formats` | 嘉立创 EDA 源码行格式规范、JSON Schema 与校验器（`validate.js` / `validate-source.js`） |

> `vendor/` 目录被 `.gitignore` 忽略，不提交上游代码与 `node_modules`，始终通过 `scripts/sync-upstream.sh` 按 `upstream.manifest.json` 精确锁定的 40 位 commit SHA 恢复。

### 二、自研与收拢技能（4 个，直接托管于 `skills/`）

| 技能名 | 路径 | 职责 |
|---|---|---|
| `hardware-workflow-gate` | `skills/hardware-workflow-gate/` | 硬件工程总纲：工具链路由、`.eprj3` 入库 Git 纪律、五阶段人工确认门控、DFM 终检清单、源与生成物边界 |
| `circuit-simulation` | `skills/circuit-simulation/` | 通用 NGSpice 批处理可重复仿真工作流，内置 `new-case.mjs` 与 `run-ngspice.mjs` 自动 `.measure` 验收器，优先衔接 `easyeda-cli` 导出 |
| `component-library-inventory` | `skills/component-library-inventory/` | 个人元件库 `/Users/jasper/元件库/inventory.json` 盘点入库与电路设计复用规范 |
| `freecad-headless-parametric-modeling` | `skills/freecad-headless-parametric-modeling/` | 无头 FreeCAD（`freecadcmd`）参数化 3D 可打印结构建模、几何切片与 STL 网格/悬垂审计 |

> 非 EDA 专属的通用硬件外设与嵌入式技能（如 `fnirsi-dps150p`、`niimbot-storage-labels`、各类嵌入式 Bring-up 技能）继续直接保留在全局 `~/.agents/skills/`，不受本仓库管理或影响。

---

## 日常使用指南

### 1. 本机首次同步与全局挂载

```bash
cd /Volumes/DataSSD/Users/jasper/Codes/hardware-skills

# 1) 按 upstream.manifest.json 拉取 5 个官方技能并安装依赖
bash scripts/sync-upstream.sh

# 2) 将全部 9 个受管技能幂等软链至 ~/.agents/skills/
#    若 ~/.agents/skills/ 下已有旧的同名实目录（例如首次迁移 component-library-inventory），
#    脚本默认拒绝静默覆盖；核验后可加 --replace-managed 自动备份并替换为软链
bash scripts/install.sh --replace-managed

# 如需同时软链到 ~/.claude/skills/：
bash scripts/install.sh --claude

# 3) 运行全链路自检（manifest、frontmatter、软链、上游依赖、CLI 探测、NGSpice 实跑验收）
node scripts/check.mjs
```

此后只要编辑本仓库 `skills/` 下的内容，所有硬件项目与 Orca worktree 中的 Agent 会通过全局软链即时生效。

### 2. 升级嘉立创官方上游技能

```bash
# 查询 5 个上游仓库最新 main HEAD，更新 upstream.manifest.json 并重新同步到 vendor/
bash scripts/sync-upstream.sh --latest

# 确认挂载与自检全部通过
bash scripts/install.sh --skip-sync
node scripts/check.mjs

# 审阅 git diff upstream.manifest.json 后提交
```

### 3. 新机器克隆任一硬件项目后的一键初始化

每个硬件业务仓库可在 `scripts/init-skills.sh` 放入本仓提供的薄引导脚本 [`templates/init-skills.sh`](templates/init-skills.sh)（并在 `.gitattributes` 合并 [`templates/hardware.gitattributes`](templates/hardware.gitattributes)）。

新机器克隆任意硬件项目后运行：

```bash
bash scripts/init-skills.sh
```

它会自动完成以下动作：
1. 优先复用本机已存在的 `/Volumes/DataSSD/Users/jasper/Codes/hardware-skills` 或 `$HOME/.local/share/hardware-skills`（亦可通过 `HARDWARE_SKILLS_DIR` 指定）；
2. 若本机尚无仓库，则自动从 `${HARDWARE_SKILLS_REPO:-https://github.com/jasper-zsh/hardware-skills.git}` 克隆到 `${HARDWARE_SKILLS_DIR:-$HOME/.local/share/hardware-skills}`；
3. 传入 `--update` 且仓库工作区干净时，自动执行 `git pull --ff-only`；
4. 调用 `scripts/install.sh` 完成上游 5 个技能同步、依赖安装及全局 `~/.agents/skills/` 软链挂载（支持透传 `--claude`、`--skip-sync`、`--replace-managed`、`--dry-run`）。

---

## 嘉立创 EDA 桌面客户端前置要求（重要）

1. **客户端版本门控（V4.1+）**
   - 嘉立创官方内置 CLI 要求 **桌面端专业版 v4.1.70+**（国内版 `lceda-pro` / 国际版 `easyeda-pro`）。
   - 完整 Source API 与写后落盘/一致性屏障需要更高版本：
     - `v4.1.83+`：原理图 `SCH_Source*` 读写 API
     - `v4.1.106+`：`SCH_SourceDocument.waitForPersistReady` / `getPersistState`
     - `v4.1.118+`：`SCH_Document.waitForAllDocsConsistent`
   - 若本机安装的仍是旧版客户端（如 `3.2.x`），`vendor/easyeda-cli/scripts/detect-easyeda-cli.sh` 会检出安装路径并明确提示版本低于 `4.1.70` / 不支持 CLI；请在启用 CLI 自动化前升级至 **嘉立创 EDA 专业版 v4.1.118+**（国内版：https://lceda.cn）。
   - 升级前若仍需连接旧版运行中客户端，可暂时通过 `easyeda-api` 的 WebSocket Bridge 作为兼容兜底。

2. **半离线/离线路径许可检查（`APP_PROJECT_DIR`）**
   - 嘉立创 EDA 专业版在半离线/离线模式下，`SYS_FileSystem` 相关文件读写 API 仅允许访问客户端 `config.json` 中 `APP_PROJECT_DIR` 列出的工程根目录及其子目录（macOS 国内版配置目录通常位于 `~/Documents/LCEDA-Pro/config.json`，国际版位于 `~/Documents/EasyEDA-Pro/config.json`）。
   - 当将 `.eprj3` 工程放入各硬件 Git 仓库（如 `<repo>/hardware/<board>/eda/<board>/<board>.eprj3`）时，请务必确认该路径的父级工作目录已加入客户端的 `APP_PROJECT_DIR`，或通过 CLI 会话内查询 `await eda.sys_FileSystem.getProjectsPaths()` 实测核验，避免文件写入被客户端拒绝或静默落到默认目录。

---

## 脚本参数速查

| 脚本 | 常用参数 | 说明 |
|---|---|---|
| `scripts/sync-upstream.sh` | `[--latest] [--force] [--skill <name>]` | 按 manifest 拉取上游技能并安装依赖，失败即退出且不留半残目录 |
| `scripts/install.sh` | `[--claude] [--skip-sync] [--replace-managed] [--dry-run] [--agents-dir <dir>] [--claude-dir <dir>]` | 幂等挂载 9 个受管技能软链，自动清理已移除的受管死链 |
| `scripts/check.mjs` | `[--repo-only]` | 零外部依赖全面自检：manifest、9 技能 frontmatter、全局软链、上游依赖、`detect-easyeda-cli.sh`、`validate*.js` 冒烟、NGSpice 真实 `.measure` 验收 |
| `templates/init-skills.sh` | `[--update] [--claude] [--skip-sync] [--replace-managed] [--dry-run]` | 放进各硬件项目 `scripts/init-skills.sh` 的新机一键引导脚本 |

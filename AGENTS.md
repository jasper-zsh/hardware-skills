# hardware-skills 仓库维护纪律

本仓库是硬件开发通用 Agent Skills 的唯一真理源（Single Source of Truth），负责统一托管 **5 个嘉立创官方上游技能**（按 `upstream.manifest.json` 锁定 commit 拉取到 `vendor/`）与 **4 个自研/收拢的 EDA 与板级设计技能**（存放在 `skills/`），并通过 `scripts/install.sh` 以幂等软链挂载到全局 `~/.agents/skills/`（可选同步至 `~/.claude/skills/`）。

## 不可违反的维护规则

1. **禁止手改 `vendor/` 下的任何上游文件**
   - `vendor/` 已被 `.gitignore` 忽略，是 `scripts/sync-upstream.sh` 按 `upstream.manifest.json` 恢复的只读运行副本。
   - 若需要升级上游技能，必须更新 `upstream.manifest.json`（可运行 `scripts/sync-upstream.sh --latest`），再通过 `scripts/sync-upstream.sh` 同步并执行 `node scripts/check.mjs` 验证。
   - 若确有本地补充约束或工作流差异，写入 `skills/hardware-workflow-gate/` 或 `skills/circuit-simulation/`，不得在 `vendor/` 打补丁。

2. **严禁将单板/业务项目信息硬编码进通用技能**
   - `skills/hardware-workflow-gate/` 与 `skills/circuit-simulation/` 面向全部硬件仓库，禁止硬编码特定业务项目名称、特定单板路径或私有硬件型号作为固定流程前提（通用示例除外）。
   - 具体项目的需求基线、接口契约、器件选型、验证报告与单板级约束，统一留在各硬件业务仓库自己的 `docs/` 与 `hardware/AGENTS.md`。

3. **受管技能清单变更必须同步检查脚本并运行自检**
   - 本仓库当前受管 **9 个技能**：
     - 上游官方（5）：`easyeda-cli`、`easyeda-schematic-review`、`easyeda-api`、`easyeda-eprj3`、`easyeda-format`
     - 本仓自研/收拢（4）：`hardware-workflow-gate`、`circuit-simulation`、`component-library-inventory`、`freecad-headless-parametric-modeling`
   - 任何新增、重命名、删除或升级技能的操作，必须同步检查 `upstream.manifest.json`、`scripts/install.sh`、`scripts/check.mjs` 与 `README.md`，并在提交前运行 `node scripts/check.mjs` 确保 100% PASS。

4. **严禁误伤全局 `~/.agents/skills/` 中的其他技能**
   - `scripts/install.sh` 仅管理本仓库声明的受管技能集合，并通过 `~/.agents/skills/.hardware-skills-managed` 追踪受管软链。
   - 非受管全局技能（如仪器驱动、标签打印、嵌入式 Bring-up 等）不属于本仓库职责范围，任何脚本不得修改、删除或覆盖它们。

5. **保持迁移技能的权威事实源约定不被破坏**
   - `skills/component-library-inventory/SKILL.md` 中的用户约定与 `/Users/jasper/元件库` 事实源路径必须原样保留。
   - `skills/freecad-headless-parametric-modeling/SKILL.md` 中的全部规范与原 `metadata`（含 `todEvolution` 来源标记）必须原样保留。

6. **脚本与模板须零第三方依赖且 fail-closed**
   - `scripts/sync-upstream.sh`、`scripts/install.sh`、`scripts/check.mjs` 与 `templates/init-skills.sh` 仅依赖 POSIX/Bash、`git`、`node`（Node 18+）与 `npm`，不引入额外全局 CLI 依赖。
   - 下载、依赖安装、软链替换出现异常时必须立即非零退出，不得静默覆盖用户目录或留下半残目录。

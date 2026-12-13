# 硬件阶段文档标准模板

以下模板用于各硬件项目的 `hardware/<board>/docs/` 与 `eda/<board>/README.md`，保持简明可审计，避免在 `AGENTS.md` 中堆积流水账。

---

## 模板 A：`hardware/<board>/eda/<board>/README.md`

```markdown
# <Board Name> EDA 工程说明

- **工程路径**：`<board>.eprj3`（半离线文件夹工程，受本项目 Git 追踪）
- **当前状态**：<阶段 3 原理图评审中 / 阶段 4 PCB 核查中 / 阶段 5 已放行打样>
- **嘉立创 EDA 客户端版本**：<如 嘉立创EDA专业版 v4.1.xxx（国内版 lceda-pro）>
- **最后验证的 Git Commit**：`<commit-sha>`
- **APP_PROJECT_DIR 核验**：<已确认当前仓库根目录位于客户端允许工程路径下>

## 检查记录

| 检查项 | 工具 / 模式 | 结果 | 日期 | 备注 |
|---|---|---|---|---|
| 原理图 ERC | 客户端 `sch_Drc.check` | 0 错误 / N 警告 | YYYY-MM-DD | |
| 原理图只读审查 | `easyeda-schematic-review`（CLI） | 0 阻塞项 | YYYY-MM-DD | 报告输出至 `output/` |
| PCB DRC | 客户端 DRC | 0 违例 | YYYY-MM-DD | 规则：板厂 4 层标准工艺 |
| 3D 机械干涉 | 导出 STEP → FreeCAD | 通过 | YYYY-MM-DD | 对应结构 commit `<sha>` |

## 已知限制与待办
- <如：尚未实测满载高温温升，待首版回板台架验证>
```

---

## 模板 B：`hardware/<board>/docs/VALIDATION.md`

```markdown
# <Board Name> 验收与放行摘要

## 1. 验收范围与批准结论
- **批准范围**：<如：Rev A 首版工程打样与基础功能联调（不含整机高低温/抗震/量产放行）>
- **对应源码 Commit**：`<git-sha>`
- **主要工具与版本**：
  - 嘉立创 EDA 专业版：`<version>`
  - NGSpice：`<version>`（如适用）
  - FreeCAD：`<version>`（如适用）

## 2. 分项核验结果

| 维度 | 状态 | 关键证据 / 指标 | 未覆盖项 |
|---|---|---|---|
| 软硬件契约一致性 | PASS / PENDING | 已对照 `docs/hardware/` 逐脚核对 | |
| 器件选型与库存 | PASS / PENDING | 复用个人库 `CMP-xxx` 共 N 项；立创 SMT 库存已复核 | 未实点库存项已标注 |
| 电路仿真（NGSpice） | PASS / N/A | 用例 `<case>` 全部 `.measure` PASS（裕量见下） | 未建模 PCB 寄生与温漂 |
| 原理图 ERC & 审查 | PASS / PENDING | ERC 0 错误；`easyeda-schematic-review` 无未决高风险项 | |
| PCB DRC & DFM | PASS / PENDING | DRC 0 违例；线宽/过孔/极性/阻抗已复核 | |
| 3D 机械与散热干涉 | PASS / PENDING | 基于最终 PCB STEP 核查外壳/连接器/风道净空 | 试片/CAD 不替代实物装机与暴晒温升 |

## 3. 关键仿真与计算裕量
- <列出核心测量值、规格上下限、裕量与核心假设>

## 4. 已知限制与回板实测计划
- <明确列出必须依赖首版实物台架验证的项目：空载/满载电流、纹波、温升、热插拔/掉电保护、接口通信稳定性等>
```

---

## 模板 C：`hardware/<board>/docs/SELECTIONS.md` 骨架

```markdown
# <Board Name> 器件选型与关键计算

## 1. 个人元件库复用评估
- 数据源：`/Users/jasper/元件库/inventory.json`（核查日期：YYYY-MM-DD）

| 功能位号 | 库存 ID | 型号 / 封装 | 持有状态 | 复用结论与核验依据 |
|---|---|---|---|---|
| | `CMP-xxxx` | | 已确认数量 / 已登记待盘点 | 可复用 / 不适用（说明原因） |

## 2. 关键器件选型（含立创 SMT 料号）

| 模块 | 位号 | 型号 | 立创料号 | 关键额定值与降额 | 选型理由与替代方案 |
|---|---|---|---|---|---|

## 3. 电源、热、压降与接口计算
- <列出输入最坏工况、效率估算、关键器件功耗与结温裕量>

## 4. NGSpice 仿真验证摘要
- <引用 `simulation/cases/<case>/` 及关键 `.measure` 结果与假设>

## 5. 待确认事项与风险
- <需要人工拍板的成本/封装/供货/性能权衡>
```

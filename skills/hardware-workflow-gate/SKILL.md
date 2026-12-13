---
name: hardware-workflow-gate
description: >-
  硬件板级与整机工程总纲与门控流程（基于嘉立创 EDA 专业版 CLI + .eprj3）。
  凡涉及硬件需求收敛、软硬件接口契约、器件选型、原理图/PCB 设计与评审、.eprj3 入库 Git 协作、
  DFM/DRC/3D 干涉核查、下单前终检、硬件目录边界与验收放行判断时必须先读取并遵守本技能。
---

# 硬件工程总纲与门控流程

本技能定义跨硬件项目通用的工程纪律、工具链路由、`.eprj3` Git 协作规范、五阶段人工确认门控与验收红线。具体项目的单板参数、接口定义、选型结论与实测记录保存在各自仓库的 `docs/` 中，不写入通用技能。

## 一、工具链路由表（以嘉立创 CLI + `.eprj3` 为核心）

根据当前任务环节，路由到对应单一职责技能，避免越权或混用旧链路（统一使用嘉立创 EDA 专业版，不使用 KiCad）：

| 场景 / 任务 | 首选技能 | 关键职责与边界 |
|---|---|---|
| 驱动桌面端专业版（v4.1.70+）读写/导出/文档查询 | `easyeda-cli` | 先跑 `detect-easyeda-cli.sh` 探测安装与版本门控；用 `doc api` / `doc format` 渐进查询签名；优先 Source API 并等待落盘/一致性屏障 |
| 离线或半离线新建、增量编辑、校验 `.eprj3` 工程 | `easyeda-eprj3` | AI 显式决定原理图/PCB 布局与关键布线，脚本负责解析引脚/焊盘几何、写入记录与本地 ERC/DRC/网表核对 |
| 查 `.esch2` / `.epcb2` / `.epan2` 行格式与校验源码 | `easyeda-format` | 查阅图元字段定义与 JSON Schema，并用 `validate.js` / `validate-source.js` 验证源码完整性 |
| 原理图只读审查与离线报告 | `easyeda-schematic-review` | 支持 CLI 模式（本地 `.eprj3`）、`.enet` 离线文件或 Bridge 模式；**严格只读**，不修改工程 |
| 编辑器内扩展开发、实时窗口调试或旧版客户端兜底 | `easyeda-api` | 仅在需要插件/实时调试或客户端低于 v4.1.70 时启用；写操作前必须实时核验 Bridge `/health`、窗口与工程/活动文档 UUID |
| 器件选型前核查个人库存与复用 | `component-library-inventory` | 选型与列 BOM 前主动检索 `/Users/jasper/元件库/inventory.json`，标注库存 ID、核验状态与缺口，不为耗库存牺牲可靠性 |
| 电源、保护、模拟与时序子电路定量验证 | `circuit-simulation` | 用 NGSpice 批处理 + 自动 `.measure` 验收（独立于 EDA 会话），不凭退出码或波形截图宣布通过 |
| PCB 导出 STEP 后的结构、外壳、干涉与散热核查 | `freecad-headless-parametric-modeling` | 无头 `freecadcmd` 参数化建模、切片量测、装配干涉/净空核查、STL 网格与悬垂审计、多视图渲染复核 |

## 二、`.eprj3` 半离线工程入项目 Git 的强制纪律

完整细则与实操命令见 [`references/eprj3-git-workflow.md`](references/eprj3-git-workflow.md)，日常操作必须死守以下红线：

1. **稳定纯英文短路径**：当前设计源固定维护在 `hardware/<board>/eda/<board>/<board>.eprj3`（纯 ASCII 短路径，无空格与中文），通过 Git 提交/分支/标签保存历史；严禁每轮复制 `vN/` 或日期目录作为第二套当前设计。
2. **`.gitattributes` 必配**：仓库根 `.gitattributes` 须纳入 `.eprj3` 规则（`*.esch2` / `*.epcb2` / `*.epan2` / `*.esym` / `*.efoo` / `*.ecfg` / `*.evar` / `*.eprj3` 标记 `linguist-generated=true text eol=lf -merge`），避免 PR diff 刷屏与错误自动合并。
3. **禁止并发修改与盲目三方合并**：同一时间只允许一个分支/worktree 编辑同一 `.eprj3` 工程；严禁多 worktree 并行改动同一电路文件后做文本三方自动合并，合并冲突必须在客户端或单线重放解决。
4. **写后等屏障、关会话再操作 Git**：通过 `easyeda-cli` Source API 修改工程后，必须等待 `SCH_SourceDocument.waitForPersistReady`（若随即读取网表/DRC 则等待 `SCH_Document.waitForAllDocsConsistent`），并执行 `session close --destroy` 关闭会话，确认磁盘文件稳定后再 `git status` / `git commit` / 切分支 / 移目录。
5. **核验 `APP_PROJECT_DIR` 写权限范围**：半离线/离线模式下，客户端 `SYS_FileSystem` 仅允许读写 `config.json` 中 `APP_PROJECT_DIR` 覆盖的工程根目录及其子目录；首次读写项目仓库内的 `.eprj3` 前，先通过 `eda.sys_FileSystem.getProjectsPaths()` 确认目录在允许范围内。
6. **制造输出不入库**：Gerber、钻孔、BOM、坐标（CPL）、导出 STEP、截图与审查 HTML 统一输出至被 `.gitignore` 排除的 `output/<用途>/`（除非具体项目明确规定了受控 `production/<发布名>/` 目录）；验收结论与工程版本元数据写入 `docs/VALIDATION.md` 与 `eda/<board>/README.md`。

## 三、五阶段人工确认门控流程

在用户明确要求开始硬件设计前，**不创建或导入 EDA 工程，不修改原理图、PCB、器件选型或仿真电路**。启动设计后按以下五阶段顺序推进，**每一阶段必须提交清晰交付物并经人工确认，方可进入下一阶段**：

1. **阶段 1 — 需求收敛与软硬件契约**
   - 跨软件/固件/驱动可见的引脚定义、电平/极性、电源轨、掉电检测、ADC 分压比、通信总线地址与机械边界，统一收敛到仓库顶层 `docs/hardware/` 作为唯一入口（其他文档只保留链接，不复制粘贴）。
   - 单板/结构细化约束写入 `hardware/<board>/docs/REQUIREMENTS.md`（分项规格放 `docs/specs/`）。
2. **阶段 2 — 器件选型、计算与 NGSpice 仿真**
   - 先调用 `component-library-inventory` 检查个人元件库可复用器件，再补选嘉立创 SMT 基础库/扩展库料号（核对在库数量、封装、耐压/温漂/工作温度等级及停产风险）。
   - 完成关键电源效率/热耗散/压降、限流保护、时序与接口电平计算；对关键模拟、电源或保护回路使用 `circuit-simulation` 运行可重复 NGSpice `.measure` 仿真。
   - 结论写入 `docs/SELECTIONS.md`（标明已确认参数、假设与未覆盖风险），提交人工确认。
3. **阶段 3 — 原理图设计与只读评审**
   - 原理图按**功能模块画框清晰排版**（电源输入、稳压、主控、接口、保护等各自成框并加标题与关键参数注释，遵循左/上输入、右/下输出信号流；规范网络标号与跨页端口）。
   - 运行客户端 ERC（`sch_Drc.check` / 界面 ERC）归零错误，再调用 `easyeda-schematic-review`（CLI 或 `.enet` 模式）执行只读规则与证据审查，输出报告到 `output/`。
   - 将 ERC 结论、审查处置项与原理图截图摘要提交人工确认（**原理图批准不自动等于 PCB 或生产放行**）。
4. **阶段 4 — PCB 布局布线与 3D 机械核查**
   - 完成板框、固定孔、禁布区、叠层与高速/差分阻抗及等长规划；按大电流回流、模拟/数字隔离、热源散热与连接器出线方向完成布局布线（自动布局、自动布线与自动 DRC 修复仅为辅助，不可替代工程复核）。
   - 客户端 DRC 达到 **0 违例**（明确豁免项须书面记录依据）。
   - 从 EDA 导出板级 3D STEP 到 `output/`，结合 `freecad-headless-parametric-modeling` 进行外壳/支架/连接器/线束弯折半径/散热风道与关键净空的 3D 实体干涉核查，提交人工确认。
5. **阶段 5 — 下单前终检与验收摘要**
   - 逐项核对 [`references/pcb-dfm-checklist.md`](references/pcb-dfm-checklist.md)：DFM 工艺能力、载流温升、直流压降、高速阻抗、器件极性/一脚标识、实测封装焊盘、丝印防上盘、BOM/立创实时库存与贴片方向。
   - 按 [`references/doc-templates.md`](references/doc-templates.md) 更新 `docs/VALIDATION.md` 与 `eda/<board>/README.md`（记录源 commit、客户端版本、ERC/DRC/审查/干涉结果、已知限制与批准范围）。

## 四、源与生成物边界及可重建规范

按**来源与能否从已提交源重建**区分入库与忽略，绝不按文件扩展名一刀切：

- **必须入库（受 Git 版本控制）**：`.eprj3` 工程源码、参数化 CAD 生成脚本、手工编辑且不可重建的原生 CAD、作为设计输入的参数 JSON、必要外部 3D 模型与回归 fixture（须注明来源、用途、校验值与适用限制）、仿真用例源码（`circuit.cir` / `expectations.json` / `README.md`）、工程与验收文档。
- **统一进入 `output/<用途>/`（`.gitignore` 忽略，不入库）**：脚本导出的 `.FCStd` / `.step` / `.stl`、脚本派生的参数 JSON、仿真日志与 `.raw` 波形、审查 HTML、渲染预览图、试输出 Gerber/BOM/CPL/截图。
- **环境与垃圾文件纪律**：临时 Python 虚拟环境统一放 `output/<用途>-venv/`；`*.FCBak`、`.DS_Store`、`__pycache__/` 一律不入库。
- **禁止隐式外部依赖**：脚本不得引用旧版本目录、本机用户绝对路径或被忽略的 `output/` 中遗留文件，必须支持从空 `output/` 目录完整重建依赖链；工具可执行路径（FreeCAD / NGSpice / EasyEDA CLI）须通过环境变量、探测脚本或命令行参数传入。
- **清理与归档边界**：清理未提交迭代材料前必须先核对并备份（Git 无法恢复未提交数据）；`archive/` 默认只读，只存明确历史档案，不作为迭代垃圾桶或当前设计依赖。
- **指令文件瘦身**：项目 `AGENTS.md` 只写规则与入口索引，不累积参数明细与迭代流水账。

## 五、验收红线

- **严禁扩大验证结论**：仅通过局部试片、局部配合、裸板 DRC、单项 NGSpice 仿真或 CAD 水密网格检查，**不得写成**整机制造、高低温/暴晒温升、抗震可靠性、防水密封、EMC 合规或量产放行。
- **严禁以旧代新**：不得把旧版 PCB 参考网格的器件数量、模型覆盖范围或检查结论直接等同于当前最终 PCB；不得为掩盖机械干涉而擅自缩减线束转弯半径、光学净空、爬电/电气间隙或散热风道。
- **如实暴露未知与风险**：未核实的规格冲突、简化仿真模型未覆盖行为、未实点库存数量及客户端/工具版本缺口，必须显式写入报告的“假设与已知限制”章节。

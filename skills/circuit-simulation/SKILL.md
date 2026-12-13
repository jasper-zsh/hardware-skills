---
name: circuit-simulation
description: 使用 NGSpice 为硬件电路建立、运行和验收可重复仿真。只要用户提到电路仿真、SPICE、NGSpice、PSpice、原厂模型兼容性、仿真超时或不收敛、工作点、DC 扫描、AC 响应、瞬态波形、电压电流功耗裕量、模拟/电源电路验证或从嘉立创 EDA 提取电路建立仿真网表，就必须使用本技能。
license: MIT
metadata:
  runtime: Requires Node.js 18+ and NGSpice CLI
  scope: global
  simulator: ngspice
---

# 电路仿真

建立可以重复运行并自动判定结果的仿真，不要只生成一张波形或只确认 NGSpice 返回零退出码。

## 工作流

1. 明确要回答的工程问题，例如最大输入下 ADC 是否过压、MOSFET 功耗是否超限、断电保持时间是否达标或滤波器截止频率是否满足要求。
2. 读取目标项目的 `docs/hardware/` 及对应单板需求/选型文档，区分已确认参数、待确认参数和为了仿真引入的假设。
3. 选择最小可验证子电路。不要尝试用 SPICE 复现整个 MCU/SoC 固件、操作系统、高速差分协议、无线射频或复杂数字状态机；把数字控制端建模成 DC、PULSE、PWL 或行为源。
4. 选择分析类型。需要语法、测量示例和常见子电路建模边界时读取 [`references/ngspice-workflows.md`](references/ngspice-workflows.md)。
5. 在 `hardware/<board>/simulation/cases/<case>/`（若项目无多层 `hardware/` 目录则在 `simulation/cases/<case>/`）创建完整网表、验收文件和说明。
6. 使用运行器执行并自动检查 `.measure` 结果。
7. 若失败，先检查模型、单位、地节点、DC 回路、初始条件和收敛性，再判断设计是否真的不满足要求。
8. 报告数值、裕量、假设和未覆盖风险。仿真通过不等于硬件已经通过评审。

## 用例结构

```text
hardware/<board>/simulation/cases/<case>/
├── circuit.cir
├── expectations.json
└── README.md
```

`circuit.cir` 必须包含分析指令和命名明确的 `.measure`。`expectations.json` 至少包含一个测量验收范围：

```json
{
  "case": "example",
  "description": "What engineering question this case answers.",
  "captureRaw": false,
  "measurements": [
    { "name": "v_out", "unit": "V", "min": 3.2, "max": 3.4 }
  ]
}
```

需要新用例骨架时使用本技能自带脚手架（`<skill-dir>` 为本技能所在目录，全局默认 `~/.agents/skills/circuit-simulation`）：

```bash
node <skill-dir>/scripts/new-case.mjs hardware/<board> <case-name> <tran|dc|ac>
```

骨架只是可运行起点，必须替换为目标电路并重新定义有工程意义的验收范围。

## 执行

本技能内置通用 NGSpice 验收运行器，任意硬件项目均可直接调用（无需项目自带运行脚本）：

```bash
node <skill-dir>/scripts/run-ngspice.mjs \
  hardware/<board>/simulation/cases/<case>/circuit.cir \
  hardware/<board>/simulation/cases/<case>/expectations.json \
  hardware/<board>/output/simulation/<case>
```

- 可通过环境变量 `NGSPICE_BIN` 指定自定义 `ngspice` 可执行文件路径（默认使用 `PATH` 中的 `ngspice`）。
- 若目标硬件仓库自行提供了 `Taskfile` 任务（如 `task hardware:<board>:simulation:run CASE=<case-name>`）或项目级封装运行器，也可继续通过项目入口调用。

> **关键约束**：NGSpice 批处理同时指定 `--rawfile` 时会跳过 `.measure`。运行器先单独执行测量验收，只有 `captureRaw: true` 时才进行第二次仿真保存 raw 波形。不要绕过运行器后仅凭退出码或波形图宣布成功。

## 原厂模型与跨仿真器验证

涉及 PSpice 模型、缺失子电路、超时、极小时间步或切换仿真器时，先读 [模型兼容性与超时诊断](references/model-compatibility.md)。

- 区分模型可下载、可解析、可完成测量、覆盖目标功能；不把任一项等同于完整验证。
- 先审计模型功能、依赖库、原厂支持的仿真器和当前运行环境。PSpice 语法兼容模式不等于在 Cadence PSpice 运行。
- 超时先记 `INCONCLUSIVE`；只延长时间复跑时保持网表、模型、容差、验收标准不变，保存哈希、耗时和独立报告。仅重跑未决用例。
- 如出现大量计算点而模拟时间几乎不前进，记录数值停滞证据，停止无界等待；CPU 忙或日志不增长均不能单独证明时间推进或不收敛。
- 不因数值问题增加硬件，不补写未知子电路后冒称完整原厂模型，不用放宽验收掩盖失败。
- 切换引擎先确认操作系统、安装及许可证。环境不可用则明确未执行；用户限定 macOS 时，不自行引入 Windows 虚拟机或远程 Windows。不要为了换引擎另起不必要的安装工程。

## 嘉立创 EDA 衔接

1. **优先通过 `easyeda-cli` 从本地 `.eprj3` 导出网表**：
   - 先按 `easyeda-cli` 技能探测桌面端安装与版本（需 v4.1.70+），从本地 `.eprj3` 工程导出 `.enet` / 网表（可直接用 `easyeda-cli` 调用 `sch_ManufactureData.getNetlistFile`，或借助 `easyeda-eprj3` 的 `scripts/eda.js netlist` 提取器件与网络连接）。
   - **明确能力边界**：嘉立创官方 `easyeda-cli` 当前不支持直接运行 SPICE 仿真，因此网表导出仅用于核对原理图连接与参数，定量仿真与自动 `.measure` 验收由本技能的 NGSpice 流程独立承接。
2. **兜底使用 `easyeda-api`（WebSocket Bridge）**：
   - 仅当工程仅在运行中编辑器窗口打开、或本机客户端低于 v4.1.70 无法运行 CLI 时，回退读取 `easyeda-api` 技能。提取前必须实时核验 Bridge `/health`、目标窗口、工程及活动文档 UUID，且不假定存在 SPICE 导出 API。
3. **无直接导出或需要隔离验证时**：
   - 依据已确认的原理图版本、器件型号、网络拓扑和原厂 SPICE 模型构建最小可验证网表，在用例 `README.md` 记录对应的工程 commit / 版本号与网络映射关系。
4. **保持仿真独立可重复**：
   - 检查模型、引脚映射、地节点 `0`、显式电源/激励源与分析指令，完整仿真保存为 `circuit.cir`；后续验收绝不依赖运行中的 EDA 窗口、CLI 会话或 Bridge 连接。
5. 历史设计仅作参考，不启用旧版已弃用 MCP；在模型与当前设计关联未核实前，不得宣称验证了新工程。

## 验收原则

- 验收边界来自器件额定值、设计目标和容差分析，而不是围绕本次仿真结果临时设置。
- 至少验证一个设计结果，不能只检查“网表可运行”。
- 对关键电源和模拟网络，逐步增加输入范围、元件容差、负载和温度边界。
- 模型缺失时使用明确标注的简化模型，并说明它不能证明哪些行为。
- 报告中的有效数字不得超过模型和元件参数能够支持的精度。

## 结果格式

完成仿真后按以下顺序报告：

```text
结论：PASS / FAIL / INCONCLUSIVE
用例：<case name and analysis>
关键结果：<measurement, limit, margin>
假设：<model and parameter assumptions>
限制：<unmodeled behavior and remaining validation>
产物：<netlist and report paths>
```

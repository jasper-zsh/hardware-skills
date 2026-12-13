# `.eprj3` 半离线工程入 Git 工作流参考

本参考说明如何在各硬件业务仓库中安全维护嘉立创 EDA 专业版（EasyEDA Pro v4.1+）`.eprj3` 文件夹工程，避免双写冲突、未落盘截断或路径权限错误。

## 1. 标准目录布局

```text
<hardware-repo>/
├── .gitattributes                            # 合并 hardware-skills/templates/hardware.gitattributes
├── .gitignore                                # 排除 hardware/**/output/、*.FCBak、.DS_Store 等
├── docs/
│   └── hardware/                             # 跨软硬件契约唯一入口（引脚/供电/总线/极性）
└── hardware/
    └── <board>/
        ├── docs/
        │   ├── REQUIREMENTS.md
        │   ├── SELECTIONS.md
        │   └── VALIDATION.md
        ├── eda/
        │   └── <board>/
        │       ├── README.md                 # 客户端版本、核验状态、已知限制
        │       └── <board>.eprj3/            # 嘉立创专业版半离线文件夹工程（纯英文短路径）
        ├── simulation/
        │   └── cases/<case>/                 # circuit.cir + expectations.json + README.md
        ├── mechanical/                       # 参数化脚本、输入 JSON、必要外部模型与 fixture
        └── output/                           # .gitignore 忽略：Gerber/BOM/CPL/STEP/STL/截图/仿真输出/venv
```

路径规则：
- `<board>` 使用纯英文小写短横线命名（如 `mainboard`、`power-board`），避免中文、空格或过深层级。
- 当前设计源只在稳定路径维护一份；历史版本靠 Git commit / tag 追溯，禁止复制 `v2/`、`2026-xx-xx/` 作为第二份当前源。

## 2. 客户端版本与 `APP_PROJECT_DIR` 前置核验

1. **探测客户端与版本门控**：
   - 运行 `easyeda-cli` 技能内置的 `scripts/detect-easyeda-cli.sh`。
   - 确认桌面端专业版 `>= v4.1.70`（支持 CLI）；使用 Source API 写操作与落盘/一致性屏障需 `>= v4.1.106`（完整 `waitForAllDocsConsistent` 需 `>= v4.1.118`）。
   - 确认运行模式为 `HALF_OFFLINE` 或 `OFFLINE`（`"<CLI>" mode query`）。
2. **核验 `APP_PROJECT_DIR`**：
   - 在半离线/离线模式下，客户端 `SYS_FileSystem` API 仅允许读写其 `config.json` 中 `APP_PROJECT_DIR` 列出的根目录及子目录。
   - 会话内调用以下只读探测确认目标仓库位于允许根目录之下：
     ```javascript
     return {
       projects: await eda.sys_FileSystem.getProjectsPaths(),
       eda: await eda.sys_FileSystem.getEdaPath(),
     };
     ```
   - 若项目仓库不在 `projects` 返回列表中，请先让用户在客户端设置中将工作区根目录加入项目路径，勿硬编码或强行写入未授权路径。

## 3. Source API 写入后的标准落盘与收口序列

`.eprj3` 具备编辑器与磁盘双向同步特性，但 Source API 写入是异步排队的。**每次写操作后，在执行任何 Git 操作、切分支、移动目录或由外部脚本读取文件前，必须按顺序完成**：

1. **等待磁盘落盘屏障**：
   ```javascript
   const persisted = await eda.sch_SourceDocument.waitForPersistReady({ projectId, timeoutMs: 60000 });
   if (!persisted.ok) throw new Error(`persist failed: ${persisted.error?.code}`);
   ```
2. **若需随即读网表/ERC/DRC，再等画布一致性屏障**（仅在原理图编辑器激活时可用）：
   ```javascript
   await eda.sch_Document.waitForAllDocsConsistent({ timeoutMs: 60000 });
   ```
3. **保存并销毁 CLI 会话**：
   - 退出前执行 `"<CLI>" session close --session <id> --destroy`，确保没有后台编辑窗口继续持有文件句柄或触发双向回写覆盖 Git 切换后的文件。
4. **校验源码格式与 Git 状态**：
   - 必要时用 `"<CLI>" format validate --file <path>` 或 `easyeda-format` 的 `node validate-source.js <file> --json` 校验源码流。
   - 运行 `git status` 检查变更范围，确认没有将 `output/`、临时缓存（如 `.tmp/`）或无关文件纳入暂存区。

## 4. `.gitattributes` 与并发合并禁令

在项目根 `.gitattributes` 合并以下规则（源模板见 `hardware-skills/templates/hardware.gitattributes`）：

```gitattributes
*.eprj3 linguist-generated=true text eol=lf -merge
*.esch2 linguist-generated=true text eol=lf -merge
*.epcb2 linguist-generated=true text eol=lf -merge
*.epan2 linguist-generated=true text eol=lf -merge
*.esym  linguist-generated=true text eol=lf -merge
*.efoo  linguist-generated=true text eol=lf -merge
*.ecfg  linguist-generated=true text eol=lf -merge
*.evar  linguist-generated=true text eol=lf -merge
*.enet  linguist-generated=true text eol=lf
```

为什么必须禁止并发修改与三方自动合并：
- `.esch2` / `.epcb2` / `.epan2` 是带逻辑时钟（`ticket`）与跨行 ID 引用（如 `COMPONENT`、`PAD_NET`、`WIRE`、`lineGroup`）的记录流。
- 即使两处改动位于不同行号，文本级三方合并也可能产生悬空引用、重复位号或坐标重叠。
- 协作纪律：对同一 `<board>.eprj3` 始终单分支/单 worktree 串行修改；若不可避免发生冲突，放弃文本自动合并，取一侧完整版本后在客户端/脚本上重放另一侧的逻辑改动，再重跑 ERC/DRC/网表核对。

## 5. 制造与评审输出边界

- 试输出 Gerber、钻孔、BOM、坐标（CPL）、3D STEP、原理图/PCB PNG 截图、`easyeda-schematic-review` HTML 报告、临时 `.enet` 网表，统一输出到 `hardware/<board>/output/<sub-task>/`。
- `output/` 必须列入 `.gitignore`，不向主分支提交大体积制造输出或临时快照；阶段结论以文本记录进 `docs/VALIDATION.md` 与 `eda/<board>/README.md`。

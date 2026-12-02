# MoonBit EPANET 项目申报书

## 1. 项目名称

MoonBit EPANET：完整兼容 EPANET 2.2 核心规范的压力管网水力、PDA、延时模拟与拉格朗日水质求解库（模块名 `lxran0813/epanet`）

## 2. 项目简介

MoonBit EPANET 是以完整兼容 EPANET 2.2 压力管网水力与单组分水质规范为最终目标、用纯 MoonBit 编写的求解库与命令行工具。项目解析标准 EPANET 2.2 `.inp` 文件（覆盖全部 10 套美制/公制单位、水泵与变效率曲线、6 类控制阀与止回阀、圆柱/`VolCurve`/`Overflow` 水池、简单 `[CONTROLS]` 与复合 `[RULES]`、`[ENERGY]` 分时电价、全部 4 类 `[MIXING]` 水池混合模型、全部 4 类 `[SOURCES]` 投加及完整 `[REACTIONS]` 动力学），基于 Todini-Pilati 全局梯度算法与最小度稀疏 LU 求解器完成稳态/延时水力与拉格朗日水质模拟，输出独立守恒审计证书、消防水力、N-1 断管排序、快照对比与离线 HTML/SVG 工程报告。核心支持 JS、Wasm-GC、Native 三个后端，基于 `moonc >= 1.0.0-rc1`，零 C FFI、零第三方运行时依赖。

## 3. 项目方向与通用性说明

- **方向**：基础科学计算库 / 工程仿真核心 / CI 审计工具。
- **通用性**：核心拓扑预检、稀疏水力求解、规则调度与拉格朗日水质内核不绑定特定管网或单位制，面向完整 EPANET 2.2 规范设计（仓库内置 Two-Loop、US EPA Net1、Hanoi、4 模型水池混合对照、101/401 节点稀疏环网及多水源多分区综合管网 `multi_zone` 等 10 个公开与工程基准）。既可作为纯 MoonBit 包直接嵌入浏览器端 Wasm-GC 数字孪生或原生服务，也可通过 `js/` 导出与 `tools/epanet.cjs` Node CLI 接入自动化回归门禁与给排水教学脚本。全量检索 `mooncakes.io`（4,130 包）与 GitHub 公开 MoonBit 仓库，生态中无同类压力管网水力或水质求解库。

## 4. 预期使用场景

1. **标准 EPANET 2.2 `.inp` 稳态/延时水力与水质求解及离线报告导出**
   导入合规 EPANET 2.2 `.inp` 文件后调用 `Network::from_inp`、`solve_steady_state`、`solve_eps` 与 `solve_water_quality`，或直接运行 `tools/epanet.cjs solve/eps/svg/report` 与 `cmd/render_report`。工具输出全网水头、压力、流速、变效率泵站电耗/峰谷电费、4 种水池混合模型（`MIXED`/`2COMP`/`FIFO`/`LIFO`）与 `[SOURCES]` 下的水龄/余氯/水源追踪及独立 `AuditCertificate`，并可导出零依赖单文件 SVG 拓扑图或含多曲线时序图与明细表的离线 HTML 工程仪表盘。
2. **爆管 N-1 事故韧性、PDA 真实供水评估与消防水力校核**
   对管网启用 Wagner PDA 后调用 `run_n1_contingency`，逐一关断管段并按关键度排序，自动识别单点断水孤岛、消除 DDA 非物理负压（如 Two-Loop 断管 `P5` 时由 DDA 的 `-2.20e6 m` 修正为物理有界与 `52.8%` 真实供水满足率）；结合 `run_fire_flow_analysis` 在全网最低余压约束下通过区间二分求出各消火栓节点精确最大可用消防流量及全网限制节点。
3. **管网改造方案的 CI 自动化回归门禁与泵站调度电费核算**
   在管网扩建、换管或调整 `[RULES]` 泵站调度策略前，用 `Network::validate` 预检拓扑断连、曲线单调性、混合参数与物理越界；运行 `solve_eps` 核算变效率水泵在 `[ENERGY]` 分时电价与峰值需量下的真实运行成本；再调用 `compare_snapshots` 按容差比对基线与候选方案的水头/流量漂移及阀门状态切换，配合 `AuditCertificate` 作为 CI 合并门禁。

## 5. 拟实现的核心功能（均已实现并通过验证）

- **EPANET 2.2 全节区解析、序列化与预检**：完整解析与 `to_inp` 往返序列化 EPANET 2.2 全部核心水力/水质节区（含多类别独立模式 `[DEMANDS]`、`[RULES]`、`[ENERGY]`、`[MIXING]`、`[SOURCES]`、`[REACTIONS]`、`GPV`、`VolCurve` 支持 `Diameter=0`、`Overflow`、`*` 空占位符、`UNBALANCED CONTINUE`、`[TIMES] STATISTIC` 与 `Demand Model PDA`），并兼容 `[TAGS]`/`[VERTICES]`/`[LABELS]`/`[BACKDROP]`/`[REPORT]`；提供 10 套 US/SI 单位换算、1-based 行号诊断与 BFS 固定水头可达性检查。
- **高精度稀疏水力求解与数值攻关**：支持 Hazen-Williams、Darcy-Weisbach（层流、C1 过渡、湍流迭代 Colebrook-White 至 `1e-13`）与 Chezy-Manning；覆盖 4 类水泵曲线、相似律调速与流率相关变效率曲线（`PUMP EFFICIENCY <curve>`）、`PRV`/`PSV`/`PBV`/`FCV`/`TCV`/`GPV`/`CV` 全阀门状态机（含 PRV+CV 同迭代防误关保护与 `UNBALANCED CONTINUE` 阻尼续算）与喷嘴。① 激活态 `PRV`/`PSV` 采用**增广拉格朗日乘子系统**取代大电导惩罚；② Wagner PDA 采用 **Todini 虚拟管段 GGA 转换**消除 `P→Pmin+` 奇异点；③ 引入 `SparseLinearBuilder` 与**近似最小度（MD）重排稀疏 LU（`solve_sparse_lu`）**，避免大管网 `O(N^2)` 稠密分配并在 401 节点含激活 PRV 环网保持 `< 1e-8` 守恒精度。
- **事件驱动 EPS、规则调度、全模型水质与多格式报告**：支持多类别 `[DEMANDS]`、`[PATTERNS]`、圆柱/`VolCurve`/`Overflow` 水池积分、事件驱动中间子步（精确捕捉半步 `AT TIME`/`AT CLOCKTIME`、水池满/空及液位控制越限时刻）、`[TIMES] STATISTIC`（`AVERAGE`/`MINIMUM`/`MAXIMUM`/`RANGE`）聚合、简单 `[CONTROLS]` 与复合 `[RULES]`、`[ENERGY]` 峰谷与需量电费；实现无扩散拉格朗日水质内核，完整覆盖 EPANET 2.2 **全部 4 种 `[MIXING]` 水池混合模型（`MIXED`、`2COMP`、`FIFO`、`LIFO`）**、**全部 4 种 `[SOURCES]` 投加（`CONCEN`、`MASS`、`FLOWPACED`、`SETPOINT`）**及 **`[REACTIONS]` 全动力学**；提供独立 `AuditCertificate`、消防水力、N-1 排序、快照 Diff、SVG 管网图、离线 HTML 仪表盘及标准 EPANET `.rpt` 文本报告导出（`tools/epanet.cjs rpt`）。
- **验证与兼容边界**：三后端 **54 项** MoonBit 测试（`--deny-warn`）、`moon fmt --check`、`moon info` `.mbti` 检查、`moon package --list` 及 Node CLI 集成测试全部通过；独立 Python+NumPy 求解器对照 7 大稳态基准（含 `pda_gpv` 与 101 节点稀疏 LU 环网 `grid_10x10`）水头最大误差 `1.42e-14 ~ 1.68e-12`，三后端最大偏差 `7.11e-15 ~ 5.65e-12`；4 模型水池混合基准 `tank_mixing` 在排水第 1 小时精确复现 `LIFO(2.000) > 2COMP(1.406) > MIXED(0.957) > FIFO(0.000)` 且三后端水质偏差 `0.000e+00`。项目已完整覆盖 EPANET 2.2 核心水力与单组分水质标准模型；超出 EPANET 2.2 规范本身的外部扩展领域（多组分反应 EPANET-MSX、水锤瞬变流 MOC、桌面 GIS/GUI 编辑器）不在本项目范围内。

## 6. 项目原创性说明

全部 `.inp` 解析与序列化器、拓扑预检器、水力物理方程、稀疏 MD-LU 与增广 GGA/虚拟管段 PDA 求解器、`[RULES]` 规则引擎、EPS 与变效率电费核算、全模型拉格朗日水质内核（含 4 种水池混合与 4 种源投加）、消防/N-1/守恒审计及 SVG/HTML 渲染器均为**原创 Clean-Room MoonBit 实现**，不拷贝或链接 EPANET C 源码或任何第三方求解库，不是既有水力引擎的代码移植。

## 7. 依赖与参考项目说明

- **运行时依赖**：无第三方依赖（仅依赖标准库 `moonbitlang/core`）。
- **规范与公开基准参考**：`US EPA EPANET 2.2` — https://github.com/USEPA/EPANET2.2 — 许可证：`MIT` / US EPA 2.2 User Manual 公有领域规范（参考 `.inp` 语法、水力/水池混合/源投加/反应/电费规范及公开示例 `Net1.inp`）；经典学术算法与基准算例（Todini & Pilati 1988、Todini 2003、Wagner et al. 1988、Colebrook 1939、Alperovits & Shamir 1977、Fujiwara & Khang 1990）完整引用见仓库 `SOURCES.md`。
- **外部离线对照工具（未链接、未拷贝、未随包分发）**：`Python 3 + NumPy`（`verification/verify_oracle.py`）— 许可证：`BSD-3-Clause`。
- **本项目许可证**：`Apache-2.0`。

## 8. GitHub 仓库与提交记录

- **仓库链接**：https://github.com/lxran0813/moonbit-epanet
- **Mooncakes 包**：https://mooncakes.io/docs/lxran0813/epanet （支持 `moon add lxran0813/epanet`）
- **提交记录**：`main` 分支现有 **24 个有效提交**（无空提交或无意义拆分），含完整 GitHub Actions 三后端检查、测试、打包与 Python+NumPy 独立对照 CI 记录。

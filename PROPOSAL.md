# MoonBit EPANET 项目申报书

## 1. 项目名称

MoonBit EPANET：EPANET 2.2 兼容压力管网水力、PDA、延时模拟与拉格朗日水质求解库（模块名 `lxran0813/epanet`）

## 2. 项目简介

MoonBit EPANET 是用纯 MoonBit 编写的压力供水管网水力、压力驱动需水（PDA）、延时模拟（EPS）及拉格朗日水质求解库与命令行工具。项目解析标准 EPANET 2.2 `.inp` 文件（覆盖全部 10 套美制/公制单位、水泵、各类控制阀、非圆柱水池曲线、简单 `[CONTROLS]` 与复合 `[RULES]` 及 `[ENERGY]` 分时电价），基于 Todini-Pilati 全局梯度算法完成稳态与延时水力求解及水龄/余氯/水源追踪，输出独立守恒审计证书、消防水力、N-1 断管排序、快照对比与离线 HTML/SVG 工程报告。核心支持 JS、Wasm-GC、Native 三个后端，基于 `moonc >= 1.0.0-rc1`，零 C FFI、零第三方运行时依赖。

## 3. 项目方向与通用性说明

- **方向**：基础科学计算库 / 工程仿真核心 / CI 审计工具。
- **通用性**：核心拓扑预检、水力矩阵求解、规则调度与拉格朗日水质内核不绑定特定管网或地区单位制，可处理任意合规 EPANET 2.2 `.inp` 管网模型（仓库内置 Alperovits & Shamir Two-Loop、US EPA Net1、Hanoi 等 7 个公开与工程基准）。既可作为纯 MoonBit 包直接嵌入浏览器端 Wasm-GC 数字孪生或原生服务，也可通过 `js/` 导出与 `tools/epanet.cjs` Node CLI 接入自动化回归门禁与给排水教学脚本。全量检索 `mooncakes.io`（4,130 包）与 GitHub 公开 MoonBit 仓库，生态中无同类压力管网水力或水质求解库。

## 4. 预期使用场景

1. **标准 `.inp` 稳态/延时水力与水质求解及离线报告导出**
   导入 EPANET 2.2 `.inp` 文件后调用 `Network::from_inp`、`solve_steady_state`、`solve_eps` 与 `solve_water_quality`，或直接运行 `tools/epanet.cjs solve/eps/svg/report` 与 `cmd/render_report`。工具在毫秒级输出全网水头、压力、流速、泵站电耗/峰谷电费、水龄/余氯衰减及独立 `AuditCertificate`，并可导出零依赖单文件 SVG 拓扑图或含多曲线时序图与明细表的离线 HTML 工程仪表盘。
2. **爆管 N-1 事故韧性、PDA 真实供水评估与消防水力校核**
   对既有管网启用 Wagner PDA 后调用 `run_n1_contingency`，逐一关断管段并按关键度排序，自动识别单点断水孤岛、消除 DDA 极端非物理负压（如 Two-Loop 断管 `P5` 时由 DDA 的 `-2.20e6 m` 修正为物理有界与 `52.8%` 真实供水满足率）；结合 `run_fire_flow_analysis` 在全网最低余压约束下通过区间二分求出各消火栓节点精确最大可用消防流量及全网限制节点。
3. **管网改造方案的 CI 自动化回归门禁与峰谷电费核算**
   在管网扩建、换管或调整 `[RULES]` 泵站调度策略前，用 `Network::validate` 预检拓扑断连、曲线单调性与物理越界；运行 `solve_eps` 核算 `[ENERGY]` 分时电价与峰值需量电费；再调用 `compare_snapshots` 按指定水头与流量容差比对基线与候选方案的水头/压力/流量漂移及阀门状态切换，配合 `AuditCertificate` 质量与能量守恒残差作为 CI 合并门禁。

## 5. 拟实现的核心功能（均已实现并通过验证）

- **输入、序列化与预检**：完整解析 EPANET 2.2 核心节区（含 `[RULES]`、`[ENERGY]`、`GPV`、`VolCurve` 与 `Demand Model PDA`），支持全部 10 套 US/SI 单位自动换算、1-based 行号与节区错误诊断、无损 `Network::to_inp` 往返序列化，以及基于 BFS 的固定水头可达性检查（精准定位孤岛节点 `DisconnectedNetwork`）。
- **水力求解与数值攻关**：支持 Hazen-Williams、Darcy-Weisbach（层流 Hagen-Poiseuille、过渡区 C1 三次平滑、湍流迭代 Colebrook-White 至 `1e-13`）与 Chezy-Manning 及局部水头损失；覆盖 4 类水泵曲线与相似律调速、`PRV`/`PSV`/`PBV`/`FCV`/`TCV`/`GPV`/`CV` 全阀门状态机与压力相关喷嘴。针对激活态 `PRV`/`PSV` 采用**增广拉格朗日乘子线性系统**消除大电导惩罚病态；针对 Wagner PDA 采用 **Todini 虚拟管段 GGA 转换**消除 `P→Pmin+` 导数奇异点与跨区震荡。
- **延时模拟、规则调度、水质与审计**：支持 `[PATTERNS]`、圆柱及 `VolCurve` 变截面水池容积积分与液位保护、简单 `[CONTROLS]` 与复合 `[RULES]`（`AND` 优先于 `OR`、按 `PRIORITY` 逐级覆盖）、`[ENERGY]` 逐泵利用率与峰谷/需量电费；实现无数值扩散拉格朗日水团追踪（水龄、一阶主体/管壁余氯衰减、水源追踪与 CSTR 水池混合）；提供独立 `AuditCertificate`、消防水力、N-1 排序、快照 Diff、SVG 管网图与离线 HTML 仪表盘。
- **验证与明确边界**：三后端 **38 项** MoonBit 单元测试（`--deny-warn`）、`moon fmt --check`、`moon info` `.mbti` 检查、`moon package --list` 及 Node CLI 集成测试全部通过；独立 Python+NumPy 求解器对照 6 大稳态基准（含 `pda_gpv`）水头最大误差 `1.42e-14 ~ 9.10e-13`，JS/Wasm-GC/Native 三后端最大交叉偏差 `7.11e-15 ~ 7.53e-13`。不支持多组分反应（EPANET-MSX）、水锤瞬变流（MOC）、变效率水泵曲线、非 `MIXED` 分层水池及万级节点稀疏 Cholesky AMD 重排求解。

## 6. 项目原创性说明

全部 `.inp` 解析与序列化器、拓扑预检器、水力物理方程、增广 GGA 与虚拟管段 Wagner PDA 求解器、`[RULES]` 规则引擎、EPS 与电费核算、拉格朗日水质内核、消防/N-1/守恒审计及 SVG/HTML 渲染器均为**原创 Clean-Room MoonBit 实现**，不拷贝或链接 EPANET C 源码或任何第三方求解库，不是既有水力引擎的代码移植。

## 7. 依赖与参考项目说明

- **运行时依赖**：无第三方依赖（仅依赖标准库 `moonbitlang/core`）。
- **规范与公开基准参考**：`US EPA EPANET 2.2` — https://github.com/USEPA/EPANET2.2 — 许可证：`MIT` / US EPA 2.2 User Manual 公有领域规范（参考 `.inp` 语法、单位换算、控制语义及公开示例 `Net1.inp`）；经典学术算法与基准算例（Todini & Pilati 1988、Wagner et al. 1988、Colebrook 1939、Alperovits & Shamir 1977、Fujiwara & Khang 1990）完整引用见仓库 `SOURCES.md`。
- **外部离线对照工具（未链接、未拷贝、未随包分发）**：`Python 3 + NumPy`（`verification/verify_oracle.py`）— 许可证：`BSD-3-Clause`。
- **本项目许可证**：`Apache-2.0`。

## 8. GitHub 仓库与提交记录

- **仓库链接**：https://github.com/lxran0813/moonbit-epanet
- **提交记录**：`main` 分支现有 **15 个有效提交**（无空提交或无意义拆分），含完整 GitHub Actions 三后端检查、测试、打包与 Python+NumPy 独立对照 CI 记录。

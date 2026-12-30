# MoonBit EPANET 项目申报书

## 1. 项目名称

MoonBit EPANET：完整兼容 EPANET 2.2 核心规范的压力管网水力、PDA、延时模拟与拉格朗日水质求解库（模块名 `lxran0813/epanet`）

## 2. 项目简介

MoonBit EPANET 是以完整兼容 EPANET 2.2 压力管网水力与单组分水质规范为最终目标、用纯 MoonBit 编写的求解库与命令行工具。项目解析标准 EPANET 2.2 `.inp` 文件（覆盖全部 10 套美制/公制单位、多类别独立模式 `[DEMANDS]`、水泵与变效率曲线、6 类控制阀与止回阀、圆柱/`VolCurve`/`Overflow` 水池、简单 `[CONTROLS]` 与复合 `[RULES]`、`[ENERGY]` 分时电价、全部 4 类 `[MIXING]` 水池混合模型、全部 4 类 `[SOURCES]` 投加及完整 `[REACTIONS]` 动力学），基于 Todini-Pilati 全局梯度算法、事件驱动 EPS 与最小度稀疏 LU 求解器完成稳态/延时水力与拉格朗日水质模拟，输出独立守恒审计证书、消防水力、N-1 断管排序、快照对比、离线 HTML/SVG 与标准 EPANET `.rpt` 工程报告。核心支持 JS、Wasm-GC、Native 三个后端，基于 `moonc >= 1.0.0-rc3`，零 C FFI、零第三方运行时依赖。

## 3. 项目方向与通用性说明

- **方向**：基础科学计算库 / 工程仿真核心 / CI 审计工具。
- **通用性**：核心拓扑预检、稀疏水力求解、规则调度与拉格朗日水质内核不绑定特定管网或单位制，面向完整 EPANET 2.2 规范设计（仓库内置 Two-Loop、US EPA Net1、Hanoi、4 模型水池混合对照、101/401/1,025 节点稀疏环网及多水源多分区综合管网 `multi_zone` 等 11 个公开与工程基准）。既可作为纯 MoonBit 包直接嵌入浏览器端 Wasm-GC 数字孪生或原生服务，也可通过 `js/` 导出与 `tools/epanet.cjs` Node CLI 接入自动化回归门禁与给排水教学脚本。截至 **2026-12-28**，全量按概念与同义词检索 `mooncakes.io`（**4,936** 个已发布包）与 GitHub 公开 MoonBit 仓库，生态中无同类压力管网水力或水质求解库（相邻科学计算包分属不同领域：`ChrisTu117/moonprop` 面向 IAPWS-IF97 水蒸汽热物性、`castiel-io/tethys@0.2.1` 面向海洋水文潮汐、`jqlssg/moonkinetics@0.1.0` 面向随机化学主方程）。

## 4. 预期使用场景

1. **标准 EPANET 2.2 `.inp` 稳态/延时水力与水质求解及多格式报告导出**
   导入合规 EPANET 2.2 `.inp` 文件后调用 `Network::from_inp`、`solve_steady_state`、`solve_eps` 与 `solve_water_quality`，或直接运行 `tools/epanet.cjs solve/eps/svg/report/rpt` 与 `cmd/render_report`。工具输出全网水头、压力、流速、变效率泵站电耗/峰谷电费、4 种水池混合模型（`MIXED`/`2COMP`/`FIFO`/`LIFO`）与 `[SOURCES]` 下的水龄/余氯/水源追踪及独立 `AuditCertificate`，并可导出零依赖单文件 SVG 拓扑图、离线 HTML 工程仪表盘及标准 EPANET `.rpt` 文本报告。
2. **爆管 N-1 事故韧性、PDA 真实供水评估与消防水力校核**
   对管网启用 Wagner PDA 后调用 `run_n1_contingency`，逐一关断管段并按关键度排序，自动识别单点断水孤岛、消除 DDA 非物理负压（如 Two-Loop 断管 `P5` 时由 DDA 的 `-2.20e6 m` 修正为物理有界与 `52.8%` 真实供水满足率）；结合 `run_fire_flow_analysis` 在全网最低余压约束下通过区间二分求出各消火栓节点精确最大可用消防流量及全网限制节点。
3. **管网改造方案的 CI 自动化回归门禁与泵站调度电费核算**
   在管网扩建、换管或调整 `[RULES]` 泵站调度策略前，用 `Network::validate` 预检拓扑断连、曲线单调性、混合参数与物理越界；运行 `solve_eps` 核算变效率水泵在 `[ENERGY]` 分时电价与峰值需量下的真实运行成本及 `[TIMES] STATISTIC` 统计；再调用 `compare_snapshots` 按容差比对基线与候选方案的水头/流量漂移及阀门状态切换，配合 `AuditCertificate` 作为 CI 合并门禁。

## 5. 拟实现的核心功能（均已实现并通过验证）

- **EPANET 2.2 全节区解析、序列化与预检**：完整解析与 `to_inp` 往返序列化 EPANET 2.2 全部核心水力/水质节区（含多类别独立模式 `[DEMANDS]`、`[RULES]`、`[ENERGY]`、`[MIXING]`、`[SOURCES]`、`[REACTIONS]`、`GPV`、`VolCurve` 支持 `Diameter=0`、`Overflow`、`*` 空占位符、`UNBALANCED CONTINUE`、`HEADERROR`/`FLOWCHANGE`/`DAMPLIMIT`/`CHECKFREQ`/`MAXCHECK`/`DIFFUSIVITY`/`TOLERANCE`、`[TIMES] RULE TIMESTEP`/`STATISTIC` 与 `Demand Model PDA`），并兼容 `[TAGS]`/`[VERTICES]`/`[LABELS]`/`[BACKDROP]`/`[REPORT]`；支持 UTF-8 BOM 自动剥离与 10 套 US/SI 单位换算，对未知/冲突语义指令（如冲突 `PRESSURE` 单位、`HYDRAULICS USE` 及 `[OPTIONS]`/`[TIMES]`/`[REACTIONS]`/`[ENERGY]` 异常项）严格 Fail-Closed 并返回 1-based 行号诊断，配合 BFS 固定水头可达性检查。
- **高精度稀疏水力求解与数值攻关**：支持 Hazen-Williams、Darcy-Weisbach（层流、C1 Hermite 过渡、湍流迭代 Colebrook-White 至 `1e-13` 与**解析隐函数导数 `df/dRe`**）与 Chezy-Manning；覆盖 4 类水泵曲线（含定功率 `SPEED^3` 相似律与流率相关变效率曲线 `PUMP EFFICIENCY <curve>`）、`PRV`/`PSV`/`PBV`/`FCV`/`TCV`/`GPV`/`CV` 全阀门状态机（含死端 `PSV` 防奇异解耦、`PBV`/`TCV` 强制 `OPEN` 分支与 `DAMPLIMIT`/`UNBALANCED CONTINUE` 阻尼续算）与喷嘴。① 激活态 `PRV`/`PSV`/`PBV` 采用**增广拉格朗日乘子系统**取代大电导惩罚；② Wagner PDA 采用 **Todini 虚拟管段 GGA 转换**消除 `P→Pmin+` 奇异点；③ 引入 `SparseLinearBuilder`、**可缓存近似最小度（MD）重排 + 扁平稀疏累加器（SPA）稀疏 LU（`solve_sparse_lu_with_perm`）**、EPS 步间热启动与 `O(N+M)` 连续性检验，在 **1,025 节点 / 1,985 管段**含激活 PRV 环网（`grid_32x32`）仅 7 次迭代即达 `8.91e-10` 守恒精度，Native Release 端到端仅 **`87.4 ms`**（较旧版哈希表 LU 提速 5.34 倍）。
- **事件驱动 EPS、规则调度、全轨迹耦合传质水质与多格式报告**：支持多类别 `[DEMANDS]`、`[PATTERNS]`、圆柱（含 `MinVol`）/`VolCurve`/`Overflow` 水池积分、事件驱动中间子步（精确捕捉半步 `[CONTROLS]`/`[RULES]` 时间事件、步内节点压力开关 `pswitch`、防抖动 `RULE TIMESTEP` 水池液位越限及满/空事件，完整保留 `hydraulic_steps` 轨迹）、`[TIMES] STATISTIC` 聚合、复合 `[RULES]`（含实时 `SETTING` 条件与 `IS ABOVE`/`IS BELOW`）与 `[ENERGY]` 峰谷/需量电费；无扩散拉格朗日水质内核按**流向拓扑序（Kahn DAG）**沿完整事件轨迹推进（消除短管链相位滞后，精确耦合半步开关事件与 `Report Start > 0`），完整实现 **EPANET 2.2 Sherwood 边界层传质管壁反应模型（`kf`）**、**全部 4 种 `[MIXING]` 水池混合模型（`MIXED`、`2COMP`、`FIFO`、`LIFO`）**、**全部 4 种 `[SOURCES]` 投加（含水库 `MASS` 源）**及 **`[REACTIONS]` 全动力学**；提供独立 `AuditCertificate`、消防水力、N-1 排序、快照 Diff、SVG 管网图、离线 HTML 仪表盘及标准 EPANET `.rpt` 文本报告导出。
- **验证与兼容边界**：三后端 debug 与 `--release` 双模式 **143 项** MoonBit 测试（含白盒不变式、10 单位制物理不变性、Fail-Closed 解析与审计证书拒绝测试及 `README.mbt.md` 可执行文档测试，`--deny-warn`，全仓非测试 `.mbt` 零 `unwrap()`/`panic()`/`abort()`/`Err(_)=>()`)、`moonc >= 1.0.0-rc3` 门禁、`moon fmt --check`、`.mbti` 接口校验、Mooncakes 包归档 + 9 项变异拒绝与 `.moonignore` 门禁、26 项 CLI 契约（含 `moonbit.epanet.v1` schema、`validate`/`diff`、`--stdin` 与 `--exclusive` 原子写）及独立外部包消费者三后端实跑（`examples/public_consumer`）全部通过。**实测对照美国 EPA / OWA 官方 EPANET 2.2 C 引擎（`ENepanet(version=2.2)`）覆盖全部 20 项算例与专项回归**（7 大 `.inp` 基准 + 13 项专项一致性回归）：`net1` 24h 水头偏差 `8.15e-3 ft` / 余氯偏差 `0.0080 mg/L`、`rules_tariff` 规则调度水头偏差 `2.94e-4 m`、`tank_mixing` 四模型水质偏差 `0.0093 mg/L`、`multi_zone` 综合管网水头偏差 `2.00e-3 m` / 余氯偏差 `0.0133 mg/L`，4 类 `[SOURCES]` 隔离与 `ORDER WALL 0`/达西 `ROUGHNESS CORRELATION`/`MinVol`/步内压力开关/全阀门与定功率泵均对齐至 `10^-8 ~ 10^-3`；独立 Python+NumPy 求解器 7 基准精度达 `1.42e-14 ~ 1.95e-12`，1,025 节点 `grid_32x32` 三后端最大偏差 `1.70e-11 m`（Native Release 端到端 `87.4 ms`）；详见 `VALIDATION.md`。超出 EPANET 2.2 规范本身的外部扩展领域（多组分反应 EPANET-MSX、水锤瞬变流 MOC、桌面 GIS/GUI 编辑器）不在本项目范围内。

## 6. 项目原创性说明

全部 `.inp` 解析与序列化器、拓扑预检器、水力物理方程、稀疏 MD-LU 与增广 GGA/虚拟管段 PDA 求解器、`[RULES]` 规则引擎、事件驱动 EPS 与变效率电费核算、全模型拉格朗日水质内核（含 4 种水池混合与 4 种源投加）、消防/N-1/守恒审计及 SVG/HTML/文本 `.rpt` 渲染器均为**原创 Clean-Room MoonBit 实现**，不拷贝或链接 EPANET C 源码或任何第三方求解库，不是既有水力引擎的代码移植。

## 7. 依赖与参考项目说明

- **运行时依赖**：无第三方依赖（仅依赖标准库 `moonbitlang/core`）。
- **规范参考与基准数据来源（零拷贝第三方源码或第三方 `.inp` 文件）**：EPANET 2.2 规范参考 `OpenWaterAnalytics/EPANET`（https://github.com/OpenWaterAnalytics/EPANET ，`MIT`）、`USEPA/EPANET2.2`（https://github.com/USEPA/EPANET2.2 ，`SRC_engines/LICENSE` 为 `MIT`）及美国 EPA 官方手册 `EPA/600/R-20/133`（17 U.S.C. § 105 美国联邦政府公有领域）。仓库 11 个基准分为三类：① 8 个原创合成算例（`three_reservoir`/`prv_darcy`/`pda_gpv`/`rules_tariff`/`tank_mixing`/`grid_10x10`/`grid_32x32`/`multi_zone`，Apache-2.0）；② `net1` 仅重编码美国 EPA 联邦公有领域教学网络参数（Rossman 2000/2020，17 U.S.C. § 105，并在 `NOTICE` 完整保留上游 MIT 版权与许可正文以兼顾跨法域完备性）；③ `two_loop`/`hanoi` 仅为按学术文献（Alperovits & Shamir 1977、Savic & Walters 1997、Fujiwara & Khang 1990）公开物理尺寸原创编写的 `.inp` 算例（详见 `SOURCES.md` 与 `NOTICE`）。
- **外部离线对照引擎（未链接、未拷贝、未随包分发）**：第三方 `Python 3 + NumPy`（`BSD-3-Clause`）及 `WNTR 1.5.0`（`Revised BSD-3-Clause`，调用官方编译版 EPANET 2.2 C 引擎）仅在离线开发与 CI 环境临时安装运行，且 `.moonignore` 已将 `verification/` 离线校验脚本目录完全排除在 Mooncakes 发布归档之外（由 `tools/verify-package.py` 在 CI 中持续拦截校验）。
- **本项目许可证**：`Apache-2.0`（根目录 `LICENSE` 为 OSI 官方 `https://www.apache.org/licenses/LICENSE-2.0.txt` 逐字节原文，`.gitattributes` 锁定 LF 且 CI 持续校验 SHA-256；`>= 0.4.1` 全部已发布版本均附完整 `LICENSE` 与 `NOTICE` 归属及数据来源说明）。

## 8. GitHub 仓库与提交记录

- **仓库链接**：https://github.com/lxran0813/moonbit-epanet
- **Mooncakes 包**：https://mooncakes.io/docs/lxran0813/epanet （已发布 `lxran0813/epanet@0.8.4`，支持 `moon add lxran0813/epanet@0.8.4`）
- **提交记录**：`main` 分支现有 **52 个有效提交**（无空提交或无意义拆分），含完整 GitHub Actions 全门禁 CI 记录（`v0.8.4` 主干 Run `52773797181` 在 `moonc >= 1.0.0-rc3` 下 17/17 全部通过，含 143 项三后端 debug + `--release` 双模式测试、9 项包归档变异与 `.moonignore` 门禁、26 项 CLI 契约、外部包三后端实跑、`LICENSE` SHA-256 校验、Python+NumPy 及 20 项官方 EPANET 2.2 C 引擎交叉验证）。

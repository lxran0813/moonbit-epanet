# MoonBit EPANET 项目申报书

## 1. 项目基本信息

- **项目名称**：MoonBit EPANET — 纯 MoonBit 压力管网水力、延时模拟与拉格朗日水质求解引擎
- **参赛账号与仓库**：`lxran0813` — [https://github.com/lxran0813/moonbit-epanet](https://github.com/lxran0813/moonbit-epanet)
- **模块名称**：`lxran0813/epanet`
- **版本与工具链**：`v0.1.0`；`moonc v1.0.0-rc1+3c0520448`（满足 `>= 1.0.0-rc1`）
- **支持后端**：JavaScript（JS）、WebAssembly GC（Wasm-GC）、Native 三后端全支持，**零 C FFI、零第三方运行时依赖**（仅依赖 `moonbitlang/core`）
- **开源许可证**：Apache-2.0（OSI 认可开源许可）
- **项目方向**：基础科学计算库 / 工程仿真核心 / 开发者与 CI 审计工具

---

## 2. 立项背景与生态增量（零撞车调研）

检索截至 2026-11-29 的 `mooncakes.io` 全量 **4,130 个**已发布包及 GitHub 上 `language:MoonBit` 公开仓库后确认：MoonBit 生态中尚无任何 **EPANET `.inp` 解析器、压力供水管网水力求解器（Hazen-Williams / Darcy-Weisbach / Chezy-Manning）或管网水质输运引擎**（完全区别于已有电路仿真、配电网潮流、过程安全泄放阀或二维流体演示包），属于彻底空白的基础工程软件领域。

全球市政给排水规划、智慧水务数字孪生、消防水力校核及高校给排水教学均以美国环保署 **EPANET 2.2** 为事实标准。传统浏览器与边缘端运行 EPANET 依赖 Emscripten 封装 1990 年代 C 代码，全局状态隐式耦合、缺少类型化诊断与守恒审计。本项目以原生 MoonBit 1.0 完整实现可嵌入、不可变接口、自带独立守恒审计证书的现代水力与水质内核。

---

## 3. 核心功能与技术攻关

### 3.1 完整 EPANET 2.2 `.inp` 互操作与预检（`inp_parser.mbt`、`inp_writer.mbt`、`validate.mbt`）
- 解析全部核心节区：`[TITLE]`、`[JUNCTIONS]`、`[RESERVOIRS]`、`[TANKS]`、`[PIPES]`、`[PUMPS]`、`[VALVES]`、`[EMITTERS]`、`[PATTERNS]`、`[CURVES]`、`[DEMANDS]`、`[STATUS]`、`[CONTROLS]`、`[QUALITY]`、`[REACTIONS]`、`[ENERGY]`、`[TIMES]`、`[OPTIONS]`、`[COORDINATES]`、`[END]`。
- 支持全部 10 套美制（`CFS`/`GPM`/`MGD`/`IMGD`/`AFD`）与公制 SI（`LPS`/`LPM`/`MLD`/`CMH`/`CMD`）单位体系自动换算；提供 1-based 精确行号与节区错误诊断、无损往返序列化 `to_inp`，以及 BFS 固定水头可达性检查（求解前精准定位孤岛节点 `DisconnectedNetwork`）。

### 3.2 Todini-Pilati 全局梯度算法（GGA）与增广拉格朗日阀门求解（`hydraulics.mbt`、`linear.mbt`、`solver.mbt`）
- **三种经典水头损失物理模型**：Hazen-Williams、Chezy-Manning 及 Darcy-Weisbach（层流 Hagen-Poiseuille $f=64/Re$、过渡区 $C^1$ 三次平滑插值、湍流 Swamee-Jain 初值 + Newton 迭代求解隐式 **Colebrook-White** 方程至 $10^{-13}$ 精度），叠加局部水头损失 $K_m v^2/(2g)$。
- **技术攻关 — 增广矩阵精确阀门约束**：传统 EPANET 用超大电导惩罚项近似激活态减压阀（PRV）/ 持压阀（PSV），易导致雅可比条件数恶化；本项目采用**增广拉格朗日乘子线性系统**（将激活态 PRV/PSV 流量作为显式未知量联立求解），配合列选主元缩放高斯消去，实现 $10^{-14}$ 级质量守恒与精确控压，且支持 PRV/PSV/PBV/FCV/TCV 全状态机切换与止回阀（CV）防倒流。
- **水泵与喷嘴模型**：支持定功率泵、1 点标准设计曲线、3 点幂律拟合曲线、多点分段线性曲线（含相似律调速与关死扬程检测、轴功率/电功率 kW 计算）及压力相关喷嘴/漏损（`EMITTERS`）。

### 3.3 延时水力模拟（EPS）与拉格朗日水质输运（`eps.mbt`、`quality.mbt`）
- 支持多时段需水/水头/转速 `[PATTERNS]`、圆柱形水池容积积分与高/低液位自动截断保护、节点液位/压力与时间/时刻 `[CONTROLS]` 及累计泵站电耗（kWh）。
- 原生实现**拉格朗日水团分段追踪（Lagrangian Parcel Tracking）**水质内核：无数值扩散地求解管网**水龄（Age）**、**一阶余氯衰减（Bulk + Wall 反应 + 水池完全混合 CSTR + 管段流向反转自动翻转水团队列）**及**水源追踪（Trace %）**。

### 3.4 工程审计闭环与纯 MoonBit SVG 可视化（`audit.mbt`、`svg.mbt`）
- **独立守恒审计证书（`AuditCertificate`）**：每次求解完成后，脱离求解器内部矩阵，直接由原始节点水头与管段流量独立重算全部节点质量残差与管段能量/控压残差，明确标记负压节点、关闭管段与激活阀门。
- **消防水力校核（`run_fire_flow_analysis`）**：按全网最低余压约束校核各消火栓节点达标情况，并通过区间二分求精确最大可用消防流量。
- **N-1 断管事故韧性审计（`run_n1_contingency`）**：逐一关断管段，自动识别单点断水孤岛与最大压降并按关键度排序。
- **快照回归比对（`compare_snapshots`）**：支持基线与候选方案的水头/压力/流量/状态变化 CI 门禁。
- **纯 MoonBit 零依赖 SVG 管网图渲染（`render_hydraulic_svg`）**：按压力着色节点、按流速缩放管径与流向箭头，无坐标时自动回退确定性圆周布局。

---

## 4. 工程验证与独立对照基准

项目构建了完整的本地与 CI 自动化验证闭环（`.github/workflows/ci.yml`）：

1. **格式、接口与严格静态检查**：`moon fmt --check`、`moon info`（`.mbti` 规范接口生成）、`moon check --target all --deny-warn` 全量通过（0 警告、0 错误）。
2. **三后端单元测试全覆盖**：6 组测试文件共 **29 项**领域与边界测试（覆盖单位换算、解析与行号错误、Colebrook-White 精度、解析解单管/并联/三水库、5 类阀门状态转换、4 类水泵曲线、24h EPS 与水池/控制、解析塞流余氯衰减、水源追踪 100% 守恒、消防水力、N-1 断管排序、快照回归与 SVG 渲染），在 **JS、Wasm-GC、Native** 三后端全部通过（29/29）。
3. **独立 Python + NumPy 参考求解器对照（`verification/verify_oracle.py`）**：完全独立编写 Python + NumPy 耦合非线性 Newton-Raphson 求解器，并直接调用 MoonBit 编译生成的 JS / Wasm-GC / Native 三个 Release 产物对照 5 大经典行业基准算例：

| 经典基准管网 | 规模（节点/管段） | 水力模型 / 单位 | GGA 迭代 | 与独立 Python+NumPy 最大水头误差 | 与独立 Python+NumPy 最大流量误差 | JS / Wasm-GC / Native 三后端最大偏差 | 守恒审计 |
| --- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| Alperovits & Shamir (1977) Two-Loop | 7 / 8 | H-W / CMH | 5 | `9.10e-13 m` | `7.50e-12 CMH` | `2.27e-13 m` | 通过 |
| 经典三水库汇流（Darcy-Weisbach） | 4 / 3 | D-W / LPS | 8 | `7.11e-14 m` | `2.80e-12 LPS` | `2.84e-14 m` | 通过 |
| 多压区 PRV + 止回阀（Darcy-Weisbach） | 6 / 6 | D-W / LPS | 4 | `1.42e-14 m` | `8.53e-14 LPS` | `2.84e-14 m` | 通过 |
| US EPA EPANET 2.2 Net1（t=0 稳态） | 11 / 13 | H-W / GPM | 5 | `2.27e-13 ft` | `2.23e-10 GPM` | `5.68e-13 ft` | 通过 |
| Fujiwara & Khang (1990) Hanoi 市政环网 | 32 / 34 | H-W / CMH | 6 | `5.19e-13 m` | `6.37e-11 CMH` | `7.53e-13 m` | 通过 |

4. **真实研发纠错记录（Verification Loop 实证）**：边界测试 `edge_cases_test.mbt` 在首轮验证中实际拦截了串联单支路 FCV 初始设为 `Active` 导致零电导奇异矩阵的真实缺陷，随后对齐 EPANET 2.2 规范将 FCV 初始态修正为 `Open`（仅在流量超限时动态切入 `Active`），并重新通过全量三后端回归与独立对照。
5. **可运行示例与打包验收**：内置 4 个纯 MoonBit 三后端可执行程序（`cmd/main`、`cmd/solve_benchmark`、`cmd/audit_suite`、`cmd/render_svg`）、Node.js 文件 CLI（`tools/epanet.cjs`）及 3 个标准 `.inp` 样例文件；`moon package --list` 打包通过，可直接生成 Mooncakes.io 发布包。

---

## 5. 原创性、合规性与边界声明

- **原创性**：全部 `.inp` 解析器、水力物理方程、增广 GGA 求解器、EPS、拉格朗日水质内核、消防/N-1 审计与 SVG 渲染器均为**原创 MoonBit 代码**，未拷贝或链接 EPANET C 源码或其他第三方求解库。
- **开源合规与溯源**：本项目采用 **Apache-2.0** 许可；算法论文及公有领域/学术基准数据来源（US EPA Net1、Alperovits & Shamir 1977、Fujiwara & Khang 1990）均在 `SOURCES.md` 中完整注明。离线对照脚本使用的 Python NumPy 仅作测试校验，不随 MoonBit 包分发。
- **明确边界**：当前聚焦需求驱动稳态与延时水力、常规阀门/水泵/水池与单组分拉格朗日水质；暂不包含压力驱动需水（PDA）、通用阀门 GPV、非圆柱变截面水池曲线、复杂复合规则 `[RULES]`、多组分化学反应（MSX）、水锤瞬变流（MOC）及万级节点稀疏重排优化。

# MoonBit EPANET (`lxran0813/epanet`) — 项目申报书

## 1. 项目基本信息（对应大赛章程第 5.1 节全部必填项）

- **项目名称**：MoonBit EPANET（模块 `lxran0813/epanet`）
- **项目简介**：面向市政给水管网与工业压力管网的纯 MoonBit（`moonc >= 1.0.0-rc1`）EPANET 2.2 兼容水力、压力驱动需水（PDA）、延时模拟（EPS）、复合规则调度与拉格朗日水质求解引擎，自带独立守恒审计证书与零依赖离线 HTML/SVG 工程仪表盘；JS / Wasm-GC / Native 三后端全支持，零 C FFI、零第三方运行时依赖。
- **项目方向与通用性**：基础科学计算库 / 工程仿真内核 / CI 审计工具。管网 `.inp` 建模、水力守恒求解、泵站峰谷电费优化与供水安全校核适用于市政水务、工业循环水、园区消防及高校给排水教学，可作为通用库直接嵌入浏览器端 Wasm-GC 数字孪生、Node.js/Edge 服务端与原生命令行。
- **原创与参考声明**：**完全原创的 Clean-Room MoonBit 实现**，未拷贝或链接任何 C/C++/Python 求解器源码；协议规范与核心数值算法参考开源与公有领域文献。
- **参考项目与规范**：
  1. **US EPA EPANET 2.2**（[https://github.com/USEPA/EPANET2.2](https://github.com/USEPA/EPANET2.2)，MIT / US EPA 2.2 User Manual 公有领域规范）—— 参考 `.inp` 文件语法、10 套单位换算、阀门/规则/电费语义及公开算例 `Net1.inp`；
  2. 经典学术文献：Todini & Pilati (1988) 全局梯度算法（GGA）、Wagner et al. (1988) 压力驱动需水（PDA）与 Colebrook (1939) 隐式摩阻方程（详见 [`SOURCES.md`](SOURCES.md)）。
- **开源许可证**：Apache-2.0（OSI 认可，兼容全部参考规范与学术基准）。
- **GitHub 仓库链接**：[https://github.com/lxran0813/moonbit-epanet](https://github.com/lxran0813/moonbit-epanet)（公开仓库，持续提交 ≥ 14 个有效 commits，GitHub Actions 全流程绿灯）。

---

## 2. 生态定位与零撞车调研

检索截至 2026-11-29 的 `mooncakes.io` 全量 **4,130 个**已发布模块及 GitHub 公开 MoonBit 仓库，确认生态中**不存在任何 EPANET `.inp` 解析器、压力管网水力求解器或管网水质输运引擎**。传统 Web/Edge 场景运行 EPANET 需用 Emscripten 封装 1990 年代 C 代码（依赖全局可变状态、缺少类型化诊断与守恒审计）；本项目以纯 MoonBit 提供不可变强类型 API、编译期零警告三后端产物与独立守恒审计闭环，填补科学计算与基础工程软件生态空白。

---

## 3. 典型预期使用场景（3 个完整端到端场景）

1. **浏览器 / Wasm-GC 零后端市政管网方案比选与交互式报告**：给排水工程师在浏览器或 Node CLI（`tools/epanet.cjs report` / `cmd/render_report`）导入标准 EPANET `.inp` 文件，毫秒级完成稳态/24h 延时水力与余氯衰减计算，直接导出自带压力/流速拓扑图、水池液位曲线、水泵峰谷电费明细与守恒审计证书的单文件离线 HTML 仪表盘，无需安装桌面软件或部署后端算力。
2. **爆管 N-1 事故韧性与压力驱动（PDA）供水缺口评估**：调度人员调用 `run_n1_contingency`（配合 Wagner PDA）与 `run_fire_flow_analysis`，自动识别逐条主干管断管后的孤岛节点、非物理负压消除后的实际供水满足率（如 Two-Loop 断管 P5 时由 DDA 的 `-2.20e6 m` 修正为物理有界状态与 `52.8%` 真实满足率）及消火栓最大可用消防流量。
3. **水务设计院 / 数字孪生系统的 CI 自动化水力回归门禁**：将 `lxran0813/epanet` 接入管网改造 Git 仓库 CI，使用 `Network::validate` 拦截拓扑断连与参数越界，调用 `solve_eps` 核算 `[RULES]` 复合调度下的峰谷电费（`[ENERGY]`），并以 `compare_snapshots` + `AuditCertificate` 自动验证每次管径/调泵改动均满足全网质量与能量守恒门限。

---

## 4. 核心功能、技术攻关与交付边界

- **已实现核心能力（`v0.2.0`，38 项测试三后端全过）**：
  - **`.inp` 全节区互操作与预检**：精确行号解析、无损 `to_inp` 序列化、10 套 US/SI 单位自动换算与 BFS 连通性校验。
  - **高精度水力求解与两项数值攻关**：支持 Hazen-Williams / Darcy-Weisbach（迭代 Colebrook-White 至 $10^{-13}$）/ Chezy-Manning、4 类水泵曲线与相似律调速、`PRV`/`PSV`/`PBV`/`FCV`/`TCV`/`GPV`/`CV` 阀门及喷嘴漏损。① 针对激活态 `PRV`/`PSV` 采用**增广拉格朗日乘子线性系统**取代大电导惩罚法，避免矩阵病态；② 针对 Wagner PDA 采用 **Todini 虚拟管段 GGA 转换**（`h_pda(q) = (Preq - Pmin)(q/D_req)^(1/beta)`），消除 $P \to P_{\min}^+$ 处的无穷大斜率奇异点与跨区震荡。
  - **EPS、复合 `[RULES]`、变截面水池与峰谷电费**：支持 `VolCurve` 非圆柱水池、EPANET `[RULES]`（`AND` 优先于 `OR`、按 `PRIORITY` 逐级覆盖）、`[ENERGY]` 分时电价与峰值需量电费，以及拉格朗日无扩散水质输运（水龄 / 余氯衰减 / 水源追踪）。
  - **审计与可视化闭环**：独立 `AuditCertificate`、消防水力、N-1 排序、快照 Diff、纯 MoonBit SVG 管网图与离线 HTML 仪表盘。
- **独立精度验证（`verification/verify_oracle.py`，对比独立 Python+NumPy 求解器，覆盖 JS/Wasm-GC/Native）**：
  - 6 大基准算例（`two_loop`、`three_reservoir`、`prv_darcy`、`net1`、`hanoi`、`pda_gpv`）水头最大误差 **`1.42e-14 ~ 9.10e-13`**，三后端最大交叉偏差 **`7.11e-15 ~ 7.53e-13`**，全部通过守恒审计与 CI 自动化验收。
- **明确交付边界（不支持项）**：当前聚焦中小规模（数百节点级）压力管网稳态/EPS 与单组分水质；暂不包含多组分反应（EPANET-MSX）、水锤瞬变流（MOC）、非 `MIXED` 分层水池模型及万级节点稀疏 Cholesky AMD 重排求解器。

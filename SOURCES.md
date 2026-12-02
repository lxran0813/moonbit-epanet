# References, Benchmarks & Provenance (`SOURCES.md`)

All source code in `lxran0813/epanet` (`moonbit-epanet`) is an original, clean-room MoonBit (`moonc >= 1.0.0-rc1`) implementation under the **Apache-2.0** license with **zero third-party runtime dependencies** (depends solely on `moonbitlang/core`). No source code from US EPA EPANET C sources or any GPL/proprietary hydraulic engine is copied or linked.

## Algorithms & Standards Implemented

1. **Global Gradient Algorithm (GGA), Sparse Minimum-Degree LU & Virtual-Link PDA**
   - E. Todini & S. Pilati (1988), *"A Gradient Algorithm for the Analysis of Pipe Networks"*, in *Computer Applications in Water Supply*, Vol. 1, Research Studies Press, pp. 1–20.
   - E. Todini (2003), *"A more realistic approach to the 'extended period simulation' of water distribution networks"*, in *Advances in Water Supply Management*, Balkema, pp. 173–184 (basis for monotone virtual-link pressure-driven demand integration in GGA).
   - Augmented-system Lagrange multiplier extension for active PRV/PSV pressure-regulating valves implemented natively in `solver.mbt`, paired with Approximate Minimum-Degree (MD) fill-reducing ordering and sparse scaled partial-pivoting LU (`linear.mbt`) for scalable large-network solves without large-conductance penalty ill-conditioning.

2. **Pressure-Driven Analysis (PDA)**
   - J. M. Wagner, U. Shamir, & D. H. Marks (1988), *"Water Distribution Reliability: Simulation Methods"*, Journal of Water Resources Planning and Management, ASCE, 114(3), 276–294 (Wagner pressure-demand relationship adopted by EPANET 2.2).

3. **EPANET 2.2 File Format, Hydraulic Equations, Rules, Energy, Tank Mixing & Water Quality Architecture**
   - L. A. Rossman, H. Woo, M. Tryby, F. Shang, R. Janke, & T. Haxton (2020), *EPANET 2.2 User Manual*, U.S. Environmental Protection Agency, EPA/600/R-20/133 (public domain specification; reference repository https://github.com/USEPA/EPANET2.2, MIT).
   - Headloss formulas: Hazen-Williams (`4.727 * L * C^-1.852 * D^-4.8704 * |Q|^1.852`), Darcy-Weisbach (Hagen-Poiseuille laminar, cubic smooth transition, iterative Colebrook-White turbulent), Chezy-Manning (`4.66 * L * n^2 * D^-5.333 * |Q|^2`), minor losses (`K * v^2 / (2g)`), and piecewise-linear `GPV` headloss curves.
   - Compound `[RULES]` (`IF`/`AND`/`OR`/`THEN`/`ELSE`/`PRIORITY`) operational logic, non-cylindrical `[TANKS]` `VolCurve` & `Overflow` dynamics, `[ENERGY]` variable pump efficiency curves & Time-of-Use tariff/demand-charge accounting.
   - Lagrangian parcel-tracking water quality transport (age, chemical reaction with `ORDER BULK`/`WALL`/`TANK` + `LIMITING POTENTIAL` + `ROUGHNESS CORRELATION`, source tracing), all four EPANET 2.2 `[MIXING]` tank models (`MIXED`, `2COMP`, `FIFO`, `LIFO`), and all four `[SOURCES]` injection modes (`CONCEN`, `MASS`, `FLOWPACED`, `SETPOINT`).

4. **Colebrook-White & Swamee-Jain Friction Factor**
   - C. F. Colebrook (1939), *"Turbulent Flow in Pipes, with Particular Reference to the Transition Region between the Smooth and Rough Pipe Laws"*, Journal of the Institution of Civil Engineers, 11(4), 133–156.
   - P. K. Swamee & A. K. Jain (1976), *"Explicit Equations for Pipe-Flow Problems"*, Journal of the Hydraulics Division, ASCE, 102(HY5), 657–664 (used only as initial seed for exact Newton iteration to `1e-13`).

## Built-in Literature & Public Benchmark Networks

| Benchmark | Source / Reference | License / Status | Key Characteristics |
| --- | --- | --- | --- |
| `two_loop` (`examples/two_loop.inp`) | E. Alperovits & U. Shamir (1977), *"Design of optimal water distribution systems"*, Water Resources Research, 13(6), 885–900. | Published academic benchmark | 1 reservoir, 6 junctions, 8 pipes, SI CMH, Hazen-Williams (`C=130`) |
| `net1` (`examples/net1.inp`) | U.S. EPA EPANET 2.2 Official Example `Net1.inp`, Rossman (2020). | U.S. Government Public Domain | 1 reservoir, 1 elevated tank, 1 pump (1-pt curve), 9 junctions, 12 pipes, 24h EPS pattern, tank level `[CONTROLS]`, Chlorine decay (`kb=-0.5`, `kw=-1.0`) |
| `hanoi` | O. Fujiwara & D. B. Khang (1990), *"A two-phase decomposition method for optimal design of looped water distribution networks"*, Water Resources Research, 26(4), 539–549. | Published academic benchmark | 1 reservoir, 31 junctions, 34 looped pipes, SI CMH, Hazen-Williams (`C=130`) |
| `prv_darcy` (`examples/prv_darcy.inp`) | Original synthetic multi-zone benchmark created for `moonbit-epanet`. | Apache-2.0 (this project) | Darcy-Weisbach Colebrook-White + active PRV (`40.0 m`) + check valve (`CV`) |
| `three_reservoir` | Classic open hydraulic engineering textbook problem (Three-Reservoir Junction). | Standard textbook geometry | 3 fixed-head reservoirs (`100 m`, `70 m`, `40 m`) meeting at a zero-demand junction, Darcy-Weisbach |
| `pda_gpv` (`examples/pda_gpv.inp`) | Original synthetic pressure-deficient + GPV benchmark created for `moonbit-epanet`. | Apache-2.0 (this project) | Wagner PDA (`Pmin=5 m`, `Preq=20 m`, `exp=0.5`) with partial demand delivery (`54.3%`) + piecewise-linear `GPV` headloss curve |
| `rules_tariff` (`examples/rules_tariff.inp`) | Original synthetic 12h EPS operational benchmark created for `moonbit-epanet`. | Apache-2.0 (this project) | Compound `[RULES]` (`AND`/`OR`/`PRIORITY`), non-cylindrical tank `VolCurve`, and `[ENERGY]` Time-of-Use tariff + peak demand charge |
| `tank_mixing` (`examples/tank_mixing.inp`) | Original 8h 4-tank parallel fill-drain benchmark created for `moonbit-epanet`. | Apache-2.0 (this project) | Compares all 4 EPANET 2.2 `[MIXING]` models (`MIXED`, `2COMP 0.25`, `FIFO`, `LIFO`) + `[SOURCES] CONCEN` + variable pump efficiency curve `EFF1` |
| `grid_10x10` (`benchmark_grid_inp`) | Original scalable looped municipal grid generator created for `moonbit-epanet`. | Apache-2.0 (this project) | 101-node / 181-link (and 401-node / 761-link in tests) looped grid with active inlet PRV exercising MD-ordered Sparse LU |
| `multi_zone` (`examples/multi_zone.inp`) | Original multi-source, multi-tank municipal EPANET 2.2 integration benchmark. | Apache-2.0 (this project) | 2 reservoirs, 2 tanks (`2COMP` + `VolCurve` + `D=0`; `FIFO` + `Overflow YES`), 2 pumps (eff curve), multi-category `[DEMANDS]`, `PRV`+`GPV`+`CV`, mid-hour `AT TIME 2:30` event, `[RULES]`, `[SOURCES]`, `[ENERGY]`, `STATISTIC AVERAGE` |

## Offline Independent Reference Verification

- `verification/verify_oracle.py` uses Python 3 + NumPy (`BSD-3-Clause`, external offline test dependency not bundled or shipped with the MoonBit package) to implement a completely independent direct Newton-Raphson nonlinear solver (`numpy.linalg.solve` with backtracking line search) and verify MoonBit outputs across JS, Wasm-GC, and Native backends on 7 steady benchmarks (including `pda_gpv` and 101-node `grid_10x10`) plus 3-backend quality parity on `tank_mixing` and Node.js CLI end-to-end checks.

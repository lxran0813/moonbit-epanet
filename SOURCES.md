# References, Benchmarks & Provenance (`SOURCES.md`)

All source code, CLI tooling, test suites, HTML/SVG/text renderers, and verification scripts in `lxran0813/epanet` (`moonbit-epanet`) are original, clean-room MoonBit (`moonc >= 1.0.0-rc1`) works licensed under the **Apache License, Version 2.0** (`LICENSE`), accompanied by [`NOTICE`](NOTICE), with **zero third-party runtime dependencies** (depends solely on `moonbitlang/core`). No source code from US EPA / OpenWaterAnalytics EPANET C sources or any GPL/proprietary hydraulic engine is copied or linked.

## License Integrity

- Root [`LICENSE`](LICENSE) is the **verbatim, unmodified official OSI Apache License 2.0 text** (`https://www.apache.org/licenses/LICENSE-2.0.txt`, 11,358 bytes, 202 lines, SHA-256 `cfc7749b96f63bd31c3c42b5c471bf756814053e847c10f3eb003417bc523d30`), continuously checked on every CI run by `verification/verify_oracle.py`.
- Project copyright and benchmark provenance notices are maintained separately in [`NOTICE`](NOTICE) per Apache-2.0 Section 4(d).

## Algorithms & Specifications Referenced

1. **Global Gradient Algorithm (GGA), Sparse Minimum-Degree LU & Virtual-Link PDA**
   - E. Todini & S. Pilati (1988), *"A Gradient Algorithm for the Analysis of Pipe Networks"*, in *Computer Applications in Water Supply*, Vol. 1, Research Studies Press, pp. 1–20.
   - E. Todini (2003), *"A more realistic approach to the 'extended period simulation' of water distribution networks"*, in *Advances in Water Supply Management*, Balkema, pp. 173–184 (basis for monotone virtual-link pressure-driven demand integration in GGA).
   - Augmented-system Lagrange multiplier extension for active PRV/PSV pressure-regulating valves implemented natively in `solver.mbt`, paired with Approximate Minimum-Degree (MD) fill-reducing ordering and sparse scaled partial-pivoting LU (`linear.mbt`) for scalable large-network solves without large-conductance penalty ill-conditioning.

2. **Pressure-Driven Analysis (PDA)**
   - J. M. Wagner, U. Shamir, & D. H. Marks (1988), *"Water Distribution Reliability: Simulation Methods"*, *Journal of Water Resources Planning and Management*, ASCE, 114(3), 276–294, DOI `10.1061/(ASCE)0733-9496(1988)114:3(276)` (Wagner pressure-demand relationship adopted by EPANET 2.2).

3. **EPANET 2.2 Specification & Upstream Reference Repositories (No Code Copied or Linked)**
   - L. A. Rossman, H. Woo, M. Tryby, F. Shang, R. Janke, & T. Haxton (2020), *EPANET 2.2 User Manual*, U.S. Environmental Protection Agency, `EPA/600/R-20/133` (online: https://usepa.github.io/EPANET2.2/) — U.S. Federal Government publication in the **Public Domain** under **17 U.S.C. § 105**.
   - **OpenWaterAnalytics/EPANET** (https://github.com/OpenWaterAnalytics/EPANET): community-maintained EPANET 2.2+ engine under the **MIT License** (`LICENSE`, `Copyright (c) 2019 (See AUTHORS)`); `AUTHORS` explicitly identifies Lewis Rossman's Version 2.0 and Michael Tryby's contributions as Public Domain.
   - **USEPA/EPANET2.2** (https://github.com/USEPA/EPANET2.2): U.S. EPA official 2.2.0 release archive; `SRC_engines/LICENSE` is **MIT License** (`Copyright (c) 2017 (see AUTHORS)`), and `User_Manual` (`EPA/600/R-20/133`) is a U.S. Federal Government work in the Public Domain (17 U.S.C. § 105).
   - Specifications implemented clean-room: Hazen-Williams (`4.727 * L * C^-1.852 * D^-4.8704 * |Q|^1.852`), Darcy-Weisbach (Hagen-Poiseuille laminar, exact C1 cubic Hermite transition, iterative Colebrook-White turbulent with exact analytical implicit `df/dRe`), Chezy-Manning (`4.66 * L * n^2 * D^-5.333 * |Q|^2`), minor losses (`K * v^2 / (2g)`), piecewise-linear `GPV` curves, compound `[RULES]` with `[TIMES] RULE TIMESTEP` anti-chatter evaluation, non-cylindrical `[TANKS]` `VolCurve` & `Overflow`, `[ENERGY]` variable pump efficiency & TOU tariffs, multi-category `[DEMANDS]`, event-driven EPS & `[TIMES] STATISTIC`, `[OPTIONS]` `HEADERROR`/`FLOWCHANGE`/`DAMPLIMIT`/`CHECKFREQ`/`MAXCHECK`/`DIFFUSIVITY`/`TOLERANCE`, full-trajectory event-coupled Lagrangian water-quality transport with Sherwood boundary-layer mass-transfer wall kinetics (`kf`), all 4 `[MIXING]` models (`MIXED`, `2COMP`, `FIFO`, `LIFO`), all 4 `[SOURCES]` modes (`CONCEN`, `MASS`, `FLOWPACED`, `SETPOINT`), and full `[REACTIONS]` kinetics.

4. **Colebrook-White & Swamee-Jain Friction Factor**
   - C. F. Colebrook (1939), *"Turbulent Flow in Pipes, with Particular Reference to the Transition Region between the Smooth and Rough Pipe Laws"*, *Journal of the Institution of Civil Engineers*, 11(4), 133–156, DOI `10.1680/ijoti.1939.13150`.
   - P. K. Swamee & A. K. Jain (1976), *"Explicit Equations for Pipe-Flow Problems"*, *Journal of the Hydraulics Division*, ASCE, 102(HY5), 657–664 (used only as initial seed for exact Newton iteration to `1e-13`).

## Built-in Benchmark Networks & Data Provenance

Every `.inp` file under `examples/` and every benchmark string in `benchmarks.mbt` falls into one of three clearly documented provenance categories. **No third-party `.inp` files, external benchmark archive downloads (e.g., university WDS zip archives), copyrighted journal prose, figures, or third-party code are copied or redistributed.**

| Benchmark | File / Function | Provenance Category | Legal / Redistribution Basis | Key Characteristics |
| --- | --- | --- | --- | --- |
| `three_reservoir` | `benchmark_three_reservoir_inp` | **A. Original Synthetic** | **Apache-2.0** (original synthetic parameters created for `moonbit-epanet`) | 3 reservoirs (`100/70/40 m`) meeting at a zero-demand junction, Darcy-Weisbach |
| `prv_darcy` | `examples/prv_darcy.inp` / `benchmark_prv_darcy_inp` | **A. Original Synthetic** | **Apache-2.0** (original to `moonbit-epanet`) | Darcy-Weisbach Colebrook-White + active PRV (`40.0 m`) + check valve (`CV`) |
| `pda_gpv` | `examples/pda_gpv.inp` / `benchmark_pda_gpv_inp` | **A. Original Synthetic** | **Apache-2.0** (original to `moonbit-epanet`) | Wagner PDA (`Pmin=5 m`, `Preq=20 m`, `exp=0.5`) partial delivery (`54.3%`) + `GPV` curve |
| `rules_tariff` | `examples/rules_tariff.inp` / `benchmark_rules_tariff_inp` | **A. Original Synthetic** | **Apache-2.0** (original to `moonbit-epanet`) | Compound `[RULES]` (`AND`/`OR`/`PRIORITY`), tank `VolCurve`, `[ENERGY]` TOU tariff + demand charge |
| `tank_mixing` | `examples/tank_mixing.inp` / `benchmark_tank_mixing_inp` | **A. Original Synthetic** | **Apache-2.0** (original to `moonbit-epanet`) | 8h 4-tank fill-drain comparing all 4 `[MIXING]` models (`MIXED`, `2COMP 0.25`, `FIFO`, `LIFO`) + `[SOURCES]` + `EFF1` |
| `grid_10x10` / `grid_32x32` | `benchmark_grid_inp` / `benchmark_grid_32x32_inp` | **A. Original Synthetic** | **Apache-2.0** (original programmatic generators in `moonbit-epanet`) | 101-node (`10x10`), 401-node (`20x20`), and 1,025-node / 1,985-link (`32x32`) looped municipal grids with active PRV exercising cached MD Sparse LU |
| `multi_zone` | `examples/multi_zone.inp` / `benchmark_multi_zone_inp` | **A. Original Synthetic** | **Apache-2.0** (original to `moonbit-epanet`) | 2 reservoirs, 2 tanks (`2COMP`+`VolCurve`+`D=0`; `FIFO`+`Overflow YES`), 2 pumps, multi-category `[DEMANDS]`, `PRV`+`GPV`+`CV`, mid-hour `AT TIME 2:30` event, `[RULES]`, `[SOURCES]`, `[ENERGY]`, `STATISTIC AVERAGE` |
| `net1` | `examples/net1.inp` / `benchmark_net1_inp` | **B. U.S. Federal Gov. Public Domain** | **Public Domain (17 U.S.C. § 105)** — U.S. EPA `Net1` tutorial parameters by Lewis A. Rossman (`EPA/600/R-00/057`, 2000; `EPA/600/R-20/133`, 2020); also distributed under MIT in `OpenWaterAnalytics/EPANET` (`AUTHORS` confirms Rossman v2.0 is Public Domain; attribution preserved in `NOTICE`) | 1 reservoir, 1 elevated tank, 1 pump (1-pt curve), 9 junctions, 12 pipes, 24h EPS pattern, tank `[CONTROLS]`, Chlorine decay (`kb=-0.5`, `kw=-1.0`) |
| `two_loop` | `examples/two_loop.inp` / `benchmark_two_loop_inp` | **C. Original `.inp` of Literature Physical Parameters** | **Apache-2.0** (original `.inp` encoding, `[COORDINATES]` & `[OPTIONS]` authored for `moonbit-epanet`; encodes only uncopyrightable factual physical dimensions from Alperovits & Shamir 1977, DOI `10.1029/WR013i006p00885` + commercial diameters from Savic & Walters 1997, DOI `10.1061/(ASCE)0733-9496(1997)123:2(67)`) | 1 reservoir, 6 junctions, 8 pipes, SI CMH, Hazen-Williams (`C=130`) |
| `hanoi` | `benchmark_hanoi_inp` | **C. Original `.inp` of Literature Physical Parameters** | **Apache-2.0** (original MoonBit `.inp` encoding & `[OPTIONS]` authored for `moonbit-epanet`; encodes only uncopyrightable factual physical dimensions from Fujiwara & Khang 1990, DOI `10.1029/WR026i004p00539` with standard commercial diameters `304.8–1016 mm`) | 1 reservoir, 31 junctions, 34 looped pipes, SI CMH, Hazen-Williams (`C=130`) |

### Detailed Data Licensing & Redistribution Basis

- **Category A (`three_reservoir`, `prv_darcy`, `pda_gpv`, `rules_tariff`, `tank_mixing`, `grid_10x10`, `grid_32x32`, `multi_zone`)**: 100% original synthetic geometries, parameter values, schedules, and files created specifically for `moonbit-epanet` and distributed under Apache-2.0.
- **Category B (`net1`)**: The `Net1` tutorial network was authored by Lewis A. Rossman as a U.S. Environmental Protection Agency employee in *EPANET 2 Users Manual* (`EPA/600/R-00/057`, 2000) and retained in *EPANET 2.2 User Manual* (`EPA/600/R-20/133`, 2020). Works of the U.S. Federal Government prepared as part of official duties are in the Public Domain under **17 U.S.C. § 105** (explicitly corroborated by `OpenWaterAnalytics/EPANET` `AUTHORS` and `USEPA/EPANET2.2/SRC_engines/CONTRIBUTORS`). Our `examples/net1.inp` and `benchmark_net1_inp` are minimal, freshly formatted encodings of those public-domain numerical network parameters (omitting GUI `[LABELS]`/`[BACKDROP]`/`[REPORT]` blocks), and [`NOTICE`](NOTICE) additionally preserves upstream `OpenWaterAnalytics/EPANET` (MIT) and `USEPA/EPANET2.2` attribution.
- **Category C (`two_loop`, `hanoi`)**: Neither `examples/two_loop.inp` nor `benchmark_hanoi_inp` copies any external `.inp` file, university benchmark archive, or copyrighted prose/figures. Both are authored from scratch for `moonbit-epanet` under Apache-2.0 and record solely the raw factual physical engineering parameters (pipe lengths, commercial diameters, Hazen-Williams `C=130`, nodal elevations/demands, connectivity) that constitute uncopyrightable factual test specifications (17 U.S.C. § 102(b); Berne Convention Art. 2(8)), alongside original synthetic `[COORDINATES]` and `[OPTIONS]`.

## Offline Independent Reference Verification

- `verification/verify_oracle.py` uses Python 3 + NumPy (`BSD-3-Clause`, external offline test dependency not bundled or shipped with the MoonBit package) to verify:
  1. Byte-for-byte integrity of `LICENSE` against the official OSI Apache-2.0 SHA-256 (`cfc7749b96f63bd31c3c42b5c471bf756814053e847c10f3eb003417bc523d30`) and presence of `NOTICE`.
  2. Completely independent direct Newton-Raphson nonlinear solves (`numpy.linalg.solve` with backtracking line search) against MoonBit outputs across JS, Wasm-GC, and Native backends on 7 steady benchmarks (including `pda_gpv` and 101-node `grid_10x10`).
  3. 3-backend quality parity on `tank_mixing`, 3-backend large-scale parity on 1,025-node `grid_32x32`, and end-to-end Node.js CLI checks.

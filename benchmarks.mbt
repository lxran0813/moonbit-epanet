///|
/// Original `.inp` encoding (Apache-2.0) of the factual Two-Loop engineering test parameters
/// (SI Metric, CMH, Hazen-Williams C=130): 1 reservoir, 6 junctions, 8 pipes.
/// Physical parameters from Alperovits & Shamir (1977, DOI: 10.1029/WR013i006p00885)
/// and Savic & Walters (1997, DOI: 10.1061/(ASCE)0733-9496(1997)123:2(67)); see NOTICE and SOURCES.md.
pub fn benchmark_two_loop_inp() -> String {
  let inp =
    #|[TITLE]
    #|Alperovits & Shamir (1977) Two-Loop Benchmark Network
    #|
    #|[JUNCTIONS]
    #|;ID     Elev    Demand
    #|2       150.0   100.0
    #|3       160.0   100.0
    #|4       155.0   120.0
    #|5       150.0   270.0
    #|6       165.0   330.0
    #|7       160.0   200.0
    #|
    #|[RESERVOIRS]
    #|;ID     Head
    #|1       210.0
    #|
    #|[PIPES]
    #|;ID     Node1   Node2   Length  Diam(mm)  Roughness  MinorLoss  Status
    #|P1      1       2       1000.0  457.2     130.0      0.0        Open
    #|P2      2       3       1000.0  254.0     130.0      0.0        Open
    #|P3      2       4       1000.0  406.4     130.0      0.0        Open
    #|P4      4       5       1000.0  101.6     130.0      0.0        Open
    #|P5      4       6       1000.0  406.4     130.0      0.0        Open
    #|P6      6       7       1000.0  254.0     130.0      0.0        Open
    #|P7      3       5       1000.0  254.0     130.0      0.0        Open
    #|P8      7       5       1000.0  25.4      130.0      0.0        Open
    #|
    #|[OPTIONS]
    #|Units               CMH
    #|Headloss            H-W
    #|Trials              100
    #|Accuracy            0.0000001
    #|
    #|[COORDINATES]
    #|1       0.0     200.0
    #|2       100.0   200.0
    #|3       200.0   200.0
    #|4       100.0   100.0
    #|5       200.0   100.0
    #|6       100.0   0.0
    #|7       200.0   0.0
    #|
    #|[END]
  inp
}

///|
/// Minimal re-encoding of the U.S. EPA EPANET "Net1" tutorial network (US GPM, H-W, 24h EPS, Chlorine).
/// Original U.S. Federal Government work by Lewis A. Rossman (EPA/600/R-00/057 & EPA/600/R-20/133),
/// Public Domain under 17 U.S.C. § 105; see NOTICE and SOURCES.md for upstream attribution.
pub fn benchmark_net1_inp() -> String {
  let inp =
    #|[TITLE]
    #|EPANET 2.2 Net1 Example - 24h EPS with Pump, Tank, Controls & Chlorine Decay
    #|
    #|[JUNCTIONS]
    #|;ID     Elev    Demand  Pattern
    #|10      710     0
    #|11      710     150
    #|12      700     150
    #|13      695     100
    #|21      700     150
    #|22      695     200
    #|23      690     150
    #|31      700     100
    #|32      710     100
    #|
    #|[RESERVOIRS]
    #|;ID     Head
    #|9       800
    #|
    #|[TANKS]
    #|;ID     Elev    InitLvl MinLvl  MaxLvl  Diam    MinVol
    #|2       850     120     100     150     50.5    0
    #|
    #|[PIPES]
    #|;ID     Node1   Node2   Length  Diam    Rough   Minor   Status
    #|10      10      11      10530   18      100     0       Open
    #|11      11      12      5280    14      100     0       Open
    #|12      12      13      5280    10      100     0       Open
    #|21      21      22      5280    10      100     0       Open
    #|22      22      23      5280    12      100     0       Open
    #|31      31      32      5280    6       100     0       Open
    #|110     2       12      200     18      100     0       Open
    #|111     11      21      5280    10      100     0       Open
    #|112     12      22      5280    12      100     0       Open
    #|113     13      23      5280    8       100     0       Open
    #|121     21      31      5280    8       100     0       Open
    #|122     22      32      5280    6       100     0       Open
    #|
    #|[PUMPS]
    #|;ID     Node1   Node2   Parameters
    #|9       9       10      HEAD 1
    #|
    #|[PATTERNS]
    #|;ID     Multipliers (2-hour pattern timestep over 24h)
    #|1       1.0     1.2     1.4     1.6     1.4     1.2
    #|1       1.0     0.8     0.6     0.4     0.6     0.8
    #|
    #|[CURVES]
    #|;ID     X-Flow(GPM)  Y-Head(ft)
    #|1       1500         250
    #|
    #|[CONTROLS]
    #|LINK 9 OPEN IF NODE 2 BELOW 110
    #|LINK 9 CLOSED IF NODE 2 ABOVE 140
    #|
    #|[QUALITY]
    #|;ID     InitQual (mg/L Chlorine)
    #|9       1.0
    #|10      0.5
    #|11      0.5
    #|12      0.5
    #|13      0.5
    #|21      0.5
    #|22      0.5
    #|23      0.5
    #|31      0.5
    #|32      0.5
    #|2       1.0
    #|
    #|[REACTIONS]
    #|Global Bulk     -0.5
    #|Global Wall     -1.0
    #|
    #|[TIMES]
    #|Duration            24:00
    #|Hydraulic Timestep  1:00
    #|Quality Timestep    0:05
    #|Pattern Timestep    2:00
    #|Pattern Start       0:00
    #|Report Timestep     1:00
    #|Report Start        0:00
    #|
    #|[OPTIONS]
    #|Units               GPM
    #|Headloss            H-W
    #|Specific Gravity    1.0
    #|Viscosity           1.0
    #|Trials              80
    #|Accuracy            0.000001
    #|Pattern             1
    #|Quality             Chlorine
    #|
    #|[COORDINATES]
    #|10      20.0    70.0
    #|11      30.0    70.0
    #|12      50.0    70.0
    #|13      70.0    70.0
    #|21      30.0    40.0
    #|22      50.0    40.0
    #|23      70.0    40.0
    #|31      30.0    10.0
    #|32      50.0    10.0
    #|9       10.0    70.0
    #|2       50.0    90.0
    #|
    #|[END]
  inp
}

///|
/// Original `.inp` encoding (Apache-2.0) of the factual Hanoi 32-node engineering test parameters
/// (1 reservoir, 31 demand junctions, 34 looped pipes, SI CMH, Hazen-Williams C=130).
/// Physical dimensions from Fujiwara & Khang (1990, DOI: 10.1029/WR026i004p00539); see NOTICE and SOURCES.md.
pub fn benchmark_hanoi_inp() -> String {
  let inp =
    #|[TITLE]
    #|Fujiwara & Khang (1990) Hanoi 32-Node Municipal Benchmark Network
    #|
    #|[JUNCTIONS]
    #|;ID  Elev  Demand(CMH)
    #|2    0     890
    #|3    0     850
    #|4    0     130
    #|5    0     725
    #|6    0     1005
    #|7    0     1350
    #|8    0     550
    #|9    0     525
    #|10   0     525
    #|11   0     500
    #|12   0     560
    #|13   0     940
    #|14   0     615
    #|15   0     280
    #|16   0     310
    #|17   0     865
    #|18   0     1345
    #|19   0     60
    #|20   0     1275
    #|21   0     930
    #|22   0     485
    #|23   0     1045
    #|24   0     820
    #|25   0     170
    #|26   0     900
    #|27   0     370
    #|28   0     290
    #|29   0     360
    #|30   0     360
    #|31   0     105
    #|32   0     805
    #|
    #|[RESERVOIRS]
    #|1    100
    #|
    #|[PIPES]
    #|;ID   N1   N2   Len(m)  Diam(mm)  C
    #|1     1    2    100     1016      130
    #|2     2    3    1350    1016      130
    #|3     3    4    900     1016      130
    #|4     4    5    1150    1016      130
    #|5     5    6    1450    1016      130
    #|6     6    7    450     1016      130
    #|7     7    8    850     1016      130
    #|8     8    9    850     1016      130
    #|9     9    10   800     1016      130
    #|10    10   11   950     762       130
    #|11    11   12   1200    762       130
    #|12    12   13   3500    609.6     130
    #|13    10   14   800     508       130
    #|14    14   15   500     406.4     130
    #|15    15   16   550     304.8     130
    #|16    16   17   2730    406.4     130
    #|17    17   18   1750    508       130
    #|18    18   19   800     609.6     130
    #|19    19   3    400     609.6     130
    #|20    3    20   2200    1016      130
    #|21    20   21   1500    508       130
    #|22    21   22   500     304.8     130
    #|23    20   23   2650    1016      130
    #|24    23   24   1230    762       130
    #|25    24   25   1300    762       130
    #|26    25   26   850     508       130
    #|27    26   27   300     406.4     130
    #|28    27   16   750     304.8     130
    #|29    23   28   1500    508       130
    #|30    28   29   2000    406.4     130
    #|31    29   30   1600    406.4     130
    #|32    30   31   150     304.8     130
    #|33    31   32   860     406.4     130
    #|34    32   25   950     609.6     130
    #|
    #|[OPTIONS]
    #|Units     CMH
    #|Headloss  H-W
    #|Trials    100
    #|Accuracy  0.0000001
    #|
    #|[END]
  inp
}

///|
/// Multi-zone Darcy-Weisbach benchmark exercising PRV pressure regulation, FCV flow limiting,
/// and check-valve reverse-flow blocking in SI metric (LPS) units.
pub fn benchmark_prv_darcy_inp() -> String {
  let inp =
    #|[TITLE]
    #|Multi-Zone Darcy-Weisbach Network with PRV, FCV, and Check Valve
    #|
    #|[JUNCTIONS]
    #|;ID     Elev(m)  Demand(LPS)
    #|J1      20.0     15.0
    #|J2      15.0     25.0
    #|J3      10.0     30.0
    #|J4      10.0     20.0
    #|J5      12.0     10.0
    #|
    #|[RESERVOIRS]
    #|;ID     Head(m)
    #|R1      100.0
    #|
    #|[PIPES]
    #|;ID     N1   N2   Len(m)  Diam(mm)  Eps(mm)  Minor  Status
    #|P1      R1   J1   600.0   250.0     0.15     0.5    Open
    #|P2      J2   J3   500.0   200.0     0.15     0.0    Open
    #|P3      J3   J4   400.0   150.0     0.15     0.0    Open
    #|P4      J2   J4   450.0   150.0     0.15     0.0    Open
    #|P5      J4   J5   300.0   150.0     0.15     0.0    CV
    #|
    #|[VALVES]
    #|;ID     N1   N2   Diam(mm)  Type  Setting  Minor
    #|V_PRV   J1   J2   200.0     PRV   40.0     0.2
    #|
    #|[OPTIONS]
    #|Units     LPS
    #|Headloss  D-W
    #|Trials    100
    #|Accuracy  0.0000001
    #|
    #|[COORDINATES]
    #|R1      0.0     100.0
    #|J1      100.0   100.0
    #|J2      200.0   100.0
    #|J3      300.0   150.0
    #|J4      300.0   50.0
    #|J5      400.0   50.0
    #|
    #|[END]
  inp
}

///|
/// Original synthetic Three-Reservoir Junction analytical benchmark (Darcy-Weisbach, SI LPS, Apache-2.0).
pub fn benchmark_three_reservoir_inp() -> String {
  let inp =
    #|[TITLE]
    #|Classic Three-Reservoir Junction Benchmark (Darcy-Weisbach)
    #|
    #|[JUNCTIONS]
    #|J       0.0     0.0
    #|
    #|[RESERVOIRS]
    #|RA      100.0
    #|RB      70.0
    #|RC      40.0
    #|
    #|[PIPES]
    #|PA      RA   J   1000.0  300.0   0.26   0.0   Open
    #|PB      RB   J   800.0   250.0   0.26   0.0   Open
    #|PC      J    RC  1200.0  200.0   0.26   0.0   Open
    #|
    #|[OPTIONS]
    #|Units     LPS
    #|Headloss  D-W
    #|Trials    100
    #|Accuracy  0.00000001
    #|
    #|[COORDINATES]
    #|RA      0.0     120.0
    #|RB      0.0     40.0
    #|J       120.0   80.0
    #|RC      240.0   80.0
    #|
    #|[END]
  inp
}

///|
/// Wagner (1988) / EPANET 2.2 Pressure-Driven Analysis (PDA) + General Purpose Valve (GPV)
/// benchmark network (SI LPS, Hazen-Williams). J1 receives full demand (> 20 m), J2 receives
/// partial pressure-dependent delivery (between 5 m and 20 m), and J3 (high elevation) faces
/// severe deficit through a GPV headloss curve.
pub fn benchmark_pda_gpv_inp() -> String {
  let inp =
    #|[TITLE]
    #|Wagner PDA Partial-Delivery & General Purpose Valve (GPV) Benchmark
    #|
    #|[JUNCTIONS]
    #|;ID   Elev(m)  Demand(LPS)
    #|J0    10.0     0.0
    #|J1    10.0     25.0
    #|J2    24.0     30.0
    #|J3    28.0     25.0
    #|
    #|[RESERVOIRS]
    #|R1    45.0
    #|
    #|[PIPES]
    #|P1    R1   J0   300.0  200.0  130.0  0.0  Open
    #|P2    J1   J2   500.0  150.0  120.0  0.0  Open
    #|P3    J2   J3   400.0  150.0  120.0  0.0  Open
    #|
    #|[VALVES]
    #|V_GPV J0   J1   200.0  GPV    GPV_C  0.0
    #|
    #|[CURVES]
    #|;GPV_C: Flow(LPS) vs Headloss(m)
    #|GPV_C  0.0    0.0
    #|GPV_C  30.0   2.0
    #|GPV_C  60.0   6.5
    #|GPV_C  100.0  15.0
    #|
    #|[OPTIONS]
    #|Units              LPS
    #|Headloss           H-W
    #|Demand Model       PDA
    #|Minimum Pressure   5.0
    #|Required Pressure  20.0
    #|Pressure Exponent  0.5
    #|Trials             100
    #|Accuracy           0.0000001
    #|
    #|[COORDINATES]
    #|R1    0.0    50.0
    #|J0    80.0   50.0
    #|J1    160.0  50.0
    #|J2    260.0  50.0
    #|J3    360.0  50.0
    #|
    #|[END]
  inp
}

///|
/// Compound `[RULES]` + Non-Cylindrical Tank `VolCurve` + Time-of-Use `[ENERGY]` Tariff
/// 12-hour EPS benchmark (SI LPS).
pub fn benchmark_rules_tariff_inp() -> String {
  let inp =
    #|[TITLE]
    #|Compound [RULES], Non-Cylindrical Tank Volume Curve & Time-of-Use Tariff EPS
    #|
    #|[JUNCTIONS]
    #|J1    5.0   0.0
    #|J2    5.0   35.0  DPAT
    #|
    #|[RESERVOIRS]
    #|R1    10.0
    #|
    #|[TANKS]
    #|;ID  Elev  Init  Min  Max  Diam  MinVol  VolCurve
    #|T1   40.0  4.0   1.0  10.0 12.0  0.0     VC_T1
    #|
    #|[PIPES]
    #|P1    J1   J2   400.0  250.0  130.0  0.0  Open
    #|P2    J2   T1   300.0  250.0  130.0  0.0  Open
    #|
    #|[PUMPS]
    #|PMP1  R1   J1   HEAD  PC1
    #|
    #|[CURVES]
    #|;Pump 1-point design curve: 50 LPS @ 45 m
    #|PC1   50.0  45.0
    #|;Non-cylindrical conical tank volume curve: Level(m) -> Volume(m^3)
    #|VC_T1 0.0   0.0
    #|VC_T1 5.0   400.0
    #|VC_T1 10.0  1200.0
    #|
    #|[PATTERNS]
    #|;Demand pattern (hourly)
    #|DPAT  0.8  0.9  1.0  1.2  1.3  1.2  1.0  0.9  0.8  0.7  0.8  0.9
    #|;Time-of-use electricity tariff multiplier (peak hours 4-8 cost 2x)
    #|TOU   1.0  1.0  1.0  1.0  2.0  2.0  2.0  2.0  1.0  1.0  1.0  1.0
    #|
    #|[RULES]
    #|RULE R_LOW_LEVEL
    #|IF TANK T1 LEVEL BELOW 3.0
    #|THEN PUMP PMP1 STATUS IS OPEN
    #|PRIORITY 3
    #|
    #|RULE R_PEAK_SHAVE
    #|IF SYSTEM CLOCKTIME >= 4:00 AM
    #|AND SYSTEM CLOCKTIME < 8:00 AM
    #|AND TANK T1 LEVEL ABOVE 3.2
    #|THEN PUMP PMP1 STATUS IS CLOSED
    #|ELSE PUMP PMP1 STATUS IS OPEN
    #|PRIORITY 2
    #|
    #|RULE R_HIGH_STOP
    #|IF TANK T1 LEVEL ABOVE 8.5
    #|THEN PUMP PMP1 STATUS IS CLOSED
    #|PRIORITY 5
    #|
    #|[ENERGY]
    #|GLOBAL EFFICIENCY  78
    #|GLOBAL PRICE       0.12
    #|GLOBAL PATTERN     TOU
    #|DEMAND CHARGE      8.5
    #|
    #|[TIMES]
    #|Duration            12:00
    #|Hydraulic Timestep  1:00
    #|Pattern Timestep    1:00
    #|Start Clocktime     12:00 AM
    #|
    #|[OPTIONS]
    #|Units     LPS
    #|Headloss  H-W
    #|Trials    80
    #|Accuracy  0.000001
    #|
    #|[COORDINATES]
    #|R1    0.0    50.0
    #|J1    100.0  50.0
    #|J2    220.0  50.0
    #|T1    340.0  80.0
    #|
    #|[END]
  inp
}

///|
/// EPANET 2.2 Tank Mixing Comparison (`MIXED`, `2COMP`, `FIFO`, `LIFO`) + `[SOURCES]`
/// (`CONCEN` with pattern) + Variable Pump Efficiency Curve (`[ENERGY]` `PUMP EFFICIENCY <curve>`)
/// 8-hour fill-then-drain water-quality benchmark.
pub fn benchmark_tank_mixing_inp() -> String {
  let inp =
    #|[TITLE]
    #|EPANET 2.2 Tank Mixing (MIXED, 2COMP, FIFO, LIFO), Sources & Pump Efficiency Curve
    #|
    #|[JUNCTIONS]
    #|;ID     Elev    Demand  Pattern
    #|J_M     0.0     15.0    D_CYC
    #|J_2     0.0     15.0    D_CYC
    #|J_F     0.0     15.0    D_CYC
    #|J_L     0.0     15.0    D_CYC
    #|
    #|[RESERVOIRS]
    #|R1      0.0
    #|
    #|[TANKS]
    #|;ID     Elev    InitLvl MinLvl  MaxLvl  Diam    MinVol  VolCurve  Overflow
    #|T_MIX   20.0    4.0     1.0     10.0    12.0    0.0     *         NO
    #|T_2C    20.0    4.0     1.0     10.0    12.0    0.0     *         NO
    #|T_FIFO  20.0    4.0     1.0     10.0    12.0    0.0     *         NO
    #|T_LIFO  20.0    4.0     1.0     10.0    12.0    0.0     *         NO
    #|
    #|[PIPES]
    #|;ID     Node1   Node2   Length  Diam    Rough   Minor   Status
    #|P_TM    J_M     T_MIX   20.0    250.0   130.0   0.0     Open
    #|P_T2    J_2     T_2C    20.0    250.0   130.0   0.0     Open
    #|P_TF    J_F     T_FIFO  20.0    250.0   130.0   0.0     Open
    #|P_TL    J_L     T_LIFO  20.0    250.0   130.0   0.0     Open
    #|
    #|[PUMPS]
    #|PMP_M   R1      J_M     HEAD    PC_MIX
    #|PMP_2   R1      J_2     HEAD    PC_MIX
    #|PMP_F   R1      J_F     HEAD    PC_MIX
    #|PMP_L   R1      J_L     HEAD    PC_MIX
    #|
    #|[CURVES]
    #|;1-point pump head curve: 25 LPS @ 30 m per branch
    #|PC_MIX  25.0    30.0
    #|;Variable pump efficiency curve: Flow(LPS) -> Efficiency(%)
    #|EFF1    10.0    62.0
    #|EFF1    25.0    84.0
    #|EFF1    40.0    76.0
    #|EFF1    55.0    60.0
    #|
    #|[PATTERNS]
    #|;Fill phase (0-4h: demand=0), Drain phase (4-8h: demand=15 LPS per branch)
    #|D_CYC   0.0     0.0     0.0     0.0     1.0     1.0     1.0     1.0
    #|;Source concentration pattern active during fill (0-4h)
    #|P_SRC   1.0     1.0     1.0     1.0     1.0     1.0     1.0     1.0
    #|
    #|[CONTROLS]
    #|LINK PMP_M CLOSED AT TIME 4:00
    #|LINK PMP_2 CLOSED AT TIME 4:00
    #|LINK PMP_F CLOSED AT TIME 4:00
    #|LINK PMP_L CLOSED AT TIME 4:00
    #|
    #|[ENERGY]
    #|PUMP    PMP_M   EFFICIENCY  EFF1
    #|PUMP    PMP_2   EFFICIENCY  EFF1
    #|PUMP    PMP_F   EFFICIENCY  EFF1
    #|PUMP    PMP_L   EFFICIENCY  EFF1
    #|GLOBAL  PRICE   0.15
    #|
    #|[QUALITY]
    #|R1      0.0
    #|T_MIX   0.0
    #|T_2C    0.0
    #|T_FIFO  0.0
    #|T_LIFO  0.0
    #|
    #|[SOURCES]
    #|;Source sets supply reservoir fresh-water chlorine to 2.0 mg/L
    #|R1      CONCEN  2.0     P_SRC
    #|
    #|[MIXING]
    #|T_MIX   MIXED
    #|T_2C    2COMP   0.25
    #|T_FIFO  FIFO
    #|T_LIFO  LIFO
    #|
    #|[REACTIONS]
    #|GLOBAL  BULK    0.0
    #|GLOBAL  WALL    0.0
    #|
    #|[TIMES]
    #|Duration            8:00
    #|Hydraulic Timestep  1:00
    #|Quality Timestep    0:05
    #|Pattern Timestep    1:00
    #|
    #|[OPTIONS]
    #|Units     LPS
    #|Headloss  H-W
    #|Quality   Chlorine mg/L
    #|Trials    80
    #|Accuracy  0.000001
    #|
    #|[COORDINATES]
    #|R1      0.0     100.0
    #|J_M     140.0   160.0
    #|J_2     140.0   120.0
    #|J_F     140.0   80.0
    #|J_L     140.0   40.0
    #|T_MIX   280.0   160.0
    #|T_2C    280.0   120.0
    #|T_FIFO  280.0   80.0
    #|T_LIFO  280.0   40.0
    #|
    #|[END]
  inp
}

///|
/// Generate a scalable `rows x cols` looped municipal water distribution grid with an active
/// inlet PRV (`55 m`) to exercise the Approximate Minimum-Degree Sparse LU solver (`dim = rows*cols + 1`).
pub fn benchmark_grid_inp(rows : Int32, cols : Int32) -> String {
  let sb = StringBuilder()
  sb.write_string("[TITLE]\n")
  sb.write_string(
    "Looped Municipal Grid " +
    rows.to_string() +
    "x" +
    cols.to_string() +
    " with Active Inlet PRV (Sparse LU Benchmark)\n\n",
  )
  sb.write_string("[JUNCTIONS]\n;ID\tElev\tDemand\n")
  for r in 0..<rows {
    for c in 0..<cols {
      let id = "N_" + r.to_string() + "_" + c.to_string()
      let elev = 10.0 + 0.5 * (r + c).to_double()
      sb.write_string(id + "\t" + elev.to_string() + "\t1.0\n")
    }
  }
  sb.write_string("\n[RESERVOIRS]\nR0\t85.0\n")
  sb.write_string(
    "\n[PIPES]\n;ID\tNode1\tNode2\tLength\tDiam\tRough\tMinor\tStatus\n",
  )
  for r in 0..<rows {
    for c in 0..<cols {
      let cur = "N_" + r.to_string() + "_" + c.to_string()
      if c + 1 < cols {
        let right = "N_" + r.to_string() + "_" + (c + 1).to_string()
        sb.write_string(
          "PH_" +
          r.to_string() +
          "_" +
          c.to_string() +
          "\t" +
          cur +
          "\t" +
          right +
          "\t150.0\t200.0\t130.0\t0.0\tOpen\n",
        )
      }
      if r + 1 < rows {
        let down = "N_" + (r + 1).to_string() + "_" + c.to_string()
        sb.write_string(
          "PV_" +
          r.to_string() +
          "_" +
          c.to_string() +
          "\t" +
          cur +
          "\t" +
          down +
          "\t150.0\t200.0\t130.0\t0.0\tOpen\n",
        )
      }
    }
  }
  sb.write_string("\n[VALVES]\nV_PRV\tR0\tN_0_0\t400.0\tPRV\t55.0\t0.0\n")
  sb.write_string(
    "\n[OPTIONS]\nUnits\tLPS\nHeadloss\tH-W\nTrials\t80\nAccuracy\t0.0000001\n\n[END]\n",
  )
  sb.to_string()
}

///|
/// 10x10 looped municipal grid (101 nodes, 181 links, active PRV) exercising sparse LU.
pub fn benchmark_grid_10x10_inp() -> String {
  benchmark_grid_inp(10, 10)
}

///|
/// 32x32 large-scale looped municipal grid (1,025 nodes, 1,985 links, active inlet PRV)
/// with 300 mm distribution mains and 0.25 LPS nodal demands, exercising cached MD Sparse LU
/// and O(N + M) Jacobian assembly with physically positive pressures across all 1,024 junctions.
pub fn benchmark_grid_32x32_inp() -> String {
  let rows = 32
  let cols = 32
  let sb = StringBuilder()
  sb.write_string("[TITLE]\n")
  sb.write_string(
    "Large-Scale Looped Municipal Grid 32x32 (1025 Nodes, 1985 Links, Active PRV)\n\n",
  )
  sb.write_string("[JUNCTIONS]\n;ID\tElev\tDemand\n")
  for r in 0..<rows {
    for c in 0..<cols {
      let id = "N_" + r.to_string() + "_" + c.to_string()
      let elev = 10.0 + 0.15 * (r + c).to_double()
      sb.write_string(id + "\t" + elev.to_string() + "\t0.25\n")
    }
  }
  sb.write_string("\n[RESERVOIRS]\nR0\t95.0\n")
  sb.write_string(
    "\n[PIPES]\n;ID\tNode1\tNode2\tLength\tDiam\tRough\tMinor\tStatus\n",
  )
  for r in 0..<rows {
    for c in 0..<cols {
      let cur = "N_" + r.to_string() + "_" + c.to_string()
      let diam = if r == 0 || c == 0 { "400.0" } else { "300.0" }
      if c + 1 < cols {
        let right = "N_" + r.to_string() + "_" + (c + 1).to_string()
        sb.write_string(
          "PH_" +
          r.to_string() +
          "_" +
          c.to_string() +
          "\t" +
          cur +
          "\t" +
          right +
          "\t150.0\t" +
          diam +
          "\t130.0\t0.0\tOpen\n",
        )
      }
      if r + 1 < rows {
        let down = "N_" + (r + 1).to_string() + "_" + c.to_string()
        sb.write_string(
          "PV_" +
          r.to_string() +
          "_" +
          c.to_string() +
          "\t" +
          cur +
          "\t" +
          down +
          "\t150.0\t" +
          diam +
          "\t130.0\t0.0\tOpen\n",
        )
      }
    }
  }
  sb.write_string("\n[VALVES]\nV_PRV\tR0\tN_0_0\t500.0\tPRV\t60.0\t0.0\n")
  sb.write_string(
    "\n[OPTIONS]\nUnits\tLPS\nHeadloss\tH-W\nTrials\t80\nAccuracy\t0.0000001\n\n[END]\n",
  )
  sb.to_string()
}

///|
/// Complex Multi-Source, Multi-Tank Municipal EPANET 2.2 Benchmark (`multi_zone`):
/// 2 reservoirs, 2 elevated tanks (T_North: 2COMP 0.30 + VolCurve + Diam=0; T_South: FIFO + Overflow YES),
/// 2 variable-efficiency pumps, multi-category [DEMANDS] with independent patterns, active PRV + GPV + CV,
/// mid-hour AT TIME 2:30 control, compound [RULES], [SOURCES], [REACTIONS], [ENERGY] TOU, and STATISTIC AVERAGE.
pub fn benchmark_multi_zone_inp() -> String {
  let inp =
    #|[TITLE]
    #|Multi-Source Multi-Zone Municipal EPANET 2.2 Integration Benchmark
    #|
    #|[JUNCTIONS]
    #|;ID       Elev    Demand  Pattern
    #|J_RIV     5.0     0.0     *
    #|J_LAK     8.0     0.0     *
    #|J_BOOST   15.0    12.0    *
    #|J_MID     18.0    0.0     *
    #|J_LOW     10.0    20.0    PAT_RES
    #|J_SOUTH   14.0    15.0    PAT_COM
    #|
    #|[RESERVOIRS]
    #|River     5.0     *
    #|Lake      12.0    *
    #|
    #|[TANKS]
    #|;ID       Elev    InitLvl MinLvl  MaxLvl  Diam    MinVol  VolCurve  Overflow
    #|T_North   40.0    5.0     1.0     10.0    0.0     0.0     VC_NORTH  NO
    #|T_South   36.0    6.0     1.0     8.0     14.0    0.0     *         YES
    #|
    #|[PIPES]
    #|;ID       Node1     Node2     Length  Diam    Rough   Minor   Status
    #|P_RB      J_RIV     J_BOOST   300.0   300.0   130.0   0.0     Open
    #|P_LB      J_LAK     J_BOOST   350.0   250.0   130.0   0.0     Open
    #|P_BN      J_BOOST   T_North   400.0   250.0   130.0   0.0     Open
    #|P_MS      J_MID     J_SOUTH   350.0   250.0   125.0   0.0     Open
    #|P_ST      J_SOUTH   T_South   250.0   250.0   130.0   0.0     Open
    #|P_LS      J_LOW     J_SOUTH   500.0   200.0   125.0   0.0     CV
    #|
    #|[PUMPS]
    #|P_River   River     J_RIV     HEAD    PC_RIV
    #|P_Lake    Lake      J_LAK     HEAD    PC_LAK
    #|
    #|[VALVES]
    #|V_PRV     J_BOOST   J_LOW     250.0   PRV     28.0    0.0
    #|V_GPV     J_BOOST   J_MID     250.0   GPV     GPV_C   0.0
    #|
    #|[DEMANDS]
    #|;Multi-category demands with independent patterns on J_BOOST and J_LOW
    #|J_BOOST   10.0    PAT_RES
    #|J_BOOST   8.0     PAT_COM
    #|J_LOW     15.0    PAT_RES
    #|J_LOW     10.0    PAT_COM
    #|
    #|[CURVES]
    #|PC_RIV    50.0    48.0
    #|PC_LAK    35.0    42.0
    #|EFF_R     15.0    65.0
    #|EFF_R     50.0    84.0
    #|EFF_R     85.0    72.0
    #|VC_NORTH  0.0     0.0
    #|VC_NORTH  5.0     500.0
    #|VC_NORTH  10.0    1400.0
    #|GPV_C     0.0     0.0
    #|GPV_C     25.0    1.5
    #|GPV_C     60.0    5.0
    #|
    #|[PATTERNS]
    #|PAT_RES   0.7     0.9     1.2     1.3     1.1     0.9     0.8     1.0     1.2     1.1     0.9     0.8
    #|PAT_COM   0.5     0.6     1.0     1.4     1.5     1.5     1.3     1.1     0.9     0.7     0.6     0.5
    #|TOU_MZ    1.0     1.0     1.0     1.8     1.8     1.8     1.0     1.0     1.0     1.0     1.0     1.0
    #|
    #|[CONTROLS]
    #|PUMP P_Lake CLOSED AT TIME 2:30
    #|PUMP P_Lake OPEN AT TIME 6:00
    #|
    #|[RULES]
    #|RULE R_NORTH_HIGH
    #|IF TANK T_North LEVEL ABOVE 9.0
    #|THEN PUMP P_River STATUS IS CLOSED
    #|PRIORITY 4
    #|
    #|RULE R_NORTH_LOW
    #|IF TANK T_North LEVEL BELOW 3.5
    #|THEN PUMP P_River STATUS IS OPEN
    #|PRIORITY 3
    #|
    #|[ENERGY]
    #|PUMP      P_River EFFICIENCY  EFF_R
    #|GLOBAL    EFFICIENCY          76
    #|GLOBAL    PRICE               0.14
    #|GLOBAL    PATTERN             TOU_MZ
    #|DEMAND    CHARGE              6.0
    #|
    #|[QUALITY]
    #|River     1.2
    #|Lake      0.4
    #|T_North   0.8
    #|T_South   0.6
    #|
    #|[SOURCES]
    #|River     CONCEN    1.2
    #|J_BOOST   SETPOINT  1.5
    #|
    #|[MIXING]
    #|T_North   2COMP     0.30
    #|T_South   FIFO
    #|
    #|[REACTIONS]
    #|ORDER     BULK      1.0
    #|GLOBAL    BULK      -0.5
    #|GLOBAL    WALL      -0.2
    #|TANK      T_North   -0.2
    #|
    #|[TIMES]
    #|Duration            12:00
    #|Hydraulic Timestep  1:00
    #|Quality Timestep    0:05
    #|Pattern Timestep    1:00
    #|Report Timestep     1:00
    #|Report Start        0:00
    #|Start Clocktime     12:00 AM
    #|Statistic           AVERAGE
    #|
    #|[OPTIONS]
    #|Units               LPS
    #|Headloss            H-W
    #|Quality             Chlorine mg/L
    #|Trials              80
    #|Unbalanced          Continue 10
    #|Accuracy            0.000001
    #|
    #|[COORDINATES]
    #|River     0.0     150.0
    #|Lake      0.0     50.0
    #|J_RIV     70.0    150.0
    #|J_LAK     70.0    50.0
    #|J_BOOST   150.0   100.0
    #|T_North   250.0   180.0
    #|J_MID     240.0   100.0
    #|J_LOW     240.0   30.0
    #|J_SOUTH   330.0   65.0
    #|T_South   410.0   65.0
    #|
    #|[END]
  inp
}

///|
/// Parse and return a named built-in benchmark network:
/// `"two_loop"`, `"net1"`, `"hanoi"`, `"prv_darcy"`, `"three_reservoir"`,
/// `"pda_gpv"`, `"rules_tariff"`, `"tank_mixing"`, `"grid_10x10"`, `"grid_32x32"`, or `"multi_zone"`.
pub fn load_benchmark(name : String) -> Result[Network, EpanetError] {
  match name {
    "two_loop" => Network::from_inp(benchmark_two_loop_inp())
    "net1" => Network::from_inp(benchmark_net1_inp())
    "hanoi" => Network::from_inp(benchmark_hanoi_inp())
    "prv_darcy" => Network::from_inp(benchmark_prv_darcy_inp())
    "three_reservoir" => Network::from_inp(benchmark_three_reservoir_inp())
    "pda_gpv" => Network::from_inp(benchmark_pda_gpv_inp())
    "rules_tariff" => Network::from_inp(benchmark_rules_tariff_inp())
    "tank_mixing" => Network::from_inp(benchmark_tank_mixing_inp())
    "grid_10x10" => Network::from_inp(benchmark_grid_10x10_inp())
    "grid_32x32" => Network::from_inp(benchmark_grid_32x32_inp())
    "multi_zone" => Network::from_inp(benchmark_multi_zone_inp())
    _ => Err(UnknownElement("benchmark: " + name))
  }
}

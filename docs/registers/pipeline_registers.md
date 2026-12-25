# Pipeline Registers Documentation (Living Spec)

> **Source of truth:** [Diagram.drawio.xml](../master/design/Diagram.drawio.xml) · [architecture.md](../master/architecture.md) · [control_unit.md](../units/control_unit.md) · [hazard_detection_unit.md](../units/hazard_detection_unit.md) · **Excel summary:** [control_signals.xlsx](../units/control_signals.xlsx)  
> **Status:** **Confirmed** across all stages (`RST_FSM` drives **`RST_eff`** onto all reset/flush controls; in VHDL, external `rst = '0'` is **asynchronous** into `rst_fsm` only, whose Moore output `rst_eff` (active-high) is the **synchronous** reset/flush for every pipeline register).

---

## Summary Table

| Register | Between | Total Bits (12b Addr / 32b Full) | Enable | Async/Sync Reset (`RST_eff`) | Sync Flush / Bubble |
|---|---|---:|---|---|---|
| `PC` | Fetch (`F1`) | **12 / 32** (`12` used) | `PC_EN = HLT_PC_EN AND (NOT MemoryOP OR Redirect_Active OR Refetch)` | Sync load `M[0]` via the Reset PC Load MUX under `RST_eff = 1` (no async clear) | — |
| `PC_F2` + `f2 Flush FF` | `F1` → `F2` | **13 / 33** (`12+1`) | `PC_F2 Enable = NOT ((Stall_ID OR IS_SWP?) AND NOT F2_invalid)` | `PC_F2 <= 0`; `f2 Flush FF <= 1` (`RST_eff` preset) | `f2 Flush FF.D = Redirect_Active OR Refetch` |
| `IF/ID` | `F2` → `Decode` | **44 / 64** (`44+0`) | `IF/ID_EN = HLT_EN AND NOT Stall_ID` | Clears to `0` (`NOP`) on `RST_eff` | IF/ID Flush MUX (`Flush_IF_ID`) before input; `Flush` port on `RST_eff` |
| `ID/EX1` | `Decode` → `EX1` | **138 / 158** (`121+17`) | Always `1` | Clears controls to `0` (`NOP`) on `RST_eff` | ID/EX1 Flush MUX zeroes `WB`, `M`, `EX2`, `EX1` **and `HWINT`** (18 bits) on `Flush_ID_EX1` |
| `EX1/EX2` | `EX1` → `EX2` | **117 / 177** (`107+10`) | Always `1` | Clears controls to `0` (`NOP`) on `RST_eff` | EX1/EX2 Flush MUX zeroes `WB`, `M`, `EX2` **and `HWINT`** (11 bits) on `Flush_EX1_EX2` |
| `EX2/MEM` | `EX2` → `MEM` | **106 / 146** (`96+10`) | Always `1` | Clears controls to `0` (`NOP`) on `RST_eff` | EX2/MEM Flush MUX zeroes `WB`, `M` **and `HWINT`** (11 bits) on `RST_eff` only |
| `MEM/WB` | `MEM` → `WB` | **40 / 40** (`35+5`) | Always `1` | Clears controls to `0` (`NOP`) on `RST_eff` | MEM/WB Flush MUX zeroes `WB` on `RST_eff` only (`MemOP`/`RET` cleared on `RST_eff`) |
| `SP` / `CCR REG` | `MEM` / `EX1`–`EX2` | **15 / 35** (`12+3`) | `StackOp` (`SP`); `Z_EN/N_EN/C_EN` (`CCR`) | `SP <= 4095` (`0xFFF`); `CCR <= "000"` on `RST_eff` | — |
| **Inter-Stage Total** | `PC_F2..MEM/WB` | **458 / 618 bits** (`415+43` / `575+43`) | — | Trimming `PC` (5×), `CalculatedAddress` (1×), `EX1/EX2.ReadData1` (1×), & `EX1/EX2.imm` (1×) to 12 bits saves **160 FFs** | — |
| **All Sequential State** | + `PC`, `SP`, `CCR`, FSMs (`4b`) | **489 / 689 bits** (`446+43` / `646+43`) | — | Total savings **200 FFs** (`160` inter-stage + `40` `PC`/`SP`); optional `-15` FFs (`443` / `474`) by dropping `IF/ID[17:6]` & deriving `MemoryOP` in MEM | — |

---

## 1. `PC_F2` & `f2 Flush FF` (`F1` → `F2`)

| Field | Width | Source | Destination | Reset (`RST`) |
|---|---:|---|---|---|
| `PC_F2` | 32 (12 used) | `PC` | PC Re-fetch MUX, `IF/ID.PC` | `0` (`RST_eff`) |
| `F2_Flush` | 1 | `Redirect_Active OR Refetch` | `F2 Invalid` OR | **`1`** (`RST_eff` preset) |

- **Total Bits:** **13 bits** (`PC_F2` 12 + `F2_Flush` 1) with 12-bit address-trimmed `PC_F2`; **33 bits** (`32 + 1`) if untrimmed.
- **Note:** `Mem.ReadData` acts as the synchronous 32-bit F2 instruction/data output register inside the M10K RAM block.

---

## 2. `IF/ID` (`F2` → `Decode`)

| Field | Width | Source | Destination |
|---|---:|---|---|
| `Instruction[31:0]` | 32 | IF/ID Flush MUX | `CU` (`[31:27]`, `[3]`, `[2:0]`), `RegFile` (`A[26:24]`, `B[23:21]`), `ID/EX1` (`D[20:18]`, `A`, `B`, `Func[2:0]`), `INT UNIT` (`[5:3]`), `MOVS` builder (`[23:18]`), Hazard Detection Unit (`A`, `B`), Decode `HWINT` (`[4] AND [3]`) |
| `PC` | 32 (12 used) | `PC_F2` | `ID/EX1.PC` |

- **Total Bits:** **44 bits** (`Instruction` 32 + `PC` 12) with 12-bit `PC`; **64 bits** (`32 + 32`) if `PC` is kept 32 bits. *(No `IF/ID.HWINT` FF: Decode derives `HWINT = IF/ID.Instruction[4] AND IF/ID.Instruction[3]` after the IF/ID Flush MUX and SWAP/MOVS Injection MUX, feeding `ID/EX1.HWINT` and `HWINT OR` so flushed/swapped cycles never carry a ghost `HWINT = 1`.)*
- **Enable:** `IF/ID_EN = HLT_EN AND NOT Stall_ID` (IF/ID Enable Gate).

---

## 3. `ID/EX1` (`Decode` → `EX1`)

### Data & Metadata Fields

| Field | Width | Source | Destination |
|---|---:|---|---|
| `ReadData1` | 32 | `RegFile.ReadData1` | Port A Forwarding MUX |
| `ReadData2` | 32 | `RegFile.ReadData2` | Port B Forwarding MUX |
| `imm32` | 32 | F2 Immediate DEMUX | ALUSrc MUX, `EX1/EX2.imm32` |
| `PC` | 32 (12 used) | `IF/ID.PC` | `EX1/EX2.PC` |
| `A` | 3 | `IF/ID.Inst[26:24]` | `FORWARDING UNIT.A` |
| `B` | 3 | `IF/ID.Inst[23:21]` | `FORWARDING UNIT.B` |
| `WriteAddress` (`D`) | 3 | `IF/ID.Inst[20:18]` | Hazard Detection Unit, `EX1/EX2.WriteAddress` |
| `Func[2:0]` | 3 | `IF/ID.Inst[2:0]` | `ALU`, `EX1/EX2.Func[2:0]` |
| `HWINT` | 1 | `IF/ID.Instruction[4] AND IF/ID.Instruction[3]` | `HWINT OR`, `EX1/EX2.HWINT` |

### Control Groups (Flushed to `0` by the ID/EX1 Flush MUX on `Flush_ID_EX1`)

| Group | Signals | Status |
|---|---|---|
| `EX1` | `ALUSrc` (1), `InOP` (1), `OutOp` (1), `MOVS` (1), `FlagWrite` (1), `CarryWrite` (1), `SETC` (1) | **Confirmed** |
| `EX2` | `CondJump` (1) | **Confirmed** |
| `M` | `MemRead` (1), `MemWrite` (1), `MemoryOP` (1), `StackOp` (1), `RET/RTI` (1), `CALL` (1), `INT` (1) (7 bits) | **Confirmed** |
| `WB` | `RegWrite` (1), `MemToReg` (1) | **Confirmed** |

- **Total Bits (`ID/EX1`):** **138 bits** (**121** data/metadata [`32+32+32+12+3+3+3+3+1`] + **17** control [`7+1+7+2`]) with 12-bit `PC`; **158 bits** (`141 + 17`) if `PC` is kept 32 bits.

---

## 4. `EX1/EX2` (`EX1` → `EX2`)

### Data & Metadata Fields

| Field | Width | Source | Destination |
|---|---:|---|---|
| `CalculatedValue` | 32 | `ALU` | Forwarding Unit (Port A & Port B Forwarding MUXes), `EX2/MEM.CalculatedValue` |
| `ReadData1(Forwarded)` | 32 (12 used) | Port A Forwarding MUX (`[11:0]` slice in VHDL) | EX2 `ADDER` base (`[11:0]`) |
| `ReadData2(Forwarded)` | 32 | Port B Forwarding MUX | `EX2/MEM.ReadData2(Forwarded)` (`StoreData`) |
| `Immediate-Offset` (`imm32`) | 32 (12 used) | `ID/EX1.imm32` (`[11:0]` slice in VHDL) | EX2 `ADDER`, Branch/Jump Target MUX (`Conditional Immediate`, `[11:0]`) |
| `PC` | 32 (12 used) | `ID/EX1.PC` | `EX2/MEM.PC` |
| `WriteAddress` (`D`) | 3 | `ID/EX1.WriteAddress` | Forwarding Unit, Hazard Detection Unit, `EX2/MEM.WriteAddress` |
| `Func[2:0]` | 3 | `ID/EX1.Func[2:0]` | `FUNC[2:1]` → EX2 Branch Condition MUX & `CCR REG` clear; `FUNC[1]` → `EX1/EX2.RTI` AND gate; `FUNC[0]` → `EX2/MEM.FUNC[0]` |
| `HWINT` | 1 | `ID/EX1.HWINT` | `HWINT OR`, `EX2/MEM.HWINT` |

*(Note: `CCR` is **not** latched inside `EX1/EX2`; `CCR REG` feeds the EX2 Branch Condition MUX and `EX2/MEM.CCR` directly.)*

### Control Groups (Flushed to `0` by the EX1/EX2 Flush MUX on `Flush_EX1_EX2`)

| Group | Signals | Status |
|---|---|---|
| `EX2` | `CondJump` (1) | **Confirmed:** ANDed with the EX2 Branch Condition MUX output |
| `M` | `MemRead` (1), `MemWrite` (1), `MemoryOP` (1), `StackOp` (1), `RET/RTI` (1), `CALL` (1), `INT` (1) (7 bits) | **Confirmed:** `RET/RTI` is ANDed with `FUNC[1]` to derive `EX1/EX2.RTI` |
| `WB` | `RegWrite` (1), `MemToReg` (1) | Feeds Forwarding Unit & Hazard Detection Unit; `EX1/EX2.RTI` joins `WB` bus into the EX2/MEM Flush MUX |

- **Total Bits (`EX1/EX2`):** **117 bits** (**107** data/metadata [`32+12+32+12+12+3+3+1`] + **10** control [`1+7+2`]) with 12-bit `PC`, `ReadData1(Forwarded)`, & `Immediate-Offset` (`[11:0]` sliced from `ID/EX1.imm32`, which stays 32 bits for EX1 ALU); **177 bits** (`167 + 10`) if kept 32 bits.

---

## 5. `EX2/MEM` (`EX2` → `MEM`)

### Data & Metadata Fields

| Field | Width | Source | Destination |
|---|---:|---|---|
| `CalculatedValue` | 32 | `EX1/EX2.CalculatedValue` | Forwarding Unit, `MEM/WB.CalculatedValue` |
| `CalculatedAddress` | 32 (12 used) | EX2 `ADDER` | MEM Address Select MUX (SP vs EA) |
| `ReadData2(Forwarded)` | 32 | `EX1/EX2.ReadData2(Forwarded)` | StoreData MUX |
| `PC` | 32 (12 used) | `EX1/EX2.PC` | `PC+1` / `PC+2` adders, `HWINT` PC (`[31:12]=0`) |
| `CCR` | 3 | Direct `CCR REG` output | CCR-to-PC packing (`[31:29]` = `{C, N, Z}`) |
| `WriteAddress` (`D`) | 3 | `EX1/EX2.WriteAddress` | Forwarding Unit, Hazard Detection Unit, `MEM/WB.WriteAddress` |
| `FUNC[0]` | 1 | `EX1/EX2.FUNC[0]` | `SP` unit (`SP+1` vs `SP-1` update & `SP+1` vs `SP` address; `RST <= 4095`) |
| `HWINT` | 1 | `EX1/EX2.HWINT` | `HWINT OR`, `INT UNIT` (`REST`), StoreData MUX |

### Control Groups (Flushed to `0` by the EX2/MEM Flush MUX on `RST`)

| Group | Signals | Status |
|---|---|---|
| `M` | `MemRead` (1), `MemWrite` (1), `MemoryOP` (1), `StackOp` (1), `RET/RTI` (1), **`CALL` (1), `INT` (1)** (7 bits) | `MemoryOP` drives `PC_EN` (PC Enable Gate) & Mem MUXes; `CALL`/`INT` drive the StoreData MUX; `RET/RTI` forwards to `MEM/WB` |
| `WB` | `RegWrite` (1), `MemToReg` (1), **`RTI` (1)** | `RegWrite` & `MemToReg` feed Forwarding Unit & Hazard Detection Unit; `RTI` comes from `EX1/EX2` |

- **Total Bits (`EX2/MEM`):** **106 bits** (**96** data/metadata [`32+12+32+12+3+3+1+1`] + **10** control [`7+3`]) with 12-bit `CalculatedAddress` & `PC`; **146 bits** (`136 + 10`) if both stay 32 bits.

---

## 6. `MEM/WB` (`MEM` → `WB`)

### Data & Metadata Fields

| Field | Width | Source | Destination |
|---|---:|---|---|
| `CalculatedValue` | 32 | `EX2/MEM.CalculatedValue` | WB MemToReg MUX |
| `WriteAddress` (`D`) | 3 | `EX2/MEM.WriteAddress` | `RegFile.WriteReg`, Forwarding Unit |

- **Enable & Architectural Justification (`Enable = '1'` permanently):** M10K `Mem` updates `ReadData` synchronously on `rising_edge(clk)` without a register enable or flush control. Keeping `MEM/WB.Enable = '1'` permanently aligns `Mem.ReadData` in lockstep with `MEM/WB.WB` (`RegWrite`, `MemToReg`, `RTI`), `MEM/WB.WriteAddress`, and `MEM/WB.RET/RTI`, saving a 32-bit data register (~32 FFs) and keeping Load-Use stalls at 3 cycles. (By contrast, the front end keeps 2-stage Fetch `F1 + F2 → IF/ID` because `IF/ID` must freeze on `Stall_ID`/`HLT` and isolate Decode from `EX2/MEM.MemoryOP` structural overwrites, which M10K `dataout` cannot hold.)
- **RegFile Lockstep (`falling_edge(clk)`):** `RegFile` writes the WB MemToReg MUX output on `falling_edge(clk)` (1st half-cycle) and reads combinationally (2nd half-cycle) before the next `rising_edge(clk)` into `ID/EX1`, resolving the 4-instruction WB-to-ID gap cleanly without forwarding/bypass MUX overhead.

### Control Fields (Flushed to `0` by the MEM/WB Flush MUX / `RST`)

| Field | Signals | Destination |
|---|---|---|
| `WB` | `RegWrite` (1), `MemToReg` (1), **`RTI` (1)** | `RegWrite` → `RegFile` & Forwarding Unit; `MemToReg` → WB MemToReg MUX; `RTI` → CCR Restore MUX & `CCR REG` |
| `MemOP` | `MemoryOP` (1) | `F2 Invalid` OR |
| `RET/RTI` | `RET_RTI` (1) | Return PC MUX, Hazard Detection Unit, `HLT FSM` |

- **Total Bits (`MEM/WB`):** **40 bits** (**35** data/metadata [`32+3`] + **5** control [`3+1+1`]) regardless of `PC` trimming (loaded memory data rides directly in synchronous M10K `Mem.ReadData`).

---

## 7. Standalone Architectural & FSM Registers

| Register / FF | Bits (12b / 32b) | Reset (`RST_eff`) | Notes |
|---|---:|---|---|
| `PC` | **12 / 32** | Sync `M[0]` via Reset PC Load MUX | 12-bit instruction word index (`4096` words) |
| `SP` | **12 / 32** | `4095` (`0xFFF`) | 12-bit stack word index |
| `CCR REG` (`Z, N, C`) | **3** | `"000"` | Read directly in EX2 & EX2/MEM |
| `HWINT PENDING FF` | **1** | `0` | Cleared by `EX2/MEM.HWINT` (`REST`) or `RST_eff` |
| `HLT FSM` | **1** | `0` (`RUNNING`) | 2 states (`RUNNING`, `HALTED`) |
| `RST_FSM` | **2** | `Wait_M0` (async `reset`) | 3 states (`Wait_M0`, `Load_PC`, `RUN`) |
| **Standalone Subtotal** | **31 / 71** (`12+12+3+1+1+2`) | — | Combined with **458 / 618** inter-stage bits = **489 / 689 total FFs** (excl. `RegFile` & `Mem`; zero-extend `[11:0]` `PC` cleanly with `'0'`, never sign-extend) |

---

## 8. Pipeline Register Details

**`PC_F2` + `f2 Flush FF` Register (`F1` → `F2`):**
- `PC_F2` = 12 bits *(32 bits untrimmed)*
- `F2_Flush` = 1 bit
- **Total = 13 bits** *(33 bits untrimmed; `Mem.ReadData` 32 bits sits inside synchronous M10K `Mem`)*

**`IF/ID` Register (`F2` → `Decode`):**
- `Instruction` = 32 bits
- `PC` = 12 bits *(32 bits untrimmed)*
- **Total = 44 bits** *(64 bits untrimmed)*

**`ID/EX1` Register (`Decode` → `EX1`):**
- `WB` = 2 bits *(Control Signals: `RegWrite`, `MemToReg`)*
- `M` = 7 bits *(Control Signals: `MemRead`, `MemWrite`, `MemoryOP`, `StackOp`, `RET/RTI`, `CALL`, `INT`)*
- `EX2` = 1 bit *(Control Signal: `CondJump`)*
- `EX1` = 7 bits *(Control Signals: `ALUSrc`, `InOp`, `OutOp`, `MOVS`, `FlagWrite`, `CarryWrite`, `SETC`)*
- `PC` = 12 bits *(32 bits untrimmed)*
- `ReadData1` = 32 bits
- `ReadData2` = 32 bits
- `imm32` (`Immediate`) = 32 bits
- `A` (`Rsrc1`) = 3 bits
- `B` (`Rsrc2`) = 3 bits
- `WriteAddress` (`D` / `Rdst`) = 3 bits
- `Func[2:0]` = 3 bits
- `HWINT` = 1 bit
- **Total = 138 bits** *(158 bits untrimmed)*

**`EX1/EX2` Register (`EX1` → `EX2`):**
- `WB` = 2 bits *(Control Signals: `RegWrite`, `MemToReg`)*
- `M` = 7 bits *(Control Signals: `MemRead`, `MemWrite`, `MemoryOP`, `StackOp`, `RET/RTI`, `CALL`, `INT`)*
- `EX2` = 1 bit *(Control Signal: `CondJump`)*
- `PC` = 12 bits *(32 bits untrimmed)*
- `CalculatedValue` (`ALUResult`) = 32 bits
- `ReadData1(Forwarded)` = 12 bits *(32 bits untrimmed; `[11:0]` sliced for 4K EX2 `ADDER`)*
- `ReadData2(Forwarded)` = 32 bits
- `Immediate-Offset` (`imm32`) = 12 bits *(32 bits untrimmed; `[11:0]` sliced from `ID/EX1.imm32`)*
- `WriteAddress` (`D` / `Rdst`) = 3 bits
- `Func[2:0]` = 3 bits
- `HWINT` = 1 bit
- **Total = 117 bits** *(177 bits untrimmed)*

**`EX2/MEM` Register (`EX2` → `MEM`):**
- `WB` = 3 bits *(Control Signals: `RegWrite`, `MemToReg`, `RTI`)*
- `M` = 7 bits *(Control Signals: `MemRead`, `MemWrite`, `MemoryOP`, `StackOp`, `RET/RTI`, `CALL`, `INT`)*
- `PC` = 12 bits *(32 bits untrimmed)*
- `CalculatedValue` (`ALUResult`) = 32 bits
- `CalculatedAddress` = 12 bits *(32 bits untrimmed)*
- `ReadData2(Forwarded)` (`StoreData`) = 32 bits
- `CCR` (`Flags`) = 3 bits
- `WriteAddress` (`D` / `Rdst`) = 3 bits
- `FUNC[0]` = 1 bit
- `HWINT` = 1 bit
- **Total = 106 bits** *(146 bits untrimmed)*

**`MEM/WB` Register (`MEM` → `WB`):**
- `WB` = 3 bits *(Control Signals: `RegWrite`, `MemToReg`, `RTI`)*
- `MemOP` = 1 bit *(Control Signal)*
- `RET/RTI` = 1 bit *(Control Signal)*
- `CalculatedValue` (`ALUResult`) = 32 bits
- `WriteAddress` (`D` / `Rdst`) = 3 bits
- **Total = 40 bits** *(loaded memory data reads directly from synchronous M10K `Mem.ReadData` 32 bits with `MEM/WB.Enable = 1`)*

**Standalone Architectural & FSM Registers:**
- `PC` = 12 bits *(32 bits untrimmed)*
- `SP` = 12 bits *(32 bits untrimmed)*
- `CCR REG` = 3 bits
- `HWINT PENDING FF` = 1 bit
- `HLT FSM` = 1 bit
- `RST_FSM` = 2 bits
- **Total = 31 bits** *(71 bits untrimmed)*

### Final Bit-Count Table

| Register Group | Data / Metadata | Control Signals | Total Bits (12b Addr) | Total Bits (32b Full PC) |
|---|---:|---:|---:|---:|
| `PC_F2` + `f2 Flush FF` | 12 / 32 | 1 | **13** | **33** |
| `IF/ID` | 44 / 64 | 0 | **44** | **64** |
| `ID/EX1` | 121 / 141 | 17 | **138** | **158** |
| `EX1/EX2` | 107 / 167 | 10 | **117** | **177** |
| `EX2/MEM` | 96 / 136 | 10 | **106** | **146** |
| `MEM/WB` | 35 / 35 | 5 | **40** | **40** |
| **Inter-Stage Total (`PC_F2..MEM/WB`)** | **415 / 575** | **43** | **458** | **618** |
| Standalone (`PC`, `SP`, `CCR`, `HWINT FF`, `HLT`, `RST_FSM`) | 31 / 71 | 0 | **31** | **71** |
| **All Processor FFs (Excl. `RegFile` & `Mem`)** | **446 / 646** | **43** | **489** | **689** |

> **VHDL Implementation Notes (`src/`):** [Diagram.drawio.xml](../master/design/Diagram.drawio.xml) stays unchanged as the logical schematic while VHDL implements the `[11:0]` trims (`-200` FFs total), zero-extends unsigned `PC` (`(31 downto 12 => '0') & PC` for `CALL`/`INT`/`HWINT`, never sign-extending), reads `Mem.ReadData[11:0]` directly on Reset `M[0]`/`RET`/`RTI`, applies control-only flushes (`18`/`11`/`11`/`5` bits incl. the 1-bit `HWINT`; see §9 note), and optionally trims `15` more FFs (**`443` / `474`** total) by dropping `IF/ID` `RESERVED[17:6]` (`-12b`) and deriving `MemoryOP = MemRead OR MemWrite` inside `MEM` (`-3b`).

---

## 9. VHDL Implementation (`src/pipeline_regs.vhd`)

Six entities (architecture `rtl`), all **synchronous** on active-high `rst_eff`; address/PC fields `[11:0]`; always-enabled registers have no `en` port. Control bundles are plain vectors, bit order (MSB..LSB): `ex1(6:0)` = `ALUSrc, InOp, OutOp, MOVS, FlagWrite, CarryWrite, SETC`; `ex2` = `CondJump`; `m(6:0)` = `MemRead, MemWrite, MemoryOP, StackOp, RET_RTI, CALL, INT`; `wb(1:0)` = `RegWrite, MemToReg`; `wb(2:0)` = `RegWrite, MemToReg, RTI`.

| Entity | Ports (`clk`, `rst_eff` always present) | FFs | Reset / flush behavior |
|---|---|---:|---|
| `pc_f2_reg` | `en`, `pc_in[11:0]`, `f2_flush_d` -> `pc_f2[11:0]`, `f2_flush` | 13 | `pc_f2` loads only when `en`; `rst_eff` -> `0`. `f2_flush` not gated by `en`: `rst_eff` -> `1`, else follows `f2_flush_d` |
| `if_id_reg` | `en`, `instr_in[31:0]`, `pc_in[11:0]` -> `instr[31:0]`, `pc[11:0]` | 44 | `rst_eff` clears (priority), else load if `en`. The IF/ID Flush MUX is upstream |
| `id_ex1_reg` | `flush`; `_i` in / `_o` out: `read_data1[32]`, `read_data2[32]`, `imm32[32]`, `pc[12]`, `a[3]`, `b[3]`, `d[3]`, `func[3]`, `hwint`, `ex1[7]`, `ex2`, `m[7]`, `wb[2]` | 138 | data free-running; `hwint/ex1/ex2/m/wb` zeroed on `rst_eff OR flush` |
| `ex1_ex2_reg` | `flush`; `_i`/`_o`: `calc_value[32]`, `read_data1[12]`, `read_data2[32]`, `imm[12]`, `pc[12]`, `d[3]`, `func[3]`, `hwint`, `ex2`, `m[7]`, `wb[2]` | 117 | data free-running; `hwint/ex2/m/wb` zeroed on `rst_eff OR flush` |
| `ex2_mem_reg` | `_i`/`_o`: `calc_value[32]`, `calc_addr[12]`, `read_data2[32]`, `pc[12]`, `ccr[3]`, `d[3]`, `func0`, `hwint`, `m[7]`, `wb[3]` | 106 | no flush port; `hwint/m/wb` zeroed on `rst_eff` |
| `mem_wb_reg` | `_i`/`_o`: `calc_value[32]`, `d[3]`, `wb[3]`, `mem_op`, `ret_rti` | 40 | no flush port; `wb/mem_op/ret_rti` zeroed on `rst_eff` |

> **Note: HWINT flush.** Deliberate deviation from the flush widths above: the 1-bit `hwint` metadata **is** flushed (`id_ex1`/`ex1_ex2` on `rst_eff OR flush`, `ex2_mem` on `rst_eff`). Otherwise a squashed `HWINT` would still reach `EX2/MEM.HWINT` and clear `HWINT PENDING FF`, losing the interrupt that [int_unit.md](../units/int_unit.md) promises will auto re-inject. Control-reset widths become **18 / 11 / 11 / 5** bits (`ID/EX1` / `EX1/EX2` / `EX2/MEM` / `MEM/WB`, was 17 / 10 / 10 / 5); total FF counts are unchanged.

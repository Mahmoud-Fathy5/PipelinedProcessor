# Forwarding Unit Documentation (Confirmed)

> **Diagram Block:** `FORWARDING UNIT` (`lMy2ZUsteP7GXWfD9EDb-101`) in Execute-1 Stage  
> **Source of truth:** [Diagram-updated.drawio.xml](design/Diagram-updated.drawio.xml) · [instructions.md](instructions.md#L289) · [diagram_documentation.md](diagram_documentation.md)  
> **Status:** **Confirmed** (all inputs, `MemToReg` suppression, `MOVS` gating, and priority verified).

---

## 1. Inputs (`Diagram-updated.drawio.xml`)

| Input | Source | Edge / Cell ID | Notes |
|---|---|---|---|
| `A` (`ID/EX1.A`) | `ID/EX1` | `lOKtd7Yju2Oe_R-b4Yym-31` | 3-bit source register 1 |
| `B` (`ID/EX1.B`) | `ID/EX1` | `lOKtd7Yju2Oe_R-b4Yym-33` | 3-bit source register 2 |
| `MOVS` | `ID/EX1.EX1` | `Bp7aH2Xenu6jLRE5qLfv-309` | Suppresses **only** `EX1/EX2` forwarding (from its `MOV` partner) |
| `EX1/EX2.WriteAddress` (`D`) | `EX1/EX2` (`JUNC(-280)`) | `Bp7aH2Xenu6jLRE5qLfv-283` | 3-bit destination register |
| `EX1/EX2.RegWrite` | `EX1/EX2.WB` | `Bp7aH2Xenu6jLRE5qLfv-297` | Write enable for ALU / `IN` result |
| `EX1/EX2.MemToReg` | `EX1/EX2.WB` | `AJkUFUV-pGmjdCgnBkmP-116` | Suppresses forwarding from in-flight `LDD`/`POP` |
| `EX2/MEM.WriteAddress` (`D`) | `EX2/MEM` (`JUNC(-284)`) | `Bp7aH2Xenu6jLRE5qLfv-288` | 3-bit destination register |
| `EX2/MEM.RegWrite` | `EX2/MEM.WB` | `Bp7aH2Xenu6jLRE5qLfv-298` | Write enable |
| `EX2/MEM.MemToReg` | `EX2/MEM.WB` | `AJkUFUV-pGmjdCgnBkmP-118` | Suppresses forwarding from `LDD`/`POP` before `MEM/WB` |
| `MEM/WB.WriteAddress` (`D`) | `MEM/WB` (`JUNC(-289)`) | `Bp7aH2Xenu6jLRE5qLfv-291` | 3-bit destination register |
| `MEM/WB.RegWrite` | `MEM/WB.WB` | `Bp7aH2Xenu6jLRE5qLfv-306` | Write enable (`LDD`/`POP` valid here via `MUX[b-14]`) |

---

## 2. Outputs & Multiplexer Mapping

| Output | Target | Selects Between (`00` / `01` / `10` / `11`) |
|---|---|---|
| `FwdA[1:0]` (`Bp7aH2Xenu6jLRE5qLfv-251`) | `MUX[-240]` (Port A) | `ID/EX1.ReadData1` · `EX1/EX2.CalculatedValue` (`-258`) · `EX2/MEM.CalculatedValue` (`-271`) · `MEM/WB.WriteData` (`-276`) |
| `FwdB[1:0]` (`Bp7aH2Xenu6jLRE5qLfv-250`) | `MUX[-245]` (Port B) | `ID/EX1.ReadData2` · `EX1/EX2.CalculatedValue` (`-253`) · `EX2/MEM.CalculatedValue` (`-262`) · `MEM/WB.WriteData` (`-279`) |

---

## 3. Exact Priority & Gating Equations

```text
EX1_EX2_Fwd_En = EX1/EX2.RegWrite AND NOT EX1/EX2.MemToReg AND NOT ID/EX1.MOVS
EX2_MEM_Fwd_En = EX2/MEM.RegWrite AND NOT EX2/MEM.MemToReg
MEM_WB_Fwd_En  = MEM/WB.RegWrite
```

For each port `R ∈ {A, B}` (with priority **`EX1/EX2 > EX2/MEM > MEM/WB`**):
```text
if    EX1_EX2_Fwd_En = '1' and EX1/EX2.D = ID/EX1.R  then select EX1/EX2.CalculatedValue
elsif EX2_MEM_Fwd_En = '1' and EX2/MEM.D = ID/EX1.R  then select EX2/MEM.CalculatedValue
elsif MEM_WB_Fwd_En  = '1' and MEM/WB.D  = ID/EX1.R  then select MEM/WB.WriteData
else                                                      select ID/EX1.ReadData
```

### Design Notes
1. **`MOVS` selective masking:** `MOVS` (`ID/EX1.MOVS = 1`) only disables `EX1/EX2` forwarding (the first half `MOV` writing `Rdst`), so `MOVS` still receives valid updates from older producers in `EX2/MEM` or `MEM/WB` (e.g., `ADD R2, R4, R5` followed by `SWAP R1, R2`).
2. **`IN` forwarding with 0 stalls:** Because `IN Port` (`AJkUFUV-pGmjdCgnBkmP-108`) feeds EX1 ALU Input B via `MUX[AJkUFUV-pGmjdCgnBkmP-109]` (`InOP`, `FUNC = 111` `PASS B`), `IN` writes its result into `EX1/EX2.CalculatedValue` and forwards like any ALU instruction.
3. **`LDD`/`POP` safety:** `NOT MemToReg` blocks `EX1/EX2` and `EX2/MEM` forwarding on loads while `HAZERD DETECTION UNIT` stalls dependent consumers until `LDD`/`POP` reaches `MEM/WB` (`MUX[b-14]`).

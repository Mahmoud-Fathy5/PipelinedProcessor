# Forwarding Unit Documentation (Living Spec)

> **Diagram Block:** `FORWARDING UNIT` (`lMy2ZUsteP7GXWfD9EDb-101`)  
> **Source of truth:** [Diagram-updated.drawio.xml](design/Diagram-updated.drawio.xml) + [instructions.md](instructions.md)  
> **Status:** `[Pending EX1 Review]` — Initial inventory from `Diagram-updated.drawio.xml`; exact priority, `LDD`/`POP` exclusion, and comparator details will be verified in EX1 review.

---

## 1. Inputs Currently Wired in `Diagram-updated.drawio.xml`

| Input | Source | Notes |
|---|---|---|
| `A` (`ID/EX1.A`) | `ID/EX1` (`Yym-31`) | 3-bit source register 1 |
| `B` (`ID/EX1.B`) | `ID/EX1` (`Yym-33`) | 3-bit source register 2 |
| `EX1/EX2.WriteAddress` (`D`) | `EX1/EX2` (`fv-283`) | 3-bit destination register |
| `EX1/EX2.RegWrite` | `EX1/EX2.WB` (`fv-297`) | Write enable |
| `EX2/MEM.WriteAddress` (`D`) | `EX2/MEM` (`fv-288`) | 3-bit destination register |
| `EX2/MEM.RegWrite` | `EX2/MEM.WB` (`fv-298`) | Write enable |
| `MEM/WB.WriteAddress` (`D`) | `MEM/WB` (`fv-291`) | 3-bit destination register |
| `MEM/WB.RegWrite` | `MEM/WB.WB` (`fv-306`) | Write enable |
| `MOVS` | `ID/EX1.EX1` (`fv-309`) | Disables forwarding from immediately preceding `MOV` (`EX1/EX2`) |

---

## 2. Outputs

| Output | Target | Selects Between |
|---|---|---|
| `FwdA[1:0]` (`fv-251`) | `MUX[-240]` (Port A) | `ID/EX1.ReadData1`, `EX1/EX2` ALU result, `EX2/MEM` result (`MUX[-172]` after `IN Port`), `MEM/WB` `WriteData` (`MUX[b-14]`) |
| `FwdB[1:0]` (`fv-250`) | `MUX[-245]` (Port B) | `ID/EX1.ReadData2`, `EX1/EX2` ALU result, `EX2/MEM` result (`MUX[-172]` after `IN Port`), `MEM/WB` `WriteData` (`MUX[b-14]`) |

---

## 3. Open Items `[Pending EX1 Review]`

- Verify priority order (`EX1/EX2` > `EX2/MEM` > `MEM/WB`) and ensure `EX1/EX2.MemToReg` / `EX2/MEM.MemToReg` cannot forward stale ALU/address values for `LDD`/`POP`.
- Verify `MOVS` gating (`MOVS` disables only `EX1/EX2` ALU forwarding from its `MOV` partner, NOT `EX2/MEM` or `MEM/WB` forwarding if an even earlier instruction wrote `Rdst`? Wait — check both!).
- Verify whether unused `A`/`B` (`000` for `R0`) needs `ReadsA`/`ReadsB` qualification (`instructions.md` §8).

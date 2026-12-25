/* Tab 1: Archify-powered System Architecture, Corrected MEM-vs-F1 Walkthroughs & FSM Simulators. */
(function () {
  "use strict";

  const SVG_NS = "http://www.w3.org/2000/svg";
  const STAGES = ["F1", "F2", "ID", "EX1", "EX2", "MEM", "WB"];

  function el(tag, attrs = {}, text = null) {
    const node = document.createElementNS(SVG_NS, tag);
    for (const [k, v] of Object.entries(attrs)) node.setAttribute(k, String(v));
    if (text !== null) node.textContent = text;
    return node;
  }

  function esc(str) {
    return String(str)
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;");
  }

  // -------------------------------------------------------------------------
  // 0. RELOCATED CUSTOM MASTER PIPELINE SVG (DOCS-ALIGNED MEM/WB LOOP)
  // -------------------------------------------------------------------------
  const ARCH_BLOCKS = [
    // Fetch F1/F2
    {
      id: "rst_fsm", x: 32, y: 50, w: 120, h: 66, label: "RST_FSM", sub: "Wait_M0·Load·RUN",
      stage: "GLOBAL", layers: ["int", "fetch"], color: "var(--c-int)", unit: "rst_fsm",
      file: "src/rst_fsm.vhd", ffs: "2 FFs",
      summary: "3-state Moore FSM that stretches external async active-low rst='0' into active-high rst_eff for >= 2 rising clock edges so synchronous M10K Mem reads M[0] then PC latches M[0].",
      ports: ["in: clk, rst (async active-low)", "out: rst_eff (active-high)"],
      eqs: "Wait_M0 (rst='0' async) -> Load_PC (1st clk) -> RUN (2nd clk)\nrst_eff = '0' when state=RUN else '1'",
      links: ["Global sync reset/flush trunk", "Forces Mem.Addr=0 during reset", "Presets f2_Flush FF to '1'"],
    },
    {
      id: "pc_mux", x: 32, y: 155, w: 120, h: 120, label: "PC + F1 MUX", sub: "12-bit · Refetch",
      stage: "F1", layers: ["fetch", "branch", "int"], color: "var(--c-fetch)", unit: "fetch_stage",
      file: "src/fetch_stage.vhd", ffs: "12 FFs",
      summary: "Drives Mem.Address in Fetch Cycle 1 (F1) and computes next PC with priority: RST_eff > CondJump > MEM/WB.RET > UncondJump/Call > Refetch(PC_F2) > PC+1.",
      ports: ["in: rst_eff, hlt_pc_en, mem_op, cond_target, ret_target, pc_f2", "out: pc_out[11:0], mem_addr_out[11:0]"],
      eqs: "pc_en = hlt_pc_en & (~ex2_mem_memory_op | redirect_active | refetch)\nmem_addr = 0 (rst) | mem_stage_addr (mem_op) | int_index (is_int) | PC",
      links: ["Drives M10K Mem.Address in F1", "Latches into PC_F2 for F2 pairing"],
    },
    {
      id: "mem_m10k", x: 188, y: 145, w: 136, h: 140, label: "M10K Mem", sub: "4096×32 · Sync",
      stage: "F1→F2 / MEM", layers: ["fetch", "mem"], color: "var(--c-mem)", unit: "memory",
      file: "src/memory.vhd", ffs: "16 M10K",
      summary: "Unified single-port Von-Neumann synchronous RAM shared by Fetch (F1→F2) and MEM stage data/stack accesses. Read data appears 1 clock edge after Address is driven. Collisions happen ONLY between MEM and F1 in the same clock cycle.",
      ports: ["in: clk, mem_read, mem_write, address[11:0], write_data[31:0]", "out: read_data[31:0]"],
      eqs: "if rising_edge(clk):\n  if mem_write='1' then ram(addr) <= write_data;\n  if mem_read='1'  then read_data <= ram(addr);",
      links: ["Address from F1 MUX (Fetch) or MEM (Data/Stack)", "ReadData feeds F2 MUXes & WB MemToReg"],
    },
    {
      id: "pc_f2", x: 188, y: 310, w: 136, h: 58, label: "PC_F2 + Flush", sub: "12b PC + 1b FF",
      stage: "F1→F2", layers: ["fetch", "branch"], color: "var(--c-reg)", unit: "pc_f2_reg",
      file: "src/pipeline_regs.vhd", ffs: "13 FFs",
      summary: "Bridges F1 and F2 alongside synchronous Mem.ReadData. Holds PC_F2 across stalls for re-fetch; f2_flush presets to '1' on rst_eff to discard dummy M[0].",
      ports: ["in: clk, rst_eff, en (pc_f2_en), pc_in[11:0], f2_flush_d", "out: pc_f2[11:0], f2_flush"],
      eqs: "f2_invalid = mem_wb_mem_op | f2_flush\nf2_flush <= '1' on rst_eff else f2_flush_d",
      links: ["Feeds IF/ID.PC and F1 Refetch MUX"],
    },
    {
      id: "int_unit", x: 358, y: 50, w: 126, h: 66, label: "INT UNIT", sub: "Pending FF · Vec",
      stage: "F1/F2", layers: ["int", "fetch"], color: "var(--c-int)", unit: "int_unit",
      file: "src/int_unit.vhd", ffs: "1 FF",
      summary: "Implements INT-as-CALL: latches async external intr, injects HWINT on clean F2 boundaries, drives vector address M[1/2/3] in F1, retries on MemoryOP collisions, clears only on EX2/MEM.HWINT.",
      ports: ["in: hw_int, f2_inst[5:3], ifid_inst[5:3], hwint_exist, ex2_mem_hwint, f2_invalid, imm32_valid, halted", "out: inject_hwint, is_int, int_index[1:0]"],
      eqs: "inject_hwint = pending & ~hwint_exist & ~f2_invalid & ~imm32_valid & ~halted\nint_index = {~sel_hw, sel_hw | sel_idx} (1=HW, 2=INT0, 3=INT1)",
      links: ["Cleared only when EX2/MEM.HWINT commits", "Auto-retries if squashed by earlier branch"],
    },
    {
      id: "f2_mux", x: 358, y: 145, w: 126, h: 140, label: "F2 Front MUX", sub: "DEMUX·HW·SWP",
      stage: "F2", layers: ["fetch", "int", "branch"], color: "var(--c-fetch)", unit: "fetch_stage",
      file: "src/fetch_stage.vhd", ffs: "0 (comb)",
      summary: "Fetch Cycle 2 (F2) instruction path: peels Word 2 (Imm32 DEMUX -> NOP on inst path), injects HWINT (0xE000001F), swaps SWAP->MOVS, or flushes to NOP.",
      ports: ["in: mem_read_data, imm32_valid, inject_hwint, is_swp, flush_if_id", "out: f2_inst_out[31:0], f2_imm32_out[31:0], f2_invalid"],
      eqs: "Priority: is_swp -> MOVS | inject_hwint -> HWINT\n        | flush_if_id | imm32_valid -> NOP | mem_read_data",
      links: ["Feeds IF/ID and INT UNIT F2_Inst[5:3]", "Word 2 passes to Decode/ID_EX1 & early JMP target"],
    },
    // IF/ID
    {
      id: "if_id", x: 512, y: 120, w: 36, h: 255, label: "IF/ID", sub: "44b", vertical: true,
      stage: "F2→ID", layers: ["fetch", "data", "branch", "int"], color: "var(--c-reg)", unit: "if_id_reg",
      file: "src/pipeline_regs.vhd", ffs: "44 FFs",
      summary: "Stores fetched 32-bit instruction and paired 12-bit PC_F2. Enabled by HLT_EN & ~Stall_ID so SWAP stays frozen while MOVS enters, and Word 1 waits on W8_IMM32.",
      ports: ["in: en, instr_in[31:0], pc_in[11:0]", "out: instr[31:0], pc[11:0]"],
      eqs: "IF/ID_EN = HLT_EN & ~Stall_ID",
      links: ["Feeds CU, RegFile, Decode, HDU, INT retry"],
    },
    // Decode
    {
      id: "cu", x: 578, y: 50, w: 128, h: 72, label: "Control Unit", sub: "CU · Decode",
      stage: "ID", layers: ["fetch", "data", "mem", "branch", "int"], color: "var(--c-accent)", unit: "control_unit",
      file: "src/control_unit.vhd", ffs: "0 (comb)",
      summary: "Decodes opcode[4:0], func[2:0], int_bit, and f2_invalid into single-gate class signals, ReadA/ReadB qualifiers, W8_IMM32, IS_SWP, Jump/Call, ALU/CCR/MEM/WB bundles.",
      ports: ["in: opcode[4:0], func[2:0], int_bit, f2_invalid", "out: imm32_valid, w8_imm32, is_swp, jump_or_call, read_a/b, M/EX/WB"],
      eqs: "imm32_valid = op4 & ~f2_invalid\nw8_imm32    = op4 & f2_invalid\njump_or_call = IsCTL & op4 & F2 & F1",
      links: ["Encodes 7-bit M into 3-bit m_code in decode_stage"],
    },
    {
      id: "regfile", x: 578, y: 155, w: 128, h: 120, label: "RegFile", sub: "8×32b · ½-Clk",
      stage: "ID / WB", layers: ["data"], color: "var(--c-data)", unit: "register_file",
      file: "src/register_file.vhd", ffs: "256 FFs",
      summary: "8×32-bit GPR array. Writes on falling_edge(clk) (1st half of WB cycle) and reads combinationally (2nd half of ID cycle) to eliminate the 4-instruction WB→ID hazard with 0 stalls.",
      ports: ["in: clk, rst, reg_write, read_addr1/2[2:0], write_addr[2:0], write_data[31:0]", "out: read_data1/2[31:0]"],
      eqs: "falling_edge(clk): if reg_write='1' then regs(D) <= WriteData\nReadData1/2 <= regs(A/B) (comb)",
      links: ["Blackboxed in top-level synthesized RTL view"],
    },
    {
      id: "hlt_fsm", x: 578, y: 305, w: 128, h: 66, label: "HLT FSM", sub: "Mealy · 1 FF",
      stage: "ID", layers: ["int", "branch"], color: "var(--c-branch)", unit: "hlt_fsm",
      file: "src/hlt_fsm.vhd", ffs: "1 FF",
      summary: "Freezes PC and IF/ID immediately on non-speculative HLT (masked by CondJump & MEM/WB.RET). Blocks Inject HWINT and injects NOP into ID/EX1 while older stages drain.",
      ports: ["in: is_hlt, conditional_jump, mem_wb_ret, rst_eff", "out: hlt_en, hlt_pc_en, halted"],
      eqs: "halt_trigger = is_hlt & ~cond_jump & ~mem_wb_ret\nhalt_active  = (halted_q | halt_trigger) & ~rst_eff",
      links: ["Exits only on rst_eff"],
    },
    // ID/EX1
    {
      id: "id_ex1", x: 736, y: 120, w: 36, h: 255, label: "ID/EX1", sub: "114b", vertical: true,
      stage: "ID→EX1", layers: ["data", "mem", "branch", "int"], color: "var(--c-reg)", unit: "id_ex1_reg",
      file: "src/pipeline_regs.vhd", ffs: "114 FFs",
      summary: "Carries operands (Imm32 shared onto ReadData2 for ALU imm ops), 12-bit imm/PC, A/B/D/func, HWINT, and control bundles. Flush zeroes controls + HWINT.",
      ports: ["in: flush, read_data1/2, imm12, pc, a/b/d/func, hwint, ex1/ex2/m/wb"],
      eqs: "Optimized from 138b -> 114b via M2 (3b m_code) & shared read_data2",
      links: ["Feeds EX1 & Forwarding Unit"],
    },
    // EX1
    {
      id: "io_ports", x: 802, y: 50, w: 126, h: 66, label: "IN / OUT Port", sub: "32b IO · 0 Stall",
      stage: "EX1", layers: ["data"], color: "var(--c-data)", unit: "execute1_stage",
      file: "src/execute1_stage.vhd", ffs: "32 I/O",
      summary: "IN.PORT enters EX1 ALU Port B (PASS B) and forwards with 0 stalls. OUT.PORT registers forwarded Port B on OutOp (packed into Cyclone V I/O pad FFs).",
      ports: ["in: in_port[31:0], out_op", "out: out_port[31:0]"],
      eqs: "alu_b = in_port (in_op) else fwd_b_val\nout_port_q <= fwd_b_val when out_op='1'",
      links: ["External I/O pins"],
    },
    {
      id: "alu", x: 802, y: 145, w: 126, h: 120, label: "EX1 ALU", sub: "Fwd · 3-Way B",
      stage: "EX1", layers: ["data"], color: "var(--c-data)", unit: "alu",
      file: "src/alu.vhd", ffs: "0 (comb)",
      summary: "Shared 33-bit add/sub/inc adder + 5-stage reversible barrel shifter + AND/NOT/PASS-B. Preceded by Forwarding MUXes A/B and collapsed 3-way Port B priority MUX (IN.PORT > Imm32 > FwdB).",
      ports: ["in: a[31:0], b[31:0], func[2:0]", "out: result[31:0], z, n, c"],
      eqs: "000 ADD · 001 SUB · 010 INC · 011 SHL\n100 AND · 101 NOT · 110 SHR · 111 PASS B",
      links: ["Inside execute1_stage alongside ccr_reg & OUT.PORT"],
    },
    {
      id: "ccr", x: 802, y: 300, w: 126, h: 66, label: "CCR REG", sub: "{C, N, Z} · 3 FFs",
      stage: "EX1/EX2", layers: ["data", "branch", "int"], color: "var(--c-branch)", unit: "ccr_reg",
      file: "src/ccr_reg.vhd", ffs: "3 FFs",
      summary: "Condition code register {C, N, Z}. Updated in EX1 by ALU/SETC, read directly by EX2 (0-stall branch resolution), cleared per tested flag on taken JZ/JN/JC, restored on MEM/WB.RTI.",
      ports: ["in: z/n/c_in, setc, rti_flags[2:0], mem_wb_rti, flag/carry_write, cond_jump", "out: ccr_out[2:0]"],
      eqs: "Priority: RTI restore > taken CondJump clear > ALU/SETC write",
      links: ["Directly feeds EX2 branch MUX & EX2/MEM.CCR"],
    },
    // EX1/EX2
    {
      id: "ex1_ex2", x: 958, y: 120, w: 36, h: 255, label: "EX1/EX2", sub: "81b", vertical: true,
      stage: "EX1→EX2", layers: ["data", "mem", "branch", "int"], color: "var(--c-reg)", unit: "ex1_ex2_reg",
      file: "src/pipeline_regs.vhd", ffs: "81 FFs",
      summary: "Carries 32b calc_value (also carries STD/PUSH store data!), 12b base/imm/PC, D/func, HWINT, and control bundles.",
      ports: ["in: flush, calc_value, read_data1[11:0], imm[11:0], pc[11:0], d, func, hwint, ex2/m/wb"],
      eqs: "Optimized from 117b -> 81b by sharing calc_value for STD/PUSH",
      links: ["Forwards calc_value to EX1"],
    },
    // EX2
    {
      id: "ex2_stage", x: 1024, y: 145, w: 128, h: 175, label: "EX2 Stage", sub: "Branch · 12b Add",
      stage: "EX2", layers: ["branch", "mem", "int"], color: "var(--c-branch)", unit: "execute2_stage",
      file: "src/execute2_stage.vhd", ffs: "0 (comb)",
      summary: "Resolves conditional branches (JZ/JN/JC — Predict Not Taken) using direct CCR & FUNC[2:1], and shares ONE 12-bit adder for both LDD/STD effective address and CALL/INT/HWINT saved PC.",
      ports: ["in: read_data1[11:0], imm[11:0], pc[11:0], func, hwint, cond_jump, m, wb, ccr", "out: cond_jump_taken, cond_target, calc_addr, wb_out"],
      eqs: "cond_jump_taken = ex1_ex2.cond_jump & mux4(Z,N,C,0)[func(2:1)]\ncalc_addr = base+imm (EA) | PC+{2|1|0} (CALL/INT/HWINT)",
      links: ["Taken branch flushes F2, IF/ID, ID/EX1, EX1/EX2 & clears flag"],
    },
    // EX2/MEM
    {
      id: "ex2_mem", x: 1184, y: 120, w: 36, h: 255, label: "EX2/MEM", sub: "58b", vertical: true,
      stage: "EX2→MEM", layers: ["data", "mem", "int"], color: "var(--c-reg)", unit: "ex2_mem_reg",
      file: "src/pipeline_regs.vhd", ffs: "58 FFs",
      summary: "Carries calc_value, 12b calc_addr (EA or saved PC), CCR, D, func0, HWINT (commit point!), 3b m_code, and 3b WB. Flushes only on rst_eff.",
      ports: ["in: calc_value, calc_addr, ccr, d, func0, hwint, m, wb"],
      eqs: "Optimized from 106b -> 58b via shared EX2 adder & calc_value",
      links: ["EX2/MEM.HWINT clears HWINT PENDING FF", "Feeds MEM Stage underneath M10K Mem"],
    },
    // Lower Row: Docs-Aligned Von-Neumann MEM & WB Loop underneath M10K Mem & F2!
    {
      id: "mem_stage", x: 34, y: 462, w: 216, h: 118, label: "MEM Stage", sub: "SP Unit (4095) · Pack",
      stage: "MEM", layers: ["mem", "int"], color: "var(--c-mem)", unit: "memory_stage",
      file: "src/memory_stage.vhd", ffs: "12 FFs (SP)",
      summary: "Relocated beneath PC & M10K Mem (matching docs/master/design/Diagram.drawio.xml). Instantiates 12-bit SP unit (init 4095, pre-inc POP/RET/RTI, post-dec PUSH/CALL/INT/HWINT), selects SP vs CalcAddr, and packs StoreData.",
      ports: ["in: calc_value, calc_addr, ccr, func0, m_code", "out: mem_addr, store_data, sp_val, mem_read/write, memory_op, ret_rti"],
      eqs: "store_data = {saved_flags, 17'b0, calc_addr} (CALL/INT) else calc_value\nmem_addr   = sp_addr (stack_op) else calc_addr",
      links: ["Drives M10K Mem directly above (collides ONLY with F1!)", "Feeds MEM/WB register right beside it"],
    },
    {
      id: "mem_wb", x: 286, y: 460, w: 36, h: 138, label: "MEM/WB", sub: "40b", vertical: true,
      stage: "MEM→WB", layers: ["data", "mem", "branch"], color: "var(--c-reg)", unit: "mem_wb_reg",
      file: "src/pipeline_regs.vhd", ffs: "40 FFs",
      summary: "Always-enabled (EN='1') lockstep register directly below M10K Mem so synchronous Mem.ReadData aligns with WB controls, WriteAddress, MemOP (for F2_invalid), and RET/RTI.",
      ports: ["in: calc_value, d, wb[2:0], mem_op, ret_rti"],
      eqs: "EN = '1' permanently (saves 32-bit data register!)",
      links: ["MemOP -> F2_invalid · RET/RTI -> F1 redirect"],
    },
    {
      id: "wb_stage", x: 356, y: 462, w: 128, h: 118, label: "WB Stage", sub: "M2R · RET/RTI",
      stage: "WB", layers: ["data", "mem", "branch", "int"], color: "var(--c-data)", unit: "writeback_stage",
      file: "src/writeback_stage.vhd", ffs: "0 (comb)",
      summary: "Selects Mem.ReadData (LDD/POP) or CalcValue (ALU/IN) for RegFile writeback & EX1 forwarding. Slices Mem.ReadData[11:0] for RET/RTI PC and [31:29] for RTI CCR restore.",
      ports: ["in: mem_wb_wb[2:0], mem_wb_calc_value, mem_read_data", "out: reg_write, rti, wb_write_data, rti_flags, ret_target_pc"],
      eqs: "wb_write_data = mem_read_data (MemToReg) else calc_value\nret_target_pc = mem_read_data[11:0] · rti_flags = mem_read_data[31:29]",
      links: ["Short upward loop to RegFile (falling_edge)", "Forwards WriteData to EX1"],
    },
    {
      id: "hdu", x: 562, y: 472, w: 162, h: 92, label: "Hazard Det. Unit", sub: "3-Stg LU · Flush",
      stage: "CTRL", layers: ["fetch", "data", "mem", "branch", "int"], color: "var(--c-branch)", unit: "hazard_detection_unit",
      file: "src/hazard_detection_unit.vhd", ffs: "0 (comb)",
      summary: "Checks 3-stage Load-Use (ID/EX1, EX1/EX2, EX2/MEM MemToReg & D=A/B) qualified by ReadA/ReadB, handles W8_IMM32, SWAP refetch, RET/RTI_in_pipe squash, and all stage flushes.",
      ports: ["in: f2_invalid, w8_imm32, is_swp, redirects, hlt_halted, ret_rti_pipe, LU stages", "out: stall_id, refetch, pc_f2_en, f2_flush_d, flush_*"],
      eqs: "Stall_ID = W8_IMM32 | LoadUse_Stall\nFlush_IF_ID = (F2_inv & ~IS_SWP) | CondJump | RET_in_pipe | WB.RET | RST",
      links: ["Controls IF/ID.EN, PC_F2.EN, F2_Flush, ID/EX1 & EX1/EX2 flushes"],
    },
    {
      id: "fwd_unit", x: 786, y: 472, w: 158, h: 92, label: "Forwarding Unit", sub: "EX1>EX2>WB · MOVS",
      stage: "EX1", layers: ["data"], color: "var(--c-data)", unit: "forwarding_unit",
      file: "src/forwarding_unit.vhd", ffs: "0 (comb)",
      summary: "Resolves RAW hazards from EX1/EX2, EX2/MEM, and MEM/WB back into EX1. Suppresses loads (~MemToReg) until WB and masks ONLY EX1/EX2 when ID/EX1.MOVS='1'.",
      ports: ["in: id_ex1_a/b/movs, ex1_ex2/ex2_mem/mem_wb D & RW & M2R", "out: fwd_a[1:0], fwd_b[1:0]"],
      eqs: "ex12_en = ex12.RW & ~ex12.M2R & ~id_ex1.MOVS\nex2m_en = ex2m.RW & ~ex2m.M2R · wb_en = wb.RW",
      links: ["Drives EX1 Forwarding MUXes A & B"],
    },
  ];

  // Clean orthogonal wires with explicit endpoints (for Archify-style hover/neighbor tracing)
  const ARCH_WIRES = [
    // Fetch F1 -> M10K -> F2 -> IF/ID
    { from: "pc_mux", to: "mem_m10k", d: "M 152 215 L 188 215", color: "var(--c-fetch)", layers: ["fetch"], label: "F1 Addr" },
    { from: "pc_mux", to: "pc_f2", d: "M 152 246 L 162 246 L 162 339 L 188 339", color: "var(--c-fetch)", layers: ["fetch"], dash: "3 3", label: "PC latch → PC_F2" },
    { from: "mem_m10k", to: "f2_mux", d: "M 324 215 L 358 215", color: "var(--c-fetch)", layers: ["fetch"], label: "F2 ReadData" },
    { from: "pc_f2", to: "if_id", d: "M 324 339 L 512 339", color: "var(--c-reg)", layers: ["fetch"], label: "PC_F2" },
    { from: "f2_mux", to: "if_id", d: "M 484 215 L 512 215", color: "var(--c-fetch)", layers: ["fetch"], label: "IF/ID Instr" },
    // INT UNIT & RST_FSM
    { from: "rst_fsm", to: "pc_mux", d: "M 92 116 L 92 155", color: "var(--c-int)", layers: ["int", "fetch"], label: "rst_eff" },
    { from: "int_unit", to: "f2_mux", d: "M 421 116 L 421 145", color: "var(--c-int)", layers: ["int", "fetch"], label: "inject_hwint" },
    { from: "int_unit", to: "pc_mux", d: "M 358 82 L 336 82 L 336 128 L 160 128 L 160 168 L 152 168", color: "var(--c-int)", layers: ["int", "fetch"], label: "ISINT / M[1..3] vec" },
    // Main upper pipeline flow
    { from: "if_id", to: "cu", d: "M 548 134 L 560 134 L 560 88 L 578 88", color: "var(--c-accent)", layers: ["fetch", "data"], label: "opcode / func" },
    { from: "if_id", to: "regfile", d: "M 548 215 L 578 215", color: "var(--c-data)", layers: ["data", "fetch"], label: "Rsrc1 / Rsrc2" },
    { from: "cu", to: "id_ex1", d: "M 706 86 L 728 86 L 728 148 L 736 148", color: "var(--c-accent)", layers: ["data", "mem", "branch"], label: "ctrl bundles" },
    { from: "cu", to: "hlt_fsm", d: "M 706 112 L 716 112 L 716 338 L 706 338", color: "var(--c-branch)", layers: ["int", "branch"], dash: "3 3", label: "is_hlt" },
    { from: "regfile", to: "id_ex1", d: "M 706 215 L 736 215", color: "var(--c-data)", layers: ["data"], label: "Data1 / Data2" },
    { from: "id_ex1", to: "alu", d: "M 772 205 L 802 205", color: "var(--c-data)", layers: ["data"], label: "operands" },
    { from: "io_ports", to: "alu", d: "M 865 116 L 865 145", color: "var(--c-data)", layers: ["data"], label: "IN / OUT" },
    { from: "alu", to: "ccr", d: "M 865 265 L 865 300", color: "var(--c-branch)", layers: ["data", "branch"], label: "Z / N / C" },
    { from: "alu", to: "ex1_ex2", d: "M 928 205 L 958 205", color: "var(--c-data)", layers: ["data"], label: "calc_value" },
    { from: "ex1_ex2", to: "ex2_stage", d: "M 994 220 L 1024 220", color: "var(--c-branch)", layers: ["branch", "mem"], label: "EX1/EX2" },
    { from: "ccr", to: "ex2_stage", d: "M 928 333 L 1088 333 L 1088 320", color: "var(--c-branch)", layers: ["branch", "int"], label: "CCR direct" },
    { from: "ex2_stage", to: "ex2_mem", d: "M 1152 220 L 1184 220", color: "var(--c-mem)", layers: ["mem"], label: "calc_addr / EA" },
    // Docs-aligned Von-Neumann MEM & WB Loop beneath M10K Mem
    { from: "ex2_mem", to: "mem_stage", d: "M 1202 375 L 1202 666 L 142 666 L 142 580", color: "var(--c-mem)", layers: ["mem"], label: "EX2/MEM → MEM (calc_addr, StoreData, CCR, m_code)" },
    { from: "mem_stage", to: "mem_m10k", d: "M 176 462 L 176 258 L 188 258", color: "var(--c-mem)", layers: ["mem", "fetch"], label: "MEM Addr / StoreData / MemoryOP (collides ONLY with F1)" },
    { from: "mem_stage", to: "mem_wb", d: "M 250 522 L 286 522", color: "var(--c-mem)", layers: ["mem", "data"], label: "MemOP / D / WB" },
    { from: "mem_m10k", to: "wb_stage", d: "M 308 285 L 308 298 L 342 298 L 342 428 L 414 428 L 414 462", color: "var(--c-mem)", layers: ["mem", "data"], label: "M10K ReadData (LDD/POP/RET)" },
    { from: "mem_wb", to: "wb_stage", d: "M 322 522 L 356 522", color: "var(--c-data)", layers: ["data", "mem"], label: "MEM/WB" },
    { from: "wb_stage", to: "regfile", d: "M 484 492 L 555 492 L 555 248 L 578 248", color: "var(--c-data)", layers: ["data"], label: "WB WriteData (falling_edge)" },
    { from: "wb_stage", to: "fwd_unit", d: "M 444 580 L 444 636 L 865 636 L 865 564", color: "var(--c-data)", layers: ["data"], label: "MEM/WB → EX1 Fwd" },
    { from: "wb_stage", to: "pc_mux", d: "M 392 580 L 392 648 L 10 648 L 10 218 L 32 218", color: "var(--c-branch)", layers: ["branch", "int"], dash: "6 3", label: "MEM/WB.RET / RTI" },
    // Forwarding arcs to Forwarding Unit & back to EX1
    { from: "ex1_ex2", to: "fwd_unit", d: "M 976 375 L 976 502 L 944 502", color: "var(--c-data)", layers: ["data"], label: "EX1/EX2 Fwd" },
    { from: "ex2_mem", to: "fwd_unit", d: "M 1192 375 L 1192 534 L 944 534", color: "var(--c-data)", layers: ["data"], label: "EX2/MEM Fwd" },
    { from: "fwd_unit", to: "alu", d: "M 865 472 L 865 416 L 784 416 L 784 242 L 802 242", color: "var(--c-data)", layers: ["data"], label: "FwdA / FwdB" },
    // Branch, Redirect & INT clear feedback
    { from: "ex2_stage", to: "pc_mux", d: "M 1088 145 L 1088 16 L 22 16 L 22 178 L 32 178", color: "var(--c-branch)", layers: ["branch"], label: "EX2 ConditionalJump (flush F2/ID/EX1/EX2)" },
    { from: "cu", to: "pc_mux", d: "M 642 50 L 642 28 L 28 28 L 28 192 L 32 192", color: "var(--c-branch)", layers: ["branch", "fetch"], dash: "5 3", label: "ID Early JMP / CALL / INT" },
    { from: "ex2_mem", to: "int_unit", d: "M 1202 120 L 1202 44 L 421 44 L 421 50", color: "var(--c-int)", layers: ["int"], dash: "4 3", label: "EX2/MEM.HWINT → REST Pending FF" },
    // HDU control lines to Front-end
    { from: "hdu", to: "f2_mux", d: "M 616 472 L 616 400 L 456 400 L 456 285", color: "var(--c-branch)", layers: ["fetch", "branch"], dash: "4 3", label: "Flush_IF_ID / Stall" },
    { from: "hdu", to: "pc_f2", d: "M 578 472 L 578 410 L 256 410 L 256 368", color: "var(--c-fetch)", layers: ["fetch"], dash: "4 3", label: "Refetch / PC_F2 EN" },
  ];

  // -------------------------------------------------------------------------
  // 1. INSTRUCTION-FLOW WALKTHROUGHS (ALL 9 GROUPS, 2-CYCLE F1+F2, MEM vs F1 ONLY!)
  // -------------------------------------------------------------------------
  const INST_GROUPS = [
    {
      id: "alu1",
      kicker: "GROUP A · 1-WORD",
      title: "1-Word Register ALU & CMP",
      sub: "ADD, SUB, AND, INC, NOT, MOV, CMP",
      desc: "Single-word instructions take 2 Fetch cycles (F1 drives Mem.Address, F2 captures Mem.ReadData into IF/ID), execute in EX1, and retire in WB. MemoryOP=0 so they NEVER collide with F1.",
      variants: ["ADD R3, R1, R2", "CMP R1, R2", "INC R5"],
      insts: [
        { name: "ADD R3, R1, R2", cells: ["F1", "F2", "ID", "EX1", "EX2", "MEM", "WB"] },
        { name: "I+1 (next)",     cells: ["",   "F1", "F2", "ID",  "EX1", "EX2", "MEM"] },
      ],
      cycles: [
        { label: "C1: F1", activeStage: "F1", callout: "<strong>F1 (Cycle 1 of Fetch):</strong> PC drives <code>Mem.Address = PC</code>. <code>PC_F2</code> latches PC for pairing next cycle, and PC increments to <code>PC+1</code>.", signals: [["Mem.Address", "PC", "info"], ["Mem.MemRead", "1", "hi"], ["PC_F2.EN", "1", "hi"], ["PC_next", "PC+1", "info"]] },
        { label: "C2: F2", activeStage: "F2", callout: "<strong>F2 (Cycle 2 of Fetch):</strong> Synchronous M10K outputs <code>ADD</code> on <code>Mem.ReadData</code>; passes cleanly through the F2 MUX chain into <code>IF/ID</code>.", signals: [["Mem.ReadData", "ADD R3,R1,R2", "info"], ["f2_invalid", "0", "hi"], ["IF/ID.EN", "1", "hi"]] },
        { label: "C3: ID", activeStage: "ID", callout: "<strong>Decode:</strong> <code>CU</code> decodes <code>opcode=00100, FUNC=000</code>. <code>RegFile</code> reads <code>R1, R2</code> combinationally; <code>D=R3</code> propagates with no RegDst MUX.", signals: [["ReadA / ReadB", "1 / 1", "hi"], ["FlagWrite/CarryW", "1 / 1", "hi"], ["RegWrite", "1 (CMP:0)", "hi"]] },
        { label: "C4: EX1", activeStage: "EX1", callout: "<strong>Execute-1:</strong> Shared 33-bit adder computes <code>R1 + R2</code> and updates <code>CCR {C,N,Z}</code>.", signals: [["ALU.func", "000 (ADD)", "hi"], ["CCR Update", "Z, N, C", "hi"], ["CalcValue", "R1 + R2", "info"]] },
        { label: "C5: EX2", activeStage: "EX2", callout: "<strong>Execute-2:</strong> <code>CalcValue</code> passes into <code>EX2/MEM</code>; forwards to EX1 with 0 stalls.", signals: [["CondJump", "0", ""], ["EX1/EX2→EX1 Fwd", "Active!", "hi"]] },
        { label: "C6: MEM", activeStage: "MEM", callout: "<strong>Memory:</strong> <code>MemoryOP = 0</code> — M10K remains 100% free for Fetch (F1)!", signals: [["MemoryOP", "0", "hi"], ["Mem.Owner", "Fetch (F1)", "info"]] },
        { label: "C7: WB", activeStage: "WB", callout: "<strong>Write-Back:</strong> <code>RegFile</code> writes <code>R3</code> on <code>falling_edge(clk)</code> so an instruction in ID reads the new value before the next rising edge.", signals: [["WB.MemToReg", "0", ""], ["WB.RegWrite", "1 (CMP:0)", "hi"], ["RegFile clk", "falling_edge", "hi"]] },
      ],
    },
    {
      id: "imm2",
      kicker: "GROUP B · 2-WORD",
      title: "2-Word Immediate ALU",
      sub: "IADD, SHL, SHR, LDM",
      desc: "Uses opcode[4]=1 (ALUI=10100). Word 1 enters IF/ID after F1+F2; Word 2 (immediate) is peeled off in F2 by the Immediate DEMUX, which stuffs NOP (0) into IF/ID. MemoryOP=0 (no MEM vs F1 collision).",
      variants: ["IADD R3, R1, Imm", "SHL R2, 5", "LDM R1, 0x1234"],
      insts: [
        { name: "Word 1: IADD",  cells: ["F1", "F2", "ID", "EX1", "EX2", "MEM", "WB"] },
        { name: "Word 2: Imm32", cells: ["",   "F1", "F2", "",    "",    "",    ""] },
        { name: "Next Instr",    cells: ["",   "",   "F1", "F2",  "ID",  "EX1", "EX2"] },
      ],
      cycles: [
        { label: "C1: F1 (W1)", activeStage: "F1", callout: "<strong>F1 (Word 1):</strong> PC drives <code>Mem.Address = PC</code> for opcode word; increments to <code>PC+1</code>.", signals: [["Mem.Address", "PC", "info"], ["PC_next", "PC+1 (W2)", "info"]] },
        { label: "C2: F2 (W1) / F1 (W2)", activeStage: "F2", callout: "<strong>F2 (W1) + F1 (W2):</strong> Word 1 enters <code>IF/ID</code> while F1 requests Word 2 at <code>PC+1</code>.", signals: [["F2 ReadData", "Word 1 (op4=1)", "info"], ["F1 Mem.Addr", "PC+1 (Imm)", "info"]] },
        { label: "C3: ID (W1) / F2 (W2)", activeStage: "ID", callout: "<strong>Word 2 Arrives in F2:</strong> <code>imm32_valid=1</code> routes Word 2 onto <code>f2_imm32</code> and forces <strong>NOP</strong> into <code>IF/ID</code>.", signals: [["imm32_valid", "1", "hi"], ["DEMUX→IF/ID", "0x00000000 (NOP)", "warn"], ["INJECT HWINT", "BLOCKED", "warn"]] },
        { label: "C4: EX1", activeStage: "EX1", callout: "<strong>Execute-1:</strong> <code>alu_src=1</code> suppresses Port B forwarding so ALU uses the immediate directly.", signals: [["ALUSrc", "1", "hi"], ["fwd_b_eff", "00 (suppressed)", "warn"]] },
        { label: "C5: EX2", activeStage: "EX2", callout: "<strong>Execute-2:</strong> Immediate ALU result passes through <code>EX2</code>.", signals: [["m_code", "000 (NONE)", ""]] },
        { label: "C6: MEM", activeStage: "MEM", callout: "<strong>Memory:</strong> <code>MemoryOP = 0</code>; M10K stays free for F1.", signals: [["MemoryOP", "0", "hi"]] },
        { label: "C7: WB", activeStage: "WB", callout: "<strong>Write-Back:</strong> <code>RegFile</code> writes <code>Rdst</code> on <code>falling_edge(clk)</code>.", signals: [["WB.RegWrite", "1", "hi"]] },
      ],
    },
    {
      id: "swap",
      kicker: "GROUP C · MICRO-OP SPLIT",
      title: "SWAP → MOV + MOVS",
      sub: "Single-write-port 2-reg swap",
      desc: "SWAP Rsrc, Rdst (00110) splits into MOV Rdst, Rsrc (cycle 1) plus internal MOVS Rsrc, Rdst (00111, cycle 2) injected into IF/ID while PC_F2 re-fetches PC+1.",
      variants: ["SWAP Rsrc, Rdst"],
      insts: [
        { name: "SWAP (1: MOV)",  cells: ["F1", "F2", "ID", "EX1", "EX2", "MEM", "WB", ""] },
        { name: "MOVS (2: inj)",  cells: ["",   "",   "INJ","ID",  "EX1", "EX2", "MEM", "WB"] },
        { name: "I+1 (re-fetch)", cells: ["",   "F1", "F2→X","F1", "F2",  "ID",  "EX1", "EX2"] },
      ],
      cycles: [
        { label: "C1: F1", activeStage: "F1", callout: "<strong>F1 (SWAP):</strong> Fetches <code>SWAP</code> from <code>PC</code>; increments to <code>PC+1</code>.", signals: [["Mem.Address", "PC", "info"], ["PC_F2", "PC", "info"]] },
        { label: "C2: F2", activeStage: "F2", callout: "<strong>F2 (SWAP):</strong> <code>SWAP</code> enters <code>IF/ID</code> while F1 begins fetching <code>I+1</code>.", signals: [["F2 ReadData", "SWAP (00110)", "info"], ["F1 Mem.Addr", "PC+1 (I+1)", "info"]] },
        { label: "C3: ID (MOV) + MOVS", activeStage: "ID", callout: "<strong>Split!</strong> Half 1 issues as <code>MOV</code>. <code>CU.is_swp=1</code> injects <code>MOVS</code> into <code>IF/ID</code>, discards <code>I+1</code> in F2, and re-fetches <code>PC_F2</code>.", signals: [["CU.is_swp", "1", "warn"], ["IF/ID.EN", "1 (accept MOVS)", "hi"], ["refetch", "1 (~f2_inv)", "warn"]] },
        { label: "C4: EX1 (MOV) / ID (MOVS)", activeStage: "EX1", callout: "<strong>MOVS Issued:</strong> Half 1 executes in EX1 while <code>MOVS</code> decodes with <code>MOVS=1</code>.", signals: [["EX1: MOV", "Rdst ← Rsrc", "hi"], ["F1 Re-fetch", "PC+1 (I+1)", "info"]] },
        { label: "C5: EX1 (MOVS)", activeStage: "EX1", callout: "<strong>Selective Mask!</strong> <code>ID/EX1.MOVS=1</code> disables <strong>EX1/EX2 forwarding only</strong> while keeping <code>EX2/MEM</code> &amp; <code>MEM/WB</code> forwarding enabled.", signals: [["ID/EX1.MOVS", "1", "warn"], ["EX1/EX2 Fwd", "MASKED", "err"], ["EX2/MEM &amp; WB", "ENABLED", "hi"]] },
        { label: "C6: EX2/MEM", activeStage: "MEM", callout: "<strong>Drain:</strong> Both micro-ops have <code>MemoryOP=0</code>.", signals: [["MemoryOP", "0", "hi"]] },
        { label: "C7: WB (Rdst)", activeStage: "WB", callout: "<strong>WB Half 1:</strong> <code>Rdst</code> receives old <code>Rsrc</code>.", signals: [["WB Write", "Rdst ← old Rsrc", "hi"]] },
        { label: "C8: WB (Rsrc)", activeStage: "WB", callout: "<strong>WB Half 2:</strong> <code>Rsrc</code> receives old <code>Rdst</code>.", signals: [["WB Write", "Rsrc ← old Rdst", "hi"]] },
      ],
    },
    {
      id: "memd",
      kicker: "GROUP D · 2-WORD MEM",
      title: "Memory Access (LDD / STD)",
      sub: "MEM collides ONLY with I+4 in F1!",
      desc: "Two-word instructions (MEMD=11000). Offset arrives in F2; EX2 computes EA = Base + Offset. In C6 (MEM), ex2_mem_memory_op=1 steals M10K ONLY from the instruction attempting F1 in C6 (I+4). I+1 (EX1), I+2 (ID), and I+3 (F2) are ALL completely unaffected!",
      variants: ["LDD Rdst, off(Rsrc)", "STD Rsrc1, off(Rsrc2)"],
      insts: [
        { name: "W1: LDD/STD",   cells: ["F1", "F2", "ID", "EX1", "EX2", "MEM!", "WB", ""] },
        { name: "W2: Offset",    cells: ["",   "F1", "F2", "",    "",    "",     "",   ""] },
        { name: "I+1 (clean)",   cells: ["",   "",   "F1", "F2",  "ID",  "EX1",  "EX2","MEM"] },
        { name: "I+2 (clean)",   cells: ["",   "",   "",   "F1",  "F2",  "ID",   "EX1","EX2"] },
        { name: "I+3 (clean!)",  cells: ["",   "",   "",   "",    "F1",  "F2",   "ID", "EX1"] },
        { name: "I+4 (F1 hit!)", cells: ["",   "",   "",   "",    "",    "F1→X", "F1", "F2"] },
      ],
      cycles: [
        { label: "C1: F1 (W1)", activeStage: "F1", callout: "<strong>F1 (W1):</strong> Fetches <code>LDD/STD</code> opcode word from <code>PC</code>.", signals: [["Mem.Address", "PC", "info"], ["PC_next", "PC+1 (Offset)", "info"]] },
        { label: "C2: F2 (W1) / F1 (W2)", activeStage: "F2", callout: "<strong>F2 (W1) + F1 (W2):</strong> Opcode enters <code>IF/ID</code> while F1 requests Offset at <code>PC+1</code>.", signals: [["F2 ReadData", "LDD/STD (op4=1)", "info"], ["F1 Mem.Addr", "PC+1", "info"]] },
        { label: "C3: ID (W1) / F2 (W2)", activeStage: "ID", callout: "<strong>Offset Demuxed:</strong> <code>imm32_valid=1</code> sends Offset to <code>id_imm12</code> (and NOP into <code>IF/ID</code>). <code>STD</code> sets EX1 func=<code>111</code> (PASS B).", signals: [["imm32_valid", "1", "hi"], ["m_code", "001 LDD / 010 STD", "info"]] },
        { label: "C4: EX1", activeStage: "EX1", callout: "<strong>EX1:</strong> Forwards Base (Port A) and Store Data (Port B for STD). <code>I+1</code> is in F2 cleanly.", signals: [["fwd_a_addr", "Base[11:0]", "info"], ["MemoryOP", "0 (not MEM yet!)", "hi"]] },
        { label: "C5: EX2", activeStage: "EX2", callout: "<strong>EX2:</strong> Computes <code>EA = Base + Offset</code>. <code>I+3</code> completes <code>F1</code> cleanly right now!", signals: [["EX2 calc_addr", "Base + Offset", "warn"], ["I+3 in F1", "CLEAN (no collision)", "hi"]] },
        { label: "C6: MEM vs I+4 F1!", activeStage: "MEM", callout: "<strong>ONLY Collision Cycle (MEM vs F1):</strong> <code>LDD/STD</code> grabs M10K (<code>ex2_mem_memory_op=1</code>). <strong>I+1 (EX1), I+2 (ID), and I+3 (F2) are ALL unaffected!</strong> Only <strong>I+4</strong> attempting <strong>F1</strong> in C6 is paused (<code>pc_en=0</code>).", signals: [["MemoryOP", "1 (MEM owns RAM)", "err"], ["I+1 / I+2 / I+3", "EX1 / ID / F2 CLEAN", "hi"], ["I+4 (F1)", "PAUSED (pc_en=0)", "err"]] },
        { label: "C7: WB / I+4 F1 Retry", activeStage: "WB", callout: "<strong>WB &amp; Retry:</strong> <code>LDD</code> reads M10K data into <code>RegFile</code> via MemToReg MUX. <code>I+4</code> retries <strong>F1</strong> cleanly! <code>f2_invalid=1</code> only squashes the empty F2 slot left by C6's blocked F1.", signals: [["f2_invalid", "1 (empty F2 slot)", "warn"], ["I+4 (F1)", "RETRY CLEAN", "hi"], ["WB.MemToReg", "LDD:1 / STD:0", "hi"]] },
        { label: "C8: I+4 F2", activeStage: "F2", callout: "<strong>Normal Again:</strong> <code>I+4</code> emerges cleanly in F2 (<code>f2_invalid=0</code>).", signals: [["f2_invalid", "0", "hi"], ["I+4", "in F2", "hi"]] },
      ],
    },
    {
      id: "stack",
      kicker: "GROUP E · STACK",
      title: "Stack Operations (PUSH / POP)",
      sub: "SP Unit · MEM collides ONLY with I+4 F1",
      desc: "1-word instructions (STACK=01000). PUSH is post-decrement (M[SP], SP←SP-1). POP is pre-increment (M[SP+1], SP←SP+1). In C6 (MEM), MemoryOP=1 collides ONLY with I+4 attempting F1 — I+1..I+3 finish normally.",
      variants: ["PUSH Rsrc", "POP Rdst"],
      insts: [
        { name: "PUSH / POP",    cells: ["F1", "F2", "ID", "EX1", "EX2", "MEM!", "WB", ""] },
        { name: "I+3 (clean!)",  cells: ["",   "",   "",   "",    "F1",  "F2",   "ID", "EX1"] },
        { name: "I+4 (F1 hit!)", cells: ["",   "",   "",   "",    "",    "F1→X", "F1", "F2"] },
      ],
      cycles: [
        { label: "C1: F1", activeStage: "F1", callout: "<strong>F1:</strong> Fetches <code>PUSH</code> / <code>POP</code> from <code>PC</code>.", signals: [["Mem.Address", "PC", "info"]] },
        { label: "C2: F2", activeStage: "F2", callout: "<strong>F2:</strong> Instruction enters <code>IF/ID</code>.", signals: [["F2 ReadData", "PUSH / POP", "info"]] },
        { label: "C3: ID", activeStage: "ID", callout: "<strong>Decode:</strong> <code>PUSH</code>: <code>m_code=100, func=001</code>. <code>POP</code>: <code>m_code=011, func=000, MemToReg=1</code>.", signals: [["StackOp", "1", "hi"], ["FUNC[0]", "PUSH:1 / POP:0", "info"]] },
        { label: "C4: EX1", activeStage: "EX1", callout: "<strong>EX1:</strong> <code>PUSH</code> forwards <code>Rsrc</code> through Port B into <code>calc_value</code>.", signals: [["calc_value (PUSH)", "FwdB (Rsrc)", "hi"]] },
        { label: "C5: EX2", activeStage: "EX2", callout: "<strong>EX2:</strong> Passes <code>calc_value</code>, <code>m_code</code>, and <code>func0</code>. <code>I+3</code> completes F1 cleanly.", signals: [["I+3 in F1", "CLEAN", "hi"]] },
        { label: "C6: MEM vs I+4 F1!", activeStage: "MEM", callout: "<strong>MEM vs F1 Collision:</strong> <code>PUSH</code> writes <code>M[SP]</code> (<code>SP-1</code>); <code>POP</code> reads <code>M[SP+1]</code> (<code>SP+1</code>). <strong>I+3 (F2) is unaffected!</strong> Only <strong>I+4 (F1)</strong> pauses.", signals: [["MemoryOP", "1", "err"], ["I+3 (F2)", "CLEAN", "hi"], ["I+4 (F1)", "PAUSED (pc_en=0)", "err"]] },
        { label: "C7: WB / I+4 Retry", activeStage: "WB", callout: "<strong>WB:</strong> <code>POP</code> writes <code>Mem.ReadData</code> to <code>Rdst</code>; <code>I+4</code> retries F1 cleanly.", signals: [["WB.MemToReg", "POP:1 / PUSH:0", "hi"], ["I+4 (F1)", "RETRY CLEAN", "hi"]] },
        { label: "C8: I+4 F2", activeStage: "F2", callout: "<strong>Resumed:</strong> <code>I+4</code> completes F2 cleanly.", signals: [["f2_invalid", "0", "hi"]] },
      ],
    },
    {
      id: "uncond",
      kicker: "GROUP F1 · EARLY ID REDIRECT",
      title: "JMP, CALL, INT 0/1 & HWINT",
      sub: "JMP has MemoryOP=0 · CALL/INT push in MEM",
      desc: "All unconditional redirects resolve early in Decode! JMP sets MemoryOP=0 (zero MEM collision). CALL/INT/HWINT push in C6:MEM, colliding ONLY with the target-stream instruction attempting F1 in C6.",
      variants: ["JMP (no MEM hit)", "CALL Target", "INT 0/1", "HWINT"],
      insts: [
        { name: "W1 / INT / HWINT",  cells: ["F1", "F2", "ID", "EX1", "EX2", "MEM*", "WB"] },
        { name: "Target / M[vec]",   cells: ["",   "F1", "F2", "",    "",    "",     ""] },
        { name: "Wrong-path word",   cells: ["",   "",   "F1", "X",   "",    "",     ""] },
        { name: "Target+0 (clean)",  cells: ["",   "",   "",   "F1",  "F2",  "ID",   "EX1"] },
        { name: "Target+1 (clean)",  cells: ["",   "",   "",   "",    "F1",  "F2",   "ID"] },
        { name: "Target+2 (F1 hit)", cells: ["",   "",   "",   "",    "",    "F1→X", "F1"] },
      ],
      cycles: [
        { label: "C1: F1 (W1)", activeStage: "F1", callout: "<strong>F1:</strong> Fetches <code>JMP/CALL/INT</code>.", signals: [["Mem.Address", "PC", "info"]] },
        { label: "C2: F2 (W1) / F1 (vec)", activeStage: "F2", callout: "<strong>F2 + F1 (Target/Vec):</strong> For <code>INT 0/1</code> or injected <code>HWINT</code>, <code>INT UNIT</code> drives <code>M[1/2/3]</code> in F1. For <code>JMP/CALL</code>, F1 fetches Word 2.", signals: [["is_int (INT/HW)", "1", "warn"], ["int_index", "01 HW / 10 INT0 / 11 INT1", "info"]] },
        { label: "C3: ID Redirect!", activeStage: "ID", callout: "<strong>Early Decode Redirect!</strong> <code>PC ← Mem.ReadData[11:0]</code> and <code>f2_flush_d=1</code> squashes the single wrong-path word.", signals: [["uncond_jump_call", "1", "hi"], ["PC_next", "Target / M[vec]", "hi"], ["f2_flush_d", "1", "err"]] },
        { label: "C4: EX1 / Tgt+0 F1", activeStage: "EX1", callout: "<strong>Fetch Target:</strong> <code>Target+0</code> enters F1 cleanly while the wrong-path F2 word is flushed to NOP.", signals: [["Target+0", "F1", "hi"], ["f2_flush", "1 (squash)", "err"]] },
        { label: "C5: EX2 (Saved PC)", activeStage: "EX2", callout: "<strong>EX2 Adder:</strong> Saves <code>CALL→PC+2</code>, <code>SWINT→PC+1</code>, <code>HWINT→PC</code>. <code>JMP</code> is already finished.", signals: [["EX2 calc_addr", "PC+{2|1|0}", "warn"], ["Target+1", "F1 CLEAN", "hi"]] },
        { label: "C6: MEM (CALL/INT only)", activeStage: "MEM", callout: "<strong>Stack Push (CALL/INT/HWINT only):</strong> <code>JMP</code> has <code>MemoryOP=0</code> (zero collision). For <code>CALL/INT/HWINT</code>, the push collides <strong>ONLY with Target+2 in F1</strong> — Target+0 (ID) and Target+1 (F2) are unaffected!", signals: [["MemoryOP", "JMP:0 / CALL,INT:1", "warn"], ["Target+0 / +1", "ID / F2 CLEAN", "hi"], ["Target+2 (F1)", "PAUSED if push", "err"]] },
        { label: "C7: WB / Retry", activeStage: "WB", callout: "<strong>WB:</strong> <code>RegWrite=0</code>. <code>Target+2</code> retries F1 cleanly.", signals: [["Target+2 (F1)", "RETRY CLEAN", "hi"]] },
      ],
    },
    {
      id: "branch",
      kicker: "GROUP F2 · EX2 RESOLVE",
      title: "Conditional Branch (JZ / JN / JC)",
      sub: "Predict Not-Taken · 3-cycle flush if taken",
      desc: "Predicted NOT taken in F1/ID. Resolved in EX2 using direct CCR REG & FUNC[2:1]. MemoryOP=0 (never collides with F1). If taken, flushes F2/IF_ID/ID_EX1/EX1_EX2 and clears the tested flag.",
      variants: ["Taken (3-cycle flush)", "Not Taken (0 penalty)"],
      insts: [
        { name: "W1: JZ/JN/JC",  cells: ["F1", "F2", "ID", "EX1", "EX2", "MEM", "WB"] },
        { name: "W2: Target",    cells: ["",   "F1", "F2", "",    "",    "",    ""] },
        { name: "Spec I+1",      cells: ["",   "",   "F1", "F2",  "ID→X","",    ""] },
        { name: "Spec I+2",      cells: ["",   "",   "",   "F1",  "F2→X","",    ""] },
        { name: "Target (if T)", cells: ["",   "",   "",   "",    "F1",  "F2",  "ID"] },
      ],
      cycles: [
        { label: "C1: F1 (W1)", activeStage: "F1", callout: "<strong>F1:</strong> Fetches <code>JZ/JN/JC</code>.", signals: [["Mem.Address", "PC", "info"]] },
        { label: "C2: F2 (W1) / F1 (W2)", activeStage: "F2", callout: "<strong>F2 + F1 (W2):</strong> Opcode enters <code>IF/ID</code>; target fetched at <code>PC+1</code>.", signals: [["Predict", "NOT TAKEN", "info"]] },
        { label: "C3: ID (W1) / F2 (W2)", activeStage: "ID", callout: "<strong>Decode:</strong> Target latches into <code>id_imm12</code>. F1 speculatively fetches <code>I+1</code>.", signals: [["CondJump (ID)", "1", "info"]] },
        { label: "C4: EX1", activeStage: "EX1", callout: "<strong>EX1:</strong> Speculative <code>I+1</code> in F2, <code>I+2</code> in F1.", signals: [["MemoryOP", "0", "hi"]] },
        { label: "C5: EX2 Resolve!", activeStage: "EX2", callout: "<strong>EX2 Decision:</strong> Direct <code>CCR REG</code> read. Taken: loads <code>PC ← cond_target</code>, flushes <code>F2/ID/EX1/EX2</code>, blocks wrong-path <code>HLT</code>, clears tested flag.", signals: [["cond_jump_taken", "1 (if flag=1)", "err"], ["CCR Clear", "Z/N/C ← 0", "warn"]] },
        { label: "C6: MEM / F2 (Tgt)", activeStage: "MEM", callout: "<strong>Refill:</strong> Target emerges in F2; <code>MemoryOP=0</code>.", signals: [["F2", "Target!", "hi"]] },
        { label: "C7: WB", activeStage: "WB", callout: "<strong>Complete:</strong> Target enters Decode cleanly.", signals: [["ID Stage", "Target Instr", "hi"]] },
      ],
    },
    {
      id: "ret",
      kicker: "GROUP F3 · STACK RETURN",
      title: "Stack Returns (RET / RTI)",
      sub: "RET/RTI_in_pipe drain + WB PC load",
      desc: "While RET/RTI travels ID→EX1→EX2→MEM, RET/RTI_in_pipe flushes IF/ID every cycle. In C6:MEM, the pop of M[SP+1] collides only with the dummy post-RET F1 fetch (already being squashed!).",
      variants: ["RET", "RTI (restores CCR)"],
      insts: [
        { name: "RET / RTI",      cells: ["F1", "F2", "ID", "EX1", "EX2", "MEM!", "WB", ""] },
        { name: "Post-RET dummy", cells: ["",   "F1", "X",  "X",   "X",   "F1→X", "X",  ""] },
        { name: "Return Target",  cells: ["",   "",   "",   "",    "",    "",     "F1", "F2"] },
      ],
      cycles: [
        { label: "C1: F1", activeStage: "F1", callout: "<strong>F1:</strong> Fetches <code>RET</code> or <code>RTI</code>.", signals: [["Mem.Address", "PC", "info"]] },
        { label: "C2: F2", activeStage: "F2", callout: "<strong>F2:</strong> <code>RET/RTI</code> enters <code>IF/ID</code>.", signals: [["F2 ReadData", "01100", "info"]] },
        { label: "C3: ID (Squash On)", activeStage: "ID", callout: "<strong>Squash On:</strong> <code>RET/RTI_in_pipe=1</code> flushes IF/ID to NOP every cycle (protecting any pending HWINT).", signals: [["RET/RTI_in_pipe", "1", "warn"], ["flush_if_id", "1", "err"]] },
        { label: "C4: EX1", activeStage: "EX1", callout: "<strong>EX1:</strong> Continues squashing IF/ID.", signals: [["RET/RTI_in_pipe", "1 (ID/EX1)", "warn"]] },
        { label: "C5: EX2", activeStage: "EX2", callout: "<strong>EX2:</strong> Derives <code>RTI = ret_rti &amp; func[1]</code>.", signals: [["RTI Flag", "func[1]", "info"]] },
        { label: "C6: MEM (Pop PC)", activeStage: "MEM", callout: "<strong>Pop M[SP+1]:</strong> <code>MemoryOP=1</code> collides only with the dummy post-RET <code>F1</code> fetch (which would be squashed anyway!).", signals: [["MemoryOP", "1 (MemRead)", "err"], ["sp_addr", "SP + 1", "hi"]] },
        { label: "C7: WB (Load PC)", activeStage: "WB", callout: "<strong>Return Redirect!</strong> <code>PC ← ReadData[11:0]</code>; <code>RTI</code> restores <code>CCR ← ReadData[31:29]</code>. Return target starts <code>F1</code> cleanly!", signals: [["mem_wb_ret", "1", "hi"], ["PC_next", "ReadData[11:0]", "hi"], ["CCR (if RTI)", "ReadData[31:29]", "hi"]] },
        { label: "C8: Target F2", activeStage: "F2", callout: "<strong>Resumed:</strong> Return target arrives in F2.", signals: [["F2", "Return Target", "hi"]] },
      ],
    },
    {
      id: "hlt",
      kicker: "GROUP D · SYSTEM",
      title: "Halt & Drain (HLT)",
      sub: "Mealy freeze · Older drain · RST-only exit",
      desc: "Freezes PC and IF/ID immediately on a non-speculative HLT while older EX1/EX2/MEM instructions drain to WB. Hardware interrupts are blocked until rst_eff.",
      variants: ["Valid HLT", "Speculative HLT (blocked)"],
      insts: [
        { name: "Older I-1",  cells: ["F1", "F2", "ID", "EX1", "EX2", "MEM", "WB"] },
        { name: "HLT",        cells: ["",   "F1", "F2", "ID*", "FRZ", "FRZ", "FRZ"] },
        { name: "Bubbles→WB", cells: ["",   "",   "",   "",    "NOP", "NOP", "NOP"] },
      ],
      cycles: [
        { label: "C1: F1 (I-1)", activeStage: "F1", callout: "<strong>F1 (I-1):</strong> Older instruction fetched.", signals: [["Mem.Address", "PC-1", "info"]] },
        { label: "C2: F2 (I-1) / F1 (HLT)", activeStage: "F2", callout: "<strong>F1 (HLT):</strong> Older <code>I-1</code> in F2 while F1 fetches <code>HLT</code>.", signals: [["F1 Mem.Addr", "PC (HLT)", "info"]] },
        { label: "C3: F2 (HLT)", activeStage: "F2", callout: "<strong>F2 (HLT):</strong> <code>I-1</code> decodes; <code>HLT</code> enters <code>IF/ID</code>.", signals: [["F2 ReadData", "HLT", "info"]] },
        { label: "C4: ID (FREEZE!)", activeStage: "ID", callout: "<strong>Mealy Freeze:</strong> If <code>~cond_jump &amp; ~mem_wb_ret</code>, drops <code>hlt_en=0, hlt_pc_en=0</code>, asserts <code>halted=1</code>, bubbles <code>ID/EX1</code>.", signals: [["halt_trigger", "1", "err"], ["halted", "1 (blocks HWINT)", "warn"]] },
        { label: "C5: Drain (EX2)", activeStage: "EX2", callout: "<strong>Drain:</strong> <code>I-1</code> finishes EX2 while PC &amp; IF/ID stay frozen.", signals: [["PC / IF/ID", "FROZEN", "err"]] },
        { label: "C6: Drain (MEM)", activeStage: "MEM", callout: "<strong>Drain:</strong> <code>I-1</code> completes MEM cleanly.", signals: [["Inject HWINT", "BLOCKED", "warn"]] },
        { label: "C7: Retired", activeStage: "WB", callout: "<strong>Halted:</strong> <code>I-1</code> retires in WB; waits for <code>rst_eff=1</code>.", signals: [["Exit condition", "rst_eff = 1 only", "err"]] },
      ],
    },
  ];

  // -------------------------------------------------------------------------
  // 2. HAZARD-HANDLING WALKTHROUGHS (ARCHIFY EMBEDS + CORRECTED STEPPERS)
  // -------------------------------------------------------------------------
  const HAZARD_SCENARIOS = [
    {
      id: "s1_memop",
      kicker: "STRUCTURAL S1 · CONTROL C1",
      title: "Von-Neumann Collision (MEM vs F1 Only)",
      penalty: "1 cycle (0 if masked)",
      archifySrc: "archify/hazard-von-neumann.html",
      desc: "M10K Mem collision happens ONLY between an active MEM operation (ex2_mem_memory_op=1) and an F1 fetch in the EXACT same clock cycle! Any instruction already in F2, ID, EX1, or EX2 is completely unaffected.",
      insts: [
        { name: "STD (in MEM)",  cells: ["EX2", "MEM!",   "WB",      "",          ""] },
        { name: "IADD (W1)",     cells: ["F1",  "F2(OK)", "ID(W8!)", "ID(held)",  "EX1"] },
        { name: "IADD (W2 Imm)", cells: ["",    "F1→HIT", "F1(rty)", "F2(DEMUX)", ""] },
      ],
      cycles: [
        { label: "C1: Clean F1", activeStage: "F1", callout: "<strong>C1 (No Collision):</strong> <code>STD</code> is in EX2 (NOT MEM yet). <code>IADD (W1)</code> runs <strong>F1</strong> cleanly!", signals: [["STD Stage", "EX2 (MemOP=0)", "hi"], ["IADD W1", "F1 CLEAN", "hi"]] },
        { label: "C2: MEM vs F1!", activeStage: "MEM", callout: "<strong>C2 (ONLY Collision Cycle!):</strong> <code>STD</code> is in <strong>MEM</strong> (<code>ex2_mem_memory_op=1</code>). <strong><code>IADD (W1)</code> in F2 is 100% CLEAN</strong> (reads word latched in C1!). ONLY <strong><code>IADD (W2)</code> trying F1</strong> collides with <code>STD</code> and pauses (<code>pc_en=0</code>).", signals: [["ex2_mem_memory_op", "1 (STD)", "err"], ["IADD W1 (F2)", "CLEAN!", "hi"], ["IADD W2 (F1)", "COLLISION (pc_en=0)", "err"]] },
        { label: "C3: W8_IMM32 + Retry", activeStage: "ID", callout: "<strong>C3 (Recovery):</strong> <code>STD</code> moves to WB → <code>f2_invalid=1</code>. Because <code>IADD (W1)</code> has <code>op4=1</code>, CU asserts <code>w8_imm32=1</code> holding <code>IF/ID</code> while <strong><code>IADD (W2)</code> retries F1</strong> cleanly!", signals: [["f2_invalid", "1 (STD data)", "warn"], ["CU.w8_imm32", "1", "warn"], ["IADD W2 (F1)", "RETRY CLEAN", "hi"]] },
        { label: "C4: W2 Arrives in F2", activeStage: "F2", callout: "<strong>C4 (Resolved):</strong> <code>IADD (W2)</code> arrives in F2 with <code>f2_invalid=0</code>. <code>imm32_valid=1</code> peels Imm32 to <code>IADD</code> and stuffs NOP into IF/ID.", signals: [["f2_invalid", "0", "hi"], ["imm32_valid", "1", "hi"], ["stall_id", "0", "hi"]] },
        { label: "C5: EX1 Proceeds", activeStage: "EX1", callout: "<strong>C5:</strong> <code>IADD</code> executes in EX1 with its exact Word 2 immediate.", signals: [["EX1", "IADD executes!", "hi"]] },
      ],
    },
    {
      id: "s2_regfile",
      kicker: "STRUCTURAL S2",
      title: "Half-Cycle RegFile Write / Read",
      penalty: "0 stall cycles",
      archifySrc: "archify/hazard-regfile-movs.html",
      desc: "Producer I0 in WB writes on falling_edge(clk) (1st half) while consumer I4 (4 slots later) in ID reads combinationally (2nd half) before rising_edge latches ID/EX1.",
      insts: [
        { name: "I0: ADD R1, R2, R3", cells: ["F1", "F2", "ID", "EX1", "EX2", "MEM", "WB↓", ""] },
        { name: "I1 (gap 1)",         cells: ["",   "F1", "F2", "ID",  "EX1", "EX2", "MEM", "WB"] },
        { name: "I2 (gap 2)",         cells: ["",   "",   "F1", "F2",  "ID",  "EX1", "EX2", "MEM"] },
        { name: "I3 (gap 3)",         cells: ["",   "",   "",   "F1",  "F2",  "ID",  "EX1", "EX2"] },
        { name: "I4: SUB R5, R1, R6", cells: ["",   "",   "",   "",    "F1",  "F2",  "ID↑", "EX1"] },
      ],
      extraHtml: `
        <div class="card-title">Intra-Cycle Timing Diagram (Cycle C7 — Same Clock Period)</div>
        <svg viewBox="0 0 760 110" style="width:100%;height:auto;" xmlns="http://www.w3.org/2000/svg">
          <rect x="0" y="0" width="760" height="110" rx="8" fill="var(--bg)" stroke="var(--border)"/>
          <line x1="60" y1="55" x2="720" y2="55" stroke="var(--border-strong)" stroke-dasharray="4 4"/>
          <path d="M 80 42 L 150 42 L 150 22 L 390 22 L 390 42 L 660 42 L 660 22 L 710 22" fill="none" stroke="var(--c-fetch)" stroke-width="2.5"/>
          <text x="16" y="36" fill="var(--text-muted)" font-family="JetBrains Mono" font-size="11">CLK</text>
          <rect x="390" y="64" width="135" height="30" rx="5" fill="rgba(52,211,153,0.18)" stroke="var(--c-data)"/>
          <text x="457" y="83" text-anchor="middle" fill="var(--c-data)" font-family="JetBrains Mono" font-size="10.5">1st Half: WB Write</text>
          <rect x="530" y="64" width="128" height="30" rx="5" fill="rgba(56,189,248,0.18)" stroke="var(--c-fetch)"/>
          <text x="594" y="83" text-anchor="middle" fill="var(--c-fetch)" font-family="JetBrains Mono" font-size="10.5">2nd Half: ID Read</text>
          <text x="390" y="16" text-anchor="middle" fill="var(--c-data)" font-family="JetBrains Mono" font-size="10">falling_edge (I0 writes R1)</text>
          <text x="660" y="16" text-anchor="middle" fill="var(--c-branch)" font-family="JetBrains Mono" font-size="10">rising_edge (ID/EX1 latches R1)</text>
        </svg>`,
      cycles: [
        { label: "C1: I0 F1", activeStage: "F1", callout: "<strong>C1:</strong> <code>I0: ADD R1, R2, R3</code> drives <code>Mem.Address = PC</code> in <strong>F1</strong>.", signals: [["I0 Stage", "F1", "info"], ["Mem.Owner", "Fetch (F1)", "hi"]] },
        { label: "C2: I0 F2 / I1 F1", activeStage: "F2", callout: "<strong>C2:</strong> <code>I0</code> captures opcode in <strong>F2</strong> while <code>I1</code> enters <strong>F1</strong>.", signals: [["I0 Stage", "F2 → IF/ID", "info"], ["I1 Stage", "F1", "info"]] },
        { label: "C3: I0 ID", activeStage: "ID", callout: "<strong>C3:</strong> <code>I0</code> decodes <code>R2, R3</code> with destination <code>D = R1</code>. <code>I1</code> in F2, <code>I2</code> in F1.", signals: [["I0.D", "R1 (RegWrite=1)", "hi"], ["Gap Filled", "I1, I2", "info"]] },
        { label: "C4: I0 EX1 (New R1)", activeStage: "EX1", callout: "<strong>C4:</strong> <code>I0</code> computes <code>R2 + R3</code> in <strong>EX1</strong>. <code>I3</code> enters F1.", signals: [["I0 CalcValue", "R2 + R3", "hi"], ["Gap Filled", "I1, I2, I3", "info"]] },
        { label: "C5: I0 EX2 / I4 F1", activeStage: "EX2", callout: "<strong>C5:</strong> <code>I0</code> enters <strong>EX2</strong> while consumer <code>I4: SUB R5, R1, R6</code> (4 slots later) starts <strong>F1</strong>.", signals: [["I0 Stage", "EX2", "info"], ["I4 Stage", "F1", "info"]] },
        { label: "C6: I0 MEM / I4 F2", activeStage: "MEM", callout: "<strong>C6:</strong> <code>I0</code> passes through <strong>MEM</strong> (<code>MemoryOP=0</code> — no F1 collision); <code>I4</code> finishes <strong>F2</strong> into <code>IF/ID</code>.", signals: [["I0 MemoryOP", "0 (clean)", "hi"], ["I4 Stage", "F2 → IF/ID", "info"]] },
        { label: "C7: WB↓ + ID↑ (0 Stall!)", activeStage: "WB", callout: "<strong>C7 (Same-Cycle Resolution!):</strong> 1st half (<code>falling_edge(clk)</code>): <code>I0</code> writes fresh <code>R1</code> into <code>RegFile</code>. 2nd half: <code>I4</code> reads updated <code>R1</code> combinationally before <code>rising_edge</code> latches <code>ID/EX1</code>!", signals: [["RegFile Write", "falling_edge(clk)", "hi"], ["ID Comb Read", "Fresh R1!", "hi"], ["Stall Cycles", "0", "hi"]] },
        { label: "C8: I4 EX1", activeStage: "EX1", callout: "<strong>C8:</strong> <code>I4</code> executes <code>SUB R5, R1, R6</code> in <strong>EX1</strong> using the exact fresh <code>R1</code> latched from <code>I0</code> — zero stalls and zero extra bypass MUXes.", signals: [["I4 Stage", "EX1", "hi"], ["I4 Operand A", "Fresh R1 (from I0)", "hi"]] },
      ],
    },
    {
      id: "d3_loaduse",
      kicker: "DATA D2 · D3",
      title: "3-Stage Load-Use Stall (+ R0 Guard)",
      penalty: "1–3 stall cycles",
      archifySrc: "archify/hazard-load-use.html",
      desc: "1-word POP R1 computes SP+1 in MEM and reads synchronous M10K (valid only at MEM/WB), hitting all 3 Load-Use stall stages (ID/EX1, EX1/EX2, EX2/MEM). (2-word LDD R1, 0(R2) has a Word-2 DEMUX bubble so it hits 2 stall stages: EX1/EX2 & EX2/MEM.) CU.ReadA/ReadB qualifies every match so R0 never false-stalls.",
      insts: [
        { name: "POP R1 (1-word)",  cells: ["F1", "F2", "ID", "EX1",   "EX2",   "MEM!",  "WB↓", ""] },
        { name: "ADD R3, R1, R4",   cells: ["",   "F1", "F2", "STALL", "STALL", "STALL", "ID↑", "EX1"] },
        { name: "I+2 (refetched)",  cells: ["",   "",   "F1", "F2→X",  "F1→X",  "F1→HIT","F1",  "F2"] },
      ],
      cycles: [
        { label: "C1: POP F1", activeStage: "F1", callout: "<strong>C1:</strong> <code>POP R1</code> drives <code>Mem.Address = PC</code> in <strong>F1</strong>.", signals: [["POP Stage", "F1", "info"], ["Mem.Owner", "Fetch (F1)", "hi"]] },
        { label: "C2: POP F2 / ADD F1", activeStage: "F2", callout: "<strong>C2:</strong> <code>POP R1</code> enters <code>IF/ID</code> from <strong>F2</strong> while dependent <code>ADD R3, R1, R4</code> starts <strong>F1</strong>.", signals: [["POP Stage", "F2 → IF/ID", "info"], ["ADD Stage", "F1", "info"]] },
        { label: "C3: POP ID / ADD F2", activeStage: "ID", callout: "<strong>C3:</strong> <code>POP R1</code> decodes (<code>MemToReg=1, D=R1</code>); <code>ADD</code> finishes <strong>F2</strong> while <code>I+2</code> begins <strong>F1</strong>.", signals: [["POP.MemToReg", "1 (D=R1)", "warn"], ["ADD Stage", "F2 → IF/ID", "info"], ["I+2 Stage", "F1", "info"]] },
        { label: "C4: Stall 1 (ID/EX1)", activeStage: "EX1", callout: "<strong>C4 — Stall 1:</strong> <code>POP R1</code> in <code>ID/EX1</code> matches <code>ADD.A=R1</code> (<code>ReadA=1</code>). HDU asserts <code>stall_id=1</code>, holds <code>IF/ID</code>, bubbles <code>ID/EX1</code>, and re-fetches <code>PC_F2</code> (flushing <code>I+2</code> in F2).", signals: [["LU Match", "ID/EX1 (D=R1)", "err"], ["stall_id", "1", "warn"], ["I+2 (F2)", "FLUSHED (refetch)", "warn"]] },
        { label: "C5: Stall 2 (EX1/EX2)", activeStage: "EX2", callout: "<strong>C5 — Stall 2:</strong> <code>POP R1</code> moves to <code>EX1/EX2</code>; forwarding is suppressed by <code>~MemToReg</code>. HDU keeps holding <code>ADD</code> and re-fetching <code>I+2</code>.", signals: [["LU Match", "EX1/EX2 (D=R1)", "err"], ["EX1/EX2 Fwd", "BLOCKED (~M2R)", "warn"], ["stall_id", "1", "warn"]] },
        { label: "C6: Stall 3 (EX2/MEM + MEM!)", activeStage: "MEM", callout: "<strong>C6 — Stall 3 + MEM vs F1:</strong> <code>POP R1</code> in <code>EX2/MEM</code> owns M10K (<code>ex2_mem_memory_op=1</code>) reading <code>M[SP+1]</code>. <code>ADD</code> stays held in <code>IF/ID</code> and <code>I+2</code> attempting <strong>F1</strong> pauses (<code>pc_en=0</code>).", signals: [["LU Match", "EX2/MEM (D=R1)", "err"], ["MemoryOP", "1 (POP reads M[SP+1])", "err"], ["I+2 (F1)", "PAUSED (pc_en=0)", "err"]] },
        { label: "C7: Release! WB↓ → ID↑", activeStage: "WB", callout: "<strong>C7 — Released!</strong> <code>POP R1</code> reaches <code>MEM/WB</code>; <code>stall_id=0</code>! Half-cycle <code>RegFile</code> writes loaded <code>R1</code> on <code>falling_edge</code> (and <code>MEM/WB</code> forward is also ready). <code>ADD</code> advances and <code>I+2</code> retries <strong>F1</strong> cleanly!", signals: [["stall_id", "0", "hi"], ["MEM/WB R1", "READY (M[SP+1])", "hi"], ["I+2 (F1)", "RETRY CLEAN", "hi"]] },
        { label: "C8: ADD EX1 (Fresh R1)", activeStage: "EX1", callout: "<strong>C8:</strong> <code>ADD R3, R1, R4</code> executes in <strong>EX1</strong> with the exact loaded <code>R1</code> from <code>MEM/WB</code>, while <code>I+2</code> completes <strong>F2</strong> cleanly.", signals: [["ADD Stage", "EX1 (Fresh R1)", "hi"], ["I+2 Stage", "F2", "hi"]] },
      ],
    },
    {
      id: "d4_movs",
      kicker: "DATA D4",
      title: "MOVS Selective Forwarding Mask",
      penalty: "0 extra stalls",
      archifySrc: "archify/hazard-regfile-movs.html",
      desc: "ADD R2 followed by SWAP R1, R2: ID/EX1.MOVS masks ONLY EX1/EX2 forwarding (the partner MOV writing Rdst) while keeping EX2/MEM forwarding (older ADD) enabled.",
      insts: [
        { name: "ADD R2, R4, R5", cells: ["F1", "F2", "ID", "EX1", "EX2",  "MEM",  "WB"] },
        { name: "SWAP (1: MOV)",  cells: ["",   "F1", "F2", "ID",  "EX1",  "EX2",  "MEM"] },
        { name: "MOVS (2: inj)",  cells: ["",   "",   "",   "INJ", "ID",   "EX1*", "EX2"] },
      ],
      cycles: [
        { label: "C1: ADD F1", activeStage: "F1", callout: "<strong>C1:</strong> Older producer <code>ADD R2, R4, R5</code> starts <strong>F1</strong>.", signals: [["ADD Stage", "F1", "info"]] },
        { label: "C2: ADD F2 / SWAP F1", activeStage: "F2", callout: "<strong>C2:</strong> <code>ADD R2</code> finishes <strong>F2</strong> while <code>SWAP R1, R2</code> starts <strong>F1</strong>.", signals: [["ADD Stage", "F2 → IF/ID", "info"], ["SWAP Stage", "F1", "info"]] },
        { label: "C3: ADD ID / SWAP F2", activeStage: "ID", callout: "<strong>C3:</strong> <code>ADD R2</code> decodes (<code>D=R2</code>); <code>SWAP R1, R2</code> arrives in <strong>F2</strong>.", signals: [["Producer", "ADD → R2", "info"], ["SWAP Stage", "F2 → IF/ID", "info"]] },
        { label: "C4: ADD EX1 / SWAP Split", activeStage: "EX1", callout: "<strong>C4:</strong> <code>ADD</code> computes new <code>R2</code> in <strong>EX1</strong>. Meanwhile <code>SWAP</code> issues half 1 (<code>MOV R2←R1</code>) and injects <code>MOVS</code> (<code>R1←R2</code>) into <code>IF/ID</code>!", signals: [["ADD EX1", "new R2", "hi"], ["CU.is_swp", "1 (inject MOVS)", "warn"]] },
        { label: "C5: ADD EX2 / MOV EX1", activeStage: "EX2", callout: "<strong>C5:</strong> <code>ADD</code> enters <strong>EX2</strong>; partner <code>MOV</code> enters <strong>EX1</strong> (overwriting <code>R2</code> with old <code>R1</code>); <code>MOVS</code> decodes in <strong>ID</strong>.", signals: [["ADD", "EX2/MEM next", "info"], ["MOV", "EX1 (writes R2)", "warn"], ["MOVS", "ID (needs ADD's R2!)", "info"]] },
        { label: "C6: Selective Mask!", activeStage: "EX1", callout: "<strong>C6:</strong> <code>ID/EX1.MOVS=1</code> masks <strong>ONLY</strong> <code>EX1/EX2</code> (partner <code>MOV</code>) and forwards <code>EX2/MEM</code> (older <code>ADD</code>'s new <code>R2</code>)!", signals: [["EX1/EX2 (MOV)", "MASKED!", "err"], ["EX2/MEM (ADD)", "FORWARDED!", "hi"]] },
        { label: "C7: Exact Swap!", activeStage: "EX2", callout: "<strong>C7:</strong> Both micro-ops carry the exact swapped values with <strong>0 extra stalls</strong> (<code>R2 = old R1</code>, <code>R1 = ADD's new R2</code>).", signals: [["Result", "EXACT SWAP", "hi"], ["Extra Stalls", "0", "hi"]] },
      ],
    },
    {
      id: "c5_hwint",
      kicker: "CONTROL C5",
      title: "HWINT Retry & Flush Recovery",
      penalty: "Clean auto-retry",
      archifySrc: "archify/hazard-hwint-retry.html",
      desc: "External intr latches into pending_q. Injects only on clean F2 boundaries. If squashed by an EX2 branch before MEM, pending_q stays 1 and auto-retries; if MEM collides with F1 fetching M[1], W8_IMM32 retries F1.",
      insts: [
        { name: "EX2 Branch (T)",  cells: ["EX2!",  "F1(T)", "F2(T)", "ID(T)", "EX1(T)"] },
        { name: "HWINT #1 (spec)", cells: ["INJ→X", "",      "",      "",      ""] },
        { name: "HWINT #2 (real)", cells: ["",      "",      "INJ",   "ID→vec","EX1→MEM"] },
      ],
      cycles: [
        { label: "C1: Speculative Squash!", activeStage: "EX2", callout: "<strong>C1:</strong> Taken EX2 branch flushes <code>HWINT #1</code>; <code>ex2_mem_hwint=0</code> so <strong>pending_q stays 1</strong>.", signals: [["pending_q", "1 (preserved)", "hi"], ["ex2_mem_hwint", "0", "warn"]] },
        { label: "C2: Wait f2_invalid=1", activeStage: "F1", callout: "<strong>C2:</strong> <code>f2_invalid=1</code> blocks injection for 1 cycle.", signals: [["inject_hwint", "0 (wait)", "warn"]] },
        { label: "C3: Clean Inject + Vec!", activeStage: "F2", callout: "<strong>C3:</strong> Injects <code>0xE000001F</code> in F2 and drives <code>M[1]</code> in F1 (if MEM owns F1 that cycle, <code>W8_IMM32</code> retries <code>M[1]</code> next cycle!).", signals: [["inject_hwint", "1 (0xE000001F)", "hi"], ["is_int / index", "1 / 01 (M[1])", "info"]] },
        { label: "C4: ID Jumps to ISR", activeStage: "ID", callout: "<strong>C4:</strong> <code>M[1]</code> arrives in F2; Decode redirects <code>PC ← M[1]</code>.", signals: [["PC_next", "M[1] (ISR)", "hi"]] },
        { label: "C5: Commit Clears FF", activeStage: "MEM", callout: "<strong>C5:</strong> <code>ex2_mem_hwint=1</code> pushes <code>{CCR, PC}</code> and clears <code>pending_q ← 0</code>.", signals: [["ex2_mem_hwint", "1 (REST)", "hi"]] },
      ],
    },
  ];

  // -------------------------------------------------------------------------
  // 3. SHARED 7-STAGE (F1 | F2 | ID | EX1 | EX2 | MEM | WB) STEPPER RENDERER
  // -------------------------------------------------------------------------
  function drawMiniPipelineSvg(svgEl, activeStage, caption) {
    svgEl.innerHTML = "";
    const defs = el("defs");
    const m = el("marker", { id: `mini-arr-${svgEl.id}`, viewBox: "0 0 10 10", refX: "8", refY: "5", markerWidth: "6", markerHeight: "6", orient: "auto" });
    m.appendChild(el("path", { d: "M 0 1 L 10 5 L 0 9 z", fill: "var(--wire-default)" }));
    defs.appendChild(m);
    svgEl.appendChild(defs);

    const xs = [26, 178, 342, 496, 650, 804, 958];
    const w = 128, h = 92, y = 62;
    const colors = {
      F1: "var(--c-fetch)", F2: "var(--c-fetch)", ID: "var(--c-accent)",
      EX1: "var(--c-data)", EX2: "var(--c-branch)", MEM: "var(--c-mem)", WB: "var(--c-data)",
    };
    const subs = {
      F1: "PC → Mem.Addr", F2: "ReadData → MUX", ID: "CU · RegFile",
      EX1: "Fwd · ALU · CCR", EX2: "Branch · EA", MEM: "SP · M10K", WB: "M2R · RET",
    };

    svgEl.appendChild(el("rect", {
      x: 14, y: 26, width: 306, height: 150, rx: 12,
      fill: "rgba(56,189,248,0.06)", stroke: "var(--c-fetch)", "stroke-width": 1.3, "stroke-dasharray": "5 4",
    }));
    svgEl.appendChild(el("text", { x: 167, y: 45, "text-anchor": "middle", fill: "var(--c-fetch)", "font-family": "JetBrains Mono", "font-size": 10.5, "font-weight": 700 }, "FETCH = 2 CYCLES (Sync M10K)"));
    svgEl.appendChild(el("rect", { x: 158, y: 80, width: 16, height: 56, rx: 3, fill: "var(--c-mem)", opacity: 0.25, stroke: "var(--c-mem)" }));

    STAGES.forEach((st, i) => {
      const isAct = st === activeStage;
      const c = colors[st];
      svgEl.appendChild(el("rect", {
        x: xs[i], y, width: w, height: h, rx: 10,
        fill: isAct ? `color-mix(in srgb, ${c} 22%, var(--node-fill))` : "var(--node-fill)",
        stroke: c, "stroke-width": isAct ? 3 : 1.3, opacity: isAct ? 1 : 0.65,
      }));
      svgEl.appendChild(el("text", { x: xs[i] + w / 2, y: y + 36, "text-anchor": "middle", fill: isAct ? c : "var(--node-text)", "font-family": "Space Grotesk", "font-size": 20, "font-weight": 700 }, st));
      svgEl.appendChild(el("text", { x: xs[i] + w / 2, y: y + 60, "text-anchor": "middle", fill: "var(--text-muted)", "font-family": "JetBrains Mono", "font-size": 10.2 }, subs[st]));
      if (isAct) {
        svgEl.appendChild(el("text", { x: xs[i] + w / 2, y: y + 80, "text-anchor": "middle", fill: c, "font-family": "JetBrains Mono", "font-size": 9.5, "font-weight": 700 }, "● ACTIVE"));
      }
      if (i < STAGES.length - 1) {
        svgEl.appendChild(el("line", {
          x1: xs[i] + w + 2, y1: y + h / 2, x2: xs[i + 1] - 4, y2: y + h / 2,
          stroke: "var(--wire-default)", "stroke-width": 1.6, "marker-end": `url(#mini-arr-${svgEl.id})`,
        }));
      }
    });
    svgEl.appendChild(el("text", { x: 560, y: 193, "text-anchor": "middle", fill: "var(--text-muted)", "font-family": "JetBrains Mono", "font-size": 11 }, caption || ""));
  }

  function cellClass(txt) {
    const t = txt.toLowerCase();
    if (t.includes("hit") || t.includes("→x") || t.includes("mem!") || t === "x") return "st-cell-flush";
    if (t.includes("stall") || t.includes("frz") || t.includes("held") || t.includes("w8")) return "st-cell-stall";
    if (t.includes("fwd") || t.includes("inj") || t.includes("ok") || t.includes("rty")) return "st-cell-fwd";
    if (t.startsWith("f1")) return "st-cell-f1";
    if (t.startsWith("f2")) return "st-cell-f2";
    if (t.startsWith("id")) return "st-cell-id";
    if (t.startsWith("ex1")) return "st-cell-ex1";
    if (t.startsWith("ex2")) return "st-cell-ex2";
    if (t.startsWith("mem")) return "st-cell-mem";
    if (t.startsWith("wb")) return "st-cell-wb";
    return "";
  }

  function buildWalkthroughController(cfg) {
    let curIdx = 0;
    let curCycle = 0;
    let timer = null;

    const listEl = document.getElementById(cfg.listId);
    const pillsEl = document.getElementById(cfg.pillsId);
    const svgEl = document.getElementById(cfg.svgId);
    const calloutEl = document.getElementById(cfg.calloutId);
    const matrixEl = document.getElementById(cfg.matrixId);
    const signalsEl = document.getElementById(cfg.signalsId);
    const playBtn = document.getElementById(cfg.playId);

    function stopPlay() {
      if (timer) { clearInterval(timer); timer = null; }
      playBtn.textContent = "▶ Play";
    }

    function renderList() {
      listEl.innerHTML = cfg.items.map((it, i) => `
        <button class="list-item ${i === curIdx ? "active" : ""}" data-idx="${i}">
          <div class="li-top"><span>${esc(it.title)}</span></div>
          <div class="li-sub">${esc(it.sub || it.penalty || it.kicker)}</div>
        </button>
      `).join("");
      listEl.querySelectorAll(".list-item").forEach((btn) => {
        btn.addEventListener("click", () => {
          stopPlay();
          curIdx = Number(btn.dataset.idx);
          curCycle = 0;
          renderAll();
        });
      });
    }

    function renderAll() {
      const item = cfg.items[curIdx];
      renderList();
      document.getElementById(cfg.kickerId).textContent = item.kicker;
      document.getElementById(cfg.titleId).textContent = item.title;
      document.getElementById(cfg.descId).textContent = item.desc;
      if (cfg.variantId && item.variants) {
        document.getElementById(cfg.variantId).innerHTML = item.variants.map((v) => `<span class="pill">${esc(v)}</span>`).join("");
      }
      if (cfg.penaltyId && item.penalty) {
        document.getElementById(cfg.penaltyId).textContent = `Penalty: ${item.penalty}`;
      }
      if (cfg.onSelect) cfg.onSelect(item);
      if (cfg.extraId) {
        const extra = document.getElementById(cfg.extraId);
        if (item.extraHtml) { extra.innerHTML = item.extraHtml; extra.classList.remove("hidden"); }
        else { extra.innerHTML = ""; extra.classList.add("hidden"); }
      }

      const cyc = item.cycles[curCycle];
      pillsEl.innerHTML = item.cycles.map((c, i) => `
        <button class="cycle-pill ${i === curCycle ? "active" : ""}" data-c="${i}">${esc(c.label)}</button>
      `).join("");
      pillsEl.querySelectorAll(".cycle-pill").forEach((b) => {
        b.addEventListener("click", () => { stopPlay(); curCycle = Number(b.dataset.c); renderAll(); });
      });

      drawMiniPipelineSvg(svgEl, cyc.activeStage, `${item.title} — ${cyc.label}`);
      calloutEl.innerHTML = cyc.callout;

      const maxCols = Math.max(...item.insts.map((r) => r.cells.length));
      const head = `<tr><th>Instruction</th>${Array.from({ length: maxCols }, (_, i) => `<th class="${i === curCycle ? "col-active" : ""}">C${i + 1}</th>`).join("")}</tr>`;
      const body = item.insts.map((r) => `
        <tr>
          <td class="inst-col">${esc(r.name)}</td>
          ${Array.from({ length: maxCols }, (_, i) => {
            const v = r.cells[i] || "";
            return `<td class="${cellClass(v)} ${i === curCycle ? "col-active" : ""}">${esc(v)}</td>`;
          }).join("")}
        </tr>
      `).join("");
      matrixEl.innerHTML = `<table class="st-table"><thead>${head}</thead><tbody>${body}</tbody></table>`;

      signalsEl.innerHTML = `<table class="sig-table"><thead><tr><th>Signal</th><th>Value</th></tr></thead><tbody>${
        cyc.signals.map(([k, v, cls]) => `<tr><td class="mono">${esc(k)}</td><td><span class="sig-val ${cls || ""}">${esc(v)}</span></td></tr>`).join("")
      }</tbody></table>`;
    }

    document.getElementById(cfg.prevId).addEventListener("click", () => { stopPlay(); curCycle = Math.max(0, curCycle - 1); renderAll(); });
    document.getElementById(cfg.nextId).addEventListener("click", () => { stopPlay(); const n = cfg.items[curIdx].cycles.length; curCycle = Math.min(n - 1, curCycle + 1); renderAll(); });
    document.getElementById(cfg.resetId).addEventListener("click", () => { stopPlay(); curCycle = 0; renderAll(); });
    playBtn.addEventListener("click", () => {
      if (timer) { stopPlay(); return; }
      playBtn.textContent = "❚❚ Pause";
      timer = setInterval(() => {
        const n = cfg.items[curIdx].cycles.length;
        curCycle = (curCycle + 1) % n;
        renderAll();
      }, 1600);
    });

    renderAll();
  }

  // -------------------------------------------------------------------------
  // 4. INTERACTIVE FSM SIMULATORS (RST_FSM & HLT FSM)
  // -------------------------------------------------------------------------
  function initRstFsm() {
    let state = "Wait_M0";
    let edgeCount = 0;
    const rstChk = document.getElementById("rst-in-rst");
    const svg = document.getElementById("rst-fsm-svg");

    function render() {
      const rstLow = rstChk.checked;
      if (rstLow) state = "Wait_M0";
      const rstEff = state === "RUN" ? 0 : 1;
      document.getElementById("rst-state-pill").textContent = state;
      document.getElementById("rst-outputs").innerHTML = `
        <div class="kv-box"><div class="k">rst_eff</div><div class="v" style="color:${rstEff ? "var(--c-int)" : "var(--c-data)"}">${rstEff}</div></div>
        <div class="kv-box"><div class="k">Mem.Address</div><div class="v">${rstEff ? "0 (M[0])" : "PC"}</div></div>
        <div class="kv-box"><div class="k">Mem.ReadData</div><div class="v" style="font-size:12px;">${state === "Wait_M0" ? "(latching M[0])" : state === "Load_PC" ? "M[0]" : "M[PC_F2]"}</div></div>
        <div class="kv-box"><div class="k">PC / f2_Flush</div><div class="v" style="font-size:12px;">${state === "Wait_M0" ? "HOLD" : state === "Load_PC" ? "LOAD M[0]" : "RUN"} · ${rstEff ? "1" : "0/dyn"}</div></div>
      `;
      svg.innerHTML = "";
      const defs = el("defs");
      const m = el("marker", { id: "rst-arr", viewBox: "0 0 10 10", refX: "8", refY: "5", markerWidth: "6", markerHeight: "6", orient: "auto" });
      m.appendChild(el("path", { d: "M 0 1 L 10 5 L 0 9 z", fill: "var(--wire-default)" }));
      defs.appendChild(m); svg.appendChild(defs);

      svg.appendChild(el("line", { x1: 168, y1: 120, x2: 268, y2: 120, stroke: "var(--wire-default)", "stroke-width": 1.8, "marker-end": "url(#rst-arr)" }));
      svg.appendChild(el("text", { x: 218, y: 110, "text-anchor": "middle", fill: "var(--text-muted)", "font-family": "JetBrains Mono", "font-size": 10 }, "clk ↑, rst=1"));
      svg.appendChild(el("line", { x1: 378, y1: 120, x2: 474, y2: 120, stroke: "var(--wire-default)", "stroke-width": 1.8, "marker-end": "url(#rst-arr)" }));
      svg.appendChild(el("text", { x: 426, y: 110, "text-anchor": "middle", fill: "var(--text-muted)", "font-family": "JetBrains Mono", "font-size": 10 }, "clk ↑, rst=1"));
      svg.appendChild(el("path", { d: "M 530 68 C 530 18, 115 18, 115 66", fill: "none", stroke: "var(--c-int)", "stroke-width": 1.6, "stroke-dasharray": "4 3", "marker-end": "url(#rst-arr)" }));
      svg.appendChild(el("text", { x: 322, y: 28, "text-anchor": "middle", fill: "var(--c-int)", "font-family": "JetBrains Mono", "font-size": 10.5 }, "async rst = '0' (any pulse width!)"));
      svg.appendChild(el("text", { x: 322, y: 218, "text-anchor": "middle", fill: "var(--text-dim)", "font-family": "JetBrains Mono", "font-size": 10.5 }, `Clock edges stepped: ${edgeCount}`));

      [
        { id: "Wait_M0", x: 115, y: 120, sub: "rst_eff = 1" },
        { id: "Load_PC", x: 325, y: 120, sub: "rst_eff = 1" },
        { id: "RUN",     x: 530, y: 120, sub: "rst_eff = 0" },
      ].forEach((n) => {
        const act = n.id === state;
        const c = n.id === "RUN" ? "var(--c-data)" : "var(--c-int)";
        svg.appendChild(el("rect", {
          x: n.x - 53, y: n.y - 36, width: 106, height: 72, rx: 14,
          fill: act ? `color-mix(in srgb, ${c} 22%, var(--node-fill))` : "var(--node-fill)",
          stroke: act ? c : "var(--border-strong)", "stroke-width": act ? 3 : 1.5,
        }));
        svg.appendChild(el("text", { x: n.x, y: n.y - 4, "text-anchor": "middle", fill: "var(--node-text)", "font-family": "Space Grotesk", "font-size": 14, "font-weight": 700 }, n.id));
        svg.appendChild(el("text", { x: n.x, y: n.y + 16, "text-anchor": "middle", fill: c, "font-family": "JetBrains Mono", "font-size": 10.5 }, n.sub));
      });
    }

    rstChk.addEventListener("change", render);
    document.getElementById("rst-step-clk").addEventListener("click", () => {
      edgeCount++;
      if (rstChk.checked) state = "Wait_M0";
      else if (state === "Wait_M0") state = "Load_PC";
      else state = "RUN";
      render();
    });
    document.getElementById("rst-pulse").addEventListener("click", () => { state = "Wait_M0"; rstChk.checked = false; render(); });
    document.getElementById("rst-reset-sim").addEventListener("click", () => { state = "Wait_M0"; edgeCount = 0; rstChk.checked = true; render(); });
    render();
  }

  function initHltFsm() {
    let haltedQ = 0;
    const iHlt = document.getElementById("hlt-in-ishlt");
    const iCj = document.getElementById("hlt-in-cj");
    const iRet = document.getElementById("hlt-in-ret");
    const iRst = document.getElementById("hlt-in-rsteff");
    const svg = document.getElementById("hlt-fsm-svg");

    function render() {
      const trig = iHlt.checked && !iCj.checked && !iRet.checked ? 1 : 0;
      const active = (haltedQ || trig) && !iRst.checked ? 1 : 0;
      const hltEn = active ? 0 : 1;
      document.getElementById("hlt-state-pill").textContent = active ? (haltedQ ? "HALTED" : "FREEZING (Mealy)") : "RUNNING";
      document.getElementById("hlt-outputs").innerHTML = `
        <div class="kv-box"><div class="k">halted_q (FF)</div><div class="v">${haltedQ}</div></div>
        <div class="kv-box"><div class="k">halt_trigger</div><div class="v" style="color:${trig ? "var(--c-branch)" : "var(--text-muted)"}">${trig}</div></div>
        <div class="kv-box"><div class="k">hlt_en / pc_en</div><div class="v" style="color:${hltEn ? "var(--c-data)" : "var(--c-int)"}">${hltEn} / ${hltEn}</div></div>
        <div class="kv-box"><div class="k">halted (out)</div><div class="v" style="color:${active ? "var(--c-int)" : "var(--c-data)"}">${active}</div></div>
      `;
      svg.innerHTML = "";
      const defs = el("defs");
      const m = el("marker", { id: "hlt-arr", viewBox: "0 0 10 10", refX: "8", refY: "5", markerWidth: "6", markerHeight: "6", orient: "auto" });
      m.appendChild(el("path", { d: "M 0 1 L 10 5 L 0 9 z", fill: "var(--wire-default)" }));
      defs.appendChild(m); svg.appendChild(defs);

      svg.appendChild(el("path", { d: "M 238 102 C 295 62, 345 62, 402 102", fill: "none", stroke: "var(--c-branch)", "stroke-width": 1.8, "marker-end": "url(#hlt-arr)" }));
      svg.appendChild(el("text", { x: 320, y: 58, "text-anchor": "middle", fill: "var(--c-branch)", "font-family": "JetBrains Mono", "font-size": 10 }, "is_hlt & ~cond_jump & ~mem_wb_ret"));
      svg.appendChild(el("path", { d: "M 402 142 C 345 182, 295 182, 238 142", fill: "none", stroke: "var(--c-int)", "stroke-width": 1.8, "marker-end": "url(#hlt-arr)" }));
      svg.appendChild(el("text", { x: 320, y: 192, "text-anchor": "middle", fill: "var(--c-int)", "font-family": "JetBrains Mono", "font-size": 10 }, "sync rst_eff = '1' (only exit!)"));

      [
        { id: "RUNNING", x: 175, y: 122, act: haltedQ === 0, c: "var(--c-data)", sub: "EN=1 · PC_EN=1" },
        { id: "HALTED",  x: 465, y: 122, act: haltedQ === 1, c: "var(--c-int)",  sub: "EN=0 · PC_EN=0" },
      ].forEach((n) => {
        svg.appendChild(el("rect", {
          x: n.x - 66, y: n.y - 38, width: 132, height: 76, rx: 14,
          fill: n.act ? `color-mix(in srgb, ${n.c} 22%, var(--node-fill))` : "var(--node-fill)",
          stroke: n.act ? n.c : "var(--border-strong)", "stroke-width": n.act ? 3 : 1.5,
        }));
        svg.appendChild(el("text", { x: n.x, y: n.y - 5, "text-anchor": "middle", fill: "var(--node-text)", "font-family": "Space Grotesk", "font-size": 15, "font-weight": 700 }, n.id));
        svg.appendChild(el("text", { x: n.x, y: n.y + 16, "text-anchor": "middle", fill: n.c, "font-family": "JetBrains Mono", "font-size": 10.5 }, n.sub));
      });
    }

    [iHlt, iCj, iRet, iRst].forEach((inp) => inp.addEventListener("change", render));
    document.getElementById("hlt-step-clk").addEventListener("click", () => {
      const trig = iHlt.checked && !iCj.checked && !iRet.checked;
      if (iRst.checked) haltedQ = 0;
      else if (trig) haltedQ = 1;
      render();
    });
    document.getElementById("hlt-reset-sim").addEventListener("click", () => {
      haltedQ = 0; iHlt.checked = false; iCj.checked = false; iRet.checked = false; iRst.checked = false; render();
    });
    render();
  }

  // -------------------------------------------------------------------------
  // 5. CUSTOM MASTER SVG RENDERER (WITH ARCHIFY-STYLE HOVER/FOCUS & TOOLTIP)
  // -------------------------------------------------------------------------
  function initMasterDiagram() {
    const svg = document.getElementById("master-svg");
    const wrap = document.getElementById("master-svg-wrap");
    const tooltip = document.getElementById("master-tooltip");
    if (!svg || !wrap) return;
    svg.innerHTML = "";

    const byId = Object.fromEntries(ARCH_BLOCKS.map((b) => [b.id, b]));
    const defs = el("defs");
    const marker = el("marker", { id: "arr", viewBox: "0 0 10 10", refX: "8", refY: "5", markerWidth: "6", markerHeight: "6", orient: "auto-start-reverse" });
    marker.appendChild(el("path", { d: "M 0 1 L 10 5 L 0 9 z", fill: "context-stroke" }));
    defs.appendChild(marker);
    svg.appendChild(defs);

    const root = el("g", { id: "master-root" });
    svg.appendChild(root);

    // Stage backdrops — explicit 2-cycle Fetch super-frame + Docs-aligned MEM/WB below M10K!
    const frames = [
      { x: 16, y: 38, w: 480, h: 352, title: "FETCH STAGE — 2 CYCLES (F1 + F2)", stroke: "var(--c-fetch)", fill: "rgba(56,189,248,0.05)", dash: "6 4", stages: ["rst_fsm", "pc_mux", "mem_m10k", "pc_f2", "int_unit", "f2_mux"] },
      { x: 562, y: 38, w: 160, h: 352, title: "DECODE (ID)", stroke: "var(--border-strong)", fill: "rgba(148,163,184,0.03)", dash: "4 4", stages: ["cu", "regfile", "hlt_fsm"] },
      { x: 786, y: 38, w: 158, h: 352, title: "EXECUTE-1 (EX1)", stroke: "var(--c-data)", fill: "rgba(52,211,153,0.04)", dash: "4 4", stages: ["io_ports", "alu", "ccr"] },
      { x: 1008, y: 38, w: 160, h: 352, title: "EXECUTE-2 (EX2)", stroke: "var(--c-branch)", fill: "rgba(251,191,36,0.04)", dash: "4 4", stages: ["ex2_stage"] },
      { x: 16, y: 440, w: 252, h: 176, title: "MEMORY (MEM) — VON-NEUMANN LOOP", stroke: "var(--c-mem)", fill: "rgba(167,139,250,0.05)", dash: "5 4", stages: ["mem_stage"] },
      { x: 338, y: 440, w: 164, h: 176, title: "WRITE-BACK (WB)", stroke: "var(--c-data)", fill: "rgba(52,211,153,0.04)", dash: "4 4", stages: ["wb_stage"] },
    ];
    const frameEls = frames.map((f) => {
      const g = el("g", { class: "stage-frame", "data-stages": f.stages.join(",") });
      g.appendChild(el("rect", { x: f.x, y: f.y, width: f.w, height: f.h, rx: 12, fill: f.fill, stroke: f.stroke, "stroke-width": 1.3, "stroke-dasharray": f.dash }));
      g.appendChild(el("text", { x: f.x + 12, y: f.y + f.h - 10, fill: f.stroke, "font-family": "JetBrains Mono", "font-size": 10.2, "font-weight": 700, opacity: 0.9 }, f.title));
      root.appendChild(g);
      return { g, stages: f.stages };
    });

    // Subtle divider inside Fetch showing Cycle 1 (F1) vs Cycle 2 (F2)
    root.appendChild(el("line", { x1: 256, y1: 128, x2: 256, y2: 378, stroke: "var(--c-fetch)", "stroke-dasharray": "3 4", opacity: 0.35, class: "stage-frame", "data-stages": "pc_mux,mem_m10k,pc_f2,f2_mux" }));
    root.appendChild(el("text", { x: 126, y: 365, "text-anchor": "middle", fill: "var(--c-fetch)", "font-family": "JetBrains Mono", "font-size": 9.8, opacity: 0.85, class: "stage-frame", "data-stages": "pc_mux,mem_m10k" }, "Cycle 1 · F1"));
    root.appendChild(el("text", { x: 421, y: 365, "text-anchor": "middle", fill: "var(--c-fetch)", "font-family": "JetBrains Mono", "font-size": 9.8, opacity: 0.85, class: "stage-frame", "data-stages": "f2_mux,int_unit" }, "Cycle 2 · F2"));

    // Wires (+ wide invisible hit-paths for effortless hover tracing)
    const wireG = el("g", { id: "master-wires" });
    const wireEntries = [];
    let selectedBlockId = null;
    let hoverFocus = null;
    let activeLayer = "all";
    let searchTerm = "";

    ARCH_WIRES.forEach((w, idx) => {
      const p = el("path", {
        d: w.d, class: "arch-wire", stroke: w.color, "stroke-width": 1.8,
        "data-layers": w.layers.join(","),
        "data-idx": String(idx),
        "data-from": w.from,
        "data-to": w.to,
        "marker-end": "url(#arr)",
        style: `color:${w.color};${w.dash ? `stroke-dasharray:${w.dash};` : ""}`,
      });
      const hit = el("path", {
        d: w.d, class: "arch-wire-hit",
        "data-idx": String(idx),
      });
      hit.addEventListener("mouseenter", (ev) => {
        hoverFocus = { type: "wire", idx };
        showTooltip(ev, w);
        applyVisualState();
      });
      hit.addEventListener("mousemove", (ev) => positionTooltip(ev));
      hit.addEventListener("mouseleave", () => {
        hoverFocus = null;
        hideTooltip();
        applyVisualState();
      });
      wireG.appendChild(p);
      wireG.appendChild(hit);
      wireEntries.push({ w, p, hit, idx });
    });
    root.appendChild(wireG);

    // Key wire labels
    const wireLabels = [
      { x: 520, y: 12, t: "EX2 ConditionalJump (flush F2/ID/EX1/EX2)", c: "var(--c-branch)", l: "branch", wIdx: 31 },
      { x: 740, y: 40, t: "EX2/MEM.HWINT → REST Pending FF", c: "var(--c-int)", l: "int", wIdx: 33 },
      { x: 580, y: 630, t: "MEM/WB → EX1 Fwd", c: "var(--c-data)", l: "data", wIdx: 26 },
      { x: 64, y: 643, t: "MEM/WB.RET / RTI → F1 PC", c: "var(--c-branch)", l: "branch,int", wIdx: 27 },
      { x: 520, y: 682, t: "EX2/MEM → MEM (calc_addr · StoreData · CCR · m_code)", c: "var(--c-mem)", l: "mem", wIdx: 20 },
      { x: 344, y: 422, t: "ReadData", c: "var(--c-mem)", l: "mem,data", wIdx: 23 },
      { x: 24, y: 432, t: "MEM vs F1 only ↑", c: "var(--c-mem)", l: "mem,fetch", wIdx: 21 },
    ];
    const labelEls = wireLabels.map((wl) => {
      const t = el("text", {
        x: wl.x, y: wl.y, fill: wl.c, class: "arch-wire-label",
        "data-layers": wl.l,
        "font-family": "JetBrains Mono", "font-size": 9.4, "font-weight": 600,
      }, wl.t);
      root.appendChild(t);
      return { el: t, layers: wl.l.split(","), wIdx: wl.wIdx };
    });

    // Blocks
    const blkG = el("g", { id: "master-blocks" });
    const blockEls = [];
    ARCH_BLOCKS.forEach((b) => {
      const g = el("g", {
        class: "arch-block",
        "data-id": b.id,
        "data-layers": b.layers.join(","),
        "data-search": `${b.label} ${b.sub} ${b.file} ${b.summary}`.toLowerCase(),
        style: `color:${b.color};`,
      });
      g.appendChild(el("rect", {
        class: "blk-box", x: b.x, y: b.y, width: b.w, height: b.h, rx: 8,
        fill: "var(--node-fill)", stroke: b.color, "stroke-width": 1.6,
      }));
      if (b.vertical) {
        const cx = b.x + b.w / 2;
        const cy = b.y + b.h / 2;
        g.appendChild(el("text", {
          x: cx, y: cy, "text-anchor": "middle", "dominant-baseline": "middle",
          transform: `rotate(-90 ${cx} ${cy})`,
          fill: "var(--node-text)", "font-family": "Space Grotesk", "font-size": 12, "font-weight": 700,
        }, `${b.label}  (${b.sub})`));
      } else {
        g.appendChild(el("rect", { x: b.x, y: b.y, width: b.w, height: 22, rx: 8, fill: b.color, opacity: 0.16 }));
        g.appendChild(el("text", { x: b.x + b.w / 2, y: b.y + 15, "text-anchor": "middle", fill: b.color, "font-family": "JetBrains Mono", "font-size": 9.5, "font-weight": 700 }, b.stage));
        g.appendChild(el("text", { x: b.x + b.w / 2, y: b.y + b.h / 2 + 4, "text-anchor": "middle", fill: "var(--node-text)", "font-family": "Space Grotesk", "font-size": 12.5, "font-weight": 700 }, b.label));
        g.appendChild(el("text", { x: b.x + b.w / 2, y: b.y + b.h / 2 + 20, "text-anchor": "middle", fill: "var(--text-muted)", "font-family": "JetBrains Mono", "font-size": 9.5 }, b.sub));
      }
      g.addEventListener("mouseenter", () => {
        hoverFocus = { type: "block", id: b.id };
        applyVisualState();
      });
      g.addEventListener("mouseleave", () => {
        hoverFocus = null;
        applyVisualState();
      });
      g.addEventListener("click", (ev) => {
        ev.stopPropagation();
        selectedBlockId = b.id;
        renderInspector(b);
        applyVisualState();
      });
      blkG.appendChild(g);
      blockEls.push({ b, g });
    });
    root.appendChild(blkG);

    function showTooltip(ev, w) {
      if (!tooltip) return;
      const fromLbl = byId[w.from]?.label || w.from;
      const toLbl = byId[w.to]?.label || w.to;
      tooltip.innerHTML = `<div class="tt-route">${esc(fromLbl)} → ${esc(toLbl)}</div><div class="tt-label">${esc(w.label || "signal")}</div>`;
      tooltip.classList.remove("hidden");
      positionTooltip(ev);
    }
    function positionTooltip(ev) {
      if (!tooltip) return;
      const rect = wrap.getBoundingClientRect();
      let x = ev.clientX - rect.left + 14;
      let y = ev.clientY - rect.top + 14;
      const tw = tooltip.offsetWidth || 220;
      const th = tooltip.offsetHeight || 46;
      if (x + tw > rect.width - 10) x = Math.max(10, ev.clientX - rect.left - tw - 12);
      if (y + th > rect.height - 10) y = Math.max(10, ev.clientY - rect.top - th - 12);
      tooltip.style.left = `${x}px`;
      tooltip.style.top = `${y}px`;
    }
    function hideTooltip() {
      if (tooltip) tooltip.classList.add("hidden");
    }

    function applyVisualState() {
      const layerMatch = (layers) => activeLayer === "all" || layers.includes(activeLayer);
      const focus = hoverFocus || (selectedBlockId ? { type: "block", id: selectedBlockId } : null);
      const activeBlocks = new Set();
      const neighborBlocks = new Set();
      const activeWires = new Set();

      if (focus) {
        if (focus.type === "block") {
          activeBlocks.add(focus.id);
          wireEntries.forEach(({ w, idx }) => {
            if (!layerMatch(w.layers)) return;
            if (w.from === focus.id || w.to === focus.id) {
              activeWires.add(idx);
              neighborBlocks.add(w.from);
              neighborBlocks.add(w.to);
            }
          });
        } else if (focus.type === "wire") {
          const entry = wireEntries[focus.idx];
          if (entry) {
            activeWires.add(entry.idx);
            activeBlocks.add(entry.w.from);
            activeBlocks.add(entry.w.to);
          }
        }
      }

      blockEls.forEach(({ b, g }) => {
        const matchesLayer = layerMatch(b.layers);
        const matchesSearch = !searchTerm || g.dataset.search.includes(searchTerm);
        const isHovered = hoverFocus?.type === "block" && hoverFocus.id === b.id;
        const isSelected = selectedBlockId === b.id;
        const isFocusedEndpoint = activeBlocks.has(b.id);
        const isNeighbor = neighborBlocks.has(b.id) && !isFocusedEndpoint;
        const dim = !matchesLayer || !matchesSearch || (focus && !isFocusedEndpoint && !neighborBlocks.has(b.id));
        g.classList.toggle("is-dimmed", Boolean(dim));
        g.classList.toggle("is-hovered", Boolean(isHovered));
        g.classList.toggle("is-selected", Boolean(isSelected));
        g.classList.toggle("is-neighbor", Boolean(isNeighbor));
      });

      wireEntries.forEach(({ w, p, idx }) => {
        const matchesLayer = layerMatch(w.layers);
        const isAct = activeWires.has(idx);
        const dim = !matchesLayer || (focus && !isAct);
        p.classList.toggle("is-dimmed", Boolean(dim));
        p.classList.toggle("is-wire-active", Boolean(isAct));
      });

      labelEls.forEach((lbl) => {
        const matchesLayer = layerMatch(lbl.layers);
        const isAct = activeWires.has(lbl.wIdx);
        const dim = !matchesLayer || (focus && !isAct);
        lbl.el.classList.toggle("is-dimmed", Boolean(dim));
        lbl.el.classList.toggle("is-wire-active", Boolean(isAct));
      });

      frameEls.forEach(({ g, stages }) => {
        const anyLit = !focus || stages.some((id) => activeBlocks.has(id) || neighborBlocks.has(id));
        g.classList.toggle("is-dimmed", !anyLit);
      });
    }

    function renderDefaultInspector() {
      document.getElementById("insp-badge").textContent = "OVERVIEW";
      document.getElementById("insp-title").textContent = "Click any block to inspect";
      document.getElementById("insp-file").textContent = "src/processor.vhd";
      document.getElementById("insp-body").innerHTML = `
        <div class="insp-section">
          <p style="font-size:12.5px;color:var(--text-muted);line-height:1.55;">
            <strong>2-Cycle Fetch:</strong> <code>F1</code> drives <code>Mem.Address</code> and <code>F2</code> reads synchronous M10K one edge later.
          </p>
          <p style="font-size:12.5px;color:var(--text-muted);line-height:1.55;margin-top:8px;">
            <strong>Docs-Aligned Memory Loop:</strong> <code>MEM Stage</code>, <code>MEM/WB</code>, and <code>WB Stage</code> sit directly beneath <code>M10K Mem</code> so the Von-Neumann loop stays short and clear. Collisions happen <strong>only</strong> between <code>MEM</code> and <code>F1</code> in the same cycle.
          </p>
          <p style="font-size:12px;color:var(--text-dim);margin-top:10px;">
            Hover any block or wire to trace connected paths with glow &amp; flow animation. Click any block to inspect VHDL ports, equations, and jump straight to Tab 2 RTL.
          </p>
        </div>
        <div class="insp-section">
          <div class="insp-label">Quick Jump to RTL</div>
          <div class="tool-group">
            <button class="jump-btn" type="button" onclick="window.SiteApp.switchToRtlUnit('processor')">processor →</button>
            <button class="jump-btn" type="button" onclick="window.SiteApp.switchToRtlUnit('fetch_stage')">fetch_stage →</button>
            <button class="jump-btn" type="button" onclick="window.SiteApp.switchToRtlUnit('memory_stage')">memory_stage →</button>
            <button class="jump-btn" type="button" onclick="window.SiteApp.switchToRtlUnit('memory')">memory →</button>
          </div>
        </div>
      `;
    }

    function renderInspector(b) {
      document.getElementById("insp-badge").textContent = `${b.stage} · ${b.ffs}`;
      document.getElementById("insp-title").textContent = b.label;
      document.getElementById("insp-file").textContent = b.file;
      document.getElementById("insp-body").innerHTML = `
        <div class="insp-section">
          <div class="insp-label">Summary</div>
          <p style="font-size:12.5px;line-height:1.55;color:var(--text);">${esc(b.summary)}</p>
        </div>
        <div class="insp-section">
          <div class="insp-label">Ports</div>
          ${b.ports.map((p) => `<div class="kv-box" style="margin-bottom:5px;"><div class="v" style="font-size:11px;font-weight:500;">${esc(p)}</div></div>`).join("")}
        </div>
        <div class="insp-section">
          <div class="insp-label">Key Equations / Behavior</div>
          <pre class="code-box">${esc(b.eqs)}</pre>
        </div>
        <div class="insp-section">
          <div class="insp-label">Connections</div>
          <ul style="margin:0;padding-left:16px;font-size:12px;color:var(--text-muted);line-height:1.55;">
            ${b.links.map((l) => `<li>${esc(l)}</li>`).join("")}
          </ul>
        </div>
        <div class="insp-section">
          <button class="tool-btn primary" type="button" style="width:100%;" onclick="window.SiteApp.switchToRtlUnit('${esc(b.unit)}')">Open ${esc(b.unit)} in RTL Explorer →</button>
        </div>
      `;
    }

    // Pan & Zoom state
    let tx = 0, ty = 0, scale = 1, dragging = false, sx = 0, sy = 0;
    const applyTransform = () => root.setAttribute("transform", `translate(${tx} ${ty}) scale(${scale})`);
    svg.addEventListener("mousedown", (e) => { dragging = true; sx = e.clientX - tx; sy = e.clientY - ty; });
    window.addEventListener("mousemove", (e) => { if (!dragging) return; tx = e.clientX - sx; ty = e.clientY - sy; applyTransform(); });
    window.addEventListener("mouseup", () => { dragging = false; });
    svg.addEventListener("click", () => {
      selectedBlockId = null;
      renderDefaultInspector();
      applyVisualState();
    });
    svg.addEventListener("wheel", (e) => {
      e.preventDefault();
      const factor = e.deltaY < 0 ? 1.12 : 0.89;
      scale = Math.max(0.45, Math.min(2.8, scale * factor));
      applyTransform();
    }, { passive: false });

    document.getElementById("arch-zoom-in").addEventListener("click", () => { scale = Math.min(2.8, scale * 1.2); applyTransform(); });
    document.getElementById("arch-zoom-out").addEventListener("click", () => { scale = Math.max(0.45, scale * 0.82); applyTransform(); });
    document.getElementById("arch-zoom-fit").addEventListener("click", () => { tx = 0; ty = 0; scale = 1; applyTransform(); });
    document.getElementById("arch-export-svg").addEventListener("click", () => window.SiteApp.exportSvgElement(svg, "processor-architecture-f1f2.svg"));

    // Layer chips
    document.querySelectorAll(".chip[data-layer]").forEach((chip) => {
      chip.addEventListener("click", () => {
        document.querySelectorAll(".chip[data-layer]").forEach((c) => c.classList.remove("active"));
        chip.classList.add("active");
        activeLayer = chip.dataset.layer;
        applyVisualState();
      });
    });

    // Block search
    const searchInput = document.getElementById("arch-search");
    if (searchInput) {
      searchInput.addEventListener("input", () => {
        searchTerm = searchInput.value.trim().toLowerCase();
        applyVisualState();
      });
    }

    renderDefaultInspector();
    applyVisualState();
  }

  // -------------------------------------------------------------------------
  // 6. ARCHIFY VIEWER PICKER & MODE TOGGLES
  // -------------------------------------------------------------------------
  function initArchifyEmbeds() {
    // Overview dual-mode toggle (Custom Interactive Datapath vs Archify 8 Diagrams)
    const ovCustomBtn = document.getElementById("overview-mode-custom");
    const ovArchBtn = document.getElementById("overview-mode-archify");
    const ovCustomWrap = document.getElementById("overview-custom-wrap");
    const ovArchWrap = document.getElementById("overview-archify-wrap");
    if (ovCustomBtn && ovArchBtn && ovCustomWrap && ovArchWrap) {
      ovCustomBtn.addEventListener("click", () => {
        ovCustomBtn.classList.add("active"); ovArchBtn.classList.remove("active");
        ovCustomWrap.classList.remove("hidden"); ovArchWrap.classList.add("hidden");
      });
      ovArchBtn.addEventListener("click", () => {
        ovArchBtn.classList.add("active"); ovCustomBtn.classList.remove("active");
        ovArchWrap.classList.remove("hidden"); ovCustomWrap.classList.add("hidden");
      });
    }

    // Master diagram picker inside Archify mode
    const picker = document.getElementById("archify-picker");
    const frame = document.getElementById("archify-master-frame");
    const openLink = document.getElementById("archify-open-link");
    if (picker && frame && openLink) {
      picker.querySelectorAll(".chip[data-src]").forEach((btn) => {
        btn.addEventListener("click", () => {
          picker.querySelectorAll(".chip[data-src]").forEach((b) => b.classList.remove("active"));
          btn.classList.add("active");
          frame.src = btn.dataset.src;
          openLink.href = btn.dataset.src;
        });
      });
    }

    // Instruction flows mode toggle
    const instStepBtn = document.getElementById("inst-mode-stepper");
    const instArchBtn = document.getElementById("inst-mode-archify");
    const instStepWrap = document.getElementById("inst-stepper-wrap");
    const instArchWrap = document.getElementById("inst-archify-wrap");
    if (instStepBtn && instArchBtn) {
      instStepBtn.addEventListener("click", () => {
        instStepBtn.classList.add("active"); instArchBtn.classList.remove("active");
        instStepWrap.classList.remove("hidden"); instArchWrap.classList.add("hidden");
      });
      instArchBtn.addEventListener("click", () => {
        instArchBtn.classList.add("active"); instStepBtn.classList.remove("active");
        instArchWrap.classList.remove("hidden"); instStepWrap.classList.add("hidden");
      });
    }

    // Hazards mode toggle
    const hazArchBtn = document.getElementById("haz-mode-archify");
    const hazStepBtn = document.getElementById("haz-mode-stepper");
    const hazArchPanel = document.getElementById("haz-archify-panel");
    const hazStepPanel = document.getElementById("haz-stepper-panel");
    if (hazArchBtn && hazStepBtn) {
      hazArchBtn.addEventListener("click", () => {
        hazArchBtn.classList.add("active"); hazStepBtn.classList.remove("active");
        hazArchPanel.classList.remove("hidden"); hazStepPanel.classList.add("hidden");
      });
      hazStepBtn.addEventListener("click", () => {
        hazStepBtn.classList.add("active"); hazArchBtn.classList.remove("active");
        hazStepPanel.classList.remove("hidden"); hazArchPanel.classList.add("hidden");
      });
    }

    // FSMs mode toggle
    const fsmArchBtn = document.getElementById("fsm-mode-archify");
    const fsmSimBtn = document.getElementById("fsm-mode-sim");
    const fsmArchGrid = document.getElementById("fsm-archify-grid");
    const fsmSimGrid = document.getElementById("fsm-sim-grid");
    if (fsmArchBtn && fsmSimBtn) {
      fsmArchBtn.addEventListener("click", () => {
        fsmArchBtn.classList.add("active"); fsmSimBtn.classList.remove("active");
        fsmArchGrid.classList.remove("hidden"); fsmSimGrid.classList.add("hidden");
      });
      fsmSimBtn.addEventListener("click", () => {
        fsmSimBtn.classList.add("active"); fsmArchBtn.classList.remove("active");
        fsmSimGrid.classList.remove("hidden"); fsmArchGrid.classList.add("hidden");
      });
    }
  }

  window.ArchExplorer = {
    init() {
      initMasterDiagram();
      initArchifyEmbeds();
      buildWalkthroughController({
        items: INST_GROUPS,
        listId: "inst-group-list", kickerId: "inst-wt-kicker", titleId: "inst-wt-title",
        descId: "inst-wt-desc", variantId: "inst-variant-bar", pillsId: "inst-cycle-pills",
        svgId: "inst-pipeline-svg", calloutId: "inst-step-callout", matrixId: "inst-matrix",
        signalsId: "inst-signals", prevId: "inst-prev", nextId: "inst-next",
        playId: "inst-play", resetId: "inst-reset",
      });
      buildWalkthroughController({
        items: HAZARD_SCENARIOS,
        listId: "haz-group-list", kickerId: "haz-wt-kicker", titleId: "haz-wt-title",
        descId: "haz-wt-desc", penaltyId: "haz-penalty-badge", pillsId: "haz-cycle-pills",
        svgId: "haz-pipeline-svg", calloutId: "haz-step-callout", matrixId: "haz-matrix",
        signalsId: "haz-signals", extraId: "haz-extra-card", prevId: "haz-prev",
        nextId: "haz-next", playId: "haz-play", resetId: "haz-reset",
        onSelect(item) {
          const f = document.getElementById("haz-archify-frame");
          const lbl = document.getElementById("haz-archify-label");
          const lnk = document.getElementById("haz-archify-link");
          if (f && item.archifySrc && f.getAttribute("src") !== item.archifySrc) {
            f.setAttribute("src", item.archifySrc);
          }
          if (lbl && item.archifySrc) lbl.textContent = item.archifySrc;
          if (lnk && item.archifySrc) lnk.href = item.archifySrc;
        },
      });
      initRstFsm();
      initHltFsm();
    },
  };
})();

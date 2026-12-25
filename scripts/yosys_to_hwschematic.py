#!/usr/bin/env python3
"""Convert Yosys JSON netlists (or VHDL structural sources) into d3-hwschematic ELK JSON.

Compatible with d3-hwschematic@0.1.6:
  - Every LNode has id (str), hwMeta ({name, cls, ...}), properties, ports, and
    either children/edges (expanded) or _children/_edges (collapsed by default).
  - hwMeta.bodyText is ALWAYS a list of strings (never a plain string).
  - Every LPort has id (str), direction ("INPUT"|"OUTPUT"), hwMeta.name, and
    properties ({side: "WEST"|"EAST"|"NORTH"|"SOUTH", index: int}).
  - Root node carries hwMeta.maxId >= maximum numeric ID allocated in the tree.
  - External module ports are represented as child LNodes with isExternalPort=true
    (module input -> OUTPUT port on EAST; module output -> INPUT port on WEST).
  - Edges inside an LNode only reference ports of that LNode or its direct children.

Usage:
  # Convert synthesized Yosys JSON netlists (CI / GitHub Actions):
  python3 scripts/yosys_to_hwschematic.py \
      --yosys-dir build/yosys --out-dir _site/data/schematics \
      --manifest _site/data/manifest.json --src-dir src

  # Generate structural preview schematics directly from src/*.vhd (local dev):
  python3 scripts/yosys_to_hwschematic.py \
      --preview-vhdl src --out-dir site/data/schematics \
      --manifest site/data/manifest.json
"""

from __future__ import annotations

import argparse
import json
import os
import re
from collections import Counter, defaultdict
from pathlib import Path
from typing import Any

# ---------------------------------------------------------------------------
# Catalog of all 24 VHDL entities in this processor
# ---------------------------------------------------------------------------
UNIT_CATALOG: list[dict[str, str]] = [
    # Top level
    {
        "id": "processor",
        "title": "processor (Top Level)",
        "category": "top",
        "vhdlFile": "src/processor.vhd",
        "stage": "TOP",
        "description": "6-stage pipelined Von-Neumann processor connecting all stages, registers, hazard/forwarding/interrupt/FSM units, with memory & register_file blackboxed.",
    },
    # 6 pipeline stages
    {
        "id": "fetch_stage",
        "title": "fetch_stage",
        "category": "stages",
        "vhdlFile": "src/fetch_stage.vhd",
        "stage": "F1/F2",
        "description": "Two-cycle Fetch front end (F1 PC & Mem MUXes with rst_eff guard; F2 Imm32 DEMUX, HWINT injection, SWAP->MOVS, IF/ID flush).",
    },
    {
        "id": "decode_stage",
        "title": "decode_stage",
        "category": "stages",
        "vhdlFile": "src/decode_stage.vhd",
        "stage": "ID",
        "description": "Instruction field slicing, HWINT detection, early unconditional jump/call gating, IF/ID enable, and 3-bit M-code packing.",
    },
    {
        "id": "execute1_stage",
        "title": "execute1_stage",
        "category": "stages",
        "vhdlFile": "src/execute1_stage.vhd",
        "stage": "EX1",
        "description": "Forwarding MUXes A/B, 3-way Port B priority MUX (IN.PORT > Imm32 > FwdB), ALU & CCR_REG instances, and OUT.PORT register.",
    },
    {
        "id": "execute2_stage",
        "title": "execute2_stage",
        "category": "stages",
        "vhdlFile": "src/execute2_stage.vhd",
        "stage": "EX2",
        "description": "Conditional branch resolution (JZ/JN/JC), shared 12-bit EA / saved-PC adder, and RTI flag derivation.",
    },
    {
        "id": "memory_stage",
        "title": "memory_stage",
        "category": "stages",
        "vhdlFile": "src/memory_stage.vhd",
        "stage": "MEM",
        "description": "3-bit M-code decoder, sp_unit instance, SP vs EA address MUX, and StoreData/CCR packing.",
    },
    {
        "id": "writeback_stage",
        "title": "writeback_stage",
        "category": "stages",
        "vhdlFile": "src/writeback_stage.vhd",
        "stage": "WB",
        "description": "MemToReg writeback MUX, RTI flag slice [31:29], and return PC slice [11:0].",
    },
    # 6 pipeline registers
    {
        "id": "pc_f2_reg",
        "title": "pc_f2_reg",
        "category": "registers",
        "vhdlFile": "src/pipeline_regs.vhd",
        "stage": "F1→F2",
        "description": "13-bit F1/F2 register: 12-bit PC_F2 (enabled) + 1-bit f2_flush (presets to '1' on rst_eff).",
    },
    {
        "id": "if_id_reg",
        "title": "if_id_reg",
        "category": "registers",
        "vhdlFile": "src/pipeline_regs.vhd",
        "stage": "F2→ID",
        "description": "44-bit IF/ID register: 32-bit instruction word + 12-bit PC (enabled by HLT_EN & ~Stall_ID).",
    },
    {
        "id": "id_ex1_reg",
        "title": "id_ex1_reg",
        "category": "registers",
        "vhdlFile": "src/pipeline_regs.vhd",
        "stage": "ID→EX1",
        "description": "ID/EX1 pipeline register carrying operands, 12-bit imm/PC, A/B/D/func, HWINT, and control bundles (flush zeroes controls + HWINT).",
    },
    {
        "id": "ex1_ex2_reg",
        "title": "ex1_ex2_reg",
        "category": "registers",
        "vhdlFile": "src/pipeline_regs.vhd",
        "stage": "EX1→EX2",
        "description": "EX1/EX2 pipeline register carrying calc_value, 12-bit base/imm/PC, D/func, HWINT, and control bundles.",
    },
    {
        "id": "ex2_mem_reg",
        "title": "ex2_mem_reg",
        "category": "registers",
        "vhdlFile": "src/pipeline_regs.vhd",
        "stage": "EX2→MEM",
        "description": "EX2/MEM pipeline register carrying calc_value, calc_addr, CCR, D, func0, HWINT, M-code, and WB bundle.",
    },
    {
        "id": "mem_wb_reg",
        "title": "mem_wb_reg",
        "category": "registers",
        "vhdlFile": "src/pipeline_regs.vhd",
        "stage": "MEM→WB",
        "description": "40-bit MEM/WB pipeline register (always enabled for lockstep with synchronous M10K Mem.ReadData).",
    },
    # 11 core & control units
    {
        "id": "alu",
        "title": "alu",
        "category": "units",
        "vhdlFile": "src/alu.vhd",
        "stage": "EX1",
        "description": "32-bit ALU driven by FUNC[2:0]: shared 33-bit add/sub/inc adder, reversible 5-stage barrel shifter, AND/NOT/PASS-B.",
    },
    {
        "id": "control_unit",
        "title": "control_unit",
        "category": "units",
        "vhdlFile": "src/control_unit.vhd",
        "stage": "ID",
        "description": "Combinational decoder generating class flags, ReadA/ReadB, ALU/CCR/MEM/stack/branch/interrupt controls.",
    },
    {
        "id": "forwarding_unit",
        "title": "forwarding_unit",
        "category": "units",
        "vhdlFile": "src/forwarding_unit.vhd",
        "stage": "EX1",
        "description": "EX1/EX2 > EX2/MEM > MEM/WB forwarding priority with MemToReg load guard and MOVS EX1/EX2 mask.",
    },
    {
        "id": "hazard_detection_unit",
        "title": "hazard_detection_unit",
        "category": "units",
        "vhdlFile": "src/hazard_detection_unit.vhd",
        "stage": "ID",
        "description": "3-stage Load-Use detection, W8_IMM32 wait, SWAP refetch, RET/RTI in-pipe squash, and stage flush matrix.",
    },
    {
        "id": "hlt_fsm",
        "title": "hlt_fsm",
        "category": "units",
        "vhdlFile": "src/hlt_fsm.vhd",
        "stage": "ID",
        "description": "1-FF Mealy HLT controller: freezes PC & IF/ID on non-speculative HLT until rst_eff.",
    },
    {
        "id": "int_unit",
        "title": "int_unit",
        "category": "units",
        "vhdlFile": "src/int_unit.vhd",
        "stage": "F1/F2",
        "description": "HWINT PENDING FF, clean-boundary injection guard, vector lookup (M[1/2/3]), and MemoryOP retry.",
    },
    {
        "id": "rst_fsm",
        "title": "rst_fsm",
        "category": "units",
        "vhdlFile": "src/rst_fsm.vhd",
        "stage": "CTRL",
        "description": "3-state Moore FSM (Wait_M0 -> Load_PC -> RUN) stretching async active-low rst for 2-edge M10K reset.",
    },
    {
        "id": "sp_unit",
        "title": "sp_unit",
        "category": "units",
        "vhdlFile": "src/sp_unit.vhd",
        "stage": "MEM",
        "description": "12-bit Stack Pointer (init 4095) with shared add/sub for pre-increment POP/RET/RTI and post-decrement PUSH/CALL/INT.",
    },
    {
        "id": "ccr_reg",
        "title": "ccr_reg",
        "category": "units",
        "vhdlFile": "src/ccr_reg.vhd",
        "stage": "EX1/EX2",
        "description": "3-bit condition code register {C, N, Z} with ALU/SETC updates, EX2 branch clearing, and RTI restore.",
    },
    {
        "id": "register_file",
        "title": "register_file",
        "category": "units",
        "vhdlFile": "src/register_file.vhd",
        "stage": "ID/WB",
        "description": "8x32-bit GPR file: falling_edge(clk) write (1st half WB) + combinational read (2nd half ID), async active-low rst.",
    },
    {
        "id": "memory",
        "title": "memory",
        "category": "units",
        "vhdlFile": "src/memory.vhd",
        "stage": "F1/MEM",
        "description": "4096x32-bit unified Von-Neumann synchronous M10K RAM (1-cycle sync read/write; TEXTIO init stripped for synthesis).",
    },
]

UNIT_BY_ID = {u["id"]: u for u in UNIT_CATALOG}

BLACKBOX_DESCRIPTIONS: dict[str, list[str]] = {
    "memory": ["4096 x 32-bit", "Sync Von-Neumann RAM", "(M10K blackbox)"],
    "register_file": ["8 x 32-bit GPRs", "Falling-edge write", "(blackbox)"],
}

# Yosys primitive cell type -> (d3-hwschematic Operator name, port-side hints)
OPERATOR_MAP: dict[str, str] = {
    "$and": "AND",
    "$_AND_": "AND",
    "$logic_and": "AND",
    "$reduce_and": "AND",
    "$nand": "NAND",
    "$_NAND_": "NAND",
    "$or": "OR",
    "$_OR_": "OR",
    "$logic_or": "OR",
    "$reduce_or": "OR",
    "$reduce_bool": "OR",
    "$nor": "NOR",
    "$_NOR_": "NOR",
    "$xor": "XOR",
    "$_XOR_": "XOR",
    "$reduce_xor": "XOR",
    "$xnor": "NXOR",
    "$_XNOR_": "NXOR",
    "$reduce_xnor": "NXOR",
    "$not": "NOT",
    "$_NOT_": "NOT",
    "$logic_not": "NOT",
    "$add": "ADD",
    "$sub": "SUB",
    "$eq": "EQ",
    "$eqx": "EQ",
    "$ne": "NE",
    "$nex": "NE",
    "$lt": "LT",
    "$le": "LE",
    "$ge": "GE",
    "$gt": "GT",
    "$mul": "MUL",
    "$div": "DIV",
    "$mux": "MUX",
    "$_MUX_": "MUX",
}

REGISTER_TYPES = {
    "$dff", "$dffe", "$adff", "$adffe", "$sdff", "$sdffe", "$sdffce",
    "$dffsr", "$dffsre", "$aldff", "$aldffe", "$dlatch", "$adlatch", "$dlatchsr",
    "$_DFF_P_", "$_DFF_N_", "$_DFFE_PP_", "$_DFFE_PN_", "$_DFFE_NP_", "$_DFFE_NN_",
    "$_DFF_PP0_", "$_DFF_PP1_", "$_DFF_PN0_", "$_DFF_PN1_",
    "$_SDFF_PP0_", "$_SDFF_PP1_", "$_SDFF_PN0_", "$_SDFF_PN1_",
}

MEMORY_TYPES = {"$mem", "$mem_v2", "$memrd", "$memrd_v2", "$memwr", "$memwr_v2", "$meminit", "$meminit_v2"}


class IdGen:
    """Global monotonically increasing numeric string ID allocator."""

    def __init__(self) -> None:
        self._n = 0

    def next(self) -> str:
        val = self._n
        self._n += 1
        return str(val)

    @property
    def max_id(self) -> int:
        return self._n


def _base_node_props(is_root: bool = False) -> dict[str, Any]:
    props: dict[str, Any] = {
        "org.eclipse.elk.portConstraints": "FIXED_ORDER",
        "org.eclipse.elk.layered.mergeEdges": 1,
    }
    if is_root:
        props["algorithm"] = "layered"
        props["org.eclipse.elk.direction"] = "RIGHT"
    return props


def _clean_name(raw: str) -> str:
    """Strip Yosys escaped/auto prefixes for clean display."""
    if not raw:
        return ""
    if raw.startswith("\\"):
        raw = raw[1:]
    if raw.startswith("$auto$"):
        parts = raw.split("$")
        return parts[-1][:24] if parts else "auto"
    if len(raw) > 40:
        return raw[:37] + "..."
    return raw


def _is_attr_true(attrs: dict[str, Any] | None, key: str) -> bool:
    if not attrs or key not in attrs:
        return False
    val = attrs[key]
    if isinstance(val, int):
        return val != 0
    if isinstance(val, str):
        return "1" in val
    return bool(val)


def _format_const(bits: tuple[Any, ...]) -> str:
    """Format a tuple of constant Yosys bit chars ('0','1','x','z') nicely."""
    s = "".join(str(b) for b in reversed(bits))  # MSB first
    w = len(s)
    if w == 1:
        return f"'{s}'"
    if all(c in "01" for c in s):
        val = int(s, 2)
        if w <= 4:
            return f"{w}'b{s}"
        hex_digits = (w + 3) // 4
        return f"{w}'h{val:0{hex_digits}X}"
    return f"{w}'b{s[:8]}" + ("..." if w > 8 else "")


def _port_side_for_cell(cell_type: str, port_name: str, direction: str) -> str:
    if cell_type in OPERATOR_MAP and OPERATOR_MAP[cell_type] == "MUX":
        if port_name == "S":
            return "NORTH"
    if direction == "output":
        return "EAST"
    return "WEST"


def _friendly_cell_title(cell_type: str, cell_name: str) -> tuple[str, str, str, list[str] | None]:
    """Return (display_name, cls, css_class, body_text_lines)."""
    if cell_type in OPERATOR_MAP:
        return OPERATOR_MAP[cell_type], "Operator", "", None
    if cell_type in REGISTER_TYPES:
        short = cell_type.lstrip("$").upper()
        label = _clean_name(cell_name)
        return label if label and not label.startswith("$") else short, "Register", "node-register", [short]
    if cell_type in MEMORY_TYPES:
        return _clean_name(cell_name) or "MEM", "Memory", "node-memory", [cell_type.lstrip("$").upper()]
    if cell_type == "$pmux":
        return "PMUX", "Mux", "node-logic", ["multi-way mux"]
    if cell_type in {"$shl", "$sshl"}:
        return "SHL", "Logic", "node-logic", ["<<"]
    if cell_type in {"$shr", "$sshr"}:
        return "SHR", "Logic", "node-logic", [">>"]
    if cell_type.startswith("$"):
        short = cell_type.lstrip("$").upper()
        return short, "Logic", "node-logic", None
    # User/submodule type handled separately by caller
    return _clean_name(cell_name) or cell_type, cell_type, "node-submodule", None


# ---------------------------------------------------------------------------
# Mode 1: Yosys JSON -> d3-hwschematic ELK JSON
# ---------------------------------------------------------------------------
def _find_top_module_name(modules: dict[str, Any], preferred: str) -> str:
    if preferred in modules:
        return preferred
    for mname in modules:
        if mname.lstrip("\\").lower() == preferred.lower():
            return mname
    for mname, mdef in modules.items():
        if _is_attr_true(mdef.get("attributes"), "top"):
            return mname
    return next(iter(modules.keys()))


def _build_net_name_map(module_def: dict[str, Any]) -> dict[int, tuple[str, int, int]]:
    """Map integer net bit ID -> (signal_name, width, bit_index)."""
    result: dict[int, tuple[str, int, int]] = {}
    netnames = module_def.get("netnames", {})
    # Process visible names after hidden names so visible names win
    items = sorted(netnames.items(), key=lambda kv: 0 if kv[1].get("hide_name", 0) else 1)
    for raw_name, ndef in items:
        bits = ndef.get("bits", [])
        clean = _clean_name(raw_name)
        if not clean:
            continue
        width = len(bits)
        for idx, b in enumerate(bits):
            if isinstance(b, int):
                result[b] = (clean, width, idx)
    return result


def _bus_label(bits: list[Any], net_names: dict[int, tuple[str, int, int]]) -> str:
    int_bits = [b for b in bits if isinstance(b, int)]
    if not int_bits:
        return _format_const(tuple(bits))
    info = net_names.get(int_bits[0])
    if not info:
        return f"net_{int_bits[0]}" + (f"[{len(int_bits)-1}:0]" if len(int_bits) > 1 else "")
    name, full_w, _ = info
    if len(int_bits) == 1:
        if full_w == 1:
            return name
        return f"{name}[{info[2]}]"
    # Check if all bits belong to same signal
    same = all(b in net_names and net_names[b][0] == name for b in int_bits)
    if same:
        return f"{name}[{len(int_bits)-1}:0]" if len(int_bits) == full_w else f"{name}({len(int_bits)}b)"
    return f"bus[{len(int_bits)-1}:0]"


def _is_blackbox_module(mod_def: dict[str, Any]) -> bool:
    if _is_attr_true(mod_def.get("attributes"), "blackbox"):
        return True
    cells = mod_def.get("cells", {})
    return len(cells) == 0


def _convert_yosys_module(
    mod_name: str,
    modules: dict[str, Any],
    ids: IdGen,
    inst_name: str | None = None,
    is_root: bool = False,
    depth: int = 0,
    ancestors: frozenset[str] = frozenset(),
    stats_out: dict[str, Any] | None = None,
) -> dict[str, Any]:
    mod_def = modules[mod_name]
    mod_ports = mod_def.get("ports", {})
    mod_cells = mod_def.get("cells", {})
    net_names = _build_net_name_map(mod_def)

    node_id = ids.next()
    display_mod = _clean_name(mod_name)
    display_inst = _clean_name(inst_name) if inst_name else display_mod

    node_ports: list[dict[str, Any]] = []
    children: list[dict[str, Any]] = []
    edges: list[dict[str, Any]] = []

    # Map integer net bit -> list of (node_id, port_id, is_driver_output)
    bit_drivers: dict[int, list[tuple[str, str]]] = defaultdict(list)
    bit_sinks: dict[int, list[tuple[str, str]]] = defaultdict(list)

    # Track node/port metadata for bus edge grouping
    port_bit_map: dict[tuple[str, str], list[Any]] = {}

    # 1) Create module boundary ports (or external-port LNodes at root)
    in_idx = 0
    out_idx = 0
    sorted_mod_ports = sorted(mod_ports.items(), key=lambda kv: (kv[1].get("direction", "input"), kv[0]))

    for raw_pname, pdef in sorted_mod_ports:
        pname = _clean_name(raw_pname)
        direction = pdef.get("direction", "input")
        bits = pdef.get("bits", [])
        width = len(bits)
        label = f"{pname}[{width-1}:0]" if width > 1 else pname

        if is_root:
            # Root ports are child LNodes with isExternalPort=True
            ext_id = ids.next()
            ep_id = ids.next()
            if direction == "input":
                ep_dir = "OUTPUT"
                ep_side = "EAST"
                css_cls = "ext-port-in"
                for b in bits:
                    if isinstance(b, int):
                        bit_drivers[b].append((ext_id, ep_id))
            else:
                ep_dir = "INPUT"
                ep_side = "WEST"
                css_cls = "ext-port-out"
                for b in bits:
                    if isinstance(b, int):
                        bit_sinks[b].append((ext_id, ep_id))
            port_bit_map[(ext_id, ep_id)] = bits
            children.append(
                {
                    "id": ext_id,
                    "hwMeta": {
                        "name": label,
                        "cls": "ExternalPort",
                        "isExternalPort": True,
                        "cssClass": css_cls,
                    },
                    "properties": _base_node_props(),
                    "ports": [
                        {
                            "id": ep_id,
                            "direction": ep_dir,
                            "hwMeta": {"name": label},
                            "properties": {"side": ep_side, "index": 0},
                        }
                    ],
                }
            )
        else:
            # Inside a submodule: boundary input port drives internal nets; output receives them
            pid = ids.next()
            if direction == "input":
                side = "WEST"
                pdir = "INPUT"
                idx = in_idx
                in_idx += 1
                for b in bits:
                    if isinstance(b, int):
                        bit_drivers[b].append((node_id, pid))
            else:
                side = "EAST"
                pdir = "OUTPUT"
                idx = out_idx
                out_idx += 1
                for b in bits:
                    if isinstance(b, int):
                        bit_sinks[b].append((node_id, pid))
            port_bit_map[(node_id, pid)] = bits
            node_ports.append(
                {
                    "id": pid,
                    "direction": pdir,
                    "hwMeta": {"name": label},
                    "properties": {"side": side, "index": idx},
                }
            )

    # 2) Build child nodes for every cell in the module
    cell_counter: Counter[str] = Counter()
    submodule_list: list[str] = []
    blackbox_list: list[str] = []
    const_nodes: dict[str, tuple[str, str]] = {}

    def get_const_port(bits_tuple: tuple[Any, ...]) -> tuple[str, str]:
        label = _format_const(bits_tuple)
        if label not in const_nodes:
            cid = ids.next()
            cpid = ids.next()
            children.append(
                {
                    "id": cid,
                    "hwMeta": {
                        "name": label,
                        "cls": "Constant",
                        "cssClass": "node-const",
                    },
                    "properties": _base_node_props(),
                    "ports": [
                        {
                            "id": cpid,
                            "direction": "OUTPUT",
                            "hwMeta": {"name": label},
                            "properties": {"side": "EAST", "index": 0},
                        }
                    ],
                }
            )
            const_nodes[label] = (cid, cpid)
        return const_nodes[label]

    for raw_cname, cdef in sorted(mod_cells.items()):
        ctype = cdef.get("type", "")
        cname = _clean_name(raw_cname)
        pdirs = cdef.get("port_directions", {})
        conns = cdef.get("connections", {})
        cell_counter[ctype.lstrip("$\\")] += 1

        is_known_mod = ctype in modules and ctype not in ancestors and depth < 4
        if is_known_mod:
            sub_def = modules[ctype]
            sub_clean = _clean_name(ctype)
            if _is_blackbox_module(sub_def):
                blackbox_list.append(sub_clean)
                css_cls = (
                    "node-memory" if sub_clean == "memory"
                    else "node-regfile" if sub_clean == "register_file"
                    else "node-blackbox"
                )
                body = BLACKBOX_DESCRIPTIONS.get(sub_clean, ["Blackbox module", sub_clean])
                child = {
                    "id": ids.next(),
                    "hwMeta": {
                        "name": f"{cname} : {sub_clean}" if cname != sub_clean else sub_clean,
                        "cls": sub_clean,
                        "cssClass": css_cls,
                        "bodyText": list(body),
                        "unitRef": sub_clean if sub_clean in UNIT_BY_ID else None,
                    },
                    "properties": _base_node_props(),
                    "ports": [],
                }
                # Clean None optional field
                if child["hwMeta"]["unitRef"] is None:
                    del child["hwMeta"]["unitRef"]
            else:
                submodule_list.append(sub_clean)
                # Recursively convert submodule collapsed by default (_children / _edges)
                expanded_sub = _convert_yosys_module(
                    ctype,
                    modules,
                    ids,
                    inst_name=f"{cname} : {sub_clean}" if cname != sub_clean else sub_clean,
                    is_root=False,
                    depth=depth + 1,
                    ancestors=ancestors | {mod_name},
                )
                expanded_sub["hwMeta"]["cssClass"] = "node-submodule"
                if sub_clean in UNIT_BY_ID:
                    expanded_sub["hwMeta"]["unitRef"] = sub_clean
                # Collapse children/edges into _children/_edges
                sub_children = expanded_sub.pop("children", [])
                sub_edges = expanded_sub.pop("edges", [])
                if sub_children:
                    expanded_sub["_children"] = sub_children
                    expanded_sub["_edges"] = sub_edges
                child = expanded_sub
                # Reuse existing port IDs created by _convert_yosys_module
                sub_port_lookup = {}
                for sp in child["ports"]:
                    base_pname = sp["hwMeta"]["name"].split("[")[0]
                    sub_port_lookup[base_pname] = sp
                for raw_pname, bits in conns.items():
                    pn = _clean_name(raw_pname)
                    sp = sub_port_lookup.get(pn)
                    if not sp:
                        continue
                    sp_id = sp["id"]
                    pdir = pdirs.get(raw_pname, "input" if sp["direction"] == "INPUT" else "output")
                    port_bit_map[(child["id"], sp_id)] = bits
                    if pdir == "output":
                        for b in bits:
                            if isinstance(b, int):
                                bit_drivers[b].append((child["id"], sp_id))
                    else:
                        if bits and all(not isinstance(b, int) for b in bits):
                            c_nid, c_pid = get_const_port(tuple(bits))
                            edges.append(
                                {
                                    "id": ids.next(),
                                    "source": c_nid,
                                    "sourcePort": c_pid,
                                    "target": child["id"],
                                    "targetPort": sp_id,
                                    "hwMeta": {"name": _format_const(tuple(bits))},
                                }
                            )
                        else:
                            for b in bits:
                                if isinstance(b, int):
                                    bit_sinks[b].append((child["id"], sp_id))
                children.append(child)
                continue
        else:
            disp_name, cls, css_cls, body_lines = _friendly_cell_title(ctype, cname)
            hw_meta: dict[str, Any] = {"name": disp_name, "cls": cls}
            if css_cls:
                hw_meta["cssClass"] = css_cls
            if body_lines:
                hw_meta["bodyText"] = body_lines
            child = {
                "id": ids.next(),
                "hwMeta": hw_meta,
                "properties": _base_node_props(),
                "ports": [],
            }

        # Populate ports on primitive / blackbox child node
        side_counts: Counter[str] = Counter()
        for raw_pname, bits in sorted(conns.items()):
            pn = _clean_name(raw_pname)
            pdir = pdirs.get(raw_pname, "input")
            direction = "OUTPUT" if pdir == "output" else "INPUT"
            side = _port_side_for_cell(ctype, pn, pdir)
            idx = side_counts[side]
            side_counts[side] += 1
            pid = ids.next()
            width = len(bits)
            plabel = f"{pn}[{width-1}:0]" if (width > 1 and child["hwMeta"]["cls"] != "Operator") else pn
            child["ports"].append(
                {
                    "id": pid,
                    "direction": direction,
                    "hwMeta": {"name": plabel},
                    "properties": {"side": side, "index": idx},
                }
            )
            port_bit_map[(child["id"], pid)] = bits
            if pdir == "output":
                for b in bits:
                    if isinstance(b, int):
                        bit_drivers[b].append((child["id"], pid))
            else:
                if bits and all(not isinstance(b, int) for b in bits):
                    c_nid, c_pid = get_const_port(tuple(bits))
                    edges.append(
                        {
                            "id": ids.next(),
                            "source": c_nid,
                            "sourcePort": c_pid,
                            "target": child["id"],
                            "targetPort": pid,
                            "hwMeta": {"name": _format_const(tuple(bits))},
                        }
                    )
                else:
                    for b in bits:
                        if isinstance(b, int):
                            bit_sinks[b].append((child["id"], pid))

        children.append(child)

    # 3) Group bit-level connections into bus/signal hyperedges or simple edges
    # Key: (src_node, src_port, dst_node, dst_port) -> list of bit IDs
    conn_bits: dict[tuple[str, str, str, str], list[int]] = defaultdict(list)
    for b, drivers in bit_drivers.items():
        sinks = bit_sinks.get(b, [])
        if not sinks:
            continue
        for src in drivers:
            for dst in sinks:
                if src == dst:
                    continue
                conn_bits[(src[0], src[1], dst[0], dst[1])].append(b)

    # Group by driver (src_node, src_port) and edge label so fanout shares hyperedges
    by_driver_label: dict[tuple[str, str, str], list[tuple[str, str]]] = defaultdict(list)
    for (sn, sp, dn, dp), bits in sorted(conn_bits.items()):
        unique_bits = list(dict.fromkeys(bits))
        label = _bus_label(unique_bits, net_names)
        by_driver_label[(sn, sp, label)].append((dn, dp))

    for (sn, sp, label), targets in by_driver_label.items():
        unique_targets = list(dict.fromkeys(targets))
        if len(unique_targets) == 1:
            dn, dp = unique_targets[0]
            edges.append(
                {
                    "id": ids.next(),
                    "source": sn,
                    "sourcePort": sp,
                    "target": dn,
                    "targetPort": dp,
                    "hwMeta": {"name": label},
                }
            )
        else:
            edges.append(
                {
                    "id": ids.next(),
                    "sources": [[sn, sp]],
                    "targets": [[dn, dp] for dn, dp in unique_targets],
                    "hwMeta": {"name": label},
                }
            )

    result: dict[str, Any] = {
        "id": node_id,
        "hwMeta": {
            "name": display_inst,
            "cls": display_mod,
        },
        "properties": _base_node_props(is_root=is_root),
        "ports": node_ports,
        "children": children,
        "edges": edges,
    }
    if is_root:
        result["hwMeta"]["maxId"] = ids.max_id

    if stats_out is not None:
        stats_out.update(
            {
                "ports": len(mod_ports),
                "cells": len(mod_cells),
                "nets": len(bit_drivers),
                "edges": len(edges),
                "submodules": sorted(set(submodule_list)),
                "blackboxes": sorted(set(blackbox_list)),
                "cellBreakdown": dict(cell_counter.most_common(12)),
            }
        )
    return result


def convert_yosys_json(yosys_json: dict[str, Any], preferred_top: str) -> tuple[dict[str, Any], dict[str, Any]]:
    modules = yosys_json.get("modules", {})
    if not modules:
        raise ValueError(f"No modules found in Yosys JSON for {preferred_top}")
    top_name = _find_top_module_name(modules, preferred_top)
    ids = IdGen()
    stats: dict[str, Any] = {}
    graph = _convert_yosys_module(top_name, modules, ids, is_root=True, stats_out=stats)
    # Guarantee maxId covers every allocated id
    graph["hwMeta"]["maxId"] = ids.max_id
    return graph, stats


# ---------------------------------------------------------------------------
# Mode 2: VHDL Structural Preview Parser (for immediate local site testing)
# ---------------------------------------------------------------------------
def _strip_vhdl_comments(text: str) -> str:
    return re.sub(r"--[^\n]*", "", text)


def _port_width_from_type(type_str: str) -> int:
    m = re.search(r"\(\s*(\d+)\s+downto\s+(\d+)\s*\)", type_str, re.IGNORECASE)
    if m:
        return abs(int(m.group(1)) - int(m.group(2))) + 1
    m = re.search(r"\(\s*(\d+)\s+to\s+(\d+)\s*\)", type_str, re.IGNORECASE)
    if m:
        return abs(int(m.group(2)) - int(m.group(1))) + 1
    return 1


def _parse_port_block(port_text: str) -> list[dict[str, Any]]:
    ports: list[dict[str, Any]] = []
    for entry in port_text.split(";"):
        entry = entry.strip()
        if not entry or ":" not in entry:
            continue
        names_part, rest = entry.split(":", 1)
        m = re.match(r"\s*(in|out|inout|buffer)\s+(.*)", rest, re.IGNORECASE | re.DOTALL)
        if not m:
            continue
        dir_kw = m.group(1).lower()
        type_str = " ".join(m.group(2).split())
        width = _port_width_from_type(type_str)
        direction = "input" if dir_kw == "in" else "output"
        for name in names_part.split(","):
            n = name.strip()
            if n:
                ports.append({"name": n, "direction": direction, "width": width, "type": type_str})
    return ports


def _extract_balanced_parens(text: str, open_idx: int) -> tuple[str, int]:
    depth = 0
    for i in range(open_idx, len(text)):
        ch = text[i]
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
            if depth == 0:
                return text[open_idx + 1 : i], i
    return text[open_idx + 1 :], len(text) - 1


def parse_vhdl_entities(src_dir: Path) -> dict[str, dict[str, Any]]:
    """Parse all entity declarations and structural component instances from src/*.vhd."""
    entities: dict[str, dict[str, Any]] = {}
    file_texts: dict[str, str] = {}
    for p in sorted(src_dir.glob("*.vhd")):
        file_texts[p.name] = _strip_vhdl_comments(p.read_text(encoding="utf-8", errors="ignore"))

    # Pass 1: entities
    ent_re = re.compile(r"\bentity\s+(\w+)\s+is\b(.*?)\bend\s+(?:entity\s+)?\1\s*;", re.IGNORECASE | re.DOTALL)
    for fname, text in file_texts.items():
        for m in ent_re.finditer(text):
            ename = m.group(1).lower()
            body = m.group(2)
            ports: list[dict[str, Any]] = []
            pm = re.search(r"\bport\s*\(", body, re.IGNORECASE)
            if pm:
                pbody, _ = _extract_balanced_parens(body, pm.end() - 1)
                ports = _parse_port_block(pbody)
            entities[ename] = {
                "name": ename,
                "file": f"src/{fname}",
                "ports": ports,
                "instances": [],
            }

    # Pass 2: architectures & component instantiations
    arch_re = re.compile(
        r"\barchitecture\s+\w+\s+of\s+(\w+)\s+is\b(.*?)\bbegin\b(.*?)\bend\s+(?:architecture\s+)?\w*\s*;",
        re.IGNORECASE | re.DOTALL,
    )
    inst_re = re.compile(
        r"\b(\w+)\s*:\s*(?:entity\s+work\.)?(\w+)\s*(?:generic\s+map\s*\((?:[^()]|\([^()]*\))*\)\s*)?port\s+map\s*\(",
        re.IGNORECASE | re.DOTALL,
    )
    for fname, text in file_texts.items():
        for am in arch_re.finditer(text):
            owner = am.group(1).lower()
            if owner not in entities:
                continue
            arch_body = am.group(3)
            for im in inst_re.finditer(arch_body):
                inst_name = im.group(1)
                comp_type = im.group(2).lower()
                if comp_type not in entities:
                    continue
                map_body, _ = _extract_balanced_parens(arch_body, im.end() - 1)
                conns: dict[str, str] = {}
                for assoc in map_body.split(","):
                    if "=>" not in assoc:
                        continue
                    lhs, rhs = assoc.split("=>", 1)
                    formal = lhs.strip().lower()
                    actual = rhs.strip()
                    if actual.lower() == "open":
                        continue
                    conns[formal] = actual
                entities[owner]["instances"].append(
                    {"instName": inst_name, "compType": comp_type, "portMap": conns}
                )
    return entities


def _build_preview_node(
    ent_name: str,
    entities: dict[str, dict[str, Any]],
    ids: IdGen,
    inst_label: str | None = None,
    is_root: bool = False,
    depth: int = 0,
    ancestors: frozenset[str] = frozenset(),
    stats_out: dict[str, Any] | None = None,
) -> dict[str, Any]:
    ent = entities[ent_name]
    node_id = ids.next()
    meta = UNIT_BY_ID.get(ent_name, {})
    node_ports: list[dict[str, Any]] = []
    children: list[dict[str, Any]] = []
    edges: list[dict[str, Any]] = []

    sig_drivers: dict[str, list[tuple[str, str]]] = defaultdict(list)
    sig_sinks: dict[str, list[tuple[str, str]]] = defaultdict(list)

    in_idx = 0
    out_idx = 0
    for p in ent["ports"]:
        label = f"{p['name']}[{p['width']-1}:0]" if p["width"] > 1 else p["name"]
        sig_key = p["name"].lower()
        if is_root:
            ext_id = ids.next()
            ep_id = ids.next()
            if p["direction"] == "input":
                ep_dir, ep_side, css_cls = "OUTPUT", "EAST", "ext-port-in"
                sig_drivers[sig_key].append((ext_id, ep_id))
            else:
                ep_dir, ep_side, css_cls = "INPUT", "WEST", "ext-port-out"
                sig_sinks[sig_key].append((ext_id, ep_id))
            children.append(
                {
                    "id": ext_id,
                    "hwMeta": {
                        "name": label,
                        "cls": "ExternalPort",
                        "isExternalPort": True,
                        "cssClass": css_cls,
                    },
                    "properties": _base_node_props(),
                    "ports": [
                        {
                            "id": ep_id,
                            "direction": ep_dir,
                            "hwMeta": {"name": label},
                            "properties": {"side": ep_side, "index": 0},
                        }
                    ],
                }
            )
        else:
            pid = ids.next()
            if p["direction"] == "input":
                side, pdir, idx = "WEST", "INPUT", in_idx
                in_idx += 1
                sig_drivers[sig_key].append((node_id, pid))
            else:
                side, pdir, idx = "EAST", "OUTPUT", out_idx
                out_idx += 1
                sig_sinks[sig_key].append((node_id, pid))
            node_ports.append(
                {
                    "id": pid,
                    "direction": pdir,
                    "hwMeta": {"name": label},
                    "properties": {"side": side, "index": idx},
                }
            )

    submodules: list[str] = []
    blackboxes: list[str] = []
    instances = ent["instances"]

    if instances and depth < 2 and ent_name not in ancestors:
        for inst in instances:
            ctype = inst["compType"]
            cname = inst["instName"]
            c_ent = entities[ctype]
            is_bb = is_root and ent_name == "processor" and ctype in BLACKBOX_DESCRIPTIONS

            if is_bb:
                blackboxes.append(ctype)
                css_cls = "node-memory" if ctype == "memory" else "node-regfile"
                child = {
                    "id": ids.next(),
                    "hwMeta": {
                        "name": f"{cname} : {ctype}",
                        "cls": ctype,
                        "cssClass": css_cls,
                        "bodyText": list(BLACKBOX_DESCRIPTIONS[ctype]),
                        "unitRef": ctype,
                    },
                    "properties": _base_node_props(),
                    "ports": [],
                }
                ci = co = 0
                port_map_ids: dict[str, tuple[str, str]] = {}
                for cp in c_ent["ports"]:
                    clabel = f"{cp['name']}[{cp['width']-1}:0]" if cp["width"] > 1 else cp["name"]
                    cpid = ids.next()
                    if cp["direction"] == "input":
                        side, pdir, idx = "WEST", "INPUT", ci
                        ci += 1
                    else:
                        side, pdir, idx = "EAST", "OUTPUT", co
                        co += 1
                    child["ports"].append(
                        {
                            "id": cpid,
                            "direction": pdir,
                            "hwMeta": {"name": clabel},
                            "properties": {"side": side, "index": idx},
                        }
                    )
                    port_map_ids[cp["name"].lower()] = (cpid, cp["direction"])
            else:
                submodules.append(ctype)
                child = _build_preview_node(
                    ctype,
                    entities,
                    ids,
                    inst_label=f"{cname} : {ctype}",
                    is_root=False,
                    depth=depth + 1,
                    ancestors=ancestors | {ent_name},
                )
                child["hwMeta"]["cssClass"] = "node-submodule"
                child["hwMeta"]["unitRef"] = ctype
                sub_c = child.pop("children", [])
                sub_e = child.pop("edges", [])
                if sub_c:
                    child["_children"] = sub_c
                    child["_edges"] = sub_e
                port_map_ids = {}
                for sp in child["ports"]:
                    base = sp["hwMeta"]["name"].split("[")[0].lower()
                    port_map_ids[base] = (sp["id"], "input" if sp["direction"] == "INPUT" else "output")

            for formal, actual in inst["portMap"].items():
                if formal not in port_map_ids:
                    continue
                cpid, cpdir = port_map_ids[formal]
                sig = re.sub(r"\([^)]*\)", "", actual).strip().lower()
                if not sig or sig.startswith("'") or sig.startswith('"'):
                    continue
                if cpdir == "output":
                    sig_drivers[sig].append((child["id"], cpid))
                else:
                    sig_sinks[sig].append((child["id"], cpid))
            children.append(child)
    else:
        # Leaf unit core summary box wired to all external ports
        core_id = ids.next()
        css_cls = (
            "node-memory" if ent_name == "memory"
            else "node-regfile" if ent_name == "register_file"
            else "node-register" if meta.get("category") == "registers"
            else "node-logic"
        )
        desc_lines = [
            f"Entity: {ent_name}",
            f"File: {ent['file']}",
            "Preview block (run GitHub Action",
            "for full GHDL+Yosys gate RTL)",
        ]
        core_ports: list[dict[str, Any]] = []
        ci = co = 0
        for p in ent["ports"]:
            label = f"{p['name']}[{p['width']-1}:0]" if p["width"] > 1 else p["name"]
            cpid = ids.next()
            if p["direction"] == "input":
                core_ports.append(
                    {
                        "id": cpid,
                        "direction": "INPUT",
                        "hwMeta": {"name": label},
                        "properties": {"side": "WEST", "index": ci},
                    }
                )
                ci += 1
                sig_sinks[p["name"].lower()].append((core_id, cpid))
            else:
                core_ports.append(
                    {
                        "id": cpid,
                        "direction": "OUTPUT",
                        "hwMeta": {"name": label},
                        "properties": {"side": "EAST", "index": co},
                    }
                )
                co += 1
                sig_drivers[p["name"].lower()].append((core_id, cpid))
        children.append(
            {
                "id": core_id,
                "hwMeta": {
                    "name": ent_name,
                    "cls": meta.get("category", "unit").upper(),
                    "cssClass": css_cls,
                    "bodyText": desc_lines,
                },
                "properties": _base_node_props(),
                "ports": core_ports,
            }
        )

    for sig, drivers in sorted(sig_drivers.items()):
        sinks = sig_sinks.get(sig, [])
        if not sinks:
            continue
        for sn, sp in drivers:
            unique_targets = list(dict.fromkeys([t for t in sinks if t != (sn, sp)]))
            if not unique_targets:
                continue
            if len(unique_targets) == 1:
                dn, dp = unique_targets[0]
                edges.append(
                    {
                        "id": ids.next(),
                        "source": sn,
                        "sourcePort": sp,
                        "target": dn,
                        "targetPort": dp,
                        "hwMeta": {"name": sig},
                    }
                )
            else:
                edges.append(
                    {
                        "id": ids.next(),
                        "sources": [[sn, sp]],
                        "targets": [[dn, dp] for dn, dp in unique_targets],
                        "hwMeta": {"name": sig},
                    }
                )

    result: dict[str, Any] = {
        "id": node_id,
        "hwMeta": {"name": inst_label or ent_name, "cls": ent_name},
        "properties": _base_node_props(is_root=is_root),
        "ports": node_ports,
        "children": children,
        "edges": edges,
    }
    if is_root:
        result["hwMeta"]["maxId"] = ids.max_id

    if stats_out is not None:
        stats_out.update(
            {
                "ports": len(ent["ports"]),
                "cells": len(instances) if instances else 1,
                "nets": len(sig_drivers),
                "edges": len(edges),
                "submodules": sorted(set(submodules)),
                "blackboxes": sorted(set(blackboxes)),
                "cellBreakdown": {"submodule": len(submodules), "blackbox": len(blackboxes)} if instances else {"preview_block": 1},
            }
        )
    return result


# ---------------------------------------------------------------------------
# Manifest writer & CLI
# ---------------------------------------------------------------------------
def _extract_ports_summary(entities: dict[str, dict[str, Any]], unit_id: str) -> list[dict[str, Any]]:
    ent = entities.get(unit_id)
    if not ent:
        return []
    return [{"name": p["name"], "direction": p["direction"], "width": p["width"]} for p in ent["ports"]]


def _stitch_child_modules(
    raw: dict[str, Any],
    uid: str,
    mod_by_clean: dict[str, dict[str, Any]],
) -> dict[str, Any]:
    """Attach individually synthesized child modules and enforce memory/register_file blackboxes."""
    orig_modules = raw.get("modules", {})
    modules: dict[str, Any] = dict(orig_modules)
    queue: list[str] = list(orig_modules.keys())
    visited: set[str] = set()

    while queue:
        mname = queue.pop(0)
        if mname in visited:
            continue
        visited.add(mname)
        mod_def = modules.get(mname)
        if not isinstance(mod_def, dict):
            continue
        for cdef in mod_def.get("cells", {}).values():
            ctype = cdef.get("type", "")
            if not ctype or ctype.startswith("$"):
                continue
            clean = _clean_name(ctype).lower()
            if clean not in mod_by_clean:
                continue
            if clean in ("memory", "register_file") and uid != clean:
                existing = modules.get(ctype, {})
                ports = existing.get("ports") or mod_by_clean[clean].get("ports", {})
                modules[ctype] = {
                    "attributes": {"blackbox": "00000000000000000000000000000001"},
                    "ports": ports,
                    "cells": {},
                    "netnames": {},
                }
            elif clean != uid:
                existing = modules.get(ctype)
                if existing is None or _is_blackbox_module(existing):
                    child_copy = dict(mod_by_clean[clean])
                    attrs = dict(child_copy.get("attributes") or {})
                    attrs.pop("top", None)
                    child_copy["attributes"] = attrs
                    modules[ctype] = child_copy
                    queue.append(ctype)

    return {"modules": modules}


def run_yosys_mode(yosys_dir: Path, out_dir: Path, manifest_path: Path, src_dir: Path | None) -> None:
    out_dir.mkdir(parents=True, exist_ok=True)
    manifest_path.parent.mkdir(parents=True, exist_ok=True)
    entities = parse_vhdl_entities(src_dir) if (src_dir and src_dir.is_dir()) else {}

    # Pre-load all 24 netlists so hierarchical parents can stitch unbound synthesized children
    raw_by_uid: dict[str, dict[str, Any]] = {}
    mod_by_clean: dict[str, dict[str, Any]] = {}
    for entry in UNIT_CATALOG:
        uid = entry["id"]
        in_path = yosys_dir / f"{uid}.json"
        if not in_path.is_file():
            raise FileNotFoundError(f"Missing Yosys JSON netlist: {in_path}")
        raw = json.loads(in_path.read_text(encoding="utf-8"))
        raw_by_uid[uid] = raw
        mods = raw.get("modules", {})
        if mods:
            top_name = _find_top_module_name(mods, uid)
            mod_by_clean[uid.lower()] = mods[top_name]

    units_meta: list[dict[str, Any]] = []
    for entry in UNIT_CATALOG:
        uid = entry["id"]
        stitched = _stitch_child_modules(raw_by_uid[uid], uid, mod_by_clean)
        graph, stats = convert_yosys_json(stitched, uid)
        out_path = out_dir / f"{uid}.json"
        out_path.write_text(json.dumps(graph, separators=(",", ":")), encoding="utf-8")
        units_meta.append(
            {
                **entry,
                "schematic": f"data/schematics/{uid}.json",
                "stats": stats,
                "ports": _extract_ports_summary(entities, uid),
            }
        )

    manifest = {
        "source": "ghdl-yosys-rtl",
        "sourceLabel": "Synthesized RTL (GHDL + Yosys)",
        "unitCount": len(units_meta),
        "units": units_meta,
    }
    manifest_path.write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    print(f"Converted {len(units_meta)} Yosys netlists -> {out_dir}")


def run_preview_mode(src_dir: Path, out_dir: Path, manifest_path: Path) -> None:
    out_dir.mkdir(parents=True, exist_ok=True)
    manifest_path.parent.mkdir(parents=True, exist_ok=True)
    entities = parse_vhdl_entities(src_dir)

    units_meta: list[dict[str, Any]] = []
    for entry in UNIT_CATALOG:
        uid = entry["id"]
        if uid not in entities:
            raise KeyError(f"Entity '{uid}' not found in {src_dir}")
        ids = IdGen()
        stats: dict[str, Any] = {}
        graph = _build_preview_node(uid, entities, ids, is_root=True, stats_out=stats)
        graph["hwMeta"]["maxId"] = ids.max_id
        out_path = out_dir / f"{uid}.json"
        out_path.write_text(json.dumps(graph, separators=(",", ":")), encoding="utf-8")
        units_meta.append(
            {
                **entry,
                "schematic": f"data/schematics/{uid}.json",
                "stats": stats,
                "ports": _extract_ports_summary(entities, uid),
            }
        )

    manifest = {
        "source": "vhdl-structural-preview",
        "sourceLabel": "Structural Preview (run GitHub Action for gate-level RTL)",
        "unitCount": len(units_meta),
        "units": units_meta,
    }
    manifest_path.write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    print(f"Generated {len(units_meta)} VHDL structural preview schematics -> {out_dir}")


def main() -> int:
    parser = argparse.ArgumentParser(description="Convert Yosys JSON or VHDL sources to d3-hwschematic JSON.")
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--yosys-dir", type=Path, help="Directory of Yosys JSON netlists (<unit>.json).")
    mode.add_argument("--preview-vhdl", type=Path, help="Generate structural previews from VHDL src/ directory.")
    parser.add_argument("--out-dir", type=Path, required=True, help="Output directory for schematic JSON files.")
    parser.add_argument("--manifest", type=Path, required=True, help="Output path for manifest.json.")
    parser.add_argument("--src-dir", type=Path, default=None, help="Optional VHDL src/ dir for port metadata.")
    args = parser.parse_args()

    if args.yosys_dir:
        run_yosys_mode(args.yosys_dir, args.out_dir, args.manifest, args.src_dir)
    else:
        run_preview_mode(args.preview_vhdl, args.out_dir, args.manifest)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

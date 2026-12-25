#!/usr/bin/env bash
set -euo pipefail

# Synthesize every VHDL unit in src/ using GHDL + Yosys (hdlc/ghdl:yosys).
# Writes hierarchical Yosys JSON netlists into build/yosys/<entity>.json.
# Does NOT modify any file under src/.

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

SYNTH_DIR="build/vhdl_synth"
OUT_DIR="build/yosys"

rm -rf "$SYNTH_DIR" "$OUT_DIR"
mkdir -p "$SYNTH_DIR" "$OUT_DIR"

# 1) Synthesis-safe copy of src/memory.vhd (strips std.textio & translate_off/on blocks)
awk '
  BEGIN { skip = 0 }
  /^[ \t]*--[ \t]*synthesis[ \t]+translate_off/ { skip = 1; next }
  /^[ \t]*--[ \t]*synthesis[ \t]+translate_on/  { skip = 0; next }
  skip { next }
  /^[ \t]*use[ \t]+std\.textio\.all;/ { next }
  { print }
' src/memory.vhd > "$SYNTH_DIR/memory.vhd"

synth_unit() {
    local top="$1"
    shift
    local out_json="$OUT_DIR/${top}.json"
    echo "==> Synthesizing ${top} ..."
    yosys -m ghdl -q -p "ghdl --std=08 -Wno-binding $* -e ${top}; prep -top ${top}; opt_clean; write_json ${out_json}"
}

# 2) Hierarchical parent units (unbound components stay unflattened; stitched in yosys_to_hwschematic.py)
synth_unit processor       src/processor.vhd
synth_unit execute1_stage  src/execute1_stage.vhd
synth_unit memory_stage    src/memory_stage.vhd

# 3) Remaining 4 pipeline stages
synth_unit fetch_stage     src/fetch_stage.vhd
synth_unit decode_stage    src/decode_stage.vhd
synth_unit execute2_stage  src/execute2_stage.vhd
synth_unit writeback_stage src/writeback_stage.vhd

# 4) All 6 pipeline registers
for reg in pc_f2_reg if_id_reg id_ex1_reg ex1_ex2_reg ex2_mem_reg mem_wb_reg; do
    synth_unit "$reg" src/pipeline_regs.vhd
done

# 5) All 11 individual units (memory uses synthesis-safe copy with $mem_v2 preserved)
synth_unit alu                   src/alu.vhd
synth_unit ccr_reg               src/ccr_reg.vhd
synth_unit control_unit          src/control_unit.vhd
synth_unit forwarding_unit       src/forwarding_unit.vhd
synth_unit hazard_detection_unit src/hazard_detection_unit.vhd
synth_unit hlt_fsm               src/hlt_fsm.vhd
synth_unit int_unit              src/int_unit.vhd
synth_unit rst_fsm               src/rst_fsm.vhd
synth_unit sp_unit               src/sp_unit.vhd
synth_unit register_file         src/register_file.vhd
synth_unit memory                "$SYNTH_DIR/memory.vhd"

# 7) Verify all 24 JSON files exist and are non-empty
EXPECTED=(
    processor
    fetch_stage decode_stage execute1_stage execute2_stage memory_stage writeback_stage
    pc_f2_reg if_id_reg id_ex1_reg ex1_ex2_reg ex2_mem_reg mem_wb_reg
    alu ccr_reg control_unit forwarding_unit hazard_detection_unit
    hlt_fsm int_unit rst_fsm sp_unit register_file memory
)

echo "=== Synthesis Summary ==="
missing=0
for unit in "${EXPECTED[@]}"; do
    f="$OUT_DIR/${unit}.json"
    if [[ ! -s "$f" ]]; then
        echo "MISSING OR EMPTY: $f" >&2
        missing=$((missing + 1))
    else
        sz=$(wc -c < "$f")
        printf "  OK  %-24s %10s bytes\n" "${unit}.json" "$sz"
    fi
done

if [[ "$missing" -ne 0 ]]; then
    echo "ERROR: ${missing} netlist(s) missing or empty." >&2
    exit 1
fi
echo "All ${#EXPECTED[@]} netlists synthesized successfully."

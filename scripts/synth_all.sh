#!/usr/bin/env bash
set -euo pipefail

# Synthesize every VHDL unit in src/ using GHDL + Yosys (hdlc/ghdl:yosys).
# Writes hierarchical Yosys JSON netlists into build/yosys/<entity>.json.
# Does NOT modify any file under src/.

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

SYNTH_DIR="build/vhdl_synth"
TOP_DIR="build/vhdl_top"
OUT_DIR="build/yosys"

rm -rf "$SYNTH_DIR" "$TOP_DIR" "$OUT_DIR"
mkdir -p "$SYNTH_DIR" "$TOP_DIR" "$OUT_DIR"

# 1) Synthesis-safe copy of src/memory.vhd (strips std.textio & translate_off/on blocks)
awk '
  BEGIN { skip = 0 }
  /--[ \t]*synthesis[ \t]+translate_off/ { skip = 1; next }
  /--[ \t]*synthesis[ \t]+translate_on/  { skip = 0; next }
  skip { next }
  /^[ \t]*use[ \t]+std\.textio\.all;/ { next }
  { print }
' src/memory.vhd > "$SYNTH_DIR/memory.vhd"

# 2) Blackbox stubs for top-level processor (keep 4096x32 memory and 8x32 register_file clean)
cat > "$TOP_DIR/memory_bb.vhd" <<'VHDL'
library ieee;
use ieee.std_logic_1164.all;

entity memory is
    generic(
        INIT_FILE : string := ""
    );
    port(
        clk        : in  std_logic;
        mem_read   : in  std_logic;
        mem_write  : in  std_logic;
        address    : in  std_logic_vector(11 downto 0);
        write_data : in  std_logic_vector(31 downto 0);
        read_data  : out std_logic_vector(31 downto 0)
    );
    attribute blackbox : boolean;
    attribute blackbox of memory : entity is true;
end entity memory;

architecture blackbox of memory is
begin
end architecture blackbox;
VHDL

cat > "$TOP_DIR/register_file_bb.vhd" <<'VHDL'
library ieee;
use ieee.std_logic_1164.all;

entity register_file is
    port(
        clk        : in  std_logic;
        rst        : in  std_logic;
        reg_write  : in  std_logic;
        read_addr1 : in  std_logic_vector(2 downto 0);
        read_addr2 : in  std_logic_vector(2 downto 0);
        write_addr : in  std_logic_vector(2 downto 0);
        write_data : in  std_logic_vector(31 downto 0);
        read_data1 : out std_logic_vector(31 downto 0);
        read_data2 : out std_logic_vector(31 downto 0)
    );
    attribute blackbox : boolean;
    attribute blackbox of register_file : entity is true;
end entity register_file;

architecture blackbox of register_file is
begin
end architecture blackbox;
VHDL

synth_unit() {
    local top="$1"
    shift
    local out_json="$OUT_DIR/${top}.json"
    echo "==> Synthesizing ${top} ..."
    yosys -m ghdl -q -p "ghdl --std=08 $* -e ${top}; prep -top ${top}; opt_clean; write_json ${out_json}"
}

# 3) Top-level processor (hierarchical via prep, NO flatten; memory & register_file blackboxed)
TOP_FILES=(
    src/alu.vhd
    src/ccr_reg.vhd
    src/control_unit.vhd
    src/forwarding_unit.vhd
    src/hazard_detection_unit.vhd
    src/hlt_fsm.vhd
    src/int_unit.vhd
    src/rst_fsm.vhd
    src/sp_unit.vhd
    src/pipeline_regs.vhd
    "$TOP_DIR/memory_bb.vhd"
    "$TOP_DIR/register_file_bb.vhd"
    src/fetch_stage.vhd
    src/decode_stage.vhd
    src/execute1_stage.vhd
    src/execute2_stage.vhd
    src/memory_stage.vhd
    src/writeback_stage.vhd
    src/processor.vhd
)
echo "==> Synthesizing processor ..."
yosys -m ghdl -q -p "ghdl --std=08 ${TOP_FILES[*]} -e processor; blackbox memory register_file; prep -top processor; opt_clean; write_json $OUT_DIR/processor.json"

# 4) All 6 pipeline stages (execute1_stage keeps alu & ccr_reg; memory_stage keeps sp_unit)
synth_unit fetch_stage     src/fetch_stage.vhd
synth_unit decode_stage    src/decode_stage.vhd
synth_unit execute1_stage  src/alu.vhd src/ccr_reg.vhd src/execute1_stage.vhd
synth_unit execute2_stage  src/execute2_stage.vhd
synth_unit memory_stage    src/sp_unit.vhd src/memory_stage.vhd
synth_unit writeback_stage src/writeback_stage.vhd

# 5) All 6 pipeline registers
for reg in pc_f2_reg if_id_reg id_ex1_reg ex1_ex2_reg ex2_mem_reg mem_wb_reg; do
    synth_unit "$reg" src/pipeline_regs.vhd
done

# 6) All 11 individual units (memory uses synthesis-safe copy with $mem_v2 preserved)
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

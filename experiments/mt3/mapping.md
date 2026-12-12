# MT3-001 core mapping reproduction

Run in Bash after the four-bank build in [README.md](README.md).
Use the same RISCue checkout for every configuration. Set out to the
absolute native Linux scratch directory from that build, without spaces.
Use fresh map directories. Configuration 1 uses the unmodified PLAIN
pipeline. Configurations 2 and 3 use the MT2 and MT3 build-local overlays.
Copy each core into its own directory to resolve its own bank include.

```bash
set -eo pipefail
test -d "$out" && test -d .tools/oss-cad-suite/bin
export PATH="$PWD/.tools/oss-cad-suite/bin:$PATH"
for n in 4; do
  for v in 1 2 3; do
    b="$out/b$n/mt3"
    t="$out/map-$n-$v"
    test -d "$b" && test -d experiments/mt2/rtl
    test ! -e "$t"
    mkdir "$t"
    test -d "$t"
    cp experiments/mt2/rtl/{banks,commit}.svh "$t/"
    flags="-DMT2_BANKS=$n -DMT2_ENABLED"
    if test "$v" = 1; then
      cp rtl/riscue_pipeline_core.sv "$t/core.sv"
      flags=""
    else
      cp "$b/mt${v}_core.sv" "$t/core.sv"
    fi
    extra=""
    if test "$v" = 3; then
      cp "$b/banks.svh" experiments/mt3/rtl/*.svh "$t/"
      extra="experiments/mt3/rtl/mt3_scheduler.sv"
    fi
    printf 'strash\nif -K 6\n' > "$t/map.abc"
    files=$(echo rtl/{ft_pkg,riscue_pipeline_pkg,riscue_rvc,riscue_jump_target,riscue_execute,riscue_muldiv}.sv)
    cat > "$t/map.ys" <<EOF
read_slang --no-implicit-memories --best-effort-hierarchy --unroll-limit 16384 --top riscue_pipeline_core -G RF_TMR=0 -G FI_ENABLE=0 -G DEBUG_ENABLE=0 -DRISCUE_PIPELINE_PROTECTION=2 -DRISCUE_ENABLE_COMPRESSED=0 $flags -I$t $files $extra $t/core.sv
hierarchy -check -top riscue_pipeline_core
proc
memory_map
opt_expr
opt_clean
opt_dff
setattr -unset keep
setattr -unset DONT_TOUCH
setattr -mod -unset keep_hierarchy
opt
synth_xilinx -family xc7 -top riscue_pipeline_core -flatten -noiopad -noclkbuf -run begin:map_luts
abc -lut 6 -script $t/map.abc
techmap -map +/xilinx/lut_map.v -map +/xilinx/cells_map.v -D LUT_WIDTH=6
opt_lut_ins -tech xilinx
synth_xilinx -family xc7 -top riscue_pipeline_core -noiopad -noclkbuf -run finalize:edif
check -assert
tee -o $t/stats.json stat -json -top riscue_pipeline_core
EOF
    nice -n 17 timeout 900 yosys -m slang -Q -q -l "$t/yosys.log" -s "$t/map.ys" > "$t/console" 2>&1 || { tail -10 "$t/console"; exit 1; }
    echo "configuration $v"
    grep -A35 '"design":' "$t/stats.json"
  done
done
```

# RISCue MT3 0.1.0-experimental

MT3-001 combines the MT2 register banks with a hardware scheduling decision.
It is a separate RV32IM PLAIN simulation. The base CPU, MT2, production
software scheduler and legacy active_tid interface are unchanged. This is
trusted single-hart machine-mode firmware. There is no PMP, user mode, SMP,
dynamic bank reuse, compressed ISA, debug, redundancy or fault injection.

## What changed

NexRT owns time, waits, priority donation, locks, eligibility and task state.
The hardware owns ordering and bank activation. Reusing MT2's boot code,
private kernel stack, trap path and scoreboard allows a paired comparison.
The overlay checks every text substitution and builds private copies of the
pipeline, bank include and testbench. Missing or ambiguous hooks stop CMake.
Use NXR-MT3-001 in the sibling NexRT tree. Keep the legacy scheduler disabled.

For BANKS=N, bank 0 is the kernel, banks 1 through N−1 are permanent
application contexts in registration order, N is idle and N+1 is fast IRQ.
Each bank has 32 register positions including hardwired x0. The logical
register array at N=32 is 34 × 32 × 32 bits before synthesis. No RAM spill
or thread migration protocol exists. Seed a nonzero 16-byte-aligned SP,
GP and TP before publishing a PC using the MT2 boot interface. GP and TP
may hold zero. No bootstrap updates are legal after launch or while pending.

| Kernel CSR | Operation |
| --- | --- |
| 0x7c7 | Write a seeded slot in bits 4..0 and unsigned effective priority in 12..5. Clear other bits. Zero priority is valid. |
| 0x7c8 | Write ready bits 0..N−2 and rotate in bit 31. Other bits must be zero. Idle must be seeded and all eligible slots must be seeded and configured. |
| 0x7c9 | Read the pending bank ID before returning. No writes. |

Commands retire at writeback. A balanced comparator tree ranks valid entries
by maximum priority, incumbent retention and oldest rank. Nonrotating ties
favor the ready incumbent. Rotation moves the outgoing task behind its peers
even when it just blocked. The rotating cold start moves the first winner
to the back. Idle has no rank. Rank updates commit at ordinary kernel mret.
The result is frozen in the interval between dispatch and that return.
A stackless fast interrupt may interrupt this interval but cannot mutate
kernel state or consume the selection. Bad commands stop the CPU. A killed
retirement cannot update the selector.

The port publishes only changed effective priorities. A ready task making
a pure yield can reuse the previous mask in the fixed profile without sync,
tickless operation or budget monitoring. Other scheduling events rescan the
registry. Correctness relies on all task-state changes going through NexRT.
A priority lock limits the mask to the eligible owner and suppresses rotation.
No profile directly manipulates task descriptors from fast interrupt code.

## Reproduce

Run from the RISCue root in the pinned Ubuntu 24.04 environment. Use native
Linux scratch, Verilator 5.048, Clang/LLD 19.1.1, RV32IM ILP32 GCC multilib,
GNU objcopy and nm, CMake and Ninja. The firmware uses C++20, -O3,
-fvectorize and -fslp-vectorize. RV32IM has no vector extension.
Set NEXRT for another checkout. The RTL tests require the matching port.

```bash
set -eo pipefail
test -d experiments/mt3 && test -d ../rtos/ports/riscue
out=$(mktemp -d)
test -d "$out"
for n in 4 8 16 32; do
  b="$out/b$n"
  cmake -S ../rtos -B "$b" -G Ninja -DRTOS_TARGET_ID=riscue-mt3 \
    -DRISCUE_ROOT="$PWD" -DBANKS="$n"
  test -d "$b/mt3"
  cmake --build "$b" -j1
  ctest --test-dir "$b" -V -j1 > "$out/tests$n.log"
  verilator_coverage --write-info "$out/$n.info" "$b/mt3/"*.dat
done
# Standalone entry point with the same sibling checkout
cmake -S experiments/mt3 -B "$out/standalone" -G Ninja
test -d "$out/standalone"
cmake --build "$out/standalone" -j1
ctest --test-dir "$out/standalone" -j1 --output-on-failure
```

The CPU tests use 27, 414 and 1057 with both normal and fast routing.
Each image handles 24 level-held requests. The mt3 image runs two workers.
The oracle adds nested preemption locks, rejected sleep and priority changes
through 0, 255 and 2. The full and full_checked images use all application
slots, with 64 iterations for the first two tasks and eight for each extra
task. The checked images compare every selection against Scheduler::pick
or the lock owner. The measured images omit the software picker.
The inherited scoreboard checks bank preservation. The additional monitor
checks pending stability, eligibility of the bank seed, mret activation,
idle use, priority traffic and full bank visitation.

For the paired experiment run the following from the same root.

```bash
test -d "$out" && test -d ../rtos
for v in 2 3; do
  b="$out/paired$v"
  cmake -S ../rtos -B "$b" -G Ninja -DRTOS_TARGET_ID=riscue-mt$v \
    -DRISCUE_ROOT="$PWD" -DBANKS=4 "-DMT${v}_SEEDS=$(seq -s';' 1 24)"
  test -d "$b"
  cmake --build "$b" -j1
  if test "$v" = 2; then
    ctest --test-dir "$b" -j1 -V > "$out/mt2.log"
  else
    ctest --test-dir "$b" -j1 -R '^mt3_(fast|normal)_' -V > "$out/mt3.log"
  fi
done
```

## Simulated cycles, 2026-12-12

Each row pools 3,120 completed ECALL returns and 576 IRQs over 24 seeds.
Measure ECALL trap to non-fast mret, IRQ pin to first handler retirement
and pin to visible ACK store. The firmware configures a 50 MHz model
with a 1 kHz tick. Injection is ACK-relative, so identical seeds do not
guarantee identical phases. The RAM image uses the regular software port.

| Context and route | Mean ECALL | Mean first | Mean ACK | Largest ACK observed |
| --- | ---: | ---: | ---: | ---: |
| RAM normal | 1478.55 | 455.76 | 993.76 | 2574 |
| MT2 normal | 914.74 | 186.48 | 440.48 | 1838 |
| MT3 normal | 718.95 | 142.98 | 424.98 | 1867 |
| MT2 fast | 916.80 | 11.56 | 33.56 | 67 |
| MT3 fast | 720.62 | 11.59 | 33.59 | 71 |

The measured reduction in mean ECALL cycles is about 21% versus MT2.
Fast acknowledgement is essentially unchanged and the largest observed
ACK grew on both routes. The two-worker workload includes timed sleeps,
so this result does not predict an equivalent throughput gain.

At full occupancy, mean ECALL cycles with fast routing and the three
default seeds were as follows. The earlier build rescanned on every yield.
To reproduce that control, force the voluntary argument to false in
the call to mt3_dispatch. Code layout may affect the exact numbers.

| Banks | Workers | Earlier rescan | Cached yield |
| ---: | ---: | ---: | ---: |
| 4 | 3 | 858.42 | 728.43 |
| 8 | 7 | 1067.29 | 765.71 |
| 16 | 15 | 1538.28 | 852.82 |
| 32 | 31 | 2560.19 | 1036.23 |

Interrupts, wakeups and exits still pay the scan cost. These cycle counts
exclude clock closure, board timing and real peripheral latency. Never use
the observed maxima as worst-case bounds.

## Verification and limits

The test baseline was RISCue 665a904 with existing local pipeline work
(core SHA-256 91b877ea7ad435523a047b3bfb0a3ed6f69264cdf647393ef6ae37e35ef31a41)
and NexRT 11696a0 with this companion port
(mt3.hpp SHA-256 86921c85a986f7b24ddb1cf3fdccc4636c4154333402c2ce8739e52d278149e2).
The selector SHA-256 was
a0ac1de6750b6995e1a3cd25533cf5a6b3d4b70f2f671b86048c18097d91ea79.
Both the paired MT2 suite (78/78 including six rejection cases) and
MT3 latency subset (48/48) passed. Static-only ELF audits passed for
all 16 MT3 firmware images. No freestanding C++ line or branch coverage
was collected. Verilator line coverage and reported branch points below
apply to these RTL files only. The full CPU build retains MT2's width,
timescale, missing-pin and unoptimized-loop warning exclusions.

The base working tree passed make pipeline-variants-check, make docs
docs-check and make design-benchmarks DESIGN_BENCH_ARGS="--jobs 1"
with 30/30 matching results and per-kernel retirement hashes. Those
commands exercise the existing five CPU configurations separately.
The benchmark required the repository's pinned .tools/riscv tree.


The four-size matrix passed 160/160. It contained 96 firmware workloads,
52 CPU rejection probes and 12 differential runs. The workloads observed
20886 hardware decisions including 336 fast trap entries during pending
dispatch. The software oracle's guard initially duplicated the production
PREEMPT_DEPTH mutation anchor. A distinct oracle condition restored the
unique site and all 56 NexRT host tests passed. SHA-256 comparison confirmed
the 12 other firmware images were unchanged. All 24 affected oracle cases
and four audits were rerun and passed.

The selector tests use MT19937 seeds 1, 42 and 4294967295, with 50000
decisions per seed and size, 600000 total. Every tenth iteration also
tries a bad descriptor and, where there are reserved ready bits, a bad
mask. The independent malformed stream uses seed XOR 0xa73c55d1, for
105000 invalid inputs in total. Directed cases include missing priorities,
unseeded tasks, overlapping commands, aborted consumption and idle.
CMake rejected 17 invalid configurations covering sizes 2 and 64,
protection, SMP, two CPUs, ThreadPool, legacy scheduling, CLIC and empty,
repeated, signed, noncanonical, path-like and overflowing seeds. The seed
endpoints 0 and 4294967295 configured successfully.

| File | Lines hit | Branch points hit |
| --- | ---: | ---: |
| rtl/mt3_scheduler.sv | 47/47 | 142/144 |
| rtl/scheduler.svh | 11/11 | 2/2 |
| rtl/checks.svh | 6/6 | 6/6 |
| Generated banks.svh | 39/39 | 20/20 |
| tests/monitor.svh | 16/16 | 15/15 |

These counts were identical at each size. The two unhit selector points
were reported at the descriptor validation and bootstrap demotion lines.
Counts are from Verilator LCOV DA and BRDA records with nonzero hits.

A separate standalone build used the tracked 665a904 CPU without the
local pipeline edits. All 40 cases passed individually. Two runs each
had one host timeout under contention. The first full_checked_fast_1057
case passed on replay in 13.54 seconds and the subsequent
full_checked_normal_27 passed on replay in 27.72 seconds, both with
the same 60-second timeout. There was no uninterrupted 40/40 result
on this separate baseline. The 160-case working-tree suite passed
without retries.

### Formal checks

Use the repository OSS CAD Suite with SBY 0.69, Yosys 0.69+276,
read_slang, ABC and Bitwuzla. From the RISCue root with fresh scratch:

```bash
test -d "$out" && test -d .tools/oss-cad-suite/bin && test -d experiments/mt3
export PATH="$PWD/.tools/oss-cad-suite/bin:$PATH"
(
  cd experiments/mt3 || exit 1
  for job in prove bmc cover; do
    sby -d "$out/$job" mt3.sby "$job" || exit 1
  done
)
```

ABC PDR proved the four-bank selector assertions against an independent
pairwise precedence model. Inputs are arbitrary after the required first
reset edge. This covers command validity, the pending and previous bank,
priority, idle and tie ordering in a single-clock fault-free model. The
12-step BMC passed. All four covers were reached by step seven.
The proof excludes the integrated CPU, software, interrupts, actual
register storage and larger configurations.

Four isolated changes to rtl/mt3_scheduler.sv were detected by the same
12-step BMC. For each, keep all other inputs unchanged and replay the bmc
job in a separate copy. Disabling demotion failed at step 8, inverting
incumbent retention at step 6, ignoring kill at step 3 and complementing
the priority field in the selection tree at step 4. An earlier ABC
counterexample conversion error was excluded from these mutation results.

### Selector cost

Generic six-input LUT estimates for the standalone selector with sv2v
0.0.13 and Yosys 0.69+276 (e83399dcf). Run from the repository root
with the OSS CAD Suite on PATH.

```bash
test -d "$out" && test -d .tools/sv2v-Linux && test -d experiments/mt3/rtl
.tools/sv2v-Linux/sv2v experiments/mt3/rtl/mt3_scheduler.sv > "$out/selector.v"
for n in 4 8 16 32; do
  verilator --lint-only -Wall -GBANKS=$n experiments/mt3/rtl/mt3_scheduler.sv
  yosys -p "read_verilog $out/selector.v; chparam -set BANKS $n mt3_scheduler; synth -noabc -top mt3_scheduler; abc -lut 6; clean; stat; ltp -noff" > "$out/lut$n"
done
```

| Banks | LUTs | Longest combinational path in levels |
| ---: | ---: | ---: |
| 4 | 175 | 12 |
| 8 | 469 | 17 |
| 16 | 1221 | 22 |
| 32 | 2757 | 25 |

The initial linear scan used 2355 LUTs and 174 levels at 32 banks
(initial Verilog SHA-256 03ccb10957014ee06f3ce8de3fd3b58c5c962ef4bf96810bca3b4d4a9b107a23).
Balancing the selection and deferring the rank update to mret shortened
the path with an area cost. The estimates exclude the register banks,
CPU bypass paths, routing and physical timing. See the separate whole-core estimate below.

### Integrated four-bank cost

The same working-tree RV32IM PLAIN pipeline was mapped with the Series-7
flow below. The top is riscue_pipeline_core, with no SoC memories or
pads. Values are sums of LUT1 through LUT6 and FDRE plus FDSE in the
design totals. This flow forces register implementation of unpacked
arrays. Results depend on that choice and the mapping heuristic.

| Pipeline | LUTs | Flip-flops | CARRY4 | DSP48E1 |
| --- | ---: | ---: | ---: | ---: |
| PLAIN without banks | 9733 | 3845 | 305 | 4 |
| MT2 four banks | 26850 | 9306 | 320 | 4 |
| MT3 four banks | 26357 | 9361 | 324 | 4 |

Banking dominates the added logic in this implementation. The small
difference between MT2 and MT3 LUT counts is sensitive to remapping
of the whole pipeline. Do not infer negative selector cost. Device fit,
clock frequency and timing through the bank read and bypass logic remain
open. No larger complete core was mapped.

All three final check passes reported zero problems. Each emitted one
warning about non-edge sensitivity being treated as combinational logic
at riscue_execute.sv line 71. The first MT2 trial using implicit memories
was stopped after it expanded the bank resets into 1204224 write mux
blocks before optimization. The paired results all disable implicit
memory inference. The first MT3 mapping reached a 360-second host timeout.
It completed on retry with a 900-second budget and identical design inputs.
See [the reproduction commands](mapping.md).

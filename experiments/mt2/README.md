# RISCue MT2 register banking experiment

This separate Verilator target boots NexRT firmware on the RISCue PLAIN
five-stage core. The scheduler is still software. The experiment changes
register storage and trap entry. It does not enable the legacy register
file tied to a scheduler's active thread ID.

## Build and replay

Tested with NexRT b143598, Clang/LLD 19.1.1, RV32IM ILP32 GCC multilib,
riscv64-unknown-elf-nm and objcopy, Ninja, CMake 3.28.3 and Verilator
5.048 in Ubuntu 24.04 WSL. Select the repository's local toolchain first.
Use a native Linux build directory. From RISCue with sibling checkout rtos:

```bash
test -d experiments/mt2 && test -d ../rtos && test -d /tmp || exit 1
out=$(mktemp -d /tmp/mt2.XXXXXX)
test -d "$out" || exit 1
cmake -S experiments/mt2 -B "$out" -G Ninja -DBANKS=4
cmake --build "$out" -j2
ctest --test-dir "$out" -j3 -V
cmake -S experiments/mt2 -B "$out" "-DMT2_SEEDS=$(seq -s';' 1 24)"
cmake --build "$out" -j2
ctest --test-dir "$out" -j3 -V
verilator_coverage --write-info "$out/mt2.info" "$out"/mt2.*.dat "$out"/probe.*.dat
```

For a different checkout use `-DNEXRT=/path/to/rtos`. The reverse entry
point is NexRT `-DRTOS_TARGET_ID=riscue-mt2 -DRISCUE_ROOT=/path/to/RISCue`.
For the larger counts use separate builds with `-DBANKS=8`, 16 or 32.
Build target mt2 and use `ctest -E '^ram'` when omitting the RAM baseline.
Each profile builds its own ELF. CTest selects ordinary or fast delivery
in the banked ELF by setting the linked test control word at reset.

## Interface and protection inventory

The CMake overlay checks that each hook matches once and generates a
build-local pipeline copy. Keep the existing trap drain, flush, timer,
forwarding, instruction execution and WB logic. Read operands from the
active file and commit writes to the pre-edge bank. On normal trap entry
save the continuation PC (ECALL plus four, otherwise the interrupted PC)
and prior MIE. On return replace the architectural and fetch PCs together.
A one-level fast trap preserves the outer mepc, mcause, mtval and MPIE.
The normal trap stack is boot-owned. Fast code is stackless and uses its
own GPRs. No GPR spills are needed for the interrupted thread. Normal C++
calls inside the kernel can still use the kernel stack.

| Machine CSR | Semantics |
| --- | --- |
| 0x7c0 | Select pending resident bank 1 through N, kernel writes only |
| 0x7c1 | Publish aligned entry PC, initially interruptible |
| 0x7c2 through 0x7c4 | Seed SP, GP and TP before publishing PC |
| 0x7c5 | Boot-only fast external vector, zero selects normal IRQ |
| 0x7c6 | Read-only resident capacity |

Use CSRW for command registers. They read as zero in bank zero. Initial
seeding and vector setup close on first dispatch. The final resident slot
is idle. Kernel bank zero and fast bank N+1 are additional files.
A nonzero fast vector lets enabled machine external interrupts interrupt
bank zero despite MIE masking. Thread MIE masking still applies. A fast
handler must acknowledge the source, avoid kernel services, and return
with mret. Nested fast traps, unsupported faults or bad commands stop
the simulation core. All tasks are trusted M-mode peers. Bank restrictions
are not a privilege boundary. Normal machine CSRs and memory remain shared.

All new registers, PC/IE arrays, selectors and fast shadow state are
unprotected, single-copy research state. Reset clears the bank array.
No TMR, replay, ECC, compressed code, floating point, debugger, PMP,
hardware scheduler, DMA isolation or FI ABI support is implied.
The GPR array alone describes 32 x 32 x (N+2) bits before optimization.
This is not a mapped FPGA utilization estimate.

## Measured simulation results

Local pipeline SHA-256 `91b877ea7ad435523a047b3bfb0a3ed6f69264cdf647393ef6ae37e35ef31a41`.
The clean 68cbd6e pipeline also passed the default 15 cases separately.
The following values use the working pipeline and four resident slots.

Each row covers 27 runs (seeds 1–24, 27, 414, 1057), 24 external IRQs per
run. Two equal-priority workers each perform 64 iterations including
sleep and yield. The last bank hosts idle. Counts are simulated clock
cycles, measured from line assertion to first subsequent handler
retirement or the visible acknowledgement increment. ECALL time runs
from trap indication through retiring mret, including boot dispatch.
For each profile divide summed cycle counts by summed event counts.

| Profile | Mean first retire | Mean ACK | Max ACK | Mean ECALL | Mean total cycles |
| --- | ---: | ---: | ---: | ---: | ---: |
| RAM, C++ callback | 454.59 | 992.59 | 2574 | 1478.55 | 423971 |
| MT2, same callback | 188.61 | 442.61 | 1838 | 914.74 | 423511 |
| MT2, fast assembly | 11.51 | 33.51 | 86 | 916.82 | 423523 |

Fast entry preempted bank zero 205 times. Seed 9 included the 86-cycle
ACK. This is a sampled maximum. IRQ injection waits 5000–11999 cycles
after the prior ACK, so arrival phases differ across profiles. Fast
delivery changes masking and bypasses C++ dispatch. Timer sleeps dominate
total runtime. No wall-clock speedup, single-digit entry guarantee, formal
bound, achieved clock frequency or physical qualification follows.

## Verification evidence

* Four slots passed 15/15 default and 78/78 expanded CTests including six
  rejection probes per suite. Counts 8, 16 and 32 passed 12/12 each
  (banked profiles and probes). These exercise the highest bank via idle,
  not full occupancy. The testbench checks every suspended GPR on return.
  Invalid bank counts 0, 3, 33 and legacy scheduler options were rejected.
* Verilator line coverage and reported branch points on the four-slot
  banked runs were 38/38 and 20/20 for banks.svh, 23/26 and 16/18 for
  commit.svh. This excludes surrounding pipeline logic and firmware.
  CPU simulations suppress baseline UNOPTFLAT, missing-pin, width and
  timescale diagnostics. Both firmware images passed NexRT's static audit.
* Seed 27 detected three separate mutation builds in a disposable copy
  of banks.svh. Zero ECALL advance and writing regs[selected] instead of
  regs[active] timed out. Returning from fast entry to bank zero instead
  of interrupted failed the run. Run `ctest -R '^mt2_27$'` after each
  independent edit. Mutations used the original four-probe test fixture
  before adding the two thread rejection probes.
* Baseline `make pipeline-variants-check` passed all five configurations.
  `make design-benchmarks DESIGN_BENCH_ARGS="--jobs 2"` passed 30 compiled
  C runs. Those checks apply to the unchanged base CPU. MT2 is a separate
  simulation-only project. Host NexRT passed 54/54 tests.

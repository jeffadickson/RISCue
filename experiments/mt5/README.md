# RISCue MT5 periodic clock and direct wake

MT5-001 and NexRT NXR-MT5-001 are a single-hart RV32IM Zicsr PLAIN
simulation. The build overlays the existing MT2 bank store, MT3 priority
tree and MT4 ready engine. The ordinary CPU build has no new state.
The existing MT4 image remains the control for paired runs.

## Interface

Start with the [MT4 contract](../mt4/README.md). The differences are

| CSR | MT5 operation |
| --- | --- |
| 0x7d1 | Bank zero writes the nonzero 32-bit period once before launch. Capture the current 64-bit mtimecmp as the first deadline |
| 0x7d2 | Read the published 32-bit logical tick |
| 0x7d3 | Read the direct receiver bank, zero on other trap entries |
| 0x7cd | Reserved for internal publication. A software write is fatal |

The clock runs on the CPU clock and assumes mtime advances by one per
cycle. It advances one deadline per cycle using a signed modular comparison
within half the 64-bit range. Masking, drain, kernel, fast IRQ and pending
dispatch defer publication. The next safe edge compares all waits against
the accumulated tick in parallel. The unpublished distance must fit
INT32_MAX ticks. MTIP remains pending until accepted. Timer dispatch still
uses bank zero. There is no recurring compare write or software tick CSR.

On a drained ordinary MEIP, add armed waiters to the ready set and compare
without rotation. A winning waiter with saved MIE clear can take the
interrupt directly when no timer request or selection is pending. Save
the outgoing PC and mask, switch GPR bank and redirect fetch together.
Consume the selection on refill. The waiter runs its ordinary handler
with MIE clear on its own stack, reconciles the broadcast and returns.
An incumbent tie goes through bank zero. Fast vector routing is unchanged.
The direct receiver CSR is meaningful only in the resumed masked wait.
This prototype assumes trusted firmware, a held level request and one IRQ
source. It does not queue edges, protect the new state against faults or
provide an FPGA frequency or worst-case latency guarantee.

## Reproduction

From the RISCue root in the native Linux environment with Verilator 5.048,
Clang and LLD 19.1.1, CMake, Ninja and the RV32 multilib from the RISC-V
bare-metal GCC installation, use a fresh temporary output directory.

```bash
set -eu
test -d ../rtos/ports/riscue && test -d experiments/mt5 || exit 1
test -d "${TMPDIR:-/tmp}"
out=$(mktemp -d)
test -d "$out"
for mode in 5 4; do
  for n in 4 8 16 32; do
    if [ "$mode" = 4 ] && [ "$n" != 4 ] && [ "$n" != 32 ]; then continue; fi
    b="$out/m${mode}b$n"
    cmake -S ../rtos -B "$b" -G Ninja -DRTOS_TARGET_ID=riscue-mt$mode \
      -DRISCUE_ROOT="$PWD" -DBANKS="$n"
    test -d "$b"
    cmake --build "$b" -j2
    ctest --test-dir "$b" -V -j2 > "$out/m${mode}b$n.log"
    if [ "$mode" = 5 ]; then
      test -d "$b/mt5/resident/shared"
      verilator_coverage --write-info "$out/$n.info" "$b"/mt5/clock.*.dat \
        "$b"/mt5/resident/ready.*.dat "$b"/mt5/resident/shared/*.dat
    fi
  done
  i="$out/m4b4/mt4/shared"
  if [ "$mode" = 5 ]; then i="$out/m5b4/mt5/resident/shared"; fi
  test -d "$i/obj"
  for seed in {1..24}; do
    "$i/obj/Vtb" +image="$i/full_burst_measured.hex" \
      +symbols="$i/full_burst_measured.sym" +seed=$seed +normal \
      +full_burst_measured +verilator+coverage+file+"$out/$mode-$seed.dat"
  done > "$out/pair$mode"
done
```

The checked full_burst image compares against the software picker. The
measured image disables that comparison. The first IRQ exercises an
equal-priority tie. The next eight challenge a priority-255 receiver
after 0 to 23 eligible cycles of jitter. Fifteen further requests
complete each workload. Divide the sums in BURST, TASK and APP by the
total deliveries for the corresponding metric. TASK excludes mret and
includes the resumed kernel continuation. APP measures the first marker
store after wait return and the application ACK check.

At four banks over 192 measured events per version, mean cycles from
assertion to application progress fell from 962.76 to 694.76. The
receiver bank became active after 4.54 cycles on average with MT5.
Across the entire workload, ECALL returns took 32 more cycles on average.
See NexRT docs/mt2.rst for all milestones and limitations.

## Verification notes

Base revisions were RISCue fa1f9f8 and NexRT 502924e. The main matrix
used the local pipeline tree. A separate four-bank build applied just
the experimental overlays to the RISCue base. The two pipelines can
have different simulation throughput. Compare simulated cycle counts.

Firmware seeds are 27, 414 and 1057. The standalone clock test uses
std::mt19937 seeds 1, 42 and 4294967295. Each runs 128 trials of 1024
cycles against elapsed-time division, crossing 64-bit mtime rollover
and varying interrupt acceptance and publication independently. It also
checks zero, repeated and killed arms. The 32-bit backlog limit has
no dedicated long-duration test.

At seed 42, trial zero, four independent clock mutations failed.
Changing deadline equality to a strict comparison and dropping the safe
gate each failed at cycle 7. Accepting a killed arm failed before the
first cycle. Ignoring interrupt acceptance failed at cycle 144.
To reproduce, change one condition in a disposable copy, rebuild
mt5_clock_test and run CTest with `-R '^clock_42$'`.

The four-bank checked burst at seed 27 exposed a test weakness. Replacing
the direct callback in NexRT wait_external with a no-op allowed a second
trap to service the held level. Eventual ACK counts still passed. The
monitor now records the granted bank through deassertion and rejects an
early unmask, trap or bank change. The same no-op firmware fails that
check. This tests callback ordering independently of the latency numbers.

The final MT5 matrix passed 208/208 cases across four widths. MT4 passed
98/98 controls at 4 and 32 banks. The clean-base build passed 52/52 before
the stronger ACK check and both seed-27 burst cases after it. The stricter
monitor reproduced all 24 MT5 paired runs with identical milestones.
All 24 MT5 firmware ELFs passed the allocator and dynamic initializer
symbol audit. Invalid bank count 3, SMP and user mode failed configuration.

Verilator line and branch points hit at each width, combining the clock,
readiness and integrated runs, were 20/20 and 50/50 in mt5_clock.sv,
20/20 and 12/12 in generated scheduler.svh, and 42/43 and 105/108 in
mt4_ready.sv. These point counts do not establish exhaustive state
coverage. Target firmware C++ was uninstrumented. The 58 NexRT host
regressions passed. No physical, synthesis or formal claims follow.

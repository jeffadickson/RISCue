# MT6 timer preemption, semaphores and IRQ routing

Use `experimental/mt6` in both RISCue and NexRT. The paired
`experimental/hardware-scheduler` branches preserve the MT5 baseline.
The experimental branch descends from RISCue 62b6c83 and NexRT e155075.
Use the standard CPU and scheduler targets for production builds.

## MT6-001 through MT6-003 protocol

This opt-in RV32IM Zicsr PLAIN simulation reuses MT5's periodic time,
MT4's deadline comparisons and the MT3 selector. New state includes a
timer route latch and pre-publication mask, four counters, status,
two pin sampling stages, a source cursor and a claim register. All
are unprotected and clocked by the processor. Use trusted firmware.

* A published MTIP drains the pipeline. Retain the previous ready mask
  at publication. Require a matching outgoing bank, no pending selection
  and a winning application newly eligible with saved MIE clear.
  An intervening trap invalidates this snapshot and forces fallback.
* Idle owns no rank. A running outgoing task moves to the back of its
  priority group. The MT3 comparator uses the same rotating choice as
  the software scheduler. A previously ready winner needs the ordinary
  kernel return path since its next instruction may be arbitrary.
* Save the interrupted PC and mask, activate the winner and redirect on the same
  edge. Consume the pending selection on refill. Leave event waits
  alone. Ordinary MEIP still uses MT5 broadcast semantics.
* The timer route bit clears on reset or the next other trap entry.
  Read-only CSR 0x7d4 exposes the live ready mask while the bit is set
  and zero otherwise. The mask is stable during the masked continuation.
  Read it only after the scheduling ECALL in sleep_for. CSR 0x7d3 stays
  zero for timer wakes, including a timeout inside wait_external.
* NexRT validates idle ownership, guards, time and membership. It mirrors
  all expired threads, updates accounting and restores the caller's mask.
  Checked images independently advance software time and compare both
  the ready mask and winner. All other timer traps go through bank zero.

The testbench counts from timer acceptance to first application-bank
retirement, excluding kernel MRET. This measures the resumed kernel
continuation. Drain latency, elapsed time before publication and subsequent
software reconciliation are outside this interval. Timer samples cover
idle with work available. MT6 busy counts direct preemptions separately.
Neither measure establishes application response.

## Hardware I/O

The generated SoC exposes four active-high levels. The router and CPU
use the same two-stage synchronized sample. Hold each line until its
handler acknowledges it. A new claim starts scanning after the previous
winner and wraps at source three. CSR 0x7d5 holds that source ID until
the next accepted MEIP. Only source zero can broadcast to wait_external.
Sources 1 through 3 use the registered kernel handlers. Select ordinary
routing for multiple devices. Installing the stackless fast vector
masks pins 1 through 3 and dedicates pin zero to fast entry. There is
no edge queue, per-source enable register or programmable priority.

CSR 0x7d6 serializes four initially empty 8-bit counters at retirement.
Bits 1 through 0 select the counter and bit 2 selects post when set,
take otherwise. Nonzero reserved bits, empty takes and full posts fail
without changing tokens. Read back one on success and zero on failure.
The NexRT wrapper masks interrupts across the command and status read.
ISR use is nonblocking. After an empty take, NexRT can install a
deadline and write the slot to CSR 0x7d7 for the selected sleeping bank
before dispatch. This one-shot arm excludes external event waits.
While any such waiter is live, external interrupts enter bank zero so
the callback can update the scheduler before the next selection.

An accepted post chooses the next matching sleeper in circular bank
order, independently per slot. On the retirement edge it sets the ready
bit and cancels the deadline. A previously published expiry wins.
The token goes directly to the grantee and never enters the counter.
Read 0x7d7 before the next command for the grant mask in bits 30..0
and the bank-zero indicator in bit 31. NexRT mirrors the grant under
the interrupt lock. A higher-priority waiter runs before the posting
task returns. Other grantees keep their token until scheduled.

The checked full_stress image runs a lower-priority worker without ECALLs,
repeatedly expires a higher-priority worker and presents six groups of
four simultaneous interrupt levels. Each handler checks its source and
posts one token. The receiver checks all 24 tokens, empty takes and a
bounded timeout. It also requires 64 successive posts across four slots
to preempt the sender. The monitor checks the ready mask at the next
clock sample, 66 arms, one interrupt grant, 64 task grants, at least
16 busy handoffs and the interrupted registers on restoration.
Only the 32-bank full_stress image disables loop unrolling at -O3
to fit the 0x7f00-byte RAM with the 4096-byte boot reserve.

## Replay

Use the native Linux toolchain described in ../mt5/README.md with
matching sibling checkouts. Run from the RISCue root.

```bash
set -eu
test -d experiments/mt6 && test -d ../rtos/ports/riscue || exit 1
test -d "${TMPDIR:-/tmp}"
out=$(mktemp -d)
test -d "$out"
for mode in 5 6; do
  b="$out/b${mode}4"
  cmake -S ../rtos -B "$b" -G Ninja -DRTOS_TARGET_ID=riscue-mt$mode \
    -DRISCUE_ROOT="$PWD" -DBANKS=4
  test -d "$b"
  ninja -C "$b" -j3
  ctest --test-dir "$b" -j3 -V > "$out/test${mode}4"
  grep 'TIMER wakes=' "$out/test${mode}4"
done
```

Sum the TIMER cycle totals and divide by summed wake counts within
the same image and route. Firmware seeds are 27, 414 and 1057.
The checked burst and event profiles also exercise the existing
ordinary and fast interrupt monitors. Seeded differential, clock
and readiness models use 1, 42 and 4294967295.

## MT6-003 simulation evidence

Paired changes based on RISCue 1e92965 and NexRT 080b4e2. Run the
four-bank commands above with Verilator 5.048 and Clang 19 on Linux.
For each additional width, set BANKS to 8, 16 or 32, build the same
MT6 target and run the 25 non-firmware checks. From each build
directory run the following after verifying the directory exists.

```bash
set -eu
test -d mt6/io
ctest -V -R '^(io_|clock_|readiness_|differential_|reject_)'
for seed in $(seq 1001 1064); do
  mt6/io/Vmt6_io "$seed" mt6/sweep.dat
done
i=mt6/periodic/resident/shared
test -d "$i/obj"
timeout 900 "$i/obj/Vtb" +image="$i/full_stress.hex" \
  +symbols="$i/full_stress.sym" +seed=42 +normal +full_stress \
  +verilator+coverage+file+"$i/stress42.dat"
```

Each standalone model now receives the configured bank count.
The oracle walks a per-slot ring independently of the RTL mask logic.
It checks a killed post, a duplicate arm, counter limits, expiration,
stealing a reserved token and repeated rearming under contention.
With seed 42 at four banks the following individual mutations failed
at the indicated step. Clear the recorded grant (101551), also
increment the counter (101552), ignore rotation (101553), or retain
expired candidates (101554).

All 58 four-bank cases passed, including stress seeds 27, 414 and
1057. The wider builds passed 25 checks and one integrated stress
run each (seed 42). The IO tests were rerun after enabling width
selection in their standalone target. All six firmware stress runs
each observed 64 preempting task grants, one IRQ grant, one timeout
and 24 IRQ acknowledgements. The 32-bank stress ELF ended BSS at
0x66b0, below the boot stack at 0x6f00. All 28 ELF audits passed.

| Banks | Busy preemptions per run | Standalone grants | Ready branches | Scheduler branches |
| ---: | ---: | ---: | ---: | ---: |
| 4 | 17 | 299292 | 109/116 | 20/20 |
| 8 | 17 | 362768 | 108/116 | 18/20 |
| 16 | 17 | 401221 | 108/116 | 18/20 |
| 32 | 25 | 422736 | 108/116 | 18/20 |

The 67 seeds per width (1, 42, 4294967295 and 1001 through 1064)
covered 54016472 model steps and 1486017 grants. Verilator coverage
combines only the first three standalone seeds with the clock, readiness
and integrated runs for that width. At each width mt6_io.sv covered
43/43 lines and 126/126 branch points, mt4_ready.sv covered 46/47
lines and scheduler.svh covered 26/26 lines. The four-bank generated
CPU covered 251/358 lines and 221/395 branch points. Target C++ was
uninstrumented. These results apply to simulation. They establish
neither a worst-case latency bound nor FPGA timing.

## Historical MT6-002 simulation evidence

Paired changes based on RISCue 8caef09 and NexRT bd2b457. Ubuntu 24.04
under WSL with Verilator 5.048, Clang and LLD 19.1.1, C++20 and
RV32IM Zicsr at -O3. The four-bank MT6 suite passed 58/58 including
33 firmware runs. At 8, 16 and 32 banks run the same configuration
with the chosen BANKS and add `-DMT3_SEEDS=42`. Use the CTest filter
`^(io_|clock_|readiness_|differential_|reject_|full_stress_)`.
Each width passed 25 model and rejection tests plus one integrated
normal stress run. The wider firmware runs used Vtb directly with
seed 42, a 900-second host allowance and the same five-million-cycle
simulated limit. The complete firmware matrix ran only at four banks.

| Banks | Stress seeds | Direct busy preemptions | IRQ acknowledgements |
| --- | --- | ---: | ---: |
| 4 | 27, 414, 1057 | 48 | 72 |
| 8 | 42 | 16 | 24 |
| 16 | 42 | 16 | 24 |
| 32 | 42 | 28 | 24 |

The first four-bank run failed 32 cases. The old scalar pending path
could accept MEIP one cycle before the router's synchronized source
was valid when no drain was needed. Seed 27 in mt3_normal reproduced
the failure at simulator time 90613. Pending and selection now use the
same registered vector. Repeating the full suite passed all 58.

Run `$out/b64/mt6/io/Vmt6_io SEED COVERAGE_FILE` after the four-bank
build. The three CTest seeds and integers 1001 through 1064 completed
6803448 steps, including 6700000 randomized operations. At seed 42,
exposing pending one stage early failed at step 2, disabling round-robin
advance at 4, changing the maximum to 254 at 255, rejecting count one
instead of zero at 515, and allowing killed updates at 553. Each
mutation was compiled independently against io_test.cpp.

Verilator coverage combined mt6/io.*.dat, mt6/periodic/clock.*.dat,
mt6/periodic/resident/ready*.dat and mt6/periodic/resident/shared/*.dat.
At every width mt6_io.sv hit 24/24 lines and 66/66 branch points.
The generated scheduler.svh hit 26/26 and 20/20 at four banks, 26/26
and 18/20 at wider counts. The generated four-bank CPU reached 252/357
lines and 222/395 branches. Target C++ was uninstrumented. All 28 MT6
ELFs passed the static symbol audit. The host suite passed 56/58 on
its first run. dual_gate and mutate_anchors timed out, then passed
individually with longer wall-clock allowances. These finite runs
do not establish worst-case response, FPGA timing or fault coverage.

## Earlier idle-only simulation evidence (8caef09)

Ubuntu 24.04 under WSL, Verilator 5.048, Clang and LLD 19.1.1,
CMake 3.28.3 and Ninja 1.11.1. RV32IM Zicsr firmware used C++20,
`-O3 -fvectorize -fslp-vectorize`. The flags enable optimization.
No SIMD execution was measured.

Both four-bank builds passed 52/52 tests. Across the 30 firmware runs
per design, each encountered 249 qualifying timer entries. MT6 used
the direct route on all 249. MT5 used bank zero. Mean simulated cycles
from acceptance to first resumed retirement were as follows.

| Profile | Wakes per version | MT5 | MT6 |
| --- | ---: | ---: | ---: |
| mt3 (two workers) | 48 | 877.83 | 9.04 |
| full (three workers) | 48 | 885.92 | 9.00 |

The total across all images, including checked firmware, was 13285269
cycles on MT5 and 13275702 on MT6. The 50000-cycle tick cadence limits
throughput gains in this workload. All 58 NexRT host tests and the 24
MT6 static ELF symbol audits passed. Invalid bank count 3, SMP, user
mode, tickless, synchronization, budget and starvation configurations
were rejected.

At 8, 16 and 32 banks, configure as above with mode 6 and the chosen
bank count. Run CTest with `-R '^(clock_|readiness_|differential_|reject_)'`
and `-R '^full_checked_(fast|normal)_27$'`. The first 22 cases passed
at each width. Both checked routes also passed via direct Vtb invocation
with the same image, symbols, seed and route arguments and a 240-second
host timeout. Together these six runs recorded 44 idle wakeups. The
32-bank fast run took 193 seconds, so MT6 firmware CTest jobs now allow
360 seconds. The simulated cycle cap remains five million.

For Verilator coverage combine clock.*.dat, resident/ready.*.dat and
resident/shared/*.dat under mt6/periodic with `verilator_coverage
--write-info`. The generated scheduler.svh reached 23/23 line points
at every width and 16/16 branch points at four banks, 14/16 elsewhere.
The four-bank generated CPU reached 247/355 lines and 223/395 branch
points. These counts include inherited logic. Target C++ coverage,
busy-task direct preemption, physical timing and fault tolerance remain
open. There is no formal proof of the timer path.

Two independent firmware mutations were detected in full_checked,
four banks, normal route, seed 27. In a disposable kernel source,
replacing the 0x7d4 read with a CSRRW writing zero caused illegal
instruction 2 at cycle 70357. Assigning idle instead of sleeper to
local().current after reconciliation first hit a 360-second host limit.
With a 900-second host allowance the same binary failed the simulated
five-million-cycle progress check at PC 0x8e8, two ticks, 43 yields
and 11 acknowledgements. Only the simulated failure counts as detection.

The three-variant experimental base passed pipeline-variants-check.
The separate local five-variant snapshot passed that gate and all 30
design-benchmarks runs with matching per-kernel retirement hashes.
Those base gates do not exercise the MT6 overlay.

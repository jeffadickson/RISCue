# MT6 timer wake from idle

Use `experimental/mt6` in both RISCue and NexRT. The paired
`experimental/hardware-scheduler` branches preserve the MT5 baseline.
The experimental branch descends from RISCue 62b6c83 and NexRT e155075.
Use the standard CPU and scheduler targets for production builds.

## MT6-001 protocol

This opt-in RV32IM Zicsr PLAIN simulation reuses MT5's periodic time,
MT4's deadline comparisons and the MT3 selector. The only additional
state is an unprotected one-bit timer route latch in the processor clock
domain. There is no clock crossing or new request queue.

* A published MTIP drains the pipeline as before. At acceptance, the
  previous bank must be idle, with no selection pending and at least
  one ready application. The winner must have saved MIE clear.
* Idle owns no ready bit or rank. At idle dispatch all applications
  were blocked. Newly eligible sleepers therefore use the existing
  priority and rank order without demoting any application.
* Save idle, activate the winning bank and redirect fetch on the same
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
idle with work available. Do not extrapolate to busy preemption or
application response.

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

## Local simulation evidence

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

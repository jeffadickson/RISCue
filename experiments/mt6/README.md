# MT6.9 direct bank switching, timer preemption and hardware I/O

Use `experimental/mt6` in both RISCue and NexRT. The paired
`experimental/hardware-scheduler` branches preserve the MT5 baseline.
The experimental branch descends from RISCue 62b6c83 and NexRT e155075.
Use the standard CPU and scheduler targets for production builds.

## MT6-013 interrupt to semaphore handoff

MT6.9 is the stopping point for this simulation experiment. The
paired MT6.7 ordinary scheduler remains the default. The optional
profile reuses the MT6.8 fast register bank, priority tournament,
semaphore arbiter, token reservations and masked arrival routine.
There is no second scheduler or new clock. Use it only with trusted
firmware in the unprotected PLAIN model.

* Before launch install a 128-byte aligned, nonzero table at 0x7e6.
  The two private tag bits in fast_vector are 11. The four 32-byte
  slots receive the same frozen source as MT6.8. Held requests wait
  while bank zero runs, including between wait publication and return.
  This mode trades nested ACK latency for safe use of the shared
  semaphore command and status registers.
* Each slot must issue exactly one immediate write at 0x7d6 with
  value 4 plus the source number. A new unprotected flip-flop records
  whether the handler posted. A wrong channel, duplicate, failed
  counter operation or return without a post stops the machine.
  A missing write is detected at return. The controller cannot undo
  an earlier device ACK. The supplied handler posts before ACK.
* A post without a waiter retains a credit. A grant reserves the
  token and updates readiness at commit. At fast MRET the selector
  runs without rotation. Save the interrupted PC and interrupt mask
  from the fast trap record. A winning masked receiver with no
  pending timer resumes directly and reconciles the software mirror
  before enabling interrupts. The next refill consumes the decision.
* Otherwise private cause 0x80000010 hands the grant to bank zero.
  The kernel publishes the waiter from the still-frozen 0x7d7 status
  without acknowledging the device again. Equal priority keeps the
  incumbent. Existing MT6.8 handlers retain nested fast delivery.
  Ordinary kernel callbacks remain appropriate for general services.

### Reproduction

Use the MT6.8 Linux tools and a fresh directory under a verified
temporary root. From the RISCue root run

```bash
set -eu
test -d experiments/mt6 && test -d ../rtos/examples || exit 1
test -d "${TMPDIR:-/tmp}"
out=$(mktemp -d)
test -d "$out"
cmake -S ../rtos -B "$out" -G Ninja -DRTOS_TARGET_ID=riscue-mt6 \
  -DRISCUE_ROOT="$PWD" -DBANKS=4 -DMT68=ON -DMT69=ON
ninja -C "$out" -j3 mt3 vector68 wake69 wake69_measured full_stress69 \
  full_stress_measured mt69_post mt6_io_test
ctest --test-dir "$out" -V -j3 --no-tests=error \
  -R '^(wake69|post69_|io_|reject_|mt3_|vector68_|group68_|full_stress69|full_stress_measured)'
```

For 8, 16 and 32 banks repeat the wake and stress tests at seed 27.
The wake profiles use two workers to isolate the path. The burst
profile fills all application banks. Each wake trial holds a level
until ACK and waits for the receiver to block before the next pin.
Sample zero is an equal-priority control. The sender yields once.
For the next 23 requests the sender spins and the receiver outranks
it. WAKE ends at the visible application store after hardware_take
and the ACK check. An immediate second take must fail. Only compare
the same profile across routes. The checked image runs an additional
software picker. The measured image omits that check.

### MT6.9 simulation evidence, 2026-12-14

Based on RISCue f1a8955 and NexRT 9b715c1. Verilator 5.048 PLAIN,
Clang 19.1.1, C++20 RV32IM_Zicsr ILP32 -O3 -fvectorize
-fslp-vectorize. No SIMD or physical timing claim. Both routes use
the same ELF. The testbench switches the routing control word at boot.
The four-bank comparison uses seeds 27, 414 and 1057. All values
are simulated cycles from pin assertion through application progress.

| Measured workload | Samples per route | Ordinary mean | Fast mean | Ordinary p95 | Fast p95 |
|---|---:|---:|---:|---:|---:|
| Higher priority | 69 | 1364.42 | 720.09 | 1355 | 711 |
| Equal priority | 3 | 2234.00 | 2186.00 | 2234 | 2186 |
| Combined | 72 | 1400.65 | 781.17 | 2167 | 1521 |

The higher-priority median fell from 1340 to 696 and observed
peak from 2167 to 1521. The p95 values use nearest ranks. The
checked comparison separately averaged 2177.29 versus 1431.24
across all requests. At each wider setting seed 27 measured
1446.67 versus 758.25 over 24 requests. A fixed two-worker
workload cannot establish scaling or a worst-case guarantee.

The 47.2% reduction in higher-priority mean justifies retaining
the opt-in path for bounded semaphore-driven work. The 2.1%
change on ties gives little reason to replace ordinary scheduling.
This completes the simulated end-to-end experiment. Production
adoption would need a specific application deadline, device ACK
and overload semantics, implementation timing and protection
evidence. A different core frequency could change the comparison.

* The first full_stress69 build replaced the compiler flag list
  when adding RTOS_MT3_FULL. The resulting 0x7c5 image serviced
  only pin zero. Append the full-profile flag to keep RTOS_MT69.
  The corrected images contain 7E651073 and 7D625073. The other
  tested images, generated simulator sources and symbol maps
  matched byte for byte. Initial failures are retained in the raw
  logs. Use the repair logs for full_stress69 at 4, 8 and 32 banks.
* Seeds 1, 42 and 4294967295 passed 60,000 standalone gate trials
  and three I/O reference-model runs of 201,554 steps each. The
  gate trials cover malformed installs, missing and duplicate posts,
  wrong channels, pending state, killed commands, failed status
  and randomized return eligibility. At seed 27 all four firmware
  mutations halted as expected, including replacing the 0x7e6
  install with 0x7e5. A missing post is detected only at MRET.
* After correcting the five failed burst runs, all 81 distinct
  simulation cases passed across the selected builds (57 four-bank,
  six each at 8, 16 and 32 banks and six standalone). Each of the
  six fast burst runs completed 24 ACKs, one IRQ grant and 64 task
  handoffs. The other 23 posts in each burst were retained as credits.
  Also passed 58 host tests, 23 static ELF audits, StrictDoc export,
  Sphinx with warnings as errors, manual checks and all three standard
  pipeline variants with the MT6.4 host timeout adjustments.
* The standalone post69.svh run including idle and reset checks hit
  14/14 LCOV lines and 22/22 combined branch and toggle counters.
  Four-bank line instrumentation separately measured 94/100 lines
  and 60/68 branches in scheduler.svh, 52/52 and 31/33 in banks.svh,
  44/49 and 44/47 in checks.svh, 270/382 and 226/403 in mt3_core.sv.
  RV32 firmware source coverage was unavailable. These are finite
  simulations. Worst-case latency and fault tolerance remain unproven.

## MT6-012 four-source fast vector table

MT6.8 is an opt-in extension to the paired MT6.7 build. It reuses
the reserved fast register bank, outer trap record and hardware
MRET path. It consumes no additional application bank. Ordinary
callbacks and the original single-pin vector are still available
as separate modes. Select one mode for the whole hart.

* A boot-only CSRW at 0x7e5 installs a nonzero 128-byte-aligned base.
  The table occupies four consecutive 32-byte slots. Firmware is
  responsible for the entire executable range. The private low bit
  of the existing fast_vector register tags this mode. No tag bit
  reaches the fetch PC. This PLAIN state is unprotected.
* At MEIP acceptance the same two-stage sample and round-robin
  selection drive the frozen claim and PC = base + 32 * source.
  Hold each line until ACK. There is no edge queue or new clock.
  A table cannot replace a previously installed single-pin vector
  or be changed once installed.
* Like the original fast route, a handler may interrupt bank zero
  with a decision pending. It cannot nest another fast handler.
  Return restores the interrupted bank and outer trap record.
  Slots use private temporaries and PC-relative addressing only.
  The NexRT example records its identity in t2 and increments the
  mailbox. Use ordinary routing for event delivery, semaphore posts,
  kernel APIs or code needing a task stack.

### Reproduction

From the RISCue root with NexRT in ../rtos and the MT6 tools below,
use a fresh native Linux output directory for each build.

```bash
set -eu
test -d experiments/mt6 && test -d ../rtos/examples || exit 1
test -d "${TMPDIR:-/tmp}"
out=$(mktemp -d)
test -d "$out"
cmake -S ../rtos -B "$out" -G Ninja -DRTOS_TARGET_ID=riscue-mt6 \
  -DRISCUE_ROOT="$PWD" -DBANKS=4 -DMT68=ON -DMT_BENCH_BUSY=ON
ninja -C "$out" -j3 mt3 vector68
ctest --test-dir "$out" -j3 -V --no-tests=error \
  -R '^(vector|group68|reject_2[456]|mt3_(normal|fast)|collision_)'
```

For paced tests turn MT_BENCH_BUSY off and include every reject case.
For wider busy runs use BANKS=8, 16 or 32 and the expression
`^(vector68_fast|group68|reject_2[456])`. The one-at-a-time
test varies the source with the seed. The simultaneous test holds
all four levels in six groups and checks rotating order. The monitor
checks the first PC, frozen source, actual t2 identity, ACK count,
nested delivery and interrupted registers. Each seed must complete
all 24 ACKs. Grouped samples after the first ACK in a group measure
time since the preceding ACK. Exclude them from single-pin latency.

### MT6.8 simulation evidence, 2026-12-14

Starting revisions ad51473 and 9ed3df4. Verilator 5.048 PLAIN,
Clang 19.1.1, C++20 RV32IM_Zicsr ILP32 -O3 -fvectorize
-fslp-vectorize. No physical timing or SIMD claim. Seeds 27, 414
and 1057, four banks, 72 individual held requests per row.

| Busy route | Iterations/Mcycle | Mean ACK cycles | Peak |
|---|---:|---:|---:|
| RAM software (MT6.7 record) | 557.84 | 1246.28 | 2704 |
| MT2 software (MT6.7 record) | 857.92 | 741.49 | 1471 |
| Ordinary kernel callback | 1951.34 | 392.42 | 589 |
| Legacy fast pin zero | 2087.62 | 156.78 | 369 |
| Four fast slots | 2086.02 | 164.36 | 373 |

The new capability is source-specific dispatch. The single-pin
handler is still quicker here. The four-slot example adds a line
identity instruction, changes code placement and varies the line.
The ordinary route runs kernel selection and supports kernel APIs.
The same mailbox endpoint permits comparison for this workload only.
Paced means were 281.49, 54.06 and 54.86 cycles for the three fresh
routes, all near 302.5 iterations/Mcycle.

At timer offsets 410, 610 and 802, seed 4378, the ordinary image
took 240, 320 and 297 cycles, the table image 37, 37 and 73.
The offset is relative to the first eligible timer trap. Actual
instruction boundaries can differ between images. Across 288 more
single-line requests (seeds 1001 to 1012), the table mean was
166.02, median 156, p95 361, p99 377 and peak 384. These are
finite observations. A masked task can still delay fast delivery.

* Passed 28 busy and 38 paced cases, nine more cases each at
  8, 16 and 32 banks, 58 host tests and twelve static ELF audits.
  The ordinary and legacy fast firmware matched MT6.7. With MT68
  disabled, the generated CPU, bank, scheduler, check and testbench
  files also matched for both workloads.
* Seed 27 grouped delivery caught both mutations, changing t2 in
  slot one to report two and changing the table install to 0x7c5.
  A legacy overwrite after a valid install also halted as required.
* Four-bank busy Verilator LCOV measured 46/46 lines and 26/28
  branches in generated banks.svh, 30/38 and 29/38 in checks.svh,
  265/382 and 221/403 in mt3_core.sv. The paced scope separately
  measured 46/46 and 26/28, 33/38 and 35/38, 264/382 and 224/403.
  Firmware source coverage was unavailable. StrictDoc, Sphinx
  with warnings as errors and manual checks passed.
* All three standard pipeline variants and protection gates passed
  with the MT6.4 disposable host timeout adjustments. The vector
  bank itself is exercised only on the experimental PLAIN model.


## MT6-011 ready-mask checkpoint

MT6.7 is enabled on the paired experimental target. Configure
`-DMT67=OFF` for MT6.6. The firmware replaces its existing MT4 ready
read with a serialized CSRRW at 0x7e4. Bit 31 carries the dispatch
rotation and the low 31 bits must be zero. The operation requires
a writable destination, live scheduling state, masked bank zero
and no posted selection. The legacy 0x7ce read remains unchanged.

* On a miss the result is the same ready mask. There is no extra
  poll instruction, clock, queue or persistent controller state.
* On an eligible hit hardware freezes the line and redirects to the
  MT6.6 continuation before firmware mirrors the mask. The stale
  result is discarded. The callback can change readiness. Its next
  snapshot is unarmed and selection applies the saved rotation once.
  Direct event waiters retain priority on line zero.
* Cached yields skip the mask read. Dispatch and return remain the
  later checkpoints. The new combinational path shares the experimental
  PLAIN controller and has no independent fault protection.

The direct MT5 receiver requires a published waiter and a drained
ordinary interrupt from a task bank. Arbitrary callbacks can update
kernel state and semaphore reservations. This change keeps those
callbacks in bank zero without another trap. Dispatching them into
a task bank would require a distinct handler ABI and a way to preserve
any outstanding selection. Neither is assumed here.

Use the MT6-007 busy setup with defaults, build mt3 and mt66_tail
and run CTest with `^(tail_|collision_|reject_23$)`. Repeat collision
tests in a separate busy build with `-DMT66_CHECK_BUSY=ON`. Seed
4378, offset 410 checks that the first claim actually occurred at
the new checkpoint. For traces add `+mt67` to the MT6.6 invocation
and use `+collision=N`. The SNAPSHOT message precedes CHAIN.

### MT6.7 simulation evidence, 2026-12-14

Based on RISCue 5c79602 and NexRT d147c11. Four banks with the
PLAIN simulator, Verilator 5.048, Clang 19.1.1, RV32IM_Zicsr ILP32,
C++20 -O3 -fvectorize -fslp-vectorize. The flags do not establish
SIMD generation. These are simulated cycles without physical timing
or formal bounds. With MT67 disabled, the MT6.6 busy and paced mt3
and both stress images matched byte for byte. The earlier controller
retains a constant false input in that configuration.

| Timer offset | MT6.6 pin to ACK | MT6.7 pin to ACK |
|---:|---:|---:|
| 409 | 93 | 93 |
| 410 | 328 | 240 |
| 457 | 281 | 193 |
| 521 | 217 | 129 |
| 522 | 216 | 216 |
| 600 | 138 | 138 |
| 609 | 129 | 129 |
| 610 | 320 | 320 |
| 740 | 190 | 190 |
| 801 | 129 | 129 |
| 802 | 297 | 297 |
| 810 | 289 | 289 |

The new read retires at cycle 524 in the unchecked busy image.
A pin at 521 arrives in time after synchronization. A pin at 522
waits for dispatch. At 410 the jump from the preceding offset
shrinks from 235 to 147 cycles. The later jumps at 610 and 802
remain. Offsets 521 and 522 used both firmware images on the new
simulator. The other MT6.6 values reuse recorded traces.

Across seeds 1001 through 1012 the new checkpoint fired twice
(1007 and 1009). Mean ACK fell from 396.78 to 396.33 cycles over
288 samples per image. Median 378, p95 590, p99 605 and maximum
608 were unchanged. MT6.6 used the prior traces.

* Seeds 1, 42 and 4294967295 exercise 60,000 randomized snapshots
  and 60,000 existing dispatch/return trials per tested width.
  Inputs include invalid destination registers, reserved bits, masks,
  pending decisions, unpublished state, wrong banks and event waiters.
* At offset 410 replacing 7E4615F3 with 7CE025F3 (legacy mask read)
  failed the snapshot assertion. Writing reserved bit zero with
  7E40D5F3 triggered the fatal check before task execution resumed.

* Passed 92 four-bank paced cases, 16 busy and directed cases,
  nine checked collisions, 58 host tests, 12 software benchmark
  cases and 46 static ELF audits. All three pipeline variants,
  StrictDoc, Sphinx with warnings as errors and manual checks
  passed. The disposable pipeline gate used the MT6.4 host timeout
  adjustments. Ten corrupted reports failed without changing CSVs.
* Each of 8, 16 and 32 banks passed 50 unit and rejection tests
  plus checked full_stress seed 42 with 64 handoffs and 24 ACKs.
  Full event and priority inheritance also passed seed 27 at 32 banks.
* Four-bank Verilator LCOV measured 12/12 lines and 8/8 branches
  in tail.svh, 273/285 and 161/186 in generated scheduler.svh,
  798/1143 and 664/1209 in mt3_core.sv. Totals include separate
  generated paths for paced, busy and checked builds. Coverlet
  measured 68.38% lines and 46.53% branches on the managed report
  path. RV32 firmware source coverage was unavailable.
* The continuous assignments in snapshot.svh had no LCOV line
  or branch counters. An independent instrumented rerun of the
  standalone trials covered all six toggle directions. Of 60,000
  commands, 52,600 signaled invalid and 7,400 signaled ready.

The standard seeds 27, 414 and 1057 produced identical MT6.6 and
MT6.7 summary metrics on both workloads. RAM, MT2 and MT6.7 ran
again. Other rows reuse historical data. Each row pools 72 IRQs.

| Busy design | Iterations/Mcycle | Mean ACK | p95 | Peak |
|---|---:|---:|---:|---:|
| RAM software | 557.84 | 1246.28 | 1999 | 2704 |
| MT2 software | 857.92 | 741.49 | 1178 | 1471 |
| MT6.6 | 1951.34 | 392.42 | 575 | 589 |
| MT6.7 | 1951.34 | 392.42 | 575 | 589 |

Busy throughput was 3.50 times RAM and 2.27 times MT2. Paced
throughput was 302.51 versus 301.91 and 302.24 respectively.
Direct transfers averaged eight cycles. Grant to application
averaged 1315.62 cycles checked and 634.00 unchecked.

## MT6-009 and MT6-010 interrupt tail-chaining

With MT67 disabled, MT6.6 is the default. Use
`-DMT66=OFF` to reproduce MT6.5. Standard production targets remain
unchanged. The firmware installs a nonzero aligned RV32 continuation
once before launch with `csrw 0x7e3,rs`. Reading this CSR in bank
zero returns the remaining rotation bit for the chained callback.
An unset vector preserves earlier firmware behavior. As with MT2,
firmware is trusted to supply valid executable addresses.

The final timer or fallback-yield poll can arm a single chain on a
miss. Existing MEIE, fast route, synchronized levels and round-robin
arbitration are unchanged. There is no new clock or interrupt queue.
At both checkpoints the controller freezes one line and restarts the
kernel stack from mscratch. Neither path fabricates another trap.

* At the 0x7c8 dispatch write, suppress the scheduler command and
  the selected-bank write together. Flush the associated read. The
  callback repeats selection with the original rotation request.
* On ordinary MRET, consume the posted decision and rank update
  once. Keep bank zero active and masked. Preserve the selected
  continuation including its parked marker. The callback selects
  again without rotating. Only a saved interrupt-enabled context or
  a known parked yield is eligible. The consumed decision counts in
  software dispatch metrics even if no task instruction retired.
* A hit at either checkpoint disarms the continuation. Fast entry,
  another trap or a completed return cannot carry authorization into
  the next service interval. Later arrivals use ordinary delivery.
* Source zero must remain available for direct delivery while an
  event waiter is published. The initial implementation chained this
  line during return on full_event_normal_414. It delivered the ACK
  but bypassed the required MT5 direct receiver. MT6-010 reserves
  this line at both checkpoints. The original assertion is retained.

### Reproduction

Use the MT6-007 busy setup below. Build mt3 and mt66_tail, then run
CTest with the expression `^(tail_|collision_|reject_22$)`.
For the standard paced build disable MT_BENCH_BUSY and run all tests.
Run `full_event_normal_414` to isolate the direct receiver regression.
For the additional software picker check set `-DMT66_CHECK_BUSY=ON`
in a separate busy build and use the mt3 image. This runs the picker
without the synchronization-only preemption lock workload. The
benchmark rejects transcripts marked `+picker66`.

For phase comparisons run the two busy images on the same MT6.6
simulator with seed 4378, ordinary routing and `+collision=N`. Use
`+mt66` only on the new image. CHAIN return=0 indicates deferral,
return=1 indicates consumption without activating the selected bank.
In a checked image instruction placement and offsets can differ.
For the separate twelve-seed sweep use `+mt66 +mt65 +mt64` with
the direct busy invocation in MT6-007, without a forced offset.

### MT6.6 simulation evidence, 2026-12-14

Starting revisions were RISCue db4d4d3 and NexRT b495b80. These are
PLAIN memory model cycles from Verilator 5.048 with Clang 19.1.1,
RV32IM_Zicsr ILP32, C++20 -O3 -fvectorize -fslp-vectorize. No
physical timing or SIMD measurement. RAM, MT2 and MT6.6 ran again
for seeds 27, 414 and 1057. Earlier benchmark rows use recorded
transcripts. Disabling MT66 reproduced the MT6.5 busy and paced
mt3 images, both stress images and generated CPU, scheduler and
checks byte for byte.

| Busy, 72 IRQs each | Iterations/Mcycle | Mean ACK | p95 | Peak |
|---|---:|---:|---:|---:|
| RAM software | 557.84 | 1246.28 | 1999 | 2704 |
| MT2 software | 857.92 | 741.49 | 1178 | 1471 |
| MT6.5 | 1951.44 | 392.40 | 575 | 589 |
| MT6.6 | 1951.34 | 392.42 | 575 | 589 |

Busy throughput was 3.50 times RAM and 2.27 times MT2. The change
from MT6.5 was under 0.01% for both throughput and mean ACK. Direct
transfers still averaged eight cycles. Paced throughput was 302.51
versus 301.91 for RAM. Paced mean ACK fell from 282.11 to 281.49
versus MT6.5 while p95 rose from 427 to 432. Grant to application
averaged 1315.62 cycles checked and 634.00 unchecked, both unchanged.

| Timer offset in cycles | MT6.5 pin to ACK | MT6.6 pin to ACK |
|---:|---:|---:|
| 409 | 93 | 93 |
| 410 | 689 | 328 |
| 457 | 642 | 281 |
| 600 | 499 | 138 |
| 609 | 490 | 129 |
| 610 | 489 | 320 |
| 740 | 359 | 190 |
| 801 | 298 | 129 |
| 802 | 297 | 297 |
| 810 | 289 | 289 |

The last sampled offsets accepted by the dispatch and return checks
were 609 and 801. The two-stage input must be visible before commit
at 612 and 804 respectively. A late pin can still miss a checkpoint.
This narrows the latency jumps without providing a worst-case bound.

For seeds 1001 through 1012 the 288 ACKs per image had means of
401.21 and 396.78 cycles, medians of 388 and 378, identical p95 of
590, p99 of 606 and 605, and peaks of 642 and 608 for MT6.5 and
MT6.6 respectively. This comparison reuses the MT6.5 traces.

* Seeds 1, 42 and 4294967295 exercised 60,000 randomized gate
  trials with malformed and repeated vector writes, masked entries,
  parked continuations, direct event waiters and stale authorization.
  There were 11,557 deferred and 8,761 return hits. At offset 457
  both replacing the install instruction 7E329073 with 00000013
  and writing a null vector with 7E301073 caused rejection.
* The checked picker profile uses +picker66. The initial +oracle66
  marker matched the unrelated Verilog +oracle prefix and triggered
  a priority assertion in an image without that workload.
* Checked 32-bank full_event and full_stress exceeded the original
  boot reserve during development. Disabling loop unrolling for
  full_event and enabling LTO for full_stress at this width left
  592 and 736 bytes respectively before the reserved stack.

* Passed 91 four-bank paced tests, 16 busy and directed cases, nine
  checked collision tests, 58 host tests, 12 software benchmark cases,
  46 static ELF audits and all three pipeline variants with the MT6.4
  host timeout adjustments. StrictDoc export, Sphinx with warnings as
  errors and manual checks passed. Nine corrupted transcripts were
  rejected with previous CSV files intact.
* Each of 8, 16 and 32 banks passed 46 unit and rejection tests,
  plus checked full_stress seed 42 with 64 handoffs and 24 ACKs.
  At 32 banks full_event and full_pi also passed normal seed 27.
* Repeated the three standalone seeds after adding a fatal install,
  masked dispatch and intervening trap. Verilator LCOV counted
  12/12 lines and 8/8 branches in tail.svh. The generated scheduler
  had 273/285 lines and 161/186 branches, the CPU 798/1140 and
  664/1209. These totals count separate paths for paced, busy and
  checked builds. Coverlet measured 68.65% lines and 46.90% branches
  on the managed report path. RV32 firmware source coverage was
  unavailable. Draft requirements remain simulation-only.

## MT6-008 final claim before selection

MT6.5 extends MT6.4 on the experimental pair only. Set `-DMT65=OFF`
for MT6.4. The new firmware requires the new core. The first timer
poll remains at 0x7e1. A second serialized `csrrwi rd,0x7e2,1`
can claim the existing synchronized round-robin source after accounting,
before the firmware commits a bank selection. It returns one on a hit,
zero on a miss. Preserve the frozen line in 0x7d5 until the next claim.

* A timer miss opens the second window. An early hit never opens it.
* A masked task ECALL following an unsuccessful direct yield can use
  the final window without a timer poll. A blocking ECALL cannot.
  This preserves the order between arming a waiter and posting a grant.
* The final poll closes the window on hit or miss. Trap replacement,
  return, reset and fatal state clear stale authorization. The gate
  uses the existing clock. The original MEIE, fast-vector, pending
  selection and result-register restrictions apply.
* NexRT bypasses cached selection after a hit. A callback may have
  changed readiness. Broadcast remains restricted to line zero.
  The late callback runs after the accounting sample. Its cycles
  belong to the next software interval and bank zero in hardware.
* Checked 32-bank full_burst and full_pi use -fno-unroll-loops to
  preserve the boot stack reserve. The four-bank benchmark is unchanged.

### Verification commands

Use the MT6-007 busy setup below with default options. Also build
`mt65_late` and include `late_` and `reject_21` in the CTest filter.
The three new directed cases use seed 4378. The timer offsets are
210 and 300 cycles. The yield test uses `+yield_gap +collision=167`
after the first tick. A LATE record identifies a final claim.
Use `+mt65` in addition to `+mt64` for the MT6.5 replay. Compare the
two images with the same MT6.5 simulator, without `+expect_late`
when measuring a miss. Its offset is relative to trap entry, not to
a particular point in the program. Changing firmware can move both
the poll and the next pin. Use the same offset for both images.

For a matching paced build use MT_BENCH_BUSY=OFF, build all targets
and run CTest with -V. For 8, 16 and 32 banks use the standalone tests
and rejection probes plus checked full_stress seed 42 in normal mode.
The benchmark command below includes MT6.5 and checks both firmware
flags in the CTest transcripts.

### MT6.5 evidence, 2026-12-14

Paired changes from RISCue 5f64fd9 and NexRT 9fabe64. Verilator 5.048,
Clang 19.1.1, RV32IM_Zicsr ILP32, C++20 -O3 -fvectorize -fslp-vectorize.
These are simulator cycles with the standard PLAIN memory model.
No physical timing or SIMD claim. Rebuilt and ran RAM, MT2 and MT6.5.
Earlier benchmark rows reuse recorded transcripts. Disabling MT65
reproduced MT6.4 mt3 busy and paced images, both stress images and
generated CPU, scheduler and checks byte for byte.

| Busy, 72 IRQs each | Iterations/Mcycle | Mean ACK | p95 | Peak |
|---|---:|---:|---:|---:|
| RAM software | 557.84 | 1246.28 | 1999 | 2704 |
| MT2 software | 857.92 | 741.49 | 1178 | 1471 |
| MT6.4 | 1955.77 | 377.31 | 577 | 599 |
| MT6.5 | 1951.44 | 392.40 | 575 | 589 |

The direct transfer mean stayed eight cycles. Busy throughput fell
0.22% and mean ACK rose 4.0% relative to MT6.4. Paced throughput
was 302.50 iterations/Mcycle versus 301.91 for RAM. Checked grant to
application averaged 1315.62 versus 1314.56 for MT6.4. Disabling the
software oracle gave 634.00 versus 645.44.

| First pin after trap, cycles | MT6.4 ACK | MT6.5 ACK |
|---|---:|---:|
| Fallback yield +167 | 648 | 311 |
| Timer +210 | 813 | 136 |
| Timer +300 | 723 | 202 |
| Timer +400 | 623 | 102 |
| Timer +409 | 614 | 93 |
| Timer +410 | 613 | 689 |
| Timer +411 | 612 | 688 |
| Timer +457 | 566 | 642 |
| Timer +600 | 423 | 499 |

The first check moved from cycle 208 to 240. The 210-cycle case
now uses that early check. The final timer poll retired at cycle
412, and the two-stage synchronized level had to be visible before
that edge. The first missed offset was 410 in this image. Subsequent
pins waited 76 extra cycles for ordinary delivery. This is a finite
measurement and cannot establish a worst-case bound.

In the separate 1001–1012 sweep (288 samples per image), mean ACK
fell from 407.84 to 401.21, p95 from 594 to 590, p99 from 608 to 606
and peak from 648 to 642. Seed 1009 now has a timer overlap 457
cycles after entry. The previous ECALL overlap moved with firmware
timing, hence the fixed-offset comparison.

* Four-bank paced suite 84/84, six busy worker cases, six directed
  cases, 58 host tests, 12 software benchmark cases and 45 static
  ELF audits passed. All three pipeline variants passed with the
  MT6.4 disposable host timeout adjustments. StrictDoc HTML, Sphinx
  warnings-as-errors and manual checks passed.
* The three late gate seeds 1, 42 and 4294967295 exercised 60,000
  trials, including early hits, missing early polls, malformed writes,
  blocking ECALLs, unmasked fallbacks, direct timers and stale returns.
  The 210-cycle case missed a forced retry failure because it used
  the first poll. At 300 cycles both mutating 7E20D5F3 to 00000593
  and to 7E2155F3 triggered rejection. Seven damaged benchmark
  transcripts were rejected without changing the prior CSVs.
* Each wider build passed 42 standalone and rejection cases and
  checked full_stress seed 42 with 64 task grants, one interrupt
  grant and 24 ACKs. At 32 banks full_burst initially exceeded the
  boot stack boundary. With unrolling disabled the checked burst and
  priority inheritance images leave 976 and 944 bytes of margin. Both passed
  normal seed 27 with the unchanged simulation limit.
* Four-bank Verilator LCOV including standalone tests recorded
  10/10 lines and 2/2 branches in late.svh, 160/166 and 97/108
  in the generated scheduler, 528/752 and 442/802 in the CPU.
  Coverlet measured 69.23% lines and 47.42% branches on the managed
  report path. RV32 source coverage was not measured.

## MT6-007 ordinary timer collisions

Use MT6.4 with matching NexRT firmware. This adds a one-shot window
to the single-hart experiment and is on by default. Set `-DMT64=OFF`
to rebuild MT6.3. Turning off MT63, MT62 or MT61_DIRECT also disables
the new path. A core built without this CSR cannot run the MT6.4 image.

On MT6.3 a held external line arriving during timer drain or early
in the masked handler had to wait through selection, return and a
second entry. MT6.4 opens a window on an ordinary task-to-kernel
timer entry. Once the kernel reconciles time and validates the stack,
it executes `csrrwi rd,0x7e1,1`. The serialized instruction returns
one if MEIE is set and a synchronized line is pending at retirement.
A hit advances the existing round-robin arbiter once and freezes the
source in 0x7d5. The timer callback path calls that handler before
dispatch and preserves rotation, the saved PC and the original cause.
This uses the existing clock and level handshake. No pin queue is added.

A miss returns zero and closes the window. A later level must stay
asserted through its ordinary ACK. A direct timer switch bypasses the
kernel. Fast routing keeps its own entry and the poll returns zero.
An ordinary poll outside the window, from a task, with MIE set, with
selection pending, with a discarded result or with a wrong operand
fails closed. This protocol assumes trusted firmware.

### Reproduce the collision checks

From the RISCue root with the normal MT6 dependencies below, use a
fresh build. The CTest runs include three placement tests, a task CSR
rejection and three seeded 20,000-trial gate and arbiter tests.

```sh
set -e
test -d ../rtos
test -d experiments/mt6
build=$(mktemp -d)
test -d "$build"
cmake -S ../rtos -B "$build" -G Ninja -DRTOS_TARGET_ID=riscue-mt6 \
  -DRISCUE_ROOT="$PWD" -DBANKS=4 -DMT_BENCH_BUSY=ON
cmake --build "$build" -j 3 --target mt3 mt64_window
ctest --test-dir "$build" --no-tests=error -j 3 -V -R '^(window_|collision_|reject_20$)'
i="$build/mt6/periodic/resident/shared"
test -d "$i/obj"
for seed in $(seq 1001 1012); do
  "$i/obj/Vtb" +image="$i/mt3.hex" +symbols="$i/mt3.sym" +seed="$seed" \
    +normal +mt3 +direct61 +busy61 +mt63 +mt64 +trace_irqs \
    +verilator+coverage+file+"$build/$seed.dat" >"$build/$seed.log"
done
```

A MERGE record measures pin to claim retirement. ACK_SAMPLE measures
pin to visible store on every path. The legacy first_sum field counts
claim retirement for a merged delivery since no separate trap occurs.
For the MT6.3 baseline repeat with `-DMT64=OFF`, omit `+mt64` and
use target mt3 alone. The phase tests pin the first level to an MTIP
offset. Subsequent intervals use seed 4378 so all 24 fit. Seed 1009
works for the ordinary replay but delaying its first IRQ until MTIP
left just 20 before worker completion.
### MT6.4 simulation evidence, 2026-12-14

Paired changes on RISCue 07502de and NexRT f164991, Verilator 5.048,
Clang 19, RV32IM_Zicsr ILP32, C++20 -O3 -fvectorize -fslp-vectorize.
These flags enable optimization. No SIMD or timing closure claim.
Fresh RAM, MT2 and MT6.4 runs. MT6 through MT6.3 use historical
transcripts. Rebuilding MT6.3 with MT64 off reproduced the busy and
paced mt3 images, both stress images and generated CPU and scheduler
RTL byte for byte. Diagnostic trace hooks differ in older testbenches.

| Busy profile | Cycles | Iterations/Mcycle | Mean ACK | p95 | Peak |
|---|---:|---:|---:|---:|---:|
| Software RAM | 917830.67 | 557.84 | 1246.28 | 1999 | 2704 |
| Software MT2 | 596789.00 | 857.92 | 741.49 | 1178 | 1471 |
| MT6.3 | 261556.00 | 1957.52 | 375.11 | 577 | 599 |
| MT6.4 | 261789.00 | 1955.77 | 377.31 | 577 | 599 |

The ordinary three-seed busy run costs 0.09% more cycles than MT6.3.
Direct transfer still takes eight cycles on average. Paced MT6.4
delivers 302.53 iterations/Mcycle against RAM's 301.91 with mean ACK
281.49 versus 989.17. With the software picker cross-check enabled,
grant to application averages 1314.56 cycles, down from 1342.75.
Without that check it averages 645.44, up from 645.19.

In the separate 1001–1012 sweep (288 ACKs each), the pin at seed
1006 led timer entry by three cycles. Its ACK dropped from 1010 to
313. At seed 1009 the pin followed entry by 37 cycles and its ACK
dropped from 970 to 273. Both logged a single merged claim. The
pooled mean moved from 412.75 to 407.84 cycles, p95 stayed 594 and
p99 stayed 608. The new peak of 648 at seed 1009 occurred during
an ECALL. These samples provide no worst-case execution time bound.

| First pin offset from MTIP | MT6.3 firmware | MT6.4 firmware |
|---|---:|---:|
| 38 | 969 | 272 |
| 210 | 797 | 813 |
| 600 | 407 | 423 |

For the phase comparison run both busy images with the MT6.4 simulator,
`+seed=4378 +normal +mt3 +direct61 +busy61 +mt63 +trace_irqs` and
`+collision=N`. Only MT6.4 issues the poll. In this image it retires
208 cycles into the first timer. Missing it costs 16 cycles at the two
later offsets. The permanent 0, 37 and 600 tests measured 310, 273
and 423 cycles and completed all 24 ACKs. The check at 600 requires
standalone delivery. A second poll or nested handler was not tested.

#### Verification scope

* Four banks passed 80 paced suite cases, nine busy and directed cases
  and three standalone window tests. The window tests sampled 60,000
  trials across seeds 1, 42 and 4294967295 with 7,064 claims. Cases
  include missing enable, short synchronization, consumed windows,
  pending dispatch, bad operands, return registers and source arbitration.
* Each of 8, 16 and 32 banks passed 38 control, I/O, bookkeeping,
  readiness, differential, clock and rejection tests plus checked
  full_stress seed 42. All had 64 task grants, one IRQ grant and
  24 ACKs. The router gate test is bank independent. The large checked
  workloads have different costs. Their peaks were 2489, 3609 and 7839.
* Twelve RAM/MT2 benchmark cases, 58 NexRT host tests, 45 static ELF
  audits and all three pipeline variant gates passed. The disposable
  gate copy increased host timeouts from 30 to 180 and 900 to 3600
  seconds. No simulated cycle limits changed. StrictDoc HTML export,
  Sphinx warnings-as-errors and manual checks passed.
* At offset 37 replacing 7E10D5F3 in the busy hex with 00000593
  (force miss) failed the merge assertion. 7E1155F3 (operand two)
  failed at retirement. Six malformed transcript trials rejected
  missing flags and corrupt counts or sums without changing prior CSVs.
* Verilator LCOV, four-bank suite plus busy and standalone tests,
  hit 3/3 lines and 2/2 branches in collision.svh, 140/146 and
  93/104 in generated scheduler.svh, 526/752 and 441/802 in the
  integrated core. Coverlet on the managed .NET 10 report path
  measured 69.53% lines and 48.21% branches. RV32 kernel source
  coverage and physical hardware remain unmeasured.

## MT6-006 firmware and latency measurements

MT6.3 runs with `-DMT64=OFF` on MT6.2 RTL. Use `-DMT63=OFF`
for the original MT6.2 path. Disabling MT62 or MT61_DIRECT also disables
MT6.3. No new CSR, clock, state element or board feature is required.

* Guard validation retains four volatile word comparisons on both banks.
  An RV32 register constraint lets the compiler reuse the expected value.
* The ordinary external IRQ entry specializes cause decoding when visible
  time has not advanced. If a tick is pending the normal reconciliation
  runs first. IRQ claim, callback and application ACK endpoints are unchanged.
* TIMEH, TIME and TIMEH with rollover retry read the same mtime value as
  the original timer loads. This substitution is specific to RISCue.
* A nonrotating reference decision visits registered threads once in
  age order. It retains an eligible incumbent on ties. The donor scan
  runs out of line. This optimization applies to the software oracle.
  Hardware still selects the winning bank.

The paired benchmark below adds `full_stress_measured` for MT6.2,
MT6.3 through MT6.7. It uses the same interrupt schedule, application and RTL scoreboard
as `full_stress` with RTOS_MT3_CHECK off. The CSV field
`stress_grant_to_app` is checked and `measured_grant_to_app` excludes
the oracle. Blank cells mean the experiment was not run for that profile.
The old four- and five-profile reports need new transcripts for the
additional rows. The +mt63 CTest argument records the build selection.

## MT6-005 resident bookkeeping

For the previous releases use `-DMT62=OFF` for MT6.1 or
`-DMT61_DIRECT=OFF` for MT6. All additions are in the build-local PLAIN
overlay. No protected state, new clock domain or memory port is implied.
The testbench and standalone models reuse the existing Verilator graph.
The bank index already selects the GPR file, so this experiment extends
the same retirement logic without another scheduler or an MMIO driver.

| Machine CSR | Contract |
| --- | --- |
| 0x7da | Active Thread pointer. Zero in kernel and fast banks. |
| 0x7db, 0x7dc | Inclusive SP floor and top in bytes. |
| 0x7dd, 0x7de | Active cycles low and high, modulo 2^64, high-low-high read. |
| 0x7df | Masked CSRRW with zero returns and clears this task's credit. |
| 0x7e0 | Masked CSRRWI 1 requests the mutex and 2 releases it. Returns prior owner bank or zero. |

Bank zero writes identity and limits for the selected bank before PC
publication. Initial SP must match top. Subsequent SP writes are checked
before retiring, including the idle bank. Bounds do not police arbitrary
stores. NexRT keeps its four guard words. The counter charges a nonfatal
clock edge to the pre-edge resident bank, including stalls and refill
but excluding fast and kernel execution. It is independent of the
existing kernel metrics, whose attribution includes trap overhead.

A posted grant sets one pending bit at retirement. Duplicate grants are
fatal. A timed take claims its bit in one instruction after resumption.
Ready and state mirrors are still required. The checked oracle and
multi-wake timer work can scan tasks. MT6.1 already used constant-time
software reservation bits, so the change moves ownership into RTL.

One nonrecursive mutex tracks a donor set by bank until owner release.
Contenders remain runnable and yield between retries. The MT3 tournament
uses the maximum live donor and owner base priorities. The independent
software mirror serves snapshots and checked comparisons. Unlock clears
donations before rescheduling. No nested locks, owner death, blocking
owners, cancellation, fairness guarantee or multiprocessor protocol.
The combinational maximum and indexed state can affect timing and area.
No FPGA frequency or resource claim follows from these simulations.

Use CTest filters `^full_pi_` for priority inversion, recursion, nonowner
release and cycle reads, `^reject_1[789]$` for bounds and invalid command
probes and `^bookkeeping_` for randomized grant, cancellation, ownership
and counter checks. Run the complete suite to include earlier timer,
routing, context and semaphore tests.


## MT6-004 direct commands

The paired `riscue-mt6` simulation enables direct switching by default. Configure
`-DMT61_DIRECT=OFF` to run the MT6 firmware on the same CPU. Both reuse
the MT3 priority and rotation tournament, MT4 ready mask, MT5 periodic
clock and MT6 grant arbitration. New state in direct.svh is unprotected
and synchronous with the pipeline. This experiment requires trusted
single-hart PLAIN firmware, fixed resident tasks and masked commands.

| Write with nonzero destination register | Effect |
| --- | --- |
| CSR 0x7d8, operand 1 | Yield to the rotating winner if parked |
| CSR 0x7d9, operand 4 through 7 | Post once and bypass bank zero when the granted sleeper wins |

These CSRRW/CSRRWI operations return a switch bit to the issuing bank
at retirement. A switch saves its sequential PC and masked interrupt
state, commits the result to that bank, flushes younger fetches and
redirects to the winner. The first refill consumes the decision. The
receiver checks both stack guards and restores NexRT's current pointer
before enabling interrupts. Checked images also compare Scheduler::pick.
The grant receiver reserves and consumes its token locally. A suspended
sender never rereads shared status to determine whether it succeeded.

The caller must follow an unsuccessful yield command with NexRT's
masked yield ECALL. This parks its continuation until ordinary mret or
a direct return. The kernel handles first entry, arbitrary interrupted
PCs, self selection and pending timer publication. A zero post switch
bit still means the command was issued. Read the existing status and
grant CSRs under the same mask, without reposting. An ISR stays in
bank zero for the usual return selection.

## Reproduce the scheduler comparison

Use .NET 10, CMake/Ninja, Verilator and the MT5 cross tools on Linux.
From this repository's root with NexRT in ../rtos run

```bash
set -eu
test -d experiments/mt6 && test -d ../rtos/ports/riscue || exit 1
test -d "${TMPDIR:-/tmp}"
results=$(mktemp -d)
test -d "$results"
dotnet run --file experiments/mt6/Benchmark.cs -- "$PWD" ../rtos "$results"
dotnet run --file experiments/mt6/Benchmark.cs -- --report "$results"
```

The runner builds separate four-bank images, selects ordinary interrupts
and writes verbose CTest logs, summary.csv and histogram.csv. Reuse the report command
to check captured logs. Use a fresh results directory for a new run.
RAM uses the original CPU and software context save. MT2 keeps the
software picker with resident registers. MT6 through MT6.7 use the mt3
two-worker image with firmware selection checks disabled. Each seed
(27, 414, 1057) injects 24 held levels relative to the last ACK.
Corresponding phases can differ. The paced workload sleeps one tick
every eighth iteration (128 iterations total). MT_BENCH_BUSY enables
512 iterations with a yield each time. Direct builds require at least
400 direct transfers out of 512 and zero idle or sleep activity here.
Fast-route regression tests force the first interrupt during kernel
service to retain nesting coverage as ECALLs become rarer.

Throughput counts completed worker iterations per million simulated
cycles including startup, ticks and interrupts. DIRECT measures from
the switching instruction's retirement to the next bank's first
retirement. It omits the C++ wrapper and receiver bookkeeping.
HANDOFF measures a separate stress image from task grant
to the visible application store after hardware_take returns. Neither
metric predicts application response under arbitrary workloads.
ACK samples span issue to visible mailbox update. Histogram bins are
exact cycle counts. Each row uses nearest ranks over 72 pooled IRQs.
The p99 is the largest observation at this sample size. The parser
checks every seed count, sum and maximum against its testbench record.
Earlier logs without ACK_SAMPLE records require a fresh run.

### MT6.3 simulation on 2026-12-14

Changes over RISCue f0ee8b2 and NexRT 5dbb340, both experimental/mt6.
Rebuilt RAM, MT2, MT6.2 and MT6.3. Older MT6 and MT6.1 CSV rows reuse
the archived MT6.2 campaign. MT6.2 firmware bytes matched the prior
busy, paced and checked stress images. The paired builds use identical
MT6.2 RTL. No production pipeline sources changed.

| Busy firmware | Mean cycles | Iterations per million | IRQ mean | p50 | p95 | Peak |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| RAM software | 917830.67 | 557.84 | 1246.28 | 1226 | 1999 | 2704 |
| MT2 banked software | 596789.00 | 857.92 | 741.49 | 731 | 1178 | 1471 |
| MT6.2 | 272991.33 | 1875.52 | 456.36 | 426 | 658 | 854 |
| MT6.3 | 261556.00 | 1957.52 | 375.11 | 318 | 577 | 599 |

On seeds 27, 414 and 1057 throughput was 3.509 times RAM and 4.37%
above MT6.2. Direct yields took eight cycles for 1520 of 1536 attempts.
The paced comparison saw 423093 versus 423127.67 cycles and mean ACK
281.82 versus 351.49 on MT6.2. The total includes startup. The number
of tick boundaries and IRQ phases varies with firmware.

A second busy sweep used consecutive seeds 1001 through 1012, 288 IRQs
per profile. MT6.3 beat MT6.2 on all 12 means. Pooled mean, p95 and p99
were 412.75, 594, 608 versus 460.69, 650, 674. Peaks increased on two
seeds, to 1010 on 1006 and 970 on 1009. The largest MT6.2 sample was
882. The standard three seeds alone understate the observed tail.

| Grant to application, 192 posts | MT6.2 mean | MT6.3 mean | MT6.2 peak | MT6.3 peak |
| --- | ---: | ---: | ---: | ---: |
| Checked | 1450 | 1342.75 | 1450 | 3106 |
| Without software oracle | 661.50 | 645.19 | 1386 | 1350 |

In the seed 27 replay, 62 checked MT6.3 grants took 1286 cycles.
Two overlapped a timer trap and took 3098 and 3106 cycles. MT6.2
had no timer overlap in those 64 checked grants. Without the oracle,
each revision had one timer overlap and 63 ordinary grants. The
ordinary transfers fell from 650 to 634 cycles.

The two additional busy IRQ peaks also overlapped timer service.
At seed 1006 the external line rose at stamp 121461. The timer trap
at 121464 preceded MEIP at 122213. Seed 1009 entered the timer trap
at 121535 with the line rising at 121572 and MEIP at 122284.
These historical results identified timer and external interrupt overlap as
the motivation for MT6.4. See the new sweep above.

Reproduce the additional IRQ sweep by setting MT3_SEEDS to the
semicolon-separated integers 1001 through 1012 in separate four-bank
busy builds, MT64 OFF with MT63 OFF and ON. Run CTest with `-V -R '^mt3_normal_'`.
For a diagnostic replay add `+trace_irqs` to the printed simulator
command. The trace logs the external level, trap, cause and active bank.
Interpret cause only on a trap. For the task post trace add
`+trace_grants` to either full_stress command at seed 27. Samples count
timer and external traps observed during each grant interval.

#### MT6.3 verification scope

* Verilator 5.048, Clang 19, RV32IM Zicsr ILP32, C++20, -O3 with loop
  and SLP vectorization enabled. The 32-bank stress images also use
  -fno-unroll-loops. No SIMD or physical timing claim.
* Passed 79 four-bank cases, six busy cases, 37 component and negative
  tests at each of 8, 16, 32 banks, and seed 42 checked stress at each
  wider width. The 32-bank case completed 3826779 cycles, 26 running
  timer preemptions and 64 direct posts. Trace-only instrumentation was
  added after the suite and exercised in separate diagnostic replays.
* All 49 ELF audits, 58 host tests, StrictDoc export, Sphinx and manual
  checks passed. QEMU virt tested the RV32 nonrotating oracle against
  independent scores for 400000 choices. Each width caught a deliberate
  inverted tie preference. See NexRT docs/mt2.rst for seeds and commands.
* Report mode consumed individually built CTest logs. Five malformed
  reports failed and preserved both CSVs. Coverlet measured 69.84%
  line and 49.31% branch coverage of Benchmark.cs in report mode.
  The full automated build invocation was not measured end to end.
  The host scheduler test covered 82.73% of lines and 92.22% of branches
  in scheduler.hpp with the host profile. This excludes MT6.3 code.
  No target C++ source coverage was collected. Four-bank Verilator
  coverage for the unchanged generated selector was 101/104 lines and
  90/96 branches across paced and busy build paths including duplicates.
  These results do not establish a worst-case response bound.

### MT6.2 results on 2026-12-14

Paired changes over RISCue ba6b057 and NexRT 40794c5. Fresh four-bank
ordinary IRQ runs, three seeds per row. Cycle fields are simulated.
ACK percentiles are exact nearest ranks, with p99 equal to peak here.

| Profile | Mean paced cycles | Mean busy cycles | Busy iterations per million | Busy ACK mean | p50 | p95 | p99 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| RAM software | 423963.67 | 917830.67 | 557.84 | 1246.28 | 1226 | 1999 | 2704 |
| MT2 banked software | 423503.00 | 596789.00 | 857.92 | 741.49 | 731 | 1178 | 1471 |
| MT6 | 422787.00 | 393174.00 | 1302.22 | 574.46 | 538 | 889 | 908 |
| MT6.1 | 422864.00 | 275026.67 | 1861.64 | 431.67 | 407 | 648 | 659 |
| MT6.2 | 423127.67 | 272991.33 | 1875.52 | 456.36 | 426 | 658 | 854 |

Busy throughput reached 3.362 times RAM and 2.186 times banked software.
The extra 0.75% over MT6.1 coincided with three more direct yields over
1536 attempts (1515 total, eight cycles each). Interrupt phases differ.
Paced throughput was within 0.3% of RAM. Paced ACK mean was 351.49
cycles versus 989.17 for RAM. Isolate IRQ phase and checked oracle costs
before attributing individual latency changes to specific circuitry.

The checked image measured 192 task posts per design. MT6.2 averaged
1450 cycles from grant to application versus 1274.19 on MT6.1 and
1917.56 on MT6. Its peak was 1450 versus 2818 and 3446 respectively.
Direct transfer itself took eight cycles. The checked path includes
software priority comparisons and guard validation.

#### Verification scope

* Verilator 5.048, Clang 19 RV32IM Zicsr ILP32, C++20, -O3 with loop
  and SLP vectorization enabled. No SIMD claim. The 32-bank full_stress
  build additionally disables loop unrolling. All 45 ELF audits passed.
* Four banks passed 73 original and extended cases plus three new
  bookkeeping cases in a separate build. Six busy fast/ordinary cases
  passed. The inversion profile passed both routes for all three seeds.
  Each of 8, 16 and 32 banks passed 34 component/probe tests plus the
  three bookkeeping cases and one normal full_stress run at seed 42.
  At those widths the latter took 1647331, 1803215 and 3826267 cycles,
  with 17, 17 and 27 running timer preemptions and 64 grants each.
* Reproduce with the paired Ninja build, BANKS set to each width,
  MT3_SEEDS=42 for wide full_stress_normal_42, and the default seeds
  for the four-bank suite. The standalone bookkeeping model exercised
  50000 transitions per width and seed (1, 42, 4294967295). Removing
  the donor bit update in a disposable four-bank build failed seed 42
  at simulation time 84. Five damaged ACK logs were rejected without
  replacing summary.csv. The report command consumed separately built
  CTest logs. The full automated build command was not run end to end.
* Verilator line/branch points in the standalone bookkeeping include
  were 22/24 and 14/14 at each width. The standalone test seeds identity
  only. Integrated bounds logic is emitted into scheduler.svh and
  checks.svh. Across four-bank paced and busy build paths the generated
  selector hit 101/104 and 90/96 points, including duplicate source paths.
  Coverlet report-only coverage was 72.54% lines and 53.57% branches.
  No RV32 C++ source coverage, formal proof or physical timing results.
* The three baseline pipeline variants passed including 24 replay cases.
  Disposable host wrappers allowed 180 s per replay and 3600 s per group.
  Simulation cycle limits stayed unchanged. StrictDoc and Sphinx passed.
  NexRT host tests passed 57/58 initially. The dual_gate timeout passed
  in isolation in 14.01 s with its original 20 s limit after two more
  CTest timeouts under load.

### MT6.1 comparison on 2026-12-14

Based on RISCue 4fa0864 and NexRT 73e6670 with MT6-004 and NXR-MT6-004.
Ubuntu 24.04, Verilator 5.048, Clang 19.1.1, RV32IM Zicsr, C++20,
-O3 with loop and SLP vectorization enabled. Each row uses three
normal-route runs per workload. The ACK columns describe 72 busy
workload interrupts per row. All timings are simulated cycles.

| Profile | Mean paced cycles | Mean busy cycles | Busy iterations per million cycles | Mean ACK | Peak ACK |
| --- | ---: | ---: | ---: | ---: | ---: |
| RAM | 423963.67 | 917830.67 | 557.84 | 1246.28 | 2704 |
| MT2 | 423503.00 | 596789.00 | 857.92 | 741.49 | 1471 |
| MT6 | 422787.00 | 393174.00 | 1302.22 | 574.46 | 908 |
| MT6.1 | 422864.00 | 275026.67 | 1861.64 | 431.67 | 659 |

Hardware switched directly on 1512 of 1536 busy yields. Each run
had 504 direct transfers and ten ECALL returns, including eight
fallback yields. Direct transfers averaged 8.04 cycles with a peak
of 12. Whole-run cost was 537.16 cycles per iteration, including
worker code, guards, reconciliation, interrupts and startup. The
paced workload took 77 more cycles per run on average than MT6.
Clock rate, critical paths and physical memory delays are unmeasured.

The original fast-route pilot missed nested IRQ coverage at seed 27.
Injecting the first fast IRQ during bank-zero execution preserves
the required assertion. A second issue affected direct MEIP wakes.
The masked sleep continuation has to defer to wait_external when its
event bit is armed. Treating that wake as a semaphore grant stopped
the receiver. The checked event and burst cases exercise this distinction.
The 60-second software simulation timeout was increased to 360 seconds
without changing the five-million-cycle limit. The full stress cases
allow 1500 seconds of host time.

### MT6.1 stress and verification

Each checked image delivered 64 direct task grants, one ordinary
interrupt grant, 24 IRQ acknowledgements and a timeout. All task grants
took eight cycles to first receiver retirement. Application markers
include the checked scheduler comparison, which scans the registry,
and may include interrupts. The following finite sample is specific
to this workload. Peak values are observed maxima.

| Banks | Seeds | Busy timer preemptions per run | Mean grant to application | Peak |
| ---: | --- | ---: | ---: | ---: |
| 4 | 27, 414, 1057 | 17 | 1274.19 | 2818 |
| 8 | 42 | 17 | 1488.13 | 3710 |
| 16 | 42 | 17 | 1798.00 | 1798 |
| 32 | 42 | 25 | 3420.88 | 10494 |

At four banks the corresponding checked MT6 software return path
averaged 1917.56 cycles to the marker with a peak of 3446. This
comparison still uses MT6 hardware semaphores in both cases. The RAM
benchmark measures yields and ordinary interrupts only.

The four-bank suite passed 64/64, plus 6/6 busy firmware runs. At
each additional width run the non-firmware filter in the MT6-003
section below, adding `control_` to the expression and `+direct61` to
the Vtb arguments. All 31 checks and one firmware run passed per
width. The standalone control tests ran separately where necessary.
Replay the control campaign from each build directory with

```bash
set -eu
test -d mt6/control
for seed in 1 42 4294967295 $(seq 1001 1064); do
    mt6/control/Vdirect_test +seed="$seed" +verilator+coverage+file+mt6/sweep.dat
done
```

The control test substitutes inputs for the timer and selector. Across
268 runs it compared 13400000 randomized steps, including 797632 yield
switches, 98521 post switches and 1676610 malformed operands. Seed 42
at four banks detected four separate mutations. Ignoring the deadline
failed at step 134, ignoring the saved interrupt mask at 34, suppressing
rotation at simulation time 3 and keeping a stale parked bank at 22.

Verilator line and branch counts use seeds 1, 42 and 4294967295 for
the unit models and the integrated profiles above. The standalone
direct.svh hit 19/19 lines and 14/14 branches at every width. Generated
scheduler.svh reached 46/46 and 36/36 at four banks and 46/46 and
30/36 elsewhere. The four-bank generated CPU reached 259/365 and
226/399. The target firmware was uninstrumented. All 37 ELF symbol
audits passed. Coverlet 10.1.0 measured 69.04% lines and 53.19%
branches for the C# report replay. The individual build and test
commands were run separately from the report. Missing, duplicate and
incorrect IRQ records were rejected. Native AOT restore flagged
ILCompiler 10.0.13 (NU1903). The helper uses managed .NET 10.

The baseline pipeline matrix passed all three variants including 24
replay cases with extended host allowances in a disposable copy after
the 30-second scenario 11 timeout. The 58 host checks passed across
runs. mutate_anchors exceeded its 30-second limit under load and
passed in 14.71 seconds on isolated rerun. No physical qualification
or production configuration change is implied.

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
the next accepted MEIP or successful timer-side claim. Only source zero can broadcast to wait_external.
In ordinary mode sources 1 through 3 use kernel handlers. Select ordinary
routing for kernel services. Installing the legacy 0x7c5 fast vector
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

## Historical MT6-003 simulation evidence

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

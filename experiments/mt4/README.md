# RISCue MT4 hardware readiness

MT4-001 is a trusted M-mode single-hart PLAIN RV32IM simulation.
Its overlay connects a retained ready set to the MT3 comparator and
reuses the MT2 register banks and preservation checks. Base CPU and MT3
builds keep their interfaces. Use matching NexRT requirement NXR-MT4-001.

## Kernel interface

Bit i maps to application bank i+1. Idle N and fast N+1 have no mask
bits. Only bank zero issues these commands after seeding.

| CSR | Contract |
| --- | --- |
| 0x7c7 | MT3 priority descriptor for each permanent slot |
| 0x7c8 | Dispatch with only rotation in bit 31. Hardware supplies readiness |
| 0x7c9 | Read pending bank |
| 0x7ca | Initialize once with nonempty seeded application mask |
| 0x7cb | Sleep outgoing application until absolute tick |
| 0x7cc | Finish outgoing application, write zero |
| 0x7cd | Publish absolute logical tick |
| 0x7ce | Read retained ready bits |
| 0x7cf | Broadcast ordinary IRQ to current event waiters, write zero |
| 0x7d0 | Wait on outgoing application for broadcast or absolute timeout |

NexRT converts mtime to logical ticks starting at zero. Forward steps
fit 0..INT32_MAX and waits fit 1..INT32_MAX across wrap. A retired tick
compares every sleeping deadline. Trap order serializes timeout and IRQ.
The first release clears the wait. Broadcast edges have no queue.
An ordinary interrupt calls the device handler before broadcast. Fast
entry only acknowledges the device. A pending decision freezes changes
until ordinary mret. Invalid commands stop the CPU. Killed writes have
no effect.

Ready, sleeping and event masks, one 32-bit deadline per slot, the clock
and initialization bit are unprotected synchronous registers. Decode,
comparators and the selector are shared logic. There is no additional
clock domain, autonomous timer, SMP, PMP, dynamic reuse or protection
against hardware faults. Area and critical path require synthesis.

## Replay

Use the MT3 pinned environment from the RISCue root with an existing
native Linux scratch directory and the sibling NexRT checkout.

```bash
test -d "$out" && test -d ../rtos/ports/riscue && test -d experiments/mt4 || exit 1
for n in 4 8 16 32; do
  b="$out/mt4-$n"
  cmake -S ../rtos -B "$b" -G Ninja -DRTOS_TARGET_ID=riscue-mt4 \
    -DRISCUE_ROOT="$PWD" -DBANKS="$n" || exit 1
  test -d "$b/mt4/shared" || exit 1
  cmake --build "$b" -j2 || exit 1
  ctest --test-dir "$b" -V -j2 > "$out/mt4-$n.log" || exit 1
  verilator_coverage --write-info "$out/mt4-$n.info" \
    "$b/mt4/"ready.*.dat "$b/mt4/shared/"*.dat || exit 1
done
```

The shared harness retains the name mt3 for the two-worker image.
All four images use MT4. The full image fills all application banks.
The full_checked and full_event images compare eligibility and selection
against NexRT. The event case changes priority and rejects invalid waits.
The monitor requires an armed broadcast on the ordinary route and none
on the fast route.

The four widths passed 172/172 CTest cases including 600000 randomized
transitions against a 64-bit time model and 600000 MT3 selector decisions
(seeds 1, 42 and 4294967295). Verilator 5.048 reported 42/43 lines and
105/108 branch points per width in mt4_ready.sv. At four banks seed 42
detected four separate mutants. Late expiry, accepting killed writes
and accepting pending writes failed directed checks. Waking ordinary
sleepers on IRQ failed at randomized step 296. All 16 ELF audits passed.
These are simulation results. No new formal or physical qualification.

# The direct path has no kernel mret. Check all restored registers at
# the handoff edge, and require the selector to settle before retirement.
hook("if (valid && insn==32'h30200073) begin"
     "if ((valid && insn==32'h30200073) || `ENGINE.mt5_consume) begin")
hook("int unsigned sleeps, advances, event_arms, event_releases;"
     [=[int unsigned sleeps, advances, event_arms, event_releases;
    int unsigned direct_count, pin_to_bank;
    // A held level can retrap and be acknowledged later by bank zero.
    // Require the direct receiver itself to service it under the mask.
    int unsigned ack_owner;
    always @(posedge clk) if (rst_n && !fatal) begin
        if (ack_owner!=0) begin
            if (dut.plain.core.impl.active!=ack_owner ||
                dut.plain.core.impl.s.mie_global || dut.plain.core.impl.n.trap_pulse)
                $fatal(1,"direct receiver left masked context before ACK");
            if (!irq) ack_owner=0;
        end
        if (dut.plain.core.impl.mt5_tick) advances++;
        if (dut.plain.core.impl.mt5_take) begin
            assert(irq && normal && !dut.plain.core.impl.mt3_pending);
            ack_owner=dut.plain.core.impl.mt3_winner;
            if ($test$plusargs("full_burst")) assert(acks>0 && acks<9);
            direct_count++;
            event_releases++;
            pin_to_bank+=cycles-issued+1;
        end
    end]=])
hook("12'h7cd: advances++;" "12'h7cd: $fatal(1,\"software tick in MT5\");")
hook("$display(\"PASS banks=" [=[if (direct_count!=($test$plusargs("full_burst") ? 8 :
                    ($test$plusargs("full_event") && normal ? 1 : 0)))
                    $fatal(1,"missing or spurious MT5 handoff");
                $display("MT5 direct=%0d pin_to_bank=%0d",direct_count,pin_to_bank);
                $display("PASS banks=]=])
set(tb5 "${core}")
file(READ "${CMAKE_CURRENT_SOURCE_DIR}/tests/monitor.svh" core)
hook("assert(`MT3.active==0 || `MT3.active==`MT2_BANKS+1);"
     "assert(`MT3.active==0 || `MT3.active==`MT2_BANKS+1 ||
             (`MT3.mt5_consume && trap && `MT3.active==chosen && !`MT3.s.mie_global));")
hook("assert(valid && insn==32'h30200073);"
     "assert((valid && insn==32'h30200073) || (!valid && `MT3.mt5_receiver==chosen));")
file(CONFIGURE OUTPUT "${out}/monitor.svh" CONTENT "${core}" @ONLY)
set(core "${tb5}")

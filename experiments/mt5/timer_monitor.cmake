# Same start and stop points on MT5 and MT6. Count only timers taken
# out of idle with work ready. MRET is a kernel retirement.
hook("module tb;" [=[module tb;
    int unsigned timer_start, timer_wakes, timer_sum, timer_direct;
    always @(posedge clk) if (rst_n && !fatal && probe==0) begin
        if (dut.plain.core.impl.mt5_accept &&
            dut.plain.core.impl.active==`MT2_BANKS && |dut.plain.core.impl.mt4_mask) begin
            assert(timer_start==0);
            timer_start=cycles;
            if (dut.plain.core.impl.mt5_take) timer_direct++;
        end
        if (timer_start!=0 && valid && !trap && insn!=32'h30200073 &&
            dut.plain.core.impl.active>0 && dut.plain.core.impl.active<`MT2_BANKS) begin
            timer_wakes++;
            timer_sum+=cycles-timer_start;
            timer_start=0;
        end
    end]=])
hook("$display(\"PASS banks=" [=[if (timer_start!=0 || timer_wakes==0) $fatal(1,"missing idle wake");
                $display("TIMER wakes=%0d direct=%0d sum=%0d",timer_wakes,timer_direct,timer_sum);
                $display("PASS banks=]=])
if(mt6_root)
    hook("if (dut.plain.core.impl.mt5_take) begin" "if (dut.plain.core.impl.mt5_event) begin")
    hook("if (timer_start!=0 || timer_wakes==0)" "if (timer_start!=0 || timer_wakes==0 || timer_direct!=timer_wakes)")
    set(tb6 "${core}")
    file(READ "${out}/monitor.svh" core)
    hook("`MT3.mt5_receiver==chosen" "(`MT3.mt5_receiver==chosen || (`MT3.mt6_timer && `MT3.mt5_receiver==0))")
    file(CONFIGURE OUTPUT "${out}/monitor.svh" CONTENT "${core}" @ONLY)
    set(core "${tb6}")
endif()

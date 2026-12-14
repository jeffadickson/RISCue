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
    # Keep the remaining levels asserted across each ACK. The firmware
    # checks the source ID and drains one counter per line.
    hook("module tb;" [=[module tb;
    int unsigned busy_timers, task_grants, irq_grants, sem_arms;
    logic [`MT2_BANKS-2:0] expected_grant;
    always @(posedge clk) if (rst_n && !fatal) begin
        // Check the registered ready bit on the very next sample, even
        // when a timer expiry is nowhere near the grant.
        if (|expected_grant)
            assert((dut.plain.core.impl.mt4_mask & expected_grant)==expected_grant);
        expected_grant=dut.plain.core.impl.mt6_grant;
        if (dut.plain.core.impl.mt6_arm) sem_arms++;
        if (|expected_grant) begin
            assert($onehot(expected_grant));
            if (dut.plain.core.impl.active==0) irq_grants++;
            else task_grants++;
        end
    end
    // The empty-pipeline path can trap in the first pending cycle.
    always @(posedge clk) if (rst_n && !fatal && dut.plain.core.impl.devices.accept)
        assert(dut.plain.core.impl.devices.pending);
    wire stress=$test$plusargs("full_stress");
    wire [3:0] pins=stress ? (irq ? (4'b1111 << acks[1:0]) : 4'b0) : {3'b0,irq};
    always @(posedge clk) if (rst_n && !fatal &&
        dut.plain.core.impl.mt6_take && dut.plain.core.impl.active!=`MT2_BANKS) begin
        assert(dut.plain.core.impl.mt5_accept && dut.plain.core.impl.active!=0 &&
               dut.plain.core.impl.active!=dut.plain.core.impl.mt3_winner);
        busy_timers++;
    end]=])
    hook(".external_irq(irq)" ".external_irq(pins)")
    hook("if(!irq && acks<24 &&" "if(!irq && acks<24 &&
                (!stress || acks!=0 || dut.plain.core.impl.mt6_blocked) &&")
    hook("irq=0;\n                seed=" "irq=stress && acks%4!=0;\n                if (irq) issued=cycles;\n                seed=")
    hook("$display(\"PASS banks=" [=[if (stress && busy_timers<16) $fatal(1,"missing running preemption");
                if (stress && (task_grants!=64 || irq_grants!=1 || sem_arms!=66))
                    $fatal(1,"semaphore transaction count mismatch");
                $display("GRANTS task=%0d irq=%0d arms=%0d",task_grants,irq_grants,sem_arms);
                $display("MT6 busy=%0d",busy_timers);
                $display("PASS banks=]=])
    hook("if (dut.plain.core.impl.mt5_take) begin" "if (dut.plain.core.impl.mt5_event) begin")
    hook("if (timer_start!=0 || timer_wakes==0)" "if (timer_start!=0 || timer_wakes==0 || timer_direct!=timer_wakes)")
    set(tb6 "${core}")
    file(READ "${out}/monitor.svh" core)
    hook("`MT3.mt5_receiver==chosen" "(`MT3.mt5_receiver==chosen || (`MT3.mt6_timer && `MT3.mt5_receiver==0))")
    file(CONFIGURE OUTPUT "${out}/monitor.svh" CONTENT "${core}" @ONLY)
    set(core "${tb6}")
    include("${mt6_root}/direct_monitor.cmake")
endif()

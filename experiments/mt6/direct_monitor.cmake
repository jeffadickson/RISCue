# The old MT6 image and MT6.1 share this scoreboard. A direct yield
# replaces an ECALL, including in the register preservation checks.
hook("if (trap) begin" "if (trap || `ENGINE.mt61_refill) begin")
hook("yields<100" "yields+direct_yields<100")
hook("returns<100" "returns+direct_yields<100")
# Direct dispatch removes most kernel entries. Force one nested fast IRQ
# while handling an ordinary trap, then retain the seeded IRQ pattern.
hook("(!stress || acks!=0" "(!direct61 || normal || acks!=0 || dut.plain.core.impl.active==0) &&
                (!stress || acks!=0")
hook("idle_count==0" "(busy61 ? idle_count!=0 : idle_count==0)")
hook("sleeps==0" "(busy61 ? sleeps!=0 : sleeps==0)")
hook("timer_wakes==0" "(busy61 ? timer_wakes!=0 : timer_wakes==0)")
hook("default: $fatal(1,\"bad probe\");" [=[14: dut.plain.mem[0]=32'h7d80d2f3; // kernel yield
                15: dut.plain.mem[0]=32'h7d90d2f3; // malformed post
                16: dut.plain.mem[addr[4]>>2]=32'h7d80d2f3; // unmasked task
                default: $fatal(1,"bad probe");]=])
hook("probe inside {5,6,10,11}" "probe inside {5,6,10,11,16}")
hook("module tb;" [=[module tb;
    wire busy61=$test$plusargs("busy61");
    wire direct61=$test$plusargs("direct61");
    int unsigned direct_yields, direct_posts, attempts, transfer_start;
    int unsigned yield_delay, post_delay, max_yield, max_post;
    bit was_post;
    // Same endpoints on both firmware versions. The IRQ grant is excluded.
    int unsigned grant_start, app_grants, grant_sum, grant_max;
    // Optional per-grant trace. Count traps on the same clock edge as
    // the application marker without sampling the workload counter.
    int unsigned grant_timer, grant_irq;
    always @(posedge clk) if (rst_n && !fatal && stress) begin
        if (|dut.plain.core.impl.mt6_grant && dut.plain.core.impl.active!=0) begin
            assert(!grant_start && dut.plain.core.impl.mt6_grant==1);
            grant_start=stamp+1;
            grant_timer=0;
            grant_irq=0;
        end
        if (grant_start && trap) begin
            if (cause==32'h80000007) grant_timer++;
            if (cause==32'h8000000b) grant_irq++;
        end
        if (grant_start && dut.plain.mem[addr[1]>>2]==app_grants+2) begin
            grant_sum+=stamp-grant_start;
            if ($test$plusargs("trace_grants"))
                $display("HANDOFF_SAMPLE index=%0d cycles=%0d timers=%0d irqs=%0d",
                         app_grants,stamp-grant_start,grant_timer,grant_irq);
            if (stamp-grant_start>grant_max) grant_max=stamp-grant_start;
            app_grants++;
            grant_start=0;
        end
    end
    // Use a separate clock counter to avoid racing the workload counter.
    int unsigned stamp;
    // Sample settled external level and bank transitions independently of
    // the mailbox scoreboard. Stamp is a diagnostic clock, not the ACK metric.
    bit last_level;
    int last_bank;
    always @(negedge clk) if (rst_n && !fatal && probe==0) begin
        stamp++;
        if ($test$plusargs("trace_irqs")) begin
            if (irq!=last_level || trap || last_bank!=dut.plain.core.impl.active)
                $display("IRQ_TRACE stamp=%0d level=%0d bank=%0d mie=%0d trap=%0d cause=%08x",
                         stamp,irq,dut.plain.core.impl.active,dut.plain.core.impl.s.mie_global,trap,cause);
            last_level=irq;
            last_bank=dut.plain.core.impl.active;
        end
        if (valid && !trap && insn[6:0]==7'h73 && insn[31:20]==12'h7d8) attempts++;
        if (dut.plain.core.impl.mt61_refill) begin
            assert(direct61 && valid && !trap && !transfer_start);
            assert(insn[31:20] inside {12'h7d8,12'h7d9});
            was_post=insn[31:20]==12'h7d9;
            transfer_start=stamp;
        end else if (transfer_start && valid) begin
            assert(!trap && dut.plain.core.impl.active!=0);
            if (was_post) begin
                direct_posts++;
                post_delay+=stamp-transfer_start;
                if (stamp-transfer_start>max_post) max_post=stamp-transfer_start;
            end else begin
                direct_yields++;
                yield_delay+=stamp-transfer_start;
                if (stamp-transfer_start>max_yield) max_yield=stamp-transfer_start;
            end
            transfer_start=0;
        end
    end]=])
hook("$display(\"PASS banks=" [=[if (stress && (app_grants!=64 || grant_start))
                    $fatal(1,"lost application handoff");
                if (stress) $display("HANDOFF count=%0d sum=%0d max=%0d",app_grants,grant_sum,grant_max);
                if (transfer_start || (direct61 && stress && direct_posts!=64) ||
                    (busy61 && (decisions<512 || (direct61 &&
                    (attempts!=512 || direct_yields<400)))))
                    $fatal(1,"missing MT6.1 transfers");
                $display("DIRECT attempts=%0d yields=%0d sum=%0d max=%0d posts=%0d sum=%0d max=%0d",
                    attempts,direct_yields,yield_delay,max_yield,direct_posts,post_delay,max_post);
                $display("PASS banks=]=])
set(tb61 "${core}")
file(READ "${out}/monitor.svh" core)
hook("mt5_consume && trap" "mt5_consume && (trap || `MT3.mt61_refill)")
hook("!valid &&" "!valid && (direct_refill ||")
hook("mt5_receiver==0))));" "mt5_receiver==0)))));")
hook("logic held_result;" "logic held_result, direct_refill;")
hook("held_result=`MT3.mt3_pending;" "direct_refill=`MT3.mt61_refill;
    held_result=`MT3.mt3_pending;")
file(CONFIGURE OUTPUT "${out}/monitor.svh" CONTENT "${core}" @ONLY)
set(core "${tb61}")
if(MT62 AND MT61_DIRECT)
    hook("default: $fatal(1,\"bad probe\");" [=[17: dut.plain.mem[addr[4]>>2]=32'h00000113; // sp=0
                18: dut.plain.mem[addr[4]>>2]=32'h01010113; // sp above initial top
                19: dut.plain.mem[addr[4]>>2]=32'h7e01d2f3; // invalid lock op
                default: $fatal(1,"bad probe");]=])
    hook("probe inside {5,6,10,11,16}" "probe inside {5,6,10,11,16,17,18,19}")
endif()
if(MT62 AND MT61_DIRECT)
    # Count cycles independently using the visible bank, including idle but
    # excluding kernel and fast handler. Check the pre-edge register values.
    hook("module tb;" [=[module tb;
    longint unsigned expected_cycles[0:`MT2_BANKS+1];
    bit inherited_seen;
    always @(posedge clk) if (rst_n && !fatal && probe==0) begin
        for (int b=1;b<=`MT2_BANKS;b++)
            assert(dut.plain.core.impl.residency[b]==expected_cycles[b]);
        if (dut.plain.core.impl.active inside {[1:`MT2_BANKS]})
            expected_cycles[dut.plain.core.impl.active]++;
        if (|dut.plain.core.impl.donors && dut.plain.core.impl.active==
            dut.plain.core.impl.mutex_owner) inherited_seen=1;
    end]=])
    hook("if (decisions<100" "if ($test$plusargs(\"full_pi\") && !inherited_seen) $fatal(1,\"no donation\");
                if (decisions<100")
endif()
if(MT64 AND MT63 AND MT62 AND MT61_DIRECT)
    hook("default: $fatal(1,\"bad probe\");" [=[20: dut.plain.mem[addr[4]>>2]=32'h7e10d2f3; // task poll
                default: $fatal(1,"bad probe");]=])
    hook("16,17,18,19}" "16,17,18,19,20}")
    # Force the first held line relative to a real MTIP, independent of
    # code placement. Sample the committed claim before state advances.
    hook("module tb;" [=[module tb;
    int unsigned collision_at, gap, merged;
    bit directed, took, outstanding;
    always @(posedge clk) took <= rst_n && dut.plain.core.impl.mt64_take;
    initial directed=$value$plusargs("collision=%d",gap);]=])
    hook("if (trap) case(cause)" [=[if (trap && cause==32'h80000007 && !collision_at && normal &&
                dut.plain.mem[addr[1]>>2]!=0) collision_at=cycles;
            if (took) begin
                assert(normal && irq && !outstanding && !trap && `ENGINE.active==0);
                merged++;
                outstanding=1;
                first+=cycles-issued;
                $display("MERGE ack_index=%0d age=%0d",acks,cycles-issued);
            end
            if(outstanding) assert(!trap && `ENGINE.active==0);
            if (trap) case(cause)]=])
    hook("acks++;" [=[if (directed && !acks) begin
                    if (gap<=37) assert(outstanding);
                    if (gap>=600) assert(!outstanding);
                    $display("COLLISION gap=%0d merged=%0d ack=%0d",gap,outstanding,cycles-issued);
                end
                outstanding=0;
                acks++;]=])
    hook("if(!irq && acks<24 &&" [=[if(!irq && acks<24 &&
                (!directed || acks!=0 || (collision_at!=0 && cycles>=collision_at+gap)) &&]=])
endif()
if(MT65 AND MT64 AND MT63 AND MT62 AND MT61_DIRECT)
    hook("default: $fatal(1,\"bad probe\");" [=[21: dut.plain.mem[addr[4]>>2]=32'h7e20d2f3; // task retry
                default: $fatal(1,"bad probe");]=])
    hook("18,19,20}" "18,19,20,21}")
    hook("always @(posedge clk) took <= rst_n && dut.plain.core.impl.mt64_take;" [=[
    bit retry;
    wire on_yield=$test$plusargs("yield_gap");
    always @(posedge clk) begin
        took <= rst_n && (dut.plain.core.impl.mt64_take || dut.plain.core.impl.mt65_take);
        retry <= rst_n && dut.plain.core.impl.mt65_take;
    end]=])
    hook("trap && cause==32'h80000007 && !collision_at"
         "trap && (on_yield ? (cause==11 && ticks!=0) : cause==32'h80000007) && !collision_at")
    hook("merged++;" [=[if (retry) begin
                    assert(`ENGINE.s.mcause inside {11,32'h80000007});
                    $display("LATE cause=%08x age=%0d",`ENGINE.s.mcause,cycles-issued);
                end
                merged++;]=])
    hook("if (gap<=37) assert(outstanding);" [=[if (gap<=37 || $test$plusargs("expect_late")) assert(outstanding);]=])
endif()
if(MT66 AND MT65 AND MT64 AND MT63 AND MT62 AND MT61_DIRECT)
    hook("default: $fatal(1,\"bad probe\");" [=[22: dut.plain.mem[0]=32'h7e305073; // null vector
                default: $fatal(1,"bad probe");]=])
    hook("bit retry;" [=[bit retry, deferred, returned, chained_ack;]=])
    hook("took <= rst_n && (dut.plain.core.impl.mt64_take" [=[deferred <= rst_n && dut.plain.core.impl.mt66_defer;
        returned <= rst_n && dut.plain.core.impl.mt66_return;
        took <= rst_n && (dut.plain.core.impl.mt66_take || dut.plain.core.impl.mt64_take]=])
    hook("if (retry) begin" [=[if (deferred || returned) begin
                    assert(!`ENGINE.mt3_pending && !`ENGINE.s.mie_global &&
                           `ENGINE.s.arch_pc==`ENGINE.mt66_vector);
                    assert(returned==`ENGINE.mt66_chained && !`ENGINE.mt66_armed);
                    $display("CHAIN return=%0d index=%0d age=%0d",returned,acks,cycles-issued);
                    chained_ack=1;
                end
                if (retry) begin]=])
    hook("if (gap>=600) assert(!outstanding);" [=[if ($test$plusargs("expect_chain")) assert(chained_ack);
                    if (!$test$plusargs("mt66") && gap>=600) assert(!outstanding);]=])
    hook("outstanding=0;" "outstanding=0; chained_ack=0;")
    set(saved66 "${core}")
    file(READ "${out}/monitor.svh" core)
    hook("assert(`MT3.active==chosen);" [=[if (`MT3.mt66_chained) begin
            assert(`MT3.active==0 && `MT3.selected==chosen && `MT3.mt3_previous==chosen);
        end else assert(`MT3.active==chosen);]=])
    hook("seen_banks[chosen]=1;" "if (!`MT3.mt66_chained) seen_banks[chosen]=1;")
    file(CONFIGURE OUTPUT "${out}/monitor.svh" CONTENT "${core}" @ONLY)
    set(core "${saved66}")
endif()
if(MT67 AND MT66 AND MT65 AND MT64 AND MT63 AND MT62 AND MT61_DIRECT)
    hook("default: $fatal(1,\"bad probe\");" [=[23: dut.plain.mem[0]=32'h7e40d573; // invalid rotation and no published mask
                default: $fatal(1,"bad probe");]=])
    hook("bit retry, deferred" "bit snapshot_hit; bit retry, deferred")
    hook("deferred <= rst_n" [=[snapshot_hit <= rst_n && dut.plain.core.impl.mt67_ready && dut.plain.core.impl.mt66_defer;
        deferred <= rst_n]=])
    hook("if (deferred || returned) begin" [=[if (acks==0 && $test$plusargs("expect_snapshot")) assert(snapshot_hit);
                if (snapshot_hit) $display("SNAPSHOT index=%0d age=%0d",acks,cycles-issued);
                if (deferred || returned) begin]=])
endif()
if(MT68)
    hook("default: $fatal(1,\"bad probe\");" [=[24: dut.plain.mem[0]=32'h7e501073; // null table
                25: dut.plain.mem[0]=32'h7e525073; // misaligned table
                26: begin // A valid table cannot be replaced.
                    dut.plain.mem[0]=32'h08000293;
                    dut.plain.mem[1]=32'h7e529073;
                    dut.plain.mem[2]=32'h7e529073;
                end
                default: $fatal(1,"bad probe");]=])
    hook("wire [3:0] pins=stress ?" [=[wire vector68=$test$plusargs("vector68");
    wire group68=$test$plusargs("group68");
    wire [1:0] source68=group68 ? acks[1:0] : acks[1:0] ^ seed[17:16];
    int unsigned entries68;
    wire [3:0] pins=vector68 && !group68 ? (irq ? (4'b1<<source68) : 4'b0) :
        (stress || group68) ?]=])
    hook("irq=stress && acks%4!=0;" "irq=(stress || group68) && acks%4!=0;")
    hook("!collision_at && normal &&" "!collision_at && (normal || vector68) &&")
    hook("!direct61 || normal || acks!=0" "!direct61 || normal || (vector68 && directed) || acks!=0")
    hook("if (!irq || awaiting_first)" [=[if (vector68) begin
                        assert(`ENGINE.active==`ENGINE.FAST && `ENGINE.mt6_claim==source68);
                        assert(`ENGINE.fast_vector[0] &&
                            `ENGINE.s.arch_pc=={`ENGINE.fast_vector[31:7],source68,5'b0});
                        entries68++;
                    end
                    if (!irq || awaiting_first)]=])
    hook("if (directed && !acks) begin" [=[if (vector68) begin
                    assert(`ENGINE.active==`ENGINE.FAST && entries68==acks+1);
                    assert(`ENGINE.regs[`ENGINE.FAST][7]==32'(source68));
                    if (directed && !acks) begin
                        assert(issued==collision_at+gap);
                        $display("VECTOR gap=%0d ack=%0d",gap,cycles-issued);
                    end
                end else if (directed && !acks) begin]=])
    hook("if (decisions<100" [=[if (vector68) begin
                    assert(entries68==24 && !normal);
                    $display("VECTOR entries=%0d groups=%0d",entries68,group68);
                end
                if (decisions<100]=])
endif()
if(MT69)
    # A fast-bank grant belongs to the ISR, never to a task sender.
    hook("mt6_grant && dut.plain.core.impl.active!=0)" "mt6_grant && dut.plain.core.impl.active!=0 && !dut.plain.core.impl.mt69_fast)")
    hook("if (dut.plain.core.impl.active==0) irq_grants++;" "if (dut.plain.core.impl.active==0 || dut.plain.core.impl.mt69_fast) irq_grants++;")
    hook("default: $fatal(1,\"bad probe\");" [=[27: dut.plain.mem[0]=32'h7e601073; // null post table
                default: $fatal(1,"bad probe");]=])
    hook("wire vector68=" [=[wire posting69=$test$plusargs("post_stress");
    wire post69=$test$plusargs("post69");
    int unsigned issued69, completed69, direct69, fallback69, sum69, max69, grants69;
    bit pending69;
    always @(posedge clk) if (rst_n && !fatal && post69) begin
        if (|dut.plain.core.impl.mt6_grant) begin
            assert(dut.plain.core.impl.mt6_grant==1);
            grants69++;
        end
        if (dut.plain.core.impl.mt69_granted) begin
            assert(!normal && dut.plain.core.impl.interrupted==2);
            if (dut.plain.core.impl.mt69_switch) begin
                assert(dut.plain.core.impl.mt3_winner==1 && direct69+fallback69!=0);
                direct69++;
            end else fallback69++;
        end
    end
    wire vector68=]=])
    hook("pins=vector68 &&" "pins=post69 ? (irq ? (4'b1<<acks[1:0]) : 4'b0) : vector68 &&")
    hook("!direct61 || normal ||" "!direct61 || post69 || posting69 || normal ||")
    hook("!normal && nested==0" "!normal && !post69 && !posting69 && nested==0")
    hook("if(!irq && acks<24 &&" [=[if (post69 && pending69 && dut.plain.mem[addr[1]>>2]==completed69+2) begin
                assert(acks==completed69+1 && grants69==acks && `ENGINE.active==1);
                $display("WAKE index=%0d cycles=%0d",completed69,cycles-issued69);
                sum69+=cycles-issued69;
                if (cycles-issued69>max69) max69=cycles-issued69;
                completed69++;
                pending69=0;
            end
            if(!irq && acks<24 &&
                (!post69 || (!pending69 && `ENGINE.mt6_blocked && `ENGINE.active==2 &&
                    `ENGINE.s.mie_global && !`ENGINE.mt3_pending)) &&]=])
    hook("irq=1; issued=cycles;" [=[irq=1; issued=cycles;
                if (post69) begin issued69=cycles; pending69=1; end]=])
    hook("if (decisions<100" [=[if (post69) begin
                    assert(completed69==24 && grants69==24 && !pending69 && !nested);
                    if (!normal) assert(direct69+fallback69==24 && direct69>0 && fallback69>0);
                    $display("POST69 direct=%0d fallback=%0d sum=%0d max=%0d",direct69,fallback69,sum69,max69);
                end
                if (decisions<100]=])
    set(saved69 "${core}")
    file(READ "${out}/monitor.svh" core)
    hook("trap || `MT3.mt61_refill" "trap || `MT3.mt61_refill || (valid && insn==32'h30200073)")
    hook("direct_refill=`MT3.mt61_refill;" "direct_refill=`MT3.mt61_refill || (`MT3.mt5_consume && valid && insn==32'h30200073);")
    file(CONFIGURE OUTPUT "${out}/monitor.svh" CONTENT "${core}" @ONLY)
    set(core "${saved69}")
endif()

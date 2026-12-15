# Reuse MT2's checked pipeline hooks. The new selector writes the SAME
# pending register as bootstrap, never an asynchronous active-bank mux.
set(mt2 "${CMAKE_CURRENT_SOURCE_DIR}/../mt2")
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS
    "${rtl}/riscue_pipeline_core.sv" "${mt2}/rtl/banks.svh"
    "${mt2}/rtl/commit.svh" "${mt2}/tests/tb.sv")
include("${mt2}/overlay.cmake")
hook("12'h7c6:begin csr_read=RESIDENT;csr_ro=1;end"
     "12'h7c6:begin csr_read=RESIDENT;csr_ro=1;end
   12'h7c7,12'h7c8:csr_known=(active==0);
   12'h7c9:begin csr_known=(active==0 && mt3_pending);csr_read=32'(selected);csr_ro=1;end")
hook("`include \"commit.svh\"" "`include \"commit.svh\"
  `include \"checks.svh\"")
if(mt4_root)
    include("${mt4_root}/overlay.cmake")
endif()
if(mt5_root)
    include("${mt5_root}/overlay.cmake")
endif()
if(mt6_root)
    include("${mt6_root}/overlay.cmake")
endif()
file(CONFIGURE OUTPUT "${out}/mt3_core.sv" CONTENT "${core}" @ONLY)

file(READ "${mt2}/rtl/banks.svh" core)
hook("logic outer_pie, launched;" "logic outer_pie, launched;
`include \"scheduler.svh\"")
hook("12'h7c0: selected<=bank_t'(s.w.csr_value);"
     "12'h7c0: selected<=bank_t'(s.w.csr_value);
                12'h7c8: selected<=mt3_winner;")
if(mt5_root)
    hook("active<=0;\n            end" "active<=mt5_take ? mt3_winner : 0;
                if (mt5_take) selected<=mt3_winner;
            end")
endif()
if(mt6_root)
    hook("if (n.trap_pulse) begin" [=[if (mt61_switch) begin
            // Store the sequential PC, never the redirected retirement PC.
            saved_pc[active]<=s.w.e.next_pc;
            saved_ie[active]<=0;
            active<=mt3_winner;
            selected<=mt3_winner;
        end else if (n.trap_pulse) begin]=])
endif()
if(mt6_root AND MT61_DIRECT AND MT62 AND MT63 AND MT64 AND MT65 AND MT66)
    hook("12'h7c8: selected<=mt3_winner;" "12'h7c8: if (!mt66_defer) selected<=mt3_winner;")
    hook("else begin active<=selected; launched<=1; end" "else if (!mt66_return) begin active<=selected; launched<=1; end")
endif()
if(mt6_root AND MT68)
    hook("12'h7c5: fast_vector<=" "12'h7e5: fast_vector<=s.w.csr_value | 32'd1;
                12'h7c5: fast_vector<=")
endif()
if(mt6_root AND MT69)
    hook("12'h7e5: fast_vector<=" "12'h7e6: fast_vector<=s.w.csr_value | 32'd3;
                12'h7e5: fast_vector<=")
    hook("if (active==FAST) active<=interrupted;" [=[if (mt69_granted) begin
                // Resume the first unretired instruction when this task
                // next wins. Its fast trap record still holds PC and MIE.
                saved_pc[interrupted]<=s.mepc;
                saved_ie[interrupted]<=s.mpie;
                active<=mt69_switch ? mt3_winner : 0;
                if (mt69_switch) selected<=mt3_winner;
            end else if (active==FAST) active<=interrupted;]=])
endif()
file(CONFIGURE OUTPUT "${out}/banks.svh" CONTENT "${core}" @ONLY)

# Keep the bank-preservation and latency scoreboards identical across versions.
file(READ "${mt2}/tests/tb.sv" core)
hook("default: $fatal(1,\"bad probe\");"
     "7: dut.plain.mem[0]=32'h7c801073; // dispatch without seeded idle
                8: dut.plain.mem[0]=32'h7c9022f3; // no pending result
                9: dut.plain.mem[0]=32'h7c701073; // priority of unseeded task
                10: dut.plain.mem[addr[4]>>2]=32'h7c801073; // dispatch by thread
                11: dut.plain.mem[addr[4]>>2]=32'h7c701073; // priority by thread
                // Select bank 1 then publish without a stack, or write SP=1.
                12: begin dut.plain.mem[0]=32'h7c00d073; dut.plain.mem[1]=32'h7c101073; end
                13: begin dut.plain.mem[0]=32'h7c00d073; dut.plain.mem[1]=32'h7c20d073; end
                default: $fatal(1,\"bad probe\");")
hook("if(probe>=5 &&" "if((probe inside {5,6,10,11}) &&")
hook("module tb;" "module tb;
    `include \"monitor.svh\"")
hook("$display(\"PASS banks=" "if (decisions<100 || idle_count==0 || changes<2 ||
                    ($test$plusargs(\"full\") && !(&seen_banks)) ||
                    ($test$plusargs(\"oracle\") && changes<26))
                    $fatal(1,\"insufficient hardware decisions\");
                $display(\"MT3 decisions=%0d idle=%0d priorities=%0d fast_pending=%0d\",decisions,idle_count,changes,fast_pending);
                $display(\"PASS banks=")
if(mt4_root)
    include("${mt4_root}/monitor.cmake")
endif()
if(mt5_root)
    include("${mt5_root}/monitor.cmake")
    include("${mt5_root}/timer_monitor.cmake")
endif()
file(CONFIGURE OUTPUT "${out}/tb.sv" CONTENT "${core}" @ONLY)

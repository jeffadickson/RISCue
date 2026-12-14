# The timer consumes already published readiness. Never drive MT4's
# broadcast port on this path or a later event waiter would wake early.
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${rtl}/riscue_pipeline_soc.sv")
set(saved6 "${core}")
file(READ "${rtl}/riscue_pipeline_soc.sv" core)
hook("input logic clk,rst_n,external_irq," "input logic clk,rst_n,input logic [3:0] external_irq,")
file(CONFIGURE OUTPUT "${out}/mt6_soc.sv" CONTENT "${core}" @ONLY)
string(REPLACE "input logic clk,rst_n,external_irq," "input logic clk,rst_n,input logic [3:0] external_irq," core "${saved6}")
hook("n.irq_meta=external_irq;n.irq_sync=s.irq_meta;"
     "n.irq_meta=0;n.irq_sync=mt6_pending;")
hook("12'h7d3:begin" "12'h7d8,12'h7d9:begin csr_read=0;csr_known=(s.x.insn[13:12]==1);end
      12'h7d5:begin csr_read=32'(mt6_claim);csr_ro=1;end
      12'h7d6:begin csr_read=32'(mt6_success);end
      12'h7d7:begin csr_read=32'(mt6_last) | (active==0 ? 32'h80000000 : 0);end
      12'h7d4:begin csr_read=mt6_timer ? 32'(mt4_mask) : 0;csr_ro=1;end
      12'h7d3:begin")
hook("if(s.w.fencei)begin" [=[// Return one in the sender's bank only on a committed handoff.
     if(mt61_yield || mt61_post)begin
      write_value=32'(mt61_switch);
      n.retired.e.result=write_value;
      if(mt61_switch)begin
       n.fetch_pc=saved_pc[mt3_winner];n.arch_pc=n.fetch_pc;
       n.retired.e.next_pc=n.fetch_pc;flush=1;
      end
     end
     if(s.w.fencei)begin]=])
set(pipeline6 "${core}")
file(READ "${out}/scheduler.svh" core)
hook("wire mt5_offer=" [=[// The legacy stackless fast vector owns only pin zero.
wire [3:0] mt6_pins=fast_vector==0 ? external_irq : external_irq & 4'b0001;
wire [1:0] mt6_source,mt6_claim;
wire mt6_success,mt6_pending;
wire [RESIDENT-2:0] mt6_grant,mt6_last,mt6_sleepers;
wire mt6_blocked,mt6_invalid;
wire mt6_arm=mt3_write && s.w.csr_addr==12'h7d7;
mt6_io #(.BANKS(RESIDENT)) devices(.clk, .rst_n, .kill(n.fatal), .pins(mt6_pins),
    .arm(mt6_arm), .owner(mt3_previous), .sleepers(mt6_sleepers),
    .grant(mt6_grant), .last_grant(mt6_last), .blocked(mt6_blocked), .invalid_arm(mt6_invalid),
    .command(mt3_write && s.w.csr_addr inside {12'h7d6,12'h7d9}), .operand(s.w.csr_value),
    .accept(n.trap_pulse && n.mcause==32'h8000000b),
    .selected(mt6_source), .claimed(mt6_claim), .success(mt6_success), .pending(mt6_pending));
// A callback which can grant a semaphore must enter bank zero so that
// the scheduler compares all releases before choosing the return bank.
wire mt5_offer=!mt6_blocked && mt6_source==0 && ]=])
hook(".grant('0), .sleepers()" ".grant(mt6_grant), .sleepers(mt6_sleepers)")
hook("wire [31:0] mt5_command=" [=[// Only a newly ready sleeper is known to resume in sleep_for.
// Remember the old set on first publication. Any trap consumes or
// invalidates this snapshot before another timer can use it.
logic [RESIDENT-2:0] mt6_old;
logic mt6_timer;
wire mt6_offer=mt5_accept && mt5_due && active!=0 && active!=FAST &&
    active==mt3_previous && !mt3_pending && |mt4_mask;
wire mt6_take=mt6_offer && !saved_ie[mt3_winner] &&
    |(32'(mt4_mask & ~mt6_old) & (32'b1 << (32'(mt3_winner)-1)));
always_ff @(posedge clk) begin
    if (!rst_n) begin mt6_timer<=0; mt6_old<='1; end
    else if (!n.fatal) begin
        if (n.trap_pulse || mt61_switch) begin mt6_timer<=mt6_take; mt6_old<='1; end
        else if (mt5_tick && !mt5_due) mt6_old<=mt4_mask;
    end
end
wire [31:0] mt5_command=(mt61_yield || mt61_post) ? mt61_choice :
    mt6_offer ? (32'h80000000 | 32'(mt4_mask)) : ]=])
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${mt6_root}/direct.svh")
file(READ "${mt6_root}/direct.svh" direct)
hook("wire [31:0] mt5_command=" "${direct}
wire [31:0] mt5_command=")
hook(".dispatch(mt3_dispatch || mt5_take)" ".dispatch(mt3_dispatch || mt5_take || mt61_switch)")
hook("mt5_consume<=mt5_take;" "mt5_consume<=mt5_take || mt61_switch;")
hook("wire mt5_take=mt5_offer" "wire mt5_take=mt6_take || mt5_event;
wire mt5_event=mt5_offer")
hook("mt5_receiver<=mt5_take ?" "mt5_receiver<=mt5_event ?")
hook(".write(mt4_write || mt5_tick || mt5_take)" ".write(mt4_write || mt5_tick || mt5_event)")
file(CONFIGURE OUTPUT "${out}/scheduler.svh" CONTENT "${core}" @ONLY)
file(READ "${out}/checks.svh" core)
string(APPEND core "
if (mt61_bad || mt6_invalid || (mt6_arm && (active!=0 || mt3_pending)) ||
    (|mt6_grant && (mt3_pending || mt4_write || mt5_tick || mt5_event))) n.fatal=1;
")
file(CONFIGURE OUTPUT "${out}/checks.svh" CONTENT "${core}" @ONLY)
set(core "${pipeline6}")
if(MT62 AND MT61_DIRECT)
    include("${mt6_root}/bookkeeping.cmake")
endif()
if(MT64 AND MT63 AND MT62 AND MT61_DIRECT)
    include("${mt6_root}/collision.cmake")
endif()

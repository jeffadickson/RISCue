# The timer consumes already published readiness. Never drive MT4's
# broadcast port on this path or a later event waiter would wake early.
hook("12'h7d3:begin" "12'h7d4:begin csr_read=mt6_timer ? 32'(mt4_mask) : 0;csr_ro=1;end
      12'h7d3:begin")
set(pipeline6 "${core}")
file(READ "${out}/scheduler.svh" core)
hook("wire [31:0] mt5_command=" [=[// Idle has no rank to demote. Only resume a masked sleep continuation.
logic mt6_timer;
wire mt6_offer=mt5_accept && mt5_due && active==RESIDENT && !mt3_pending && |mt4_mask;
wire mt6_take=mt6_offer && !saved_ie[mt3_winner];
always_ff @(posedge clk) begin
    if (!rst_n) mt6_timer<=0;
    else if (!n.fatal && n.trap_pulse) mt6_timer<=mt6_take;
end
wire [31:0] mt5_command=mt6_offer ? 32'(mt4_mask) : ]=])
hook("wire mt5_take=mt5_offer" "wire mt5_take=mt6_take || mt5_event;
wire mt5_event=mt5_offer")
hook("mt5_receiver<=mt5_take ?" "mt5_receiver<=mt5_event ?")
hook(".write(mt4_write || mt5_tick || mt5_take)" ".write(mt4_write || mt5_tick || mt5_event)")
file(CONFIGURE OUTPUT "${out}/scheduler.svh" CONTENT "${core}" @ONLY)
set(core "${pipeline6}")

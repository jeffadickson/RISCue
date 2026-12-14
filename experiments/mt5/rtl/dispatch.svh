// Only a drained ordinary MEIP may redirect into an armed waiter's
// continuation. Exclude stale or masked clock transitions and fast IRQs.
logic [31:0] mt5_time,mt5_stamp;
logic mt5_due,mt5_tick,mt5_bad;
logic mt5_consume;
bank_t mt5_receiver;
wire mt5_arm=mt3_write && s.w.csr_addr==12'h7d1;
wire mt5_accept=n.trap_pulse && n.mcause==32'h80000007;
wire mt5_safe=mt4_live && active!=0 && active!=FAST && s.mie_global &&
              !s.irq_drain && !mt3_pending && !n.trap_pulse && !mt4_write;
mt5_clock timer5(.clk, .rst_n, .kill(n.fatal), .arm(mt5_arm),
    .safe(mt5_safe), .accept(mt5_accept), .mtime(s.mtime), .first(s.mtimecmp),
    .period(s.w.csr_value), .visible(mt5_time), .stamp(mt5_stamp),
    .pending(mt5_due), .publish(mt5_tick), .invalid(mt5_bad));

wire mt5_offer=n.trap_pulse && n.mcause==32'h8000000b && fast_vector==0 &&
    active!=0 && active!=FAST && !mt5_due && !mt3_pending && |mt4_waiters;
wire [31:0] mt5_command=mt5_offer ? 32'(mt4_mask | mt4_waiters) :
    mt3_dispatch ? ({s.w.csr_value[31],31'b0} | 32'(mt4_mask)) : s.w.csr_value;
wire mt5_take=mt5_offer && |(32'(mt4_waiters) & (32'b1 << (32'(mt3_winner)-1))) &&
    !saved_ie[mt3_winner];

// A nonrotating hardware handoff changes the incumbent but preserves
// order. Consume on the first refill cycle, before any new retirement.
always_ff @(posedge clk) begin
    if (!rst_n) begin
        mt5_consume<=0;
        mt5_receiver<=0;
    end else if (!n.fatal) begin
        mt5_consume<=mt5_take;
        if (n.trap_pulse) mt5_receiver<=mt5_take ? mt3_winner : 0;
    end
end

// Consume the opportunity even on a miss. A later source remains
// level pending for normal MEIP. Fast vectors keep their own route.
logic mt64_open;
wire mt64_poll=mt3_write && s.w.csr_addr==12'h7e1;
wire mt64_bad=mt64_poll && (active!=0 || s.mie_global || mt3_pending ||
    s.w.csr_value!=1 || !s.w.e.rd_we || s.w.e.rd==0 ||
    (fast_vector==0 && (!mt64_open || s.mcause!=32'h80000007)));
wire mt64_take=mt64_poll && !mt64_bad && fast_vector==0 && s.mie[11] && mt6_pending;
always_ff @(posedge clk) begin
    if (!rst_n || n.fatal || mt3_consume || mt64_poll) mt64_open<=0;
    else if (n.trap_pulse) mt64_open<=mt5_accept && !mt5_take && active!=0 && fast_vector==0;
end

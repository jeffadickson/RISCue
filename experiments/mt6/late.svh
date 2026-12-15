// MT6-008. A second window belongs only to a timer miss or a task
// whose direct yield fell back to a masked ECALL. Never claim twice.
logic mt65_timer, mt65_yield;
wire mt65_poll=mt3_write && s.w.csr_addr==12'h7e2;
wire mt65_bad=mt65_poll && (active!=0 || s.mie_global || mt3_pending ||
    s.w.csr_value!=1 || !s.w.e.rd_we || s.w.e.rd==0 ||
    (fast_vector==0 && !((mt65_timer && s.mcause==32'h80000007) ||
                         (mt65_yield && s.mcause==11))));
wire mt65_take=mt65_poll && !mt65_bad && fast_vector==0 && s.mie[11] && mt6_pending;
always_ff @(posedge clk) begin
    if (!rst_n || n.fatal || mt3_consume || mt65_poll) begin
        mt65_timer<=0;
        mt65_yield<=0;
    end else if (n.trap_pulse) begin
        mt65_timer<=0;
        mt65_yield<=mt61_fallback && mt61_task && n.mcause==11 && !n.mpie && fast_vector==0;
    end else if (mt64_poll) begin
        mt65_timer<=mt64_open && !mt64_bad && !mt64_take;
        mt65_yield<=0;
    end
end

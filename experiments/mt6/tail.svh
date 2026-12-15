// MT6-009. Only an eligible final poll miss can arm a single continuation.
// A deferred selection leaves the age permutation untouched. At MRET the
// old decision retires once but its bank never executes before the callback.
logic [31:0] mt66_vector;
logic mt66_armed, mt66_rotate, mt66_chained;
wire mt66_install=mt3_write && s.w.csr_addr==12'h7e3;
wire mt66_bad=mt66_install && (launched || active!=0 || mt3_pending ||
    mt66_vector!=0 || s.w.csr_value==0 || s.w.csr_value[1:0]!=0);
// Leave pin zero pending for the direct event receiver. Bank zero
// cannot consume its ACK while a wait_external delivery is armed.
wire mt66_direct=mt6_source==0 && |mt4_waiters;
wire mt66_offer=mt66_armed && active==0 && !s.mie_global && s.mie[11] &&
    fast_vector==0 && mt6_pending && !mt66_direct;
wire mt66_defer=mt66_offer && (mt3_dispatch || mt67_ready) && !mt3_pending;
wire mt66_return=mt66_offer && mt3_consume && mt3_pending &&
    (saved_ie[selected] || mt61_parked[selected]);
wire mt66_take=mt66_defer || mt66_return;
always_ff @(posedge clk) begin
    if (!rst_n) begin
        mt66_vector<=0;
        mt66_armed<=0;
        mt66_rotate<=0;
        mt66_chained<=0;
    end else if (!n.fatal) begin
        mt66_chained<=mt66_return;
        if (mt66_install) mt66_vector<=s.w.csr_value;
        if (mt66_take) mt66_rotate<=mt66_defer && s.w.csr_value[31];
        if (mt3_consume || mt66_take || n.trap_pulse) mt66_armed<=0;
        else if (mt65_poll) mt66_armed<=!mt65_take && fast_vector==0 && mt66_vector!=0;
    end
end

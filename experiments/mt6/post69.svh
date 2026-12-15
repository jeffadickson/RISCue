// MT6-013. Only task-level entries can own this transaction. Bank zero
// keeps its selection and shared I/O status atomic. Bit 1 is private.
wire mt69_mode=fast_vector[1:0]==3;
wire mt69_fast=mt69_mode && active==FAST;
wire mt69_install=mt3_write && s.w.csr_addr==12'h7e6;
wire mt69_post=mt69_fast && mt3_write && s.w.csr_addr==12'h7d6;
wire mt69_return=mt69_fast && s.w.valid && !s.w.trap && s.w.mret;
logic mt69_posted;
always_ff @(posedge clk) begin
    if (!rst_n) mt69_posted<=0;
    else if (!n.fatal) begin
        if (mt69_return) mt69_posted<=0;
        else if (mt69_post) mt69_posted<=1;
    end
end
// The grant has already reached the ready mask and token reservation.
// Compare without rotating. Only a masked sleeping continuation can
// reconcile software state directly. A tie must retain the incumbent.
wire mt69_granted=mt69_return && |mt6_last;
wire mt69_switch=mt69_granted && !mt5_due && !saved_ie[mt3_winner] &&
    |(32'(mt6_last) & (32'b1 << (32'(mt3_winner)-1)));
wire mt69_bad=(active==FAST && !mt69_mode && mt3_write && s.w.csr_addr==12'h7d6) ||
    (mt69_install && (active!=0 || launched || mt3_pending ||
        fast_vector!=0 || s.w.csr_value==0 || |s.w.csr_value[6:0])) ||
    (mt69_fast && (interrupted==0 || mt3_pending || s.mie_global ||
        (mt3_write && (!mt69_post || mt69_posted ||
            s.w.csr_value!={29'b0,1'b1,mt6_claim})) ||
        (mt69_posted && !mt6_success) || (mt69_return && !mt69_posted)));

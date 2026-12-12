// All commands originate at WB. Fast mret must leave an interrupted
// decision pending. The selected GPR bank is not activated until normal mret.
bank_t mt3_winner, mt3_previous;
logic mt3_invalid, mt3_pending;
wire mt3_write=s.w.valid && !s.w.trap && s.w.csr && s.w.csr_write;
wire mt3_priority=mt3_write && s.w.csr_addr==12'h7c7;
wire mt3_dispatch=mt3_write && s.w.csr_addr==12'h7c8;
wire mt3_consume=s.w.valid && !s.w.trap && s.w.mret && active==0;
mt3_scheduler #(.BANKS(RESIDENT)) mt3(
    .clk, .rst_n,
    .priority_we(mt3_priority), .dispatch(mt3_dispatch), .consume(mt3_consume),
    .kill(n.fatal), .command(s.w.csr_value), .seeded(seeded[RESIDENT:1]),
    .invalid(mt3_invalid), .pending(mt3_pending),
    .winner(mt3_winner), .previous(mt3_previous)
);

// A published application context must contain all three ABI registers.
// The MT2 GPR store is reused. Publication is terminal for a given bank.
logic [RESIDENT:1] has_sp, has_gp, has_tp;
always_ff @(posedge clk) begin
    if (!rst_n) begin
        has_sp<='0;
        has_gp<='0;
        has_tp<='0;
    end else if (!n.fatal && mt3_write && selected!=0) begin
        case (s.w.csr_addr)
            12'h7c2: has_sp[selected]<=1;
            12'h7c3: has_gp[selected]<=1;
            12'h7c4: has_tp[selected]<=1;
            default: ;
        endcase
    end
end

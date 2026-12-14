// MT6-004. The issuing instruction is serialized and MIE is clear until
// the incoming continuation reconciles the kernel's current pointer.
wire mt61_yield=mt3_write && s.w.csr_addr==12'h7d8;
wire mt61_post=mt3_write && s.w.csr_addr==12'h7d9;
wire mt61_task=active>0 && active<RESIDENT && active==mt3_previous;
wire mt61_bad=(mt61_yield || mt61_post) &&
    (s.mie_global || mt3_pending || !mt4_live || !s.w.e.rd_we || s.w.e.rd==0 ||
     (mt61_yield ? (!mt61_task || s.w.csr_value!=1) :
                   ((active!=0 && !mt61_task) || s.w.csr_value[31:2]!=1)));

// A post includes the same-edge grant, retaining the incumbent on ties.
// A yield demotes the incumbent in the existing rank tournament.
wire [31:0] mt61_choice={mt61_yield,31'b0} | 32'(mt4_mask | mt6_grant);
logic [RESIDENT:0] mt61_parked;
logic mt61_fallback, mt61_refill;
wire mt61_target=mt61_yield ? mt61_parked[mt3_winner] :
    (mt61_post && |(32'(mt6_grant) & (32'b1 << (32'(mt3_winner)-1))));
wire mt61_switch=mt61_task && !mt61_bad && !mt5_due && !mt3_pending &&
    mt61_target && mt3_winner!=active && !saved_ie[mt3_winner];

// An arbitrary interrupted PC cannot restore the software mirror. Only a
// suspended direct caller or its masked yield ECALL is a safe destination.
always_ff @(posedge clk) begin
    if (!rst_n) begin
        mt61_parked<='0;
        mt61_fallback<=0;
        mt61_refill<=0;
    end else if (!n.fatal) begin
        mt61_refill<=mt61_switch;
        if (mt61_yield) mt61_fallback<=!mt61_switch;
        if (n.trap_pulse) begin
            if (mt61_fallback && n.mcause==11 && !n.mpie && mt61_task)
                mt61_parked[active]<=1;
            mt61_fallback<=0;
        end
        if (mt3_consume) mt61_parked[selected]<=0;
        if (mt61_switch) begin
            assert(!n.trap_pulse && !mt5_tick && !mt5_take);
            mt61_parked[active]<=1;
            mt61_parked[mt3_winner]<=0;
        end
    end
end

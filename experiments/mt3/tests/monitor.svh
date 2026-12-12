// Sample after WB has settled. The read bank must not change at dispatch.
// The CPU may enter the fast bank while a decision is outstanding.
`define MT3 dut.plain.core.impl
int unsigned decisions, idle_count, changes, fast_pending;
logic held_result;
logic [`MT2_BANKS:1] seen_banks;
int unsigned chosen;
always @(negedge clk) if (rst_n && !fatal && probe==0) begin
    if (`MT3.mt3_pending && !held_result) begin
        chosen=`MT3.selected;
        decisions++;
        if (chosen==`MT2_BANKS) idle_count++;
        assert(chosen>0 && chosen<=`MT2_BANKS && `MT3.seeded[chosen]);
        assert(`MT3.active==0 || `MT3.active==`MT2_BANKS+1);
    end
    if (`MT3.mt3_pending) begin
        assert(`MT3.selected==chosen);
        if (trap && `MT3.active==`MT2_BANKS+1) fast_pending++;
    end
    if (held_result && !`MT3.mt3_pending) begin
        assert(valid && insn==32'h30200073);
        assert(`MT3.active==chosen);
        seen_banks[chosen]=1;
    end
    if (valid && insn[6:0]==7'h73 && insn[31:20]==12'h7c7) changes++;
    held_result=`MT3.mt3_pending;
end
`undef MT3

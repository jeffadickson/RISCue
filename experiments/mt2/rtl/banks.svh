// MT2, PLAIN only. Instantiated inside the implementation module.
// These arrays have no parity or TMR. GPRs are not shared between banks.
// Bank zero executes reset and the kernel. The last bank is fast-only.
localparam int RESIDENT = `MT2_BANKS;
localparam int BW = $clog2(RESIDENT+2);
typedef logic [BW-1:0] bank_t;
localparam bank_t FAST = bank_t'(RESIDENT+1);
bank_t active, selected, interrupted;
logic [31:0] regs[0:RESIDENT+1][0:31];
logic [31:0] saved_pc[0:RESIDENT], fast_vector;
logic [RESIDENT:0] seeded, saved_ie;
logic [31:0] outer_epc, outer_cause, outer_value;
logic outer_pie, launched;
initial begin
    if (!UNPROTECTED || DEBUG_ENABLE || RF_TMR || FI_ENABLE ||
`ifdef RISCUE_ENABLE_USER_PMP
        MULTICYCLE || ENABLE_USER_PMP || ENABLE_ZAAMO || ENABLE_COMPRESSED ||
`endif
        !(RESIDENT inside {4,8,16,32})) $fatal(1,"MT2 requires plain RV32IM pipeline");
end

// Only WB may seed a bank, and only before the first application launch.
// A legal trap drains older writes before replacing the visible read bank.
always_ff @(posedge clk) begin
    if (!rst_n) begin
        active<=0; selected<=0; interrupted<=0; seeded<=0; saved_ie<=0;
        fast_vector<=0; launched<=0; outer_epc<=0; outer_cause<=0;
        outer_value<=0; outer_pie<=0;
        for (int i=0;i<=RESIDENT+1;i++)
            for (int j=0;j<32;j++) regs[i][j]<=0;
        for (int i=0;i<=RESIDENT;i++) saved_pc[i]<=0;
    end else if (!n.fatal) begin
        if (write_rf && write_rd!=0) regs[active][write_rd]<=write_value;
        if (s.w.valid && !s.w.trap && s.w.csr && s.w.csr_write) begin
            case (s.w.csr_addr)
                12'h7c0: selected<=bank_t'(s.w.csr_value);
                12'h7c1: begin
                    saved_pc[selected]<=s.w.csr_value;
                    saved_ie[selected]<=1;
                    seeded[selected]<=1;
                end
                12'h7c2: regs[selected][2]<=s.w.csr_value;
                12'h7c3: regs[selected][3]<=s.w.csr_value;
                12'h7c4: regs[selected][4]<=s.w.csr_value;
                12'h7c5: fast_vector<=s.w.csr_value;
                default: ;
            endcase
        end
        if (n.trap_pulse) begin
            if (n.mcause==32'h8000000b && fast_vector!=0) begin
                interrupted<=active;
                outer_epc<=s.mepc; outer_cause<=s.mcause;
                outer_value<=s.mtval; outer_pie<=s.mpie;
                active<=FAST;
            end else begin
                if (active!=0) begin
                    // ECALL is always four bytes. Asynchronous entry retries
                    // the next unretired PC without skipping an instruction.
                    saved_pc[active]<=n.mepc+(n.mcause==11 ? 4 : 0);
                    saved_ie[active]<=n.mpie;
                end
                active<=0;
            end
        end else if (s.w.valid && s.w.mret) begin
            if (active==FAST) active<=interrupted;
            else begin active<=selected; launched<=1; end
        end
    end
end

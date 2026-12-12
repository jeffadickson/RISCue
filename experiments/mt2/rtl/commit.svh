// Inserted after normal trap drain/flush, before fatal containment.
// On protocol violations stop without indexing or changing another bank.
if (s.w.valid && !s.w.trap && s.w.csr && s.w.csr_write &&
    s.w.csr_addr>=12'h7c0 && s.w.csr_addr<=12'h7c6) begin
    if (active!=0) n.fatal=1;
    case (s.w.csr_addr)
        12'h7c0: if (s.w.csr_value==0 || s.w.csr_value>RESIDENT) n.fatal=1;
        12'h7c1,12'h7c2,12'h7c3,12'h7c4:
            if (launched || selected==0 || seeded[selected] ||
                (s.w.csr_addr==12'h7c1 && s.w.csr_value[1:0]!=0)) n.fatal=1;
        12'h7c5: if (launched || s.w.csr_value[1:0]!=0) n.fatal=1;
        default: n.fatal=1;
    endcase
end
if (n.trap_pulse) begin
    if (active==FAST) n.fatal=1;
    else if (n.mcause==32'h8000000b && fast_vector!=0) begin
        n.fetch_pc=fast_vector;
        n.arch_pc=fast_vector;
    end else if ((active==0 && launched) ||
                 !(n.mcause inside {32'd11,32'h80000007,32'h8000000b})) n.fatal=1;
end else if (s.w.valid && s.w.mret) begin
    if (active==FAST) begin
        // Normal mret already takes the fast return PC and restores MIE.
        // Reinstate the interrupted kernel's outer machine trap record.
        n.mepc=outer_epc; n.mcause=outer_cause; n.mtval=outer_value; n.mpie=outer_pie;
    end else if (active!=0 || !seeded[selected]) n.fatal=1;
    else begin
        n.fetch_pc=saved_pc[selected];
        n.arch_pc=saved_pc[selected];
        n.retired.e.next_pc=saved_pc[selected];
        n.mie_global=saved_ie[selected];
    end
end

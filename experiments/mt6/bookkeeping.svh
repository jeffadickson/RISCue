// MT6-005. Trusted machine tasks. The active GPR bank indexes the task
// descriptor even during a direct transfer, independently of MT3 consume.
logic [31:0] identity[0:RESIDENT+1], floor_sp[0:RESIDENT+1], top_sp[0:RESIDENT+1];
logic [63:0] residency[0:RESIDENT+1];
logic [RESIDENT-2:0] reserved, donors;
bank_t mutex_owner;
wire descriptor=mt3_write && s.w.csr_addr inside {12'h7da,12'h7db,12'h7dc};
wire claim_token=mt3_write && s.w.csr_addr==12'h7df;
wire mutex_op=mt3_write && s.w.csr_addr==12'h7e0;
wire [RESIDENT-2:0] caller=32'b1 << (32'(active)-1);
wire bounds_live=identity[active]!=0;
wire bad_operand=(mutex_op && !(s.w.csr_value inside {1,2})) ||
    (claim_token && s.w.csr_value!=0);
wire bad_call=(mutex_op || claim_token) &&
    (!mt61_task || s.mie_global || !bounds_live || !s.w.e.rd_we ||
     s.w.e.rd==0 || mt3_pending || bad_operand);

always_ff @(posedge clk) begin
    if (!rst_n) begin
        for (int b=0;b<=RESIDENT+1;b++) begin
            identity[b]<=0;
            floor_sp[b]<=0;
            top_sp[b]<=0;
            residency[b]<=0;
        end
        reserved<=0;
        mutex_owner<=0;
        donors<=0;
    end else if (!n.fatal) begin
        if (descriptor) case (s.w.csr_addr)
            12'h7da: identity[selected]<=s.w.csr_value;
            12'h7db: floor_sp[selected]<=s.w.csr_value;
            default: top_sp[selected]<=s.w.csr_value;
        endcase
        if (bounds_live) residency[active]<=residency[active]+1;
        // Preserve every other bank's grant. Timeout never creates credit.
        reserved<=(reserved & ~(claim_token ? caller : '0)) | mt6_grant;
        if (mutex_op) begin
            if (s.w.csr_value==1) begin
                if (mutex_owner==0) mutex_owner<=active;
                else if (mutex_owner!=active) donors<=donors | caller;
            end else if (mutex_owner==active) begin
                mutex_owner<=0;
                donors<=0;
            end
        end
    end
end

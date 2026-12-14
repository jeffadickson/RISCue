// One clock domain. Count absolute mtime periods even while bank zero,
// the fast vector or an interrupt mask defers visible ready-set changes.
module mt5_clock (
    input logic clk, rst_n, kill, arm, safe, accept,
    input logic [63:0] mtime, first,
    input logic [31:0] period,
    output logic [31:0] visible, stamp,
    output logic pending, publish, invalid
);
    logic running;
    logic [63:0] deadline;
    logic [31:0] stride, elapsed;
    wire due=running && $signed(mtime-deadline)>=0;
    wire [31:0] backlog=stamp-visible;
    assign stamp=elapsed+32'(due);
    assign invalid=(arm && (running || period==0)) || backlog[31];
    assign publish=running && safe && !invalid && backlog!=0;
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            running<=0;
            deadline<=0;
            stride<=0;
            elapsed<=0;
            visible<=0;
            pending<=0;
        end else if (!kill && !invalid) begin
            if (arm) begin
                running<=1;
                deadline<=first;
                stride<=period;
            end
            if (due) begin
                elapsed<=stamp;
                deadline<=deadline+64'(stride);
            end
            // Publication wins over a simultaneous acknowledgement.
            if (accept) pending<=0;
            if (publish) begin
                visible<=stamp;
                pending<=1;
            end
        end
    end
endmodule

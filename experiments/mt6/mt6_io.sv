// MT6-002. One hart, four 8-bit counting semaphores and four held MEIP
// inputs. The source ID is frozen at acceptance until the next MEIP.
module mt6_io (
    input logic clk, rst_n, kill, command, accept,
    input logic [31:0] operand,
    input logic [3:0] pins,
    output logic [1:0] selected, claimed,
    output logic success, pending
);
    logic [7:0] count[0:3];
    logic [3:0] meta, synced;
    logic [1:0] cursor;
    wire [1:0] slot=operand[1:0];
    wire post_op=operand[2];
    // The CPU and arbiter must see the same registered sample, even when
    // the pipeline is empty and MEIP is accepted without a drain cycle.
    assign pending=|synced;
    always_comb begin
        selected=cursor;
        for (int i=3;i>=0;i--)
            if (synced[cursor+2'(i)]) selected=cursor+2'(i);
    end
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            meta<=0;
            synced<=0;
            claimed<=0;
            cursor<=0;
            success<=0;
            for (int i=0;i<4;i++) count[i]<=0;
        end else if (!kill) begin
            meta<=pins;
            synced<=meta;
            if (accept) begin
                assert(synced[selected]);
                claimed<=selected;
                cursor<=selected+2'd1;
            end
            if (command) begin
                success<=0;
                // A rejected transaction leaves all counters intact.
                if (operand[31:3]==0 && (post_op ? count[slot]!=255 : count[slot]!=0)) begin
                    count[slot]<=post_op ? count[slot]+8'd1 : count[slot]-8'd1;
                    success<=1;
                end
            end
        end
    end
endmodule

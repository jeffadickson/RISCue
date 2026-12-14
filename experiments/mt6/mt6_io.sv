// MT6-002. One hart, four 8-bit counting semaphores and four held MEIP
// inputs. The source ID is frozen at acceptance until the next ordinary or timer-side claim.
module mt6_io #(
    parameter int unsigned BANKS=4,
    localparam int unsigned N=BANKS-1,
    localparam int unsigned BW=$clog2(BANKS+2)
) (
    input logic clk, rst_n, kill, command, accept,
    input logic arm,
    input logic [BW-1:0] owner,
    input logic [N-1:0] sleepers,
    output logic [N-1:0] grant, last_grant,
    output logic blocked, invalid_arm,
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
    // MT6-003. Membership is live only while the deadline engine still
    // considers the bank asleep. A published expiry wins over a later post.
    logic [N-1:0] armed;
    logic [1:0] channel[0:N-1];
    logic [N-1:0] after_last[0:3];
    logic [N-1:0] matches_slot, preferred;
    wire [N-1:0] target=N'(32'b1 << (32'(owner)-1));
    assign blocked=|(armed & sleepers);
    assign invalid_arm=arm && (command || operand[31:2]!=0 ||
        !(|(target & sleepers & ~armed)) || count[slot]!=0);
    always_comb begin
        for (int i=0;i<N;i++)
            matches_slot[i]=armed[i] && sleepers[i] && channel[i]==slot;
        // Round-robin within one counter. Isolate the lowest candidate
        // above the last grantee, wrapping only if none remain there.
        preferred=matches_slot & after_last[slot];
        if (preferred=='0) preferred=matches_slot;
        grant=(command && post_op && operand[31:3]==0 && !arm)
            ? preferred & (~preferred + N'(1)) : '0;
    end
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
            armed<=0;
            last_grant<=0;
            for (int i=0;i<N;i++) channel[i]<=0;
            for (int i=0;i<4;i++) after_last[i]<='1;
            for (int i=0;i<4;i++) count[i]<=0;
        end else if (!kill && !invalid_arm) begin
            armed<=arm ? ((armed & sleepers) | target) : (armed & sleepers & ~grant);
            if (arm)
                for (int i=0;i<N;i++) if (target[i]) channel[i]<=slot;
            meta<=pins;
            synced<=meta;
            if (accept) begin
                assert(synced[selected]);
                claimed<=selected;
                cursor<=selected+2'd1;
            end
            if (command) begin
                last_grant<=grant;
                success<=0;
                // A rejected transaction leaves all counters intact.
                if (|grant) begin
                    // Reserve the token for this sleeper. A later try-take
                    // cannot steal it even if the grantee has lower priority.
                    assert($onehot(grant) && count[slot]==0);
                    after_last[slot]<=~(grant | (grant-N'(1)));
                    success<=1;
                end else if (operand[31:3]==0 && (post_op ? count[slot]!=255 : count[slot]!=0)) begin
                    count[slot]<=post_op ? count[slot]+8'd1 : count[slot]-8'd1;
                    success<=1;
                end
            end
        end
    end
endmodule

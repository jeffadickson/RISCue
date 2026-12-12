// MT3 single-hart PLAIN experiment. One explicit command at retirement.
// Slots 0..N-2 map to banks 1..N-1. Bank N is the seeded idle fallback.
// Rank is a permutation, oldest first. Rotating demotes the outgoing slot
// even when it has just blocked. A nonrotating tie retains a ready incumbent.
module mt3_scheduler #(
    parameter int unsigned BANKS=4,
    localparam int unsigned SLOTS=BANKS-1,
    localparam int unsigned BW=$clog2(BANKS+2)
) (
    input logic clk, rst_n,
    input logic priority_we, dispatch, consume, kill,
    input logic [31:0] command,
    input logic [BANKS:1] seeded,
    output logic invalid, pending,
    output logic [BW-1:0] winner, previous
);
    typedef logic [BW-1:0] bank_t;
    localparam logic [31:0] ALLOWED = (32'h1 << SLOTS)-1;
    logic [7:0] weight[0:SLOTS-1];
    bank_t rank_q[0:SLOTS-1];
    logic [SLOTS-1:0] configured;
    bank_t demote, old_rank;
    localparam int unsigned SW=$clog2(SLOTS);
    wire [SW-1:0] slot=command[SW-1:0];
    // Fixed-size tournament. One padding leaf leaves BANKS a power of two.
    // The most significant bits are valid, priority, retain and inverse age.
    // The low bank ID travels with the winning score through every level.
    typedef logic [9+2*BW:0] score_t;
    score_t tree[1:2*BANKS-1];
    logic [SLOTS-1:0] eligible;
    logic rotate;

    initial if (!(BANKS inside {4,8,16,32})) $fatal(1,"invalid MT3 bank count");

    always_comb begin
        eligible=command[SLOTS-1:0];
        rotate=command[31];
        invalid=(priority_we && dispatch) || (consume && (priority_we || dispatch)) ||
                (consume && !pending) || ((priority_we || dispatch) && pending);
        if (priority_we) begin
            // [12:5] priority; [4:0] slot. Do not index using an invalid ID.
            if (command[31:13]!=0 || 32'(command[4:0])>=SLOTS) invalid=1;
            else if (!seeded[32'(command[4:0])+1]) invalid=1;
        end
        if (dispatch && (!seeded[BANKS] ||
                         (command & ~(ALLOWED | 32'h80000000))!=0 ||
                         (eligible & ~(configured & seeded[SLOTS:1]))!=0))
            invalid=1;

        tree[2*BANKS-1]='0;
        for (int i=0;i<SLOTS;i++) begin
            bank_t key;
            logic incumbent;
            incumbent=(previous==bank_t'(i+1));
            key=(rotate && incumbent) ? bank_t'(SLOTS) : rank_q[i];
            tree[BANKS+i]={eligible[i],weight[i],!rotate && incumbent,~key,bank_t'(i+1)};
        end
        for (int node=BANKS-1;node>0;node--)
            tree[node]=(tree[2*node][9+2*BW:BW]>tree[2*node+1][9+2*BW:BW]) ? tree[2*node] : tree[2*node+1];
        winner=(|eligible) ? bank_t'(tree[1]) : bank_t'(BANKS);

        // Move the outgoing rank at mret, in parallel with bank activation.
        // No new decision or priority update may overtake a pending mret.
        old_rank='0;
        for (int i=0;i<SLOTS;i++)
            old_rank|=(demote==bank_t'(i+1)) ? rank_q[i] : '0;
        if (demote==0 || demote==bank_t'(BANKS)) old_rank=bank_t'(BANKS);
    end

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            previous<=0;
            demote<=0;
            pending<=0;
            configured<='0;
            for (int i=0;i<SLOTS;i++) begin
                rank_q[i]<=bank_t'(i);
                weight[i]<=0;
            end
        end else if (!kill && !invalid) begin
            if (priority_we) begin
                configured[slot]<=1;
                weight[slot]<=command[12:5];
            end
            if (dispatch) begin
                pending<=1;
                // Boot has no outgoing task. Idle is outside the rank set.
                demote<=rotate ? (previous==0 ? winner : previous) : '0;
                previous<=winner;
            end
            if (consume) begin
                pending<=0;
                for (int i=0;i<SLOTS;i++) begin
                    if (demote==bank_t'(i+1)) rank_q[i]<=bank_t'(SLOTS-1);
                    else if (rank_q[i]>old_rank) rank_q[i]<=rank_q[i]-1'b1;
                end
            end
        end
    end
endmodule

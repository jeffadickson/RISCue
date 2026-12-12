// MT3-001: independent ordering model for three task banks plus idle.
// Rank is represented by pairwise precedence, not hardware rank counters.
// Inputs are unconstrained except for the first reset edge.
module mt3_formal(
    input logic clk,rst_n,priority_we,dispatch,consume,kill,
    input logic [31:0] command,
    input logic [3:0] seeded
);
    logic invalid,pending;
    logic [2:0] winner,previous;
    mt3_scheduler #(.BANKS(4)) dut(.*);

    logic started=0;
    logic [2:0] configured, last, promote_back;
    logic busy;
    logic [7:0] prio[0:2];
    logic precedes[0:2][0:2];
    logic legal;
    // Neither a failed operation nor a cancelled retirement changes state.
    always_comb begin
        legal=1;
        if (consume) legal=busy && !dispatch && !priority_we;
        else if (priority_we)
            legal=!busy && !dispatch && command<8192 &&
                  command[4:0]<3 && seeded[command[1:0]];
        else if (dispatch)
            legal=!busy && seeded[3] && command[30:3]==0 &&
                  (command[2:0] & ~(seeded[2:0] & configured))==0;
    end

    always @(posedge clk) begin
        started<=1;
        if (!started) assume(!rst_n);
        if (!rst_n) begin
            last<=0;
            busy<=0;
            configured<=0;
            promote_back<=0;
            for (int i=0;i<3;i++) begin
                prio[i]<=0;
                for (int j=0;j<3;j++) precedes[i][j]<=i<j;
            end
        end else begin
            assert(invalid==!legal);
            assert(pending==busy);
            assert(previous==last);
            if (legal && !kill) begin
                if (priority_we) begin
                    configured[command[1:0]]<=1;
                    prio[command[1:0]]<=command[12:5];
                end
                if (dispatch) begin
                    assert(winner>=1 && winner<=4);
                    assert((winner==4)==(command[2:0]==0));
                    for (int i=0;i<3;i++) if (winner==i+1) begin
                        assert(command[i]);
                        for (int j=0;j<3;j++) if (j!=i && command[j]) begin
                            assert(prio[i]>=prio[j]);
                            if (prio[i]==prio[j]) begin
                                if (last==i+1) assert(!command[31]);
                                else if (last==j+1) assert(command[31]);
                                else assert(precedes[i][j]);
                            end
                        end
                    end
                    busy<=1;
                    last<=winner;
                    promote_back<=command[31] ? (last==0 ? winner : last) : 0;
                    cover(last==4 && winner==3);
                    cover(command[2:0]==7 && command[31] && last==1 && winner==2);
                end
                if (consume) begin
                    busy<=0;
                    for (int i=0;i<3;i++) for (int j=0;j<3;j++) begin
                        if (promote_back==i+1) precedes[i][j]<=0;
                        else if (promote_back==j+1) precedes[i][j]<=1;
                    end
                end
            end
            cover(busy && consume && kill);
            cover(busy && dispatch && invalid);
        end
    end
endmodule

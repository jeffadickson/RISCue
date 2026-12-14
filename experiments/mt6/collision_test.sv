// MT6-007. Exercise the real one-shot gate with the four-pin arbiter.
// One clock is a core cycle. A level needs two edges to reach the arbiter.
module collision_test;
    bit clk, rst_n, mt3_write, mt3_consume, mt3_pending, mt5_accept, mt5_take;
    bit [2:0] active;
    bit [31:0] fast_vector;
    bit [3:0] pins;
    wire mt6_pending;
    wire [1:0] claimed;
    struct packed {
        struct packed {
            logic [11:0] csr_addr;
            logic [31:0] csr_value;
            struct packed { logic rd_we; logic [4:0] rd; } e;
        } w;
        logic mie_global;
        logic [31:0] mie, mcause;
    } s;
    struct packed { logic fatal, trap_pulse; } n;
    `include "collision.svh"
    mt6_io devices(.clk, .rst_n, .kill(mt64_bad), .command(1'b0), .accept(mt64_take),
        .arm(1'b0), .owner('0), .sleepers('0), .grant(), .last_grant(),
        .blocked(), .invalid_arm(), .operand('0), .pins, .selected(), .claimed,
        .success(), .pending(mt6_pending));

    task automatic step;
        #1; clk=1; #1; clk=0;
    endtask

    initial begin
        int unsigned seed, cursor, previous, hits;
        assert($value$plusargs("seed=%d",seed));
        void'($urandom(seed));
        cursor=0;
        previous=0;
        hits=0;
        step();
        rst_n=1;
        repeat (20000) begin
            int unsigned fault, age, winner;
            bit eligible;
            fault=$urandom_range(15);
            age=$urandom_range(3);
            pins=0;
            mt3_write=0;
            mt3_pending=0;
            s='0;
            n='0;
            step();
            step();
            active=1;
            fast_vector=(fault==1) ? 4 : 0;
            mt5_take=fault==2;
            mt5_accept=fault!=3;
            n.trap_pulse=1;
            step();
            active=0;
            mt5_accept=0;
            mt5_take=0;
            n.trap_pulse=0;
            mt3_consume=fault==4;
            step();
            mt3_consume=0;
            pins=4'($urandom);
            repeat (age) step();
            s.w.csr_addr=12'h7e1;
            s.w.csr_value=fault==5 ? 2 : 1;
            s.w.e.rd_we=fault!=6;
            s.w.e.rd=fault==7 ? 0 : 5;
            s.mie_global=fault==8;
            s.mie[11]=fault!=9;
            s.mcause=fault==10 ? 11 : 32'h80000007;
            mt3_pending=fault==11;
            active=fault==12 ? 1 : 0;
            mt3_write=1;
            eligible=(fault==0 || fault>=13) && age>=2 && pins!=0;
            #1;
            assert(mt64_bad==(fault inside {[2:8],[10:12]}));
            assert(mt64_take==eligible);
            step();
            if (eligible) begin
                // Independent ascending circular scan from the last winner.
                winner=cursor;
                while (!pins[winner]) winner=(winner+1)%4;
                previous=winner;
                cursor=(winner+1)%4;
                hits++;
            end
            assert(32'(claimed)==previous);
            // Keep the write present. A hit or a miss consumes this entry.
            assert(!mt64_take);
            if (fault==0 || fault==9 || fault>=13) assert(mt64_bad);
        end
        assert(hits>0);
        $display("PASS window trials=20000 hits=%0d",hits);
        $finish;
    end
endmodule

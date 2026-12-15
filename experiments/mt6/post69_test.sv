// MT6-013. Exercise the production gate independently of the GPR file.
// The device and selector outputs are driven as independent test inputs.
module post69_test;
    localparam bit [2:0] FAST=5;
    bit clk, rst_n, mt3_write, launched, mt3_pending, mt5_due, mt6_success;
    bit [31:0] fast_vector;
    bit [2:0] active, interrupted, mt3_winner, mt6_last;
    bit [1:0] mt6_claim;
    bit [4:0] saved_ie;
    struct packed {
        struct packed {
            logic [11:0] csr_addr;
            logic [31:0] csr_value;
            logic valid, trap, mret;
        } w;
        logic mie_global;
    } s;
    struct packed { logic fatal; } n;
    `include "post69.svh"

    task automatic step;
        #1; clk=1; #1; clk=0;
    endtask
    initial begin
        int unsigned seed, hits, target;
        assert($value$plusargs("seed=%d",seed));
        void'($urandom(seed));
        step();
        rst_n=1;
        mt3_write=1;
        s.w.csr_addr=12'h7e6;
        for (int i=0;i<=128;i++) begin
            s.w.csr_value=i;
            #1; assert(mt69_bad==(i!=128));
        end
        launched=1;
        #1; assert(mt69_bad);
        active=FAST;
        interrupted=2;
        s.w.csr_addr=12'h7d6;
        fast_vector=129;
        #1; assert(mt69_bad);
        fast_vector=131;
        hits=0;
        repeat (20000) begin
            mt3_write=0;
            s.w.valid=1;
            s.w.mret=1;
            #1; assert(mt69_bad); // Return without posting
            s.w.mret=0;
            mt3_write=1;
            mt6_claim=2'($urandom);
            s.w.csr_value=$urandom;
            #1; assert(mt69_bad==(s.w.csr_value!=4+32'(mt6_claim)));
            s.w.csr_value=4+32'(mt6_claim);
            mt3_pending=1;
            #1; assert(mt69_bad);
            mt3_pending=0;
            #1; assert(!mt69_bad);
            n.fatal=1;
            step();
            assert(!mt69_posted);
            n.fatal=0;
            step();
            assert(mt69_posted && mt69_bad); // Duplicate transaction
            mt3_write=0;
            mt6_success=0;
            #1; assert(mt69_bad); // Saturated counter
            mt6_success=1;
            target=$urandom_range(3);
            mt6_last=target==0 ? 0 : 3'(1<<(target-1));
            mt3_winner=3'($urandom_range(4,1));
            saved_ie=5'($urandom);
            mt5_due=1'($urandom);
            s.w.mret=1;
            #1;
            assert(!mt69_bad && mt69_granted==(target!=0));
            assert(mt69_switch==(target==32'(mt3_winner) &&
                !mt5_due && !saved_ie[mt3_winner]));
            if (mt69_switch) hits++;
            step();
            assert(!mt69_posted);
        end
        // Retire an idle cycle, then leave the table mode on reset.
        s.w.mret=0;
        step();
        rst_n=0;
        active=0;
        fast_vector=0;
        step();
        assert(!mt69_fast && !mt69_mode && !mt69_posted);
        assert(hits>0);
        $display("PASS post69 trials=20000 switches=%0d",hits);
        $finish;
    end
endmodule

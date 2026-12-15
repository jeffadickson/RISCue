// MT6-008. Sequence both real claim gates. Randomize the second request
// independently of the first and check the single callback budget.
module late_test;
    bit clk, rst_n, mt3_write, mt3_consume, mt3_pending, mt5_accept, mt5_take;
    bit mt61_task, mt61_fallback, mt6_pending;
    bit [2:0] active;
    bit [31:0] fast_vector;
    struct packed {
        struct packed {
            logic [11:0] csr_addr;
            logic [31:0] csr_value;
            struct packed { logic rd_we; logic [4:0] rd; } e;
        } w;
        logic mie_global;
        logic [31:0] mie, mcause;
    } s;
    struct packed { logic fatal, trap_pulse, mpie; logic [31:0] mcause; } n;
    `include "collision.svh"
    `include "late.svh"

    task automatic step;
        #1; clk=1; #1; clk=0;
    endtask

    initial begin
        int unsigned seed, timers, yields;
        assert($value$plusargs("seed=%d",seed));
        void'($urandom(seed));
        timers=0;
        yields=0;
        step();
        rst_n=1;
        repeat (20000) begin
            int unsigned mode, fault;
            bit early, legal, granted;
            mode=$urandom_range(7);
            fault=$urandom_range(15);
            s='0;
            n='0;
            fast_vector=0;
            active=1;
            mt3_write=0;
            mt3_pending=0;
            mt61_task=1;
            mt61_fallback=mode inside {2,3};
            mt5_accept=mode inside {0,1,5,6,7};
            mt5_take=mode==5;
            n.mcause=mt5_accept ? 32'h80000007 : 11;
            n.mpie=mode==3;
            n.trap_pulse=1;
            step();
            active=0;
            s.mcause=n.mcause;
            n='0;
            mt61_fallback=0;
            mt5_accept=0;
            mt5_take=0;
            s.mie[11]=1;
            s.w.csr_value=1;
            s.w.e.rd_we=1;
            s.w.e.rd=1;
            s.w.csr_addr=12'h7e1;
            mt3_write=mode inside {0,1,7};
            mt6_pending=mode==1;
            #1;
            early=mt64_take;
            assert(early==(mode==1));
            step();
            mt3_write=0;
            mt3_consume=mode==7;
            step();
            mt3_consume=0;
            // Timer miss and masked fallback are the only valid origins.
            // No early poll, direct timer, unmasked yield, blocking ECALL,
            // early hit and return-before-retry must all fail closed.
            mt3_write=1;
            s.w.csr_addr=12'h7e2;
            mt6_pending=1'($urandom);
            case (fault)
                1: s.mie_global=1;
                2: s.w.e.rd=0;
                3: s.w.e.rd_we=0;
                4: s.w.csr_value=2;
                5: active=1;
                6: mt3_pending=1;
                7: s.mcause=0;
                8: s.mie[11]=0;
                default: ;
            endcase
            #1;
            legal=(mode==0 || mode==2) && !(fault inside {[1:7]});
            granted=legal && fault!=8 && mt6_pending;
            assert(mt65_bad==!legal);
            assert(mt65_take==granted && !(early && mt65_take));
            if (granted && mode==0) timers++;
            if (granted && mode==2) yields++;
            step();
            assert(mt65_bad && !mt65_take);
        end
        assert(timers>0 && yields>0);
        $display("PASS late trials=20000 timers=%0d yields=%0d",timers,yields);
        $finish;
    end
endmodule

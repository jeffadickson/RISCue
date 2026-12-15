// MT6-009. Model the source arrival relative to three serialized edges.
// The saved interrupt mask and parked-yield marker are independent inputs.
module tail_test;
    bit clk, rst_n, mt3_write, mt3_consume, mt3_pending, mt3_dispatch, launched;
    bit mt4_live;
    bit mt65_poll, mt65_take, mt6_pending;
    bit [2:0] active, selected;
    bit [1:0] mt6_source;
    bit [2:0] mt4_waiters;
    bit [4:0] saved_ie, mt61_parked;
    bit [31:0] fast_vector;
    struct packed {
        struct packed {
            logic [11:0] csr_addr;
            logic [31:0] csr_value;
            struct packed { logic rd_we; logic [4:0] rd; } e;
        } w;
        logic mie_global;
        logic [31:0] mie;
    } s;
    struct packed { logic fatal, trap_pulse; } n;
    `include "snapshot.svh"
    `include "tail.svh"
    task automatic step;
        #1; clk=1; #1; clk=0;
    endtask

    initial begin
        int unsigned seed, before_count, after_count;
        assert($value$plusargs("seed=%d",seed));
        void'($urandom(seed));
        before_count=0;
        after_count=0;
        step();
        rst_n=1;
        mt3_write=1;
        s.w.csr_addr=12'h7e3;
        for (int i=0;i<4;i++) begin
            s.w.csr_value=i;
            #1;
            assert(mt66_bad);
        end
        s.w.csr_value=32'h100;
        #1;
        assert(!mt66_bad);
        // A simultaneous fatal error must squash even a legal install.
        n.fatal=1;
        step();
        assert(mt66_vector==0);
        n.fatal=0;
        step();
        assert(mt66_bad && mt66_vector==32'h100);
        mt3_write=0;
        launched=1;
        // Interrupt mask changes and intervening traps cancel delivery.
        mt65_poll=1;
        step();
        mt65_poll=0;
        mt6_pending=1;
        mt3_dispatch=1;
        #1;
        assert(mt66_armed && !mt66_take);
        mt3_dispatch=0;
        n.trap_pulse=1;
        step();
        n.trap_pulse=0;
        s.mie[11]=1;
        mt3_dispatch=1;
        #1;
        assert(!mt66_armed && !mt66_take);
        mt3_dispatch=0;
        // Exercise the snapshot before the older dispatch and return trials.
        // Re-seed afterwards to preserve the MT6.6 sequence.
        mt4_live=1;
        repeat (20000) begin
            bit legal, eligible, rotate;
            int unsigned fault;
            s='0;
            n='0;
            mt65_poll=1;
            mt6_pending=0;
            step();
            mt65_poll=0;
            mt3_write=1;
            mt6_pending=1;
            mt6_source=2'($urandom);
            mt4_waiters=3'($urandom);
            s.mie[11]=1'($urandom);
            rotate=1'($urandom);
            fault=$urandom_range(7);
            s.w.csr_addr=12'h7e4;
            s.w.csr_value={rotate,31'b0};
            s.w.e.rd_we=fault!=1;
            s.w.e.rd=fault==2 ? 0 : 5;
            if (fault==3) s.w.csr_value[$urandom_range(30)]=1;
            mt3_pending=fault==4;
            mt4_live=fault!=5;
            s.mie_global=fault==6;
            active=fault==7 ? 1 : 0;
            legal=fault==0;
            eligible=legal && s.mie[11] && !(mt6_source==0 && mt4_waiters!=0);
            #1;
            assert(mt67_bad==!legal && mt66_take==eligible);
            step();
            if (eligible) assert(!mt66_armed && mt66_rotate==rotate);
            mt3_write=0;
            mt4_live=1;
            active=0;
            mt3_pending=0;
            mt3_consume=1;
            step();
            mt3_consume=0;
        end
        void'($urandom(seed));
        repeat (20000) begin
            int unsigned arrival, mask;
            bit defer_expected, return_expected, rotate, reserved_for_waiter;
            arrival=$urandom_range(3);
            mask=$urandom_range(3);
            selected=3'($urandom_range(4,1));
            saved_ie[selected]=mask[0];
            mt61_parked[selected]=mask[1];
            rotate=1'($urandom);
            mt6_source=2'($urandom);
            mt4_waiters=3'($urandom);
            reserved_for_waiter=(mt6_source==0 && mt4_waiters!=0);
            s='0;
            n='0;
            fast_vector=0;
            mt3_pending=0;
            mt3_consume=0;
            mt65_poll=1;
            mt65_take=arrival==0;
            mt6_pending=arrival==0;
            s.mie[11]=1;
            step();
            mt65_poll=0;
            mt65_take=0;
            // Hold even an already-serviced pin high to catch duplicate claims.
            mt6_pending=arrival<=1;
            s.w.csr_value[31]=rotate;
            mt3_dispatch=1;
            defer_expected=arrival==1 && !reserved_for_waiter;
            #1;
            assert(mt66_defer==defer_expected && !mt66_return);
            step();
            mt3_dispatch=0;
            if (defer_expected) begin
                assert(mt66_rotate==rotate && !mt66_armed);
                before_count++;
                mt3_dispatch=1;
                #1;
                assert(!mt66_take);
                step();
                mt3_dispatch=0;
            end
            mt3_pending=1;
            mt3_consume=1;
            mt6_pending=arrival<=2;
            return_expected=arrival==2 && mask!=0 && !reserved_for_waiter;
            #1;
            assert(mt66_return==return_expected && !mt66_defer);
            step();
            assert(!mt66_armed && !mt66_take && mt66_chained==return_expected);
            if (return_expected) begin
                assert(!mt66_rotate);
                after_count++;
            end
        end
        assert(before_count>0 && after_count>0);
        $display("PASS tail snapshots=20000 trials=20000 deferred=%0d returned=%0d",before_count,after_count);
        $finish;
    end
endmodule

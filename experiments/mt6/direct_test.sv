// Drive the same control logic as the integrated pipeline. The external
// selector and timer are inputs here. Their ordering is tested separately.
module direct_test #(parameter int RESIDENT=4);
    localparam int W=$clog2(RESIDENT+2);
    typedef logic [W-1:0] bank_t;
    typedef struct packed {logic rd_we; logic [4:0] rd;} result_t;
    typedef struct packed {logic [11:0] csr_addr; logic [31:0] csr_value; result_t e;} wb_t;
    struct packed {wb_t w; logic mie_global;} s;
    struct packed {logic trap_pulse,mpie,fatal; logic [31:0] mcause;} n;
    bit clk,rst_n;
    bank_t active,mt3_previous,mt3_winner,selected;
    logic mt3_write,mt3_pending,mt3_consume,mt4_live,mt5_due,mt5_take,mt5_tick;
    logic [RESIDENT-2:0] mt4_mask,mt6_grant;
    logic [RESIDENT:0] saved_ie;
    `include "direct.svh"

    // A parked bank must be masked, distinct from the sender and selected
    // by policy. Model membership independently of the RTL vector.
    bit parked[0:RESIDENT];
    int unsigned yields,posts,rejected,seed;
    initial begin
        if (!$value$plusargs("seed=%d",seed)) $fatal(1,"missing seed");
        void'($urandom(seed));
        #1; clk=1; #1; clk=0; rst_n=1;
        for (int step=0;step<50000;step++) begin
            int op,source,dest,token;
            bit bad,go;
            op=$urandom_range(7);
            source=$urandom_range(RESIDENT-1,1);
            dest=$urandom_range(RESIDENT,1);
            token=$urandom_range(RESIDENT-1,1);
            active=bank_t'(source);
            mt3_previous=active;
            mt3_winner=bank_t'(dest);
            mt4_live=1;
            mt3_pending=0;
            mt5_due=$urandom_range(5)==0;
            saved_ie=$urandom_range(5)==0 ? '1 : '0;
            mt4_mask=$urandom;
            mt6_grant='0;
            s='0;
            s.w.e.rd_we=1;
            s.w.e.rd=5;
            mt3_write=op<5;
            mt3_consume=op==6;
            selected=mt3_winner;
            n='0;
            n.fatal=$urandom_range(15)==0;
            bad=op==4;
            if (op<3) begin
                s.w.csr_addr=12'h7d8;
                s.w.csr_value=1;
            end else if (op==3) begin
                s.w.csr_addr=12'h7d9;
                s.w.csr_value=$urandom_range(7,4);
                mt6_grant[token-1]=1;
            end else if (bad) begin
                s.w.csr_addr=$urandom_range(1) ? 12'h7d8 : 12'h7d9;
                s.w.csr_value=$urandom | 32'h80000000;
                n.fatal=1;
                rejected++;
            end
            go=source!=dest && !saved_ie[dest] && !mt5_due &&
                ((op<3 && parked[dest]) || (op==3 && token==dest));
            #1;
            assert(mt61_bad==bad && mt61_switch==go) else $fatal(1,"decision step %d",step);
            if (op<3) assert(mt61_choice==(32'h80000000 | 32'(mt4_mask)));
            if (op==3) assert(mt61_choice==32'(mt4_mask | mt6_grant));
            clk=1; #1; clk=0;
            if (!n.fatal) begin
                if (mt3_consume) parked[dest]=0;
                if (go) begin
                    if (op==3) posts++; else yields++;
                    parked[source]=1;
                    parked[dest]=0;
                end else if (op<3) begin
                    // Fallback must arm only on a masked synchronous ECALL.
                    mt3_write=0;
                    n.trap_pulse=1;
                    n.mcause=$urandom_range(1) ? 11 : 32'h80000007;
                    n.mpie=$urandom_range(1);
                    if (n.mcause==11 && !n.mpie) parked[source]=1;
                    #1; clk=1; #1; clk=0;
                end
            end
            for (int i=0;i<=RESIDENT;i++)
                assert(parked[i]==mt61_parked[i]) else $fatal(1,"membership step %d",step);
        end
        assert(yields && posts && rejected);
        $display("CONTROL banks=%0d seed=%0d yields=%0d posts=%0d invalid=%0d",RESIDENT,seed,yields,posts,rejected);
        $finish;
    end
endmodule

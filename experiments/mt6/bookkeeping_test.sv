// Drive the actual MT6.2 state transition logic independently of the CPU.
// The model uses one Boolean per task for credits and outstanding requests.
module bookkeeping_test #(parameter int RESIDENT=4);
    typedef logic [$clog2(RESIDENT+2)-1:0] bank_t;
    typedef struct packed {logic rd_we; logic [4:0] rd;} result_t;
    typedef struct packed {logic [11:0] csr_addr; logic [31:0] csr_value; result_t e;} wb_t;
    struct packed {wb_t w; logic mie_global;} s;
    struct packed {logic fatal;} n;
    bit clk,rst_n,mt3_pending,mt3_write;
    bank_t selected,active;
    logic [RESIDENT-2:0] mt6_grant;
    wire mt61_task=active>0 && active<RESIDENT;
    `include "bookkeeping.svh"

    bit credit[1:RESIDENT],waiting[1:RESIDENT];
    longint unsigned ticks[1:RESIDENT];
    int unsigned owner,seed,invalid;
    initial begin
        if (!$value$plusargs("seed=%d",seed)) $fatal(1,"missing seed");
        void'($urandom(seed));
        #1; clk=1; #1; clk=0; rst_n=1;
        mt3_write=1;
        s.w.e='{1,1};
        s.w.csr_addr=12'h7da;
        for (int b=1;b<=RESIDENT;b++) begin
            selected=b;
            s.w.csr_value=b*4;
            #1; clk=1; #1; clk=0;
        end
        for (int step=0;step<50000;step++) begin
            int b,g,op;
            bit malformed;
            b=$urandom_range(RESIDENT-1,1);
            g=$urandom_range(RESIDENT-1,1);
            op=$urandom_range(4);
            active=b;
            mt6_grant=0;
            mt3_write=op!=0;
            s.w.csr_addr=op==3 ? 12'h7df : 12'h7e0;
            s.w.csr_value=op==4 ? ($urandom | 32'h80000000) : op==3 ? 0 : op;
            s.mie_global=$urandom_range(8)==0;
            mt3_pending=$urandom_range(8)==0;
            s.w.e.rd=$urandom_range(31);
            s.w.e.rd_we=$urandom_range(4)!=0;
            malformed=op!=0 && (op==4 || mt3_pending || s.mie_global ||
                               !s.w.e.rd_we || !s.w.e.rd);
            n.fatal=malformed || $urandom_range(10)==0;
            if (op==0 && !credit[g]) mt6_grant[g-1]=1;
            #1;
            assert(bad_call==malformed && identity[b]==4*b);
            if (malformed) invalid++;
            if (!n.fatal) begin
                ticks[b]++;
                case (op)
                    0: credit[g]=1;
                    1: if (!owner) owner=b;
                       else if (owner!=b) waiting[b]=1;
                    2: if (owner==b) begin
                        owner=0;
                        for (int k=1;k<RESIDENT;k++) waiting[k]=0;
                    end
                    3: credit[b]=0;
                    default: $fatal(1,"accepted malformed operation");
                endcase
            end
            clk=1; #1; clk=0;
            assert(mutex_owner==owner);
            for (int k=1;k<RESIDENT;k++) begin
                assert(reserved[k-1]==credit[k] && donors[k-1]==waiting[k]);
                assert(residency[k]==ticks[k]);
            end
        end
        $display("BOOKKEEPING banks=%0d seed=%0d invalid=%0d",RESIDENT,seed,invalid);
        $finish;
    end
endmodule

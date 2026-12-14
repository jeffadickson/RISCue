// Real SoC memory and timer. Measure pin assertion to first retirement
// and to a visible acknowledgement store. Line stays asserted until ACK.
module tb;
    logic clk=0, rst_n=0,irq=0;
    always #1 clk=~clk;
    wire fatal,trap,valid;
    wire [31:0] cause,pc,insn;
    riscue_pipeline_soc #(.WORDS(8192)) dut(
        .clk(clk),.rst_n(rst_n),.external_irq(irq),.fatal(fatal),
        .trap(trap),.trap_cause(cause),.pc(pc),.retire_valid(valid),
        .retire_insn(insn),.fi_valid(0),.fi_index(0),.fi_mask(0),.fi_target(0));
    string image,symbols;
    int unsigned addr[0:4],seed,cycles,issued,due,acks,first,entry,peak,total;
    int unsigned ticks,yields,nested,start_ecall,returns,elapsed;
    bit awaiting_first,normal;
    int probe;
`ifdef MT2_ENABLED
    // Independent register preservation oracle. Snapshot the interrupted
    // bank after the last older WB, then check every GPR on its next mret.
    `define ENGINE dut.plain.core.impl
    int prev;
    bit held[0:`MT2_BANKS];
    int unsigned copy[0:`MT2_BANKS][0:31];
    always @(negedge clk) if (rst_n && !fatal && probe==0) begin
        if (trap) begin
            assert(prev<=`MT2_BANKS && !held[prev]);
            if (prev!=0 || `ENGINE.active==`MT2_BANKS+1) begin
                held[prev]=1;
                for(int i=0;i<32;i++) copy[prev][i]=`ENGINE.regs[prev][i];
            end
        end
        if (valid && insn==32'h30200073) begin
            assert(`ENGINE.active<=`MT2_BANKS);
            if(held[`ENGINE.active]) begin
                for(int i=0;i<32;i++) assert(copy[`ENGINE.active][i]==`ENGINE.regs[`ENGINE.active][i]);
                held[`ENGINE.active]=0;
            end
        end
        assert(`ENGINE.regs[`ENGINE.active][0]==0);
        prev=`ENGINE.active;
    end
`endif
    initial begin
        if (!$value$plusargs("image=%s",image) || !$value$plusargs("symbols=%s",symbols)
            || !$value$plusargs("seed=%d",seed)) $fatal(1,"missing inputs");
        repeat(4) @(negedge clk);
        $readmemh(image,dut.plain.mem);
        $readmemh(symbols,addr);
        normal=$test$plusargs("normal");
        if (normal) dut.plain.mem[addr[3]>>2]=0;
        if ($value$plusargs("probe=%d",probe)) begin
            // Illegal selector zero, unseeded mret, misaligned fast PC,
            // and an out-of-range all-ones selector respectively.
            case(probe)
                1: dut.plain.mem[0]=32'h7c001073;
                2: dut.plain.mem[0]=32'h30200073;
                3: dut.plain.mem[0]=32'h7c50d073;
                4: begin dut.plain.mem[0]=32'hfff00293; dut.plain.mem[1]=32'h7c029073; end
                // A resident thread must not switch the kernel selector
                // or consume a privileged return. Replace its first opcode.
                5: dut.plain.mem[addr[4]>>2]=32'h7c00d073;
                6: dut.plain.mem[addr[4]>>2]=32'h30200073;
                default: $fatal(1,"bad probe");
            endcase
        end
        rst_n=1;
        while(cycles<5000000) begin
            @(negedge clk);
            cycles++;
            if (probe!=0) begin
                if(fatal) begin
`ifdef MT2_ENABLED
                    if(probe>=5 && `ENGINE.active!=1) $fatal(1,"wrong rejection context");
`endif
                    $display("PASS rejected %d",probe);
                    $finish;
                    break;
                end
                if(cycles>=(probe>=5 ? 100000 : 64)) $fatal(1,"accepted invalid bank command");
            end
            if (fatal) $fatal(1,"fatal cycle=%d pc=%h cause=%h",cycles,pc,cause);
            if (trap) case(cause)
                11: begin yields++; start_ecall=cycles; end
                32'h80000007: ticks++;
                32'h8000000b: begin
                    if (!irq || awaiting_first) $fatal(1,"spurious MEIP");
                    awaiting_first=1;
`ifdef MT2_ENABLED
                    if(!normal && dut.plain.core.impl.interrupted==0) nested++;
`endif
                end
                default: $fatal(1,"unexpected trap %h pc=%h",cause,pc);
            endcase
            if(awaiting_first && valid && !trap) begin
                first+=cycles-issued;
                awaiting_first=0;
            end
            if(valid && insn==32'h30200073 && start_ecall!=0) begin
`ifdef MT2_ENABLED
                if(dut.plain.core.impl.active!=0)
`endif
                begin
                    elapsed+=cycles-start_ecall;
                    returns++;
                    start_ecall=0;
                end
            end
            if(irq && dut.plain.mem[addr[0]>>2]!=acks) begin
                if(dut.plain.mem[addr[0]>>2]!=acks+1) $fatal(1,"wrong ACK count");
                acks++;
                entry=cycles-issued;
                $display("ACK_SAMPLE cycles=%0d",entry);
                total+=entry;
                if(entry>peak) peak=entry;
                irq=0;
                seed=seed*1664525+1013904223;
                due=cycles+5000+seed%7000;
            end
            if(!irq && acks<24 && cycles>=due && dut.plain.mem[addr[1]>>2]==1) begin
                irq=1; issued=cycles;
            end
            if(dut.plain.mem[addr[2]>>2]!=0) begin
                if(dut.plain.mem[addr[2]>>2]!=32'h600d || acks!=24 || ticks<1 || yields<100 ||
                   dut.plain.mem[addr[0]>>2]!=24 || returns<100 ||
                   (`MT2_BANKS!=0 && !normal && nested==0)) $fatal(1,"incomplete workload ack=%d nested=%d",acks,nested);
                $display("PASS banks=%0d normal=%0d cycles=%0d ticks=%0d yields=%0d nested=%0d irq=%0d first_sum=%0d ack_sum=%0d ack_max=%0d ecall_sum=%0d returns=%0d",`MT2_BANKS,normal,cycles,ticks,yields,nested,acks,first,total,peak,elapsed,returns);
                $finish;
                break;
            end
        end
        if(cycles>=5000000) $fatal(1,"timeout pc=%h ticks=%d yields=%d ack=%d",pc,ticks,yields,acks);
    end
endmodule

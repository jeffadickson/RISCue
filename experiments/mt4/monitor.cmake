# Count real retirement commands, not testbench requests. A normal interrupt
# must find an armed waiter; the fast route must leave it for the tick.
hook("module tb;" [=[module tb;
    int unsigned sleeps, advances, event_arms, event_releases;
    always @(posedge clk) if (rst_n && dut.plain.core.impl.mt4_write &&
        !dut.plain.core.impl.n.fatal) begin
        case (dut.plain.core.impl.s.w.csr_addr)
            12'h7cb: sleeps++;
            12'h7cd: advances++;
            12'h7d0: event_arms++;
            12'h7cf: if (|dut.plain.core.impl.readiness.waiting) event_releases++;
            default: ;
        endcase
    end]=])
hook("module tb;" [=[module tb;
    int unsigned delivery_start, deliveries, delivery_sum, delivery_max, ack_burst;
    int unsigned app_start, app_sum, app_max, app_count;
    int unsigned first_start, first_sum_task, first_max_task, first_tasks, armed_cycles;
    bit timed_irq;
    wire armed_irq=dut.plain.core.impl.readiness.waiting[0] &&
        dut.plain.core.impl.active!=0 && dut.plain.core.impl.active!=1 &&
        dut.plain.core.impl.s.mie_global && !dut.plain.core.impl.mt3_pending;
]=])
# The first request challenges incumbent retention. The next eight use a
# higher-priority waiter. Delay injection until an application can accept it.
hook("dut.plain.mem[addr[1]>>2]==1" "dut.plain.mem[addr[1]>>2]!=0")
hook("if(!irq && acks<24 && cycles>=due &&"
     [=[if(app_start!=0 && dut.plain.mem[addr[1]>>2]==app_count+2) begin
                app_sum+=cycles-app_start;
                if (cycles-app_start>app_max) app_max=cycles-app_start;
                app_count++;
                app_start=0;
            end
            if(delivery_start!=0 && dut.plain.core.impl.active==1) begin
                delivery_sum+=cycles-delivery_start;
                if (cycles-delivery_start>delivery_max) delivery_max=cycles-delivery_start;
                deliveries++;
                delivery_start=0;
            end
            // MRET itself retires with the new bank visible. Count the
            // first subsequent task retirement independently of activation.
            if (first_start!=0 && delivery_start==0 && valid && !trap &&
                insn!=32'h30200073 && dut.plain.core.impl.active==1) begin
                first_sum_task+=cycles-first_start;
                if (cycles-first_start>first_max_task) first_max_task=cycles-first_start;
                first_tasks++;
                first_start=0;
            end
            if (!irq && armed_irq) armed_cycles++;
            if(!irq && acks<24 &&
                (($test$plusargs("full_burst") && acks<9) ?
                 (armed_irq && armed_cycles>(seed%24)) : cycles>=due) &&]=])
hook("irq=1; issued=cycles;" [=[irq=1; issued=cycles;
                timed_irq=$test$plusargs("full_burst") && acks>0 && acks<9;
                armed_cycles=0;
                if (timed_irq) begin delivery_start=cycles; first_start=cycles; app_start=cycles; end]=])
hook("total+=entry;" "total+=entry; if (timed_irq) ack_burst+=entry;")
hook("$display(\"PASS banks=" [=[if ($test$plusargs("full_burst")) begin
                    if (app_count!=8 || deliveries!=8 || first_tasks!=8 || event_arms!=9 || event_releases!=9)
                        $fatal(1,"lost event in burst");
                    $display("APP sum=%0d peak=%0d",app_sum,app_max);
                    $display("BURST deliveries=%0d bank_sum=%0d bank_max=%0d ack_sum=%0d",
                        deliveries,delivery_sum,delivery_max,ack_burst);
                    $display("TASK first_sum=%0d first_max=%0d",first_sum_task,first_max_task);
                end
                if (sleeps==0 || advances==0 ||
                    ($test$plusargs("full_event") &&
                     (event_arms!=1 || event_releases!=(normal ? 1 : 0))))
                    $fatal(1,"MT4 wake path missing");
                $display("MT4 sleeps=%0d ticks=%0d events=%0d releases=%0d",sleeps,advances,event_arms,event_releases);
                $display("PASS banks=]=])

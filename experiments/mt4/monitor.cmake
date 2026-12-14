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
hook("$display(\"PASS banks=" [=[if (sleeps==0 || advances==0 ||
                    ($test$plusargs("full_event") &&
                     (event_arms!=1 || event_releases!=(normal ? 1 : 0))))
                    $fatal(1,"MT4 wake path missing");
                $display("MT4 sleeps=%0d ticks=%0d events=%0d releases=%0d",sleeps,advances,event_arms,event_releases);
                $display("PASS banks=]=])

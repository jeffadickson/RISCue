# Extend the private MT4 build products. The same checked hooks apply
# to the base PLAIN pipeline and the local user-mode-capable source.
hook("12'h7ce:begin" "12'h7d1:csr_known=(active==0);
      12'h7d2:begin csr_read=mt5_time;csr_ro=1;end
      12'h7d3:begin csr_read=32'(mt5_receiver);csr_ro=1;end
      12'h7ce:begin")
hook("n.mtime>=n.mtimecmp?32'h80:0" "mt5_due?32'h80:0")
string(REPLACE "s.mtime>=s.mtimecmp?32'h80:0" "mt5_due?32'h80:0" core "${core}")
set(pipeline5 "${core}")
file(READ "${out}/scheduler.svh" core)
file(READ "${mt5_root}/rtl/dispatch.svh" logic5)
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${mt5_root}/rtl/dispatch.svh")
hook("mt4_ready #(" "${logic5}
mt4_ready #(")
hook(".write(mt4_write)" ".write(mt4_write || mt5_tick || mt5_take)")
hook(".addr(s.w.csr_addr), .value(s.w.csr_value)"
     ".addr(mt5_tick ? 12'h7cd : mt5_take ? 12'h7cf : s.w.csr_addr),
      .value(mt5_tick ? mt5_stamp : mt5_take ? 0 : s.w.csr_value)")
hook(".dispatch(mt3_dispatch), .consume(mt3_consume)"
     ".dispatch(mt3_dispatch || mt5_take), .consume(mt3_consume || mt5_consume)")
hook(".command(mt3_dispatch ? ({s.w.csr_value[31],31'b0} | 32'(mt4_mask)) : s.w.csr_value)"
     ".command(mt5_command)")
file(CONFIGURE OUTPUT "${out}/scheduler.svh" CONTENT "${core}" @ONLY)
file(READ "${out}/checks.svh" core)
string(APPEND core "
if (mt5_bad || (mt5_arm && (active!=0 || launched || mt3_pending)) ||
    (mt4_write && s.w.csr_addr==12'h7cd)) n.fatal=1;
if (mt5_take) begin
    n.fetch_pc=saved_pc[mt3_winner];
    n.arch_pc=saved_pc[mt3_winner];
    n.mie_global=0;
end
")
file(CONFIGURE OUTPUT "${out}/checks.svh" CONTENT "${core}" @ONLY)
set(core "${pipeline5}")

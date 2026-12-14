# Decode before the pipeline copy is written. Kernel writes are validated
# at retirement, and the result stays frozen until ordinary mret.
hook("12'h7c7,12'h7c8:csr_known=(active==0);"
     "12'h7c7,12'h7c8,12'h7ca,12'h7cb,12'h7cc,12'h7cd,12'h7cf,12'h7d0:csr_known=(active==0);
      12'h7ce:begin csr_known=(active==0);csr_ro=1;csr_read=32'(mt4_mask);end")
set(mt4_pipeline "${core}")
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS
    "${CMAKE_CURRENT_SOURCE_DIR}/rtl/scheduler.svh" "${CMAKE_CURRENT_SOURCE_DIR}/rtl/checks.svh")
file(READ "${CMAKE_CURRENT_SOURCE_DIR}/rtl/scheduler.svh" core)
hook("mt3_scheduler #(.BANKS(RESIDENT)) mt3("
     "logic [RESIDENT-2:0] mt4_mask, mt4_waiters;
      logic mt4_bad, mt4_live;
      wire mt4_write=mt3_write && s.w.csr_addr>=12'h7ca && s.w.csr_addr<=12'h7d0;
      mt4_ready #(.BANKS(RESIDENT)) readiness(
          .grant('0), .sleepers(),
          .clk, .rst_n, .write(mt4_write), .kill(n.fatal), .pending(mt3_pending),
          .addr(s.w.csr_addr), .value(s.w.csr_value), .owner(mt3_previous),
          .seeded(seeded[RESIDENT-1:1]), .ready(mt4_mask), .waiting(mt4_waiters),
          .initialized(mt4_live), .invalid(mt4_bad));
      mt3_scheduler #(.BANKS(RESIDENT)) mt3(")
hook(".command(s.w.csr_value)"
     ".command(mt3_dispatch ? ({s.w.csr_value[31],31'b0} | 32'(mt4_mask)) : s.w.csr_value)")
file(CONFIGURE OUTPUT "${out}/scheduler.svh" CONTENT "${core}" @ONLY)
file(READ "${CMAKE_CURRENT_SOURCE_DIR}/rtl/checks.svh" core)
string(APPEND core "
if (mt4_bad || (mt4_write && active!=0) ||
    (mt3_dispatch && (!mt4_live || s.w.csr_value[30:0]!=0))) n.fatal=1;
")
file(CONFIGURE OUTPUT "${out}/checks.svh" CONTENT "${core}" @ONLY)
set(core "${mt4_pipeline}")

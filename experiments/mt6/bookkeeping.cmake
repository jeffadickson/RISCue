# Extend only this build's comparator. The standalone MT3 reference remains
# usable with its original interface and without the donation reduction.
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS
    "${mt6_root}/bookkeeping.svh" "${CMAKE_CURRENT_SOURCE_DIR}/rtl/mt3_scheduler.sv")
set(saved62 "${core}")
file(READ "${CMAKE_CURRENT_SOURCE_DIR}/rtl/mt3_scheduler.sv" core)
hook("input logic clk, rst_n," "input logic clk, rst_n,
    input logic [BW-1:0] mutex_owner,
    input logic [SLOTS-1:0] donors,")
hook("eligible=command" [=[logic [7:0] inherited;
        inherited=0;
        for (int j=0;j<SLOTS;j++)
            if (donors[j] && weight[j]>inherited) inherited=weight[j];
        eligible=command]=])
hook("eligible[i],weight[i]," "eligible[i],
                (mutex_owner==bank_t'(i+1) && inherited>weight[i]) ? inherited : weight[i],")
file(CONFIGURE OUTPUT "${out}/selector62.sv" CONTENT "${core}" @ONLY)
file(READ "${out}/scheduler.svh" core)
file(READ "${mt6_root}/bookkeeping.svh" state62)
hook("mt3_scheduler #(" "${state62}
mt3_scheduler #(")
hook(".priority_we(mt3_priority)" ".mutex_owner, .donors, .priority_we(mt3_priority)")
file(CONFIGURE OUTPUT "${out}/scheduler.svh" CONTENT "${core}" @ONLY)
file(READ "${out}/checks.svh" core)
string(APPEND core [=[
if (descriptor && (active!=0 || launched || selected==0 || seeded[selected] ||
    !s.w.csr_value || s.w.csr_value[1:0]!=0)) n.fatal=1;
if (mt3_write && s.w.csr_addr==12'h7c1 && selected!=0 &&
    (!identity[selected] || !floor_sp[selected] || top_sp[selected]<=floor_sp[selected] ||
     regs[selected][2]!=top_sp[selected])) n.fatal=1;
// Inspect the final forwarded WB value before the GPR file commits it.
if (bounds_live && write_rf && write_rd==2 &&
    (write_value<floor_sp[active] || write_value>top_sp[active])) n.fatal=1;
if (bad_call || |(reserved & mt6_grant)) n.fatal=1;
]=])
file(CONFIGURE OUTPUT "${out}/checks.svh" CONTENT "${core}" @ONLY)
set(core "${saved62}")
hook("12'h7d8,12'h7d9:begin" [=[12'h7da:csr_read=identity[active];
      12'h7db:csr_read=floor_sp[active];
      12'h7dc:csr_read=top_sp[active];
      12'h7dd:begin csr_read=residency[active][31:0];csr_ro=1;end
      12'h7de:begin csr_read=residency[active][63:32];csr_ro=1;end
      12'h7df:begin csr_read=32'(|(caller & reserved));csr_known=(s.x.insn[13:12]==1);end
      12'h7e0:begin csr_read=32'(mutex_owner);csr_known=(s.x.insn[13:12]==1);end
      12'h7d8,12'h7d9:begin]=])

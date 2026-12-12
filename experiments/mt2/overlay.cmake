# Operate on a build-local copy. Fail on missing or ambiguous integration
# points instead of silently building a partially connected CPU.
file(READ "${rtl}/riscue_pipeline_core.sv" core)
function(hook before after)
    string(FIND "${core}" "${before}" first)
    string(FIND "${core}" "${before}" last REVERSE)
    if(first LESS 0 OR NOT first EQUAL last)
        message(FATAL_ERROR "Incompatible RISCue source at ${before}")
    endif()
    string(REPLACE "${before}" "${after}" updated "${core}")
    set(core "${updated}" PARENT_SCOPE)
endfunction()
hook("logic [38:0] fi_rf_base;" "logic [38:0] fi_rf_base;
`include \"banks.svh\"")
hook("ra=word_decode(rf[s.d.insn[19:15]]);rb=word_decode(rf[s.d.insn[24:20]]);"
     "ra=word_decode({7'b0,regs[active][s.d.insn[19:15]]});rb=word_decode({7'b0,regs[active][s.d.insn[24:20]]});")
hook("12'h341:csr_read=s.mepc;" "12'h341:csr_read=s.mepc;
   12'h7c0,12'h7c1,12'h7c2,12'h7c3,12'h7c4,12'h7c5:csr_known=(active==0);
   12'h7c6:begin csr_read=RESIDENT;csr_ro=1;end")
# Only MEIP can interrupt kernel bank zero. Never recurse into fast code.
# The 68cbd6e pipeline predates the user-mode decode.
set(irq "&&n.mie_global&&pending_irq")
if(core MATCHES "ENABLE_USER_PMP")
    set(irq "&&(n.mie_global||(ENABLE_USER_PMP&&n.user_mode))&&pending_irq")
endif()
hook("${irq}"
     "&&active!=FAST&&(n.mie_global||(active==0&&launched&&fast_vector!=0&&pending_irq[11]))&&pending_irq")
hook("if(n.fatal)begin n.retire=0;" "`include \"commit.svh\"
  if(n.fatal)begin n.retire=0;")
file(CONFIGURE OUTPUT "${CMAKE_CURRENT_BINARY_DIR}/mt2_core.sv" CONTENT "${core}" @ONLY)

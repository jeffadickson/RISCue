# Like yield, this serialized CSR samples at retirement. Only the timer
# entry owns a poll. Never change mepc, duplicate MTIP or nest callbacks.
hook("12'h7da:csr_read=" [=[12'h7e1:begin csr_read=0;csr_known=(s.x.insn[13:12]==1);end
      12'h7da:csr_read=]=])
hook("if(mt61_yield || mt61_post)begin" [=[if(mt64_poll)begin
      write_value=32'(mt64_take);
      n.retired.e.result=write_value;
     end
     if(mt61_yield || mt61_post)begin]=])
set(pipeline64 "${core}")
file(READ "${out}/scheduler.svh" core)
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${mt6_root}/collision.svh")
file(READ "${mt6_root}/collision.svh" window64)
hook("mt6_io #(" "${window64}mt6_io #(")
hook(".accept(n.trap_pulse && n.mcause==32'h8000000b)"
     ".accept(mt64_take || (n.trap_pulse && n.mcause==32'h8000000b))")
file(CONFIGURE OUTPUT "${out}/scheduler.svh" CONTENT "${core}" @ONLY)
file(READ "${out}/checks.svh" core)
string(APPEND core "\nif (mt64_bad) n.fatal=1;\n")
file(CONFIGURE OUTPUT "${out}/checks.svh" CONTENT "${core}" @ONLY)
set(core "${pipeline64}")
if(MT65)
    set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${mt6_root}/late.svh")
    hook("12'h7e1:begin" "12'h7e2,12'h7e1:begin")
    hook("if(mt64_poll)begin" "if(mt65_poll || mt64_poll)begin")
    hook("write_value=32'(mt64_take);" "write_value=32'(mt65_take || mt64_take);")
    set(pipeline65 "${core}")
    file(READ "${out}/scheduler.svh" core)
    file(READ "${mt6_root}/late.svh" late)
    hook("mt6_io #(" "${late}mt6_io #(")
    hook(".accept(mt64_take ||" ".accept(mt65_take || mt64_take ||")
    file(CONFIGURE OUTPUT "${out}/scheduler.svh" CONTENT "${core}" @ONLY)
    file(READ "${out}/checks.svh" core)
    string(APPEND core "\nif (mt65_bad) n.fatal=1;\n")
    file(CONFIGURE OUTPUT "${out}/checks.svh" CONTENT "${core}" @ONLY)
    set(core "${pipeline65}")
endif()

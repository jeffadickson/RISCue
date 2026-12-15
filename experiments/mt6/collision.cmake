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
if(MT65 AND MT66)
    set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${mt6_root}/tail.svh")
    hook("12'h7e2,12'h7e1:begin" [=[12'h7e3:begin csr_read=32'(mt66_rotate);csr_known=(active==0);end
      12'h7e2,12'h7e1:begin]=])
    # Flush before the front end can fetch or retire a stale selection read.
    hook("if(s.w.fencei)begin" [=[if(mt66_take)begin
      n.fetch_pc=mt66_vector;n.arch_pc=mt66_vector;
      n.retired.e.next_pc=mt66_vector;n.mie_global=0;flush=1;
     end
     if(s.w.fencei)begin]=])
    set(pipeline66 "${core}")
    file(READ "${out}/scheduler.svh" core)
    file(READ "${mt6_root}/tail.svh" tail)
    if(MT67)
        set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${mt6_root}/snapshot.svh")
        file(READ "${mt6_root}/snapshot.svh" snapshot)
        string(PREPEND tail "${snapshot}")
    else()
        string(PREPEND tail "wire mt67_ready=0;\n")
    endif()
    hook("mt6_io #(" "${tail}mt6_io #(")
    hook(".accept(mt65_take ||" ".accept(mt66_take || mt65_take ||")
    hook(".dispatch(mt3_dispatch ||" ".dispatch((mt3_dispatch && !mt66_defer) ||")
    hook("if (mt3_consume) mt61_parked" "if (mt3_consume && !mt66_return) mt61_parked")
    file(CONFIGURE OUTPUT "${out}/scheduler.svh" CONTENT "${core}" @ONLY)
    file(READ "${out}/checks.svh" core)
    # MT2 commit normally restores the saved target PC and interrupt mask.
    string(APPEND core [=[
if (mt66_bad) n.fatal=1;
if (mt66_return) begin
    n.fetch_pc=mt66_vector;
    n.arch_pc=mt66_vector;
    n.retired.e.next_pc=mt66_vector;
    n.mie_global=0;
end
]=])
    file(CONFIGURE OUTPUT "${out}/checks.svh" CONTENT "${core}" @ONLY)
    set(core "${pipeline66}")
endif()
if(MT65 AND MT66 AND MT67)
    hook("12'h7e3:begin" [=[12'h7e4:begin csr_read=32'(mt4_mask);csr_known=(s.x.insn[13:12]==1);end
      12'h7e3:begin]=])
    file(APPEND "${out}/checks.svh" "if (mt67_bad) n.fatal=1;\n")
endif()
if(MT68)
    # The fast PC is word aligned in legacy mode. Tag bit zero privately
    # selects 32-byte slots and is never exposed in the fetch address.
    hook("12'h7e4:begin" [=[12'h7e5:csr_known=(s.x.insn[13:12]==1);
      12'h7e4:begin]=])
    set(saved68 "${core}")
    file(READ "${out}/scheduler.svh" core)
    hook("mt6_pins=fast_vector==0 ?" "mt6_pins=(fast_vector==0 || fast_vector[0]) ?")
    file(CONFIGURE OUTPUT "${out}/scheduler.svh" CONTENT "${core}" @ONLY)
    set(core "${saved68}")
    file(APPEND "${out}/checks.svh" [=[
if (mt3_write && s.w.csr_addr==12'h7e5 &&
    (active!=0 || launched || mt3_pending || fast_vector!=0 ||
     s.w.csr_value==0 || |s.w.csr_value[6:0])) n.fatal=1;
if (mt3_write && s.w.csr_addr==12'h7c5 && fast_vector[0]) n.fatal=1;
// Use the exact combinational source that the device freezes on this edge.
if (n.trap_pulse && n.mcause==32'h8000000b && fast_vector[0]) begin
    n.fetch_pc={fast_vector[31:7],mt6_source,5'b0};
    n.arch_pc=n.fetch_pc;
end
]=])
endif()
if(MT69)
    # Never interrupt bank zero between an I/O command and its result,
    # or while it publishes a semaphore wait or a scheduler selection.
    hook("launched&&fast_vector!=0&&pending_irq" "launched&&!mt69_mode&&fast_vector!=0&&pending_irq")
    hook("12'h7e5:csr_known=" "12'h7e6,12'h7e5:csr_known=")
    set(saved69 "${core}")
    set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${mt6_root}/post69.svh")
    file(READ "${mt6_root}/post69.svh" post69)
    file(READ "${out}/scheduler.svh" core)
    hook("wire [31:0] mt5_command=" "${post69}
wire [31:0] mt5_command=mt69_return ? 32'(mt4_mask) :")
    hook("mt5_consume<=mt5_take || mt61_switch;" "mt5_consume<=mt5_take || mt61_switch || mt69_switch;")
    hook("mt5_take || mt61_switch), .consume" "mt5_take || mt61_switch || mt69_switch), .consume")
    file(CONFIGURE OUTPUT "${out}/scheduler.svh" CONTENT "${core}" @ONLY)
    set(core "${saved69}")
    file(APPEND "${out}/checks.svh" [=[
if (mt69_bad) n.fatal=1;
if (mt69_granted) begin
    n.mie_global=0;
    n.fetch_pc=mt69_switch ? saved_pc[mt3_winner] : s.mtvec;
    n.arch_pc=n.fetch_pc;
    n.retired.e.next_pc=n.fetch_pc;
    // A private notification lets software publish a nonwinning grant
    // without invoking another device callback or advancing the task PC.
    if (!mt69_switch) begin
        n.mcause=32'h80000010;
        n.mepc=s.mepc;
        n.mpie=s.mpie;
        n.mtval=0;
    end
end
]=])
endif()

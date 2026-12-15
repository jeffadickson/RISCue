cmake_minimum_required(VERSION 3.22)
project(RISCueMT6 NONE)
enable_testing()
option(MT61_DIRECT "Use direct task yield and semaphore handoff" ON)
option(MT62 "Use bank descriptors, token reservations and priority inheritance" ON)
option(MT63 "Reduce masked firmware work on MT6.2 hardware" ON)
option(MT64 "Claim a late external source during ordinary timer service" ON)
option(MT65 "Claim late IRQs before timer and fallback yield selection" ON)
option(MT66 "Tail-chain a pending source at dispatch or return" ON)
option(MT67 "Chain at the ready snapshot before dispatch" ON)
option(MT68 "Enable the experimental four-source fast vector table" OFF)
option(MT69 "Enable the fast semaphore vector profile" OFF)
if(MT69 AND NOT MT68)
    message(FATAL_ERROR "MT69 requires MT68")
endif()
if(MT68 AND NOT (MT61_DIRECT AND MT62 AND MT63 AND MT64 AND MT65 AND MT66 AND MT67))
    message(FATAL_ERROR "MT68 requires the MT6.7 controller")
endif()
option(MT66_CHECK_BUSY "Use the software picker oracle on the busy collision image" OFF)
option(MT_BENCH_BUSY "Use continuously yielding workers in the mt3 image" OFF)
# Extend the same PLAIN machine and register-preservation scoreboard.
set(mt6_root "${CMAKE_CURRENT_SOURCE_DIR}")
add_subdirectory(../mt5 periodic)
set(io_model "${CMAKE_CURRENT_BINARY_DIR}/io/Vmt6_io")
add_custom_command(OUTPUT "${io_model}"
    COMMAND "${VERILATOR}" --cc --exe --build --assert --coverage-line -j 2
        --top-module mt6_io --Mdir "${CMAKE_CURRENT_BINARY_DIR}/io"
        -GBANKS=${BANKS} -CFLAGS "-DIO_BANKS=${BANKS}"
        "${mt6_root}/mt6_io.sv" "${mt6_root}/io_test.cpp"
    DEPENDS mt6_io.sv io_test.cpp VERBATIM)
add_custom_target(mt6_io_test ALL DEPENDS "${io_model}")
set(control "${CMAKE_CURRENT_BINARY_DIR}/control/Vdirect_test")
add_custom_command(OUTPUT "${control}"
    COMMAND "${VERILATOR}" --binary --timing --assert --coverage-line -j 2
        --top-module direct_test --Mdir "${CMAKE_CURRENT_BINARY_DIR}/control"
        -GRESIDENT=${BANKS} -I${mt6_root} -Wno-WIDTH "${mt6_root}/direct_test.sv"
    DEPENDS direct_test.sv direct.svh VERBATIM)
add_custom_target(mt61_control ALL DEPENDS "${control}")
foreach(seed 1 42 4294967295)
    add_test(NAME control_${seed} COMMAND "${control}" +seed=${seed}
        +verilator+coverage+file+${CMAKE_CURRENT_BINARY_DIR}/control.${seed}.dat)
    add_test(NAME io_${seed} COMMAND "${io_model}" ${seed} "${CMAKE_CURRENT_BINARY_DIR}/io.${seed}.dat")
endforeach()
if(MT62 AND MT61_DIRECT)
    set(state_model "${CMAKE_CURRENT_BINARY_DIR}/state/Vbookkeeping_test")
    add_custom_command(OUTPUT "${state_model}"
        COMMAND "${VERILATOR}" --binary --timing --assert --coverage-line -j 2
            --top-module bookkeeping_test --Mdir "${CMAKE_CURRENT_BINARY_DIR}/state"
            -GRESIDENT=${BANKS} -I${mt6_root} -Wno-WIDTH "${mt6_root}/bookkeeping_test.sv"
        DEPENDS bookkeeping_test.sv bookkeeping.svh VERBATIM)
    add_custom_target(mt62_state ALL DEPENDS "${state_model}")
    foreach(seed 1 42 4294967295)
        add_test(NAME bookkeeping_${seed} COMMAND "${state_model}" +seed=${seed}
            +verilator+coverage+file+${CMAKE_CURRENT_BINARY_DIR}/state.${seed}.dat)
    endforeach()
endif()
if(MT64 AND MT63 AND MT62 AND MT61_DIRECT)
    # One-shot control is independent of the number of resident banks.
    set(window_model "${CMAKE_CURRENT_BINARY_DIR}/window/Vcollision_test")
    add_custom_command(OUTPUT "${window_model}"
        COMMAND "${VERILATOR}" --binary --timing --assert --coverage-line -j 2
            --top-module collision_test --Mdir "${CMAKE_CURRENT_BINARY_DIR}/window"
            -I${mt6_root} "${mt6_root}/collision_test.sv" "${mt6_root}/mt6_io.sv"
        DEPENDS collision_test.sv collision.svh mt6_io.sv VERBATIM)
    add_custom_target(mt64_window ALL DEPENDS "${window_model}")
    foreach(seed 1 42 4294967295)
        add_test(NAME window_${seed} COMMAND "${window_model}" +seed=${seed}
            +verilator+coverage+file+${CMAKE_CURRENT_BINARY_DIR}/window.${seed}.dat)
    endforeach()
endif()
if(MT65 AND MT64 AND MT63 AND MT62 AND MT61_DIRECT)
    set(late_model "${CMAKE_CURRENT_BINARY_DIR}/late/Vlate_test")
    add_custom_command(OUTPUT "${late_model}"
        COMMAND "${VERILATOR}" --binary --timing --assert --coverage-line -j 2
            --top-module late_test --Mdir "${CMAKE_CURRENT_BINARY_DIR}/late"
            -I${mt6_root} "${mt6_root}/late_test.sv"
        DEPENDS late_test.sv collision.svh late.svh VERBATIM)
    add_custom_target(mt65_late ALL DEPENDS "${late_model}")
    foreach(seed 1 42 4294967295)
        add_test(NAME late_${seed} COMMAND "${late_model}" +seed=${seed}
            +verilator+coverage+file+${CMAKE_CURRENT_BINARY_DIR}/late.${seed}.dat)
    endforeach()
endif()
if(MT66 AND MT65 AND MT64 AND MT63 AND MT62 AND MT61_DIRECT)
    set(tail_model "${CMAKE_CURRENT_BINARY_DIR}/tail/Vtail_test")
    add_custom_command(OUTPUT "${tail_model}"
        COMMAND "${VERILATOR}" --binary --timing --assert --coverage-line -j 2
            --top-module tail_test --Mdir "${CMAKE_CURRENT_BINARY_DIR}/tail"
            -I${mt6_root} "${mt6_root}/tail_test.sv"
        DEPENDS tail_test.sv tail.svh snapshot.svh VERBATIM)
    add_custom_target(mt66_tail ALL DEPENDS "${tail_model}")
    foreach(seed 1 42 4294967295)
        add_test(NAME tail_${seed} COMMAND "${tail_model}" +seed=${seed}
            +verilator+coverage+file+${CMAKE_CURRENT_BINARY_DIR}/tail.${seed}.dat)
    endforeach()
endif()
if(MT69)
    set(post_model "${CMAKE_CURRENT_BINARY_DIR}/post69/Vpost69_test")
    add_custom_command(OUTPUT "${post_model}"
        COMMAND "${VERILATOR}" --binary --timing --assert --coverage-line --coverage-toggle -j 2
            --top-module post69_test --Mdir "${CMAKE_CURRENT_BINARY_DIR}/post69"
            -I${mt6_root} "${mt6_root}/post69_test.sv"
        DEPENDS post69_test.sv post69.svh VERBATIM)
    add_custom_target(mt69_post ALL DEPENDS "${post_model}")
    foreach(seed 1 42 4294967295)
        add_test(NAME post69_${seed} COMMAND "${post_model}" +seed=${seed}
            +verilator+coverage+file+${CMAKE_CURRENT_BINARY_DIR}/post69.${seed}.dat)
    endforeach()
endif()

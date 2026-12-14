cmake_minimum_required(VERSION 3.22)
project(RISCueMT6 NONE)
enable_testing()
option(MT61_DIRECT "Use direct task yield and semaphore handoff" ON)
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

cmake_minimum_required(VERSION 3.22)
project(RISCueMT5 NONE)
enable_testing()
set(mt5_root "${CMAKE_CURRENT_SOURCE_DIR}")
add_subdirectory(../mt4 resident)
set(clock_model "${CMAKE_CURRENT_BINARY_DIR}/clock/Vmt5_clock")
add_custom_command(OUTPUT "${clock_model}"
    COMMAND "${VERILATOR}" --cc --exe --build --assert --coverage-line -j 1
        --top-module mt5_clock --Mdir "${CMAKE_CURRENT_BINARY_DIR}/clock"
        "${mt5_root}/rtl/mt5_clock.sv" "${mt5_root}/tests/clock.cpp"
    DEPENDS rtl/mt5_clock.sv tests/clock.cpp VERBATIM)
add_custom_target(mt5_clock_test ALL DEPENDS "${clock_model}")
foreach(seed 1 42 4294967295)
    add_test(NAME clock_${seed} COMMAND "${clock_model}" ${seed} "${CMAKE_CURRENT_BINARY_DIR}/clock.${seed}.dat")
    set_tests_properties(clock_${seed} PROPERTIES TIMEOUT 30)
endforeach()

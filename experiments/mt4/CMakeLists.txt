cmake_minimum_required(VERSION 3.22)
project(RISCueMT4 NONE)
enable_testing()
# Share the checked MT3 overlay, firmware entry and bank-preservation bench.
set(mt4_root "${CMAKE_CURRENT_SOURCE_DIR}")
add_subdirectory(../mt3 shared)
if(RTOS_SYNC OR RTOS_TICKLESS OR RTOS_BUDGET_WATCHDOG OR RTOS_STARVATION_TICKS)
    message(FATAL_ERROR "MT4 needs fixed periodic scheduling")
endif()
set(model "${CMAKE_CURRENT_BINARY_DIR}/ready/Vmt4_ready")
add_custom_command(OUTPUT "${model}"
    COMMAND "${VERILATOR}" --cc --exe --build --assert --coverage-line -j 1
        --top-module mt4_ready -GBANKS=${BANKS} --Mdir "${CMAKE_CURRENT_BINARY_DIR}/ready"
        -CFLAGS "-std=c++20 -DBANK_COUNT=${BANKS}"
        "${mt4_root}/rtl/mt4_ready.sv" "${mt4_root}/tests/ready.cpp"
    DEPENDS rtl/mt4_ready.sv tests/ready.cpp VERBATIM)
add_custom_target(mt4_model ALL DEPENDS "${model}")
foreach(seed 1 42 4294967295)
    add_test(NAME readiness_${seed} COMMAND "${model}" ${seed} "${CMAKE_CURRENT_BINARY_DIR}/ready.${seed}.dat")
    set_tests_properties(readiness_${seed} PROPERTIES TIMEOUT 30)
endforeach()

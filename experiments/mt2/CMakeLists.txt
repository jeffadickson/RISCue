cmake_minimum_required(VERSION 3.22)
project(RISCueMT2 NONE)
enable_testing()
get_filename_component(root "${CMAKE_CURRENT_SOURCE_DIR}/../.." ABSOLUTE)
set(rtl "${root}/rtl")
if(NOT DEFINED NEXRT)
    set(NEXRT "${root}/../rtos" CACHE PATH "NexRT checkout")
endif()
set(dialect 20)
if(RTOS_CXX_STANDARD MATCHES "^(20|23|26)$")
    set(dialect ${RTOS_CXX_STANDARD})
endif()
set(BANKS 4 CACHE STRING "Resident thread slots, including idle")
if(NOT BANKS MATCHES "^(4|8|16|32)$")
    message(FATAL_ERROR "BANKS must be 4, 8, 16 or 32")
endif()
find_program(VERILATOR verilator REQUIRED)
find_program(CLANG clang++-19 REQUIRED)
find_program(LLD ld.lld-19 REQUIRED)
find_program(CROSS riscv64-unknown-elf-gcc REQUIRED)
find_program(COPY riscv64-unknown-elf-objcopy REQUIRED)
find_program(NM riscv64-unknown-elf-nm REQUIRED)
execute_process(COMMAND "${CROSS}" -march=rv32im -mabi=ilp32 -print-libgcc-file-name
    OUTPUT_VARIABLE libgcc OUTPUT_STRIP_TRAILING_WHITESPACE COMMAND_ERROR_IS_FATAL ANY)
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${rtl}/riscue_pipeline_core.sv")
include(overlay.cmake)
file(GLOB headers CONFIGURE_DEPENDS "${NEXRT}/include/*.hpp" "${NEXRT}/src/*.hpp"
     "${NEXRT}/ports/riscue/*.hpp" "${CMAKE_CURRENT_SOURCE_DIR}/rtl/*.svh")
set(MT2_SEEDS "27;414;1057" CACHE STRING "Reproducible latency injection seeds")
set(port "${NEXRT}/ports/riscue")
option(MT_BENCH_BUSY "Use two continuously yielding workers" OFF)
if(MT_BENCH_BUSY)
    set(busy_flag -DRTOS_MT_BUSY=1)
endif()
set(out "${CMAKE_CURRENT_BINARY_DIR}")
foreach(profile ram mt2)
    set(count 0)
    set(enabled)
    set(vector context)
    set(cpu "${rtl}/riscue_pipeline_core.sv")
    if(profile STREQUAL mt2)
        set(count ${BANKS})
        set(enabled -DMT2_ENABLED)
        set(vector context_mt2)
        set(cpu "${out}/mt2_core.sv")
    endif()
    set(sources "${port}/start.S" "${port}/${vector}.S" "${NEXRT}/src/kernel.cpp"
        "${NEXRT}/src/memory.cpp" "${NEXRT}/examples/mt2.cpp")
    set(image "${out}/${profile}")
    add_custom_command(OUTPUT "${image}.hex" "${image}.elf" "${image}.sym"
        COMMAND "${CLANG}" --target=riscv32-none-elf -march=rv32im_zicsr -mabi=ilp32
            -std=c++${dialect} -O3 -fvectorize -fslp-vectorize -ffreestanding -nostdlib -fno-rtti
            -fno-exceptions -fdata-sections -ffunction-sections -Wall -Wextra -Werror
            -I${port} -I${NEXRT}/include -I${NEXRT}/src -DRTOS_MAX_THREADS=3
            -DRTOS_MT2_BANKS=${count} ${busy_flag} --ld-path=${LLD} -Wl,--gc-sections,-T,${port}/link.ld
            ${sources} "${libgcc}" -o "${image}.elf"
        COMMAND "${COPY}" -O verilog --verilog-data-width=4 "${image}.elf" "${image}.hex"
        COMMAND "${CMAKE_COMMAND}" -DNM=${NM} -DIMAGE=${image} -P "${CMAKE_CURRENT_SOURCE_DIR}/symbols.cmake"
        DEPENDS ${sources} ${headers} "${port}/link.ld" symbols.cmake VERBATIM)
    set(files)
    foreach(unit ft_pkg riscue_pipeline_pkg riscue_rvc riscue_jump_target riscue_execute riscue_muldiv)
        list(APPEND files "${rtl}/${unit}.sv")
    endforeach()
    list(APPEND files "${cpu}" "${rtl}/riscue_pipeline_soc.sv" "${CMAKE_CURRENT_SOURCE_DIR}/tests/tb.sv")
    add_custom_command(OUTPUT "${image}.obj/Vtb"
        COMMAND "${VERILATOR}" --binary --timing --assert --coverage-line -j 2 --top-module tb
            --Mdir "${image}.obj" -I${CMAKE_CURRENT_SOURCE_DIR}/rtl -DMT2_BANKS=${count} ${enabled}
            -DRISCUE_PIPELINE_PROTECTION=2 -DRISCUE_PLAIN_MEMORY -DRISCUE_ENABLE_COMPRESSED=0
            -Wno-UNOPTFLAT -Wno-PINMISSING -Wno-WIDTH -Wno-TIMESCALEMOD ${files}
        DEPENDS ${files} ${headers} VERBATIM)
    add_custom_target(${profile} ALL DEPENDS "${image}.obj/Vtb" "${image}.hex" "${image}.sym")
    foreach(seed IN LISTS MT2_SEEDS)
        add_test(NAME ${profile}_${seed} COMMAND "${image}.obj/Vtb" +image=${image}.hex
            +symbols=${image}.sym +seed=${seed} +verilator+coverage+file+${image}.${seed}.dat)
        # The busy RAM workload executes over twice as many simulated cycles.
        set_tests_properties(${profile}_${seed} PROPERTIES TIMEOUT 360)
        if(profile STREQUAL mt2)
            add_test(NAME normal_${seed} COMMAND "${image}.obj/Vtb" +image=${image}.hex
                +symbols=${image}.sym +seed=${seed} +normal +verilator+coverage+file+${image}.normal.${seed}.dat)
            set_tests_properties(normal_${seed} PROPERTIES TIMEOUT 360)
        endif()
    endforeach()
endforeach()

foreach(probe 1 2 3 4 5 6)
    add_test(NAME reject_${probe} COMMAND "${out}/mt2.obj/Vtb" +image=${out}/mt2.hex
        +symbols=${out}/mt2.sym +seed=1 +probe=${probe} +verilator+coverage+file+${out}/probe.${probe}.dat)
    set_tests_properties(reject_${probe} PROPERTIES TIMEOUT 10)
endforeach()

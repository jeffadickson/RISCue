cmake_minimum_required(VERSION 3.22)
project(RISCueMT3 NONE)
enable_testing()
get_filename_component(root "${CMAKE_CURRENT_SOURCE_DIR}/../.." ABSOLUTE)
set(rtl "${root}/rtl")
set(out "${CMAKE_CURRENT_BINARY_DIR}")
if(NOT DEFINED NEXRT)
    set(NEXRT "${root}/../rtos" CACHE PATH "Sibling NexRT checkout")
endif()
set(BANKS 4 CACHE STRING "Resident banks, including idle")
if(NOT BANKS MATCHES "^(4|8|16|32)$" OR RTOS_RISCUE_BANKED OR RTOS_HW_SCHED OR
   RTOS_USER_MODE OR RTOS_HW_PROTECT OR RTOS_THREAD_POOL OR RTOS_SMP OR RTOS_CLIC_BASE OR
   (DEFINED RTOS_CPU_COUNT AND NOT RTOS_CPU_COUNT STREQUAL "1"))
    message(FATAL_ERROR "MT3 requires 4, 8, 16 or 32 privileged single-hart banks")
endif()
set(MT3_SEEDS "27;414;1057" CACHE STRING "Reproducible IRQ injection seeds")
# Seeds enter both the simulator command line and the output file name.
# Refuse empty lists, duplicate tests and ambiguous decimal encodings.
if(NOT MT3_SEEDS MATCHES "^[0-9]+(;[0-9]+)*$")
    message(FATAL_ERROR "MT3_SEEDS must be a nonempty list of decimal uint32 values")
endif()
set(seen_seeds)
foreach(seed IN LISTS MT3_SEEDS)
    if(NOT seed MATCHES "^(0|[1-9][0-9]*)$" OR seed GREATER 4294967295 OR seed IN_LIST seen_seeds)
        message(FATAL_ERROR "Invalid or duplicate MT3 seed: ${seed}")
    endif()
    list(APPEND seen_seeds "${seed}")
endforeach()
set(dialect 20)
if(RTOS_CXX_STANDARD MATCHES "^(20|23|26)$")
    set(dialect ${RTOS_CXX_STANDARD})
endif()
find_program(VERILATOR verilator REQUIRED)
find_program(CLANG clang++-19 REQUIRED)
find_program(LLD ld.lld-19 REQUIRED)
find_program(CROSS riscv64-unknown-elf-gcc REQUIRED)
find_program(COPY riscv64-unknown-elf-objcopy REQUIRED)
find_program(NM riscv64-unknown-elf-nm REQUIRED)
execute_process(COMMAND "${CROSS}" -march=rv32im -mabi=ilp32 -print-libgcc-file-name
    OUTPUT_VARIABLE libgcc OUTPUT_STRIP_TRAILING_WHITESPACE COMMAND_ERROR_IS_FATAL ANY)
include(overlay.cmake)
set(port "${NEXRT}/ports/riscue")
set(exp "${CMAKE_CURRENT_SOURCE_DIR}")
set(selector "${exp}/rtl/mt3_scheduler.sv")
file(GLOB headers CONFIGURE_DEPENDS "${NEXRT}/include/*.hpp" "${NEXRT}/src/*.hpp"
     "${port}/*.hpp" "${exp}/rtl/*.svh" "${exp}/tests/*.svh")
set(files)
if(mt5_root)
    list(APPEND files "${mt5_root}/rtl/mt5_clock.sv")
    list(APPEND headers "${out}/monitor.svh" "${mt5_root}/rtl/dispatch.svh")
endif()
set(profiles mt3 oracle full full_checked)
if(mt4_root)
    list(APPEND files "${mt4_root}/rtl/mt4_ready.sv")
    list(APPEND headers "${out}/scheduler.svh" "${out}/checks.svh")
    set(profiles mt3 full full_checked full_event full_burst full_burst_measured)
endif()
foreach(unit ft_pkg riscue_pipeline_pkg riscue_rvc riscue_jump_target riscue_execute riscue_muldiv)
    list(APPEND files "${rtl}/${unit}.sv")
endforeach()
set(soc "${rtl}/riscue_pipeline_soc.sv")
            if(mt6_root AND profile STREQUAL full_stress)
                # Leave the simulation cap intact on slower or shared hosts.
                set_tests_properties(${tag} PROPERTIES TIMEOUT 1500)
            elseif(mt6_root)
    set(soc "${out}/mt6_soc.sv")
    list(APPEND files "${mt6_root}/mt6_io.sv")
    list(APPEND profiles full_stress)
endif()
list(APPEND files "${selector}" "${out}/mt3_core.sv" "${soc}" "${out}/tb.sv")
add_custom_command(OUTPUT "${out}/obj/Vtb"
    COMMAND "${VERILATOR}" --binary --timing --assert --coverage-line -j 1 --top-module tb
        --Mdir "${out}/obj" -I${out} -I${exp}/rtl -I${exp}/tests -I${mt2}/rtl
        -DMT2_BANKS=${BANKS} -DMT2_ENABLED -DRISCUE_PIPELINE_PROTECTION=2
        -DRISCUE_PLAIN_MEMORY -DRISCUE_ENABLE_COMPRESSED=0
        -Wno-UNOPTFLAT -Wno-PINMISSING -Wno-WIDTH -Wno-TIMESCALEMOD ${files}
    DEPENDS ${files} ${headers} "${out}/banks.svh" "${mt2}/rtl/commit.svh" VERBATIM)
add_custom_target(mt3_cpu ALL DEPENDS "${out}/obj/Vtb")

# The measured profile uses no software picker. The oracle profile compares
# every dispatch with the software picker and exercises priority changes.
foreach(profile IN LISTS profiles)
    set(image "${out}/${profile}")
    set(sources "${port}/start.S" "${port}/context_mt2.S" "${NEXRT}/src/kernel.cpp"
        "${NEXRT}/src/memory.cpp" "${NEXRT}/examples/mt2.cpp")
    set(check 0)
    set(max_threads 3)
    set(extra)
    set(profile_args)
    set(sync 0)
    if(profile MATCHES "^full")
        math(EXPR max_threads "${BANKS}-1")
        set(extra -DRTOS_MT3_FULL=1)
        if(profile STREQUAL full_checked)
            set(check 1)
        endif()
    endif()
    if(profile STREQUAL oracle)
        set(check 1)
        set(sync 1)
        list(APPEND sources "${NEXRT}/src/sync.cpp" "${NEXRT}/src/mutex.cpp")
    endif()
    if(mt4_root)
        list(APPEND extra -DRTOS_MT4=1)
        if(mt5_root)
            list(APPEND extra -DRTOS_MT5=1)
        endif()
        if(mt6_root)
            list(APPEND extra -DRTOS_MT6=1)
            if(MT61_DIRECT)
                list(APPEND extra -DRTOS_MT61=1)
                list(APPEND profile_args +direct61)
            endif()
            if(MT_BENCH_BUSY AND profile STREQUAL mt3)
                list(APPEND extra -DRTOS_MT_BUSY=1)
                list(APPEND profile_args +busy61)
            endif()
            if(profile STREQUAL full_stress)
                list(APPEND extra -DRTOS_MT6_STRESS=1)
                if(BANKS EQUAL 32)
                    # Keep the stress image and 31 task stacks below the boot stack.
                    list(APPEND extra -fno-unroll-loops)
                endif()
                set(check 1)
            endif()
        endif()
        if(profile STREQUAL full_event)
            set(check 1)
            list(APPEND extra -DRTOS_MT4_EVENTS=1)
        elseif(profile MATCHES "^full_burst")
            if(profile STREQUAL full_burst)
                set(check 1)
            endif()
            list(APPEND extra -DRTOS_MT_BURST=1)
        endif()
    endif()
    add_custom_command(OUTPUT "${image}.hex" "${image}.elf" "${image}.sym"
        COMMAND "${CLANG}" --target=riscv32-none-elf -march=rv32im_zicsr -mabi=ilp32
            -std=c++${dialect} -O3 -fvectorize -fslp-vectorize -ffreestanding -nostdlib -fno-rtti
            -fno-exceptions -fdata-sections -ffunction-sections -Wall -Wextra -Werror
            -I${port} -I${NEXRT}/include -I${NEXRT}/src -DRTOS_MAX_THREADS=${max_threads} ${extra}
            -DRTOS_MT2_BANKS=${BANKS} -DRTOS_MT3=1 -DRTOS_MT3_CHECK=${check} -DRTOS_SYNC=${sync}
            --ld-path=${LLD} -Wl,--gc-sections,-T,${port}/link.ld
            ${sources} "${libgcc}" -o "${image}.elf"
        COMMAND "${COPY}" -O verilog --verilog-data-width=4 "${image}.elf" "${image}.hex"
        COMMAND "${CMAKE_COMMAND}" -DNM=${NM} -DIMAGE=${image} -P "${mt2}/symbols.cmake"
        DEPENDS ${sources} ${headers} "${port}/link.ld" "${mt2}/symbols.cmake" VERBATIM)
    add_custom_target(${profile} ALL DEPENDS "${image}.hex" "${image}.sym")
    add_dependencies(${profile} mt3_cpu)
    foreach(seed IN LISTS MT3_SEEDS)
        foreach(route fast normal)
            if(profile MATCHES "^full_(burst|stress)" AND route STREQUAL fast)
                continue()
            endif()
            set(tag "${profile}_${route}_${seed}")
            add_test(NAME ${tag} COMMAND "${out}/obj/Vtb" +image=${image}.hex
                +symbols=${image}.sym +seed=${seed} +${route} +${profile} ${profile_args} +verilator+coverage+file+${tag}.dat)
            # A checked 32-bank run on the baseline pipeline took 193 s.
            # Allow host simulation time without changing the RTL cycle cap.
            if(mt6_root)
                set_tests_properties(${tag} PROPERTIES TIMEOUT 360)
            else()
                set_tests_properties(${tag} PROPERTIES TIMEOUT 60)
            endif()
        endforeach()
    endforeach()
endforeach()
set(last_probe 13)
if(mt6_root)
    set(last_probe 16)
endif()
foreach(probe RANGE 1 ${last_probe})
    add_test(NAME reject_${probe} COMMAND "${out}/obj/Vtb" +image=${out}/mt3.hex
        +symbols=${out}/mt3.sym +seed=1 +probe=${probe} +verilator+coverage+file+probe.${probe}.dat)
    set_tests_properties(reject_${probe} PROPERTIES TIMEOUT 15)
endforeach()

math(EXPR slots "${BANKS}-1")
set(diff "${out}/diff/Vmt3_scheduler")
add_custom_command(OUTPUT "${diff}"
    COMMAND "${VERILATOR}" --cc --exe --build --assert --coverage-line -j 1
        --top-module mt3_scheduler -GBANKS=${BANKS} --Mdir "${out}/diff"
        -CFLAGS "-std=c++20 -DRTOS_MAX_THREADS=${slots} -I${NEXRT}/include -I${NEXRT}/src"
        "${selector}" "${exp}/tests/differential.cpp"
    DEPENDS "${selector}" "${exp}/tests/differential.cpp" ${headers} VERBATIM)
add_custom_target(mt3_diff ALL DEPENDS "${diff}")
foreach(seed 1 42 4294967295)
    add_test(NAME differential_${seed} COMMAND "${diff}" ${seed} "${out}/diff.${seed}.dat")
    set_tests_properties(differential_${seed} PROPERTIES TIMEOUT 30)
endforeach()

# Pass linked addresses to the testbench without reserving board MMIO.
execute_process(COMMAND "${NM}" "${IMAGE}.elf" OUTPUT_VARIABLE symbols COMMAND_ERROR_IS_FATAL ANY)
file(WRITE "${IMAGE}.sym" "")
foreach(label mt_ack mt_ready mt_done mt_fast_enabled rtos_entry)
    if(NOT symbols MATCHES "([0-9a-f]+) [BbDdTt] ${label}[\r\n]")
        message(FATAL_ERROR "missing mailbox ${label}")
    endif()
    file(APPEND "${IMAGE}.sym" "${CMAKE_MATCH_1}\n")
endforeach()

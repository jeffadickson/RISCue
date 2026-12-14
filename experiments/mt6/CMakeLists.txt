cmake_minimum_required(VERSION 3.22)
project(RISCueMT6 NONE)
enable_testing()
# Extend the same PLAIN machine and register-preservation scoreboard.
set(mt6_root "${CMAKE_CURRENT_SOURCE_DIR}")
add_subdirectory(../mt5 periodic)

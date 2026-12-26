# Optional SystemC + Verilator path using the real HIF adapter and HBM4.
cmake_minimum_required(VERSION 3.20)
project(rtl_memsim LANGUAGES C CXX ASM)
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(STORAGE_CXX_STANDARD 20 CACHE STRING "SystemC standard for HIF")
if(NOT STORAGE_CXX_STANDARD STREQUAL "20")
  message(FATAL_ERROR "rtl_memsim requires a C++20 SystemC build")
endif()
include(../../cmake/hif_memsim.cmake)
storage_manifest_path(provider systemc_provider)
include("${provider}")
storage_manifest_path(protocol protocol_include)
storage_manifest_path(adapter aou_adapter)
storage_manifest_path(ucie rtl_ucie_source)
find_program(VERILATOR_BIN verilator REQUIRED)
execute_process(COMMAND "${VERILATOR_BIN}" --getenv VERILATOR_ROOT
    OUTPUT_VARIABLE vlroot OUTPUT_STRIP_TRAILING_WHITESPACE COMMAND_ERROR_IS_FATAL ANY)
find_package(verilator REQUIRED HINTS "${vlroot}" NO_DEFAULT_PATH)
if(NOT DELIVERY_RTL OR NOT EXISTS "${REFERENCE_DIR}/aou_types.h")
  message(FATAL_ERROR "Run bash integration/run.sh rtl memsim to select the RTL files and reference headers")
endif()
separate_arguments(rtl UNIX_COMMAND "${DELIVERY_RTL}")
add_executable(rtl_memsim tb/tb_full_link_rtl.cpp)
target_include_directories(rtl_memsim PRIVATE "${REFERENCE_DIR}" "${protocol}" "${adapter}" "${ucie}/src")
target_link_libraries(rtl_memsim PRIVATE StorageStacked::hif_memsim storage_systemc)
target_compile_definitions(rtl_memsim PRIVATE VERILATOR_FLOW FL_MEMSIM FL_MC_HIF
    FL_HIF_DRAM_W=32 FL_HIF_RATIO=4 FL_HIF_BL=16)
verilate(rtl_memsim SYSTEMC TRACE_VCD PREFIX Vfl_rtl_top TOP_MODULE fl_rtl_top
    SOURCES ${rtl} tb/fl_rtl_top.sv
    VERILATOR_ARGS --pins-bv 2 --assert --timescale-override 1ns/1fs --unroll-count 2048
        -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC +define+FL_MC_HIF +define+FL_MEMSIM)

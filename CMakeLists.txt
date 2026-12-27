cmake_minimum_required(VERSION 3.15...4.2)
project(invoice_compare LANGUAGES CXX)

# Compile the same SQL source that can be inspected and run in the CLI.
set(MACRO_FILE "${CMAKE_CURRENT_SOURCE_DIR}/sql/invoice_compare.sql")
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${MACRO_FILE}")
file(READ "${MACRO_FILE}" MACRO_SQL)
configure_file(src/macro.hpp.in macro.hpp @ONLY)
include_directories("${CMAKE_CURRENT_BINARY_DIR}")
build_extension_library(invoice_compare src/invoice_compare.cpp)
install(TARGETS invoice_compare_extension EXPORT "${DUCKDB_EXPORT_SET}"
        LIBRARY DESTINATION "${INSTALL_LIB_DIR}"
        ARCHIVE DESTINATION "${INSTALL_LIB_DIR}")

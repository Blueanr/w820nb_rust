cmake_minimum_required(VERSION 3.14)
set(PROJECT_NAME "edifier_core_ffi")
project(${PROJECT_NAME} LANGUAGES CXX)

include("${CMAKE_CURRENT_SOURCE_DIR}/../cargokit/cmake/cargokit.cmake")
apply_cargokit("${PROJECT_NAME}" "../rust" "edifier_core_ffi" "")

set(edifier_core_ffi_bundled_libraries
  "${${PROJECT_NAME}_cargokit_lib}"
  PARENT_SCOPE
)

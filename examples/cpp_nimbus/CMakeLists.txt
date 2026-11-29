cmake_minimum_required(VERSION 3.22)
project(cpp_nimbus LANGUAGES CXX)

add_subdirectory(../../cpp native)

# The server picks the symbols by this commit, so a failing git must stop the build.
execute_process(COMMAND git rev-parse HEAD
  WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}"
  OUTPUT_VARIABLE COMMIT_SHA OUTPUT_STRIP_TRAILING_WHITESPACE
  COMMAND_ERROR_IS_FATAL ANY)

add_executable(cpp_nimbus src/main.cc src/cart.cc src/inventory.cc)
target_compile_options(cpp_nimbus PRIVATE -Wall -Wextra)
target_compile_definitions(cpp_nimbus PRIVATE APP_VERSION="1.0.0" COMMIT_SHA="${COMMIT_SHA}")
target_link_libraries(cpp_nimbus PRIVATE incident_native)

incident_copy_handler(cpp_nimbus)
if(APPLE AND CMAKE_BUILD_TYPE STREQUAL "RelWithDebInfo")
  # The symbol tool reads DWARF from the dSYM, not from the stripped-looking binary.
  add_custom_command(TARGET cpp_nimbus POST_BUILD COMMAND dsymutil $<TARGET_FILE:cpp_nimbus>)
endif()

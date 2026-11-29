cmake_minimum_required(VERSION 3.22)
project(incident_native VERSION 0.1.0 LANGUAGES C CXX)

include(cmake/crashpad.cmake)

# handler_path NULL means "next to the executable", so every desktop app gets a copy beside it.
function(incident_copy_handler target)
  add_custom_command(TARGET ${target} POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy "${CRASHPAD_OUT}/crashpad_handler" $<TARGET_FILE_DIR:${target}>)
endfunction()

add_library(incident_native STATIC src/incident_native.cc src/internal.cc)
if(NOT ANDROID)
  target_sources(incident_native PRIVATE src/upload.cc)
endif()
target_include_directories(incident_native PUBLIC include)
target_compile_features(incident_native PUBLIC cxx_std_17)
# PUBLIC: Crashpad is built without RTTI, so every consumer of its headers must match.
target_compile_options(incident_native PUBLIC -fno-rtti PRIVATE -Wall -Wextra)
target_link_libraries(incident_native PUBLIC crashpad::client)

if(PROJECT_IS_TOP_LEVEL)
  enable_testing()
  add_executable(incident_native_test test/incident_native_test.cc)
  target_include_directories(incident_native_test PRIVATE src)
  target_compile_options(incident_native_test PRIVATE -Wall -Wextra)
  target_compile_definitions(incident_native_test PRIVATE
    TEST_HANDLER_PATH="${CRASHPAD_OUT}/crashpad_handler")
  target_link_libraries(incident_native_test PRIVATE incident_native)
  add_test(NAME incident_native_test COMMAND incident_native_test)

  # Desktop only: Android has no crashpad_handler executable and uploads from Kotlin.
  if(NOT ANDROID)
    add_executable(crash_once test/crash_once.cc)
    target_link_libraries(crash_once PRIVATE incident_native)
    incident_copy_handler(crash_once)
    add_test(NAME e2e_desktop COMMAND bash ${CMAKE_CURRENT_SOURCE_DIR}/test/e2e_desktop.sh
             ${CMAKE_CURRENT_BINARY_DIR})
    set_tests_properties(e2e_desktop PROPERTIES LABELS e2e)
  endif()
endif()

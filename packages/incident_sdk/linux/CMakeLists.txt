cmake_minimum_required(VERSION 3.14)
set(PROJECT_NAME "incident_sdk")
project(${PROJECT_NAME} LANGUAGES CXX)

set(PLUGIN_NAME "incident_sdk_plugin")
add_library(${PLUGIN_NAME} SHARED "incident_sdk_plugin.cc")
apply_standard_settings(${PLUGIN_NAME})
set_target_properties(${PLUGIN_NAME} PROPERTIES CXX_VISIBILITY_PRESET hidden)
target_compile_definitions(${PLUGIN_NAME} PRIVATE FLUTTER_PLUGIN_IMPL)
target_include_directories(${PLUGIN_NAME} INTERFACE "${CMAKE_CURRENT_SOURCE_DIR}/include")
target_link_libraries(${PLUGIN_NAME} PRIVATE flutter PkgConfig::GTK)

# Native capture is opt-in, like -PincidentNative on Android: without a Crashpad build the
# plugin still compiles and `init` answers true, so Dart capture and existing builds keep working.
if(DEFINED ENV{INCIDENT_CRASHPAD_OUT})
  set(CRASHPAD_OUT "$ENV{INCIDENT_CRASHPAD_OUT}" CACHE PATH "Crashpad build directory" FORCE)
  # incident_native is a static library linked into this shared one.
  set(CMAKE_POSITION_INDEPENDENT_CODE ON)
  # Flutter builds this folder through a symlink, so resolve it before walking up with "..".
  get_filename_component(_plugin_dir "${CMAKE_CURRENT_SOURCE_DIR}" REALPATH)
  add_subdirectory("${_plugin_dir}/../../../cpp" incident_native)
  target_link_libraries(${PLUGIN_NAME} PRIVATE incident_native)
  target_compile_definitions(${PLUGIN_NAME} PRIVATE INCIDENT_NATIVE_CAPTURE)
  # incident_native starts the handler from beside the running executable, which is the bundle root.
  # A relative destination: the runner sets CMAKE_INSTALL_PREFIX only after it adds this folder.
  install(PROGRAMS "${CRASHPAD_OUT}/crashpad_handler" DESTINATION "." COMPONENT Runtime)
endif()

set(incident_sdk_bundled_libraries "" PARENT_SCOPE)

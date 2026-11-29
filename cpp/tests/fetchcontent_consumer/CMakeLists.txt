cmake_minimum_required(VERSION 3.22)
project(incident_native_consumer CXX)
include(FetchContent)
FetchContent_Declare(incident_native
  GIT_REPOSITORY "https://github.com/hemandroid/incident-hq.git"
  GIT_TAG main
  SOURCE_SUBDIR cpp)
# CI and local checks build against this checkout instead of downloading.
if(DEFINED LOCAL_SOURCE_DIR)
  string(TOUPPER incident_native _name)
  set(FETCHCONTENT_SOURCE_DIR_${_name} "${LOCAL_SOURCE_DIR}")
endif()
FetchContent_MakeAvailable(incident_native)
add_executable(consumer main.cc)
target_link_libraries(consumer PRIVATE incident_native)
incident_copy_handler(consumer)

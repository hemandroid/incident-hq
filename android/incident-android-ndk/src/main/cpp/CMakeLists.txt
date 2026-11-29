cmake_minimum_required(VERSION 3.22)
project(incident_native_jni LANGUAGES CXX)

add_subdirectory("${CMAKE_CURRENT_LIST_DIR}/../../../../../cpp" native)

add_library(incident_native_jni SHARED incident_jni.cc)
target_link_libraries(incident_native_jni PRIVATE incident_native log)
# 16 KB pages: Android 15+ devices refuse libraries aligned to less.
target_link_options(incident_native_jni PRIVATE -Wl,-z,max-page-size=16384)

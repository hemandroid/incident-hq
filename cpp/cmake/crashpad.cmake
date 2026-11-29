# Imports the Crashpad static libraries built by tool/build_crashpad.sh into CRASHPAD_OUT.
set(CRASHPAD_OUT "" CACHE PATH "Crashpad build directory, e.g. cpp/out/mac-arm64")
set(CRASHPAD_SRC "${CMAKE_CURRENT_LIST_DIR}/../third_party/crashpad" CACHE PATH "Crashpad checkout")
if(NOT CRASHPAD_OUT)
  message(FATAL_ERROR "Set -DCRASHPAD_OUT=cpp/out/<target>; build it with cpp/tool/build_crashpad.sh")
endif()

set(_obj "${CRASHPAD_OUT}/obj")
# Dependents first: static linking resolves left to right.
set(_libs
  client/libclient.a client/libcommon.a util/libnet.a util/libutil.a
  third_party/mini_chromium/mini_chromium/base/libbase.a)
if(APPLE)
  list(APPEND _libs util/libmig_output.a)
elseif(ANDROID OR CMAKE_SYSTEM_NAME STREQUAL "Linux")
  list(APPEND _libs compat/libcompat.a)
endif()

find_package(Threads REQUIRED)
add_library(crashpad_client INTERFACE)
add_library(crashpad::client ALIAS crashpad_client)
target_include_directories(crashpad_client SYSTEM INTERFACE
  "${CRASHPAD_SRC}"
  "${CRASHPAD_SRC}/third_party/mini_chromium/mini_chromium"
  "${CRASHPAD_OUT}/gen")
foreach(_lib IN LISTS _libs)
  if(NOT EXISTS "${_obj}/${_lib}")
    message(FATAL_ERROR "${_obj}/${_lib} is missing; run cpp/tool/build_crashpad.sh")
  endif()
  target_link_libraries(crashpad_client INTERFACE "${_obj}/${_lib}")
endforeach()
if(APPLE)
  target_link_libraries(crashpad_client INTERFACE
    "-framework ApplicationServices" "-framework CoreFoundation" "-framework Foundation"
    "-framework IOKit" "-framework Security" bsm z)
elseif(ANDROID)
  target_link_libraries(crashpad_client INTERFACE log z)
elseif(CMAKE_SYSTEM_NAME STREQUAL "Linux")
  # The Linux build uses Crashpad's libcurl transport (see build_crashpad.sh).
  find_package(CURL REQUIRED)
  target_link_libraries(crashpad_client INTERFACE CURL::libcurl Threads::Threads ${CMAKE_DL_LIBS})
endif()

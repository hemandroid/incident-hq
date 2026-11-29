cmake_minimum_required(VERSION 3.22)
project(nimbus_chaos LANGUAGES C)

add_library(nimbus_chaos SHARED nimbus_chaos.c)
# 16 KB pages: Android 15+ devices refuse libraries aligned to less.
target_link_options(nimbus_chaos PRIVATE -Wl,-z,max-page-size=16384)

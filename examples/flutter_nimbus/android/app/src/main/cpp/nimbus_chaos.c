// Deliberate crash for the demo: the segfault happens in C, so only the NDK capture layer sees it.
__attribute__((visibility("default"))) void nimbus_crash_null(void) {
  volatile int *session = 0;
  *session = 42;
}

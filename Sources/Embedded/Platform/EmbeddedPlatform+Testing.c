//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2026 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

#include "EmbeddedPlatform+Testing.h"

#if defined(SWT_EMBEDDED)
SWIFT_TESTING_WEAK bool _swift_testing_getArgcArgv(swift_testing_argc_argv_t *outArgcArgv) {
  return false;
}

SWIFT_TESTING_WEAK bool _swift_testing_getEnvironment(char *_Nullable *_Nullable *_Nonnull outEnvironment) {
  return false;
}

SWIFT_TESTING_WEAK bool _swift_testing_getEmbeddedTargetInfo(const char **outEmbeddedTargetInfo) {
  return false;
}

SWIFT_TESTING_WEAK bool _swift_testing_getConsoleCapabilities(swift_testing_console_capabilities_t *outConsoleCapabilities) {
  return false;
}

SWIFT_TESTING_WEAK void _swift_testing_writeJSON(const char *path, const uint8_t *json, size_t count, const uint8_t terminator[1]) {}

SWIFT_TESTING_EXTERN void _swift_clockSuspending_getTime(int64_t *seconds, int64_t *nanoseconds);

SWIFT_TESTING_WEAK bool _swift_testing_getDurationSinceSystemEpoch(swift_testing_duration_t *outDuration) {
  int64_t seconds = 0;
  int64_t nanoseconds = 0;
  _swift_clockSuspending_getTime(&seconds, &nanoseconds);
  outDuration->seconds = (uint32_t)seconds;
  outDuration->nanoseconds = (uint32_t)nanoseconds;
  return true;
}

SWIFT_TESTING_WEAK void _swift_testing_heartbeat(void) {}

SWIFT_TESTING_EXTERN SWIFT_TESTING_NORETURN void _swift_exit(int exitCode);

SWIFT_TESTING_WEAK void _swift_testing_exit(int exitCode) {
  _swift_exit(exitCode);
}
#endif

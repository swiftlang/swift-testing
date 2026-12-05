//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2026 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

#if defined(SWT_EMBEDDED) && defined(ESP_PLATFORM)
// C Standard Library headers
#include <errno.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

// ESP-IDF headers
#include "sdkconfig.h"
#include "esp_sleep.h"
#include "esp_timer.h"

// Swift Testing headers
#include "../include/EmbeddedPlatform+Testing.h"

// MARK: - POSIX stubs

// These functions are used by the core Platform Abstraction Layer and are
// expected to be present on a POSIX-compliant system, but are not implemented
// in ESP-IDF's C library.
//
// The minimal implementations below satisfy the Platform Abstraction Layer's
// requirements, but may not implement all the functionality specified by POSIX.

SWIFT_TESTING_WEAK
int *__error(void) {
  return &errno;
}

SWIFT_TESTING_WEAK
int memset_s(void *dest, size_t destsz, int ch, size_t count) {
  memset(dest, ch, count);
  return 0;
}

// MARK: -

bool _swift_testing_getEmbeddedTargetInfo(const char **outEmbeddedTargetInfo) {
#if defined(CONFIG_IDF_TARGET) && defined(IDF_VER)
  *outEmbeddedTargetInfo = CONFIG_IDF_TARGET " (ESP-IDF " IDF_VER ")";
  return true;
#else
  return false;
#endif
}

void _swift_testing_writeToConsole(const uint8_t *chars, size_t count) {
  fwrite(chars, 1, count, stderr);
}

bool _swift_testing_getDurationSinceSystemEpoch(swift_testing_duration_t *outDuration) {
  int64_t us = esp_timer_get_time();
  outDuration->seconds = us / 1000000;
  outDuration->nanoseconds = (us % 1000000) * 1000;
  return true;
}

void _swift_testing_exit(int exitCode) {
  fflush(stdout);
  fsync(STDOUT_FILENO);
  fflush(stderr);
  fsync(STDERR_FILENO);

  esp_deep_sleep_start();
}

#endif

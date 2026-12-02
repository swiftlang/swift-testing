//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2026 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

#if defined(SWT_EMBEDDED) && defined(__ZEPHYR__)
// C Standard Library headers
#include <errno.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

// Zephyr headers
#include <zephyr/version.h>
#if KERNEL_VERSION_MAJOR < 4 || (KERNEL_VERSION_MAJOR == 4 && KERNEL_VERSION_MINOR < 2)
#error("Platform-specific misconfiguration: support for Zephyr requires Zephyr 4.2 or newer")
#else
#include <zephyr/devicetree.h>
#include <zephyr/drivers/gpio.h>
#include <zephyr/kernel.h>
#include <zephyr/sys/clock.h>
#endif

// Swift Testing headers
#include "../include/EmbeddedPlatform+Testing.h"

// MARK: - POSIX stubs

// These functions are used by the core Platform Abstraction Layer and are
// expected to be present on a POSIX-compliant system, but are not implemented
// by Zephyr's C library or POSIX layer.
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

static void toggleLED(bool on) {
#if DT_NODE_HAS_STATUS_OKAY(DT_ALIAS(led0)) && defined(CONFIG_GPIO)
  static const struct gpio_dt_spec statusLED = GPIO_DT_SPEC_GET(DT_ALIAS(led0), gpios);
  if (gpio_is_ready_dt(&statusLED)) {
    (void)gpio_pin_configure_dt(&statusLED, on ? GPIO_OUTPUT_ACTIVE : GPIO_OUTPUT_INACTIVE);
  }
#endif
}

bool _swift_testing_getEmbeddedTargetInfo(const char **outEmbeddedTargetInfo) {
  *outEmbeddedTargetInfo = CONFIG_BOARD_TARGET " (Zephyr " KERNEL_VERSION_STRING ")";
  return true;
}

void _swift_testing_writeToConsole(const uint8_t *chars, size_t count) {
  toggleLED(true);
  fwrite(chars, 1, count, stderr);
  toggleLED(false);
}

bool _swift_testing_getDurationSinceSystemEpoch(swift_testing_duration_t *outDuration) {
  struct timespec ts;
  (void)sys_clock_gettime(SYS_CLOCK_MONOTONIC, &ts);
  outDuration->seconds = ts.tv_sec;
  outDuration->nanoseconds = ts.tv_nsec;
  return true;
}

void _swift_testing_exit(int exitCode) {
  fflush(stdout);
  fflush(stderr);

  while (true) {
    k_sleep(K_FOREVER);
  }
}
#endif

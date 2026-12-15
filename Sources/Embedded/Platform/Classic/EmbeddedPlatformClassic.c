//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2026 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

#if defined(SWT_EMBEDDED) && defined(macintosh)
// Mac OS Toolbox headers
#include <Carbon.h>

// C Standard Library headers
#include <stdio.h>
#include <string.h>

// Swift Testing headers
#include "../include/EmbeddedPlatform+Testing.h"

// MARK: - System metadata

bool _swift_testing_getEmbeddedTargetInfo(const char **outEmbeddedTargetInfo) {
  static char result[384];

  if (!result[0]) {
    // Get the system version (packed as a single BCD value).
    char systemVersion[64] = "";
    {
      long systemVersionBCD = 0;
      if (noErr == Gestalt(gestaltSystemVersion, &systemVersionBCD)) {
        long major = (systemVersionBCD >> 8) & 0xF;
        long minor = (systemVersionBCD >> 4) & 0xF;
        long bugFix = systemVersionBCD & 0xF;
        if (systemVersionBCD >= 0x0760) {
          (void)snprintf(systemVersion, sizeof(systemVersion), "Mac OS %ld.%ld.%ld", major, minor, bugFix);
        } else {
          (void)snprintf(systemVersion, sizeof(systemVersion), "System %ld.%ld.%ld", major, minor, bugFix);
        }
      }
    }

    char machineName[256] = "";
    {
      long machineType = 0;
      if (noErr == Gestalt(gestaltMachineType, &machineType)) {
        Str255 machineNamePascal = { 0 };
        GetIndString(machineNamePascal, kMachineNameStrID, (short)machineType);
        if (machineNamePascal[0] > 0) {
          p2cstrcpy(machineName, machineNamePascal);
        }
      }
    }

    if (systemVersion[0] != '\0' && machineName[0] != '\0') {
      (void)snprintf(result, sizeof(result), "%s (%s)", systemVersion, machineName);
    } else if (systemVersion[0] != '\0') {
      (void)strncpy(result, systemVersion, sizeof(result));
    } else if (machineName[0] != '\0') {
      (void)strncpy(result, machineName, sizeof(result));
    } else {
      return false;
    }
  }

  *outEmbeddedTargetInfo = result;
  return true;
}

// MARK: - Console output

bool _swift_testing_getConsoleCapabilities(swift_testing_console_capabilities_t *outConsoleCapabilities) {
  // Classic Mac OS does not fully support Unicode, so only output ASCII.
  outConsoleCapabilities->useUnicodeCharacters = false;
  return true;
}

void _swift_testing_writeToConsole(const uint8_t *chars, size_t count) {
  for (size_t i = 0; i < count; i++) {
    unsigned char c = chars[i];
    if (c == 0x0A) {
      // Classic Mac OS uses '\r' instead of '\n' for newlines. Note some
      // compilers for Classic Mac OS may swap the meanings of '\r' and '\n', so
      // we use integer literals here instead.
      c = 0x0D;
    } else if (c >= 0x80) {
      // Replace UTF-8 code units.
      // TODO: if the Text Encoding Converter is installed, use it to try to map Unicode characters to the local character set
      c = '?';
    }
    fputc(c, stderr);
  }
}

// MARK: - Process lifetime

void _swift_testing_heartbeat(void) {
  // Yield to other processes without consuming any events.
  EventRecord event;
  (void)WaitNextEvent(0, &event, 0, NULL);

  // Cancel the test run if the user pressed Command-period or Escape.
  if (CheckEventQueueForUserCancel()) {
    swift_testing_embeddedCancel();
  }
}
#endif

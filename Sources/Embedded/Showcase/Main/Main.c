//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2026 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

#if !defined(SWT_EMBEDDED)
#include <stdio.h>
#include <stdlib.h>
#else
#include "../../Platform/include/EmbeddedPlatform+Testing.h"
#endif

#if defined(ESP_PLATFORM)
void app_main(void)
#elif __has_include("pico/stdlib.h")
int main(void)
#elif defined(__wasi__)
int main(int argc, char *argv[])
#else
int main(int argc, char *argv[], char *envp[])
#endif
{
#if !defined(SWT_EMBEDDED)
  fputs("This target is intended for Embedded Swift only.\n", stderr);
  return EXIT_FAILURE;
#elif defined(ESP_PLATFORM) || __has_include("pico/stdlib.h")
  swift_testing_embeddedMain(0, 0, 0);
#elif defined(__wasi__)
  swift_testing_embeddedMain(argc, argv, 0);
#else
  swift_testing_embeddedMain(argc, argv, envp);
#endif
}

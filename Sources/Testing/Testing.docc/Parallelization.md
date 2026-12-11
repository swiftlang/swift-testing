# Running tests serially or in parallel

<!--
This source file is part of the Swift.org open source project

Copyright (c) 2024 Apple Inc. and the Swift project authors
Licensed under Apache License v2.0 with Runtime Library Exception

See https://swift.org/LICENSE.txt for license information
See https://swift.org/CONTRIBUTORS.txt for Swift project authors
-->

Control whether tests run serially or in parallel.

## Overview

By default, tests run in parallel with respect to each other. Parallelization is
accomplished by the testing library using task groups, and tests generally all
run in the same process. The number of tests that run concurrently is controlled
by the Swift runtime.

<!-- TODO: discuss .serialized(for:) -->

## Protect shared state

Tests that use the same global variables, files, or database records can affect
each other's results when they run concurrently. Prefer giving each test its own
instance of the state or a distinct resource, so that its result doesn't depend
on the order in which other tests run.

Strict concurrency checking helps prevent data races, but tests can still
interfere through a sequence of individually safe operations. For example, one
test might change an actor-isolated setting while another test is suspended,
causing the second test to observe an unexpected value when it resumes.

## Use global actor isolation

For synchronous tests that access shared actor-isolated state, isolate the tests
to the same global actor. For example, these tests access a food truck's shared
order list on the main actor:

```swift
@MainActor
enum FoodTruck {
  static var orders: [String] = []
}

@MainActor
struct FoodTruckOrderTests {
  @Test func placeOrder() {
    FoodTruck.orders = []
    FoodTruck.orders.append("soup")
    #expect(FoodTruck.orders == ["soup"])
  }

  @Test func cancelOrders() {
    FoodTruck.orders = ["salad"]
    FoodTruck.orders.removeAll()
    #expect(FoodTruck.orders.isEmpty)
  }
}
```

Each test establishes its own initial state and runs synchronously on the main
actor, so the tests can't interleave their accesses to the order list. The
``Trait/serialized`` trait isn't needed for this example. Tests can also access
the main actor from a synchronous closure passed to `MainActor.run`.

Actor isolation alone doesn't serialize an entire asynchronous test. At an
`await`, a test can suspend and allow other work on the same actor to run. If a
test requires exclusive access across suspension points, consider giving it its
own state or grouping all tests that use that state in a serialized suite, as
described below. Tests outside that suite can still run concurrently with it.

Interference between tests can also reveal a problem that affects other clients
of an API. Consider whether the API should combine related state changes and
checks in a synchronous actor-isolated operation or avoid shared mutable state,
rather than requiring every caller to coordinate access separately.

## Disabling parallelization

Parallelization can be disabled on a per-function or per-suite basis using the
``Trait/serialized`` trait:

```swift
@Test(.serialized, arguments: Food.allCases) func prepare(food: Food) {
  // This function will be invoked serially, once per food, because it has the
  // .serialized trait.
}

@Suite(.serialized) struct FoodTruckTests {
  @Test(arguments: Condiment.allCases) func refill(condiment: Condiment) {
    // This function will be invoked serially, once per condiment, because the
    // containing suite has the .serialized trait.
  }

  @Test func startEngine() async throws {
    // This function will not run while refill(condiment:) is running. One test
    // must end before the other will start.
  }
}
```

When added to a parameterized test function, this trait causes that test to run
its cases serially instead of in parallel. When applied to a non-parameterized
test function, this trait has no effect. When applied to a test suite, this
trait causes that suite to run its contained test functions and sub-suites
serially instead of in parallel.

This trait is recursively applied: if it is applied to a suite, any
parameterized tests or test suites contained in that suite are also serialized
(as are any tests contained in those suites, and so on.)

This trait doesn't affect the execution of a test relative to its peers or to
unrelated tests. This trait has no effect if test parallelization is globally
disabled (by, for example, passing `--no-parallel` to the `swift test` command.)

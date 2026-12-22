//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2026 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

@testable @_spi(Experimental) @_spi(ForToolsIntegrationOnly) import Testing

#if !os(anyAppleOS) && canImport(Synchronization)
import Synchronization
#endif

/// Tests for how the runner behaves when the maximum parallelization width is
/// constrained.
///
/// These tests only look at externally observable behavior: how many tests
/// run at the same time, how many tests the runner has reported as started
/// but not yet ended, and whether every test runs exactly once. They
/// deliberately do not depend on how the runner schedules its work internally.
@Suite struct `Parallelization width tests` {
  @Test(arguments: [2, 4])
  func `With a width of N, N tests can run at once, but no more`(width: Int) async {
    let testCount = 32

    // The first tests wait until `width` of them are running at the same time,
    // so this also proves that a constrained width does not under-use the
    // allowed parallelism.
    let observation = await _observe(testCount: testCount, width: width, requiredConcurrentTests: width)

    #expect(observation.maximumConcurrentTests == width)
    #expect(observation.testsThatRan.count == testCount)
  }

  @Test(arguments: [2, 4])
  func `In a flat suite, tests beyond the width are not reported as started until a slot frees up`(width: Int) async {
    let testCount = 32

    // If the runner started tests eagerly, the tests beyond the width would
    // need to be reported as started before many tests end for this test to
    // notice. Keep the first round of tests running long enough that none of
    // them ends before that happens, even on a slow or heavily loaded machine.
    // The other tests can be short.
    let observation = await _observe(testCount: testCount, width: width, testDurations: (firstRound: .milliseconds(500), others: .milliseconds(5)))

    // A test is "in flight" between its `testStarted` and `testEnded` events.
    // How many child tasks the runner has created isn't directly observable, so
    // this uses the number of tests in flight as a stand-in for it: if the
    // runner created a task for every test up front, every test would be
    // reported as started right away and would then wait for its turn to run.
    // Each nested suite has its own limit, so this only holds for a flat suite.
    #expect(observation.maximumTestsInFlight <= width)
  }

  @Test(arguments: [
    // Fewer tests than the width, exactly the width, one more than the width,
    // and several rounds with a remainder.
    (width: 2, testCount: 1),
    (width: 2, testCount: 2),
    (width: 2, testCount: 3),
    (width: 3, testCount: 7),
  ])
  func `Every test runs exactly once`(width: Int, testCount: Int) async {
    let observation = await _observe(testCount: testCount, width: width)

    let expectedNames = (0 ..< testCount).map(Self._testName(forIndex:)).sorted()
    #expect(observation.testsThatRan.sorted() == expectedNames)
    #expect(observation.endedTests.sorted() == expectedNames)
  }

  @Test func `An unbounded width still allows every test to run at once`() async {
    let testCount = 16
    let observation = await _observe(testCount: testCount, width: .max, requiredConcurrentTests: testCount)

    #expect(observation.maximumConcurrentTests == testCount)
    #expect(observation.testsThatRan.count == testCount)
  }

  @Test func `Nested suites complete with a constrained width`() async {
    // At a width of 2, both the outer suite and each inner suite have more
    // children (3) than can run at once.
    var configuration = Configuration()
    configuration.maximumParallelizationWidth = 2

    let tests = Mutex<[String]>()
    configuration.eventHandler = { event, context in
      if case .testEnded = event.kind, let test = context.test, !test.isSuite {
        tests.withLock { $0.append(test.name) }
      }
    }

    await runTest(for: _NestedWidthFixture.self, configuration: configuration)

    let expected = ["outer()", "a1()", "a2()", "a3()", "b1()", "b2()", "b3()"]
    #expect(tests.rawValue.sorted() == expected.sorted())
  }
}

// MARK: - Helpers

extension `Parallelization width tests` {
  /// Get the name of the test at a given index in a generated batch of tests.
  ///
  /// - Parameters:
  ///   - index: The index of the test within the batch.
  ///
  /// - Returns: A name that is unique within a batch.
  private static func _testName(forIndex index: Int) -> String {
    "constrainedWidthTest\(index)"
  }

  /// What was observed while running a batch of tests.
  ///
  /// Both the tests themselves and the event handler update an instance of
  /// this type, guarded by a mutex, while the tests run.
  private struct _Observation: Sendable {
    /// The number of tests running right now.
    var concurrentTests = 0

    /// The highest value `concurrentTests` has reached.
    var maximumConcurrentTests = 0

    /// Whether `concurrentTests` has reached the number of tests that were
    /// required to run at the same time, releasing any tests waiting for that.
    var requiredConcurrencyReached = false

    /// The names of the tests that ran.
    var testsThatRan = [String]()

    /// The number of tests between a `testStarted` and a `testEnded` event.
    var testsInFlight = 0

    /// The highest value `testsInFlight` has reached.
    var maximumTestsInFlight = 0

    /// The names of the tests for which a `testEnded` event was posted.
    var endedTests = [String]()

    /// The issues that were recorded.
    var issues = [Issue]()
  }

  /// Run a flat list of tests and record what happened.
  ///
  /// - Parameters:
  ///   - testCount: The number of tests to run. Each test sleeps briefly so
  ///     that tests overlap when the width allows it.
  ///   - width: The maximum parallelization width to configure.
  ///   - requiredConcurrentTests: If greater than zero, the first tests wait
  ///     until this many of them are running at the same time before any of
  ///     them continues. This makes it deterministic to check that a given
  ///     amount of parallelism is reachable. The value must be no greater than
  ///     `width` or `testCount`.
  ///   - testDurations: How long each test sleeps for, after any waiting for
  ///     other tests. The first `width` tests (the first round that can run at
  ///     once) sleep for `firstRound`, and all other tests sleep for `others`.
  ///
  /// - Returns: What was observed while the tests ran.
  ///
  /// None of these tests record issues themselves, and an issue recorded
  /// while they run wouldn't otherwise be visible to the calling test, so this
  /// function also expects that no issues were recorded.
  private func _observe(
    testCount: Int,
    width: Int,
    requiredConcurrentTests: Int = 0,
    testDurations: (firstRound: Duration, others: Duration) = (.milliseconds(5), .milliseconds(5))
  ) async -> _Observation {
    precondition(requiredConcurrentTests <= min(width, testCount), "\(requiredConcurrentTests) tests can never run at the same time")

    let observation = Mutex(_Observation())

    let tests = (0 ..< testCount).map { index in
      let name = Self._testName(forIndex: index)
      let duration = index < width ? testDurations.firstRound : testDurations.others
      return Test(name: name) { @Sendable in
        observation.withLock { state in
          state.testsThatRan.append(name)
          state.concurrentTests += 1
          state.maximumConcurrentTests = max(state.maximumConcurrentTests, state.concurrentTests)
          if requiredConcurrentTests > 0 && state.concurrentTests >= requiredConcurrentTests {
            state.requiredConcurrencyReached = true
          }
        }
        defer {
          observation.withLock { $0.concurrentTests -= 1 }
        }

        if requiredConcurrentTests > 0 {
          // If fewer than `requiredConcurrentTests` tests can ever run at once
          // (for example, because of a bug in the runner), the tests that are
          // already running would wait here forever, since they occupy the
          // slots the other tests need. Give up after a while so that the
          // caller's expectation fails rather than the run never finishing.
          let deadline = ContinuousClock.now.advanced(by: .seconds(120))
          while !observation.withLock({ $0.requiredConcurrencyReached }) && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(1))
          }
        }
        try await Task.sleep(for: duration)
      }
    }

    var configuration = Configuration()
    configuration.maximumParallelizationWidth = width
    configuration.eventHandler = { event, context in
      switch event.kind {
      case let .issueRecorded(issue):
        observation.withLock { $0.issues.append(issue) }
      case .testStarted:
        guard let test = context.test, !test.isSuite else { return }
        observation.withLock { state in
          state.testsInFlight += 1
          state.maximumTestsInFlight = max(state.maximumTestsInFlight, state.testsInFlight)
        }
      case .testEnded:
        guard let test = context.test, !test.isSuite else { return }
        observation.withLock { state in
          state.testsInFlight -= 1
          state.endedTests.append(test.name)
        }
      default:
        break
      }
    }

    let runner = await Runner(testing: tests, configuration: configuration)
    await runner.run()

    let result = observation.rawValue
    #expect(result.issues.isEmpty)
    return result
  }
}

// MARK: - Fixtures

/// A suite hierarchy used to check that nested suites make progress when the
/// width is constrained. Tests sleep briefly so that sibling suites overlap.
@Suite(.hidden)
private struct _NestedWidthFixture {
  @Test func outer() async throws { try await Task.sleep(for: .milliseconds(5)) }

  @Suite struct A {
    @Test func a1() async throws { try await Task.sleep(for: .milliseconds(5)) }
    @Test func a2() async throws { try await Task.sleep(for: .milliseconds(5)) }
    @Test func a3() async throws { try await Task.sleep(for: .milliseconds(5)) }
  }

  @Suite struct B {
    @Test func b1() async throws { try await Task.sleep(for: .milliseconds(5)) }
    @Test func b2() async throws { try await Task.sleep(for: .milliseconds(5)) }
    @Test func b3() async throws { try await Task.sleep(for: .milliseconds(5)) }
  }
}

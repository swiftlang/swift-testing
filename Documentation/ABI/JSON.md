# JSON schema

<!--
This source file is part of the Swift.org open source project

Copyright (c) 2024 Apple Inc. and the Swift project authors
Licensed under Apache License v2.0 with Runtime Library Exception

See https://swift.org/LICENSE.txt for license information
See https://swift.org/CONTRIBUTORS.txt for Swift project authors
-->

This document outlines the JSON schemas used by the testing library for its ABI
entry point and for the `--event-stream-output-path` command-line argument. For
more information about the ABI entry point, see the documentation for
[ABI.v0.EntryPoint](https://github.com/search?q=repo%3Aswiftlang%2Fswift-testing%20EntryPoint&type=code).

## Modified Backus-Naur form

This schema is expressed using a modified Backus-Naur syntax. `{`, `}`, `:`, and
`,` represent their corresponding JSON tokens. `\n` represents an ASCII newline
character.

The order of keys in JSON objects is not normative. Whitespace in this schema is
not normative; it is present to help the reader understand the content of the
various JSON objects in the schema. The event stream is output using the JSON
Lines format and does not include newline characters (except **one** at the end
of the `<output-record>` rule as used in the `<output-stream>` rule.)

Trailing commas in JSON objects and arrays are only to be included where
syntactically valid.

### Common data types

`<string>`, `<number>`, and `<integer>` are defined as per JSON. `<array:T>`
represents an array (also defined as in JSON) whose elements all follow rule
`<T>`.

```
<bool> ::= true | false ; as in JSON

<source-location> ::= {
  ["fileID": <string>,] ; the Swift file ID of the file if available, as per
                        ; SE-0274 § "Specification of the #file string format"
  "filePath": <string>, ; the compile-time path to the file
  "line": <number>,
  "column": <number>,
}

<instant> ::= {
  "absolute": <number>, ; floating-point seconds since system-defined epoch
  "since1970": <number>, ; floating-point seconds since 1970-01-01 00:00:00 UT
}

<byte> ::= 0 .. 255 ; an 8-bit unsigned byte in standard base 10 notation
<bytes> ::= <array:byte> | <base64-string> ; either an array of bytes, or a
  ; Base64-encoded representation of an octet stream
<base64-string> ::= <string> ; using the standard alphabet, as per RFC 4648

<version> ::= "version": <version-number>
<version-number> ::= 0 | "<version core>" ; as per https://semver.org

<comment> ::= <string> ; human-readable, developer-supplied text

<time> ::= <number> ; timestamp or duration expressed in (floating-point) seconds

<numeric-range> ::= {
  ["min": <integer>,] ; lower-bound, inclusive
  ["max": <integer>] ; upper-bound, inclusive, must be ≥ min (if present)
}
```

<!--
TODO: implement input/configuration

### Configuration

A single configuration is passed into the testing library prior to running any
tests and, as the name suggests, configures the test run. The configuration is
encoded as a single [JSON Lines](https://jsonlines.org) value.

```
<configuration-record> ::= {
  <version>,
  "kind": "configuration",
  "payload": <configuration>
}

<configuration> ::= {
  ["verbosity": <number>,] ; 0 is the default; higher means more verbose output
                           ; while negative values mean quieter output.
  ["filters": <array:test-filter>,] ; how to filter the tests in the test run
  ["parallel": <bool>,] ; whether to enable parallel testing (on by default)
  ; more TBD
}

<test-filter> ::= <test-filter-tag> | <test-filter-id>

<test-filter-action> ::= "include" | "exclude"

<test-filter-tag> ::= {
  "action": <test-filter-action>,
  "tags": <array:string>, ; the names of tags to include
  "operator": <test-filter-tag-operator> ; how to combine the values in "tags"
}

<test-filter-tag-operator> ::= "any" | "all"

<test-filter-id> ::= {
  "action": <test-filter-action>,
  "id": <test-id> ; the ID of the test to filter in/out
}
```
-->

### Streams

A stream consists of a sequence of values encoded as [JSON Lines](https://jsonlines.org).
A single instance of `<output-stream>` is defined per test process and can be
accessed by passing `--event-stream-output-path` to the test executable created
by `swift build --build-tests`.

```
<output-stream> ::= <output-record>\n | <output-record>\n <output-stream>
```

### Records

Records represent the values produced on a stream. Each record is encoded on a
single line and can be decoded independently of other lines. If a decoder
encounters a record whose `"kind"` field is unrecognized, the decoder should
ignore that line.

```
<output-record> ::= <test-record> | <event-record>

<test-record> ::= {
  <version>,
  "kind": "test",
  "payload": <test>
}

<event-record> ::= {
  <version>,
  "kind": "event",
  "payload": <event>
}
```

### Tests

Test records represent individual test functions and test suites. Test records
are passed through the record stream **before** most events.

<!--
If a test record represents a parameterized test function whose inputs are
enumerable and can be independently replayed, the test record will include an
additional `"testCases"` field describing the individual test cases.
-->

```
<test> ::= <test-suite> | <test-function>

<test-suite> ::= {
  "kind": "suite",
  "name": <string>, ; the unformatted, unqualified type name
  ["displayName": <string>,] ; the user-supplied custom display name
  "sourceLocation": <source-location>, ; where the test suite is defined
  "id": <test-id>,
  ["tags": <array:tag>,] ; the tags associated with this test suite
  ["bugs": <array:bug>,] ; the bugs associated with this test suite
  ["timeLimit": <number>,] ; the time limit associated with this test suite
}

<test-function> ::= {
  "kind": "function",
  "name": <string>, ; the unformatted function name
  ["displayName": <string>,] ; the user-supplied custom display name
  "sourceLocation": <source-location>, ; where the test is defined
  "id": <test-id>,
  "isParameterized": <bool>, ; is this a parameterized test function or not?
  ["tags": <array:tag>,] ; the tags associated with this test function
  ["bugs": <array:bug>,] ; the bugs associated with this test function
  ["timeLimit": <number>,] ; the time limit associated with this test function
}

<test-id> ::= <string> ; an opaque string representing the test case

<tag> ::= <string> ; a string representation of a tag

<bug> ::= {
  ["url": <string>,] ; the bug URL
  ["id": <string>,] ; the bug id
  ["title": <string>,] ; the human readable bug title
}
```

<!--
  TODO: define a round-trippable format for a test case ID
  ["testCases": <array:test-case>] ; if "isParameterized": true and the inputs
                                   ; are enumerable, all test case IDs,
                                   ; otherwise not present

<test-case> ::= {
  "id": <string>, ; an opaque string representing the test case
  "displayName": <string> ; a string representing the corresponding Swift value
}
```
-->

### Events

Event records represent things that can happen during testing. They include
information about the event such as when it occurred and where in the test
source it occurred. They also include a `"messages"` field that contains
sufficient information to display the event in a human-readable format.

```
<event> ::= {
  "kind": <event-kind>,
  "instant": <instant>, ; when the event occurred
  ["issue": <issue>,] ; the recorded issue (if "kind" is "issueRecorded")
  ["attachment": <attachment>,] ; the attachment (if kind is "valueAttached")
  ["comments": <array:comment>,] ; comments provided by the test author
  ["messages": <array:message>,]
  ["sourceLocation": <source-location>,] ; where the event occurred, if known
  ["testID": <test-id>,]
  ["iteration": <number>,] ; the iteration number (if the event is recorded
                           ; during test execution)
}

<event-kind> ::= "runStarted" | "testStarted" | "testCaseStarted" |
  "issueRecorded" | "testCaseEnded" | "testEnded" | "testSkipped" |
  "runEnded" | "valueAttached" | "testCancelled" | "testCaseCancelled"
  ; additional event kinds may be added in the future

<issue> ::= {
  "severity": <string>, ; the severity of the issue
  "isFailure": <bool>, ; if the issue is a failing issue
  ["expression": <expression>,] ; an expression associated with the issue
  ["error": <error>,] ; the associated error, if any
  ["confirmationMiscount": <miscount>,] ; an associated confirmation miscount (too high or too low)
  ["exceededTimeLimit": <time>,] ; the time limit, in seconds, that was exceeded
  ["isKnown": <bool> | <comment>] ; whether the issue is known (optionally, the comment associated with the known issue)
}

<attachment> ::= {
  ["path": <string>,] ; the absolute path to the attachment on disk
  ["bytes": <bytes>,] ; the serialized form of the attachment
  ["error": <error>,] ; an error previously encountered when trying to save the
                      ; attachment
  ["preferredName": <string>,] ; the preferred name of the attachment when
                               ; saving it to disk
}

<message> ::= {
  "symbol": <message-symbol>,
  "text": <string>, ; the human-readable text of this message
}

<message-symbol> ::= "default" | "skip" | "pass" | "passWithKnownIssue" |
  "fail" | "difference" | "warning" | "details"

<error> ::= {
  ["code": <integer>,]
  ["domain": <string>,]
  ["description": <string>,]
  ["type": <type-info>]
}

<miscount> ::= {
  "actual": <integer>, ; actual confirmation count
  "expected": <integer> ; when the confirmation specifies a single count
            | <numeric-range> ; when the confirmation specifies a range
}

<expression> ::= {
  "sourceCode": <string>, ; unmodified source code
  ["value": <expression-value>,] ; the expression's value if available
  ["type": <type-info>,] ; type for the runtime value
  ["children": <array:expression>] ; subexpressions, if present
}

<expression-value> ::= <string> ; a description of the value

<type-info> ::= {
  ["fullyQualifiedName": <string>,]  ; e.g. "Swift.Bool", "std::string"
  ["unqualifiedName": <string>,]   ; e.g. "Bool", "string"
  ["mangledName": <string>,] ; e.g. "$sSb", "_ZNSt3__112basic_string..."
}
```

<!--
  ["testID": <test-id>,
    ["testCase": <test-case>]]
-->

## See Also

### Relevant Swift Evolution proposals

| Proposal Number | Summary | Swift Version | Schema Version |
|:-|-|-:|-:|
| [ST-0002](https://github.com/swiftlang/swift-evolution/blob/main/proposals/testing/0002-json-abi.md) | Introduced the initial version of this JSON schema. | 6.0 | `0` |
| [ST-0009](https://github.com/swiftlang/swift-evolution/blob/main/proposals/testing/0009-attachments.md#integration-with-supporting-tools) | Added attachments. | 6.2 | `0` |
| [ST-0013](https://github.com/swiftlang/swift-evolution/blob/main/proposals/testing/0013-issue-severity-warning.md#event-stream) | Added test issue `severity` and `isFailure`. | 6.3 | `"6.3"` |
| [ST-0016](https://github.com/swiftlang/swift-evolution/blob/main/proposals/testing/0016-test-cancellation.md#integration-with-supporting-tools) | Added test cancellation. | 6.3 | `"6.3"` |
| [ST-0019](https://github.com/swiftlang/swift-evolution/blob/main/proposals/testing/0019-include-tags-bugs-and-timeline-in-event-stream.md#json-schema-changes) | Added `tags`, `bugs`, and `timeLimit`. | 6.4 | `"6.4"` |
| [ST-0020](https://github.com/swiftlang/swift-evolution/blob/main/proposals/testing/0020-sourcelocation-filepath.md#detailed-design) | Added `filePath`. | 6.3 | `"6.3"` |
| [ST-0024](https://github.com/swiftlang/swift-evolution/blob/main/proposals/testing/0024-per-test-case-repetitions.md)| Added `iteration`. | 6.4 | `"6.4"` |
| [ST-0030](https://github.com/swiftlang/swift-evolution/blob/main/proposals/testing/0030-attachment-json-enhancements.md)| Added data payload for attachments. | 6.5 | `"6.5"` |

### External definitions and standards

| | Applicable Standard | Reference URL |
|-|-|-|
| Base64 Encoding | RFC 4648 | https://www.rfc-editor.org/info/rfc4648/ |
| JSON | ECMA-404 | https://ecma-international.org/publications-and-standards/standards/ecma-404/ |
| Semantic Versioning (SemVer) | - | https://semver.org |
| Swift File IDs | SE-0274 | https://github.com/swiftlang/swift-evolution/blob/main/proposals/0274-magic-file.md |

//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2024 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

#if !SWT_NO_FOUNDATION
public import Foundation

@available(_spanAPI, *)
extension AttachableSpan {
  /// Construct an instance of this type that views the given data's underlying
  /// contiguous memory.
  ///
  /// - Parameters:
  ///   - data: The data to view.
  @_lifetime(immortal)
  public init(viewing data: Data) {
    unsafe self.init(owner: data, span: data.span)
  }
}
#endif

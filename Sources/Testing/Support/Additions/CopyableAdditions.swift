//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2025–2026 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

#if !hasFeature(Embedded)
/// A helper protocol for ``makeExistential(_:)``.
private protocol _CopierProtocol<Referent> {
  /// The type of value that a conforming type can copy.
  associatedtype Referent

  /// Cast the given value to `Any`.
  ///
  /// - Parameters:
  ///   - value: The value to cast.
  ///
  /// - Returns: `value` cast to `Any`.
  static func cast(_ value: Referent) -> Any

  /// A metatype reference to ``Referent``.
  static var type: Any.Type { get }
}

/// A helper type for ``makeExistential(_:)``
private struct _Copier<Referent> where Referent: ~Copyable & ~Escapable {}

extension _Copier: _CopierProtocol where Referent: Copyable & Escapable {
  static func cast(_ value: Referent) -> Any {
    value
  }

  static var type: Any.Type {
    Referent.self
  }
}
#endif

#if !hasFeature(Embedded)
/// Copy a value to an existential box if its type conforms to `Copyable` and
/// `Escapable`.
///
/// - Parameters:
///   - value: The value to copy.
///
/// - Returns: A copy of `value` in an existential box, or `nil` if the type of
///   `value` does not conform to `Copyable`.
///
/// When using Embedded Swift, this function always returns `nil`.
@available(_castingWithNonCopyableGenerics, *)
func makeExistential<T>(_ value: borrowing T) -> Any? where T: ~Copyable & ~Escapable {
  if let type = _Copier<T>.self as? any _CopierProtocol<T>.Type {
    return type.cast(value)
  }
  return nil
}

/// Cast a type to `Any.Type` if it conforms to `Copyable` and `Escapable`.
///
/// - Parameters:
///   - value: The value to copy.
///
/// - Returns: A copy of `value` in an existential box, or `nil` if the type of
///   `value` does not conform to `Copyable`.
///
/// When using Embedded Swift, this function always returns `nil`.
@available(_castingWithNonCopyableGenerics, *)
func makeExistential<T>(_ type: T.Type) -> Any.Type? where T: ~Copyable & ~Escapable {
  if let type = _Copier<T>.self as? any _CopierProtocol<T>.Type {
    return type.type
  }
  return nil
}
#else
func makeExistential<T>(_ value: borrowing T) -> Any? where T: ~Copyable & ~Escapable {
  nil
}

func makeExistential<T>(_ type: T.Type) -> Any.Type? where T: ~Copyable & ~Escapable {
  nil
}
#endif

// MARK: -

/// Reinterpret a value as an instance of the same type referred to under
/// another generic type name.
///
/// - Parameters:
///   - value: The value to cast.
///   - type: The type to cast `value` to.
///
/// - Returns: `value`, reinterpreted as an instance of `type`, if the type of
///   `value` is equal to `type`, or `nil` if `value` is not an instance of that
///   type.
///
/// This function is useful when a value is expected to be an instance of some
/// type, but your reference to that other type is through a different generic
/// parameter and the compiler cannot see that the two types are equivalent.
///
/// @Comment {
///   This function is not the same as C++'s `reinterpret_cast<T>()` operator,
///   but a more accurate name is not presenting itself at this time.
/// }
///
/// @Comment {
///   Despite the use of an unsafe pointer in this function's implementation,
///   the operation it performs is both type-safe and memory-safe.
/// }
@available(_castingWithNonCopyableGenerics, *)
@safe
func reinterpretCast<T, U>(_ value: consuming T, to type: U.Type) -> U? where T: ~Copyable, U: ~Copyable {
  var value: T? = value
  return withUnsafeMutablePointer(to: &value) { value in
#if !hasFeature(Embedded)
    let value = unsafe value as? UnsafeMutablePointer<U?>
#else
    let value = unsafe (value as Any) as? UnsafeMutablePointer<U?>
#endif
    guard let value else {
      return nil
    }
    return unsafe value.pointee.take()
  }
}

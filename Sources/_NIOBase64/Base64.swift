//===----------------------------------------------------------------------===//
//
// This source file is part of the SwiftNIO open source project
//
// Copyright (c) 2017-2023 Apple Inc. and the SwiftNIO project authors
// Licensed under Apache License v2.0
//
// See LICENSE.txt for license information
// See CONTRIBUTORS.txt for the list of SwiftNIO project authors
//
// SPDX-License-Identifier: Apache-2.0
//
//===----------------------------------------------------------------------===//

// Changed by rule.codes: the coding is rule.codes' `IETF RFC 4648`.

public import Byte
public import IETF_RFC_4648

extension String {
    /// Base64 encode a collection of UInt8 to a string, without the use of Foundation.
    @available(*, deprecated, message: "This API was unintentionally made public.")
    @inlinable
    public init<Buffer: Collection>(base64Encoding bytes: Buffer) where Buffer.Element == UInt8 {
        self.init(_base64Encoding: bytes)
    }

    @available(*, deprecated, message: "This API was unintentionally made public.")
    @inlinable
    public func base64Decoded() throws -> [UInt8] {
        try self._base64Decoded()
    }

    /// Base64 encode a collection of UInt8 to a string, without the use of Foundation.
    @inlinable
    public init<Buffer: Collection>(_base64Encoding bytes: Buffer) where Buffer.Element == UInt8 {
        self = Base64.encode(bytes: bytes)
    }

    @inlinable
    public func _base64Decoded() throws -> [UInt8] {
        try Base64.decode(string: self)
    }
}

public enum Base64Error: Error {
    case invalidLength
    case invalidCharacter
}

@usableFromInline
internal enum Base64: Sendable {

    @inlinable
    static func encode<Buffer: Collection>(bytes: Buffer) -> String where Buffer.Element == UInt8 {
        var string = String()
        string.reserveCapacity((bytes.count + 2) / 3 * 4)
        IETF.RFC.`4648`.Base64.encode(bytes.lazy.map { Byte($0) }, into: &string)
        return string
    }

    @inlinable
    static func decode(string: String) throws -> [UInt8] {
        guard string.count % 4 == 0 else {
            throw Base64Error.invalidLength
        }
        let strictness = IETF.RFC.`4648`.Strictness(rejectWhitespace: true, rejectNonzeroTrailingBits: false)
        guard let decoded = IETF.RFC.`4648`.Base64.decode(string, strictness: strictness) else {
            throw Base64Error.invalidCharacter
        }
        return decoded.map { UInt8($0) }
    }
}

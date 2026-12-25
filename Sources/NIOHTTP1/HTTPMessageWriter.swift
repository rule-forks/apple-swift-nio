// ===----------------------------------------------------------------------===//
//
// This source file is part of the SwiftNIO open source project
//
// Copyright (c) 2026 the rule.codes project authors
// Licensed under Apache License v2.0
//
// See LICENSE.txt for license information
//
// SPDX-License-Identifier: Apache-2.0
//
// ===----------------------------------------------------------------------===//

import IETF_RFC_9112
import NIOCore

struct HTTPMessageWriter: IETF.RFC.`9112`.Message.Sink.`Protocol` {
    var buffer: ByteBuffer
}

extension ByteBuffer {
    mutating func writeMessage(_ body: (inout HTTPMessageWriter) -> Void) {
        var writer = HTTPMessageWriter(buffer: consume self)
        body(&writer)
        self = writer.buffer
    }
}

extension HTTPMessageWriter {

    mutating func write(literal: StaticString) {
        self.buffer.writeStaticString(literal)
    }

    mutating func write(text: String) {
        self.buffer.writeString(text)
    }
}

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

import Byte
import Cardinal
import IETF_RFC_9110
import IETF_RFC_9112
import NIOCore
import Stream

private typealias Wire = IETF.RFC.`9112`

struct HTTPMessageReader {
    enum Part {
        case request(HTTPRequestHead)
        case response(HTTPResponseHead)
        case body(ByteBuffer)
        case end(HTTPHeaders?, leavesHTTP: Bool)
    }

    private enum Engine {
        case request(Wire.Connection.Server.Decoder)
        case response(Wire.Connection.Client.Decoder)
    }

    private enum Message {
        case requestHead(Wire.Request.Head)
        case responseHead(Wire.Response.Head)
        case body(count: Int)
        case end(IETF.RFC.`9110`.Message.Trailers)
        case tunnel
    }

    private var engine: Engine
    private let limits: NIOHTTPDecoderLimitConfiguration
    private var isBetweenMessages = true
    private var isUpgrade = false
    private var closesAfterMessage = false
    private var isRefusedSwitch = false
    private var hasSwitched = false
    private var fieldCount = 0
    private var fieldListSize = 0

    init(kind: HTTPDecoderKind, limits: NIOHTTPDecoderLimitConfiguration) {
        self.limits = limits
        let wireLimits = Self.wireLimits(limits)
        switch kind {
        case .request:
            self.engine = .request(.init(limits: wireLimits, targets: .encoded))

        case .response:
            self.engine = .response(.init(limits: wireLimits))
        }
    }

    mutating func expect(_ method: HTTPMethod) {
        guard case .response(var decoder) = self.engine else { return }
        switch method {
        case .HEAD: decoder.expect(.head)

        case .CONNECT: decoder.expect(.connect)

        default: decoder.expect(.get)
        }
        self.engine = .response(decoder)
    }

    mutating func next(_ buffer: inout ByteBuffer) throws -> Part? {
        while true {
            if self.isRefusedSwitch, self.hasSwitched, buffer.readableBytes > 0 { throw HTTPParserError.invalidConstant }
            if self.isBetweenMessages {
                Self.skipEmptyLines(&buffer)
                guard !self.closesAfterMessage || buffer.readableBytes == 0 else {
                    throw HTTPParserError.closedConnection
                }
                Self.readRTSPAsHTTP(&buffer)
                try self.requireKnownStart(buffer)
            }
            switch try self.decode(buffer) {
            case .more(let consumed):
                buffer.moveReaderIndex(forwardBy: consumed)
                return nil

            case .skipped(let consumed):
                buffer.moveReaderIndex(forwardBy: consumed)

            case .message(let message, let consumed):
                return try self.part(message, consumed: consumed, of: &buffer)
            }
        }
    }

    mutating func end(_ buffer: ByteBuffer) throws -> Part? {
        guard !self.isRefusedSwitch else { throw HTTPParserError.invalidEOFState }
        var rest = buffer
        Self.skipEmptyLines(&rest)
        do {
            switch self.engine {
            case .request(var decoder):
                let event = try rest.withUnsafeReadableBytes { bytes in
                    try bytes.withMemoryRebound(to: Byte.self) { try decoder.end($0.span) }
                }
                self.engine = .request(decoder)
                guard case .end(let trailers) = event else { return nil }
                return .end(try self.headers(of: trailers), leavesHTTP: self.isUpgrade)

            case .response(var decoder):
                let event = try rest.withUnsafeReadableBytes { bytes in
                    try bytes.withMemoryRebound(to: Byte.self) { try decoder.end($0.span) }
                }
                self.engine = .response(decoder)
                switch event {
                case .end(let trailers):
                    return .end(try self.headers(of: trailers), leavesHTTP: self.isUpgrade)

                case .tunnel:
                    return .end(nil, leavesHTTP: !self.isRefusedSwitch)

                case .head, .body, nil:
                    return nil
                }
            }
        } catch let error as Wire.Connection.Server.Decoder.Error {
            throw Self.translate(error)
        } catch let error as Wire.Connection.Client.Decoder.Error {
            throw Self.translate(error)
        }
    }

    private mutating func decode(_ buffer: ByteBuffer) throws -> Stream.Decoded<Message> {
        switch self.engine {
        case .request(var decoder):
            let step: Stream.Decoded<Wire.Connection.Server.Decoder.Event>
            do {
                step = try buffer.withUnsafeReadableBytes { bytes in
                    try bytes.withMemoryRebound(to: Byte.self) { try decoder.decode($0.span) }
                }
            } catch let error as Wire.Connection.Server.Decoder.Error {
                if case .message(.request(.length(.transferEncodingWithContentLength))) = error,
                    Self.contentLengthComesFirst(buffer)
                {
                    throw HTTPParserError.unknown
                }
                throw Self.translate(error)
            }
            self.engine = .request(decoder)
            switch step {
            case .more(let consumed): return .more(consumed: consumed)
            case .skipped(let consumed): return .skipped(consumed: consumed)
            case .message(.head(let head), let consumed): return .message(.requestHead(head), consumed: consumed)

            case .message(.body(let piece), let consumed):
                return .message(.body(count: piece.count), consumed: consumed)

            case .message(.end(let trailers), let consumed): return .message(.end(trailers), consumed: consumed)
            }

        case .response(var decoder):
            let step: Stream.Decoded<Wire.Connection.Client.Decoder.Event>
            do {
                step = try buffer.withUnsafeReadableBytes { bytes in
                    try bytes.withMemoryRebound(to: Byte.self) { try decoder.decode($0.span) }
                }
            } catch let error as Wire.Connection.Client.Decoder.Error {
                throw Self.translate(error)
            }
            self.engine = .response(decoder)
            switch step {
            case .more(let consumed): return .more(consumed: consumed)
            case .skipped(let consumed): return .skipped(consumed: consumed)
            case .message(.head(let head), let consumed): return .message(.responseHead(head), consumed: consumed)

            case .message(.body(let piece), let consumed):
                return .message(.body(count: piece.count), consumed: consumed)

            case .message(.end(let trailers), let consumed): return .message(.end(trailers), consumed: consumed)
            case .message(.tunnel, let consumed): return .message(.tunnel, consumed: consumed)
            }
        }
    }

    private mutating func part(_ message: Message, consumed: Int, of buffer: inout ByteBuffer) throws -> Part {
        switch message {
        case .requestHead(let head):
            try Self.requireCarriageReturns(buffer, count: consumed)
            buffer.moveReaderIndex(forwardBy: consumed)
            self.isBetweenMessages = false
            return .request(try self.request(head))

        case .responseHead(let head):
            try Self.requireCarriageReturns(buffer, count: consumed)
            buffer.moveReaderIndex(forwardBy: consumed)
            let code = head.line.status.code
            self.isBetweenMessages = (100..<200).contains(code) && code != 101
            return .response(try self.response(head))

        case .body(let count):
            buffer.moveReaderIndex(forwardBy: consumed - count)
            return .body(buffer.readSlice(length: count)!)

        case .end(let trailers):
            try Self.requireCarriageReturns(buffer, count: consumed)
            buffer.moveReaderIndex(forwardBy: consumed)
            let headers = try self.headers(of: trailers)
            self.isBetweenMessages = true
            return .end(headers, leavesHTTP: self.isUpgrade)

        case .tunnel:
            self.hasSwitched = true
            return .end(nil, leavesHTTP: !self.isRefusedSwitch)
        }
    }

    private mutating func request(_ head: Wire.Request.Head) throws -> HTTPRequestHead {
        let uri = head.line.received ?? head.line.target.text
        self.fieldCount = 0
        self.fieldListSize = uri.utf8.count
        let fields = try self.fields(head.headers)
        try Self.requireOneContentLength(fields)

        let method = HTTPMethod(rawValue: head.line.method.description)
        let connection = Self.connectionOptions(fields)
        self.isUpgrade =
            method == .CONNECT
            || (connection.contains("upgrade") && fields.contains { Self.name($0.0, is: "upgrade") })

        let version = head.line.version
        let keepAlive = Self.keepAlive(minor: Int(version.minor), connection: connection)
        self.closesAfterMessage = keepAlive == .close && !self.isUpgrade
        return HTTPRequestHead(
            version: .init(major: Int(version.major), minor: Int(version.minor)),
            method: method,
            uri: uri,
            headers: HTTPHeaders(fields, keepAliveState: keepAlive)
        )
    }

    private mutating func response(_ head: Wire.Response.Head) throws -> HTTPResponseHead {
        self.fieldCount = 0
        self.fieldListSize = 0
        let fields = try self.fields(head.headers)

        try Self.requireOneContentLength(fields)

        let code = head.line.status.code
        let version = head.line.version
        let connection = Self.connectionOptions(fields)
        let namesProtocol = fields.contains { Self.name($0.0, is: "upgrade") }
        let isSwitch = code == 101 && namesProtocol && connection.contains("upgrade")
        self.isUpgrade = isSwitch || head.length == .tunnel
        self.isRefusedSwitch = code == 101 && !isSwitch
        let isUnframed =
            head.length == .untilClose
            || (head.length == .tunnel
                && !fields.contains {
                    Self.name($0.0, is: "content-length") || Self.name($0.0, is: "transfer-encoding")
                })
        let keepAlive: KeepAliveState =
            isUnframed ? .close : Self.keepAlive(minor: Int(version.minor), connection: connection)
        if !(100..<200).contains(code) {
            self.closesAfterMessage = keepAlive == .close && !self.isUpgrade
        }
        return HTTPResponseHead(
            version: .init(major: Int(version.major), minor: Int(version.minor)),
            status: .init(statusCode: Int(code)),
            headers: HTTPHeaders(fields, keepAliveState: keepAlive)
        )
    }

    private mutating func headers(of trailers: IETF.RFC.`9110`.Message.Trailers) throws -> HTTPHeaders? {
        guard !trailers.isEmpty else { return nil }
        let fields = try self.fields(trailers)
        guard !fields.contains(where: { Self.name($0.0, is: "content-length") }) else {
            throw HTTPParserError.invalidContentLength
        }
        return HTTPHeaders(fields)
    }

    private mutating func fields(
        _ fields: some Swift.Sequence<IETF.RFC.`9110`.Field>
    ) throws(HTTPParserError) -> [(String, String)] {
        var pairs: [(String, String)] = []
        pairs.reserveCapacity(16)
        for field in fields {
            let name = field.name.description
            let value = field.value.text
            guard !value.utf8.contains(where: { ($0 < 0x20 && $0 != 0x09) || $0 == 0x7F }) else {
                throw .invalidHeaderToken
            }
            self.fieldCount += 1
            self.fieldListSize += name.utf8.count + value.utf8.count
            pairs.append((name, value))
        }
        guard
            self.fieldCount <= self.limits.maxHeaderFieldCount,
            self.fieldListSize <= self.limits.maxHeaderListSize
        else { throw .headerOverflow }
        return pairs
    }

    private static func wireLimits(_ limits: NIOHTTPDecoderLimitConfiguration) -> Wire.Message.Limits {
        let field = UInt(clamping: limits.maxHeaderFieldSize)
        let count = UInt(clamping: limits.maxHeaderFieldCount)
        let list = UInt(clamping: limits.maxHeaderListSize)
        func sum(_ lhs: UInt, _ rhs: UInt) -> UInt {
            let (result, overflow) = lhs.addingReportingOverflow(rhs)
            return overflow ? .max : result
        }
        let separators = count.multipliedReportingOverflow(by: 4)
        let section = sum(sum(list, separators.overflow ? .max : separators.partialValue), 8192)

        var wire = Wire.Message.Limits.default
        wire.startLine = Cardinal(sum(field, 8192))
        wire.requestTarget = Cardinal(field)
        wire.fieldName = Cardinal(field)
        wire.fieldValue = Cardinal(field)
        wire.fields = Cardinal(count)
        wire.fieldSection = Cardinal(section)
        wire.trailerSection = Cardinal(section)
        wire.chunkLine = Cardinal(field)
        wire.informational = Cardinal(UInt(Int.max))
        return wire
    }

    private func requireKnownStart(_ buffer: ByteBuffer) throws(HTTPParserError) {
        let view = buffer.readableBytesView
        switch self.engine {
        case .request:
            let method = view.prefix(Self.longestMethod + 1).prefix { $0 != UInt8(ascii: " ") }
            let isWhole = method.endIndex < view.endIndex && view[method.endIndex] == UInt8(ascii: " ")
            let isKnown = Self.methods.contains { known in
                isWhole ? known.utf8.elementsEqual(method) : known.utf8.starts(with: method)
            }
            guard isKnown else { throw .invalidMethod }

        case .response:
            let start = view.prefix(5)
            guard "HTTP/".utf8.starts(with: start) || "RTSP/".utf8.starts(with: start) else {
                throw .invalidConstant
            }
        }
    }

    private static let methods = [
        "ACL", "ANNOUNCE", "BIND", "CHECKOUT", "CONNECT", "COPY", "DELETE", "DESCRIBE", "FLUSH", "GET",
        "GET_PARAMETER", "HEAD", "LINK", "LOCK", "M-SEARCH", "MERGE", "MKACTIVITY", "MKCALENDAR", "MKCOL",
        "MOVE", "NOTIFY", "OPTIONS", "PATCH", "PAUSE", "PLAY", "POST", "PRI", "PROPFIND", "PROPPATCH",
        "PURGE", "PUT", "QUERY", "REBIND", "RECORD", "REDIRECT", "REPORT", "SEARCH", "SETUP",
        "SET_PARAMETER", "SOURCE", "SUBSCRIBE", "TEARDOWN", "TRACE", "UNBIND", "UNLINK", "UNLOCK",
        "UNSUBSCRIBE",
    ]

    private static let longestMethod = 13

    private static func contentLengthComesFirst(_ buffer: ByteBuffer) -> Bool {
        let head = String(decoding: buffer.readableBytesView, as: Unicode.UTF8.self).lowercased()
        for line in head.utf8.split(separator: UInt8(ascii: "\n")) {
            if line.starts(with: "content-length:".utf8) { return true }
            if line.starts(with: "transfer-encoding:".utf8) { return false }
        }
        return false
    }

    private static func skipEmptyLines(_ buffer: inout ByteBuffer) {
        while let byte = buffer.getInteger(at: buffer.readerIndex, as: UInt8.self),
            byte == UInt8(ascii: "\r") || byte == UInt8(ascii: "\n")
        {
            buffer.moveReaderIndex(forwardBy: 1)
        }
    }

    private static func readRTSPAsHTTP(_ buffer: inout ByteBuffer) {
        let view = buffer.readableBytesView
        guard let lineEnd = view.firstIndex(of: UInt8(ascii: "\n")) else { return }
        for start in [lineEnd - 9, view.startIndex] where start >= view.startIndex && start + 5 <= lineEnd {
            if view[start..<start + 5].elementsEqual("RTSP/".utf8) {
                buffer.setString("HTTP", at: start)
                return
            }
        }
    }

    private static func requireCarriageReturns(_ buffer: ByteBuffer, count: Int) throws(HTTPParserError) {
        var previous: UInt8 = 0
        for byte in buffer.readableBytesView.prefix(count) {
            guard byte != UInt8(ascii: "\n") || previous == UInt8(ascii: "\r") else { throw .lfExpected }
            previous = byte
        }
    }

    private static func requireOneContentLength(_ fields: [(String, String)]) throws(HTTPParserError) {
        var seen = false
        for (name, value) in fields where Self.name(name, is: "content-length") {
            guard !seen else { throw .unexpectedContentLength }
            guard !value.utf8.contains(UInt8(ascii: ",")) else { throw .invalidContentLength }
            seen = true
        }
    }

    private static func name(_ name: String, is other: String) -> Bool {
        name.utf8.compareCaseInsensitiveASCIIBytes(to: other.utf8)
    }

    private static func connectionOptions(_ fields: [(String, String)]) -> [String] {
        fields.filter { Self.name($0.0, is: "connection") }.flatMap { field in
            field.1.split(separator: ",").map { option in
                String(option.filter { $0 != " " && $0 != "\t" }).lowercased()
            }
        }
    }

    private static func keepAlive(minor: Int, connection: [String]) -> KeepAliveState {
        if connection.contains("close") { return .close }
        return minor > 0 || connection.contains("keep-alive") ? .keepAlive : .close
    }

    private static func translate(_ error: Wire.Connection.Server.Decoder.Error) -> any Swift.Error {
        switch error {
        case .message(let error): return Self.translate(error)
        case .connection(.unexpectedHead), .connection(.unexpectedEnd): return HTTPParserError.closedConnection
        case .connection: return HTTPParserError.unknown
        }
    }

    private static func translate(_ error: Wire.Connection.Client.Decoder.Error) -> any Swift.Error {
        switch error {
        case .message(let error): return Self.translate(error)
        case .connection(.responseWithoutRequest): return NIOHTTPDecoderError.unsolicitedResponse
        case .connection(.unexpectedHead), .connection(.unexpectedEnd): return HTTPParserError.closedConnection
        case .connection: return HTTPParserError.unknown
        }
    }

    private static func translate(_ error: Wire.Message.Error) -> HTTPParserError {
        switch error {
        case .headSectionTooLong, .trailerSectionTooLong, .fieldNameTooLong, .fieldValueTooLong,
            .tooManyFields, .requestTargetTooLong:
            return .headerOverflow

        case .bareCarriageReturn: return .invalidHeaderToken
        case .chunkLineTooLong: return .invalidChunkSize
        case .chunked(.invalidChunkSize): return .invalidChunkSize
        case .chunked: return .strictModeAssertion
        case .cut: return .invalidEOFState
        case .tooManyInformational: return .unknown
        case .trailer: return .invalidHeaderToken

        case .request(let error):
            switch error {
            case .line(.emptyMethod), .line(.invalidMethod): return .invalidMethod
            case .line(.target): return .invalidURL
            case .line(.expectedSpace), .version: return .invalidVersion
            case .line(.version): return .invalidConstant
            case .field, .expectedTerminator: return .invalidHeaderToken
            case .contentLength: return .invalidContentLength
            case .conflictingContentLength: return .unexpectedContentLength
            case .length(.transferEncodingWithContentLength): return .invalidContentLength
            case .transferEncoding, .length: return .unknown
            }

        case .response(let error):
            switch error {
            case .line(.status), .line(.statusOutOfRange): return .invalidStatus
            case .line: return .invalidConstant
            case .version: return .invalidVersion
            case .field, .expectedTerminator: return .invalidHeaderToken
            case .contentLength: return .invalidContentLength
            case .conflictingContentLength: return .unexpectedContentLength
            case .length(.transferEncodingWithContentLength): return .invalidContentLength
            case .transferEncoding, .length: return .unknown
            }
        }
    }
}

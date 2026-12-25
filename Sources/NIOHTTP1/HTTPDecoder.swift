// ===----------------------------------------------------------------------===//
//
// This source file is part of the SwiftNIO open source project
//
// Copyright (c) 2017-2022 Apple Inc. and the SwiftNIO project authors
// Licensed under Apache License v2.0
//
// See LICENSE.txt for license information
// See CONTRIBUTORS.txt for the list of SwiftNIO project authors
//
// SPDX-License-Identifier: Apache-2.0
//
// ===----------------------------------------------------------------------===//

// Changed by rule.codes: messages are read by the IETF RFC 9112 decoders in place of llhttp.

import NIOCore

public typealias HTTPResponseDecoder = HTTPDecoder<HTTPClientResponsePart, HTTPClientRequestPart>

public typealias HTTPRequestDecoder = HTTPDecoder<HTTPServerRequestPart, HTTPServerResponsePart>

public enum HTTPDecoderKind: Sendable {
    case request
    case response
}

extension HTTPDecoder: WriteObservingByteToMessageDecoder
where In == HTTPClientResponsePart, Out == HTTPClientRequestPart {
    public typealias OutboundIn = Out

    public func write(data: HTTPClientRequestPart) {
        if case .head(let head) = data {
            self.reader.expect(head.method)
        }
    }
}

public struct NIOHTTPDecoderLimitConfiguration: Sendable, Hashable {
    public var maxHeaderFieldSize: Int

    public var maxHeaderListSize: Int

    public var maxHeaderFieldCount: Int

    public init() {
        self.maxHeaderFieldSize = 80 * 1024
        self.maxHeaderListSize = 80 * 1024
        self.maxHeaderFieldCount = Int(UInt16.max) - 1
    }
}

public final class HTTPDecoder<In, Out>: ByteToMessageDecoder {
    public typealias InboundOut = In

    private var reader: HTTPMessageReader
    private let leftOverBytesStrategy: RemoveAfterUpgradeStrategy
    private let informationalResponseStrategy: NIOInformationalResponseStrategy
    private let kind: HTTPDecoderKind
    private var stopParsing = false

    private var responseEncoder: HTTPResponseEncoder? = nil

    public convenience init(leftOverBytesStrategy: RemoveAfterUpgradeStrategy = .dropBytes) {
        self.init(leftOverBytesStrategy: leftOverBytesStrategy, informationalResponseStrategy: .drop)
    }

    public convenience init(
        leftOverBytesStrategy: RemoveAfterUpgradeStrategy = .dropBytes,
        informationalResponseStrategy: NIOInformationalResponseStrategy = .drop
    ) {
        self.init(
            leftOverBytesStrategy: leftOverBytesStrategy,
            informationalResponseStrategy: informationalResponseStrategy,
            limitConfiguration: .init()
        )
    }

    public init(
        leftOverBytesStrategy: RemoveAfterUpgradeStrategy = .dropBytes,
        informationalResponseStrategy: NIOInformationalResponseStrategy = .drop,
        limitConfiguration: NIOHTTPDecoderLimitConfiguration = .init()
    ) {
        if In.self == HTTPServerRequestPart.self {
            self.kind = .request
        } else if In.self == HTTPClientResponsePart.self {
            self.kind = .response
        } else {
            preconditionFailure("unknown HTTP message type \(In.self)")
        }
        self.reader = HTTPMessageReader(kind: kind, limits: limitConfiguration)
        self.leftOverBytesStrategy = leftOverBytesStrategy
        self.informationalResponseStrategy = informationalResponseStrategy
    }

    internal convenience init(
        leftOverBytesStrategy: RemoveAfterUpgradeStrategy = .dropBytes,
        informationalResponseStrategy: NIOInformationalResponseStrategy = .drop,
        limitConfiguration: NIOHTTPDecoderLimitConfiguration = .init(),
        responseEncoder: HTTPResponseEncoder
    ) {
        self.init(
            leftOverBytesStrategy: leftOverBytesStrategy,
            informationalResponseStrategy: informationalResponseStrategy,
            limitConfiguration: limitConfiguration
        )
        self.responseEncoder = responseEncoder
    }

    public func decoderAdded(context: ChannelHandlerContext) {}

    public func decoderRemoved(context: ChannelHandlerContext) {}

    private func feed(context: ChannelHandlerContext, buffer: inout ByteBuffer) throws {
        while !self.stopParsing, let part = try self.reader.next(&buffer) {
            self.forward(part, context: context)
        }
    }

    private func forward(_ part: HTTPMessageReader.Part, context: ChannelHandlerContext) {
        switch part {
        case .request(let head):
            self.responseEncoder?.recordRequestMethod(head.method)
            context.fireChannelRead(NIOAny(HTTPServerRequestPart.head(head)))

        case .response(let head):
            if (100..<200).contains(head.status.code), head.status != .switchingProtocols,
                self.informationalResponseStrategy.base == .drop
            {
                return
            }
            context.fireChannelRead(NIOAny(HTTPClientResponsePart.head(head)))

        case .body(let bytes):
            switch self.kind {
            case .request:
                context.fireChannelRead(NIOAny(HTTPServerRequestPart.body(bytes)))

            case .response:
                context.fireChannelRead(NIOAny(HTTPClientResponsePart.body(bytes)))
            }

        case .end(let trailers, let leavesHTTP):
            switch self.kind {
            case .request:
                context.fireChannelRead(NIOAny(HTTPServerRequestPart.end(trailers)))

            case .response:
                context.fireChannelRead(NIOAny(HTTPClientResponsePart.end(trailers)))
            }
            self.stopParsing = leavesHTTP
        }
    }

    public func decode(context: ChannelHandlerContext, buffer: inout ByteBuffer) throws -> DecodingState {
        try self.feed(context: context, buffer: &buffer)
        return .needMoreData
    }

    public func decodeLast(
        context: ChannelHandlerContext,
        buffer: inout ByteBuffer,
        seenEOF: Bool
    ) throws -> DecodingState {
        if !self.stopParsing {
            try self.feed(context: context, buffer: &buffer)
            if seenEOF, !self.stopParsing, let part = try self.reader.end(buffer) {
                self.forward(part, context: context)
            }
        }
        if buffer.readableBytes > 0 && !seenEOF {
            switch self.leftOverBytesStrategy {
            case .dropBytes:
                ()

            case .fireError:
                context.fireErrorCaught(ByteToMessageDecoderError.leftoverDataWhenDone(buffer))

            case .forwardBytes:
                context.fireChannelRead(NIOAny(buffer))
            }
        }
        return .needMoreData
    }
}

@available(*, unavailable)
extension HTTPDecoder: Sendable {}

public enum RemoveAfterUpgradeStrategy: Sendable {
    case forwardBytes
    case fireError
    case dropBytes
}

public struct NIOInformationalResponseStrategy: Hashable, Sendable {
    @usableFromInline
    enum Base: Sendable {
        case drop
        case forward
    }

    @usableFromInline
    var base: Base

    @inlinable
    init(_ base: Base) {
        self.base = base
    }

    @inlinable
    public static var drop: NIOInformationalResponseStrategy {
        Self(.drop)
    }
    @inlinable
    public static var forward: NIOInformationalResponseStrategy {
        Self(.forward)
    }
}

public struct NIOHTTPDecoderError: Error {
    private enum BaseError: Hashable {
        case unsolicitedResponse
    }

    private let baseError: BaseError
}

extension NIOHTTPDecoderError {
    public static let unsolicitedResponse: NIOHTTPDecoderError = .init(baseError: .unsolicitedResponse)
}

extension NIOHTTPDecoderError: Hashable {}

extension NIOHTTPDecoderError: CustomDebugStringConvertible {
    public var debugDescription: String {
        String(describing: self.baseError)
    }
}

extension HTTPClientResponsePart {
    fileprivate static func head(
        versionMajor: Int,
        versionMinor: Int,
        statusCode: Int,
        keepAliveState: KeepAliveState,
        headers: [(String, String)]
    ) -> HTTPClientResponsePart {
        HTTPClientResponsePart.head(
            HTTPResponseHead(
                version: .init(major: versionMajor, minor: versionMinor),
                status: .init(statusCode: statusCode),
                headers: HTTPHeaders(headers, keepAliveState: keepAliveState)
            )
        )
    }
}

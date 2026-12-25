// ===----------------------------------------------------------------------===//
//
// This source file is part of the SwiftNIO open source project
//
// Copyright (c) 2017-2021 Apple Inc. and the SwiftNIO project authors
// Licensed under Apache License v2.0
//
// See LICENSE.txt for license information
// See CONTRIBUTORS.txt for the list of SwiftNIO project authors
//
// SPDX-License-Identifier: Apache-2.0
//
// ===----------------------------------------------------------------------===//
// Changed by the rule.codes project authors: the wire form of a message comes from ietf-rfc-9112.

import Cardinal
import IETF_RFC_9112
import NIOCore

private func writeChunk(
    wrapOutboundOut: (IOData) -> NIOAny,
    context: ChannelHandlerContext,
    isChunked: Bool,
    chunk: IOData,
    promise: EventLoopPromise<Void>?
) {
    let readableBytes = chunk.readableBytes

    if isChunked && readableBytes > 0 {
        let (mW1, mW2, mW3): (EventLoopPromise<Void>?, EventLoopPromise<Void>?, EventLoopPromise<Void>?)

        if let p = promise {
            let (w1, w2, w3) = (
                context.eventLoop.makePromise() as EventLoopPromise<Void>,
                context.eventLoop.makePromise() as EventLoopPromise<Void>,
                context.eventLoop.makePromise() as EventLoopPromise<Void>
            )
            w1.futureResult.and(w2.futureResult).and(w3.futureResult).map { (_: ((((), ()), ()))) in }.cascade(to: p)
            (mW1, mW2, mW3) = (w1, w2, w3)
        } else {
            (mW1, mW2, mW3) = (nil, nil, nil)
        }

        var buffer = context.channel.allocator.buffer(capacity: 32)
        buffer.writeMessage { $0.chunkStart(count: Cardinal(UInt(readableBytes))) }
        context.write(wrapOutboundOut(.byteBuffer(buffer)), promise: mW1)

        context.write(wrapOutboundOut(chunk), promise: mW2)

        buffer.moveReaderIndex(forwardBy: buffer.readableBytes - 2)
        context.write(wrapOutboundOut(.byteBuffer(buffer)), promise: mW3)
    } else {
        context.write(wrapOutboundOut(chunk), promise: promise)
    }
}

private func writeTrailers(
    wrapOutboundOut: (IOData) -> NIOAny,
    context: ChannelHandlerContext,
    isChunked: Bool,
    trailers: HTTPHeaders?,
    promise: EventLoopPromise<Void>?
) {
    switch (isChunked, promise) {
    case (true, let p):
        var buffer: ByteBuffer
        if let trailers {
            buffer = context.channel.allocator.buffer(capacity: 256)
            buffer.writeMessage { $0.lastChunk() }
            buffer.write(headers: trailers)
        } else {
            buffer = context.channel.allocator.buffer(capacity: 8)
            buffer.writeMessage {
                $0.lastChunk()
                $0.endOfFields()
            }
        }
        context.write(wrapOutboundOut(.byteBuffer(buffer)), promise: p)

    case (false, .some(let p)):
        let buf = context.channel.allocator.buffer(capacity: 0)
        context.write(wrapOutboundOut(.byteBuffer(buf)), promise: p)

    case (false, .none):
        break
    }
}

@inline(__always)
private func writeHead(
    wrapOutboundOut: (IOData) -> NIOAny,
    writeStartLine: (inout ByteBuffer) -> Void,
    context: ChannelHandlerContext,
    headers: HTTPHeaders,
    promise: EventLoopPromise<Void>?
) {

    var buffer = context.channel.allocator.buffer(capacity: 256)
    writeStartLine(&buffer)
    buffer.write(headers: headers)
    context.write(wrapOutboundOut(.byteBuffer(buffer)), promise: promise)
}

private enum BodyFraming {
    case chunked
    case contentLength
    case neither
}

private func correctlyFrameTransportHeaders(
    hasBody: HTTPMethod.HasBody,
    headers: inout HTTPHeaders,
    version: HTTPVersion
) -> BodyFraming {
    switch hasBody {
    case .no:
        headers.remove(name: "content-length")
        headers.remove(name: "transfer-encoding")
        return .neither

    case .yes:
        if headers.contains(name: "content-length") {
            headers.remove(name: "transfer-encoding")
            return .contentLength
        }
        if version.major == 1 && version.minor >= 1 {
            headers.replaceOrAdd(name: "transfer-encoding", value: "chunked")
            return .chunked
        } else {
            return .neither
        }

    case .unlikely:
        if headers.contains(name: "content-length") {
            headers.remove(name: "transfer-encoding")
            return .contentLength
        }
        if version.major == 1 && version.minor >= 1 {
            return headers["transfer-encoding"].first == "chunked" ? .chunked : .neither
        }
        return .neither
    }
}

private func messageIsChunked(headers: HTTPHeaders, version: HTTPVersion) -> Bool {
    if version.major == 1 && version.minor >= 1 {
        return headers.first(name: "transfer-encoding") == "chunked" ? true : false
    } else {
        return false
    }
}

public final class HTTPRequestEncoder: ChannelOutboundHandler, RemovableChannelHandler {
    public typealias OutboundIn = HTTPClientRequestPart
    public typealias OutboundOut = IOData

    public struct Configuration: Sendable, Hashable {
        public var automaticallySetFramingHeaders: Bool

        public init() {
            self.automaticallySetFramingHeaders = true
        }
    }

    private var isChunked = false

    private var configuration: Configuration

    public convenience init() {
        self.init(configuration: Configuration())
    }

    public init(configuration: Configuration) {
        self.configuration = configuration
    }

    public func write(context: ChannelHandlerContext, data: NIOAny, promise: EventLoopPromise<Void>?) {
        switch HTTPRequestEncoder.unwrapOutboundIn(data) {
        case .head(var request):
            if self.configuration.automaticallySetFramingHeaders {
                self.isChunked =
                    correctlyFrameTransportHeaders(
                        hasBody: request.method.hasRequestBody,
                        headers: &request.headers,
                        version: request.version
                    ) == .chunked
            } else {
                self.isChunked = messageIsChunked(headers: request.headers, version: request.version)
            }

            writeHead(
                wrapOutboundOut: HTTPRequestEncoder.wrapOutboundOut,
                writeStartLine: { buffer in
                    buffer.write(request: request)
                },
                context: context,
                headers: request.headers,
                promise: promise
            )

        case .body(let bodyPart):
            writeChunk(
                wrapOutboundOut: HTTPRequestEncoder.wrapOutboundOut,
                context: context,
                isChunked: self.isChunked,
                chunk: bodyPart,
                promise: promise
            )

        case .end(let trailers):
            writeTrailers(
                wrapOutboundOut: HTTPRequestEncoder.wrapOutboundOut,
                context: context,
                isChunked: self.isChunked,
                trailers: trailers,
                promise: promise
            )
        }
    }
}

@available(*, unavailable)
extension HTTPRequestEncoder: Sendable {}

public final class HTTPResponseEncoder: ChannelOutboundHandler, RemovableChannelHandler {
    public typealias OutboundIn = HTTPServerResponsePart
    public typealias OutboundOut = IOData

    public struct Configuration: Sendable, Hashable {
        public var automaticallySetFramingHeaders: Bool

        public init() {
            self.automaticallySetFramingHeaders = true
        }
    }

    private var isChunked = false

    private var suppressResponseBody = false

    private var requestMethods = HTTPServerRequestMethodQueue()

    private var configuration: Configuration

    public convenience init() {
        self.init(configuration: Configuration())
    }

    public init(configuration: Configuration) {
        self.configuration = configuration
    }

    internal func recordRequestMethod(_ method: HTTPMethod) {
        self.requestMethods.append(method)
    }

    public func write(context: ChannelHandlerContext, data: NIOAny, promise: EventLoopPromise<Void>?) {
        switch HTTPResponseEncoder.unwrapOutboundIn(data) {
        case .head(var response):
            let statusCode = response.status.code
            let isNonFinalInformational = (100..<200).contains(statusCode) && statusCode != 101
            var respondingToConnect = false
            if !isNonFinalInformational, let method = self.requestMethods.popFirst() {
                self.suppressResponseBody = method == .HEAD || method == .CONNECT
                respondingToConnect = method == .CONNECT
            }

            let bodyShouldBeChunked: Bool
            if self.configuration.automaticallySetFramingHeaders {
                let hasBody: HTTPMethod.HasBody
                if respondingToConnect || !response.status.mayHaveResponseBody {
                    hasBody = .no
                } else {
                    hasBody = .yes
                }

                bodyShouldBeChunked =
                    correctlyFrameTransportHeaders(
                        hasBody: hasBody,
                        headers: &response.headers,
                        version: response.version
                    ) == .chunked

            } else {
                bodyShouldBeChunked = messageIsChunked(
                    headers: response.headers,
                    version: response.version
                )
            }

            self.isChunked = self.suppressResponseBody ? false : bodyShouldBeChunked

            writeHead(
                wrapOutboundOut: HTTPResponseEncoder.wrapOutboundOut,
                writeStartLine: { buffer in
                    buffer.write(response: response)
                },
                context: context,
                headers: response.headers,
                promise: promise
            )

        case .body(let bodyPart):
            if self.suppressResponseBody {
                promise?.fail(NIOHTTPResponseEncoderError.responseBodyNotAllowed)
            } else {
                writeChunk(
                    wrapOutboundOut: HTTPResponseEncoder.wrapOutboundOut,
                    context: context,
                    isChunked: self.isChunked,
                    chunk: bodyPart,
                    promise: promise
                )
            }

        case .end(let trailers):
            if self.suppressResponseBody {
                assert(!self.isChunked, "There can be no body for HEAD and CONNECT responses.")
            }
            self.suppressResponseBody = false
            writeTrailers(
                wrapOutboundOut: HTTPResponseEncoder.wrapOutboundOut,
                context: context,
                isChunked: self.isChunked,
                trailers: trailers,
                promise: promise
            )
        }
    }
}

@available(*, unavailable)
extension HTTPResponseEncoder: Sendable {}

public struct NIOHTTPResponseEncoderError: Error {
    private enum BaseError: Hashable {
        case responseBodyNotAllowed
    }

    private let baseError: BaseError
}

extension NIOHTTPResponseEncoderError {
    public static let responseBodyNotAllowed: NIOHTTPResponseEncoderError = .init(
        baseError: .responseBodyNotAllowed
    )
}

extension NIOHTTPResponseEncoderError: Hashable {}

extension NIOHTTPResponseEncoderError: CustomDebugStringConvertible {
    public var debugDescription: String {
        String(describing: self.baseError)
    }
}

extension ByteBuffer {
    fileprivate mutating func write(response: HTTPResponseHead) {
        self.writeMessage { writer in
            writer.statusLine(
                version: (response.version.major, response.version.minor),
                code: response.status.code,
                reason: response.status.reasonPhrase
            )
        }
    }

    fileprivate mutating func write(request: HTTPRequestHead) {
        self.writeMessage { writer in
            writer.requestLine(
                method: request.method.token,
                target: request.uri,
                version: (request.version.major, request.version.minor)
            )
        }
    }
}

extension HTTPMethod {
    fileprivate var token: String {
        self.rawValue
    }
}

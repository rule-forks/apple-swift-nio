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
// Changed by the rule.codes project authors: the frame header is written by ietf-rfc-6455.

import IETF_RFC_6455
import NIOCore

#if arch(arm) || arch(i386) || arch(arm64_32) || arch(wasm32)
    private let maxNIOFrameSize = Int(UInt32.max / 2)
#else
    private let maxNIOFrameSize = Int(UInt32.max)
#endif

public final class WebSocketFrameEncoder: ChannelOutboundHandler {

    private var headerBuffer: ByteBuffer? = nil

    public init() {}
}

@available(*, unavailable)
extension WebSocketFrameEncoder: Sendable {}

extension ByteBuffer {
    fileprivate mutating func prependFrameHeaderIfPossible(_ frameHeader: FrameHeader) -> Bool {
        let written: Int? = self.modifyIfUniquelyOwned { buffer in
            let startIndex = buffer.readerIndex - frameHeader.requiredBytes

            guard startIndex >= 0 else {
                return 0
            }

            let written = buffer.setFrameHeader(frameHeader, at: startIndex)
            buffer.moveReaderIndex(to: startIndex)
            return written
        }

        switch written {
        case .none, .some(0):
            return false

        case .some(let x):
            assert(x == frameHeader.requiredBytes)
            return true
        }
    }

    @discardableResult
    fileprivate mutating func writeFrameHeader(_ frameHeader: FrameHeader) -> Int {
        let written = self.setFrameHeader(frameHeader, at: self.writerIndex)
        self.moveWriterIndex(forwardBy: written)
        return written
    }

    @discardableResult
    private mutating func setFrameHeader(_ frameHeader: FrameHeader, at index: Int) -> Int {
        var written = 0
        frameHeader.header.write { octet in
            written += self.setInteger(octet.bitPattern, at: index + written)
        }
        if let maskKey = frameHeader.maskKey {
            written += self.setBytes(maskKey, at: index + written)
        }
        return written
    }
}

private struct FrameHeader {
    var length: Int
    var maskKey: WebSocketMaskingKey?
    var firstByte: UInt8 = 0

    init(frame: WebSocketFrame) {
        self.maskKey = frame.maskKey
        self.firstByte = frame.firstByte
        self.length = frame.length
    }
}

extension WebSocketFrameEncoder {
    public typealias OutboundIn = WebSocketFrame
    public typealias OutboundOut = ByteBuffer

    private static let maximumFrameHeaderLength: Int = (2 + 4 + 8)

    public func handlerAdded(context: ChannelHandlerContext) {
        self.headerBuffer = context.channel.allocator.buffer(capacity: WebSocketFrameEncoder.maximumFrameHeaderLength)
    }

    public func handlerRemoved(context: ChannelHandlerContext) {
        self.headerBuffer = nil
    }

    public func write(context: ChannelHandlerContext, data: NIOAny, promise: EventLoopPromise<Void>?) {
        let data = WebSocketFrameEncoder.unwrapOutboundIn(data)

        let frameHeader = FrameHeader(frame: data)
        var (extensionData, applicationData) = self.mask(
            key: frameHeader.maskKey,
            extensionData: data.extensionData,
            applicationData: data.data
        )

        if var unwrappedExtensionData = extensionData {
            extensionData = nil

            if !unwrappedExtensionData.prependFrameHeaderIfPossible(frameHeader) {
                self.writeSeparateHeaderBuffer(frameHeader, context: context)
            }
            context.write(WebSocketFrameEncoder.wrapOutboundOut(unwrappedExtensionData), promise: nil)
        } else if !applicationData.prependFrameHeaderIfPossible(frameHeader) {
            self.writeSeparateHeaderBuffer(frameHeader, context: context)
        }

        context.write(WebSocketFrameEncoder.wrapOutboundOut(applicationData), promise: promise)
    }

    private func mask(
        key: WebSocketMaskingKey?,
        extensionData: ByteBuffer?,
        applicationData: ByteBuffer
    ) -> (ByteBuffer?, ByteBuffer) {
        guard let key else {
            return (extensionData, applicationData)
        }

        var extensionData = extensionData
        var applicationData = applicationData

        extensionData?.webSocketMask(key)
        applicationData.webSocketMask(key, indexOffset: (extensionData?.readableBytes ?? 0) % 4)
        return (extensionData, applicationData)
    }

    private func writeSeparateHeaderBuffer(_ frameHeader: FrameHeader, context: ChannelHandlerContext) {
        guard var buffer = self.headerBuffer else {
            fatalError("Channel handler lifecycle violated: did not allocate header buffer")
        }
        self.headerBuffer = nil

        buffer.clear()
        buffer.writeFrameHeader(frameHeader)

        self.headerBuffer = buffer
        context.write(WebSocketFrameEncoder.wrapOutboundOut(buffer), promise: nil)
    }
}

extension FrameHeader {

    var header: IETF.RFC.`6455`.Frame.Header {
        IETF.RFC.`6455`.Frame.Header(
            fin: self.firstByte & 0x80 != 0,
            reserved: .init(rawValue: self.firstByte),
            opcode: .init(rawValue: self.firstByte),
            isMasked: self.maskKey != nil,
            length: UInt64(self.length)
        )
    }

    var requiredBytes: Int {
        guard self.length <= maxNIOFrameSize else {
            fatalError("NIO cannot serialize frames longer than \(maxNIOFrameSize)")
        }
        return self.header.size
    }
}

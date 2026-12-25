//===----------------------------------------------------------------------===//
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
//===----------------------------------------------------------------------===//

import NIOCore
import NIOEmbedded
import NIOHTTP1
import XCTest

/// What the fork's decoder keeps of llhttp's behaviour where `ietf-rfc-9112` alone would be looser,
/// and where Apple's tests do not reach.
final class HTTPDecoderForkTests: XCTestCase {
    private func error(request input: String) throws -> HTTPParserError? {
        let channel = EmbeddedChannel(handler: ByteToMessageHandler(HTTPRequestDecoder()))
        defer { _ = try? channel.finish() }
        do {
            try channel.writeInbound(ByteBuffer(string: input))
            return nil
        } catch {
            return error as? HTTPParserError
        }
    }

    private func error(response input: String) throws -> HTTPParserError? {
        let channel = EmbeddedChannel()
        defer { _ = try? channel.finish() }
        try channel.pipeline.syncOperations.addHandler(HTTPRequestEncoder())
        try channel.pipeline.syncOperations.addHandler(ByteToMessageHandler(HTTPResponseDecoder()))
        try channel.writeOutbound(HTTPClientRequestPart.head(.init(version: .http1_1, method: .GET, uri: "/")))
        do {
            try channel.writeInbound(ByteBuffer(string: input))
            return nil
        } catch {
            return error as? HTTPParserError
        }
    }

    func testRepeatedContentLengthInAResponseIsRefused() throws {
        let head = "HTTP/1.1 200 OK\r\nContent-Length: 2\r\n"
        XCTAssertEqual(try self.error(response: head + "Content-Length: 2\r\n\r\nab"), .unexpectedContentLength)
        XCTAssertEqual(
            try self.error(response: "HTTP/1.1 200 OK\r\nContent-Length: 2, 2\r\n\r\nab"),
            .invalidContentLength
        )
    }

    func testContentLengthInTrailersIsRefused() throws {
        let request = "POST / HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n0\r\nContent-Length: 3\r\n\r\n"
        XCTAssertEqual(try self.error(request: request), .invalidContentLength)
    }

    func testNothingIsReadAfterAMessageThatCloses() throws {
        let request = "GET / HTTP/1.0\r\n\r\n"
        XCTAssertEqual(try self.error(request: request + request), .closedConnection)
    }

    func testALoneLineFeedEndsNoLine() throws {
        XCTAssertEqual(try self.error(request: "GET / HTTP/1.1\nHost: a\n\n"), .lfExpected)
        XCTAssertEqual(try self.error(response: "HTTP/1.1 200 OK\nContent-Length: 0\n\n"), .lfExpected)
    }

    func testAMethodIsRefusedBeforeItsLineEnds() throws {
        XCTAssertEqual(try self.error(request: "FOO"), .invalidMethod)
        XCTAssertNil(try self.error(request: "PROPF"))
    }

    func testASwitchWithoutTheHeadersOfAnUpgradeReadsNothingMore() throws {
        let response = "HTTP/1.1 101 Switching Protocols\r\nUpgrade: x\r\n\r\njunk"
        XCTAssertEqual(try self.error(response: response), .invalidConstant)
    }

    func testTargetsThatFormsSendAreRead() throws {
        XCTAssertNil(try self.error(request: "GET /?a[]=1|2 HTTP/1.1\r\n\r\n"))
    }
}

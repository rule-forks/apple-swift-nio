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

// Changed by the rule.codes project authors: header fields are written through ietf-rfc-9112.

import IETF_RFC_9112
import NIOCore

extension HTTPHeaders {
    internal enum ConnectionHeaderValue {
        case keepAlive
        case close
        case unspecified
    }
}

internal enum KeepAliveState {
    case keepAlive
    case close
    case unknown
}

public struct HTTPRequestHead: Equatable {
    private final class _Storage {
        var method: HTTPMethod
        var uri: String
        var version: HTTPVersion

        init(method: HTTPMethod, uri: String, version: HTTPVersion) {
            self.method = method
            self.uri = uri
            self.version = version
        }

        func copy() -> _Storage {
            .init(method: self.method, uri: self.uri, version: self.version)
        }
    }

    private var _storage: _Storage

    public var headers: HTTPHeaders

    public var method: HTTPMethod {
        get {
            self._storage.method
        }
        set {
            self.copyStorageIfNotUniquelyReferenced()
            self._storage.method = newValue
        }
    }

    public var uri: String {
        get {
            self._storage.uri
        }
        set {
            self.copyStorageIfNotUniquelyReferenced()
            self._storage.uri = newValue
        }
    }

    public var version: HTTPVersion {
        get {
            self._storage.version
        }
        set {
            self.copyStorageIfNotUniquelyReferenced()
            self._storage.version = newValue
        }
    }

    public init(version: HTTPVersion, method: HTTPMethod, uri: String, headers: HTTPHeaders) {
        self._storage = .init(method: method, uri: uri, version: version)
        self.headers = headers
    }

    public init(version: HTTPVersion, method: HTTPMethod, uri: String) {
        self.init(version: version, method: method, uri: uri, headers: HTTPHeaders())
    }

    public static func == (lhs: HTTPRequestHead, rhs: HTTPRequestHead) -> Bool {
        lhs.method == rhs.method && lhs.uri == rhs.uri && lhs.version == rhs.version && lhs.headers == rhs.headers
    }

    private mutating func copyStorageIfNotUniquelyReferenced() {
        if !isKnownUniquelyReferenced(&self._storage) {
            self._storage = self._storage.copy()
        }
    }
}

extension HTTPRequestHead: @unchecked Sendable {}

public enum HTTPPart<HeadT: Equatable, BodyT: Equatable> {
    case head(HeadT)

    case body(BodyT)

    case end(HTTPHeaders?)
}

extension HTTPPart: Sendable where HeadT: Sendable, BodyT: Sendable {}

extension HTTPPart: Equatable {}

public typealias HTTPClientRequestPart = HTTPPart<HTTPRequestHead, IOData>

public typealias HTTPServerRequestPart = HTTPPart<HTTPRequestHead, ByteBuffer>

public typealias HTTPClientResponsePart = HTTPPart<HTTPResponseHead, ByteBuffer>

public typealias HTTPServerResponsePart = HTTPPart<HTTPResponseHead, IOData>

extension HTTPRequestHead {
    public var isKeepAlive: Bool {
        headers.isKeepAlive(version: version)
    }
}

extension HTTPResponseHead {
    public var isKeepAlive: Bool {
        self.headers.isKeepAlive(version: self.version)
    }
}

public struct HTTPResponseHead: Equatable {
    private final class _Storage {
        var status: HTTPResponseStatus
        var version: HTTPVersion
        init(status: HTTPResponseStatus, version: HTTPVersion) {
            self.status = status
            self.version = version
        }
        func copy() -> _Storage {
            .init(status: self.status, version: self.version)
        }
    }

    private var _storage: _Storage

    public var headers: HTTPHeaders

    public var status: HTTPResponseStatus {
        get {
            self._storage.status
        }
        set {
            self.copyStorageIfNotUniquelyReferenced()
            self._storage.status = newValue
        }
    }

    public var version: HTTPVersion {
        get {
            self._storage.version
        }
        set {
            self.copyStorageIfNotUniquelyReferenced()
            self._storage.version = newValue
        }
    }

    public init(version: HTTPVersion, status: HTTPResponseStatus, headers: HTTPHeaders = HTTPHeaders()) {
        self.headers = headers
        self._storage = _Storage(status: status, version: version)
    }

    public static func == (lhs: HTTPResponseHead, rhs: HTTPResponseHead) -> Bool {
        lhs.status == rhs.status && lhs.version == rhs.version && lhs.headers == rhs.headers
    }

    private mutating func copyStorageIfNotUniquelyReferenced() {
        if !isKnownUniquelyReferenced(&self._storage) {
            self._storage = self._storage.copy()
        }
    }
}

extension HTTPResponseHead: @unchecked Sendable {}

extension HTTPResponseHead {
    var isInformational: Bool {
        100 <= self.status.code && self.status.code < 200 && self.status.code != 101
    }
}

extension UInt8 {
    fileprivate var isASCII: Bool {
        self <= 127
    }
}

extension HTTPHeaders {
    func isKeepAlive(version: HTTPVersion) -> Bool {
        switch self.keepAliveState {
        case .close:
            return false

        case .keepAlive:
            return true

        case .unknown:
            var state = KeepAliveState.unknown
            for word in self[canonicalForm: "connection"] {
                if word.utf8.compareCaseInsensitiveASCIIBytes(to: "close".utf8) {
                    state = state != .unknown ? .close : .close
                } else if word.utf8.compareCaseInsensitiveASCIIBytes(to: "keep-alive".utf8) {
                    state = state != .unknown ? .close : .keepAlive
                }
            }

            switch state {
            case .close:
                return false

            case .keepAlive:
                return true

            case .unknown:
                return version.major == 1 && version.minor >= 1
            }
        }
    }

    func upgradeProtocols() -> [Substring]? {
        guard self[canonicalForm: "connection"].contains(where: { $0.lowercased() == "upgrade" }) else {
            return nil
        }

        return self[canonicalForm: "upgrade"]
    }
}

public struct HTTPHeaders: CustomStringConvertible, ExpressibleByDictionaryLiteral {
    @usableFromInline
    internal var headers: [(String, String)]
    internal var keepAliveState: KeepAliveState = .unknown

    public var description: String {
        self.headers.lazy.map {
            "\($0.0): \($0.1)"
        }
        .joined(separator: "; ")
    }

    internal var names: [String] {
        self.headers.map { $0.0 }
    }

    internal init(_ headers: [(String, String)], keepAliveState: KeepAliveState) {
        self.headers = headers
        self.keepAliveState = keepAliveState
    }

    internal func isConnectionHeader(_ name: String) -> Bool {
        name.utf8.compareCaseInsensitiveASCIIBytes(to: "connection".utf8)
    }

    public init(_ headers: [(String, String)] = []) {
        self.init(headers, keepAliveState: .unknown)
    }

    public init(dictionaryLiteral elements: (String, String)...) {
        self.init(elements)
    }

    public mutating func add(name: String, value: String) {
        precondition(!name.utf8.contains(where: { !$0.isASCII }), "name must be ASCII")
        self.headers.append((name, value))
        if self.isConnectionHeader(name) {
            self.keepAliveState = .unknown
        }
    }

    @inlinable
    public mutating func add<S: Sequence>(contentsOf other: S) where S.Element == (String, String) {
        self.headers.reserveCapacity(self.headers.count + other.underestimatedCount)
        for (name, value) in other {
            self.add(name: name, value: value)
        }
    }

    public mutating func add(contentsOf other: HTTPHeaders) {
        self.headers.append(contentsOf: other.headers)
        if other.keepAliveState == .unknown {
            self.keepAliveState = .unknown
        }
    }

    public mutating func replaceOrAdd(name: String, value: String) {
        if self.isConnectionHeader(name) {
            self.keepAliveState = .unknown
        }
        self.remove(name: name)
        self.add(name: name, value: value)
    }

    public mutating func remove(name: String) {
        if self.isConnectionHeader(name) {
            self.keepAliveState = .unknown
        }
        self.headers.removeAll { headerName, _ in
            if name.utf8.count != headerName.utf8.count {
                return false
            }

            return name.utf8.compareCaseInsensitiveASCIIBytes(to: headerName.utf8)
        }
    }

    public subscript(name: String) -> [String] {
        self.headers.reduce(into: []) { target, lr in
            let (key, value) = lr
            if key.utf8.compareCaseInsensitiveASCIIBytes(to: name.utf8) {
                target.append(value)
            }
        }
    }

    public func first(name: String) -> String? {
        guard !self.headers.isEmpty else {
            return nil
        }

        return self.headers.first { header in header.0.isEqualCaseInsensitiveASCIIBytes(to: name) }?.1
    }

    public func contains(name: String) -> Bool {
        for kv in self.headers {
            if kv.0.utf8.compareCaseInsensitiveASCIIBytes(to: name.utf8) {
                return true
            }
        }
        return false
    }

    public subscript(canonicalForm name: String) -> [Substring] {
        let result = self[name]

        guard result.count > 0 else {
            return []
        }

        guard name.lowercased() != "set-cookie" else {
            return result.map { $0[...] }
        }

        return result.flatMap { $0.split(separator: ",").map { $0.trimWhitespace() } }
    }
}

extension HTTPHeaders: Sendable {}

extension HTTPHeaders {

    public var capacity: Int {
        self.headers.capacity
    }

    public mutating func reserveCapacity(_ minimumCapacity: Int) {
        self.headers.reserveCapacity(minimumCapacity)
    }
}

extension ByteBuffer {

    mutating func write(headers: HTTPHeaders) {
        self.writeMessage { writer in
            for header in headers.headers {
                writer.fieldLine(name: header.0, value: header.1)
            }
            writer.endOfFields()
        }
    }
}

extension HTTPHeaders: RandomAccessCollection {
    public typealias Element = (name: String, value: String)

    public struct Index: Comparable, Sendable {
        fileprivate let base: Array<(String, String)>.Index
        public static func < (lhs: Index, rhs: Index) -> Bool {
            lhs.base < rhs.base
        }
    }

    public var startIndex: HTTPHeaders.Index {
        .init(base: self.headers.startIndex)
    }

    public var endIndex: HTTPHeaders.Index {
        .init(base: self.headers.endIndex)
    }

    public func index(before i: HTTPHeaders.Index) -> HTTPHeaders.Index {
        .init(base: self.headers.index(before: i.base))
    }

    public func index(after i: HTTPHeaders.Index) -> HTTPHeaders.Index {
        .init(base: self.headers.index(after: i.base))
    }

    public subscript(position: HTTPHeaders.Index) -> Element {
        self.headers[position.base]
    }
}

extension UTF8.CodeUnit {
    var isASCIIWhitespace: Bool {
        switch self {
        case UInt8(ascii: " "),
            UInt8(ascii: "\t"):
            return true

        default:
            return false
        }
    }
}

extension String {
    func trimASCIIWhitespace() -> Substring {
        Substring(self).trimWhitespace()
    }
}

extension Substring {
    fileprivate func trimWhitespace() -> Substring {
        guard let firstNonWhitespace = self.utf8.firstIndex(where: { !$0.isASCIIWhitespace }) else {
            return Substring()
        }

        let lastNonWhitespace = self.utf8.lastIndex(where: { !$0.isASCIIWhitespace })!
        return Substring(self.utf8[firstNonWhitespace...lastNonWhitespace])
    }
}

extension HTTPHeaders: Equatable {
    public static func == (lhs: HTTPHeaders, rhs: HTTPHeaders) -> Bool {
        guard lhs.headers.count == rhs.headers.count else {
            return false
        }
        let lhsNames = Set(lhs.names.map { $0.lowercased() })
        let rhsNames = Set(rhs.names.map { $0.lowercased() })
        guard lhsNames == rhsNames else {
            return false
        }

        for name in lhsNames {
            guard lhs[name].sorted() == rhs[name].sorted() else {
                return false
            }
        }

        return true
    }
}

public enum HTTPMethod: Equatable, Sendable {
    internal enum HasBody {
        case yes
        case no
        case unlikely
    }

    case GET
    case PUT
    case ACL
    case HEAD
    case POST
    case COPY
    case LOCK
    case MOVE
    case BIND
    case LINK
    case PATCH
    case TRACE
    case MKCOL
    case MERGE
    case PURGE
    case NOTIFY
    case SEARCH
    case UNLOCK
    case REBIND
    case UNBIND
    case REPORT
    case DELETE
    case UNLINK
    case CONNECT
    case MSEARCH
    case OPTIONS
    case PROPFIND
    case CHECKOUT
    case PROPPATCH
    case SUBSCRIBE
    case MKCALENDAR
    case MKACTIVITY
    case UNSUBSCRIBE
    case SOURCE
    case RAW(value: String)

    internal var hasRequestBody: HasBody {
        switch self {
        case .TRACE:
            return .no

        case .POST, .PUT, .PATCH:
            return .yes

        case .GET, .CONNECT, .OPTIONS, .HEAD, .DELETE:
            fallthrough

        default:
            return .unlikely
        }
    }
}

public struct HTTPVersion: Equatable, Sendable {
    @inlinable
    public init(major: Int, minor: Int) {
        self._major = UInt16(major)
        self._minor = UInt16(minor)
    }

    @usableFromInline var _minor: UInt16
    @usableFromInline var _major: UInt16

    @inlinable
    public var major: Int {
        get {
            Int(self._major)
        }
        set {
            self._major = UInt16(newValue)
        }
    }

    @inlinable
    public var minor: Int {
        get {
            Int(self._minor)
        }
        set {
            self._minor = UInt16(newValue)
        }
    }

    @inlinable
    public static var http3: HTTPVersion {
        HTTPVersion(major: 3, minor: 0)
    }

    @inlinable
    public static var http2: HTTPVersion {
        HTTPVersion(major: 2, minor: 0)
    }

    @inlinable
    public static var http1_1: HTTPVersion {
        HTTPVersion(major: 1, minor: 1)
    }

    @inlinable
    public static var http1_0: HTTPVersion {
        HTTPVersion(major: 1, minor: 0)
    }

    @inlinable
    public static var http0_9: HTTPVersion {
        HTTPVersion(major: 0, minor: 9)
    }
}

extension HTTPParserError: CustomDebugStringConvertible {
    public var debugDescription: String {
        switch self {
        case .invalidCharactersUsed:
            return "illegal characters used in URL/headers"

        case .trailingGarbage:
            return "trailing garbage bytes"

        case .invalidEOFState:
            return "stream ended at an unexpected time"

        case .headerOverflow:
            return "too many header bytes seen; overflow detected"

        case .closedConnection:
            return "data received after completed connection: close message"

        case .invalidVersion:
            return "invalid HTTP version"

        case .invalidStatus:
            return "invalid HTTP status code"

        case .invalidMethod:
            return "invalid HTTP method"

        case .invalidURL:
            return "invalid URL"

        case .invalidHost:
            return "invalid host"

        case .invalidPort:
            return "invalid port"

        case .invalidPath:
            return "invalid path"

        case .invalidQueryString:
            return "invalid query string"

        case .invalidFragment:
            return "invalid fragment"

        case .lfExpected:
            return "LF character expected"

        case .invalidHeaderToken:
            return "invalid character in header"

        case .invalidContentLength:
            return "invalid character in content-length header"

        case .unexpectedContentLength:
            return "unexpected content-length header"

        case .invalidChunkSize:
            return "invalid character in chunk size header"

        case .invalidConstant:
            return "invalid constant string"

        case .invalidInternalState:
            return "invalid internal state (swift-http-parser error)"

        case .strictModeAssertion:
            return "strict mode assertion"

        case .paused:
            return "paused (swift-http-parser error)"

        case .unknown:
            return "unknown (http_parser error)"
        }
    }
}

public enum HTTPParserError: Error {
    case invalidCharactersUsed
    case trailingGarbage
    case invalidEOFState
    case headerOverflow
    case closedConnection
    case invalidVersion
    case invalidStatus
    case invalidMethod
    case invalidURL

    @available(*, deprecated, message: "Cannot be thrown")
    case invalidHost

    @available(*, deprecated, message: "Cannot be thrown")
    case invalidPort

    @available(*, deprecated, message: "Cannot be thrown")
    case invalidPath

    @available(*, deprecated, message: "Cannot be thrown")
    case invalidQueryString

    @available(*, deprecated, message: "Cannot be thrown")
    case invalidFragment
    case lfExpected
    case invalidHeaderToken
    case invalidContentLength
    case unexpectedContentLength
    case invalidChunkSize
    case invalidConstant
    case invalidInternalState
    case strictModeAssertion
    case paused
    case unknown
}

extension HTTPResponseStatus {
    public var code: UInt {
        switch self {
        case .continue:
            return 100

        case .switchingProtocols:
            return 101

        case .processing:
            return 102

        case .ok:
            return 200

        case .created:
            return 201

        case .accepted:
            return 202

        case .nonAuthoritativeInformation:
            return 203

        case .noContent:
            return 204

        case .resetContent:
            return 205

        case .partialContent:
            return 206

        case .multiStatus:
            return 207

        case .alreadyReported:
            return 208

        case .imUsed:
            return 226

        case .multipleChoices:
            return 300

        case .movedPermanently:
            return 301

        case .found:
            return 302

        case .seeOther:
            return 303

        case .notModified:
            return 304

        case .useProxy:
            return 305

        case .temporaryRedirect:
            return 307

        case .permanentRedirect:
            return 308

        case .badRequest:
            return 400

        case .unauthorized:
            return 401

        case .paymentRequired:
            return 402

        case .forbidden:
            return 403

        case .notFound:
            return 404

        case .methodNotAllowed:
            return 405

        case .notAcceptable:
            return 406

        case .proxyAuthenticationRequired:
            return 407

        case .requestTimeout:
            return 408

        case .conflict:
            return 409

        case .gone:
            return 410

        case .lengthRequired:
            return 411

        case .preconditionFailed:
            return 412

        case .payloadTooLarge:
            return 413

        case .uriTooLong:
            return 414

        case .unsupportedMediaType:
            return 415

        case .rangeNotSatisfiable:
            return 416

        case .expectationFailed:
            return 417

        case .imATeapot:
            return 418

        case .misdirectedRequest:
            return 421

        case .unprocessableEntity:
            return 422

        case .locked:
            return 423

        case .failedDependency:
            return 424

        case .upgradeRequired:
            return 426

        case .preconditionRequired:
            return 428

        case .tooManyRequests:
            return 429

        case .requestHeaderFieldsTooLarge:
            return 431

        case .unavailableForLegalReasons:
            return 451

        case .internalServerError:
            return 500

        case .notImplemented:
            return 501

        case .badGateway:
            return 502

        case .serviceUnavailable:
            return 503

        case .gatewayTimeout:
            return 504

        case .httpVersionNotSupported:
            return 505

        case .variantAlsoNegotiates:
            return 506

        case .insufficientStorage:
            return 507

        case .loopDetected:
            return 508

        case .notExtended:
            return 510

        case .networkAuthenticationRequired:
            return 511

        case .custom(let code, reasonPhrase: _):
            return code
        }
    }

    public var reasonPhrase: String {
        switch self {
        case .continue:
            return "Continue"

        case .switchingProtocols:
            return "Switching Protocols"

        case .processing:
            return "Processing"

        case .ok:
            return "OK"

        case .created:
            return "Created"

        case .accepted:
            return "Accepted"

        case .nonAuthoritativeInformation:
            return "Non-Authoritative Information"

        case .noContent:
            return "No Content"

        case .resetContent:
            return "Reset Content"

        case .partialContent:
            return "Partial Content"

        case .multiStatus:
            return "Multi-Status"

        case .alreadyReported:
            return "Already Reported"

        case .imUsed:
            return "IM Used"

        case .multipleChoices:
            return "Multiple Choices"

        case .movedPermanently:
            return "Moved Permanently"

        case .found:
            return "Found"

        case .seeOther:
            return "See Other"

        case .notModified:
            return "Not Modified"

        case .useProxy:
            return "Use Proxy"

        case .temporaryRedirect:
            return "Temporary Redirect"

        case .permanentRedirect:
            return "Permanent Redirect"

        case .badRequest:
            return "Bad Request"

        case .unauthorized:
            return "Unauthorized"

        case .paymentRequired:
            return "Payment Required"

        case .forbidden:
            return "Forbidden"

        case .notFound:
            return "Not Found"

        case .methodNotAllowed:
            return "Method Not Allowed"

        case .notAcceptable:
            return "Not Acceptable"

        case .proxyAuthenticationRequired:
            return "Proxy Authentication Required"

        case .requestTimeout:
            return "Request Timeout"

        case .conflict:
            return "Conflict"

        case .gone:
            return "Gone"

        case .lengthRequired:
            return "Length Required"

        case .preconditionFailed:
            return "Precondition Failed"

        case .payloadTooLarge:
            return "Payload Too Large"

        case .uriTooLong:
            return "URI Too Long"

        case .unsupportedMediaType:
            return "Unsupported Media Type"

        case .rangeNotSatisfiable:
            return "Range Not Satisfiable"

        case .expectationFailed:
            return "Expectation Failed"

        case .imATeapot:
            return "I'm a teapot"

        case .misdirectedRequest:
            return "Misdirected Request"

        case .unprocessableEntity:
            return "Unprocessable Entity"

        case .locked:
            return "Locked"

        case .failedDependency:
            return "Failed Dependency"

        case .upgradeRequired:
            return "Upgrade Required"

        case .preconditionRequired:
            return "Precondition Required"

        case .tooManyRequests:
            return "Too Many Requests"

        case .requestHeaderFieldsTooLarge:
            return "Request Header Fields Too Large"

        case .unavailableForLegalReasons:
            return "Unavailable For Legal Reasons"

        case .internalServerError:
            return "Internal Server Error"

        case .notImplemented:
            return "Not Implemented"

        case .badGateway:
            return "Bad Gateway"

        case .serviceUnavailable:
            return "Service Unavailable"

        case .gatewayTimeout:
            return "Gateway Timeout"

        case .httpVersionNotSupported:
            return "HTTP Version Not Supported"

        case .variantAlsoNegotiates:
            return "Variant Also Negotiates"

        case .insufficientStorage:
            return "Insufficient Storage"

        case .loopDetected:
            return "Loop Detected"

        case .notExtended:
            return "Not Extended"

        case .networkAuthenticationRequired:
            return "Network Authentication Required"

        case .custom(code: _, reasonPhrase: let phrase):
            return phrase
        }
    }
}

public enum HTTPResponseStatus: Sendable {
    case custom(code: UInt, reasonPhrase: String)

    case `continue`
    case switchingProtocols
    case processing

    case ok
    case created
    case accepted
    case nonAuthoritativeInformation
    case noContent
    case resetContent
    case partialContent
    case multiStatus
    case alreadyReported
    case imUsed

    case multipleChoices
    case movedPermanently
    case found
    case seeOther
    case notModified
    case useProxy
    case temporaryRedirect
    case permanentRedirect

    case badRequest
    case unauthorized
    case paymentRequired
    case forbidden
    case notFound
    case methodNotAllowed
    case notAcceptable
    case proxyAuthenticationRequired
    case requestTimeout
    case conflict
    case gone
    case lengthRequired
    case preconditionFailed
    case payloadTooLarge
    case uriTooLong
    case unsupportedMediaType
    case rangeNotSatisfiable
    case expectationFailed
    case imATeapot
    case misdirectedRequest
    case unprocessableEntity
    case locked
    case failedDependency
    case upgradeRequired
    case preconditionRequired
    case tooManyRequests
    case requestHeaderFieldsTooLarge
    case unavailableForLegalReasons

    case internalServerError
    case notImplemented
    case badGateway
    case serviceUnavailable
    case gatewayTimeout
    case httpVersionNotSupported
    case variantAlsoNegotiates
    case insufficientStorage
    case loopDetected
    case notExtended
    case networkAuthenticationRequired

    public var mayHaveResponseBody: Bool {
        switch self {
        case .`continue`,
            .switchingProtocols,
            .processing,
            .noContent,
            .notModified,
            .custom where (code < 200) && (code >= 100):
            return false

        default:
            return true
        }
    }

    public init(statusCode: Int, reasonPhrase: String = "") {
        switch statusCode {
        case 100:
            self = .`continue`

        case 101:
            self = .switchingProtocols

        case 102:
            self = .processing

        case 200:
            self = .ok

        case 201:
            self = .created

        case 202:
            self = .accepted

        case 203:
            self = .nonAuthoritativeInformation

        case 204:
            self = .noContent

        case 205:
            self = .resetContent

        case 206:
            self = .partialContent

        case 207:
            self = .multiStatus

        case 208:
            self = .alreadyReported

        case 226:
            self = .imUsed

        case 300:
            self = .multipleChoices

        case 301:
            self = .movedPermanently

        case 302:
            self = .found

        case 303:
            self = .seeOther

        case 304:
            self = .notModified

        case 305:
            self = .useProxy

        case 307:
            self = .temporaryRedirect

        case 308:
            self = .permanentRedirect

        case 400:
            self = .badRequest

        case 401:
            self = .unauthorized

        case 402:
            self = .paymentRequired

        case 403:
            self = .forbidden

        case 404:
            self = .notFound

        case 405:
            self = .methodNotAllowed

        case 406:
            self = .notAcceptable

        case 407:
            self = .proxyAuthenticationRequired

        case 408:
            self = .requestTimeout

        case 409:
            self = .conflict

        case 410:
            self = .gone

        case 411:
            self = .lengthRequired

        case 412:
            self = .preconditionFailed

        case 413:
            self = .payloadTooLarge

        case 414:
            self = .uriTooLong

        case 415:
            self = .unsupportedMediaType

        case 416:
            self = .rangeNotSatisfiable

        case 417:
            self = .expectationFailed

        case 418:
            self = .imATeapot

        case 421:
            self = .misdirectedRequest

        case 422:
            self = .unprocessableEntity

        case 423:
            self = .locked

        case 424:
            self = .failedDependency

        case 426:
            self = .upgradeRequired

        case 428:
            self = .preconditionRequired

        case 429:
            self = .tooManyRequests

        case 431:
            self = .requestHeaderFieldsTooLarge

        case 451:
            self = .unavailableForLegalReasons

        case 500:
            self = .internalServerError

        case 501:
            self = .notImplemented

        case 502:
            self = .badGateway

        case 503:
            self = .serviceUnavailable

        case 504:
            self = .gatewayTimeout

        case 505:
            self = .httpVersionNotSupported

        case 506:
            self = .variantAlsoNegotiates

        case 507:
            self = .insufficientStorage

        case 508:
            self = .loopDetected

        case 510:
            self = .notExtended

        case 511:
            self = .networkAuthenticationRequired

        default:
            self = .custom(code: UInt(statusCode), reasonPhrase: reasonPhrase)
        }
    }
}

extension HTTPResponseStatus: Equatable {}

extension HTTPResponseStatus: Hashable {}

extension HTTPRequestHead: CustomStringConvertible {
    public var description: String {
        "HTTPRequestHead { method: \(self.method), uri: \"\(self.uri)\", version: \(self.version), headers: \(self.headers) }"
    }
}

extension HTTPResponseStatus: CustomStringConvertible {
    public var description: String {
        "\(self.code) \(self.reasonPhrase)"
    }
}

extension HTTPResponseHead: CustomStringConvertible {
    public var description: String {
        "HTTPResponseHead { version: \(self.version), status: \(self.status), headers: \(self.headers) }"
    }
}

extension HTTPVersion: CustomStringConvertible {
    public var description: String {
        "HTTP/\(self.major).\(self.minor)"
    }
}

extension HTTPMethod: RawRepresentable {
    public var rawValue: String {
        switch self {
        case .GET:
            return "GET"

        case .PUT:
            return "PUT"

        case .ACL:
            return "ACL"

        case .HEAD:
            return "HEAD"

        case .POST:
            return "POST"

        case .COPY:
            return "COPY"

        case .LOCK:
            return "LOCK"

        case .MOVE:
            return "MOVE"

        case .BIND:
            return "BIND"

        case .LINK:
            return "LINK"

        case .PATCH:
            return "PATCH"

        case .TRACE:
            return "TRACE"

        case .MKCOL:
            return "MKCOL"

        case .MERGE:
            return "MERGE"

        case .PURGE:
            return "PURGE"

        case .NOTIFY:
            return "NOTIFY"

        case .SEARCH:
            return "SEARCH"

        case .UNLOCK:
            return "UNLOCK"

        case .REBIND:
            return "REBIND"

        case .UNBIND:
            return "UNBIND"

        case .REPORT:
            return "REPORT"

        case .DELETE:
            return "DELETE"

        case .UNLINK:
            return "UNLINK"

        case .CONNECT:
            return "CONNECT"

        case .MSEARCH:
            return "MSEARCH"

        case .OPTIONS:
            return "OPTIONS"

        case .PROPFIND:
            return "PROPFIND"

        case .CHECKOUT:
            return "CHECKOUT"

        case .PROPPATCH:
            return "PROPPATCH"

        case .SUBSCRIBE:
            return "SUBSCRIBE"

        case .MKCALENDAR:
            return "MKCALENDAR"

        case .MKACTIVITY:
            return "MKACTIVITY"

        case .UNSUBSCRIBE:
            return "UNSUBSCRIBE"

        case .SOURCE:
            return "SOURCE"

        case .RAW(let value):
            return value
        }
    }

    public init(rawValue: String) {
        switch rawValue {
        case "GET":
            self = .GET

        case "PUT":
            self = .PUT

        case "ACL":
            self = .ACL

        case "HEAD":
            self = .HEAD

        case "POST":
            self = .POST

        case "COPY":
            self = .COPY

        case "LOCK":
            self = .LOCK

        case "MOVE":
            self = .MOVE

        case "BIND":
            self = .BIND

        case "LINK":
            self = .LINK

        case "PATCH":
            self = .PATCH

        case "TRACE":
            self = .TRACE

        case "MKCOL":
            self = .MKCOL

        case "MERGE":
            self = .MERGE

        case "PURGE":
            self = .PURGE

        case "NOTIFY":
            self = .NOTIFY

        case "SEARCH":
            self = .SEARCH

        case "UNLOCK":
            self = .UNLOCK

        case "REBIND":
            self = .REBIND

        case "UNBIND":
            self = .UNBIND

        case "REPORT":
            self = .REPORT

        case "DELETE":
            self = .DELETE

        case "UNLINK":
            self = .UNLINK

        case "CONNECT":
            self = .CONNECT

        case "MSEARCH":
            self = .MSEARCH

        case "OPTIONS":
            self = .OPTIONS

        case "PROPFIND":
            self = .PROPFIND

        case "CHECKOUT":
            self = .CHECKOUT

        case "PROPPATCH":
            self = .PROPPATCH

        case "SUBSCRIBE":
            self = .SUBSCRIBE

        case "MKCALENDAR":
            self = .MKCALENDAR

        case "MKACTIVITY":
            self = .MKACTIVITY

        case "UNSUBSCRIBE":
            self = .UNSUBSCRIBE

        case "SOURCE":
            self = .SOURCE

        default:
            self = .RAW(value: rawValue)
        }
    }
}

extension HTTPResponseHead {
    internal var contentLength: Int? {
        headers.contentLength
    }
}

extension HTTPRequestHead {
    internal var contentLength: Int? {
        headers.contentLength
    }
}

extension HTTPHeaders {
    internal var contentLength: Int? {
        self.first(name: "content-length").flatMap { Int($0) }
    }
}

//===----------------------------------------------------------------------===//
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
//===----------------------------------------------------------------------===//

// Changed by rule.codes: the lock is rule.codes' `Kernel.Thread`.

internal import Kernel_Thread

#if compiler(<6.2)
    @available(*, unavailable)
    extension LockStorage: Sendable {}
#endif

public struct NIOLock {
    @usableFromInline
    internal let _storage: LockStorage<Void>

    @inlinable
    public init() {
        self._storage = .create(value: ())
    }
}

extension NIOLock {
    @inlinable
    public func withLock<T>(_ body: () throws -> T) rethrows -> T {
        self.lock()
        defer {
            self.unlock()
        }
        return try body()
    }

    @inlinable
    public func withLockVoid(_ body: () throws -> Void) rethrows {
        try self.withLock(body)
    }
}

extension NIOLock: @unchecked Sendable {}

extension NIOLock {

    @inlinable
    public func lock() {
        self._storage.lock()
    }

    @inlinable
    public func unlock() {
        self._storage.unlock()
    }
}

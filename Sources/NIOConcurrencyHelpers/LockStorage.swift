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

@usableFromInline
final class LockStorage<Value> {

    @usableFromInline
    var value: Value

    let mutex: Kernel.Thread.Mutex

    @usableFromInline
    init(value: Value) {
        self.value = value
        #if DEBUG && !os(Windows)
            self.mutex = Kernel.Thread.Mutex(kind: .errorChecking)
        #else
            self.mutex = Kernel.Thread.Mutex()
        #endif
    }
}

extension LockStorage {

    @inlinable
    static func create(value: Value) -> LockStorage<Value> {
        LockStorage(value: value)
    }

    @usableFromInline
    func lock() {
        self.mutex.lock()
    }

    @usableFromInline
    func unlock() {
        self.mutex.unlock()
    }

    @inlinable
    func withLockedValue<T>(_ mutate: (inout Value) throws -> T) rethrows -> T {
        self.lock()
        defer { self.unlock() }
        return try mutate(&self.value)
    }
}

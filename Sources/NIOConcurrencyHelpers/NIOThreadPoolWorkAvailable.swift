//===----------------------------------------------------------------------===//
//
// This source file is part of the SwiftNIO open source project
//
// Copyright (c) 2026 Apple Inc. and the SwiftNIO project authors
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

/// A specialized synchronization primitive for ``NIOThreadPool`` that uses
/// `pthread_cond_signal` (wake-one) instead of `pthread_cond_broadcast` (wake-all)
/// when work is enqueued, eliminating the thundering-herd problem.
///
/// This type manages a `workAvailable` counter under a mutex, paired with a
/// condition variable. Threads waiting for work block until `workAvailable > 0`.
@usableFromInline
package struct NIOThreadPoolWorkAvailable: @unchecked Sendable {
    @usableFromInline
    final class _Storage {
        @usableFromInline
        let lock: NIOLock

        @usableFromInline
        var workAvailable: Int

        let condition = Kernel.Thread.Condition()

        @usableFromInline
        init() {
            self.lock = NIOLock()
            self.workAvailable = 0
        }

        @usableFromInline
        func wait() {
            self.condition.wait(mutex: self.lock._storage.mutex)
        }

        @usableFromInline
        func signalOne() {
            self.condition.signal()
        }

        @usableFromInline
        func broadcast() {
            self.condition.broadcast()
        }
    }

    @usableFromInline
    let _storage: _Storage

    @usableFromInline
    package enum Signal: Sendable {
        /// No signal after unlock.
        case none
        /// Wake one waiting thread (``pthread_cond_signal``).
        case signalOne
        /// Wake all waiting threads (``pthread_cond_broadcast``).
        case broadcastAll
    }

    @inlinable
    package init() {
        self._storage = _Storage()
    }

    /// Lock, run `body`, apply the returned delta to `workAvailable`,
    /// unlock, then signal as indicated by the return value.
    @inlinable
    package func withLock<Result>(
        _ body: () -> (workDelta: Int, signal: Signal, result: Result)
    ) -> Result {
        self._storage.lock.lock()
        let (workDelta, signal, result) = body()
        self._storage.workAvailable += workDelta
        self._storage.lock.unlock()
        self._signal(signal)
        return result
    }

    /// Lock, run `body`, set `workAvailable` to the returned value if non-nil,
    /// unlock, then signal as indicated. Use for shutdown where an
    /// absolute value is needed rather than a delta.
    @inlinable
    package func withLockSettingWorkAvailable<Result>(
        _ body: () -> (workAvailable: Int?, signal: Signal, result: Result)
    ) -> Result {
        self._storage.lock.lock()
        let (workAvailable, signal, result) = body()
        if let workAvailable = workAvailable {
            self._storage.workAvailable = workAvailable
        }
        self._storage.lock.unlock()
        self._signal(signal)
        return result
    }

    /// Lock, wait while `workAvailable <= 0`, run `body`, apply the
    /// returned delta to `workAvailable`, unlock, then signal as indicated.
    @inlinable
    package func withLockWaitingForWork<Result>(
        _ body: () -> (workDelta: Int, signal: Signal, result: Result)
    ) -> Result {
        self._storage.lock.lock()
        while self._storage.workAvailable <= 0 {
            self._storage.wait()
        }
        let (workDelta, signal, result) = body()
        self._storage.workAvailable += workDelta
        self._storage.lock.unlock()
        self._signal(signal)
        return result
    }

    @inlinable
    func _signal(_ signal: Signal) {
        switch signal {
        case .none:
            break
        case .signalOne:
            self._storage.signalOne()
        case .broadcastAll:
            self._storage.broadcast()
        }
    }
}

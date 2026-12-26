// swift-tools-version:6.4
// ===----------------------------------------------------------------------===//
//
// This source file is part of the SwiftNIO open source project
//
// Copyright (c) 2017-2023 Apple Inc. and the SwiftNIO project authors
// Licensed under Apache License v2.0
//
// See LICENSE.txt for license information
// See CONTRIBUTORS.txt for the list of SwiftNIO project authors
//
// SPDX-License-Identifier: Apache-2.0
//
// ===----------------------------------------------------------------------===//

// Changed by rule.codes.

import PackageDescription

let kernelThread: PackageDescription.Target.Dependency = .product(name: "Kernel Thread", package: "kernel")
let base64: PackageDescription.Target.Dependency = .product(name: "IETF RFC 4648", package: "ietf-rfc-4648")
let byte: PackageDescription.Target.Dependency = .product(name: "Byte", package: "byte")
let cardinal: PackageDescription.Target.Dependency = .product(name: "Cardinal", package: "cardinal")
let stream: PackageDescription.Target.Dependency = .product(name: "Stream", package: "stream")
let http: PackageDescription.Target.Dependency = .product(name: "IETF RFC 9110", package: "ietf-rfc-9110")
let httpMessages: PackageDescription.Target.Dependency = .product(name: "IETF RFC 9112", package: "ietf-rfc-9112")
let webSocket: PackageDescription.Target.Dependency = .product(name: "IETF RFC 6455", package: "ietf-rfc-6455")
let sha1: PackageDescription.Target.Dependency = .product(name: "NIST FIPS 180", package: "nist-fips-180")
let tls: PackageDescription.Target.Dependency = .product(name: "IETF RFC 8446", package: "ietf-rfc-8446")
let tlsExtensions: PackageDescription.Target.Dependency = .product(name: "IETF RFC 6066", package: "ietf-rfc-6066")
let swiftAtomics: PackageDescription.Target.Dependency = .product(name: "Atomics", package: "swift-atomics")
let swiftCollections: PackageDescription.Target.Dependency = .product(name: "DequeModule", package: "swift-collections")
let swiftSystem: PackageDescription.Target.Dependency = .product(name: "SystemPackage", package: "swift-system")

// These platforms require a dependency on `NIOPosix` from `NIOHTTP1` to maintain backward
// compatibility with previous NIO versions.
let historicalNIOPosixDependencyRequired: [Platform] = [.macOS, .iOS, .tvOS, .watchOS, .linux, .android]

let swiftSettings: [SwiftSetting] = [
    // The Language Steering Group has promised that they won't break the APIs that currently exist under
    // this "experimental" feature flag without two subsequent releases. We assume they will respect that
    // promise, so we enable this here. For more, see:
    // https://forums.swift.org/t/experimental-support-for-lifetime-dependencies-in-swift-6-2-and-beyond/78638
    .enableExperimentalFeature("Lifetimes")
]

// This doesn't work when cross-compiling: the privacy manifest will be included in the Bundle and
// Foundation will be linked. This is, however, strictly better than unconditionally adding the
// resource.
#if canImport(Darwin)
    let includePrivacyManifest = true
#else
    let includePrivacyManifest = false
#endif

let package = Package(
    name: "swift-nio",
    platforms: [.macOS(.v27), .iOS(.v27), .tvOS(.v27), .watchOS(.v27), .visionOS(.v27)],
    products: [
        .library(name: "NIOCore", targets: ["NIOCore"]),
        .library(name: "NIO", targets: ["NIO"]),
        .library(name: "NIOEmbedded", targets: ["NIOEmbedded"]),
        .library(name: "NIOPosix", targets: ["NIOPosix"]),
        .library(name: "_NIOConcurrency", targets: ["_NIOConcurrency"]),
        .library(name: "NIOTLS", targets: ["NIOTLS"]),
        .library(name: "NIOHTTP1", targets: ["NIOHTTP1"]),
        .library(name: "NIOConcurrencyHelpers", targets: ["NIOConcurrencyHelpers"]),
        .library(name: "NIOFoundationEssentialsCompat", targets: ["NIOFoundationEssentialsCompat"]),
        .library(name: "NIOFoundationCompat", targets: ["NIOFoundationCompat"]),
        .library(name: "NIOWebSocket", targets: ["NIOWebSocket"]),
        .library(name: "NIOTestUtils", targets: ["NIOTestUtils"]),
        .library(name: "_NIOFileSystem", targets: ["_NIOFileSystem", "NIOFileSystem"]),
        .library(name: "_NIOFileSystemFoundationCompat", targets: ["_NIOFileSystemFoundationCompat"]),
    ],
    targets: [
        // MARK: - Targets

        .target(
            name: "NIOCore",
            dependencies: [
                "NIOConcurrencyHelpers",
                "_NIOBase64",
                "CNIOOpenBSD",
                "CNIOFreeBSD",
                "CNIODarwin",
                "CNIOLinux",
                "CNIOWindows",
                "CNIOWASI",
                "_NIODataStructures",
                swiftCollections,
            ],
            exclude: ["CMakeLists.txt"],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "_NIODataStructures",
            exclude: ["CMakeLists.txt"],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "_NIOBase64",
            dependencies: [byte, base64],
            exclude: ["CMakeLists.txt"],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "NIOEmbedded",
            dependencies: [
                "NIOCore",
                "NIOConcurrencyHelpers",
                "_NIODataStructures",
                swiftCollections,
            ],
            exclude: ["CMakeLists.txt"],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "NIOPosix",
            dependencies: [
                "CNIOOpenBSD",
                "CNIOLinux",
                "CNIODarwin",
                "CNIOWindows",
                "NIOConcurrencyHelpers",
                "NIOCore",
                "_NIODataStructures",
                "CNIOPosix",
            ],
            exclude: includePrivacyManifest ? ["CMakeLists.txt"] : ["CMakeLists.txt", "PrivacyInfo.xcprivacy"],
            resources: includePrivacyManifest ? [.copy("PrivacyInfo.xcprivacy")] : [],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "NIO",
            dependencies: [
                "NIOCore",
                "NIOEmbedded",
                "NIOPosix",
            ],
            exclude: ["CMakeLists.txt"],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "_NIOConcurrency",
            dependencies: [
                .target(name: "NIO", condition: .when(platforms: historicalNIOPosixDependencyRequired)),
                "NIOCore",
            ],
            exclude: ["CMakeLists.txt"],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "NIOFoundationEssentialsCompat",
            dependencies: [
                "NIOCore"
            ],
            exclude: ["CMakeLists.txt"],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "NIOFoundationCompat",
            dependencies: [
                .target(name: "NIO", condition: .when(platforms: historicalNIOPosixDependencyRequired)),
                "NIOFoundationEssentialsCompat",
            ],
            exclude: ["CMakeLists.txt"],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "CNIOAtomics",
            dependencies: [],
            exclude: ["CMakeLists.txt"],
            cSettings: [
                .define("_GNU_SOURCE")
            ]
        ),
        .target(
            name: "CNIOPosix",
            dependencies: [],
            exclude: ["CMakeLists.txt"],
            cSettings: [
                .define("_GNU_SOURCE")
            ]
        ),
        .target(
            name: "CNIOOpenBSD",
            dependencies: [],
            exclude: ["CMakeLists.txt"]
        ),
        .target(
            name: "CNIOFreeBSD",
            dependencies: [],
            exclude: ["CMakeLists.txt"]
        ),
        .target(
            name: "CNIOLinux",
            dependencies: [],
            exclude: ["CMakeLists.txt"],
            cSettings: [
                .define("_GNU_SOURCE")
            ]
        ),
        .target(
            name: "CNIODarwin",
            dependencies: [],
            exclude: ["CMakeLists.txt"],
            cSettings: [
                .define("__APPLE_USE_RFC_3542")
            ]
        ),
        .target(
            name: "CNIOWindows",
            dependencies: [],
            exclude: ["CMakeLists.txt"]
        ),
        .target(
            name: "CNIOWASI",
            dependencies: [],
            exclude: ["CMakeLists.txt"]
        ),
        .target(
            name: "NIOConcurrencyHelpers",
            dependencies: [
                .target(name: "CNIOAtomics"),
                kernelThread,
            ],
            exclude: ["CMakeLists.txt"],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "NIOHTTP1",
            dependencies: [
                .target(name: "NIO", condition: .when(platforms: historicalNIOPosixDependencyRequired)),
                "NIOCore",
                "NIOConcurrencyHelpers",
                swiftCollections,
                byte,
                cardinal,
                stream,
                http,
                httpMessages,
            ],
            exclude: ["CMakeLists.txt"],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "NIOWebSocket",
            dependencies: [
                .target(name: "NIO", condition: .when(platforms: historicalNIOPosixDependencyRequired)),
                "NIOCore",
                "NIOHTTP1",
                "_NIOBase64",
                byte,
                webSocket,
                sha1,
            ],
            exclude: ["CMakeLists.txt"],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "NIOTLS",
            dependencies: [
                .target(name: "NIO", condition: .when(platforms: historicalNIOPosixDependencyRequired)),
                "NIOCore",
                swiftCollections,
                byte,
                tls,
                tlsExtensions,
            ],
            exclude: ["CMakeLists.txt"],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "NIOTestUtils",
            dependencies: [
                "NIOPosix",
                "NIOCore",
                "NIOEmbedded",
                "NIOHTTP1",
            ],
            exclude: ["CMakeLists.txt"],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "NIOFS",
            dependencies: [
                "NIOCore",
                "NIOPosix",
                "CNIOLinux",
                "CNIODarwin",
                "CNIOWindows",
                swiftCollections,
                swiftSystem,
            ],
            path: "Sources/NIOFS",
            exclude: includePrivacyManifest ? ["CMakeLists.txt"] : ["CMakeLists.txt", "PrivacyInfo.xcprivacy"],
            resources: includePrivacyManifest ? [.copy("PrivacyInfo.xcprivacy")] : [],
            swiftSettings: swiftSettings + [
                .define("ENABLE_MOCKING", .when(configuration: .debug))
            ]
        ),
        .target(
            name: "NIOFSFoundationCompat",
            dependencies: [
                "NIOFS",
                "NIOFoundationEssentialsCompat",
            ],
            path: "Sources/NIOFSFoundationCompat",
            exclude: ["CMakeLists.txt"],
            swiftSettings: swiftSettings
        ),

        .target(
            name: "_NIOFileSystem",
            dependencies: [
                "NIOCore",
                "NIOPosix",
                "CNIOLinux",
                "CNIODarwin",
                "CNIOWindows",
                swiftCollections,
                swiftSystem,
            ],
            path: "Sources/_NIOFileSystem",
            exclude: includePrivacyManifest ? ["CMakeLists.txt"] : ["CMakeLists.txt", "PrivacyInfo.xcprivacy"],
            resources: includePrivacyManifest ? [.copy("PrivacyInfo.xcprivacy")] : [],
            swiftSettings: swiftSettings + [
                .define("ENABLE_MOCKING", .when(configuration: .debug))
            ]
        ),
        .target(
            name: "_NIOFileSystemFoundationCompat",
            dependencies: [
                "_NIOFileSystem",
                "NIOFoundationEssentialsCompat",
            ],
            path: "Sources/_NIOFileSystemFoundationCompat",
            exclude: ["CMakeLists.txt"],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "NIOFileSystem",
            dependencies: ["_NIOFileSystem"],
            exclude: ["CMakeLists.txt"],
            swiftSettings: swiftSettings
        ),

        // MARK: - Examples

        .executableTarget(
            name: "NIOTCPEchoServer",
            dependencies: [
                "NIOPosix",
                "NIOCore",
            ],
            exclude: ["README.md"],
            swiftSettings: swiftSettings
        ),
        .executableTarget(
            name: "NIOTCPEchoClient",
            dependencies: [
                "NIOPosix",
                "NIOCore",
            ],
            exclude: ["README.md"],
            swiftSettings: swiftSettings
        ),
        .executableTarget(
            name: "NIOEchoServer",
            dependencies: [
                "NIOPosix",
                "NIOCore",
                "NIOConcurrencyHelpers",
            ],
            exclude: ["README.md"],
            swiftSettings: swiftSettings
        ),
        .executableTarget(
            name: "NIOEchoClient",
            dependencies: [
                "NIOPosix",
                "NIOCore",
                "NIOConcurrencyHelpers",
            ],
            exclude: ["README.md"],
            swiftSettings: swiftSettings
        ),
        .executableTarget(
            name: "NIOHTTP1Server",
            dependencies: [
                "NIOPosix",
                "NIOCore",
                "NIOHTTP1",
                "NIOConcurrencyHelpers",
            ],
            exclude: ["README.md"],
            swiftSettings: swiftSettings
        ),
        .executableTarget(
            name: "NIOHTTP1Client",
            dependencies: [
                "NIOPosix",
                "NIOCore",
                "NIOHTTP1",
                "NIOConcurrencyHelpers",
            ],
            exclude: ["README.md"],
            swiftSettings: swiftSettings
        ),
        .executableTarget(
            name: "NIOChatServer",
            dependencies: [
                "NIOPosix",
                "NIOCore",
                "NIOConcurrencyHelpers",
            ],
            exclude: ["README.md"],
            swiftSettings: swiftSettings
        ),
        .executableTarget(
            name: "NIOChatClient",
            dependencies: [
                "NIOPosix",
                "NIOCore",
                "NIOConcurrencyHelpers",
            ],
            exclude: ["README.md"],
            swiftSettings: swiftSettings
        ),
        .executableTarget(
            name: "NIOWebSocketServer",
            dependencies: [
                "NIOPosix",
                "NIOCore",
                "NIOHTTP1",
                "NIOWebSocket",
            ],
            exclude: ["README.md"],
            swiftSettings: swiftSettings
        ),
        .executableTarget(
            name: "NIOWebSocketClient",
            dependencies: [
                "NIOPosix",
                "NIOCore",
                "NIOHTTP1",
                "NIOWebSocket",
            ],
            exclude: ["README.md"],
            swiftSettings: swiftSettings
        ),
        .executableTarget(
            name: "NIOMulticastChat",
            dependencies: [
                "NIOPosix",
                "NIOCore",
            ],
            swiftSettings: swiftSettings
        ),
        .executableTarget(
            name: "NIOUDPEchoServer",
            dependencies: [
                "NIOPosix",
                "NIOCore",
            ],
            exclude: ["README.md"],
            swiftSettings: swiftSettings
        ),
        .executableTarget(
            name: "NIOUDPEchoClient",
            dependencies: [
                "NIOPosix",
                "NIOCore",
            ],
            exclude: ["README.md"],
            swiftSettings: swiftSettings
        ),
        .executableTarget(
            name: "NIOAsyncAwaitDemo",
            dependencies: [
                "NIOPosix",
                "NIOCore",
                "NIOHTTP1",
            ],
            swiftSettings: swiftSettings
        ),

        // MARK: - Tests

        .executableTarget(
            name: "NIOPerformanceTester",
            dependencies: [
                "NIOPosix",
                "NIOCore",
                "NIOEmbedded",
                "NIOHTTP1",
                "NIOFoundationCompat",
                "NIOWebSocket",
                "CNIOWindows",
            ],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "NIOCoreTests",
            dependencies: [
                "NIOConcurrencyHelpers",
                "NIOCore",
                "NIOEmbedded",
                "NIOFoundationCompat",
                "NIOTestUtils",
                swiftAtomics,
            ],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "NIOEmbeddedTests",
            dependencies: [
                swiftAtomics,
                "NIOConcurrencyHelpers",
                "NIOCore",
                "NIOEmbedded",
            ],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "NIOPosixTests",
            dependencies: [
                swiftAtomics,
                "NIOPosix",
                "NIOCore",
                "NIOFoundationCompat",
                "NIOTestUtils",
                "NIOConcurrencyHelpers",
                "NIOEmbedded",
                "CNIOOpenBSD",
                "CNIOLinux",
                "CNIODarwin",
                "NIOTLS",
            ],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "NIOConcurrencyHelpersTests",
            dependencies: [
                "NIOConcurrencyHelpers",
                "NIOCore",
            ],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "NIOLockMisuseTests",
            dependencies: [.target(name: "NIOConcurrencyHelpers")],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "NIODataStructuresTests",
            dependencies: ["_NIODataStructures"],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "NIOBase64Tests",
            dependencies: ["_NIOBase64"],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "NIOHTTP1Tests",
            dependencies: [
                "NIOCore",
                "NIOEmbedded",
                "NIOPosix",
                "NIOHTTP1",
                "NIOFoundationCompat",
                "NIOTestUtils",
            ],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "NIOTLSTests",
            dependencies: [
                "NIOCore",
                "NIOEmbedded",
                "NIOTLS",
                "NIOFoundationCompat",
                "NIOTestUtils",
            ],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "NIOWebSocketTests",
            dependencies: [
                "NIOCore",
                "NIOEmbedded",
                "NIOWebSocket",
            ],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "NIOTestUtilsTests",
            dependencies: [
                "NIOTestUtils",
                "NIOCore",
                "NIOEmbedded",
                "NIOPosix",
            ],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "NIOFoundationCompatTests",
            dependencies: [
                "NIOCore",
                "NIOFoundationCompat",
                "NIOPosix",
            ],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "NIOTests",
            dependencies: ["NIO"],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "NIOSingletonsTests",
            dependencies: ["NIOCore", "NIOPosix"],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "NIOFSTests",
            dependencies: [
                "NIOCore",
                "NIOFS",
                swiftAtomics,
                swiftCollections,
                swiftSystem,
            ],
            swiftSettings: swiftSettings + [
                .define("ENABLE_MOCKING", .when(configuration: .debug))
            ]
        ),
        .testTarget(
            name: "NIOFSIntegrationTests",
            dependencies: [
                "NIOCore",
                "NIOPosix",
                "NIOFS",
                "NIOFoundationCompat",
            ],
            exclude: [
                // Contains known files and directory structures used
                // for the integration tests. Exclude the whole tree from
                // the build.
                "Test Data"
            ],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "NIOFSFoundationCompatTests",
            dependencies: [
                "NIOFS",
                "NIOFSFoundationCompat",
            ],
            swiftSettings: swiftSettings
        ),
    ]
)

package.dependencies += [
    .package(url: "https://github.com/rule-codes/byte", branch: "main"),
    .package(url: "https://github.com/rule-codes/cardinal", branch: "main"),
    .package(url: "https://github.com/rule-codes/stream", branch: "main"),
    .package(url: "https://github.com/rule-codes/ietf-rfc-9110", branch: "main"),
    .package(url: "https://github.com/rule-codes/ietf-rfc-9112", branch: "main", traits: ["Coder"]),
    .package(url: "https://github.com/rule-codes/ietf-rfc-4648", branch: "main"),
    .package(url: "https://github.com/rule-codes/kernel", branch: "main"),
    .package(url: "https://github.com/rule-codes/ietf-rfc-6455", branch: "main"),
    .package(url: "https://github.com/rule-codes/nist-fips-180", branch: "main"),
    .package(url: "https://github.com/rule-codes/ietf-rfc-8446", branch: "main"),
    .package(url: "https://github.com/rule-codes/ietf-rfc-6066", branch: "main"),
    // Only the tests use it.
    .package(url: "https://github.com/rule-forks/swift-atomics", branch: "main"),
    .package(url: "https://github.com/rule-forks/swift-collections", branch: "main"),
    .package(url: "https://github.com/apple/swift-system.git", from: "1.4.0"),
]

// ---    STANDARD CROSS-REPO SETTINGS DO NOT EDIT   --- //
for target in package.targets {
    switch target.type {
    case .regular, .test, .executable:
        var settings = target.swiftSettings ?? []
        // https://github.com/swiftlang/swift-evolution/blob/main/proposals/0444-member-import-visibility.md
        settings.append(.enableUpcomingFeature("MemberImportVisibility"))
        target.swiftSettings = settings

    case .macro, .plugin, .system, .binary:
        ()  // not applicable

    @unknown default:
        ()  // we don't know what to do here, do nothing
    }
}
// --- END: STANDARD CROSS-REPO SETTINGS DO NOT EDIT --- //

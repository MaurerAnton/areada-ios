// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import CryptoKit

public final class AreadaCacheManager: @unchecked Sendable {
    public static let shared = AreadaCacheManager()

    public static let targetInactiveCacheBytes: Int64 = 25 * 1024 * 1024
    public static let hardInactiveCacheBytes: Int64 = 50 * 1024 * 1024

    private let lock = NSLock()

    public init() {}

    public func withCacheLock<T>(_ block: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try block()
    }

    public func cleanup(
        cacheDirectory: URL,
        protectedRoots: Set<URL> = []
    ) {
        let roots = controlledCacheRoots(cacheDirectory: cacheDirectory)
        guard !roots.isEmpty else { return }

        let totalBytes = roots.reduce(Int64(0)) { $0 + directorySize($1) }
        guard totalBytes > Self.hardInactiveCacheBytes else { return }

        let protectedPaths = Set(protectedRoots.compactMap { canonicalPath($0) })
        let candidates = cacheCandidates(roots: roots, protectedPaths: protectedPaths)
            .filter { $0.sizeBytes > 0 }
            .sorted { $0.lastModified < $1.lastModified }

        withCacheLock {
            var remaining = totalBytes
            for candidate in candidates {
                if remaining <= Self.targetInactiveCacheBytes {
                    break
                }
                if deleteSafely(candidate.file) {
                    remaining -= candidate.sizeBytes
                }
            }
        }
    }

    public func isOverHardLimit(cacheDirectory: URL) -> Bool {
        let roots = controlledCacheRoots(cacheDirectory: cacheDirectory)
        let total = roots.reduce(Int64(0)) { $0 + directorySize($1) }
        return total > Self.hardInactiveCacheBytes
    }

    private func controlledCacheRoots(cacheDirectory: URL) -> [URL] {
        let root = cacheDirectory.appendingPathComponent("areada", isDirectory: true)
        let fm = FileManager.default
        return fm.fileExists(atPath: root.path) ? [root] : []
    }

    private func cacheCandidates(roots: [URL], protectedPaths: Set<String>) -> [CacheCandidate] {
        let fm = FileManager.default
        var result: [CacheCandidate] = []
        for root in roots {
            let special = ["epub", "pdf", "open_with"]
            for childName in special {
                let childDir = root.appendingPathComponent(childName, isDirectory: true)
                guard let children = try? fm.contentsOfDirectory(
                    at: childDir,
                    includingPropertiesForKeys: [.isDirectoryKey],
                    options: []
                ) else { continue }
                for child in children {
                    if childName == "epub", isDirectory(child), child.lastPathComponent.hasPrefix("v") {
                        if let versioned = try? fm.contentsOfDirectory(
                            at: child,
                            includingPropertiesForKeys: nil,
                            options: []
                        ), !versioned.isEmpty {
                            for vc in versioned {
                                appendCandidateIfSafe(vc, protectedPaths: protectedPaths, to: &result)
                            }
                        } else {
                            appendCandidateIfSafe(child, protectedPaths: protectedPaths, to: &result)
                        }
                    } else {
                        appendCandidateIfSafe(child, protectedPaths: protectedPaths, to: &result)
                    }
                }
            }

            if let topLevel = try? fm.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: nil,
                options: []
            ) {
                for child in topLevel where !special.contains(child.lastPathComponent) {
                    appendCandidateIfSafe(child, protectedPaths: protectedPaths, to: &result)
                }
            }
        }
        return result
    }

    private func appendCandidateIfSafe(
        _ file: URL,
        protectedPaths: Set<String>,
        to list: inout [CacheCandidate]
    ) {
        guard let path = canonicalPath(file) else { return }
        for protectedPath in protectedPaths {
            if path == protectedPath
                || path.hasPrefix(protectedPath + "/")
                || protectedPath.hasPrefix(path + "/") {
                return
            }
        }
        list.append(
            CacheCandidate(
                file: file,
                sizeBytes: directorySize(file),
                lastModified: lastModifiedDeep(file)
            )
        )
    }

    private func directorySize(_ url: URL) -> Int64 {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return 0 }
        if !isDir.boolValue {
            let attrs = try? fm.attributesOfItem(atPath: url.path)
            return max((attrs?[.size] as? NSNumber)?.int64Value ?? 0, 0)
        }
        guard let children = try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil) else {
            return 0
        }
        return children.reduce(Int64(0)) { $0 + directorySize($1) }
    }

    private func lastModifiedDeep(_ url: URL) -> Int64 {
        let fm = FileManager.default
        var own: Int64 = 0
        if let attrs = try? fm.attributesOfItem(atPath: url.path),
           let date = attrs[.modificationDate] as? Date {
            own = Int64(date.timeIntervalSince1970)
        }
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else {
            return own
        }
        guard let children = try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil),
              !children.isEmpty else {
            return own
        }
        let childMax = children.map { lastModifiedDeep($0) }.max() ?? 0
        return max(own, childMax)
    }

    private func deleteSafely(_ url: URL) -> Bool {
        do {
            try FileManager.default.removeItem(at: url)
            return true
        } catch {
            return false
        }
    }

    private func canonicalPath(_ url: URL) -> String? {
        url.standardizedFileURL.resolvingSymlinksInPath().path
    }

    private func isDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }

    private struct CacheCandidate {
        let file: URL
        let sizeBytes: Int64
        let lastModified: Int64
    }
}

public func archiveStableFileName(_ value: String) -> String {
    let digest = ValueHash(value)
    return String(digest.unsignedHash, radix: 16)
}

public struct ValueHash: Equatable, Hashable, Sendable {
    public let unsignedHash: UInt32

    public init(_ value: String) {
        var h: UInt32 = 0
        for byte in value.utf8 {
            h = 31 &* h &+ UInt32(byte)
        }
        self.unsignedHash = h
    }
}

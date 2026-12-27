import Foundation
import SwiftUI

enum FilesystemKind: Hashable {
    case ntfs
    case fat32
    case exfat
    case apfs
    case hfs
    case other(String)

    var displayName: String {
        switch self {
        case .ntfs: return "NTFS"
        case .fat32: return "FAT32"
        case .exfat: return "exFAT"
        case .apfs: return "APFS"
        case .hfs: return "Mac OS Extended"
        case .other(let raw): return raw.isEmpty ? "Unknown" : raw
        }
    }

    var badgeColor: Color {
        switch self {
        case .ntfs: return .orange
        case .fat32: return .blue
        case .exfat: return .teal
        case .apfs: return .purple
        case .hfs: return .indigo
        case .other: return .gray
        }
    }

    var symbolName: String {
        switch self {
        case .ntfs: return "externaldrive.fill.badge.timemachine"
        case .fat32: return "externaldrive.fill"
        case .exfat: return "externaldrive.fill.badge.checkmark"
        default: return "internaldrive.fill"
        }
    }

    var compatibilitySummary: [(platform: String, status: String, supported: Bool)] {
        switch self {
        case .ntfs:
            return [
                ("macOS", "Read-Only native · R/W via FUSE-T", true),
                ("Windows", "Full Read / Write", true),
                ("Android", "Read-Only on most phones", false),
                ("iOS / iPadOS", "Read-Only (Files app)", false),
                ("Samsung TV", "Supported (Movies/Photos)", true)
            ]
        case .fat32:
            return [
                ("macOS", "Full Read / Write (Native)", true),
                ("Windows", "Full Read / Write", true),
                ("Android", "Full Read / Write", true),
                ("iOS / iPadOS", "Full Read / Write", true),
                ("Samsung TV", "Supported (max 4 GB per file)", true)
            ]
        case .exfat:
            return [
                ("macOS", "Full Read / Write (Native)", true),
                ("Windows", "Full Read / Write", true),
                ("Android", "Full Read / Write (modern)", true),
                ("iOS / iPadOS", "Full Read / Write", true),
                ("Samsung TV", "Supported on modern TVs", true)
            ]
        default:
            return [
                ("macOS", "Native", true),
                ("Windows", "Limited", false),
                ("Android", "Limited", false),
                ("iOS / iPadOS", "Varies", false),
                ("Samsung TV", "Not supported", false)
            ]
        }
    }

    static func parse(fsType: String?, personality: String?) -> FilesystemKind {
        let combined = "\(fsType ?? "") \(personality ?? "")".lowercased()
        if combined.contains("ntfs") {
            return .ntfs
        }
        if combined.contains("exfat") {
            return .exfat
        }
        if combined.contains("msdos") || combined.contains("ms-dos") || combined.contains("fat32") || combined.contains("fat16") || combined.contains("fat") {
            return .fat32
        }
        if combined.contains("apfs") {
            return .apfs
        }
        if combined.contains("hfs") {
            return .hfs
        }
        return .other(personality ?? fsType ?? "Unknown")
    }
}

struct ExternalVolume: Identifiable, Hashable {
    var id: String { bsdName }

    let bsdName: String
    let parentWholeDisk: String
    let devicePath: String
    let volumeName: String
    let volumeUUID: String?
    let filesystem: FilesystemKind
    let mountPoint: String?
    let totalBytes: Int64
    let freeBytes: Int64
    let isWritable: Bool
    let isReadOnlyMedia: Bool
    let isEFIOrHidden: Bool
    let protocolName: String?

    var isMounted: Bool {
        guard let mountPoint else { return false }
        return !mountPoint.isEmpty
    }

    var usedBytes: Int64 {
        max(0, totalBytes - freeBytes)
    }

    var usageFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1.0, max(0.0, Double(usedBytes) / Double(totalBytes)))
    }

    var formattedTotal: String {
        ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file)
    }

    var formattedFree: String {
        ByteCountFormatter.string(fromByteCount: freeBytes, countStyle: .file)
    }

    var formattedUsed: String {
        ByteCountFormatter.string(fromByteCount: usedBytes, countStyle: .file)
    }

    var accessLabel: String {
        if !isMounted { return "Unmounted" }
        if isReadOnlyMedia { return "Hardware Read-Only" }
        return isWritable ? "Read / Write" : "Read-Only"
    }

    var accessColor: Color {
        if !isMounted { return .secondary }
        if isReadOnlyMedia { return .gray }
        return isWritable ? .green : .orange
    }
}

enum FuseBackend: Equatable {
    case fuseT
    case macFuse
    case none

    var displayName: String {
        switch self {
        case .fuseT: return "FUSE-T (Kext-less)"
        case .macFuse: return "macFUSE"
        case .none: return "Not Installed"
        }
    }
}

struct DependencyStatus: Equatable {
    let ntfs3gPath: String?
    let fuseBackend: FuseBackend
    let brewPath: String?

    var canMountNTFSReadWrite: Bool {
        ntfs3gPath != nil && fuseBackend != .none
    }

    static let empty = DependencyStatus(ntfs3gPath: nil, fuseBackend: .none, brewPath: nil)
}

enum LogLevel {
    case info
    case success
    case warning
    case error

    var color: Color {
        switch self {
        case .info: return .secondary
        case .success: return .green
        case .warning: return .orange
        case .error: return .red
        }
    }

    var symbol: String {
        switch self {
        case .info: return "info.circle"
        case .success: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .error: return "xmark.octagon.fill"
        }
    }
}

struct ActivityLogEntry: Identifiable {
    let id = UUID()
    let timestamp = Date()
    let level: LogLevel
    let message: String
}

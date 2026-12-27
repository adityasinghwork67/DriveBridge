import AppKit
import Foundation

@MainActor
final class DriveService: ObservableObject {
    @Published var volumes: [ExternalVolume] = []
    @Published var selectedVolumeID: String?
    @Published var dependencies: DependencyStatus = .empty
    @Published var isBusy = false
    @Published var showHiddenPartitions = false
    @Published var showingSetup = false
    @Published var showActivityLog = true
    @Published var activityLog: [ActivityLogEntry] = []

    private var observers: [NSObjectProtocol] = []

    var visibleVolumes: [ExternalVolume] {
        if showHiddenPartitions {
            return volumes
        }
        return volumes.filter { !$0.isEFIOrHidden }
    }

    var selectedVolume: ExternalVolume? {
        if let id = selectedVolumeID, let match = visibleVolumes.first(where: { $0.id == id }) {
            return match
        }
        return visibleVolumes.first
    }

    init() {
        checkDependencies()
        refreshVolumes()
        registerWorkspaceObservers()
    }

    deinit {
        for observer in observers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }

    private func registerWorkspaceObservers() {
        let center = NSWorkspace.shared.notificationCenter
        let names: [Notification.Name] = [
            NSWorkspace.didMountNotification,
            NSWorkspace.didUnmountNotification,
            NSWorkspace.didRenameVolumeNotification
        ]
        for name in names {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.refreshVolumes()
                }
            }
            observers.append(token)
        }
    }

    func log(_ level: LogLevel, _ message: String) {
        let entry = ActivityLogEntry(level: level, message: message)
        activityLog.insert(entry, at: 0)
        if activityLog.count > 100 {
            activityLog.removeLast(activityLog.count - 100)
        }
    }

    func checkDependencies() {
        let fm = FileManager.default
        let ntfsCandidates = [
            "/opt/homebrew/bin/ntfs-3g",
            "/usr/local/bin/ntfs-3g",
            "/opt/homebrew/sbin/ntfs-3g",
            "/usr/local/sbin/ntfs-3g"
        ]
        let ntfsPath = ntfsCandidates.first { fm.isExecutableFile(atPath: $0) }

        let fuseTPaths = [
            "/Library/Application Support/fuse-t",
            "/opt/homebrew/lib/libfuse-t.dylib",
            "/usr/local/lib/libfuse-t.dylib",
            "/usr/local/include/fuse"
        ]
        let macFusePaths = [
            "/Library/Filesystems/macfuse.fs",
            "/Library/Filesystems/osxfuse.fs"
        ]

        let fuseBackend: FuseBackend
        if macFusePaths.contains(where: { fm.fileExists(atPath: $0) }) {
            fuseBackend = .macFuse
        } else if fuseTPaths.contains(where: { fm.fileExists(atPath: $0) }) {
            fuseBackend = .fuseT
        } else {
            fuseBackend = .none
        }

        let brewCandidates = ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"]
        let brewPath = brewCandidates.first { fm.isExecutableFile(atPath: $0) }

        dependencies = DependencyStatus(
            ntfs3gPath: ntfsPath,
            fuseBackend: fuseBackend,
            brewPath: brewPath
        )
    }

    func refreshVolumes() {
        Task.detached(priority: .userInitiated) {
            let discovered = Self.scanExternalVolumes()
            await MainActor.run {
                let previousSelection = self.selectedVolumeID
                self.volumes = discovered
                if let prev = previousSelection, self.visibleVolumes.contains(where: { $0.id == prev }) {
                    self.selectedVolumeID = prev
                } else {
                    self.selectedVolumeID = self.visibleVolumes.first?.id
                }
            }
        }
    }

    func openInFinder(_ volume: ExternalVolume) {
        guard let mountPoint = volume.mountPoint, !mountPoint.isEmpty else {
            log(.warning, "\(volume.volumeName) is not mounted yet.")
            return
        }
        NSWorkspace.shared.open(URL(fileURLWithPath: mountPoint))
        log(.info, "Opened \(volume.volumeName) in Finder.")
    }

    func mountReadOnly(_ volume: ExternalVolume) {
        guard !isBusy else { return }
        isBusy = true
        let device = volume.devicePath
        let name = volume.volumeName
        let kind = volume.filesystem

        Task.detached(priority: .userInitiated) {
            let result = Self.runProcess("/usr/sbin/diskutil", arguments: ["mount", device])
            await MainActor.run {
                self.isBusy = false
                if result.status == 0 {
                    let mode = (kind == .ntfs) ? "Read-Only" : "Read/Write (Native)"
                    self.log(.success, "Mounted \(name) as \(mode).")
                } else {
                    self.log(.error, "Failed to mount \(name): \(Self.compactError(result.stderr, result.stdout))")
                }
                self.refreshVolumes()
            }
        }
    }

    func mountNTFSReadWrite(_ volume: ExternalVolume, readOnly: Bool = false) {
        guard !isBusy else { return }
        checkDependencies()

        guard let ntfs3g = dependencies.ntfs3gPath, dependencies.fuseBackend != .none else {
            log(.warning, "Install macFUSE and ntfs-3g-mac first to mount NTFS drives.")
            return
        }

        isBusy = true
        let device = volume.devicePath
        let name = volume.volumeName
        let wasMounted = volume.isMounted
        let backend = dependencies.fuseBackend

        let safeBaseName = Self.sanitizeVolumeName(name.isEmpty ? volume.bsdName : name)
        let mountDir = "/Volumes/\(safeBaseName)"

        Task.detached(priority: .userInitiated) {
            if wasMounted {
                let unmountRes = Self.runProcess("/usr/sbin/diskutil", arguments: ["unmount", device])
                if unmountRes.status != 0 {
                    await MainActor.run {
                        self.isBusy = false
                        self.log(.error, "Could not unmount \(name) before remounting: \(Self.compactError(unmountRes.stderr, unmountRes.stdout))")
                        self.refreshVolumes()
                    }
                    return
                }
            }

            // Build safe ntfs-3g options WITHOUT remove_hiberfile so Windows hibernated data stays protected.
            var options = "local,allow_other,auto_xattr,auto_cache,volname=\(safeBaseName)"
            if readOnly {
                options = "ro," + options
            }

            let quotedMount = Self.shellQuote(mountDir)
            let quotedDevice = Self.shellQuote(device)
            let quotedNtfs = Self.shellQuote(ntfs3g)
            let quotedOpts = Self.shellQuote(options)

            let shellCommand = "/bin/mkdir -p \(quotedMount) && \(quotedNtfs) \(quotedDevice) \(quotedMount) -o \(quotedOpts)"
            let adminResult = Self.runAdminShellCommand(shellCommand)

            await MainActor.run {
                self.isBusy = false
                if adminResult.status == 0 {
                    let modeLabel = readOnly ? "Read-Only" : "Read/Write"
                    self.log(.success, "Mounted \(name) in NTFS \(modeLabel) mode via \(backend.displayName).")
                } else {
                    let message = Self.compactError(adminResult.stderr, adminResult.stdout)
                    if message.localizedCaseInsensitiveContains("User canceled") || message.contains("-128") {
                        self.log(.info, "Administrator prompt canceled for \(name).")
                    } else if message.localizedCaseInsensitiveContains("hibernated") || message.localizedCaseInsensitiveContains("unsafe state") || message.localizedCaseInsensitiveContains("Metadata kept in Windows cache") {
                        self.log(.warning, "\(name) is hibernated/locked by Windows Fast Startup. To keep your files safe, fully shut down Windows or run 'chkdsk /f' on Windows, or mount Read-Only here.")
                    } else {
                        self.log(.error, "NTFS mount failed for \(name): \(message)")
                    }
                    if !readOnly {
                        // Restore native read-only mount if unmount succeeded but R/W failed.
                        _ = Self.runProcess("/usr/sbin/diskutil", arguments: ["mount", device])
                    }
                }
                self.refreshVolumes()
            }
        }
    }

    func unmount(_ volume: ExternalVolume) {
        guard !isBusy else { return }
        isBusy = true
        let device = volume.devicePath
        let name = volume.volumeName
        let mountPoint = volume.mountPoint

        Task.detached(priority: .userInitiated) {
            var result = Self.runProcess("/usr/sbin/diskutil", arguments: ["unmount", device])
            if result.status != 0, let mp = mountPoint, !mp.isEmpty {
                // Fallback for FUSE-T / ntfs-3g mounts that require elevated umount
                let cmd = "/sbin/umount \(Self.shellQuote(mp))"
                result = Self.runAdminShellCommand(cmd)
            }

            let finalResult = result
            await MainActor.run {
                self.isBusy = false
                if finalResult.status == 0 {
                    self.log(.success, "Unmounted \(name) safely.")
                } else {
                    let msg = Self.compactError(finalResult.stderr, finalResult.stdout)
                    self.log(.error, "Could not unmount \(name): \(msg)")
                }
                self.refreshVolumes()
            }
        }
    }

    func eject(_ volume: ExternalVolume) {
        guard !isBusy else { return }
        isBusy = true
        let wholeDisk = "/dev/\(volume.parentWholeDisk)"
        let name = volume.volumeName
        let mountPoint = volume.mountPoint

        Task.detached(priority: .userInitiated) {
            var ejectResult = Self.runProcess("/usr/sbin/diskutil", arguments: ["eject", wholeDisk])
            if ejectResult.status != 0, let mp = mountPoint, !mp.isEmpty {
                let umountAdmin = Self.runAdminShellCommand("/sbin/umount \(Self.shellQuote(mp))")
                if umountAdmin.status == 0 {
                    ejectResult = Self.runProcess("/usr/sbin/diskutil", arguments: ["eject", wholeDisk])
                }
            }

            let finalEjectResult = ejectResult
            await MainActor.run {
                self.isBusy = false
                if finalEjectResult.status == 0 {
                    self.log(.success, "Safely ejected \(name). You can unplug it now.")
                } else {
                    let msg = Self.compactError(finalEjectResult.stderr, finalEjectResult.stdout)
                    self.log(.error, "Could not eject \(name): \(msg)")
                }
                self.refreshVolumes()
            }
        }
    }

    func verifyVolume(_ volume: ExternalVolume) {
        guard !isBusy else { return }
        isBusy = true
        let device = volume.devicePath
        let name = volume.volumeName

        Task.detached(priority: .userInitiated) {
            let result = Self.runProcess("/usr/sbin/diskutil", arguments: ["verifyVolume", device])
            await MainActor.run {
                self.isBusy = false
                if result.status == 0 {
                    self.log(.success, "Verified \(name) — no errors reported.")
                } else {
                    self.log(.warning, "Verify \(name): \(Self.compactError(result.stderr, result.stdout))")
                }
            }
        }
    }

    func copyToClipboard(_ text: String, label: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        log(.info, "Copied \(label) to clipboard.")
    }

    // MARK: - Non-UI Static Helpers

    private nonisolated static func scanExternalVolumes() -> [ExternalVolume] {
        let listRes = runProcessData("/usr/sbin/diskutil", arguments: ["list", "-plist", "external"])
        guard listRes.status == 0,
              let plist = try? PropertyListSerialization.propertyList(from: listRes.stdout, format: nil) as? [String: Any],
              let allDisks = plist["AllDisksAndPartitions"] as? [[String: Any]] else {
            return []
        }

        var found: [ExternalVolume] = []

        for diskEntry in allDisks {
            let wholeDiskName = (diskEntry["DeviceIdentifier"] as? String) ?? ""
            var partitionNames: [String] = []

            if let partitions = diskEntry["Partitions"] as? [[String: Any]] {
                for p in partitions {
                    if let devID = p["DeviceIdentifier"] as? String {
                        partitionNames.append(devID)
                    }
                }
            }
            if let apfsVolumes = diskEntry["APFSVolumes"] as? [[String: Any]] {
                for v in apfsVolumes {
                    if let devID = v["DeviceIdentifier"] as? String {
                        partitionNames.append(devID)
                    }
                }
            }

            // Superfloppy / unpartitioned USB drives formatted directly as FAT32/exFAT/NTFS
            if partitionNames.isEmpty, !wholeDiskName.isEmpty {
                partitionNames.append(wholeDiskName)
            }

            for bsd in partitionNames {
                guard let info = diskInfo(for: bsd) else { continue }
                let fsType = info["FilesystemType"] as? String
                let fsPersonality = info["FilesystemUserVisibleName"] as? String ?? info["VolumeAllocationBlockSize"] != nil ? info["FilesystemName"] as? String : nil
                let content = (info["Content"] as? String) ?? ""

                // Skip pure partition-map headers; keep unmounted external data partitions visible
                // so mislabeled NTFS drives (e.g., wrong Apple_APFS GPT label) can still be mounted.
                if fsType == nil && (content.contains("partition_scheme") || content.contains("GUID_partition")) {
                    continue
                }

                let rawPersonality = (info["FilesystemUserVisibleName"] as? String)
                    ?? (info["FilesystemName"] as? String)
                    ?? (fsType == nil && content == "Apple_APFS" ? "Unrecognized (Try NTFS)" : fsPersonality)
                let kind = FilesystemKind.parse(fsType: fsType, personality: rawPersonality)
                let volumeName = (info["VolumeName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let displayName = (volumeName?.isEmpty == false) ? volumeName! : bsd
                let mountPoint = (info["MountPoint"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let parentWhole = (info["ParentWholeDisk"] as? String) ?? wholeDiskName
                let totalSize = (info["TotalSize"] as? NSNumber)?.int64Value ?? (info["Size"] as? NSNumber)?.int64Value ?? 0
                let freeSize = (info["FreeSpace"] as? NSNumber)?.int64Value ?? 0
                let writableVolume = (info["WritableVolume"] as? Bool) ?? false
                let writableMedia = (info["WritableMedia"] as? Bool) ?? true
                let protocolName = info["BusProtocol"] as? String
                let uuid = info["VolumeUUID"] as? String

                let isEFI = content.uppercased() == "EFI"
                    || displayName.uppercased() == "EFI"
                    || (info["Internal"] as? Bool) == true

                let finalFree: Int64
                let finalTotal: Int64
                var finalWritable = writableVolume

                if let mp = mountPoint, !mp.isEmpty {
                    let url = URL(fileURLWithPath: mp)
                    if let values = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityKey, .volumeIsReadOnlyKey]) {
                        finalTotal = Int64(values.volumeTotalCapacity ?? Int(totalSize))
                        finalFree = Int64(values.volumeAvailableCapacity ?? Int(freeSize))
                        if let readOnly = values.volumeIsReadOnly {
                            finalWritable = !readOnly
                        }
                    } else {
                        finalTotal = totalSize
                        finalFree = freeSize
                    }
                } else {
                    finalTotal = totalSize
                    finalFree = freeSize
                }

                let volume = ExternalVolume(
                    bsdName: bsd,
                    parentWholeDisk: parentWhole,
                    devicePath: "/dev/\(bsd)",
                    volumeName: displayName,
                    volumeUUID: uuid,
                    filesystem: kind,
                    mountPoint: (mountPoint?.isEmpty == false) ? mountPoint : nil,
                    totalBytes: finalTotal,
                    freeBytes: finalFree,
                    isWritable: finalWritable,
                    isReadOnlyMedia: !writableMedia,
                    isEFIOrHidden: isEFI,
                    protocolName: protocolName
                )
                found.append(volume)
            }
        }

        return found
    }

    private nonisolated static func diskInfo(for bsdName: String) -> [String: Any]? {
        let res = runProcessData("/usr/sbin/diskutil", arguments: ["info", "-plist", bsdName])
        guard res.status == 0 else { return nil }
        return try? PropertyListSerialization.propertyList(from: res.stdout, format: nil) as? [String: Any]
    }

    private nonisolated static func runProcess(_ path: String, arguments: [String]) -> (status: Int32, stdout: String, stderr: String) {
        let res = runProcessData(path, arguments: arguments)
        let out = String(data: res.stdout, encoding: .utf8) ?? ""
        let err = String(data: res.stderr, encoding: .utf8) ?? ""
        return (res.status, out, err)
    }

    private nonisolated static func runProcessData(_ path: String, arguments: [String]) -> (status: Int32, stdout: Data, stderr: Data) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return (-1, Data(), Data(error.localizedDescription.utf8))
        }

        let outData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
        return (process.terminationStatus, outData, errData)
    }

    private nonisolated static func runAdminShellCommand(_ shellCommand: String) -> (status: Int32, stdout: String, stderr: String) {
        let escapedForAppleScript = shellCommand
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let script = "do shell script \"\(escapedForAppleScript)\" with administrator privileges"
        return runProcess("/usr/bin/osascript", arguments: ["-e", script])
    }

    private nonisolated static func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private nonisolated static func sanitizeVolumeName(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let cleaned = raw.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
        let result = String(cleaned).trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        return result.isEmpty ? "NTFS_Drive" : result
    }

    private nonisolated static func compactError(_ stderr: String, _ stdout: String) -> String {
        let raw = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        if !raw.isEmpty { return raw }
        let out = stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        return out.isEmpty ? "Unknown error" : out
    }
}

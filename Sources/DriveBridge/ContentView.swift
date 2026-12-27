import SwiftUI

struct ContentView: View {
    @ObservedObject var service: DriveService

    var body: some View {
        VStack(spacing: 0) {
            topStatusBar
            Divider()

            HSplitView {
                sidebarView
                    .frame(minWidth: 260, idealWidth: 290, maxWidth: 360)

                detailView
                    .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
            }

            if service.showActivityLog {
                Divider()
                activityLogBar
            }
        }
        .frame(minWidth: 740, minHeight: 500)
        .sheet(isPresented: $service.showingSetup) {
            SetupSheet(service: service)
        }
        .toolbar {
            ToolbarItemGroup(placement: .automatic) {
                Button {
                    service.refreshVolumes()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .help("Rescan connected external drives")

                Toggle(isOn: $service.showHiddenPartitions) {
                    Label("Hidden", systemImage: "eye")
                }
                .help("Show EFI and hidden partitions")

                Button {
                    service.showActivityLog.toggle()
                } label: {
                    Label("Log", systemImage: "list.bullet.rectangle")
                }
                .help("Toggle activity log")

                Button {
                    service.showingSetup = true
                } label: {
                    Label("NTFS Setup", systemImage: "wrench.and.screwdriver")
                }
                .help("Configure FUSE-T & ntfs-3g")
            }
        }
    }

    private var topStatusBar: some View {
        HStack(spacing: 12) {
            Label("FAT32 / exFAT: Native R/W Ready", systemImage: "checkmark.seal.fill")
                .font(.caption.weight(.semibold))
                .foregroundColor(.green)

            Divider()
                .frame(height: 14)

            if service.dependencies.canMountNTFSReadWrite {
                Label("NTFS Write: Ready (\(service.dependencies.fuseBackend.displayName))", systemImage: "checkmark.circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.green)
            } else {
                Label("NTFS Write: Setup Needed (Read-Only works natively)", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.orange)

                Button("Setup Guide") {
                    service.showingSetup = true
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }

            Spacer()

            if service.isBusy {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var sidebarView: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("External Drives")
                    .font(.headline)
                Spacer()
                Text("\(service.visibleVolumes.count)")
                    .font(.caption.monospacedDigit())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.secondary.opacity(0.15))
                    .cornerRadius(6)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider()

            if service.visibleVolumes.isEmpty {
                VStack(spacing: 12) {
                    Spacer()
                    Image(systemName: "externaldrive.badge.questionmark")
                        .font(.system(size: 36))
                        .foregroundColor(.secondary)
                    Text("No External Drives")
                        .font(.headline)
                    Text("Plug in a USB pen drive, SD card, or external SSD formatted as NTFS, FAT32, or exFAT.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)
                    Button("Rescan Drives") {
                        service.refreshVolumes()
                    }
                    .controlSize(.small)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                List(service.visibleVolumes, selection: $service.selectedVolumeID) { volume in
                    VolumeRowView(volume: volume)
                        .tag(volume.id)
                }
                .listStyle(.sidebar)
            }
        }
    }

    private var detailView: some View {
        Group {
            if let volume = service.selectedVolume {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        volumeHeader(volume)
                        capacityCard(volume)
                        actionsCard(volume)
                        compatibilityCard(volume)
                        safetyNoteCard(volume)
                    }
                    .padding(24)
                }
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "internaldrive")
                        .font(.system(size: 44))
                        .foregroundColor(.secondary.opacity(0.6))
                    Text("Select a Drive")
                        .font(.title3.weight(.semibold))
                    Text("DriveBridge never formats or deletes your files. Plug in a pen drive to safely read, write, verify, or eject it.")
                        .font(.callout)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 360)
                }
            }
        }
    }

    private func volumeHeader(_ volume: ExternalVolume) -> some View {
        HStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 14)
                    .fill(volume.filesystem.badgeColor.opacity(0.15))
                    .frame(width: 58, height: 58)
                Image(systemName: volume.filesystem.symbolName)
                    .font(.system(size: 26))
                    .foregroundColor(volume.filesystem.badgeColor)
            }

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(volume.volumeName)
                        .font(.title2.bold())
                    Text(volume.filesystem.displayName)
                        .font(.caption.bold())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(volume.filesystem.badgeColor.opacity(0.2))
                        .foregroundColor(volume.filesystem.badgeColor)
                        .cornerRadius(6)
                }

                HStack(spacing: 10) {
                    Label(volume.accessLabel, systemImage: volume.isWritable ? "pencil.circle.fill" : "lock.fill")
                        .font(.callout.weight(.medium))
                        .foregroundColor(volume.accessColor)

                    Text("•")
                        .foregroundColor(.secondary)

                    Text(volume.devicePath)
                        .font(.caption.monospaced())
                        .foregroundColor(.secondary)

                    if let proto = volume.protocolName {
                        Text("• \(proto)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }

            Spacer()
        }
    }

    private func capacityCard(_ volume: ExternalVolume) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Storage")
                    .font(.headline)
                Spacer()
                if volume.totalBytes > 0 {
                    Text("\(volume.formattedFree) free of \(volume.formattedTotal)")
                        .font(.callout.monospacedDigit())
                        .foregroundColor(.secondary)
                } else {
                    Text("Mount to inspect capacity")
                        .font(.callout)
                        .foregroundColor(.secondary)
                }
            }

            if volume.totalBytes > 0 {
                ProgressView(value: volume.usageFraction)
                    .tint(volume.filesystem.badgeColor)

                HStack {
                    Text("Used: \(volume.formattedUsed)")
                    Spacer()
                    Text("Mount: \(volume.mountPoint ?? "Not mounted")")
                        .font(.caption.monospaced())
                }
                .font(.caption)
                .foregroundColor(.secondary)
            }
        }
        .padding(16)
        .background(Color(nsColor: .controlBackgroundColor))
        .cornerRadius(12)
    }

    private func actionsCard(_ volume: ExternalVolume) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Actions")
                .font(.headline)

            HStack(spacing: 10) {
                Button {
                    service.openInFinder(volume)
                } label: {
                    Label("Open in Finder", systemImage: "folder.fill")
                }
                .buttonStyle(.borderedProminent)
                .disabled(!volume.isMounted || service.isBusy)

                if volume.filesystem == .ntfs {
                    if !volume.isWritable || !volume.isMounted {
                        Button {
                            if service.dependencies.canMountNTFSReadWrite {
                                service.mountNTFSReadWrite(volume)
                            } else {
                                service.showingSetup = true
                            }
                        } label: {
                            Label(
                                service.dependencies.canMountNTFSReadWrite ? "Mount Read / Write" : "Enable NTFS Write…",
                                systemImage: "pencil.and.outline"
                            )
                        }
                        .disabled(service.isBusy || volume.isReadOnlyMedia)
                    }

                    if !volume.isMounted || volume.isWritable {
                        Button {
                            service.mountReadOnly(volume)
                        } label: {
                            Label("Mount Read-Only", systemImage: "lock")
                        }
                        .disabled(service.isBusy)
                    }
                } else if !volume.isMounted, case .other = volume.filesystem {
                    Button {
                        if service.dependencies.canMountNTFSReadWrite {
                            service.mountNTFSReadWrite(volume, readOnly: true)
                        } else {
                            service.showingSetup = true
                        }
                    } label: {
                        Label("Try NTFS (Read-Only)", systemImage: "lock.open")
                    }
                    .disabled(service.isBusy)

                    Button {
                        if service.dependencies.canMountNTFSReadWrite {
                            service.mountNTFSReadWrite(volume, readOnly: false)
                        } else {
                            service.showingSetup = true
                        }
                    } label: {
                        Label("Try NTFS (Read / Write)", systemImage: "pencil.and.outline")
                    }
                    .disabled(service.isBusy || volume.isReadOnlyMedia)
                } else {
                    if !volume.isMounted {
                        Button {
                            service.mountReadOnly(volume)
                        } label: {
                            Label("Mount Read / Write", systemImage: "externaldrive.connected.to.line.below")
                        }
                        .disabled(service.isBusy)
                    }

                    Button {
                        service.verifyVolume(volume)
                    } label: {
                        Label("Verify (Safe)", systemImage: "checkmark.shield")
                    }
                    .disabled(service.isBusy)
                }
            }

            Divider()

            HStack(spacing: 10) {
                Button {
                    service.unmount(volume)
                } label: {
                    Label("Unmount", systemImage: "eject")
                }
                .disabled(!volume.isMounted || service.isBusy)

                Button(role: .destructive) {
                    service.eject(volume)
                } label: {
                    Label("Safely Eject Drive", systemImage: "eject.fill")
                }
                .disabled(service.isBusy)

                Spacer()

                Text("Always eject before unplugging for TV / Phone")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .padding(16)
        .background(Color(nsColor: .controlBackgroundColor))
        .cornerRadius(12)
    }

    private func compatibilityCard(_ volume: ExternalVolume) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(volume.filesystem.displayName) Device Compatibility")
                .font(.headline)

            ForEach(volume.filesystem.compatibilitySummary, id: \.platform) { item in
                HStack {
                    Image(systemName: item.supported ? "checkmark.circle.fill" : "info.circle.fill")
                        .foregroundColor(item.supported ? .green : .orange)
                    Text(item.platform)
                        .fontWeight(.medium)
                        .frame(width: 110, alignment: .leading)
                    Text(item.status)
                        .font(.callout)
                        .foregroundColor(.secondary)
                    Spacer()
                }
            }
        }
        .padding(16)
        .background(Color(nsColor: .controlBackgroundColor))
        .cornerRadius(12)
    }

    private func safetyNoteCard(_ volume: ExternalVolume) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "shield.lefthalf.filled")
                .foregroundColor(.green)
                .font(.title3)
            VStack(alignment: .leading, spacing: 4) {
                Text("Non-Destructive Guarantee")
                    .font(.subheadline.weight(.semibold))
                if volume.filesystem == .ntfs {
                    Text("DriveBridge never formats or erases your drives. It also refuses to force-clear Windows Fast Startup / hibernation locks so your photos and videos stay safe.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                } else {
                    Text("DriveBridge never formats or erases your drives. \(volume.filesystem.displayName) already supports full native read/write in macOS Finder.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            Spacer()
        }
        .padding(14)
        .background(Color.green.opacity(0.08))
        .cornerRadius(10)
    }

    private var activityLogBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Activity Log")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.secondary)
                Spacer()
                if !service.activityLog.isEmpty {
                    Button("Clear") {
                        service.activityLog.removeAll()
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                }
            }

            if service.activityLog.isEmpty {
                Text("No actions yet.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(service.activityLog.prefix(20)) { entry in
                            HStack(spacing: 6) {
                                Image(systemName: entry.level.symbol)
                                    .foregroundColor(entry.level.color)
                                    .font(.caption2)
                                Text(entry.timestamp, style: .time)
                                    .font(.caption2.monospacedDigit())
                                    .foregroundColor(.secondary)
                                Text(entry.message)
                                    .font(.caption)
                                    .lineLimit(2)
                                Spacer()
                            }
                        }
                    }
                }
                .frame(maxHeight: 88)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color(nsColor: .controlBackgroundColor))
    }
}

struct VolumeRowView: View {
    let volume: ExternalVolume

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: volume.filesystem.symbolName)
                .font(.title3)
                .foregroundColor(volume.filesystem.badgeColor)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(volume.volumeName)
                        .font(.body.weight(.medium))
                        .lineLimit(1)
                    Spacer()
                    Text(volume.filesystem.displayName)
                        .font(.caption2.bold())
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(volume.filesystem.badgeColor.opacity(0.18))
                        .foregroundColor(volume.filesystem.badgeColor)
                        .cornerRadius(4)
                }

                HStack {
                    Text(volume.accessLabel)
                        .font(.caption2)
                        .foregroundColor(volume.accessColor)
                    Spacer()
                    if volume.totalBytes > 0 {
                        Text(volume.formattedTotal)
                            .font(.caption2.monospacedDigit())
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }
}

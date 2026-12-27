import SwiftUI

struct SetupSheet: View {
    @ObservedObject var service: DriveService
    @Environment(\.dismiss) private var dismiss

    private let installFuseTCmd = "brew install --cask macfuse"
    private let installNtfs3gCmd = "brew trust --formula gromgit/fuse/ntfs-3g-mac && brew install gromgit/fuse/ntfs-3g-mac"

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("NTFS Read / Write Setup")
                        .font(.title2.bold())
                    Text("FAT32 & exFAT already work natively on macOS. Install FUSE-T + ntfs-3g to write to NTFS drives without lowering Apple Silicon security.")
                        .font(.callout)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            Divider()

            VStack(alignment: .leading, spacing: 12) {
                statusRow(
                    title: "Homebrew",
                    installed: service.dependencies.brewPath != nil,
                    detail: service.dependencies.brewPath ?? "Not found"
                )
                statusRow(
                    title: "FUSE Backend (FUSE-T / macFUSE)",
                    installed: service.dependencies.fuseBackend != .none,
                    detail: service.dependencies.fuseBackend.displayName
                )
                statusRow(
                    title: "ntfs-3g Driver",
                    installed: service.dependencies.ntfs3gPath != nil,
                    detail: service.dependencies.ntfs3gPath ?? "Not installed"
                )
            }
            .padding(12)
            .background(Color(nsColor: .controlBackgroundColor))
            .cornerRadius(10)

            VStack(alignment: .leading, spacing: 10) {
                Text("Run these commands in Terminal:")
                    .font(.headline)

                commandBox(
                    step: "1. Install macFUSE (required by ntfs-3g-mac)",
                    command: installFuseTCmd
                )
                commandBox(
                    step: "2. Install ntfs-3g-mac",
                    command: installNtfs3gCmd
                )
            }

            HStack(spacing: 8) {
                Image(systemName: "shield.checkmark.fill")
                    .foregroundColor(.green)
                Text("Safe for your files: Setup only installs drivers on your Mac. DriveBridge never formats, erases, or modifies data on your drives.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            HStack {
                Button {
                    service.checkDependencies()
                    service.log(.info, "Checked NTFS dependency status.")
                } label: {
                    Label("Re-check Status", systemImage: "arrow.clockwise")
                }

                Spacer()

                if service.dependencies.canMountNTFSReadWrite {
                    Label("Ready for NTFS Write!", systemImage: "checkmark.circle.fill")
                        .foregroundColor(.green)
                        .font(.callout.weight(.semibold))
                }
            }
        }
        .padding(24)
        .frame(width: 560)
    }

    private func statusRow(title: String, installed: Bool, detail: String) -> some View {
        HStack {
            Image(systemName: installed ? "checkmark.circle.fill" : "circle.dashed")
                .foregroundColor(installed ? .green : .orange)
            Text(title)
                .fontWeight(.medium)
            Spacer()
            Text(detail)
                .font(.caption.monospaced())
                .foregroundColor(.secondary)
        }
    }

    private func commandBox(step: String, command: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(step)
                .font(.subheadline.weight(.medium))
            HStack {
                Text(command)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(.vertical, 6)
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(nsColor: .textBackgroundColor))
                    .cornerRadius(6)

                Button {
                    service.copyToClipboard(command, label: "install command")
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .help("Copy command")
            }
        }
    }
}

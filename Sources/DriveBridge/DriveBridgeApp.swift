import SwiftUI

@main
struct DriveBridgeApp: App {
    @StateObject private var service = DriveService()

    var body: some Scene {
        WindowGroup("DriveBridge — NTFS & FAT32 Manager") {
            ContentView(service: service)
        }
        .defaultSize(width: 820, height: 560)

        MenuBarExtra("DriveBridge", systemImage: "externaldrive.fill") {
            if service.visibleVolumes.isEmpty {
                Text("No External Drives Connected")
            } else {
                ForEach(service.visibleVolumes) { volume in
                    Menu("\(volume.volumeName) (\(volume.filesystem.displayName))") {
                        Text(volume.accessLabel)
                        Divider()
                        if volume.isMounted {
                            Button("Open in Finder") {
                                service.openInFinder(volume)
                            }
                        }
                        if volume.filesystem == .ntfs && service.dependencies.canMountNTFSReadWrite && !volume.isWritable {
                            Button("Mount Read / Write") {
                                service.mountNTFSReadWrite(volume)
                            }
                        }
                        Button("Safely Eject") {
                            service.eject(volume)
                        }
                    }
                }
            }

            Divider()

            Button("Rescan Drives") {
                service.refreshVolumes()
            }

            Button("Quit DriveBridge") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q")
        }
    }
}

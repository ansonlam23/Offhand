import OffhandCore
import SwiftUI

/// Polls the trust flag, since macOS doesn't tell us when the user flips the switch.
@MainActor
final class PermissionWatcher: ObservableObject {
    @Published private(set) var granted = AXPermission.isGranted
    private var timer: Timer?
    var onGranted: () -> Void = {}

    func start() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.check()
            }
        }
    }

    private func check() {
        if AXPermission.isGranted && !granted {
            granted = true
            timer?.invalidate()
            onGranted()
        }
    }
}

struct PermissionView: View {
    @ObservedObject var watcher: PermissionWatcher

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Offhand needs Accessibility access")
                .font(.title3.weight(.semibold))
            Text("It presses buttons and fills in text fields in other apps through the Accessibility API. It never moves your mouse or clicks for real.")
                .fixedSize(horizontal: false, vertical: true)
            Text("Turn on Offhand under System Settings › Privacy & Security › Accessibility. This window notices on its own once you do.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Button("Open System Settings") {
                    AXPermission.request()
                }
                .keyboardShortcut(.defaultAction)
                Spacer()
                if watcher.granted {
                    Label("Access granted", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
                    ProgressView().controlSize(.small)
                    Text("Waiting…").foregroundStyle(.secondary)
                }
            }
        }
        .padding(22)
        .frame(width: 440)
    }
}

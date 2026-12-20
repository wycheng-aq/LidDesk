import AppIntents
import AppKit
import SwiftUI
import WidgetKit
import os

private let log = Logger(subsystem: "io.github.wycheng-aq.LidDesk.Widget", category: "control")
private let hostID = "io.github.wycheng-aq.LidDesk"

private enum ControlError: LocalizedError {
    case unavailable
    var errorDescription: String? { String(localized: "请打开 LidDesk 检查会话状态。") }
}

struct ChangeLidDesk: SetValueIntent {
    static let title: LocalizedStringResource = "LidDesk"
    static let isDiscoverable = false
    @Parameter(title: "Enabled") var value: Bool

    // Post an explicit target, never an unqualified toggle. macOS ignores
    // launch arguments from sandboxed extensions. Retry the same UUID during
    // cold launch. The app deduplicates and checks the originating executable.
    @MainActor
    func perform() async throws -> some IntentResult {
        let host = Bundle.main.bundleURL.deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        guard host.pathExtension == "app", Bundle.main.bundleIdentifier == hostID + ".Widget" else {
            throw ControlError.unavailable
        }
        if !NSRunningApplication.runningApplications(withBundleIdentifier: hostID)
            .contains(where: { $0.bundleURL?.path == host.path && !$0.isTerminated }) {
            if !value && !LDControlIsOn() { return .result() }
            log.notice("Launching host application")
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = false
            let app = try await NSWorkspace.shared.openApplication(at: host, configuration: configuration)
            guard app.bundleIdentifier == hostID, app.bundleURL?.path == host.path else {
                throw ControlError.unavailable
            }
        }
        log.notice("Requesting state: \(value, privacy: .public)")
        let ticket = "\(getpid())/\(value ? 1 : 0)/\(UUID().uuidString)/\(Int(Date().timeIntervalSince1970))"
        for attempt in 0..<30 {
            if attempt < 15 && attempt % 2 == 0 {
                DistributedNotificationCenter.default().postNotificationName(
                    Notification.Name("io.github.wycheng-aq.LidDesk.control.set"), object: ticket,
                    userInfo: nil, deliverImmediately: true)
            }
            try await Task.sleep(for: .milliseconds(100))
            if LDControlIsOn() == value {
                log.notice("Confirmed session state: \(value, privacy: .public)")
                return .result()
            }
        }
        log.error("Session change could not be confirmed")
        return .result()
    }
}

struct LidDeskValue: ControlValueProvider {
    let previewValue = false
    func currentValue() async throws -> Bool {
        let on = LDControlIsOn()
        log.notice("Providing live session state: \(on, privacy: .public)")
        // Receipt only. This channel cannot start or stop a session.
        let stamp = clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)
        DistributedNotificationCenter.default().postNotificationName(
            Notification.Name("io.github.wycheng-aq.LidDesk.control.read"), object: "\(on ? 1 : 0)/\(stamp)",
            userInfo: nil, deliverImmediately: true)
        return on
    }
}

struct LidDeskControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "io.github.wycheng-aq.LidDesk.session", provider: LidDeskValue()) { active in
            ControlWidgetToggle("LidDesk", isOn: active, action: ChangeLidDesk()) { enabled in
                Label {
                    Text(enabled ? LocalizedStringKey("On") : LocalizedStringKey("Off"))
                } icon: {
                    Image(systemName: enabled ? "sun.horizon.fill" : "sun.horizon")
                }
            }
            .tint(.orange)
        }
        .displayName("LidDesk")
        .description("持续开启，可多次合盖。开盖锁屏，解锁后自动恢复。")
    }
}

@main struct LidDeskControls: WidgetBundle {
    var body: some Widget { LidDeskControl() }
}

import WidgetKit

// On session state transitions. WidgetKit is kept off the main watchdog loop.
@_cdecl("LDReloadControl")
public func reloadLidDesk() {
    Task.detached {
        ControlCenter.shared.reloadControls(ofKind: "io.github.wycheng-aq.LidDesk.session")
    }
}

// A lock transition may leave a cached value even after a kind-specific reload.
@_cdecl("LDRefreshControls")
public func refreshLidDesk() {
    Task.detached {
        ControlCenter.shared.reloadAllControls()
    }
}

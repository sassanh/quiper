import AppKit
import Foundation
import GhosttyKit
import UniformTypeIdentifiers

/// Last reported Ghostty search totals for one terminal surface. `selected`
/// is the raw zero-based index Ghostty reports; UI displays `selected + 1`.
nonisolated struct TerminalSearchState: Equatable, Sendable {
    var total: UInt?
    var selected: UInt?

    init(total: UInt? = nil, selected: UInt? = nil) {
        self.total = total
        self.selected = selected
    }

    /// Ghostty reports absent counts and selections as negative sentinels.
    static func nonnegative(_ value: Int) -> UInt? {
        value >= 0 ? UInt(value) : nil
    }
}

/// Owns the single in-process libghostty app and one terminal surface per
/// session-owned terminal popup window. Surfaces are created on demand for a
/// live owning session and destroyed when their popup window closes.
@MainActor
final class EngineTerminalManager {
    static let shared = EngineTerminalManager()

    private struct ClipboardContent {
        let mime: String
        let data: Data
    }

    private final class PendingClipboardRequest {
        let tabIdentifier: TabIdentifier
        private var completion: ((Bool, Bool) -> Void)?

        init(tabIdentifier: TabIdentifier, completion: @escaping (Bool, Bool) -> Void) {
            self.tabIdentifier = tabIdentifier
            self.completion = completion
        }

        func finish(confirmed: Bool, remember: Bool = false) {
            guard let completion else { return }
            self.completion = nil
            completion(confirmed, remember)
        }

        func cancel() {
            finish(confirmed: false)
        }
    }

    private var didInitialize = false
    private var initializationFailed = false
    private var app: ghostty_app_t?
    private var surfaces: [TabIdentifier: EngineTerminalView] = [:]
    private var titles: [TabIdentifier: String] = [:]
    private var searchStates: [TabIdentifier: TerminalSearchState] = [:]
    private var pendingClipboardRequests: [UUID: PendingClipboardRequest] = [:]
    private var tabsPreservingSnapshots: Set<TabIdentifier> = []

    private init() {}

    // MARK: - Queries

    func surfaceView(for tab: TabIdentifier) -> EngineTerminalView? {
        surfaces[tab]
    }

    // MARK: - Search

    func searchState(for tab: TabIdentifier) -> TerminalSearchState? {
        searchStates[tab]
    }

    @discardableResult
    func beginSearch(for tab: TabIdentifier) -> Bool {
        guard let view = surfaces[tab] else { return false }
        searchStates[tab] = TerminalSearchState()
        notifySearchState(for: tab)
        return view.startSearch()
    }

    @discardableResult
    func updateSearch(for tab: TabIdentifier, needle: String) -> Bool {
        surfaces[tab]?.search(needle) ?? false
    }

    @discardableResult
    func navigateSearch(for tab: TabIdentifier, forward: Bool) -> Bool {
        surfaces[tab]?.navigateSearch(forward: forward) ?? false
    }

    @discardableResult
    func endSearch(for tab: TabIdentifier) -> Bool {
        surfaces[tab]?.endSearch() ?? false
    }

    private func clearSearchState(for tab: TabIdentifier) {
        guard searchStates.removeValue(forKey: tab) != nil else { return }
        notifySearchState(for: tab)
    }

    private func notifySearchState(for tab: TabIdentifier) {
        guard let window = surfaces[tab]?.window as? PopupWindow else { return }
        window.onTerminalSearchStateChanged?(tab)
    }

    // MARK: - Lifecycle

    /// Creates a terminal popup window and its Ghostty surface for `tab`,
    /// registering the window through `webViewManager` so visibility,
    /// stacking, focus history, and persistence share the popup lifecycle.
    @discardableResult
    func restoreTerminalWindow(
        for tab: TabIdentifier,
        service: Service,
        parentWindow: NSWindow,
        restoredFrame: NSRect?,
        startHidden: Bool,
        in webViewManager: WebViewManager,
        restoreSnapshot: Bool = false
    ) -> PopupWindow? {
        if surfaces[tab] != nil {
            return webViewManager.terminalPopupWindow(for: tab)
        }

        let snapshot = restoreSnapshot
            ? terminalSnapshot(for: tab, service: service)
            : nil
        let popupWindow = webViewManager.makeTerminalPopupWindow(
            parentWindow: parentWindow,
            restoredFrame: restoredFrame
        )
        let fallbackScale = parentWindow.backingScaleFactor
        guard let view = makeTerminalView(
            for: service,
            tab: tab,
            frame: popupWindow.webContentFrame,
            scale: popupWindow.backingScaleFactor > 0 ? popupWindow.backingScaleFactor : fallbackScale,
            snapshot: snapshot
        ) else {
            popupWindow.close()
            return nil
        }

        surfaces[tab] = view
        let title = titles[tab] ?? "Terminal"
        webViewManager.registerTerminalPopupWindow(
            popupWindow,
            owner: tab,
            terminalView: view,
            title: title,
            startHidden: startHidden
        )
        return popupWindow
    }

    /// Closes one terminal window, destroying only that terminal and leaving
    /// its owning webview session untouched.
    func closeTerminalWindow(for tab: TabIdentifier) {
        destroySurface(for: tab, preserveSnapshot: false)
    }

    /// Destroys one terminal surface. Called when its popup window closes,
    /// on the main actor before an encrypted volume is unmounted, or at app
    /// quit. Idempotent.
    func destroySurface(for tab: TabIdentifier) {
        destroySurface(for: tab, preserveSnapshot: false)
    }

    private func destroySurface(for tab: TabIdentifier, preserveSnapshot: Bool) {
        guard let view = surfaces[tab] else { return }
        if preserveSnapshot {
            tabsPreservingSnapshots.insert(tab)
        }

        // A surface hosted by a live terminal window is torn down through
        // that window's close path: closing runs `PopupWindow.cleanup()`,
        // which unregisters the window and calls back here with the window
        // already closing. Destroying the surface underneath an open window
        // would leave a registered window hosting nothing.
        if let window = view.window as? PopupWindow, !window.isClosing {
            window.close()
            // A registered window's `onClose` already destroyed the surface.
            // Falling through covers a window with no close callback.
            guard surfaces[tab] === view else { return }
        }

        let shouldPreserve = tabsPreservingSnapshots.remove(tab) != nil
        surfaces.removeValue(forKey: tab)
        _ = view.endSearch()
        cancelClipboardRequests(for: tab)
        clearSearchState(for: tab)
        titles.removeValue(forKey: tab)
        view.removeFromSuperview()
        view.destroySurface()
        if !shouldPreserve {
            deleteSnapshot(for: tab)
        }
    }

    /// Closes every terminal window belonging to one engine.
    func destroySurfaces(for serviceID: UUID, preservingSnapshots: Bool) {
        let tabs = surfaces.keys.filter { $0.serviceID == serviceID }
        for tab in tabs {
            destroySurface(for: tab, preserveSnapshot: preservingSnapshots)
        }
    }

    func destroyAllSurfaces(preservingSnapshots: Bool) {
        for tab in Array(surfaces.keys) {
            destroySurface(for: tab, preserveSnapshot: preservingSnapshots)
        }
    }

    // MARK: - Surface creation

    private func makeTerminalView(
        for service: Service,
        tab: TabIdentifier,
        frame: NSRect,
        scale: CGFloat,
        snapshot: Data?
    ) -> EngineTerminalView? {
        guard ensureRuntime() else { return nil }

        guard let engineDirectory = validatedEngineDirectory(for: service) else {
            NSLog("[Quiper] Terminal: engine directory unavailable for %@", service.name)
            NSSound.beep()
            return nil
        }

        let layout = EngineSandboxLayout.layout(in: engineDirectory)
        do {
            try layout.createDirectories()
        } catch {
            NSLog("[Quiper] Terminal: could not create engine layout: %@", error.localizedDescription)
            NSSound.beep()
            return nil
        }

        guard let helperURL = engineShellURL(),
              FileManager.default.isExecutableFile(atPath: helperURL.path) else {
            NSLog("[Quiper] Terminal: QuiperEngineShell is missing from the app bundle")
            NSSound.beep()
            return nil
        }

        let view = EngineTerminalView(tabIdentifier: tab)
        view.frame = frame

        let fileAccessJSON: String
        do {
            fileAccessJSON = try service.sandboxFileAccess.jsonString()
        } catch {
            NSLog("[Quiper] Terminal: could not encode file access configuration: %@", error.localizedDescription)
            NSSound.beep()
            return nil
        }

        let command = shellQuotedCommand(
            executable: helperURL.path,
            engineDirectory: engineDirectory.path,
            inbound: service.sandboxInbound,
            outbound: service.sandboxOutbound,
            fileAccessJSON: fileAccessJSON
        )
        // Create the surface before the view joins the window: Ghostty makes
        // the host view layer-hosting by assigning its own Metal layer, which
        // only works while the view is not already layer-backed.
        guard let surface = makeSurface(
            for: view,
            command: command,
            workingDirectory: layout.homeURL.path,
            scale: scale,
            snapshot: snapshot
        ) else {
            NSLog("[Quiper] Terminal: ghostty_surface_new failed for %@", service.name)
            NSSound.beep()
            return nil
        }

        view.attach(surface: surface)
        return view
    }

    private func validatedEngineDirectory(for service: Service) -> URL? {
        let directory = EncryptedVolumeManager.shared.getMountPointURL(for: service.id)
        let fileManager = FileManager.default

        if service.isEncrypted {
            guard EncryptedVolumeManager.shared.isUnlocked(for: service.id) else { return nil }
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: directory.path, isDirectory: &isDirectory),
                  isDirectory.boolValue else {
                return nil
            }
        } else {
            var isDirectory: ObjCBool = false
            if !fileManager.fileExists(atPath: directory.path, isDirectory: &isDirectory) {
                do {
                    try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
                } catch {
                    return nil
                }
            }
            guard fileManager.fileExists(atPath: directory.path, isDirectory: &isDirectory),
                  isDirectory.boolValue else {
                return nil
            }
        }

        return directory
    }

    private func engineShellURL() -> URL? {
        let url = Bundle.main.bundleURL
            .appendingPathComponent("Contents", isDirectory: true)
            .appendingPathComponent("MacOS", isDirectory: true)
            .appendingPathComponent("QuiperEngineShell", isDirectory: false)
        return FileManager.default.isExecutableFile(atPath: url.path) ? url : nil
    }

    private func shellQuotedCommand(
        executable: String,
        engineDirectory: String,
        inbound: EngineSandboxInbound,
        outbound: EngineSandboxOutbound,
        fileAccessJSON: String
    ) -> String {
        [
            executable,
            "--engine-directory", engineDirectory,
            "--inbound", inbound.rawValue,
            "--outbound", outbound.rawValue,
            "--filesystem-policy", fileAccessJSON
        ]
        .map(shellQuote)
        .joined(separator: " ")
    }

    private func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private func makeSurface(
        for view: EngineTerminalView,
        command: String,
        workingDirectory: String,
        scale: CGFloat,
        snapshot: Data?
    ) -> ghostty_surface_t? {
        guard let app else { return nil }

        var surfaceConfig = ghostty_surface_config_new()
        surfaceConfig.platform_tag = GHOSTTY_PLATFORM_MACOS
        surfaceConfig.platform = ghostty_platform_u(
            macos: ghostty_platform_macos_s(nsview: Unmanaged.passUnretained(view).toOpaque())
        )
        surfaceConfig.userdata = Unmanaged.passUnretained(view).toOpaque()
        surfaceConfig.scale_factor = Double(scale)
        surfaceConfig.wait_after_command = true
        surfaceConfig.context = GHOSTTY_SURFACE_CONTEXT_WINDOW

        return workingDirectory.withCString { workingDirectoryPointer in
            surfaceConfig.working_directory = workingDirectoryPointer
            return command.withCString { commandPointer in
                surfaceConfig.command = commandPointer
                if let snapshot {
                    return snapshot.withUnsafeBytes { bytes in
                        surfaceConfig.snapshot = bytes.bindMemory(to: UInt8.self).baseAddress
                        surfaceConfig.snapshot_len = bytes.count
                        return ghostty_surface_new(app, &surfaceConfig)
                    }
                }
                return ghostty_surface_new(app, &surfaceConfig)
            }
        }
    }

    // MARK: - Snapshot persistence

    private func terminalSnapshotsDirectoryURL(for serviceID: UUID) -> URL {
        EncryptedVolumeManager.shared.getMountPointURL(for: serviceID)
            .appendingPathComponent("terminal-snapshots", isDirectory: true)
    }

    private func terminalSnapshotsDirectoryURL(for service: Service) -> URL? {
        if service.isEncrypted && !EncryptedVolumeManager.shared.isUnlocked(for: service.id) {
            return nil
        }
        return terminalSnapshotsDirectoryURL(for: service.id)
    }

    private func terminalSnapshot(
        for tab: TabIdentifier,
        service: Service
    ) -> Data? {
        guard service.restoreTerminalStateAfterRelaunch,
              let directory = terminalSnapshotsDirectoryURL(for: service) else {
            return nil
        }
        let url = directory.appendingPathComponent(
            "\(tab.sessionIndex).snapshot",
            isDirectory: false
        )
        guard let data = try? Data(contentsOf: url), !data.isEmpty else { return nil }
        return data
    }

    /// Writes snapshots for the currently open terminals of engines that
    /// restore terminal state. Existing snapshots stay on disk when a
    /// surface is gone or encoding fails; disabling restore removes them.
    func persistSnapshots(
        for services: [Service],
        openTerminalTabs: Set<TabIdentifier>
    ) {
        let fileManager = FileManager.default
        for service in services {
            guard let directory = terminalSnapshotsDirectoryURL(for: service) else { continue }
            guard service.restoreTerminalStateAfterRelaunch else {
                try? fileManager.removeItem(at: directory)
                continue
            }
            let tabs = openTerminalTabs.filter { $0.serviceID == service.id }
            guard !tabs.isEmpty else { continue }
            do {
                try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
                for tab in tabs {
                    guard let data = surfaces[tab]?.encodeSnapshot(),
                          !data.isEmpty else { continue }
                    try data.write(
                        to: directory.appendingPathComponent(
                            "\(tab.sessionIndex).snapshot",
                            isDirectory: false
                        ),
                        options: .atomic
                    )
                }
            } catch {
                NSLog("[Quiper] Terminal: could not persist snapshot: %@", error.localizedDescription)
            }
        }
    }

    func persistSnapshotsBeforeTeardown(for serviceID: UUID) {
        guard let service = Settings.shared.services.first(where: { $0.id == serviceID }) else { return }
        let tabs = Set(surfaces.keys.filter { $0.serviceID == serviceID })
        persistSnapshots(for: [service], openTerminalTabs: tabs)
    }

    func deleteSnapshots(for serviceID: UUID) {
        try? FileManager.default.removeItem(at: terminalSnapshotsDirectoryURL(for: serviceID))
    }

    private func deleteSnapshot(for tab: TabIdentifier) {
        let url = terminalSnapshotsDirectoryURL(for: tab.serviceID)
            .appendingPathComponent("\(tab.sessionIndex).snapshot", isDirectory: false)
        try? FileManager.default.removeItem(at: url)
    }

    // MARK: - Runtime

    private func ensureRuntime() -> Bool {
        if didInitialize { return !initializationFailed && app != nil }
        didInitialize = true

        guard ghostty_init(UInt(CommandLine.argc), CommandLine.unsafeArgv) == GHOSTTY_SUCCESS else {
            initializationFailed = true
            NSLog("[Quiper] Terminal: ghostty_init failed")
            return false
        }

        guard let managedConfig = makeManagedConfig() else {
            initializationFailed = true
            NSLog("[Quiper] Terminal: could not create managed Ghostty config")
            return false
        }

        var runtimeConfig = ghostty_runtime_config_s(
            userdata: Unmanaged.passUnretained(self).toOpaque(),
            supports_selection_clipboard: true,
            wakeup_cb: { userdata in
                guard let userdata else { return }
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        Unmanaged<EngineTerminalManager>
                            .fromOpaque(userdata)
                            .takeUnretainedValue()
                            .tick()
                    }
                }
            },
            action_cb: { _, target, action in
                MainActor.assumeIsolated {
                    EngineTerminalManager.shared.handleAction(
                        target: target,
                        action: action
                    )
                }
            },
            read_clipboard_cb: { userdata, location, state, mimes, mimesLength, list in
                MainActor.assumeIsolated {
                    EngineTerminalManager.shared.readClipboard(
                        userdata: userdata,
                        location: location,
                        state: state,
                        mimes: mimes,
                        mimesLength: mimesLength,
                        list: list
                    )
                }
            },
            confirm_read_clipboard_cb: { userdata, confirm, state, request in
                MainActor.assumeIsolated {
                    EngineTerminalManager.shared.confirmReadClipboard(
                        userdata: userdata,
                        confirm: confirm,
                        state: state,
                        request: request
                    )
                }
            },
            write_clipboard_cb: { userdata, location, content, length, confirm in
                MainActor.assumeIsolated {
                    EngineTerminalManager.shared.writeClipboard(
                        userdata: userdata,
                        location: location,
                        content: content,
                        length: length,
                        confirm: confirm
                    )
                }
            },
            close_surface_cb: { userdata, processAlive in
                MainActor.assumeIsolated {
                    EngineTerminalManager.shared.closeSurface(
                        userdata: userdata,
                        processAlive: processAlive
                    )
                }
            }
        )

        guard let app = ghostty_app_new(&runtimeConfig, managedConfig) else {
            ghostty_config_free(managedConfig)
            initializationFailed = true
            NSLog("[Quiper] Terminal: ghostty_app_new failed")
            return false
        }

        ghostty_config_free(managedConfig)
        self.app = app
        ghostty_app_set_focus(app, NSApp.isActive)

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(applicationDidBecomeActive),
            name: NSApplication.didBecomeActiveNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(applicationDidResignActive),
            name: NSApplication.didResignActiveNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(ghosttyConfigChanged),
            name: .ghosttyConfigChanged,
            object: nil
        )
        return true
    }

    private func makeManagedConfig() -> ghostty_config_t? {
        guard let config = ghostty_config_new() else { return nil }

        let settings = Settings.shared
        let resolvedURL = settings.ghosttyConfigSync
            ? GhosttyConfigStorage.defaultConfigURL
            : GhosttyConfigStorage.configURL
        if let resolvedURL, FileManager.default.fileExists(atPath: resolvedURL.path) {
            resolvedURL.path.withCString { ghostty_config_load_file(config, $0) }
        }

        // Quiper manages the shell command itself; a later file wins so the
        // sandbox jail cannot be bypassed by the user's Ghostty config.
        let overrideURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("quiper-ghostty-\(UUID().uuidString).conf")
        defer { try? FileManager.default.removeItem(at: overrideURL) }

        do {
            try "shell-integration = none\n"
                .write(to: overrideURL, atomically: true, encoding: .utf8)
        } catch {
            ghostty_config_free(config)
            return nil
        }

        overrideURL.path.withCString { ghostty_config_load_file(config, $0) }
        ghostty_config_finalize(config)
        return config
    }

    private func tick() {
        guard let app else { return }
        ghostty_app_tick(app)
    }

    @objc private func applicationDidBecomeActive() {
        guard let app else { return }
        ghostty_app_set_focus(app, true)
    }

    @objc private func applicationDidResignActive() {
        guard let app else { return }
        ghostty_app_set_focus(app, false)
    }

    @objc private func ghosttyConfigChanged() {
        guard let app, let updatedConfig = makeManagedConfig() else { return }
        ghostty_app_update_config(app, updatedConfig)
        ghostty_config_free(updatedConfig)
    }

    // MARK: - Actions

    private func handleAction(
        target: ghostty_target_s,
        action: ghostty_action_s
    ) -> Bool {
        switch action.tag {
        case GHOSTTY_ACTION_QUIT, GHOSTTY_ACTION_CLOSE_TAB, GHOSTTY_ACTION_CLOSE_WINDOW:
            // A terminal binding must never terminate Quiper or another
            // session; close only that session's terminal window. Freeing
            // the surface while Ghostty is still on its call stack would
            // invalidate it, so destroy on the next main-queue turn.
            if let view = requestingSurfaceView(for: target) {
                scheduleSurfaceDestruction(for: view.tabIdentifier)
                return true
            }
            return false

        case GHOSTTY_ACTION_OPEN_URL:
            return openURL(action.action.open_url, target: target)

        case GHOSTTY_ACTION_SET_TITLE:
            guard let view = surfaceView(for: target) else { return false }
            let rawTitle = action.action.set_title.title.map { String(cString: $0) } ?? ""
            let trimmed = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            let title = trimmed.isEmpty ? "Terminal" : trimmed
            titles[view.tabIdentifier] = title
            (view.window as? PopupWindow)?.setToolbarTitle(title)
            return true

        case GHOSTTY_ACTION_SHOW_CHILD_EXITED:
            // Leave the surface up so Ghostty can show its wait message and
            // keep the scrollback available. Explicit close/quit bindings
            // and teardown are the only paths that destroy a surface.
            return false

        case GHOSTTY_ACTION_RING_BELL:
            NSSound.beep()
            return true

        case GHOSTTY_ACTION_MOUSE_SHAPE:
            guard let view = surfaceView(for: target) else { return false }
            view.setCursorShape(action.action.mouse_shape)
            return true

        case GHOSTTY_ACTION_MOUSE_VISIBILITY:
            guard let view = surfaceView(for: target) else { return false }
            view.setCursorVisibility(action.action.mouse_visibility == GHOSTTY_MOUSE_VISIBLE)
            return true

        case GHOSTTY_ACTION_SELECTION_CHANGED:
            return true

        case GHOSTTY_ACTION_START_SEARCH,
             GHOSTTY_ACTION_END_SEARCH,
             GHOSTTY_ACTION_SEARCH_TOTAL,
             GHOSTTY_ACTION_SEARCH_SELECTED:
            return handleSearchAction(target: target, action: action)

        case GHOSTTY_ACTION_PWD,
             GHOSTTY_ACTION_RENDERER_HEALTH,
             GHOSTTY_ACTION_PROGRESS_REPORT,
             GHOSTTY_ACTION_COMMAND_FINISHED,
             GHOSTTY_ACTION_MOUSE_OVER_LINK,
             GHOSTTY_ACTION_SCROLLBAR,
             GHOSTTY_ACTION_CELL_SIZE,
             GHOSTTY_ACTION_INITIAL_SIZE,
             GHOSTTY_ACTION_SIZE_LIMIT,
             GHOSTTY_ACTION_RESIZE_WINDOW,
             GHOSTTY_ACTION_RENDER,
             GHOSTTY_ACTION_KEY_SEQUENCE,
             GHOSTTY_ACTION_KEY_TABLE,
             GHOSTTY_ACTION_COLOR_CHANGE,
             GHOSTTY_ACTION_CONFIG_CHANGE,
             GHOSTTY_ACTION_RELOAD_CONFIG,
             GHOSTTY_ACTION_DESKTOP_NOTIFICATION,
             GHOSTTY_ACTION_OPEN_CONFIG,
             GHOSTTY_ACTION_READONLY:
            return true

        default:
            return false
        }
    }

    private func surfaceView(for target: ghostty_target_s) -> EngineTerminalView? {
        guard target.tag == GHOSTTY_TARGET_SURFACE,
              let surface = target.target.surface,
              let userdata = ghostty_surface_userdata(surface) else {
            return nil
        }
        return Unmanaged<EngineTerminalView>.fromOpaque(userdata).takeUnretainedValue()
    }

    /// Search events are routed to the surface's own terminal popup find bar.
    private func handleSearchAction(
        target: ghostty_target_s,
        action: ghostty_action_s
    ) -> Bool {
        guard let view = surfaceView(for: target) else { return false }
        switch action.tag {
        case GHOSTTY_ACTION_START_SEARCH:
            searchStates[view.tabIdentifier] = TerminalSearchState()
            notifySearchState(for: view.tabIdentifier)
            return true

        case GHOSTTY_ACTION_END_SEARCH:
            clearSearchState(for: view.tabIdentifier)
            return true

        case GHOSTTY_ACTION_SEARCH_TOTAL:
            var state = searchStates[view.tabIdentifier] ?? TerminalSearchState()
            state.total = TerminalSearchState.nonnegative(action.action.search_total.total)
            searchStates[view.tabIdentifier] = state
            notifySearchState(for: view.tabIdentifier)
            return true

        case GHOSTTY_ACTION_SEARCH_SELECTED:
            var state = searchStates[view.tabIdentifier] ?? TerminalSearchState()
            state.selected = TerminalSearchState.nonnegative(action.action.search_selected.selected)
            searchStates[view.tabIdentifier] = state
            notifySearchState(for: view.tabIdentifier)
            return true

        default:
            return false
        }
    }

    /// The terminal surface a close or exit action belongs to. Close bindings
    /// carry a surface target; app-scoped actions such as quit arrive with
    /// only an app target, so fall back to the terminal holding keyboard
    /// focus in the key window.
    private func requestingSurfaceView(for target: ghostty_target_s) -> EngineTerminalView? {
        if let view = surfaceView(for: target) {
            return view
        }
        let keyWindow = NSApp.keyWindow
        if let responder = keyWindow?.firstResponder as? EngineTerminalView {
            return responder
        }
        return (keyWindow as? PopupWindow)?.hostedTerminalView
    }

    private func openURL(_ value: ghostty_action_open_url_s, target: ghostty_target_s) -> Bool {
        guard let pointer = value.url, value.len > 0 else { return false }
        let bytes = UnsafeRawBufferPointer(start: pointer, count: Int(value.len))
        guard let string = String(bytes: bytes, encoding: .utf8) else { return false }
        let presenter = surfaceView(for: target)?.window ?? NSApp.keyWindow
        return TerminalURLPolicy.open(
            string,
            presenter: presenter
        )
    }

    private func closeSurface(userdata: UnsafeMutableRawPointer?, processAlive: Bool) {
        // Ghostty requested closing this surface (shell exited with
        // wait-after-command disabled, or a close binding ran). Closing the
        // popup reentrantly would invalidate Ghostty's own call stack, so
        // tear it down on the next main-queue turn.
        _ = processAlive
        guard let userdata else { return }
        let view = Unmanaged<EngineTerminalView>.fromOpaque(userdata).takeUnretainedValue()
        scheduleSurfaceDestruction(for: view.tabIdentifier)
    }

    private func scheduleSurfaceDestruction(for tab: TabIdentifier) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                EngineTerminalManager.shared.closeTerminalWindow(for: tab)
            }
        }
    }

    // MARK: - Clipboard

    private func readClipboard(
        userdata: UnsafeMutableRawPointer?,
        location: ghostty_clipboard_e,
        state: UnsafeMutableRawPointer?,
        mimes: UnsafePointer<UnsafePointer<CChar>?>?,
        mimesLength: Int,
        list: Bool
    ) -> ghostty_clipboard_read_result_e {
        guard let userdata else { return GHOSTTY_CLIPBOARD_READ_UNSUPPORTED }
        let view = Unmanaged<EngineTerminalView>.fromOpaque(userdata).takeUnretainedValue()
        guard let surface = view.surface else { return GHOSTTY_CLIPBOARD_READ_UNSUPPORTED }
        guard let pasteboard = pasteboard(for: location) else {
            return GHOSTTY_CLIPBOARD_READ_UNSUPPORTED
        }

        var contents: [ClipboardContent] = []
        var seen = Set<String>()
        if let mimes {
            for index in 0..<mimesLength {
                guard let pointer = mimes[index] else { continue }
                let mime = String(cString: pointer)
                guard seen.insert(mime).inserted else { continue }
                guard let data = clipboardData(forMime: mime, from: pasteboard) else { continue }
                contents.append(ClipboardContent(mime: mime, data: data))
            }
        }

        let available = list ? availableMimes(from: pasteboard) : []
        if contents.isEmpty && !list {
            return GHOSTTY_CLIPBOARD_READ_UNAVAILABLE
        }

        completeClipboardRequest(
            surface: surface,
            contents: contents,
            available: available,
            state: state
        )
        return GHOSTTY_CLIPBOARD_READ_STARTED
    }

    private func confirmReadClipboard(
        userdata: UnsafeMutableRawPointer?,
        confirm: UnsafePointer<ghostty_clipboard_confirm_s>?,
        state: UnsafeMutableRawPointer?,
        request: ghostty_clipboard_request_e
    ) {
        guard let userdata else { return }
        let view = Unmanaged<EngineTerminalView>.fromOpaque(userdata).takeUnretainedValue()
        guard let surface = view.surface else { return }
        guard let confirm else {
            ghostty_surface_deny_clipboard_request(surface, state)
            return
        }

        let value = confirm.pointee
        var contents: [ClipboardContent] = []
        if let rawContents = value.contents {
            for index in 0..<value.contents_len {
                let content = rawContents[index]
                let data = content.len > 0
                    ? Data(bytes: content.data, count: content.len)
                    : Data()
                contents.append(ClipboardContent(mime: String(cString: content.mime), data: data))
            }
        }

        var available: [String] = []
        if let rawAvailable = value.available {
            for index in 0..<value.available_len {
                guard let pointer = rawAvailable[index] else { continue }
                available.append(String(cString: pointer))
            }
        }

        let display = contents.first(where: { $0.mime == "text/plain" })
            .flatMap { String(data: $0.data, encoding: .utf8) }
            ?? contents.map { "\($0.mime) (\($0.data.count) bytes)" }.joined(separator: "\n")

        let requestID = UUID()
        let pending = PendingClipboardRequest(tabIdentifier: view.tabIdentifier) { confirmed, remember in
            self.pendingClipboardRequests.removeValue(forKey: requestID)
            guard let surface = view.surface else { return }
            if confirmed {
                self.completeClipboardRequest(
                    surface: surface,
                    contents: contents,
                    available: available,
                    state: state,
                    confirmed: true,
                    remember: remember
                )
            } else {
                ghostty_surface_deny_clipboard_request(surface, state)
            }
        }
        pendingClipboardRequests[requestID] = pending

        let presenter = view.window
        presentConfirmation(
            title: confirmationTitle(for: request),
            body: display,
            canRemember: value.can_remember,
            presenter: presenter
        ) { confirmed, remember in
            pending.finish(confirmed: confirmed, remember: remember)
        }
    }

    private func writeClipboard(
        userdata: UnsafeMutableRawPointer?,
        location: ghostty_clipboard_e,
        content: UnsafePointer<ghostty_clipboard_content_s>?,
        length: Int,
        confirm: Bool
    ) {
        guard let pasteboard = pasteboard(for: location),
              let content,
              length > 0 else {
            return
        }

        let items = (0..<length).map { index -> ClipboardContent in
            let entry = content[index]
            let data = entry.len > 0 ? Data(bytes: entry.data, count: entry.len) : Data()
            return ClipboardContent(mime: String(cString: entry.mime), data: data)
        }
        guard !items.isEmpty else { return }

        if !confirm {
            let types = items.compactMap { pasteboardType(forMime: $0.mime) }
            pasteboard.declareTypes(types, owner: nil)
            for item in items {
                guard let type = pasteboardType(forMime: item.mime) else { continue }
                pasteboard.setData(item.data, forType: type)
            }
            return
        }

        guard let textItem = items.first(where: { $0.mime == "text/plain" }),
              let text = String(data: textItem.data, encoding: .utf8) else {
            return
        }

        let presenter = userdata.flatMap {
            Unmanaged<EngineTerminalView>.fromOpaque($0).takeUnretainedValue().window
        }
        presentConfirmation(
            title: "Allow Terminal to Write to the Clipboard?",
            body: text,
            canRemember: false,
            presenter: presenter
        ) { confirmed, _ in
            guard confirmed else { return }
            pasteboard.declareTypes([.string], owner: nil)
            pasteboard.setString(text, forType: .string)
        }
    }

    private func completeClipboardRequest(
        surface: ghostty_surface_t,
        contents: [ClipboardContent],
        available: [String],
        state: UnsafeMutableRawPointer?,
        confirmed: Bool = false,
        remember: Bool = false
    ) {
        var strings: [UnsafeMutablePointer<CChar>] = []
        var buffers: [UnsafeMutableRawPointer] = []
        defer {
            strings.forEach { free($0) }
            buffers.forEach { $0.deallocate() }
        }

        var cContents: [ghostty_clipboard_content_s] = []
        for entry in contents {
            guard let mime = strdup(entry.mime) else { continue }
            strings.append(mime)
            let buffer = UnsafeMutableRawPointer.allocate(
                byteCount: max(entry.data.count, 1),
                alignment: 1
            )
            buffers.append(buffer)
            entry.data.withUnsafeBytes { source in
                if let baseAddress = source.baseAddress {
                    buffer.copyMemory(from: baseAddress, byteCount: source.count)
                }
            }
            cContents.append(ghostty_clipboard_content_s(
                mime: mime,
                data: buffer.assumingMemoryBound(to: CChar.self),
                len: entry.data.count
            ))
        }

        var cAvailable: [UnsafePointer<CChar>?] = []
        for mime in available {
            guard let string = strdup(mime) else { continue }
            strings.append(string)
            cAvailable.append(UnsafePointer(string))
        }

        cContents.withUnsafeBufferPointer { contentsBuffer in
            cAvailable.withUnsafeBufferPointer { availableBuffer in
                var complete = ghostty_clipboard_complete_s(
                    contents: contentsBuffer.baseAddress,
                    contents_len: contentsBuffer.count,
                    available: availableBuffer.baseAddress,
                    available_len: availableBuffer.count,
                    confirmed: confirmed,
                    remember: remember
                )
                ghostty_surface_complete_clipboard_request(surface, &complete, state)
            }
        }
    }

    private func cancelClipboardRequests(for tab: TabIdentifier) {
        let matching = pendingClipboardRequests.filter { $0.value.tabIdentifier == tab }
        for (id, request) in matching {
            pendingClipboardRequests.removeValue(forKey: id)
            request.cancel()
        }
    }

    private func presentConfirmation(
        title: String,
        body: String,
        canRemember: Bool,
        presenter: NSWindow?,
        completion: @escaping (Bool, Bool) -> Void
    ) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = body
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Allow")

        if canRemember {
            let remember = NSButton(checkboxWithTitle: "Remember for this session", target: nil, action: nil)
            alert.accessoryView = remember
            if let window = presenter, window.isVisible {
                alert.beginSheetModal(for: window) { response in
                    completion(response == .alertSecondButtonReturn, remember.state == .on)
                }
            } else {
                let response = alert.runModal()
                completion(response == .alertSecondButtonReturn, remember.state == .on)
            }
            return
        }

        if let window = presenter, window.isVisible {
            alert.beginSheetModal(for: window) { response in
                completion(response == .alertSecondButtonReturn, false)
            }
        } else {
            completion(alert.runModal() == .alertSecondButtonReturn, false)
        }
    }

    private func confirmationTitle(for request: ghostty_clipboard_request_e) -> String {
        switch request {
        case GHOSTTY_CLIPBOARD_REQUEST_PASTE:
            return "Paste into the Terminal?"
        case GHOSTTY_CLIPBOARD_REQUEST_OSC_52_READ, GHOSTTY_CLIPBOARD_REQUEST_KITTY_READ:
            return "Allow Terminal to Read the Clipboard?"
        case GHOSTTY_CLIPBOARD_REQUEST_OSC_52_WRITE, GHOSTTY_CLIPBOARD_REQUEST_KITTY_WRITE:
            return "Allow Terminal to Write to the Clipboard?"
        default:
            return "Allow Clipboard Access?"
        }
    }

    private func pasteboard(for location: ghostty_clipboard_e) -> NSPasteboard? {
        switch location {
        case GHOSTTY_CLIPBOARD_STANDARD:
            return .general
        case GHOSTTY_CLIPBOARD_SELECTION:
            return NSPasteboard(name: NSPasteboard.Name("com.mitchellh.ghostty.selection"))
        case GHOSTTY_CLIPBOARD_PRIMARY:
            return nil
        default:
            return nil
        }
    }

    private func pasteboardType(forMime mime: String) -> NSPasteboard.PasteboardType? {
        if mime == "text/plain" { return .string }
        if let type = UTType(mimeType: mime) {
            return NSPasteboard.PasteboardType(type.identifier)
        }
        return NSPasteboard.PasteboardType(mime)
    }

    private func clipboardData(forMime mime: String, from pasteboard: NSPasteboard) -> Data? {
        switch mime {
        case "text/plain":
            guard let string = opinionatedString(from: pasteboard) else { return nil }
            return Data(string.utf8)

        case "text/uri-list":
            let urls = fileURLs(from: pasteboard)
            guard !urls.isEmpty else { return nil }
            return Data(urls.map { $0.absoluteString + "\r\n" }.joined().utf8)

        default:
            guard let type = pasteboardType(forMime: mime) else { return nil }
            return pasteboard.data(forType: type)
        }
    }

    private func opinionatedString(from pasteboard: NSPasteboard) -> String? {
        let strings = (pasteboard.pasteboardItems ?? []).compactMap { item -> String? in
            if let plist = item.propertyList(forType: .fileURL),
               let fileURL = NSURL(pasteboardPropertyList: plist, ofType: .fileURL) as URL?,
               fileURL.isFileURL {
                return shellQuote(fileURL.path)
            }
            return item.string(forType: .string)
        }
        guard !strings.isEmpty else { return nil }
        return strings.joined(separator: " ")
    }

    private func fileURLs(from pasteboard: NSPasteboard) -> [URL] {
        (pasteboard.pasteboardItems ?? []).compactMap { item in
            guard let plist = item.propertyList(forType: .fileURL),
                  let url = NSURL(pasteboardPropertyList: plist, ofType: .fileURL) as URL?,
                  url.isFileURL else {
                return nil
            }
            return url
        }
    }

    private func availableMimes(from pasteboard: NSPasteboard) -> [String] {
        var result: [String] = []
        var seen = Set<String>()
        let availableTypes = pasteboard.types ?? []

        let mimeType: (NSPasteboard.PasteboardType) -> String? = { type in
            guard let mime = UTType(type.rawValue)?.preferredMIMEType else { return nil }
            return mime == "text/plain;charset=utf-8" ? "text/plain" : mime
        }

        let hasFileURL = availableTypes.contains(.fileURL)
        let hasPlainText = hasFileURL || availableTypes.contains { mimeType($0) == "text/plain" }
        if hasPlainText {
            result.append("text/plain")
            seen.insert("text/plain")
        }
        if hasFileURL {
            result.append("text/uri-list")
            seen.insert("text/uri-list")
        }

        for type in availableTypes {
            guard let mime = mimeType(type), seen.insert(mime).inserted else { continue }
            result.append(mime)
        }

        return result
    }
}

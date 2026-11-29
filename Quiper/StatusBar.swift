import AppKit
import Foundation
import Carbon
import UserNotifications

// MARK: - Status Bar Controller
@MainActor
final class StatusBarController {
    private let statusItem: NSStatusItem
    private let iconProvider: StatusIconProvider
    private let menuBuilder: StatusMenuBuilder
    private let buttonFactory: StatusButtonFactory
    
    let appController = AppController()
    
    init(statusItemLength: CGFloat = NSStatusItem.squareLength,
         iconProvider: StatusIconProvider? = nil,
         menuBuilder: StatusMenuBuilder? = nil,
         buttonFactory: StatusButtonFactory? = nil) {
        
        self.statusItem = NSStatusBar.system.statusItem(withLength: statusItemLength)
        
        // Instantiate defaults safely inside the MainActor-isolated body
        self.iconProvider = iconProvider ?? StatusIconProvider()
        self.menuBuilder = menuBuilder ?? StatusMenuBuilder()
        self.buttonFactory = buttonFactory ?? StatusButtonFactory()
    }
    
    func install() {
        configureStatusItem()
        appController.start()
    }
    
    private func configureStatusItem() {
        statusItem.isVisible = true
        statusItem.behavior = [.removalAllowed]
        
        guard let button = statusItem.button else {
            assertionFailure("Expected NSStatusItem.button to be available")
            return
        }
        
        let size = NSStatusBar.system.thickness
        button.frame = NSRect(x: 0, y: 0, width: size, height: size)
        button.imageScaling = .scaleProportionallyDown
        button.bezelStyle = .shadowlessSquare
        button.isBordered = false
        button.focusRingType = .none
        
        if let logo = iconProvider.loadStatusBarIcon() {
            logo.isTemplate = true
            button.imagePosition = .imageOnly
            button.image = logo
            button.title = ""
        } else {
            button.image = nil
            button.imagePosition = .noImage
            button.title = "🔍"
            button.font = NSFont.systemFont(ofSize: 16, weight: .bold)
        }
        
        if statusItem.menu == nil {
            rebuildStatusMenu()
            NotificationCenter.default.addObserver(forName: .inspectorVisibilityChanged, object: nil, queue: .main) { [weak self] note in
                let visible = (note.object as? Bool) ?? false
                Task { @MainActor [weak self] in
                    guard let self, let menu = self.statusItem.menu else { return }
                    let title = visible ? "Hide Inspector" : "Show Inspector"
                    if let item = menu.items.first(where: { $0.action == #selector(AppController.toggleInspector(_:)) }) {
                        item.title = title
                    }
                }
            }
            NotificationCenter.default.addObserver(forName: .appVisibilityChanged, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.rebuildStatusMenu()
                }
            }
            NotificationCenter.default.addObserver(forName: .hotkeyConfigurationChanged, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.rebuildStatusMenu()
                }
            }
            NotificationCenter.default.addObserver(forName: .notificationPermissionChanged, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.rebuildStatusMenu()
                }
            }
        }
    }

    private func rebuildStatusMenu() {
        statusItem.menu = menuBuilder.buildStatusMenu(controller: appController)
    }
}

// MARK: - Status Button Factory
@MainActor
struct StatusButtonFactory {
    func makeCustomStatusButton(for statusItem: NSStatusItem) -> NSButton {
        guard let button = statusItem.button else {
            assertionFailure("Expected NSStatusItem.button to be available")
            return NSButton()
        }
        return button
    }
}

// MARK: - Icon Provider
@MainActor
struct StatusIconProvider {
    private let targetSize = NSSize(width: 18, height: 18)
    
    func loadStatusBarIcon() -> NSImage? {
        for url in statusIconCandidateURLs() {
            if let image = NSImage(contentsOf: url) {
                return resizedTemplateIcon(from: image)
            }
        }
        
        if let namedImage = NSImage(named: "logo") ?? NSImage(named: "logo_dark") {
            return resizedTemplateIcon(from: namedImage)
        }
        
        return nil
    }
    
    private func statusIconCandidateURLs() -> [URL] {
        var urls: [URL] = []
        
        if let url = Bundle.main.url(forResource: "logo", withExtension: "png") {
            urls.append(url)
        }
        if let url = Bundle.main.url(forResource: "logo", withExtension: "png", subdirectory: "logo") {
            urls.append(url)
        }
        
        if let resourceURL = Bundle.main.resourceURL?.appendingPathComponent("logo/logo.png", isDirectory: false),
           FileManager.default.fileExists(atPath: resourceURL.path) {
            urls.append(resourceURL)
        }
        
        urls.append(contentsOf: developmentResourceCandidates())
        
        return urls
    }
    
    private func developmentResourceCandidates() -> [URL] {
        var candidates: [URL] = []
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
            .appendingPathComponent("Sources/Quiper/logo/logo.png", isDirectory: false)
        if FileManager.default.fileExists(atPath: cwd.path) {
            candidates.append(cwd)
        }
        
        let sourceFileURL = URL(fileURLWithPath: #filePath, isDirectory: false)
            .deletingLastPathComponent()
            .appendingPathComponent("logo/logo.png", isDirectory: false)
        if FileManager.default.fileExists(atPath: sourceFileURL.path) {
            candidates.append(sourceFileURL)
        }
        
        return candidates
    }
    
    private func resizedTemplateIcon(from image: NSImage) -> NSImage {
        let icon = NSImage(size: targetSize)
        icon.lockFocus()
        defer { icon.unlockFocus() }
        
        let rect = NSRect(origin: .zero, size: targetSize)
        image.draw(in: rect,
                   from: NSRect(origin: .zero, size: image.size),
                   operation: .sourceOver,
                   fraction: 1.0,
                   respectFlipped: true,
                   hints: [.interpolation: NSImageInterpolation.high])
        icon.isTemplate = true
        return icon
    }
}

// MARK: - Menu Builder
@MainActor
struct StatusMenuBuilder {
    func buildStatusMenu(controller: AnyObject) -> NSMenu {
        let menu = NSMenu()
        
        func addItem(_ title: String, _ action: Selector?, _ keyEquivalent: String = "", _ modifiers: NSEvent.ModifierFlags = [], _ target: AnyObject?) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
            item.keyEquivalentModifierMask = modifiers
            item.target = target
            menu.addItem(item)
        }
        
        let isVisible = (controller as? AppController)?.isWindowVisible ?? false
        let showHideTitle = isVisible ? "Hide Quiper" : "Show Quiper"
        let showHideAction = isVisible ? #selector(AppController.hideWindow(_:)) : #selector(AppController.showWindow(_:))
        let showHideItem = NSMenuItem(title: showHideTitle, action: showHideAction, keyEquivalent: "")
        showHideItem.target = controller
        if let hotkey = keyEquivalent(for: Settings.shared.hotkeyConfiguration) {
            showHideItem.keyEquivalent = hotkey.key
            showHideItem.keyEquivalentModifierMask = hotkey.modifiers
        }
        menu.addItem(showHideItem)
        menu.addItem(.separator())
        addItem("Settings", #selector(AppController.showSettings(_:)), ",", [.command, .shift], controller)
        addItem("Documentation", #selector(AppController.openDocumentation(_:)), "?", [], controller)
        addItem("Show Inspector", #selector(AppController.toggleInspector(_:)), "i", [.command, .option], controller)
        addItem("Set New Hotkey", #selector(AppController.setHotkey(_:)), "", [], controller)
        
        let notifStatus = NotificationDispatcher.shared.authorizationStatus
        let notifTitle: String
        switch notifStatus {
        case .authorized, .provisional: notifTitle = "Notifications: Authorized"
        case .denied: notifTitle = "Notifications: Denied"
        case .notDetermined: notifTitle = "Notifications: Not Enabled"
        #if os(iOS)
        case .ephemeral: notifTitle = "Notifications: Authorized"
        #endif
        @unknown default: notifTitle = "Notifications: Unknown"
        }
        addItem(notifTitle, #selector(AppController.openNotificationSettings(_:)), "", [], controller)
        
        addItem("Check for Updates…", #selector(AppController.checkForUpdates(_:)), "", [], controller)
        menu.addItem(.separator())
        addItem("Install at Login", #selector(AppController.installAtLogin(_:)), "", [], controller)
        addItem("Uninstall from Login", #selector(AppController.uninstallFromLogin(_:)), "", [], controller)
        menu.addItem(.separator())
        addItem("Quit", #selector(NSApplication.terminate(_:)), "q", [.command, .shift, .control], NSApp)
        
        return menu
    }

    private func keyEquivalent(for configuration: HotkeyManager.Configuration) -> (key: String, modifiers: NSEvent.ModifierFlags)? {
        guard !configuration.isDisabled else { return nil }
        let modifiers = NSEvent.ModifierFlags(rawValue: configuration.modifierFlags).intersection([.command, .option, .control, .shift])
        guard let key = character(for: UInt16(configuration.keyCode)) else { return nil }
        let normalizedKey = key.count == 1 ? key.lowercased() : key
        return (normalizedKey, modifiers)
    }

    private func character(for keyCode: UInt16) -> String? {
        if keyCode == UInt16(kVK_Delete) {
            return statusDeleteKeyEquivalent
        }
        return ShortcutKeyMap.character(forKeyCode: UInt32(keyCode))
    }
}

private let statusDeleteKeyEquivalent: String = {
    guard let scalar = UnicodeScalar(NSDeleteCharacter) else { return "" }
    return String(Character(scalar))
}()

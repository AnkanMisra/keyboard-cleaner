import AppKit
@preconcurrency import ApplicationServices

enum LaunchMode: Equatable {
    case normal
    case screenshotHome
    case screenshotArming
    case screenshotLock

    var screenshotPath: String? {
        switch self {
        case .normal: nil
        case .screenshotHome: "/tmp/keyboard-cleaner-home.png"
        case .screenshotArming: "/tmp/keyboard-cleaner-arming.png"
        case .screenshotLock: "/tmp/keyboard-cleaner-lock.png"
        }
    }

    static func parse(_ arguments: [String] = CommandLine.arguments) -> LaunchMode {
        if arguments.contains("--screenshot-home") { return .screenshotHome }
        if arguments.contains("--screenshot-arming") { return .screenshotArming }
        if arguments.contains("--screenshot-lock") { return .screenshotLock }
        return .normal
    }
}

private enum SettingsLink {
    static let protection = URL(
        string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility"
    )!
    static let protectionLegacy = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
    )!
    static let inputMonitoring = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"
    )!

    static func openProtection() {
        if !NSWorkspace.shared.open(protection) {
            NSWorkspace.shared.open(protectionLegacy)
        }
    }

    static func openInputMonitoring() {
        NSWorkspace.shared.open(inputMonitoring)
    }
}

private final class ClickButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private final class CoverPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

private struct LockChrome {
    let panel: NSPanel
    let countdown: NSTextField
    let progress: NSProgressIndicator
}

private struct LockResources {
    let activity: NSObjectProtocol
    let hardStop: HardStop
    let chromes: [LockChrome]
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let mode: LaunchMode

    private var session = CleaningSession()
    private var lockResources: LockResources?
    private var installingLock = false
    private var paintedClock = ""
    private var timer: Timer?
    private var homeWindow: NSWindow!
    private var durationControl: NSSegmentedControl!
    private var permissionLabel: NSTextField!
    private var armingLabel: NSTextField!
    private var lockButton: NSButton!
    private var cancelButton: NSButton!
    private var statusItem: NSStatusItem?
    private let contentWidth: CGFloat = 420

    init(mode: LaunchMode) {
        self.mode = mode
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard OwnerGate.currentAllows() else {
            refuseOtherAccount()
            return
        }
        if mode == .normal, let other = otherInstance() {
            other.activate(options: [.activateAllWindows])
            NSApp.terminate(nil)
            return
        }

        NSApp.setActivationPolicy(.regular)
        buildMenu()
        buildHome()
        refresh()
        NSApp.activate()

        switch mode {
        case .normal:
            startTimer()
        case .screenshotHome:
            scheduleScreenshot(window: homeWindow, path: mode.screenshotPath!, fitHome: true)
        case .screenshotArming:
            _ = session.lockTapped(now: Date(), duration: .oneMinute, trusted: true)
            refresh()
            armingLabel.stringValue = "Hands off the keys. Locking in 3."
            scheduleScreenshot(window: homeWindow, path: mode.screenshotPath!, fitHome: true)
        case .screenshotLock:
            let chromes = makePanels(duration: .oneMinute, remaining: 60)
            if let panel = chromes.first?.panel {
                scheduleScreenshot(window: panel, path: mode.screenshotPath!, fitHome: false)
            }
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        refresh()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        apply(session.quit())
        return .terminateNow
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showCurrentInterface()
        return false
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if sender === homeWindow {
            NSApp.terminate(nil)
            return false
        }
        apply(session.unlock())
        return true
    }

    private func refuseOtherAccount() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Keyboard Cleaner is not for this account"
        alert.informativeText = "This copy only runs for the macOS user ankan-macbook on this Mac. The keyboard was not turned off."
        alert.runModal()
        NSApp.terminate(nil)
    }

    private func otherInstance() -> NSRunningApplication? {
        let me = ProcessInfo.processInfo.processIdentifier
        return NSRunningApplication.runningApplications(withBundleIdentifier: "com.ankan.keyboardcleaner")
            .first { $0.processIdentifier != me }
    }

    private func buildMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu(title: "Keyboard Cleaner")
        appItem.submenu = appMenu
        appMenu.addItem(withTitle: "About Keyboard Cleaner", action: #selector(showAbout), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "How permissions work", action: #selector(showHelp), keyEquivalent: "")
        appMenu.addItem(.separator())
        let quit = appMenu.addItem(
            withTitle: "Quit Keyboard Cleaner",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        quit.target = NSApp
        NSApp.mainMenu = main
    }

    private func buildHome() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: contentWidth + 48, height: 560),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Keyboard Cleaner"
        window.delegate = self
        window.isReleasedWhenClosed = false
        homeWindow = window

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.detachesHiddenViews = true
        stack.translatesAutoresizingMaskIntoConstraints = false

        let icon = NSImageView()
        icon.image = NSImage(systemSymbolName: "keyboard", accessibilityDescription: "Keyboard")
        icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 36, weight: .regular)
        icon.contentTintColor = .labelColor
        icon.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 44),
            icon.heightAnchor.constraint(equalToConstant: 36),
        ])

        let title = label("Keyboard Cleaner", size: 26, weight: .semibold, color: .labelColor, align: .left)
        let explanation = label(
            "Turns the keyboard off so you can wipe it. The pointer stays on. Click Unlock when you are finished, or wait for the timer.",
            size: 13,
            weight: .regular,
            color: .secondaryLabelColor,
            align: .left
        )

        let durationLabel = label("How long", size: 13, weight: .semibold, color: .labelColor, align: .left)
        let durations = NSSegmentedControl(
            labels: CleanDuration.allCases.map(\.title),
            trackingMode: .selectOne,
            target: nil,
            action: nil
        )
        durations.segmentDistribution = .fillEqually
        durations.selectedSegment = 1
        durationControl = durations

        let arming = label(
            "Hands off the keys. Locking in 3.",
            size: 13,
            weight: .semibold,
            color: .labelColor,
            align: .left
        )
        armingLabel = arming

        let permission = label("Checking permission…", size: 12, weight: .regular, color: .secondaryLabelColor, align: .left)
        permissionLabel = permission
        let openSettings = NSButton(title: "Open Settings", target: self, action: #selector(openSettings))
        openSettings.bezelStyle = .rounded
        openSettings.setContentHuggingPriority(.required, for: .horizontal)
        let permissionRow = NSStackView(views: [permission, openSettings])
        permissionRow.orientation = .horizontal
        permissionRow.alignment = .centerY
        permissionRow.spacing = 8

        let lock = NSButton(title: "Lock keyboard", target: self, action: #selector(lockClicked))
        lock.bezelStyle = .rounded
        lock.controlSize = .large
        lock.font = .systemFont(ofSize: 15, weight: .semibold)
        lock.keyEquivalent = "\r"
        lockButton = lock

        let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancelClicked))
        cancel.bezelStyle = .rounded
        cancel.controlSize = .large
        cancel.keyEquivalent = "\u{1b}"
        cancelButton = cancel

        let safety = label(
            "The keyboard comes back when the timer ends, when you click Unlock, or when you quit. Force Quit brings it back too. Nothing you press is recorded. Only the account ankan-macbook can run this.",
            size: 12,
            weight: .regular,
            color: .secondaryLabelColor,
            align: .left
        )
        let help = NSButton(title: "How permissions work", target: self, action: #selector(showHelp))
        help.isBordered = false
        help.font = .systemFont(ofSize: 12)
        help.contentTintColor = .secondaryLabelColor

        for view in [icon, title, explanation, durationLabel, durations, arming, permissionRow, lock, cancel, safety, help] {
            stack.addArrangedSubview(view)
        }
        stack.setCustomSpacing(4, after: title)
        stack.setCustomSpacing(16, after: explanation)
        stack.setCustomSpacing(16, after: durations)
        stack.setCustomSpacing(16, after: permissionRow)
        stack.setCustomSpacing(14, after: cancelButton)

        window.contentView?.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: window.contentView!.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: window.contentView!.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: window.contentView!.topAnchor, constant: 22),
            stack.widthAnchor.constraint(equalToConstant: contentWidth),
            durations.widthAnchor.constraint(equalTo: stack.widthAnchor),
            permissionRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            lockButton.widthAnchor.constraint(equalTo: stack.widthAnchor),
            lockButton.heightAnchor.constraint(equalToConstant: 36),
            cancelButton.widthAnchor.constraint(equalTo: stack.widthAnchor),
            cancelButton.heightAnchor.constraint(equalToConstant: 34),
        ])

        fitHomeWindow()
        window.makeKeyAndOrderFront(nil)
    }

    private func fitHomeWindow() {
        guard let content = homeWindow.contentView else { return }
        content.layoutSubtreeIfNeeded()
        guard let stack = content.subviews.first as? NSStackView else { return }
        let height = ceil(stack.fittingSize.height) + 44
        homeWindow.setContentSize(NSSize(width: contentWidth + 48, height: height))
        homeWindow.center()
    }

    private func label(
        _ text: String,
        size: CGFloat,
        weight: NSFont.Weight,
        color: NSColor,
        align: NSTextAlignment
    ) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: text)
        field.font = .systemFont(ofSize: size, weight: weight)
        field.textColor = color
        field.alignment = align
        field.preferredMaxLayoutWidth = contentWidth
        return field
    }

    private func startTimer() {
        let timer = Timer(timeInterval: Timing.tick, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.tick()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        if installingLock { return }
        let now = Date()
        let effect = session.tick(now: now, tapEnabled: tapStillOn())
        apply(effect)
        if case .arming(let fireAt, _) = session.phase {
            let remaining = fireAt.timeIntervalSince(now)
            let seconds = max(1, Int(remaining.rounded(.up)))
            armingLabel.stringValue = "Hands off the keys. Locking in \(seconds)."
        }
        if case .locked = session.phase {
            paintCountdown()
        }
    }

    /// Tries once to turn a dropped tap back on before the session counts the miss.
    /// Three misses in a row end the wipe. One miss does not.
    private func tapStillOn() -> Bool {
        guard case .locked = session.phase else { return true }
        if TapPort.shared.isEnabled() { return true }
        TapPort.shared.reenable()
        return TapPort.shared.isEnabled()
    }

    @objc private func lockClicked() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        let trusted = AXIsProcessTrustedWithOptions(options)
        switch session.lockTapped(now: Date(), duration: selectedDuration, trusted: trusted) {
        case .needPermission:
            refresh()
            explainPermission(tapFailed: false)
        case .beginArming:
            refresh()
            armingLabel.stringValue = "Hands off the keys. Locking in \(Timing.armingSeconds)."
        case .none, .installTap, .installFailed, .release:
            break
        }
    }

    @objc private func cancelClicked() {
        apply(session.cancel())
    }

    private func apply(_ effect: CleaningSession.Effect) {
        switch effect {
        case .none, .needPermission, .beginArming:
            break
        case .installTap(let duration):
            installLock(duration: duration)
        case .installFailed:
            refresh()
        case .release(let reason):
            let hadLock = lockResources != nil
            tearDown(reason)
            if reason == .tapLost, hadLock {
                tellUserTheBlockStopped()
            }
        }
    }

    private func installLock(duration: CleanDuration) {
        guard case .arming = session.phase else { return }
        installingLock = true
        defer { installingLock = false }
        guard TapPort.shared.install() else {
            _ = session.tapInstallFailed()
            refresh()
            if !CGPreflightListenEventAccess() {
                _ = CGRequestListenEventAccess()
            }
            explainPermission(tapFailed: true)
            return
        }

        let hardStop = HardStop(after: duration.seconds + Timing.hardStopGraceSeconds)
        let activity = ProcessInfo.processInfo.beginActivity(
            options: [.idleDisplaySleepDisabled, .idleSystemSleepDisabled, .userInitiated],
            reason: "Cleaning the keyboard"
        )
        let chromes = makePanels(duration: duration, remaining: duration.seconds)
        lockResources = LockResources(activity: activity, hardStop: hardStop, chromes: chromes)
        _ = session.tapInstalled(now: Date())
        homeWindow.orderOut(nil)
        installStatusItem()
        paintCountdown()
        NSApp.activate()
        NSSound.beep()
        Log.session.notice("keyboard locked for \(duration.seconds, privacy: .public) seconds")
    }

    private func tearDown(_ reason: CleaningSession.ReleaseReason) {
        guard let resources = lockResources else {
            refresh()
            return
        }
        lockResources = nil
        paintedClock = ""
        TapPort.shared.remove()
        resources.hardStop.cancel()
        ProcessInfo.processInfo.endActivity(resources.activity)
        ModifierReset.postClear()
        for chrome in resources.chromes {
            chrome.panel.orderOut(nil)
            chrome.panel.close()
        }
        removeStatusItem()
        homeWindow.makeKeyAndOrderFront(nil)
        refresh()
        NSSound.beep()
        Log.session.notice("keyboard restored (\(self.reasonText(reason), privacy: .public))")
    }

    private func reasonText(_ reason: CleaningSession.ReleaseReason) -> String {
        switch reason {
        case .timer: "timer"
        case .unlock: "unlock"
        case .quit: "quit"
        case .tapLost: "tap lost"
        case .cancelledArming: "cancelled"
        }
    }

    private func paintCountdown() {
        guard case .locked(let deadline, _, _) = session.phase,
              let resources = lockResources else { return }
        let whole = max(0, Int(deadline.timeIntervalSinceNow.rounded(.up)))
        let text = Timing.clock(whole)
        let clockChanged = text != paintedClock
        if clockChanged {
            paintedClock = text
        }
        for chrome in resources.chromes {
            if clockChanged {
                chrome.countdown.stringValue = text
            }
            chrome.progress.doubleValue = max(0, deadline.timeIntervalSinceNow)
        }
        if clockChanged {
            statusItem?.button?.title = text
        }
    }

    private func makePanels(duration: CleanDuration, remaining: Int) -> [LockChrome] {
        NSScreen.screens.map { screen in
            makePanel(on: screen, duration: duration, remaining: remaining)
        }
    }

    private func makePanel(on screen: NSScreen, duration: CleanDuration, remaining: Int) -> LockChrome {
        let size = NSSize(
            width: min(440, screen.visibleFrame.width - 32),
            height: min(300, screen.visibleFrame.height - 32)
        )
        let origin = NSPoint(
            x: screen.visibleFrame.midX - size.width / 2,
            y: screen.visibleFrame.midY - size.height / 2
        )
        let panel = CoverPanel(
            contentRect: NSRect(origin: origin, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.title = "Keyboard Cleaner"
        panel.isReleasedWhenClosed = false

        let effect = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 22
        effect.layer?.masksToBounds = true
        panel.contentView = effect

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false

        let heading = NSTextField(labelWithString: "Keyboard is off")
        heading.font = .systemFont(ofSize: 18, weight: .semibold)
        heading.textColor = .labelColor

        let countdown = NSTextField(labelWithString: Timing.clock(remaining))
        countdown.font = .monospacedDigitSystemFont(ofSize: 64, weight: .bold)
        countdown.alignment = .center
        countdown.textColor = .labelColor
        countdown.setAccessibilityLabel("Time remaining")

        let detail = NSTextField(wrappingLabelWithString: "Wipe the keys. Click Unlock with the pointer.")
        detail.font = .systemFont(ofSize: 13)
        detail.textColor = .secondaryLabelColor
        detail.alignment = .center
        detail.preferredMaxLayoutWidth = size.width - 48

        let progress = NSProgressIndicator()
        progress.style = .bar
        progress.isIndeterminate = false
        progress.minValue = 0
        progress.maxValue = Double(duration.seconds)
        progress.doubleValue = Double(remaining)
        progress.translatesAutoresizingMaskIntoConstraints = false

        let unlock = ClickButton(title: "Unlock keyboard", target: self, action: #selector(unlockClicked))
        unlock.isBordered = false
        unlock.wantsLayer = true
        unlock.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
        unlock.layer?.cornerRadius = 10
        unlock.contentTintColor = .white
        unlock.attributedTitle = NSAttributedString(
            string: "Unlock keyboard",
            attributes: [
                .foregroundColor: NSColor.white,
                .font: NSFont.systemFont(ofSize: 16, weight: .semibold),
            ]
        )
        unlock.translatesAutoresizingMaskIntoConstraints = false

        let footnote = NSTextField(wrappingLabelWithString: "Quitting Keyboard Cleaner also turns the keyboard back on.")
        footnote.font = .systemFont(ofSize: 11)
        footnote.textColor = .tertiaryLabelColor
        footnote.alignment = .center
        footnote.preferredMaxLayoutWidth = size.width - 48

        for view in [heading, countdown, detail, progress, unlock, footnote] {
            stack.addArrangedSubview(view)
        }
        stack.setCustomSpacing(2, after: heading)
        stack.setCustomSpacing(12, after: detail)
        stack.setCustomSpacing(14, after: progress)

        effect.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: effect.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: effect.trailingAnchor, constant: -24),
            stack.centerYAnchor.constraint(equalTo: effect.centerYAnchor),
            progress.widthAnchor.constraint(equalTo: stack.widthAnchor),
            unlock.widthAnchor.constraint(equalToConstant: min(260, size.width - 80)),
            unlock.heightAnchor.constraint(equalToConstant: 44),
        ])

        panel.makeKeyAndOrderFront(nil)
        return LockChrome(panel: panel, countdown: countdown, progress: progress)
    }

    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        let unlock = menu.addItem(
            withTitle: "Unlock keyboard",
            action: #selector(unlockClicked),
            keyEquivalent: ""
        )
        unlock.target = self
        item.menu = menu
        item.button?.image = NSImage(systemSymbolName: "keyboard", accessibilityDescription: "Keyboard Cleaner")
        item.button?.imagePosition = .imageLeading
        item.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        item.button?.toolTip = "Keyboard is off. Click and choose Unlock."
        statusItem = item
    }

    private func removeStatusItem() {
        if let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
        }
        statusItem = nil
    }

    private func showCurrentInterface() {
        if case .locked = session.phase, let resources = lockResources {
            for chrome in resources.chromes {
                chrome.panel.makeKeyAndOrderFront(nil)
            }
        } else {
            homeWindow.makeKeyAndOrderFront(nil)
        }
        NSApp.activate()
    }

    private var selectedDuration: CleanDuration {
        let cases = CleanDuration.allCases
        let index = durationControl.selectedSegment
        guard cases.indices.contains(index) else { return .oneMinute }
        return cases[index]
    }

    private func refresh() {
        guard homeWindow != nil else { return }
        let ready = if case .ready = session.phase { true } else { false }
        let arming = if case .arming = session.phase { true } else { false }
        durationControl.isEnabled = ready
        lockButton.isHidden = !ready
        lockButton.isEnabled = ready
        lockButton.keyEquivalent = ready ? "\r" : ""
        cancelButton.isHidden = !arming
        cancelButton.isEnabled = arming
        armingLabel.isHidden = !arming
        if AXIsProcessTrusted() {
            permissionLabel.stringValue = "System & App Protection Override is allowed."
            permissionLabel.textColor = .secondaryLabelColor
        } else {
            permissionLabel.stringValue = "Needs System & App Protection Override before the keyboard can turn off."
            permissionLabel.textColor = .systemOrange
        }
    }

    @objc private func unlockClicked() {
        apply(session.unlock())
    }

    @objc private func openSettings() {
        SettingsLink.openProtection()
    }

    @objc private func showAbout() {
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "Keyboard Cleaner",
            .applicationVersion: "1.0",
            .credits: NSAttributedString(
                string: "Turns the keyboard off so you can wipe it. The pointer stays on. Built for ankan-macbook. Key presses are not recorded."
            ),
        ])
    }

    @objc private func showHelp() {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "How to allow Keyboard Cleaner"
        alert.informativeText = """
        Keyboard Cleaner turns the keyboard off while you wipe it. The pointer keeps working.

        The keyboard comes back when you click Unlock, when the timer ends, or when you quit. Force Quit also brings it back, because the block lives only inside this app.

        If macOS interrupts the block for a moment, Keyboard Cleaner turns it back on. It gives up only if the block stays off.

        First time:
        1. If macOS blocks the app, right-click Keyboard Cleaner and choose Open.
        2. Click Lock keyboard.
        3. Allow it under Privacy & Security → System & App Protection Override. On older macOS that list is called Accessibility.
        4. If the lock still fails, also allow it under Privacy & Security → Input Monitoring.
        5. Quit the app, open it again, and click Lock keyboard.

        macOS may show a privacy indicator while the keyboard is off. That means the block is on.

        Nothing you press is recorded or sent anywhere. Only the account ankan-macbook can run this copy.
        """
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Open the setting")
        if alert.runModal() == .alertSecondButtonReturn {
            SettingsLink.openProtection()
        }
    }

    private func explainPermission(tapFailed: Bool) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = tapFailed ? "The keyboard is still on" : "Permission needed"
        alert.informativeText = tapFailed
            ? "macOS did not let Keyboard Cleaner block keys. Allow it under Privacy & Security → System & App Protection Override, and under Input Monitoring if that list is separate. Then quit this app, open it again, and click Lock keyboard."
            : "Allow Keyboard Cleaner under Privacy & Security → System & App Protection Override, then click Lock keyboard again. If the switch was just turned on, quit the app and open it again."
        alert.addButton(withTitle: "Open Settings")
        alert.addButton(withTitle: "Input Monitoring")
        alert.addButton(withTitle: "Not now")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            SettingsLink.openProtection()
        case .alertSecondButtonReturn:
            SettingsLink.openInputMonitoring()
        default:
            break
        }
    }

    private func tellUserTheBlockStopped() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "The keyboard is back on"
        alert.informativeText = "macOS turned the block off before the timer ended. Keys work again. You can start another lock from the window."
        alert.runModal()
    }

    private func scheduleScreenshot(window: NSWindow, path: String, fitHome: Bool) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            if fitHome {
                self.fitHomeWindow()
            }
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            task.arguments = ["-l", String(window.windowNumber), "-o", path]
            do {
                try task.run()
                task.waitUntilExit()
            } catch {
                fputs("screencapture failed: \(error)\n", stderr)
                exit(1)
            }
            guard task.terminationStatus == 0 else {
                fputs("screencapture exit \(task.terminationStatus)\n", stderr)
                exit(task.terminationStatus)
            }
            print("wrote \(path)")
            fflush(stdout)
            NSApp.terminate(nil)
        }
    }
}

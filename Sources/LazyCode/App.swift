import AppKit
import SwiftTerm
import SwiftUI

struct LazyCodeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("Lazy Code", id: "main") {
            ContentView()
                .environmentObject(delegate.state)
                .preferredColorScheme(.dark)
                .frame(minWidth: 900, minHeight: 560)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1440, height: 900)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Agent…") { delegate.state.openPicker() }.keyboardShortcut("t")
                Button("Open Folder…") { delegate.state.chooseFolder() }.keyboardShortcut("o")
                Divider()
                Button("Close Pane") { delegate.state.requestCloseFocusedPane() }.keyboardShortcut("w")
            }
            CommandGroup(after: .sidebar) {
                Button("Toggle Sidebar") { delegate.state.sidebarVisible.toggle() }
                    .keyboardShortcut("b")
                Button("Limits") { delegate.state.togglePanel(.usage) }
                    .keyboardShortcut("l", modifiers: [.command, .shift])
                Button("History") { delegate.state.togglePanel(.history) }
                    .keyboardShortcut("h", modifiers: [.command, .shift])
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let state = AppState()
    private var snapshotSignal: DispatchSourceSignal?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.applicationIconImage = AppIcon.image(size: 512)
        NSApp.activate(ignoringOtherApps: true)
        _ = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.handleKey(event) ?? event
        }
        // `kill -USR1 <pid>` writes the window to ~/Library/Application Support/LazyCode/snapshot.png
        // (lets a script check the UI without screen-recording permission).
        signal(SIGUSR1, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGUSR1, queue: .main)
        source.setEventHandler { Self.writeSnapshot() }
        source.resume()
        snapshotSignal = source
        _ = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            self?.trackFocus(event)
            return event
        }
    }

    /// App shortcuts win over the terminal (which would otherwise swallow ⌘-keys).
    private func handleKey(_ event: NSEvent) -> NSEvent? {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if state.picker != nil, event.keyCode == 53 { // Esc
            state.picker = nil
            return nil
        }
        if flags == .command {
            switch key {
            case "t": state.openPicker(); return nil
            case "o": state.chooseFolder(); return nil
            case "w":
                if state.picker != nil { state.picker = nil } else { state.requestCloseFocusedPane() }
                return nil
            case "1", "2", "3", "4", "5", "6", "7", "8", "9":
                state.select(index: Int(key)! - 1)
                return nil
            default: break
            }
        }
        if flags == .command, key == "b" {
            state.sidebarVisible.toggle()
            return nil
        }
        if flags == [.command, .shift], key == "l" || key == "h" {
            state.togglePanel(key == "l" ? .usage : .history)
            return nil
        }
        if flags == [.command, .shift], key == "]" || key == "[" {
            state.cycle(forward: key == "]")
            return nil
        }
        return event
    }

    private func trackFocus(_ event: NSEvent) {
        guard let content = event.window?.contentView,
              var view = content.hitTest(content.convert(event.locationInWindow, from: nil)) else { return }
        while !(view is LocalProcessTerminalView) {
            guard let parent = view.superview else { return }
            view = parent
        }
        for group in state.groups {
            if let session = group.panes.first(where: { $0.terminal === view }) {
                group.focusedID = session.id
                if state.selectedGroupID != group.id { state.selectedGroupID = group.id }
                return
            }
        }
    }

    private static func writeSnapshot() {
        guard let window = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }),
              let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?
            .write(to: AppPaths.support.appendingPathComponent("snapshot.png"))
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let running = state.runningCount
        if running > 0 {
            let alert = NSAlert()
            alert.messageText = "\(running) session(s) still running"
            alert.informativeText = "Quitting stops them. Claude Code sessions resume next time Lazy Code opens."
            alert.addButton(withTitle: "Quit")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return .terminateCancel }
        }
        state.save()
        state.closeAll()
        return .terminateNow
    }
}

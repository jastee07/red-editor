import AppKit

final class Delegate: NSObject, NSApplicationDelegate {
    lazy var editor = Editor(frame: NSRect(x: 0, y: 0, width: 1280, height: 760))
    var window: NSWindow!
    func applicationDidFinishLaunching(_ notification: Notification) {
        let screen = NSScreen.main?.visibleFrame ?? editor.frame
        let rect = NSRect(x: 0, y: 0, width: min(1540, screen.width - 32), height: min(940, screen.height - 55))
        window = NSWindow(
            contentRect: rect, styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered,
            defer: false)
        window.title = "Red Cuts"
        window.contentMinSize = NSSize(width: 1000, height: 610)
        window.acceptsMouseMovedEvents = true
        window.contentView = editor
        window.appearance = NSAppearance(named: .darkAqua)
        window.isReleasedWhenClosed = false
        window.center()
        window.setFrameAutosaveName("RedCutsWindow")
        let menu = NSMenu()
        let appMenu = NSMenu()
        add(appMenu, "Keyboard Shortcuts…", #selector(showShortcuts), ",")
        appMenu.addItem(.separator())
        appMenu.addItem(
            withTitle: "Quit Red Cuts", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = appMenu
        let file = NSMenu(title: "File")
        add(file, "New Video…", #selector(newVideo))
        add(file, "Open…", #selector(openVideo))
        add(file, "All Videos", #selector(allVideos))
        file.addItem(.separator())
        add(file, "Add Footage…", #selector(addFootage))
        add(file, "Export…", #selector(exportVideo))
        menu.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = file
        let edit = NSMenu(title: "Edit")
        for (name, action, key) in [
            ("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"),
            ("Select All", "selectAll:", "a"),
        ] {
            edit.addItem(withTitle: name, action: NSSelectorFromString(action), keyEquivalent: key)
        }
        menu.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = edit
        let view = NSMenu(title: "View")
        add(view, "Show or Hide Next Step", #selector(nextStep))
        menu.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = view
        NSApp.mainMenu = menu
        #if !LAYOUT_TEST
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        #endif
        let path =
            CommandLine.arguments.dropFirst().first ?? UserDefaults.standard.string(forKey: "redCutsLastProject")
        if let path, FileManager.default.fileExists(atPath: path + "/.red/project.json") {
            editor.open(URL(fileURLWithPath: path, isDirectory: true))
        } else {
            let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Red")
            let projects =
                (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil))?.filter
            {
                FileManager.default.fileExists(atPath: $0.appendingPathComponent(".red/project.json").path)
            } ?? []
            if projects.count == 1 { editor.open(projects[0]) }
        }
    }
    private func add(_ menu: NSMenu, _ title: String, _ action: Selector, _ key: String = "") {
        menu.addItem(withTitle: title, action: action, keyEquivalent: key).target = self
    }
    @objc func showShortcuts() { editor.showShortcuts() }
    @objc func newVideo() { editor.newProject() }
    @objc func openVideo() { editor.openPanel() }
    @objc func allVideos() { editor.showWelcome() }
    @objc func addFootage() { editor.importMedia() }
    @objc func exportVideo() { editor.export() }
    @objc func nextStep() { editor.toggleSteps() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { editor.stop() }
}
let app = NSApplication.shared
let delegate = Delegate()
#if LAYOUT_TEST
    app.setActivationPolicy(.prohibited)
    DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
        guard let window = delegate.window, window.contentView === delegate.editor else {
            fatalError("Missing window")
        }
        window.layoutIfNeeded()
        print("Loaded", window.title, delegate.editor.source.length, delegate.editor.program.length)
        precondition(delegate.editor.source.length > 0 && delegate.editor.program.length > 0)
        exit(0)
    }
#else
    app.setActivationPolicy(.regular)
#endif
app.delegate = delegate
app.run()

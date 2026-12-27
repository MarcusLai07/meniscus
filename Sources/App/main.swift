// Meniscus, stages 1 and 2 (docs/ENGINE.md §6): a themed backdrop behind the real menu
// bar items, one status pill over Battery, Control Center and Clock, a cover over the app
// menus with a "⋯" button that opens them, covers over the items the person hides with a
// reveal bar below, and microphone and camera lights where nothing blocks them. Other apps'
// items stay real.
//
// Background-only: a click on our windows must not make us the front app, or the bar would
// show our menus instead of the user's app (research 005 B). Quit with Ctrl-C, or from the
// pill's right-click menu.

import AppKit
import Engine

setbuf(stdout, nil)
// A second process of ours, only to be asked about anew: before anything of an app begins.
if let status = SecondAsk.status(CommandLine.arguments) { exit(status) }
let application = NSApplication.shared
application.setActivationPolicy(.prohibited)
let controller = MainActor.assumeIsolated { AppController() }
application.delegate = controller

// Never seen on the bar, since only an ordinary app shows its menus there, but its shortcuts work wherever the keyboard
// is ours: the settings window and the player. ⌘Q is left out, as it would be meant for the app in front.
application.mainMenu = {
    let main = NSMenu()
    func add(_ title: String, _ items: [(String, Selector, String)]) {
        let menu = NSMenu(title: title)
        for (name, action, key) in items { menu.addItem(withTitle: name, action: action, keyEquivalent: key) }
        main.addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = menu
    }
    add("Meniscus", [("Close", #selector(NSWindow.performClose(_:)), "w")])
    add("Edit", [("Undo", Selector(("undo:")), "z"), ("Redo", Selector(("redo:")), "Z"), ("Cut", #selector(NSText.cut(_:)), "x"),
                 ("Copy", #selector(NSText.copy(_:)), "c"), ("Paste", #selector(NSText.paste(_:)), "v"), ("Select All", #selector(NSText.selectAll(_:)), "a")])
    return main
}()

// Quit cleanly on Ctrl-C, kill, or the terminal closing, so the battery history is saved and a hidden macOS Dock put back.
var signalSources: [DispatchSourceSignal] = []
for number in [SIGINT, SIGTERM, SIGHUP, SIGQUIT] {
    signal(number, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
    source.setEventHandler { NSApp.terminate(nil) }
    source.resume()
    signalSources.append(source)
}

application.run()

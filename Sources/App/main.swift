// menubar-fluid, stages 1 and 2 (docs/ENGINE.md §6): a themed backdrop behind the real menu
// bar items, one status pill over Battery, Control Center and Clock, a cover over the app
// menus with a "⋯" button that opens them, covers over the items the person hides with a
// reveal bar below, and microphone and camera lights where nothing blocks them. Other apps'
// items stay real.
//
// Background-only: a click on our windows must not make us the front app, or the bar would
// show our menus instead of the user's app (research 005 B). Quit with Ctrl-C, or from the
// pill's right-click menu.

import AppKit

setbuf(stdout, nil)
let application = NSApplication.shared
application.setActivationPolicy(.prohibited)
let controller = MainActor.assumeIsolated { AppController() }
application.delegate = controller

// Quit cleanly on Ctrl-C or kill, so the battery history is saved.
var signalSources: [DispatchSourceSignal] = []
for number in [SIGINT, SIGTERM] {
    signal(number, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
    source.setEventHandler { NSApp.terminate(nil) }
    source.resume()
    signalSources.append(source)
}

application.run()

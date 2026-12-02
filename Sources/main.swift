import AppKit

let application = NSApplication.shared
let delegate = ReaderApp(root: Bundle.main.resourceURL!)
application.setActivationPolicy(.regular)
application.delegate = delegate
application.run()

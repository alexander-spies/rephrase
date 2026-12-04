import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
// `NSApplication.delegate` is weak; this top-level constant keeps the delegate alive.
let delegate = AppDelegate()
app.delegate = delegate
app.run()

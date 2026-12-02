import AppKit

// Entry point. The app object and its delegate are created here instead of through `@main`,
// so that launching the executable directly behaves exactly like launching it from Finder.
MainActor.assumeIsolated {
    let application = NSApplication.shared
    let delegate = AppDelegate()
    application.delegate = delegate
    application.run()
}

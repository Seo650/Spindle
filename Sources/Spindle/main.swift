import AppKit

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    #if DEBUG
    let check = SelfCheck(arguments: CommandLine.arguments)
    let delegate = AppDelegate(env: check?.env ?? .live)
    if let check { delegate.afterLaunch = { check.run($0) } }
    #else
    let delegate = AppDelegate(env: .live)
    #endif
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
}

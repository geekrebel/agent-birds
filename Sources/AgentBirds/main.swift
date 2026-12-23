import Foundation

switch CommandLine.arguments.dropFirst().first {
case "hook":
    Hook.run()
    exit(0)
case "hook-gemini":
    GeminiHook.run()
    exit(0)
case "install-hooks":
    Installer.install()
case "uninstall-hooks":
    Installer.uninstall()
case "demo":
    Demo.write()
case "clear-demo":
    Demo.clear()
case "calls":
    // agentbirds calls [bird-id|name] [--wav DIR]: play (or save) the bird calls.
    let args = Array(CommandLine.arguments.dropFirst(2))
    let wavDir = args.firstIndex(of: "--wav").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }
    let want = args.first { !$0.hasPrefix("--") && $0 != wavDir }?.lowercased()
    let picks = birdRoster.filter { want == nil || $0.id == want || $0.name.lowercased() == want }
    for b in picks {
        let samples = BirdCall.render(BirdCall.notes(for: b.id))
        if let dir = wavDir {
            try? BirdCall.wav(samples).write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(b.id).wav"))
            print("\(b.name) (\(b.id)): \(String(format: "%.1f", Double(samples.count) / 44_100))s")
        } else {
            print("\(b.name) (\(b.id))")
            MainActor.assumeIsolated { BirdCall.play(b.id) }
            RunLoop.main.run(until: Date().addingTimeInterval(Double(samples.count) / 44_100 + 0.6))
        }
    }
case "settings":
    // Opens the Settings window of the running overlay.
    DistributedNotificationCenter.default().postNotificationName(.openAgentBirdsSettings, object: nil, userInfo: nil, deliverImmediately: true)
case "ask-accessibility":
    // Puts agentbirds in the Accessibility list, switched off, and shows the macOS prompt.
    FocusWatch.requestPermission()
    Thread.sleep(forTimeInterval: 2)
case "help", "-h", "--help":
    print("""
    agentbirds                 run the floating overlay
    agentbirds install-hooks   copy binary to ~/.agent-birds/bin and add Claude Code hooks
    agentbirds uninstall-hooks remove the hooks again
    agentbirds demo            write fake sessions to preview the overlay
    agentbirds clear-demo      remove the fake sessions
    agentbirds settings        open the Settings window (the overlay must be running)
    agentbirds ask-accessibility  ask macOS for the Accessibility permission
    agentbirds calls [bird]    play each pet's bird call (or one: e.g. calls galah)
    """)
default:
    MainActor.assumeIsolated { runApp() }
}

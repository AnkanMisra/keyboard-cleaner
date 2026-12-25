import AppKit

@main
enum Main {
    static func main() {
        let arguments = CommandLine.arguments
        if arguments.contains("--self-test") {
            exit(SelfTest.run())
        }
        if arguments.contains("--tap-probe") {
            exit(TapProbe.run())
        }
        #if KC_DEV_TOOLS
        if arguments.contains("--tap-fire") {
            exit(TapFire.run())
        }
        if arguments.contains("--edge-live") {
            exit(EdgeLive.run())
        }
        #endif

        let app = NSApplication.shared
        let delegate = AppDelegate(mode: LaunchMode.parse(arguments))
        app.delegate = delegate
        app.run()
    }
}

import AppKit
import Foundation

final class AppLauncherDelegate: NSObject, NSApplicationDelegate {
    private let arguments: [String]
    private var runnerProcess: Process?

    init(arguments: [String]) {
        self.arguments = arguments
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let executable = arguments.first else {
            NSLog("Token Workshed 0.3.0 IDE launcher did not receive an executable path.")
            NSApplication.shared.terminate(nil)
            return
        }

        let appDirectory = URL(fileURLWithPath: executable).deletingLastPathComponent()
        let nativeUI = appDirectory.appendingPathComponent("token-workshed-native-ui")
        guard FileManager.default.isExecutableFile(atPath: nativeUI.path) else {
            NSLog("Token Workshed IDE Companion is missing its native UI helper.")
            NSApplication.shared.terminate(nil)
            return
        }
        let process = Process()
        process.executableURL = nativeUI
        process.arguments = [
            "--api-base", ProcessInfo.processInfo.environment["TOKEN_WORKSHED_IDE_API_BASE"] ?? "http://127.0.0.1:7872",
            "--server-url", ProcessInfo.processInfo.environment["TOKEN_WORKSHED_IDE_SERVER_URL"] ?? "http://127.0.0.1:8010",
            "--initial-page", "chat",
            "--ide-companion",
        ] + Array(arguments.dropFirst())
        process.environment = ProcessInfo.processInfo.environment
        process.terminationHandler = { _ in
            DispatchQueue.main.async {
                NSApplication.shared.terminate(nil)
            }
        }

        do {
            runnerProcess = process
            try process.run()
        } catch {
            runnerProcess = nil
            NSLog("Could not start Token Workshed IDE Companion: %@", error.localizedDescription)
            NSApplication.shared.terminate(nil)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let process = runnerProcess, process.isRunning {
            process.terminate()
        }
    }
}

let application = NSApplication.shared
application.setActivationPolicy(.regular)
let launcherDelegate = AppLauncherDelegate(arguments: CommandLine.arguments)
application.delegate = launcherDelegate
application.activate(ignoringOtherApps: true)
application.run()

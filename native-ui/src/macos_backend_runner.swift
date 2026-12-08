import Darwin
import Foundation

private struct Selection {
    let appBundle: URL
    let source: URL
    let sourceKind: String
    let python: URL?
    let pythonKind: String?
    let developerMode: Bool
}
private func isManagerSource(_ url: URL) -> Bool {
    FileManager.default.fileExists(
        atPath: url.appendingPathComponent("token_workshed_nextcore/desktop_ui.py").path
    )
}

private func selectRuntime(_ environment: [String: String]) -> Selection? {
    guard let argumentZero = CommandLine.arguments.first else { return nil }
    let runnerURL = URL(fileURLWithPath: argumentZero).standardizedFileURL
    let appBundle = runnerURL
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
    let resources = appBundle.appendingPathComponent("Contents/Resources", isDirectory: true)
    let buildKind = Bundle(url: appBundle)?.object(forInfoDictionaryKey: "TokenWorkshedBuildKind") as? String
        ?? "release"
    let developerMode = buildKind == "development"
        && environment["TOKEN_WORKSHED_DEVELOPER_MODE"] == "1"
    let installRootPath = buildKind == "isolated-test"
        ? environment["TOKEN_WORKSHED_INSTALL_ROOT"] ?? "/Library/Application Support/token-workshed-0.3.0"
        : "/Library/Application Support/token-workshed-0.3.0"
    let installRoot = URL(
        fileURLWithPath: installRootPath,
        isDirectory: true
    )

    var sourceCandidates: [(URL, String)] = []
    if developerMode, let override = environment["TOKEN_WORKSHED_SOURCE_DIR"] {
        sourceCandidates.append((URL(fileURLWithPath: override, isDirectory: true), "developer"))
    }
    sourceCandidates.append((resources.appendingPathComponent("source", isDirectory: true), "bundle"))
    sourceCandidates.append((installRoot.appendingPathComponent("source", isDirectory: true), "installed"))
    guard let (source, sourceKind) = sourceCandidates.first(where: { isManagerSource($0.0) }) else {
        return nil
    }

    var pythonCandidates: [(URL, String)] = []
    if developerMode, let override = environment["TOKEN_WORKSHED_PYTHON_BIN"] {
        pythonCandidates.append((URL(fileURLWithPath: override), "developer"))
    }
    pythonCandidates.append((
        resources.appendingPathComponent("runtime/.venv/bin/python3"),
        "bundle"
    ))
    pythonCandidates.append((
        installRoot.appendingPathComponent("runtime/.venv/bin/python3"),
        "installed"
    ))
    let python = pythonCandidates.first {
        FileManager.default.isExecutableFile(atPath: $0.0.path)
    }

    return Selection(
        appBundle: appBundle,
        source: source,
        sourceKind: sourceKind,
        python: python?.0,
        pythonKind: python?.1,
        developerMode: developerMode
    )
}

private func runProbe(_ python: URL, source: URL, code: String) -> Bool {
    let process = Process()
    process.executableURL = python
    process.arguments = ["-c", code]
    var environment = ProcessInfo.processInfo.environment
    environment["PYTHONPATH"] = source.path
    environment["PYTHONDONTWRITEBYTECODE"] = "1"
    process.environment = environment
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    do {
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus == 0
    } catch {
        return false
    }
}

private func printDiagnostics(_ selection: Selection) {
    let payload: [String: Any] = [
        "app_bundle": selection.appBundle.path,
        "developer_mode": selection.developerMode,
        "python": selection.python?.path as Any? ?? NSNull(),
        "python_kind": selection.pythonKind as Any? ?? NSNull(),
        "source": selection.source.path,
        "source_kind": selection.sourceKind,
        "working_directory": FileManager.default.currentDirectoryPath,
    ]
    guard
        let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]),
        let text = String(data: data, encoding: .utf8)
    else {
        fputs("Could not encode runner diagnostics.\n", stderr)
        exit(70)
    }
    print(text)
}

guard let selection = selectRuntime(ProcessInfo.processInfo.environment) else {
    fputs("Token Workshed manager source is missing from this app and its installed support directory.\n", stderr)
    exit(78)
}

guard FileManager.default.changeCurrentDirectoryPath(selection.source.path) else {
    fputs("Could not enter the selected Token Workshed manager source directory.\n", stderr)
    exit(78)
}

if CommandLine.arguments.dropFirst().contains("--diagnostics-json") {
    printDiagnostics(selection)
    exit(0)
}

guard let python = selection.python else {
    fputs("Token Workshed Python runtime is missing from this app and its installed support directory.\n", stderr)
    exit(78)
}

let arguments = Array(CommandLine.arguments.dropFirst())
let isScheduler = arguments.first == "--agent-scheduler"
let moduleName = isScheduler ? "token_workshed_nextcore.agent.scheduler" : "token_workshed_nextcore.desktop_ui"
let allowsManagerOnlyStart = arguments.contains("--no-model-autostart")
let canRunManager = runProbe(
    python,
    source: selection.source,
    code: "import sys; import token_workshed_nextcore.desktop_ui; raise SystemExit(sys.version_info[:2] != (3, 12))"
)
let hasPinnedSGLang = runProbe(
    python,
    source: selection.source,
    code: "import sys, importlib.util; from importlib.metadata import version; raise SystemExit(0 if sys.version_info[:2] == (3, 12) and version('sglang') == '0.5.22' and importlib.util.find_spec('sglang') is not None else 1)"
)

guard canRunManager && (allowsManagerOnlyStart || hasPinnedSGLang) else {
    if !canRunManager {
        fputs("The packaged Python runtime cannot import the Workshed manager. Reinstall the Token Workshed runtime.\n", stderr)
    } else {
        fputs("The installed SGLang runtime is missing or is not the pinned 0.5.22 build.\n", stderr)
    }
    exit(78)
}

var environment = ProcessInfo.processInfo.environment
if !selection.developerMode {
    environment.removeValue(forKey: "TOKEN_WORKSHED_PYTHON_BIN")
}
// The manager source is sealed inside the signed app bundle. Python bytecode
// written there after signing invalidates the bundle resource seal.
environment["PYTHONDONTWRITEBYTECODE"] = "1"
let inheritedPythonPath = selection.developerMode ? environment["PYTHONPATH"] ?? "" : ""
environment["PYTHONPATH"] = selection.source.path
    + (inheritedPythonPath.isEmpty ? "" : ":" + inheritedPythonPath)
environment["TOKEN_WORKSHED_SOURCE_DIR"] = selection.source.path
environment["TOKEN_WORKSHED_APP_BUNDLE"] = selection.appBundle.path
if let bundleID = Bundle(url: selection.appBundle)?.bundleIdentifier {
    environment["TOKEN_WORKSHED_APP_BUNDLE_ID"] = environment["TOKEN_WORKSHED_APP_BUNDLE_ID"] ?? bundleID
}
environment["TOKEN_WORKSHED_NATIVE_UI_BIN"] = environment["TOKEN_WORKSHED_NATIVE_UI_BIN"]
    ?? selection.appBundle.appendingPathComponent(
        "Contents/Helpers/Workshed UI.app/Contents/MacOS/token-workshed-native-ui"
    ).path
for (key, value) in environment {
    setenv(key, value, 1)
}

let pythonArguments = [python.path, "-m", moduleName] + arguments.filter { $0 != "--agent-scheduler" }
var argv = pythonArguments.map { strdup($0) }
argv.append(nil)
let result = python.path.withCString { executable in
    argv.withUnsafeMutableBufferPointer { arguments in
        Darwin.execv(executable, arguments.baseAddress!)
    }
}
if result != 0 {
    fputs("Could not start the packaged Python manager: \(String(cString: strerror(errno)))\n", stderr)
    exit(127)
}

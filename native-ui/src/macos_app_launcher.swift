import AppKit
import CoreFoundation
import Darwin
import Foundation
import Security
import SwiftUI

private enum WorkshedPage: String, CaseIterable, Identifiable, Hashable {
    case agent = "agent"
    case models = "models"
    case server = "server"
    case community = "community"
    case workshed = "workshed"
    case crew = "crew"
    case runtime = "runtime"
    case terminal = "terminal"
    case settings = "settings"
    case about = "about"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .agent: "Workshed-Agent"
        case .models: "Models"
        case .server: "Server"
        case .community: "Hugging Face"
        case .workshed: "Workshed"
        case .crew: "Workshed Crew"
        case .runtime: "Runtime & Agent"
        case .terminal: "Terminal"
        case .settings: "Settings"
        case .about: "About"
        }
    }

    var symbol: String {
        switch self {
        case .agent: "bubble.left.and.text.bubble.right"
        case .models: "square.stack.3d.up"
        case .server: "server.rack"
        case .community: "person.3"
        case .workshed: "hammer"
        case .crew: "person.3.sequence"
        case .runtime: "slider.horizontal.3"
        case .terminal: "terminal"
        case .settings: "gearshape"
        case .about: "info.circle"
        }
    }

    static func initial(from arguments: [String]) -> Self {
        guard let index = arguments.firstIndex(of: "--initial-page"),
              arguments.indices.contains(index + 1) else {
            return .agent
        }
        let code = arguments[index + 1].lowercased()
        return switch code {
        case "models", "model", "model-settings": Self.models
        case "server", "server-settings": Self.server
        case "community": Self.community
        case "workshed", "workshop", "quantize", "quantization": Self.workshed
        case "crew", "workshed-crew": Self.crew
        case "runtime", "runtime-agent", "agent": Self.runtime
        case "logs", "log", "terminal": Self.terminal
        case "settings", "app-settings": Self.settings
        case "about": Self.about
        default: Self.agent
        }
    }
}

private enum GPUTelemetrySudoersRepairAssessment {
    case none
    case repair([String])
    case migrateLegacyRule
    case blocked(String)
}

private struct CrewMember: Decodable, Identifiable {
    let agentId: String
    let required: Bool

    var id: String { agentId }
}

private struct CrewAgent: Decodable, Identifiable {
    let id: String
    let name: String
    let kind: String
    let status: String
    let capabilities: [String]
}

private struct CrewBot: Decodable, Identifiable {
    let id: String
    let name: String
    let description: String
    let instructions: String
    let starters: [String]
    let knowledgeFiles: [String]
    let toolScopes: [String]
    let members: [CrewMember]
    let coordinatorAgentId: String
    let executionLocation: String?
    let environmentProfile: CrewEnvironmentProfile?
    let environmentSettings: CrewBotEnvironmentSettings?
    let managedInstance: CrewBotManagedInstance?
    let revision: Int
}

private struct CrewBotEnvironmentSettings: Decodable {
    let schemaVersion: String
    let resources: CrewBotResourceAllocation
    let permissions: CrewBotPermissions
}

private struct CrewBotResourceAllocation: Decodable {
    let cpuCount: Int
    let memoryMiB: Int
    let diskGiB: Int
}

private struct CrewBotPermissions: Decodable {
    let networkMode: String
    let hostMounts: Bool
    let hostCredentials: Bool
}

private struct CrewBotManagedInstance: Decodable {
    let instanceId: String?
    let state: String
    let error: String?
    let operationId: String?
}

private struct CrewExecutionLocation: Decodable, Identifiable {
    let id: String
    let label: String
    let available: Bool
    let reason: String
}

private struct CrewEnvironmentProfile: Decodable, Identifiable {
    let id: String
    let version: Int
    let executionLocation: String
    let label: String
    let operatingSystem: String
    let architecture: String
    let availableTools: [String]
    let resourceLimits: [String: Int?]
    let available: Bool
    let reason: String

    var selectionID: String { "\(id)@\(version)" }
}

private struct CrewBotExecutionCatalog: Decodable {
    let locations: [CrewExecutionLocation]
    let environmentProfiles: [CrewEnvironmentProfile]
    let note: String
}

private struct CrewExecutionCapability: Decodable {
    let botExecution: CrewBotExecutionCatalog?
}

private struct CrewTask: Decodable, Identifiable {
    let id: String
    let botId: String
    let title: String
    let prompt: String
    let state: String
    let result: String
    let error: String
    let memberStatus: [String: String]
}

private struct CrewChatConversation: Codable, Identifiable {
    let id: UUID
    let botID: String
    var title: String
    var messages: [NativeChatMessage]
    var updatedAt: Date

    init(id: UUID = UUID(), botID: String, title: String = "New chat", messages: [NativeChatMessage] = [], updatedAt: Date = .now) {
        self.id = id
        self.botID = botID
        self.title = title
        self.messages = messages
        self.updatedAt = updatedAt
    }
}

private struct CrewDashboard: Decodable {
    let bots: [CrewBot]
    let tasks: [CrewTask]
    let agents: [CrewAgent]
    let executionCapability: CrewExecutionCapability?
}

private struct NativeRecord: Identifiable {
    let id: String
    let data: [String: Any]

    init(_ data: [String: Any]) {
        self.data = data
        id = data["id"] as? String ?? UUID().uuidString
    }

    var name: String {
        let candidate = data["name"] as? String ?? data["work_order_name"] as? String ?? ""
        return candidate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Untitled work order" : candidate
    }
    var state: String { data["state"] as? String ?? data["status"] as? String ?? "ready" }
}

private struct WorkflowDraftStep: Identifiable {
    let id = UUID()
    var kind: String
    var limit: Int
    var language: String
}

private struct WorkflowDraftRunStep: Identifiable {
    let index: Int
    let kind: String
    let output: String
    var id: Int { index }
}

private struct SavedWorkflowDraft: Identifiable {
    let id: String
    let title: String
    let updatedAt: String
}

private struct NativeChatMessage: Codable, Identifiable {
    let id: UUID
    let role: String
    var content: String
    var handoffTaskID: String?
    var handoffState: String?

    init(
        id: UUID = UUID(),
        role: String,
        content: String,
        handoffTaskID: String? = nil,
        handoffState: String? = nil
    ) {
        self.id = id
        self.role = role
        self.content = content
        self.handoffTaskID = handoffTaskID
        self.handoffState = handoffState
    }
}

private enum AgentProgressState: String, Equatable {
    case active
    case complete
    case failed
}

private struct AgentProgressStep: Identifiable, Equatable {
    let id: UUID
    let key: String
    var title: String
    var state: AgentProgressState

    init(id: UUID = UUID(), key: String, title: String, state: AgentProgressState) {
        self.id = id
        self.key = key
        self.title = title
        self.state = state
    }
}

private struct NativeChatConversation: Codable, Identifiable {
    let id: UUID
    var title: String
    var messages: [NativeChatMessage]
    var updatedAt: Date

    init(id: UUID = UUID(), title: String = "New Chat", messages: [NativeChatMessage] = [], updatedAt: Date = .now) {
        self.id = id
        self.title = title
        self.messages = messages
        self.updatedAt = updatedAt
    }

    var lastMessagePreview: String {
        messages.last?.content ?? "Empty conversation"
    }
}

private struct AppleSiliconTemperatureSample: Sendable {
    let celsius: Double?
    let sensorCount: Int
    let detail: String
}

/// Reads the SoC die temperatures surfaced by Apple's HID event system.
/// The relevant IOKit entry points are private, so resolve them dynamically
/// and leave the dashboard usable when a future macOS version changes them.
private final class AppleSiliconTemperatureReader: @unchecked Sendable {
    private typealias CreateClient = @convention(c) (CFAllocator?) -> OpaquePointer?
    private typealias SetMatching = @convention(c) (OpaquePointer, CFDictionary) -> Void
    private typealias CopyServices = @convention(c) (OpaquePointer) -> OpaquePointer?
    private typealias CopyProperty = @convention(c) (OpaquePointer, CFString) -> OpaquePointer?
    private typealias CopyEvent = @convention(c) (OpaquePointer, Int32, UInt64, Int64) -> OpaquePointer?
    private typealias GetFloatValue = @convention(c) (OpaquePointer, Int32) -> Double

    private struct Functions {
        let createClient: CreateClient
        let setMatching: SetMatching
        let copyServices: CopyServices
        let copyProperty: CopyProperty
        let copyEvent: CopyEvent
        let getFloatValue: GetFloatValue
    }

    static let shared = AppleSiliconTemperatureReader()

    private static let functions: Functions? = {
        guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY) else {
            return nil
        }
        func resolve<T>(_ name: String, as type: T.Type) -> T? {
            guard let raw = dlsym(handle, name) else { return nil }
            return unsafeBitCast(raw, to: type)
        }
        guard let createClient = resolve("IOHIDEventSystemClientCreate", as: CreateClient.self),
              let setMatching = resolve("IOHIDEventSystemClientSetMatching", as: SetMatching.self),
              let copyServices = resolve("IOHIDEventSystemClientCopyServices", as: CopyServices.self),
              let copyProperty = resolve("IOHIDServiceClientCopyProperty", as: CopyProperty.self),
              let copyEvent = resolve("IOHIDServiceClientCopyEvent", as: CopyEvent.self),
              let getFloatValue = resolve("IOHIDEventGetFloatValue", as: GetFloatValue.self) else {
            return nil
        }
        return Functions(
            createClient: createClient,
            setMatching: setMatching,
            copyServices: copyServices,
            copyProperty: copyProperty,
            copyEvent: copyEvent,
            getFloatValue: getFloatValue
        )
    }()

    private let lock = NSLock()
    private var client: OpaquePointer?
    private var services: CFArray?
    private var dieSensors: [(service: OpaquePointer, name: String)] = []
    private var lastDiscoveryAt = 0.0
    private var lastSampleAt = 0.0
    private var cachedSample = AppleSiliconTemperatureSample(
        celsius: nil,
        sensorCount: 0,
        detail: "Waiting for Apple Silicon temperature sensors…"
    )

    private init() {}

    func sample() -> AppleSiliconTemperatureSample {
        lock.lock()
        defer { lock.unlock() }

        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastSampleAt >= 1 else { return cachedSample }
        lastSampleAt = now

        guard let functions = Self.functions else {
            cachedSample = AppleSiliconTemperatureSample(
                celsius: nil,
                sensorCount: 0,
                detail: "macOS temperature sensors are unavailable"
            )
            return cachedSample
        }

        if client == nil {
            guard let newClient = functions.createClient(kCFAllocatorDefault) else {
                cachedSample = AppleSiliconTemperatureSample(
                    celsius: nil,
                    sensorCount: 0,
                    detail: "Could not open the Apple Silicon temperature sensor service"
                )
                return cachedSample
            }
            client = newClient
            let matching = ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5] as NSDictionary
            functions.setMatching(newClient, matching as CFDictionary)
        }

        if services == nil || now - lastDiscoveryAt >= 60 {
            discoverDieSensors(functions: functions, now: now)
        }

        guard !dieSensors.isEmpty else {
            cachedSample = AppleSiliconTemperatureSample(
                celsius: nil,
                sensorCount: 0,
                detail: "No Apple Silicon SoC die sensors were found"
            )
            return cachedSample
        }

        var values: [Double] = []
        values.reserveCapacity(dieSensors.count)
        for sensor in dieSensors {
            guard let event = functions.copyEvent(sensor.service, 15, 0, 0) else { continue }
            let celsius = functions.getFloatValue(event, 15 << 16)
            Self.release(event)
            if celsius.isFinite, (0...120).contains(celsius) {
                values.append(celsius)
            }
        }

        guard let hottest = values.max() else {
            cachedSample = AppleSiliconTemperatureSample(
                celsius: nil,
                sensorCount: 0,
                detail: "Apple Silicon die temperature events are temporarily unavailable"
            )
            return cachedSample
        }

        cachedSample = AppleSiliconTemperatureSample(
            celsius: hottest,
            sensorCount: values.count,
            detail: "Apple Silicon SoC · peak of \(values.count) live die sensors"
        )
        return cachedSample
    }

    private func discoverDieSensors(functions: Functions, now: Double) {
        lastDiscoveryAt = now
        guard let client,
              let servicesPointer = functions.copyServices(client) else {
            services = nil
            dieSensors = []
            return
        }

        let copiedServices = Unmanaged<CFArray>
            .fromOpaque(UnsafeRawPointer(servicesPointer))
            .takeRetainedValue()
        services = copiedServices
        var discovered: [(service: OpaquePointer, name: String)] = []
        for index in 0..<CFArrayGetCount(copiedServices) {
            guard let rawService = CFArrayGetValueAtIndex(copiedServices, index) else { continue }
            let service = unsafeBitCast(rawService, to: OpaquePointer.self)
            guard let productPointer = functions.copyProperty(service, "Product" as CFString) else { continue }
            let product = Unmanaged<CFString>
                .fromOpaque(UnsafeRawPointer(productPointer))
                .takeRetainedValue() as String
            let normalized = product.lowercased()
            guard normalized.contains("pmu"), normalized.contains("tdie") else { continue }
            discovered.append((service, product))
        }
        dieSensors = discovered
    }

    private static func release(_ pointer: OpaquePointer) {
        Unmanaged<CFTypeRef>.fromOpaque(UnsafeRawPointer(pointer)).release()
    }
}

@MainActor
private final class BackendController: ObservableObject {
    @Published private(set) var isReady = false
    @Published private(set) var startupMessage = "Starting the local manager…"
    @Published var selectedPage: WorkshedPage?
    @Published var reloadToken = 0
    @Published private(set) var crewDashboard: CrewDashboard?
    @Published private(set) var workshedOrders: [NativeRecord] = []
    @Published private(set) var workshedRuns: [NativeRecord] = []
    @Published private(set) var workshedArtifacts: [NativeRecord] = []
    @Published private(set) var workshedCapabilities: [String: Any] = [:]
    @Published private(set) var workshedPreflight: [String: Any]?
    @Published var workflowDraftDescription = ""
    @Published private(set) var workflowDraftID: String?
    @Published var workflowDraftTitle = ""
    @Published var workflowDraftSteps: [WorkflowDraftStep] = []
    @Published private(set) var savedWorkflowDrafts: [SavedWorkflowDraft] = []
    @Published var selectedWorkflowDraftID = ""
    @Published private(set) var workflowDraftError: String?
    @Published private(set) var workflowDraftNotice: String?
    @Published private(set) var isGeneratingWorkflowDraft = false
    @Published private(set) var isSavingWorkflowDraft = false
    @Published private(set) var isLoadingWorkflowDrafts = false
    @Published var workflowRunInput = ""
    @Published private(set) var workflowRunResults: [WorkflowDraftRunStep] = []
    @Published private(set) var workflowRunModel = ""
    @Published private(set) var workflowRunError: String?
    @Published private(set) var isRunningWorkflowDraft = false
    @Published private(set) var runtimeSnapshot: [String: Any] = [:]
    @Published private(set) var dashboardPerformanceSnapshot: [String: Any] = [:]
    @Published private(set) var terminalLines: [String] = []
    @Published private(set) var sglangTerminalLines: [String] = []
    @Published private(set) var sglangTerminalIsRunning = false
    @Published private(set) var sglangTerminalModel = ""
    @Published private(set) var sglangTerminalError: String?
    @Published private(set) var isStreamingAssistant = false
    @Published private(set) var modelsPayload: [String: Any] = [:]
    @Published private(set) var serverConnection: [String: Any] = [:]
    @Published private(set) var communityResults: [NativeRecord] = []
    @Published private(set) var communityJob: [String: Any]?
    @Published var communityQuery = ""
    @Published var communitySort = "relevance"
    private var communitySearchGeneration = 0
    @Published var selectedModel = ""
    @Published var chatDraft = ""
    @Published private(set) var chatConversations: [NativeChatConversation] = []
    @Published private(set) var activeChatConversationID = UUID()
    @Published private(set) var isSendingChat = false
    @Published private(set) var chatProgressSteps: [AgentProgressStep] = []
    @Published private(set) var crewChatConversations: [CrewChatConversation] = []
    @Published var selectedCrewConversationID: UUID?
    @Published var crewChatDraft = ""
    @Published var crewEditingMessageID: UUID?
    @Published var crewEditingMessageDraft = ""
    @Published private(set) var isSendingCrewChat = false
    @Published private(set) var isStreamingCrewChat = false
    @Published private(set) var crewChatAgentToolsAvailable: Bool?
    @Published private(set) var crewChatProgressSteps: [AgentProgressStep] = []
    @Published var isShowingCrewHandoffConfirmation = false
    @Published var crewHandoffPromptDraft = ""
    @Published var crewHandoffAgentID = ""
    @Published var crewHandoffBotID = ""
    @Published var crewHandoffConversationID: UUID?
    @Published private(set) var isRunningCrewHandoff = false
    @Published var isShowingCrewTasks = false
    @Published var crewBotPendingDeletion: CrewBot?
    @Published private(set) var chatTokensPerSecond = 0.0
    @Published private(set) var hasChatTokenRateSample = false
    @Published private(set) var isChatTokenSpeedEstimated = false
    @Published private(set) var gpuUtilizationPercent: Double?
    @Published private(set) var gpuUtilizationDetail = "GPU telemetry access has not been checked yet"
    @Published private(set) var temperatureC: Double?
    @Published private(set) var temperatureDetail = "Waiting for Apple Silicon temperature sensors…"
    @Published private(set) var isStartingGPUTelemetry = false
    @Published private(set) var gpuTelemetrySetupRequired = false
    @Published var systemPromptDraft = UserDefaults.standard.string(forKey: "workshed.systemPrompt") ?? ""
    @Published var requestMaxTokens = UserDefaults.standard.object(forKey: "workshed.maxTokens") as? Int ?? 1024
    @Published var requestTemperature = UserDefaults.standard.object(forKey: "workshed.temperature") as? Double ?? 0.7
    @Published private(set) var requestThinkingLevel = min(
        5,
        max(1, UserDefaults.standard.object(forKey: "workshed.thinkingLevel") as? Int ?? 3)
    )
    @Published var serverHostDraft = ""
    @Published var serverUsernameDraft = ""
    @Published var serverPortDraft = "22"
    @Published var serverIdentityDraft = ""
    @Published var serverAppPathDraft = "~/Applications/token-workshed-roboserver.app"
    @Published private(set) var inspectedFingerprints: [[String: Any]] = []
    @Published var selectedFingerprint = ""
    @Published private(set) var localServerEnabled = false
    @Published var pendingModelDeletion: String?
    @Published var terminalCommandDraft = ""
    @Published var terminalConsoleMode: TerminalConsoleMode = .sglang
    @Published private(set) var pageIsLoading = false
    @Published private(set) var pageError: String?
    @Published private(set) var pageNotice: String?
    @Published var isNavigationRailVisible = true
    @Published var hoveredNavigationPage: WorkshedPage?
    @Published var isShowingBotComposer = false
    @Published var isShowingTaskComposer = false
    @Published var isShowingWorkOrderComposer = false
    @Published var isEditingWorkOrderInPage = false
    @Published var workOrderEditorOrder: [String: Any]?
    @Published var workOrderEditorNewBlockType = ""
    @Published var workOrderEditorSearch = ""
    @Published var workOrderEditorCategory = "all"
    @Published var quantizationWorkflowDescription = ""
    @Published var isShowingQuantizationReplacementConfirmation = false
    @Published private(set) var quantizationWorkflowError: String?
    @Published private(set) var quantizationWorkflowNotice: String?
    @Published private(set) var isGeneratingQuantizationWorkflow = false
    @Published var crewBotNameDraft = ""
    @Published var crewBotDescriptionDraft = ""
    @Published var crewBotInstructionsDraft = ""
    @Published var crewBotSelectedMemberIDs: Set<String> = ["local:workshed-agent"]
    @Published var crewBotOptionalMemberIDs: Set<String> = []
    @Published var crewBotCoordinatorID = "local:workshed-agent"
    @Published var crewBotExecutionLocationDraft = ""
    @Published var crewBotEnvironmentProfileSelection = ""
    @Published var crewBotCPUCountDraft = 2
    @Published var crewBotMemoryMiBDraft = 512
    @Published var crewBotDiskGiBDraft = 2
    @Published var crewBotNetworkAccessDraft = false
    @Published var selectedCrewBotID: String?
    @Published var crewBotEditingID: String?
    @Published var crewBotBuilderPrompt = ""
    @Published var crewTaskBotID = ""
    @Published var crewTaskTitleDraft = ""
    @Published var crewTaskPromptDraft = ""
    @Published var workOrderNameDraft = ""
    @Published var selectedWorkOrderID: String?
    @Published var acceptedWorkOrderConsents: Set<String> = []

    let apiBase: URL
    let serverBase: URL
    let initialPage: WorkshedPage

    private let appSessionToken = BackendController.makeSessionToken()
    private var managerProcess: Process?
    private var didStart = false
    private var gpuSamplerProcess: Process?
    private var gpuAuthorizationProbeProcess: Process?
    private var gpuSamplerOutput: Pipe?
    private var gpuSamplerErrorOutput: Pipe?
    private var gpuAuthorizationProcess: Process?
    private var gpuSamplerTextBuffer = ""
    private var gpuSamplerErrorBuffer = ""

    var chatMessages: [NativeChatMessage] {
        chatConversations.first(where: { $0.id == activeChatConversationID })?.messages ?? []
    }

    var selectedCrewBot: CrewBot? {
        crewDashboard?.bots.first { $0.id == selectedCrewBotID }
    }

    var crewBotExecutionCatalog: CrewBotExecutionCatalog? {
        crewDashboard?.executionCapability?.botExecution
    }

    var selectedCrewBotRoom: CrewChatConversation? {
        crewChatConversations.first { $0.botID == selectedCrewBotID }
    }

    var selectedCrewChatMessages: [NativeChatMessage] {
        selectedCrewBotRoom?.messages ?? []
    }

    var sglangIsRunning: Bool? {
        if let running = modelsPayload["running"] as? Bool {
            return running
        }
        if let runningModels = modelsPayload["running_models"] as? [Any] {
            return !runningModels.isEmpty
        }
        return nil
    }

    var sglangStatus: String {
        guard let sglangIsRunning else { return isReady ? "Checking…" : "Starting" }
        return sglangIsRunning ? "Running" : "Stopped"
    }

    init(arguments: [String] = CommandLine.arguments) {
        apiBase = Self.urlArgument("--ui-port", defaultPort: 7872, arguments: arguments)
        serverBase = Self.urlArgument("--server-port", defaultPort: 8010, arguments: arguments)
        initialPage = WorkshedPage.initial(from: arguments)
        selectedPage = initialPage
        selectedCrewBotID = UserDefaults.standard.string(forKey: "workshed.crewSelectedBot")
        crewChatConversations = Self.restoreCrewChatConversations()
        selectedCrewConversationID = UserDefaults.standard.string(forKey: "workshed.crewSelectedConversation")
            .flatMap(UUID.init(uuidString:))
        let conversations = Self.restoreChatConversations()
        chatConversations = conversations
        let savedID = UserDefaults.standard.string(forKey: "workshed.agentActiveConversation")
            .flatMap(UUID.init(uuidString:))
        activeChatConversationID = conversations.first(where: { $0.id == savedID })?.id
            ?? conversations.max(by: { $0.updatedAt < $1.updatedAt })?.id
            ?? UUID()
    }

    func start() {
        guard !didStart else { return }
        didStart = true

        let appURL = Bundle.main.bundleURL
        let runner = appURL.appendingPathComponent("Contents/MacOS/workshed-runner")
        guard FileManager.default.isExecutableFile(atPath: runner.path) else {
            startupMessage = "The app's local startup helper is missing. Rebuild the 0.3.0 app bundle."
            return
        }

        let process = Process()
        process.executableURL = runner
        process.arguments = ["--serve-only", "--no-model-autostart"] +
            Self.forwardedArguments(CommandLine.arguments)
        var environment = ProcessInfo.processInfo.environment
        environment["TOKEN_WORKSHED_AGENT_UI_TOKEN"] = appSessionToken
        environment["TOKEN_WORKSHED_MACOS_NATIVE_UI"] = "1"
        if let resources = Bundle.main.resourceURL {
            environment["TOKEN_WORKSHED_APP_RESOURCES"] = resources.path
        }
        let buildKind = Bundle.main.infoDictionary?["TokenWorkshedBuildKind"] as? String ?? "release"
        let checkoutRoot = appURL.deletingLastPathComponent().deletingLastPathComponent()
        let desktopEntry = checkoutRoot.appendingPathComponent("token_workshed_nextcore/desktop_ui.py")
        let checkoutPython = checkoutRoot.appendingPathComponent(".venv/bin/python")
        if buildKind == "development", FileManager.default.fileExists(atPath: desktopEntry.path) {
            environment["TOKEN_WORKSHED_DEVELOPER_MODE"] = "1"
            environment["TOKEN_WORKSHED_SOURCE_DIR"] = checkoutRoot.path
            if environment["TOKEN_WORKSHED_PYTHON_BIN"] == nil,
               FileManager.default.isExecutableFile(atPath: checkoutPython.path) {
                environment["TOKEN_WORKSHED_PYTHON_BIN"] = checkoutPython.path
            }
        } else {
            environment.removeValue(forKey: "TOKEN_WORKSHED_DEVELOPER_MODE")
            environment.removeValue(forKey: "TOKEN_WORKSHED_SOURCE_DIR")
            environment.removeValue(forKey: "TOKEN_WORKSHED_PYTHON_BIN")
        }
        process.environment = environment
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { [weak self] terminatedProcess in
            Task { @MainActor [weak self] in
                guard let self, self.managerProcess === terminatedProcess else { return }
                self.managerProcess = nil
                self.isReady = false
                if self.didStart {
                    self.startupMessage = "The local manager stopped. Reopen Token Workshed to start it again."
                }
            }
        }

        do {
            try process.run()
            managerProcess = process
            startupMessage = "Waiting for the local manager…"
            Task { await waitUntilReady() }
        } catch {
            startupMessage = "Could not start the local manager: \(error.localizedDescription)"
        }
    }

    func stop() {
        didStart = false
        stopGPUTelemetry()
        if let process = managerProcess, process.isRunning {
            process.terminate()
        }
        managerProcess = nil
    }

    func loadNativePage(_ page: WorkshedPage?) async {
        guard isReady else { return }
        if page != .agent {
            stopGPUTelemetry()
        }
        switch page {
        case .agent:
            await loadChatDashboard()
        case .models:
            await loadManagerModels()
        case .server:
            await loadServerConnection()
        case .community:
            await loadCommunity()
        case .crew:
            await loadCrew()
        case .workshed:
            await loadWorkshed()
        case .runtime:
            await loadRuntime()
        case .terminal:
            await loadTerminal()
        default:
            break
        }
    }

    func refreshSelectedPage() async {
        await loadNativePage(selectedPage)
    }

    func refreshDashboardWhileVisible(_ page: WorkshedPage) async {
        guard [.agent, .runtime, .crew, .workshed, .community].contains(page) else { return }
        while !Task.isCancelled, isReady, selectedPage == page {
            do {
                try await refreshDashboardMetrics(for: page)
            } catch {
                // Keep the last successful dashboard values during brief local API hiccups.
            }
            do {
                let refreshInterval: Duration = page == .agent
                    ? .milliseconds(500)
                    : (page == .community ? .seconds(1) : .seconds(2))
                try await Task.sleep(for: refreshInterval)
            } catch {
                break
            }
        }
    }

    private func refreshDashboardMetrics(for page: WorkshedPage) async throws {
        switch page {
        case .agent:
            try await refreshChatDashboardSnapshot(updateSelection: false)
        case .runtime:
            try await refreshRuntimeSnapshot()
        case .crew:
            try await refreshCrewSnapshot()
        case .workshed:
            try await refreshWorkshedSnapshot()
        case .community:
            try await refreshCommunityJob()
        default:
            break
        }
    }

    func loadManagerModels() async {
        await loadPageData {
            try await self.refreshManagerModelsSnapshot()
        }
    }

    func loadChatDashboard() async {
        startGPUTelemetryIfNeeded()
        await loadPageData {
            try await self.refreshChatDashboardSnapshot(updateSelection: true)
        }
    }

    var canRequestGPUAccess: Bool {
        !isStartingGPUTelemetry
            && gpuSamplerProcess?.isRunning != true
            && gpuAuthorizationProbeProcess?.isRunning != true
            && gpuAuthorizationProcess?.isRunning != true
    }

    var gpuTelemetryActionTitle: String? {
        guard canRequestGPUAccess else { return nil }
        if gpuTelemetrySetupRequired {
            switch gpuTelemetrySudoersRepairAssessment {
            case .none:
                return "Authorize once"
            case .repair:
                return "Repair & authorize"
            case .migrateLegacyRule:
                return "Fix GPU rule"
            case .blocked:
                return "Review GPU setup"
            }
        }
        return "Start GPU monitor"
    }

    func performGPUAccessAction() {
        if gpuTelemetrySetupRequired {
            reviewGPUAuthorizationSetup()
        } else {
            startGPUTelemetryIfNeeded()
        }
    }

    private var gpuTelemetrySudoersRepairAssessment: GPUTelemetrySudoersRepairAssessment {
        let files: [(path: String, expectedMode: Int, optional: Bool)] = [
            ("/private/etc/sudoers", 0o640, false),
            ("/private/etc/sudoers.d/amphetamine_PowerProtect", 0o644, true),
        ]
        var changes: [String] = []

        for file in files {
            guard FileManager.default.fileExists(atPath: file.path) else {
                if file.optional { continue }
                return .blocked("Could not find \(file.path). No files were changed. Check macOS administrator settings before retrying GPU authorization.")
            }
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: file.path),
                  let mode = (attributes[.posixPermissions] as? NSNumber)?.intValue else {
                return .blocked("Could not safely inspect \(file.path). No files were changed.")
            }
            let owner = attributes[.ownerAccountName] as? String ?? "unknown"
            let group = attributes[.groupOwnerAccountName] as? String ?? "unknown"
            guard owner == "root", group == "wheel" else {
                return .blocked("\(file.path) is owned by \(owner):\(group), not root:wheel. Workshed will not change unexpected ownership.")
            }
            if mode == 0o440 { continue }
            guard mode == file.expectedMode else {
                return .blocked("\(file.path) has mode \(String(format: "%04o", mode)); Workshed only knows how to repair the previously detected sudoers mode. No files were changed.")
            }
            changes.append("\(file.path): \(String(format: "%04o", mode)) → 0440")
        }

        if !changes.isEmpty { return .repair(changes) }
        let legacyRule = "/private/etc/sudoers.d/token-workshed-0.3.0-gpu"
        let activeRule = "/private/etc/sudoers.d/token-workshed-030-gpu"
        if FileManager.default.fileExists(atPath: legacyRule),
           !FileManager.default.fileExists(atPath: activeRule) {
            return .migrateLegacyRule
        }
        return .none
    }

    private func reviewGPUAuthorizationSetup() {
        switch gpuTelemetrySudoersRepairAssessment {
        case .none:
            authorizeGPUAccessOnce(repairSudoersModes: false, repairSummary: nil)
        case .repair(let changes):
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Repair GPU authorization?"
            alert.informativeText = "The existing macOS sudo configuration has known permission modes that prevent validation. If you continue, Workshed will:\n\n• Set only these root:wheel files to mode 0440:\n\(changes.map { "  \($0)" }.joined(separator: "\n"))\n• Validate the sudo configuration with visudo.\n• Add one narrow rule for Workshed’s GPU sampler: /usr/bin/powermetrics -n -1 -i 500 -s gpu_power -b 1.\n• Migrate Workshed’s old dotted rule file to a filename macOS actually loads, if it is present and matches a known Workshed rule.\n\nThis does not save your password. Future GPU samples use that command without prompting. If validation fails, the installer rolls back its changes."
            alert.addButton(withTitle: "Repair & authorize")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            authorizeGPUAccessOnce(repairSudoersModes: true, repairSummary: changes.joined(separator: ", "))
        case .migrateLegacyRule:
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Fix the Workshed GPU rule?"
            alert.informativeText = "The existing rule is named token-workshed-0.3.0-gpu. macOS skips sudoers.d filenames containing periods, so it never loaded that rule. If you continue, Workshed will validate the current configuration, install the same one-command GPU permission as token-workshed-030-gpu, and remove the old file only if it exactly matches a known Workshed rule. No password is saved. macOS will ask an administrator to approve this repair once."
            alert.addButton(withTitle: "Migrate & authorize")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            authorizeGPUAccessOnce(repairSudoersModes: false, repairSummary: "migrating the ignored Workshed rule")
        case .blocked(let reason):
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "GPU authorization needs review"
            alert.informativeText = reason
            alert.addButton(withTitle: "OK")
            alert.runModal()
        }
    }

    private func authorizeGPUAccessOnce(repairSudoersModes: Bool, repairSummary: String?) {
        guard canRequestGPUAccess else { return }
        guard let installer = Bundle.main.resourceURL?.appendingPathComponent("install_gpu_telemetry_authorization.sh"),
              FileManager.default.isReadableFile(atPath: installer.path) else {
            gpuUtilizationDetail = "GPU setup helper is missing. Rebuild the app bundle and try again."
            return
        }
        let operation = repairSudoersModes ? "--repair-and-install-for-user" : "--install-for-user"
        let command = "/bin/bash \(Self.shellQuoted(installer.path)) \(operation) \(Self.shellQuoted(NSUserName()))"
        let appleScript = "do shell script \(Self.appleScriptQuoted(command)) with administrator privileges"
        let output = Pipe()
        let errorOutput = Pipe()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", appleScript]
        process.standardOutput = output
        process.standardError = errorOutput
        gpuAuthorizationProcess = process
        isStartingGPUTelemetry = true
        gpuUtilizationPercent = nil
        gpuUtilizationDetail = repairSudoersModes
            ? "Waiting for macOS approval to repair sudo permissions and enable the GPU monitor…"
            : "Waiting for the one-time macOS authorization…"
        process.terminationHandler = { [weak self] terminated in
            let outputText = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            let errorText = String(decoding: errorOutput.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            Task { @MainActor [weak self] in
                guard let self, self.gpuAuthorizationProcess === terminated else { return }
                self.gpuAuthorizationProcess = nil
                self.isStartingGPUTelemetry = false
                if terminated.terminationStatus == 0 {
                    self.gpuTelemetrySetupRequired = false
                    self.gpuUtilizationDetail = "Authorization saved. Starting the GPU monitor…"
                    self.startGPUTelemetryIfNeeded()
                } else {
                    self.gpuTelemetrySetupRequired = true
                    let message = (errorText.isEmpty ? outputText : errorText)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if message.localizedCaseInsensitiveContains("user canceled") {
                        self.gpuUtilizationDetail = "Authorization was cancelled."
                    } else {
                        let reason = message.isEmpty ? "osascript exited with status \(terminated.terminationStatus)" : message.replacingOccurrences(of: "\n", with: " ")
                        self.gpuUtilizationDetail = repairSummary.map {
                            "GPU authorization failed after checking \($0): \(reason)"
                        } ?? "GPU authorization failed: \(reason)"
                    }
                }
            }
        }

        do {
            try process.run()
        } catch {
            gpuAuthorizationProcess = nil
            isStartingGPUTelemetry = false
            gpuTelemetrySetupRequired = true
            gpuUtilizationDetail = "Could not request macOS authorization: \(error.localizedDescription)"
        }
    }

    private func startGPUTelemetryIfNeeded() {
        guard canRequestGPUAccess else { return }
        isStartingGPUTelemetry = true
        gpuUtilizationPercent = nil
        gpuUtilizationDetail = "Checking the saved GPU permission without prompting…"
        gpuSamplerTextBuffer = ""
        gpuSamplerErrorBuffer = ""

        let output = Pipe()
        let errorOutput = Pipe()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
        process.arguments = [
            "-n", "-l", "/usr/bin/powermetrics",
            "-n", "-1", "-i", "500", "-s", "gpu_power", "-b", "1",
        ]
        process.standardOutput = output
        process.standardError = errorOutput
        gpuAuthorizationProbeProcess = process
        process.terminationHandler = { [weak self] terminated in
            let outputText = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            let errorText = String(decoding: errorOutput.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            Task { @MainActor [weak self] in
                guard let self, self.gpuAuthorizationProbeProcess === terminated else { return }
                self.gpuAuthorizationProbeProcess = nil
                self.isStartingGPUTelemetry = false
                guard terminated.terminationStatus == 0 else {
                    self.gpuTelemetrySetupRequired = true
                    let detail = (errorText.isEmpty ? outputText : errorText)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    self.gpuUtilizationDetail = detail.isEmpty
                        ? "macOS did not confirm that the saved GPU permission is active (status \(terminated.terminationStatus))."
                        : "GPU permission is not active: \(detail.replacingOccurrences(of: "\n", with: " "))"
                    return
                }
                self.gpuTelemetrySetupRequired = false
                self.launchGPUSampler()
            }
        }

        do {
            try process.run()
        } catch {
            gpuAuthorizationProbeProcess = nil
            isStartingGPUTelemetry = false
            gpuTelemetrySetupRequired = true
            gpuUtilizationDetail = "Could not check the saved GPU permission: \(error.localizedDescription)"
        }
    }

    private func launchGPUSampler() {
        isStartingGPUTelemetry = true
        gpuUtilizationPercent = nil
        gpuUtilizationDetail = "Starting the authorized powermetrics GPU sampler…"

        let output = Pipe()
        let errorOutput = Pipe()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
        process.arguments = [
            "-n", "/usr/bin/powermetrics",
            "-n", "-1", "-i", "500", "-s", "gpu_power", "-b", "1",
        ]
        process.standardOutput = output
        process.standardError = errorOutput
        gpuSamplerOutput = output
        gpuSamplerErrorOutput = errorOutput
        gpuSamplerProcess = process

        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            Task { @MainActor [weak self] in self?.consumeGPUSamplerOutput(data) }
        }
        errorOutput.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            Task { @MainActor [weak self] in self?.consumeGPUSamplerError(data) }
        }
        process.terminationHandler = { [weak self] terminated in
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 150_000_000)
                self?.handleGPUSamplerTermination(terminated)
            }
        }

        do {
            try process.run()
            isStartingGPUTelemetry = false
            gpuUtilizationDetail = "Waiting for the first powermetrics GPU sample…"
        } catch {
            output.fileHandleForReading.readabilityHandler = nil
            errorOutput.fileHandleForReading.readabilityHandler = nil
            gpuSamplerProcess = nil
            gpuSamplerOutput = nil
            gpuSamplerErrorOutput = nil
            isStartingGPUTelemetry = false
            gpuTelemetrySetupRequired = true
            gpuUtilizationDetail = "Could not start powermetrics: \(error.localizedDescription)"
        }
    }

    private func consumeGPUSamplerOutput(_ data: Data) {
        gpuSamplerTextBuffer += String(decoding: data, as: UTF8.self)
        let lines = gpuSamplerTextBuffer.components(separatedBy: .newlines)
        let endedWithNewline = gpuSamplerTextBuffer.hasSuffix("\n") || gpuSamplerTextBuffer.hasSuffix("\r")
        let completeLineCount = endedWithNewline ? lines.count : max(0, lines.count - 1)
        for line in lines.prefix(completeLineCount) { parseGPUSamplerLine(line) }
        gpuSamplerTextBuffer = endedWithNewline ? "" : (lines.last ?? "")
    }

    private func consumeGPUSamplerError(_ data: Data) {
        gpuSamplerErrorBuffer += String(decoding: data, as: UTF8.self)
        if gpuSamplerErrorBuffer.count > 2_000 {
            gpuSamplerErrorBuffer = String(gpuSamplerErrorBuffer.suffix(2_000))
        }
    }

    private func parseGPUSamplerLine(_ line: String) {
        let lower = line.lowercased()
        guard lower.contains("gpu"),
              lower.contains("active residency") || lower.contains("utilization") else { return }
        let pattern = #"([0-9]+(?:\.[0-9]+)?)\s*%"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              let range = Range(match.range(at: 1), in: line),
              let value = Double(line[range]), value.isFinite, (0...100).contains(value) else { return }
        gpuUtilizationPercent = value
        gpuTelemetrySetupRequired = false
        gpuUtilizationDetail = "System GPU active residency · powermetrics · live"
    }

    private func handleGPUSamplerTermination(_ process: Process) {
        guard gpuSamplerProcess === process else { return }
        gpuSamplerOutput?.fileHandleForReading.readabilityHandler = nil
        gpuSamplerErrorOutput?.fileHandleForReading.readabilityHandler = nil
        gpuSamplerOutput = nil
        gpuSamplerErrorOutput = nil
        gpuSamplerProcess = nil
        isStartingGPUTelemetry = false
        guard process.terminationStatus != 0 else {
            gpuTelemetrySetupRequired = false
            gpuUtilizationDetail = "GPU telemetry stopped"
            return
        }

        gpuUtilizationPercent = nil
        let error = gpuSamplerErrorBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
        if error.localizedCaseInsensitiveContains("password is required")
            || error.localizedCaseInsensitiveContains("not allowed to execute") {
            gpuTelemetrySetupRequired = true
            gpuUtilizationDetail = "The saved GPU permission does not match the sampler: \(error.replacingOccurrences(of: "\n", with: " "))"
        } else {
            gpuTelemetrySetupRequired = false
            gpuUtilizationDetail = error.isEmpty
                ? "powermetrics exited with status \(process.terminationStatus)"
                : "powermetrics: \(error.replacingOccurrences(of: "\n", with: " "))"
        }
    }

    private func stopGPUTelemetry() {
        isStartingGPUTelemetry = false
        if let process = gpuAuthorizationProbeProcess {
            process.terminationHandler = nil
            if process.isRunning { process.terminate() }
        }
        gpuAuthorizationProbeProcess = nil
        if let process = gpuAuthorizationProcess {
            process.terminationHandler = nil
            if process.isRunning { process.terminate() }
        }
        gpuAuthorizationProcess = nil
        if let process = gpuSamplerProcess {
            process.terminationHandler = nil
            gpuSamplerOutput?.fileHandleForReading.readabilityHandler = nil
            gpuSamplerErrorOutput?.fileHandleForReading.readabilityHandler = nil
            if process.isRunning { process.terminate() }
        }
        gpuSamplerProcess = nil
        gpuSamplerOutput = nil
        gpuSamplerErrorOutput = nil
        gpuUtilizationPercent = nil
        gpuUtilizationDetail = "GPU monitor stopped"
    }

    private static func shellQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static func appleScriptQuoted(_ value: String) -> String {
        let escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }

    private func refreshTemperature() async {
        let sample = await Task.detached(priority: .utility) {
            AppleSiliconTemperatureReader.shared.sample()
        }.value
        if temperatureC != sample.celsius {
            temperatureC = sample.celsius
        }
        if temperatureDetail != sample.detail {
            temperatureDetail = sample.detail
        }
    }

    private func refreshChatDashboardSnapshot(updateSelection: Bool) async throws {
        await refreshTemperature()
        async let performanceResponse = requestJSON(
            "api/manager/performance?include_cpu=false&include_runtime_metrics=false"
        )
        if updateSelection {
            async let modelResponse = requestJSON("api/manager/models")
            let (models, performance) = try await (modelResponse, performanceResponse)
            modelsPayload = models
            dashboardPerformanceSnapshot = performance
            let availableModels = models["available_models"] as? [String] ?? []
            let active = models["active_model"] as? String ?? ""
            if !active.isEmpty, availableModels.contains(active) {
                selectedModel = active
            } else if selectedModel.isEmpty {
                selectedModel = availableModels.first ?? ""
            }
        } else {
            dashboardPerformanceSnapshot = try await performanceResponse
        }
    }

    private func refreshManagerModelsSnapshot(updateSelection: Bool = true) async throws {
        let response = try await requestJSON("api/manager/models")
        modelsPayload = response
        if updateSelection {
            let models = response["available_models"] as? [String] ?? []
            let active = response["active_model"] as? String ?? ""
            if !active.isEmpty, models.contains(active) {
                selectedModel = active
            } else if selectedModel.isEmpty {
                selectedModel = models.first ?? ""
            }
        }
    }

    func switchModel(_ model: String) async {
        await performPageAction {
            _ = try await self.requestJSON(
                "api/manager/switch-model", method: "POST", body: ["model": model]
            )
            try await self.refreshManagerModelsSnapshot()
            self.pageNotice = "Active model switched to \(model)."
        }
    }

    func deleteModel(_ model: String) async {
        await performPageAction {
            _ = try await self.requestJSON(
                "api/manager/delete-model", method: "POST", body: ["model": model]
            )
            try await self.refreshManagerModelsSnapshot()
            self.pageNotice = "Removed \(model) from the local model cache."
        }
    }

    var requestThinkingLevelName: String {
        switch requestThinkingLevel {
        case 1: "Quick"
        case 2: "Light"
        case 3: "Balanced"
        case 4: "Deep"
        default: "Max"
        }
    }

    func setRequestThinkingLevel(_ value: Int) {
        let level = min(5, max(1, value))
        guard requestThinkingLevel != level else { return }
        requestThinkingLevel = level
        UserDefaults.standard.set(level, forKey: "workshed.thinkingLevel")
    }

    private func updateProgressSteps(
        forCrew: Bool,
        _ update: (inout [AgentProgressStep]) -> Void
    ) {
        var steps = forCrew ? crewChatProgressSteps : chatProgressSteps
        let previousSteps = steps
        update(&steps)
        guard steps != previousSteps else { return }
        if forCrew {
            crewChatProgressSteps = steps
        } else {
            chatProgressSteps = steps
        }
    }

    private func beginAgentProgress(forCrew: Bool) {
        let initialStep = AgentProgressStep(
            key: "preparing",
            title: "Preparing response",
            state: .active
        )
        if forCrew {
            crewChatProgressSteps = [initialStep]
        } else {
            chatProgressSteps = [initialStep]
        }
    }

    private func beginModelProcessingProgress(forCrew: Bool) {
        updateProgressSteps(forCrew: forCrew) { steps in
            if steps.last?.key == "model-processing", steps.last?.state == .active { return }
            for index in steps.indices where steps[index].state == .active {
                steps[index].state = .complete
            }
            steps.append(AgentProgressStep(
                key: "model-processing",
                title: "Model is processing the request",
                state: .active
            ))
        }
    }

    private func recordAgentToolProgress(
        message: String,
        tool: String,
        status: String,
        forCrew: Bool
    ) {
        let title = String(message.trimmingCharacters(in: .whitespacesAndNewlines).prefix(180))
        guard !title.isEmpty else { return }
        let stepKey = "tool:\(tool.isEmpty ? "agent" : tool)"
        let failed = status == "failed" || status == "unavailable" || status == "error"
        updateProgressSteps(forCrew: forCrew) { steps in
            if status == "running" {
                for index in steps.indices where steps[index].state == .active {
                    steps[index].state = .complete
                }
                steps.append(AgentProgressStep(key: stepKey, title: title, state: .active))
                return
            }

            if let index = steps.lastIndex(where: { $0.key == stepKey && $0.state == .active }) {
                steps[index].state = failed ? .failed : .complete
                if failed { steps[index].title = title }
            } else {
                let state: AgentProgressState = failed ? .failed : .complete
                steps.append(AgentProgressStep(key: stepKey, title: title, state: state))
            }
        }
    }

    private func beginWritingAgentResponse(forCrew: Bool) {
        updateProgressSteps(forCrew: forCrew) { steps in
            if steps.contains(where: { $0.key == "writing-response" && $0.state == .active }) { return }
            for index in steps.indices where steps[index].state == .active {
                steps[index].state = .complete
            }
            steps.append(AgentProgressStep(
                key: "writing-response",
                title: "Writing response",
                state: .active
            ))
        }
    }

    private func finishAgentProgress(forCrew: Bool, success: Bool) {
        updateProgressSteps(forCrew: forCrew) { steps in
            if let activeIndex = steps.lastIndex(where: { $0.state == .active }) {
                steps[activeIndex].state = success ? .complete : .failed
                if !success && steps[activeIndex].key == "preparing" {
                    steps[activeIndex].title = "Request failed"
                }
            } else if !success && !steps.contains(where: { $0.state == .failed }) {
                steps.append(AgentProgressStep(
                    key: "request-failed",
                    title: "Request failed",
                    state: .failed
                ))
            }
        }
    }

    func sendChatMessage() async {
        let message = chatDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty, !isSendingChat else { return }
        let conversationID = activeChatConversationID
        let history = chatMessages.map { ["role": $0.role, "content": $0.content] }
        let model = selectedModel.isEmpty
            ? (modelsPayload["active_model"] as? String ?? "default")
            : selectedModel
        chatDraft = ""
        withAnimation(.easeOut(duration: 0.18)) {
            appendChatMessage(NativeChatMessage(role: "user", content: message), to: conversationID)
        }
        isSendingChat = true
        isStreamingAssistant = false
        beginAgentProgress(forCrew: false)
        chatTokensPerSecond = 0
        hasChatTokenRateSample = false
        isChatTokenSpeedEstimated = true
        pageError = nil
        defer {
            isSendingChat = false
            isStreamingAssistant = false
        }

        let assistantMessageID = UUID()
        var hasStreamedAssistant = false
        var streamedReply = ""
        var pendingReply = ""
        var lastStreamUIUpdate = ProcessInfo.processInfo.systemUptime
        var liveTokenCount = 0.0
        var liveTokenRateStartedAt: Double?
        var lastTokenRateUIUpdate = 0.0

        func updateEstimatedTokenSpeed(_ text: String, replacing: Bool = false) {
            let now = ProcessInfo.processInfo.systemUptime
            let addedTokens = self.estimatedTokenCount(in: text)
            if replacing {
                liveTokenCount = addedTokens
                liveTokenRateStartedAt = now
            } else {
                liveTokenCount += addedTokens
                if liveTokenRateStartedAt == nil { liveTokenRateStartedAt = now }
            }
            guard liveTokenCount > 0, let startedAt = liveTokenRateStartedAt else { return }
            guard replacing || now - lastTokenRateUIUpdate >= 0.3 else { return }
            let elapsed = max(0.35, now - startedAt)
            self.chatTokensPerSecond = liveTokenCount / elapsed
            self.hasChatTokenRateSample = true
            self.isChatTokenSpeedEstimated = true
            lastTokenRateUIUpdate = now
        }

        func publishStreamedReply() {
            if hasStreamedAssistant {
                self.upsertStreamedChatMessage(
                    id: assistantMessageID,
                    content: streamedReply,
                    to: conversationID
                )
            } else {
                withAnimation(.easeOut(duration: 0.18)) {
                    self.upsertStreamedChatMessage(
                        id: assistantMessageID,
                        content: streamedReply,
                        to: conversationID
                    )
                }
            }
            hasStreamedAssistant = true
            self.isStreamingAssistant = true
            lastStreamUIUpdate = ProcessInfo.processInfo.systemUptime
        }

        func appendStreamedReply(_ delta: String, force: Bool = false) {
            guard !delta.isEmpty else { return }
            pendingReply += delta
            let now = ProcessInfo.processInfo.systemUptime
            guard !hasStreamedAssistant || force || now - lastStreamUIUpdate >= 1.0 / 30.0 else {
                return
            }
            streamedReply += pendingReply
            pendingReply = ""
            publishStreamedReply()
        }

        do {
            let activeModel = modelsPayload["active_model"] as? String ?? ""
            if !model.isEmpty, model != activeModel {
                _ = try await requestJSON(
                    "api/manager/switch-model", method: "POST", body: ["model": model]
                )
                try await refreshManagerModelsSnapshot()
            }
            let result = try await requestChatStream(
                message: message,
                history: history,
                model: model,
                conversationID: conversationID.uuidString,
                onStreamStart: {
                    self.beginModelProcessingProgress(forCrew: false)
                },
                onAnswerDelta: { delta in
                    if !delta.isEmpty { self.beginWritingAgentResponse(forCrew: false) }
                    updateEstimatedTokenSpeed(delta)
                    appendStreamedReply(delta)
                },
                onAnswerReplace: { replacement in
                    self.beginWritingAgentResponse(forCrew: false)
                    updateEstimatedTokenSpeed(replacement, replacing: true)
                    pendingReply = ""
                    streamedReply = replacement
                    publishStreamedReply()
                },
                onToolStatus: { status, tool, state in
                    self.recordAgentToolProgress(
                        message: status,
                        tool: tool,
                        status: state,
                        forCrew: false
                    )
                }
            )
            if let metrics = result["metrics"] as? [String: Any],
               let tokensPerSecond = (metrics["tokens_per_second"] as? NSNumber)?.doubleValue,
               tokensPerSecond.isFinite {
                chatTokensPerSecond = max(0, tokensPerSecond)
                hasChatTokenRateSample = true
                isChatTokenSpeedEstimated = false
            }
            let reply = result["reply"] as? String ?? ""
            guard !reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw NativeAPIError.message("Workshed-Agent returned an empty response.")
            }
            if !pendingReply.isEmpty {
                streamedReply += pendingReply
                pendingReply = ""
                publishStreamedReply()
            }
            if hasStreamedAssistant {
                if streamedReply != reply {
                    streamedReply = reply
                    publishStreamedReply()
                }
                persistChatConversations()
            } else {
                withAnimation(.easeOut(duration: 0.18)) {
                    appendChatMessage(
                        NativeChatMessage(id: assistantMessageID, role: "assistant", content: reply),
                        to: conversationID
                    )
                }
            }
            finishAgentProgress(forCrew: false, success: true)
        } catch {
            if !pendingReply.isEmpty {
                streamedReply += pendingReply
                pendingReply = ""
                publishStreamedReply()
            }
            if hasStreamedAssistant { persistChatConversations() }
            finishAgentProgress(forCrew: false, success: false)
            pageError = error.localizedDescription
        }
    }

    func createChatConversation() {
        guard !isSendingChat else { return }
        if chatMessages.isEmpty {
            pageError = nil
            return
        }
        let conversation = NativeChatConversation()
        chatConversations.insert(conversation, at: 0)
        activeChatConversationID = conversation.id
        chatDraft = ""
        pageError = nil
        persistChatConversations()
    }

    private func estimatedTokenCount(in text: String) -> Double {
        var cjkScalars = 0
        var otherVisibleScalars = 0
        for scalar in text.unicodeScalars {
            let value = scalar.value
            let isCJK = (0x3400...0x4DBF).contains(value)
                || (0x4E00...0x9FFF).contains(value)
                || (0x3040...0x30FF).contains(value)
                || (0xAC00...0xD7AF).contains(value)
            if isCJK {
                cjkScalars += 1
            } else if !CharacterSet.whitespacesAndNewlines.contains(scalar) {
                otherVisibleScalars += 1
            }
        }
        return Double(cjkScalars) + Double(otherVisibleScalars) / 4.2
    }

    func selectChatConversation(_ id: UUID) {
        guard !isSendingChat, chatConversations.contains(where: { $0.id == id }) else { return }
        activeChatConversationID = id
        chatDraft = ""
        pageError = nil
        UserDefaults.standard.set(id.uuidString, forKey: "workshed.agentActiveConversation")
    }

    func clearChat() {
        guard !isSendingChat,
              let index = chatConversations.firstIndex(where: { $0.id == activeChatConversationID }) else { return }
        chatConversations[index].messages.removeAll()
        chatConversations[index].title = "New Chat"
        chatConversations[index].updatedAt = .now
        persistChatConversations()
        pageError = nil
    }

    private func appendChatMessage(_ message: NativeChatMessage, to conversationID: UUID) {
        guard let index = chatConversations.firstIndex(where: { $0.id == conversationID }) else { return }
        if message.role == "user", chatConversations[index].messages.isEmpty {
            let firstLine = message.content.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first(where: { !$0.isEmpty }) ?? "New Chat"
            let title = String(firstLine.prefix(42))
            chatConversations[index].title = firstLine.count > 42 ? title + "…" : title
        }
        chatConversations[index].messages.append(message)
        chatConversations[index].updatedAt = .now
        persistChatConversations()
    }

    private func upsertStreamedChatMessage(id: UUID, content: String, to conversationID: UUID) {
        guard let conversationIndex = chatConversations.firstIndex(where: { $0.id == conversationID }) else { return }
        if let messageIndex = chatConversations[conversationIndex].messages.firstIndex(where: { $0.id == id }) {
            chatConversations[conversationIndex].messages[messageIndex].content = content
        } else {
            chatConversations[conversationIndex].messages.append(
                NativeChatMessage(id: id, role: "assistant", content: content)
            )
        }
        chatConversations[conversationIndex].updatedAt = .now
    }

    private func appendCrewChatMessage(_ message: NativeChatMessage, to conversationID: UUID) {
        guard let index = crewChatConversations.firstIndex(where: { $0.id == conversationID }) else { return }
        crewChatConversations[index].messages.append(message)
        crewChatConversations[index].updatedAt = .now
        persistCrewChatConversations()
    }

    private func updateCrewHandoffMessage(
        botID: String,
        conversationID: UUID,
        messageID: UUID,
        taskID: String? = nil,
        state: String,
        content: String
    ) {
        guard let roomIndex = crewChatConversations.firstIndex(where: {
            $0.id == conversationID && $0.botID == botID
        }), let messageIndex = crewChatConversations[roomIndex].messages.firstIndex(where: {
            $0.id == messageID
        }) else { return }
        crewChatConversations[roomIndex].messages[messageIndex].content = content
        crewChatConversations[roomIndex].messages[messageIndex].handoffTaskID = taskID
        crewChatConversations[roomIndex].messages[messageIndex].handoffState = state
        crewChatConversations[roomIndex].updatedAt = .now
        persistCrewChatConversations()
    }

    private func upsertCrewStreamedMessage(id: UUID, content: String, to conversationID: UUID) {
        guard let conversationIndex = crewChatConversations.firstIndex(where: { $0.id == conversationID }) else { return }
        if let messageIndex = crewChatConversations[conversationIndex].messages.firstIndex(where: { $0.id == id }) {
            crewChatConversations[conversationIndex].messages[messageIndex].content = content
        } else {
            crewChatConversations[conversationIndex].messages.append(
                NativeChatMessage(id: id, role: "assistant", content: content)
            )
        }
        crewChatConversations[conversationIndex].updatedAt = .now
    }

    private func persistChatConversations() {
        guard let data = try? JSONEncoder().encode(chatConversations) else { return }
        UserDefaults.standard.set(data, forKey: "workshed.agentConversations")
        UserDefaults.standard.set(activeChatConversationID.uuidString, forKey: "workshed.agentActiveConversation")
    }

    private func persistCrewChatConversations() {
        guard let data = try? JSONEncoder().encode(crewChatConversations) else { return }
        UserDefaults.standard.set(data, forKey: "workshed.crewConversations")
        UserDefaults.standard.set(selectedCrewBotID, forKey: "workshed.crewSelectedBot")
        UserDefaults.standard.set(selectedCrewConversationID?.uuidString, forKey: "workshed.crewSelectedConversation")
    }

    private static func restoreChatConversations() -> [NativeChatConversation] {
        if let data = UserDefaults.standard.data(forKey: "workshed.agentConversations"),
           let conversations = try? JSONDecoder().decode([NativeChatConversation].self, from: data),
           !conversations.isEmpty {
            return conversations
        }

        guard let data = UserDefaults.standard.data(forKey: "workshed.agentHistory"),
              let messages = try? JSONDecoder().decode([NativeChatMessage].self, from: data),
              !messages.isEmpty else {
            return [NativeChatConversation()]
        }
        let firstPrompt = messages.first(where: { $0.role == "user" })?.content ?? "New Chat"
        let firstLine = firstPrompt.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first(where: { !$0.isEmpty }) ?? "New Chat"
        let title = String(firstLine.prefix(42)) + (firstLine.count > 42 ? "…" : "")
        return [NativeChatConversation(title: title, messages: messages)]
    }

    private static func restoreCrewChatConversations() -> [CrewChatConversation] {
        guard let data = UserDefaults.standard.data(forKey: "workshed.crewConversations"),
              let conversations = try? JSONDecoder().decode([CrewChatConversation].self, from: data) else {
            return []
        }
        return Dictionary(grouping: conversations, by: \.botID).values.compactMap { entries in
            let populated = entries.filter { !$0.messages.isEmpty }
            let source = (populated.isEmpty ? entries : populated).sorted { $0.updatedAt < $1.updatedAt }
            guard let first = source.first else { return nil }
            return CrewChatConversation(
                id: first.id,
                botID: first.botID,
                title: "Bot chat",
                messages: source.flatMap(\.messages),
                updatedAt: source.last?.updatedAt ?? first.updatedAt
            )
        }
    }

    func loadServerConnection() async {
        await loadPageData {
            async let connection = self.requestJSON("api/manager/server-connection")
            async let local = self.requestJSON("api/manager/local-server")
            let (connectionResponse, localResponse) = try await (connection, local)
            self.serverConnection = connectionResponse
            self.localServerEnabled = localResponse["enabled"] as? Bool ?? false
        }
    }

    func setLocalServerEnabled(_ enabled: Bool) async {
        await performPageAction {
            let response = try await self.requestJSON(
                "api/manager/local-server", method: "POST", body: ["enabled": enabled]
            )
            self.localServerEnabled = response["enabled"] as? Bool ?? enabled
            await self.loadServerConnection()
            self.pageNotice = enabled ? "Background server mode enabled." : "Background server mode disabled."
        }
    }

    func stopModelServer() async {
        await performPageAction {
            _ = try await self.requestJSON("api/manager/stop", method: "POST", body: [:])
            await self.loadServerConnection()
            self.pageNotice = "SGLang server stopped."
        }
    }

    func inspectRemoteServer() async {
        await performPageAction {
            let payload = self.remoteTargetPayload()
            let response = try await self.requestJSON("api/manager/remote/inspect", method: "POST", body: payload)
            let candidates = response["fingerprints"] as? [[String: Any]] ?? []
            self.inspectedFingerprints = candidates
            self.selectedFingerprint = candidates.first?["fingerprint"] as? String ?? ""
            self.pageNotice = candidates.isEmpty ? "No SSH host key was returned." : "Review the SSH fingerprint before connecting."
        }
    }

    func connectRemoteServer() async {
        await performPageAction {
            guard !self.selectedFingerprint.isEmpty else {
                throw NativeAPIError.message("Inspect the SSH host and select its fingerprint first.")
            }
            var payload = self.remoteTargetPayload()
            payload["fingerprint"] = self.selectedFingerprint
            _ = try await self.requestJSON("api/manager/remote/connect", method: "POST", body: payload)
            await self.loadServerConnection()
            self.pageNotice = "Connected to the remote RoboServer."
        }
    }

    func disconnectRemoteServer() async {
        await performPageAction {
            _ = try await self.requestJSON("api/manager/remote/disconnect", method: "POST", body: [:])
            await self.loadServerConnection()
            self.pageNotice = "Disconnected from the remote RoboServer."
        }
    }

    func refreshCommunityJob() async throws {
        let response = try await requestJSON("api/manager/community/job")
        communityJob = response["job"] as? [String: Any]
    }

    func loadCommunity() async {
        communitySearchGeneration += 1
        let generation = communitySearchGeneration
        let query = encodedQuery(communityQuery)
        let sort = encodedQuery(communitySort)
        pageError = nil
        pageIsLoading = true
        defer {
            if communitySearchGeneration == generation {
                pageIsLoading = false
            }
        }
        do {
            async let search = self.requestJSON(
                "api/manager/community/search?q=\(query)&limit=60&include_unready=true&sort=\(sort)"
            )
            async let job = self.requestJSON("api/manager/community/job")
            let (searchResponse, jobResponse) = try await (search, job)
            guard communitySearchGeneration == generation, !Task.isCancelled else { return }
            self.communityResults = (searchResponse["results"] as? [[String: Any]] ?? []).map(NativeRecord.init)
            self.communityJob = jobResponse["job"] as? [String: Any]
        } catch {
            guard communitySearchGeneration == generation, !Task.isCancelled else { return }
            pageError = error.localizedDescription
        }
    }

    func searchCommunity() async {
        await loadCommunity()
    }

    func downloadCommunityModel(_ model: String) async {
        await performPageAction {
            let response = try await self.requestJSON(
                "api/manager/community/download", method: "POST", body: ["model": model]
            )
            self.communityJob = response["job"] as? [String: Any]
            self.pageNotice = response["message"] as? String ?? "Community model download started."
        }
    }

    func controlCommunityJob(_ action: String) async {
        await performPageAction {
            let response = try await self.requestJSON(
                "api/manager/community/job/action", method: "POST", body: ["action": action]
            )
            self.communityJob = response["job"] as? [String: Any]
            let status = ["pause": "paused", "resume": "resumed", "cancel": "canceled"][action] ?? action
            self.pageNotice = "Community model job \(status)."
        }
    }

    private func remoteTargetPayload() -> [String: Any] {
        [
            "host": serverHostDraft.trimmingCharacters(in: .whitespacesAndNewlines),
            "username": serverUsernameDraft.trimmingCharacters(in: .whitespacesAndNewlines),
            "port": Int(serverPortDraft) ?? 22,
            "identity_file": serverIdentityDraft,
            "app_path": serverAppPathDraft,
        ]
    }

    private func encodedQuery(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))) ?? ""
    }

    private func requestChatStream(
        message: String,
        history: [[String: String]],
        model: String,
        conversationID: String,
        crewBotID: String? = nil,
        onStreamStart: (() -> Void)? = nil,
        onAnswerDelta: (String) -> Void,
        onAnswerReplace: (String) -> Void,
        onToolStatus: ((String, String, String) -> Void)? = nil,
        onToolAvailability: ((Bool) -> Void)? = nil
    ) async throws -> [String: Any] {
        guard let url = URL(string: "api/chat/stream", relativeTo: apiBase)?.absoluteURL else {
            throw NativeAPIError.message("This local service address is invalid.")
        }
        var request = URLRequest(url: url, timeoutInterval: 300)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/x-ndjson", forHTTPHeaderField: "Accept")
        request.setValue(appSessionToken, forHTTPHeaderField: "X-Token-Workshed-App-Session")
        var requestPayload: [String: Any] = [
            "message": message,
            "history": history,
            "server_url": serverBase.absoluteString,
            "max_tokens": requestMaxTokens,
            "temperature": requestTemperature,
            "thinking_level": requestThinkingLevel,
            "system_prompt": systemPromptDraft,
            "model": model,
            "conversation_id": conversationID,
        ]
        if let crewBotID { requestPayload["crew_bot_id"] = crewBotID }
        request.httpBody = try JSONSerialization.data(withJSONObject: requestPayload)
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw NativeAPIError.message("The local service returned an invalid response.")
        }
        guard (200..<300).contains(http.statusCode) else {
            var responseData = Data()
            for try await byte in bytes {
                if responseData.count < 1_048_576 { responseData.append(byte) }
            }
            let payload = (try? JSONSerialization.jsonObject(with: responseData)) as? [String: Any] ?? [:]
            throw NativeAPIError.message(payload["detail"] as? String ?? "Chat failed (\(http.statusCode)).")
        }
        var finalEvent: [String: Any]?
        var deltas = ""
        for try await line in bytes.lines {
            guard let eventData = line.data(using: .utf8),
                  let event = try? JSONSerialization.jsonObject(with: eventData) as? [String: Any] else { continue }
            switch event["type"] as? String {
            case "start":
                onStreamStart?()
                if let available = event["agent_tools_available"] as? Bool {
                    onToolAvailability?(available)
                }
            case "answer_delta":
                let delta = event["text"] as? String ?? ""
                deltas += delta
                onAnswerDelta(delta)
            case "answer_replace":
                let replacement = event["text"] as? String ?? ""
                deltas = replacement
                onAnswerReplace(replacement)
            case "done":
                if let available = event["agent_tools_available"] as? Bool {
                    onToolAvailability?(available)
                }
                finalEvent = event
            case "tool_status":
                if let message = event["message"] as? String {
                    onToolStatus?(
                        message,
                        event["tool"] as? String ?? "agent",
                        event["status"] as? String ?? "info"
                    )
                }
            case "error":
                throw NativeAPIError.message(event["message"] as? String ?? "Workshed-Agent could not complete the request.")
            default:
                continue
            }
        }
        guard var result = finalEvent else {
            if !deltas.isEmpty { return ["reply": deltas] }
            throw NativeAPIError.message("Workshed-Agent ended without a final response.")
        }
        if (result["ok"] as? Bool) == false {
            throw NativeAPIError.message(result["error"] as? String ?? "Workshed-Agent could not complete the request.")
        }
        if result["reply"] == nil { result["reply"] = deltas }
        return result
    }

    func loadRuntime() async {
        await loadPageData {
            try await self.refreshRuntimeSnapshot()
        }
    }

    private func refreshRuntimeSnapshot() async throws {
        async let runtime = requestJSON("api/manager/runtime-config")
        async let performance = requestJSON("api/manager/performance")
        async let agent = requestJSON("api/agent/status")
        async let mode = requestJSON("api/manager/server-mode")
        let (runtimeResponse, performanceResponse, agentResponse, modeResponse) = try await (
            runtime, performance, agent, mode
        )
        runtimeSnapshot = [
            "runtime": runtimeResponse,
            "performance": performanceResponse,
            "agent": agentResponse,
            "server_mode": modeResponse,
        ]
        dashboardPerformanceSnapshot = performanceResponse
    }

    func loadTerminal() async {
        await loadPageData {
            let response = try await self.requestJSON("api/developer/terminal/output?limit=240")
            self.terminalLines = response["lines"] as? [String] ?? []
        }
        await refreshSGLangTerminal()
    }

    func refreshSGLangTerminal() async {
        do {
            let response = try await requestJSON("api/developer/sglang/output?limit=600")
            let lines = response["lines"] as? [String] ?? []
            if lines != sglangTerminalLines { sglangTerminalLines = lines }
            sglangTerminalIsRunning = response["running"] as? Bool ?? false
            sglangTerminalModel = response["model"] as? String ?? ""
            sglangTerminalError = nil
        } catch {
            sglangTerminalError = error.localizedDescription
        }
    }

    func sendTerminalCommand() async {
        let command = terminalCommandDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !command.isEmpty else { return }
        await performPageAction {
            _ = try await self.requestJSON(
                "api/developer/terminal",
                method: "POST",
                body: ["command": command]
            )
            self.terminalCommandDraft = ""
            try? await Task.sleep(for: .milliseconds(250))
            let response = try await self.requestJSON("api/developer/terminal/output?limit=240")
            self.terminalLines = response["lines"] as? [String] ?? []
        }
    }

    func loadCrew() async {
        await loadPageData {
            try await self.refreshCrewSnapshot()
        }
    }

    private func refreshCrewSnapshot() async throws {
        var response = try await requestJSON("api/crew/dashboard")
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        func decodeDashboard(_ response: [String: Any]) throws -> CrewDashboard {
            let data = try JSONSerialization.data(withJSONObject: response)
            return try decoder.decode(CrewDashboard.self, from: data)
        }
        var dashboard = try decodeDashboard(response)
        let selectedBot = dashboard.bots.first(where: { $0.id == selectedCrewBotID })
            ?? dashboard.bots.first
        let state = selectedBot?.managedInstance?.state ?? "not_created"
        let setupOrCleanupInProgress = [
            "not_created", "provisioning", "prepared", "creating", "cancelling", "deleting",
            "cancelled", "deleted", "delete_failed",
        ].contains(state)
        if let bot = selectedBot,
           bot.executionLocation == "local_mirage",
           bot.managedInstance?.instanceId != nil,
           !setupOrCleanupInProgress {
            _ = try await requestJSON("api/crew/bots/\(bot.id)/instance")
            response = try await requestJSON("api/crew/dashboard")
            dashboard = try decodeDashboard(response)
        }
        crewDashboard = dashboard
        if crewTaskBotID.isEmpty {
            crewTaskBotID = dashboard.bots.first?.id ?? ""
        }
        if dashboard.bots.isEmpty {
            selectedCrewBotID = nil
            selectedCrewConversationID = nil
            UserDefaults.standard.removeObject(forKey: "workshed.crewSelectedBot")
            UserDefaults.standard.removeObject(forKey: "workshed.crewSelectedConversation")
        } else {
            if !dashboard.bots.contains(where: { $0.id == selectedCrewBotID }) {
                selectedCrewBotID = dashboard.bots.first?.id
            }
            if let bot = dashboard.bots.first(where: { $0.id == selectedCrewBotID }) {
                selectedCrewConversationID = ensureCrewChatRoom(for: bot)
                persistCrewChatConversations()
            }
        }
    }

    @discardableResult
    private func ensureCrewChatRoom(for bot: CrewBot) -> UUID {
        if let existing = crewChatConversations.first(where: { $0.botID == bot.id }) {
            return existing.id
        }
        let room = CrewChatConversation(botID: bot.id, title: bot.name)
        crewChatConversations.insert(room, at: 0)
        return room.id
    }

    func selectCrewBot(_ bot: CrewBot) {
        selectedCrewBotID = bot.id
        selectedCrewConversationID = ensureCrewChatRoom(for: bot)
        isShowingCrewTasks = false
        crewChatDraft = ""
        crewEditingMessageID = nil
        crewEditingMessageDraft = ""
        crewChatAgentToolsAvailable = nil
        pageError = nil
        UserDefaults.standard.set(bot.id, forKey: "workshed.crewSelectedBot")
        if let selectedCrewConversationID {
            UserDefaults.standard.set(selectedCrewConversationID.uuidString, forKey: "workshed.crewSelectedConversation")
        } else {
            UserDefaults.standard.removeObject(forKey: "workshed.crewSelectedConversation")
        }
        persistCrewChatConversations()
    }

    func beginEditingCrewMessage(_ message: NativeChatMessage) {
        guard !isSendingCrewChat, message.role == "user" else { return }
        crewEditingMessageID = message.id
        crewEditingMessageDraft = message.content
        pageError = nil
    }

    func cancelEditingCrewMessage() {
        crewEditingMessageID = nil
        crewEditingMessageDraft = ""
    }

    func saveAndResendEditedCrewMessage(_ messageID: UUID) async {
        let edited = crewEditingMessageDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !edited.isEmpty, !isSendingCrewChat,
              let roomID = selectedCrewConversationID,
              let roomIndex = crewChatConversations.firstIndex(where: { $0.id == roomID }),
              let messageIndex = crewChatConversations[roomIndex].messages.firstIndex(where: { $0.id == messageID }),
              crewChatConversations[roomIndex].messages[messageIndex].role == "user" else { return }
        crewChatConversations[roomIndex].messages = Array(crewChatConversations[roomIndex].messages.prefix(messageIndex))
        crewChatConversations[roomIndex].updatedAt = .now
        crewChatDraft = edited
        cancelEditingCrewMessage()
        persistCrewChatConversations()
        await sendCrewChatMessage()
    }

    func deleteCrewBot(_ bot: CrewBot) async {
        guard !isSendingCrewChat, !isRunningCrewHandoff else { return }
        await performPageAction {
            _ = try await self.requestJSON("api/crew/bots/\(bot.id)", method: "DELETE")
            self.crewChatConversations.removeAll { $0.botID == bot.id }
            self.persistCrewChatConversations()
            let wasSelected = self.selectedCrewBotID == bot.id
            self.crewBotPendingDeletion = nil
            if wasSelected {
                self.selectedCrewBotID = nil
                self.selectedCrewConversationID = nil
                UserDefaults.standard.removeObject(forKey: "workshed.crewSelectedBot")
                UserDefaults.standard.removeObject(forKey: "workshed.crewSelectedConversation")
            }
            try await self.refreshCrewSnapshot()
            self.pageNotice = "\(bot.name) was deleted."
        }
    }

    func openCrewTaskWorkspace() {
        isShowingCrewTasks = true
        pageError = nil
        crewTaskBotID = selectedCrewBotID ?? crewDashboard?.bots.first?.id ?? ""
    }

    func beginCrewAgentHandoff() {
        guard let bot = selectedCrewBot, !isSendingCrewChat, !isRunningCrewHandoff else { return }
        let prompt = crewChatDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else {
            pageError = "Write the text task first, then choose Hand off to Agent."
            return
        }
        if selectedCrewConversationID == nil {
            selectedCrewConversationID = ensureCrewChatRoom(for: bot)
        }
        guard let conversationID = selectedCrewConversationID,
              crewChatConversations.contains(where: { $0.id == conversationID && $0.botID == bot.id }) else {
            pageError = "Could not open this Bot's chat."
            return
        }
        crewHandoffBotID = bot.id
        crewHandoffConversationID = conversationID
        crewHandoffPromptDraft = prompt
        let configured = Set(bot.members.map(\.agentId))
        let readyAgent = crewDashboard?.agents.first { configured.contains($0.id) && $0.status == "ready" }
        crewHandoffAgentID = readyAgent?.id ?? bot.members.first?.agentId ?? ""
        pageError = nil
        isShowingCrewHandoffConfirmation = true
    }

    func confirmCrewAgentHandoff() async {
        guard !isRunningCrewHandoff else { return }
        let prompt = crewHandoffPromptDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let bot = crewDashboard?.bots.first(where: { $0.id == crewHandoffBotID }),
              let conversationID = crewHandoffConversationID,
              crewChatConversations.contains(where: { $0.id == conversationID && $0.botID == bot.id }),
              !prompt.isEmpty,
              bot.members.contains(where: { $0.agentId == crewHandoffAgentID }) else {
            pageError = "Choose an Agent configured for this Bot and a valid text task."
            return
        }
        isShowingCrewHandoffConfirmation = false
        isRunningCrewHandoff = true
        pageError = nil
        defer { isRunningCrewHandoff = false }

        if crewChatDraft.trimmingCharacters(in: .whitespacesAndNewlines) == prompt {
            crewChatDraft = ""
        }
        let userMessage = NativeChatMessage(role: "user", content: prompt)
        appendCrewChatMessage(userMessage, to: conversationID)
        let statusMessageID = UUID()
        let agentName = crewDashboard?.agents.first(where: { $0.id == crewHandoffAgentID })?.name ?? crewHandoffAgentID
        appendCrewChatMessage(
            NativeChatMessage(
                id: statusMessageID,
                role: "assistant",
                content: "Handing one text-only task to \(agentName)…\n\n\(prompt)",
                handoffState: "queued"
            ),
            to: conversationID
        )

        var createdTaskID: String?
        do {
            let created = try await requestJSON(
                "api/crew/handoffs",
                method: "POST",
                body: [
                    "bot_id": bot.id,
                    "conversation_id": conversationID.uuidString,
                    "agent_id": crewHandoffAgentID,
                    "prompt": prompt,
                    "confirmed": true,
                ]
            )
            guard let item = created["item"] as? [String: Any],
                  let taskID = item["id"] as? String,
                  item["bot_id"] as? String == bot.id,
                  item["conversation_id"] as? String == conversationID.uuidString else {
                throw NativeAPIError.message("The server did not return a handoff for this Bot conversation.")
            }
            createdTaskID = taskID
            updateCrewHandoffMessage(
                botID: bot.id,
                conversationID: conversationID,
                messageID: statusMessageID,
                taskID: taskID,
                state: "running",
                content: "Handed off to \(agentName) · Running\n\n\(prompt)"
            )
            let runResponse = try await requestJSON(
                "api/crew/tasks/\(taskID)/run",
                method: "POST",
                timeoutInterval: 300
            )
            guard let completed = runResponse["item"] as? [String: Any],
                  completed["id"] as? String == taskID,
                  completed["bot_id"] as? String == bot.id,
                  completed["conversation_id"] as? String == conversationID.uuidString else {
                throw NativeAPIError.message("The handoff result did not match this Bot conversation.")
            }
            let state = completed["state"] as? String ?? "failed"
            let result = completed["result"] as? String ?? ""
            let error = completed["error"] as? String ?? "The Agent did not return a result."
            let outcome = state == "completed" ? result : error
            updateCrewHandoffMessage(
                botID: bot.id,
                conversationID: conversationID,
                messageID: statusMessageID,
                taskID: taskID,
                state: state,
                content: "Handed off to \(agentName) · \(state.capitalized)\n\n\(outcome)"
            )
        } catch {
            if let taskID = createdTaskID,
               let response = try? await requestJSON("api/crew/tasks/\(taskID)"),
               let item = response["item"] as? [String: Any],
               item["id"] as? String == taskID,
               item["bot_id"] as? String == bot.id,
               item["conversation_id"] as? String == conversationID.uuidString {
                let state = item["state"] as? String ?? "failed"
                let result = item["result"] as? String ?? ""
                let detail = state == "cancelled"
                    ? "Agent handoff was cancelled."
                    : (!result.isEmpty ? result : ((item["error"] as? String) ?? error.localizedDescription))
                updateCrewHandoffMessage(
                    botID: bot.id,
                    conversationID: conversationID,
                    messageID: statusMessageID,
                    taskID: taskID,
                    state: state,
                    content: "Agent handoff · \(state.capitalized)\n\n\(detail)"
                )
                return
            }
            updateCrewHandoffMessage(
                botID: bot.id,
                conversationID: conversationID,
                messageID: statusMessageID,
                state: "failed",
                content: "Agent handoff failed. No automatic retry was attempted.\n\n\(error.localizedDescription)"
            )
        }
    }

    func cancelCrewAgentHandoff(taskID: String, botID: String, conversationID: UUID, messageID: UUID) async {
        do {
            let response = try await requestJSON("api/crew/tasks/\(taskID)/cancel", method: "POST")
            let task = response["item"] as? [String: Any]
            let state = task?["state"] as? String ?? "cancel_requested"
            updateCrewHandoffMessage(
                botID: botID,
                conversationID: conversationID,
                messageID: messageID,
                taskID: taskID,
                state: state,
                content: state == "cancelled"
                    ? "Agent handoff cancelled before running."
                    : "Cancellation requested. Waiting for the current text inference to stop."
            )
        } catch {
            pageError = "Could not request handoff cancellation: \(error.localizedDescription)"
        }
    }

    func sendCrewChatMessage() async {
        let message = crewChatDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty, !isSendingCrewChat, !isRunningCrewHandoff,
              let bot = selectedCrewBot else { return }
        if selectedCrewConversationID == nil { selectedCrewConversationID = ensureCrewChatRoom(for: bot) }
        guard let conversationID = selectedCrewConversationID,
              let conversationIndex = crewChatConversations.firstIndex(where: { $0.id == conversationID && $0.botID == bot.id }) else {
            pageError = "Could not open this Bot's chat."
            return
        }

        let history = crewChatConversations[conversationIndex].messages.map {
            ["role": $0.role, "content": $0.content]
        }
        crewChatConversations[conversationIndex].messages.append(NativeChatMessage(role: "user", content: message))
        crewChatConversations[conversationIndex].updatedAt = .now
        crewChatDraft = ""
        persistCrewChatConversations()

        let model = selectedModel.isEmpty
            ? (modelsPayload["active_model"] as? String ?? "default")
            : selectedModel
        isSendingCrewChat = true
        isStreamingCrewChat = false
        beginAgentProgress(forCrew: true)
        pageError = nil
        defer {
            isSendingCrewChat = false
            isStreamingCrewChat = false
        }

        let assistantMessageID = UUID()
        var streamedReply = ""
        do {
            let result = try await requestChatStream(
                message: message,
                history: history,
                model: model,
                conversationID: conversationID.uuidString,
                crewBotID: bot.id,
                onStreamStart: {
                    self.beginModelProcessingProgress(forCrew: true)
                },
                onAnswerDelta: { delta in
                    if !delta.isEmpty { self.beginWritingAgentResponse(forCrew: true) }
                    streamedReply += delta
                    self.isStreamingCrewChat = true
                    self.upsertCrewStreamedMessage(id: assistantMessageID, content: streamedReply, to: conversationID)
                },
                onAnswerReplace: { replacement in
                    self.beginWritingAgentResponse(forCrew: true)
                    streamedReply = replacement
                    self.isStreamingCrewChat = true
                    self.upsertCrewStreamedMessage(id: assistantMessageID, content: replacement, to: conversationID)
                },
                onToolStatus: { message, tool, status in
                    self.recordAgentToolProgress(
                        message: message,
                        tool: tool,
                        status: status,
                        forCrew: true
                    )
                },
                onToolAvailability: { available in
                    self.crewChatAgentToolsAvailable = available
                }
            )
            crewChatAgentToolsAvailable = result["agent_tools_available"] as? Bool
            let reply = result["reply"] as? String ?? streamedReply
            guard !reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw NativeAPIError.message("\(bot.name) returned an empty response.")
            }
            if streamedReply.isEmpty {
                appendCrewChatMessage(NativeChatMessage(id: assistantMessageID, role: "assistant", content: reply), to: conversationID)
            } else {
                if streamedReply != reply {
                    upsertCrewStreamedMessage(id: assistantMessageID, content: reply, to: conversationID)
                }
                persistCrewChatConversations()
            }
            finishAgentProgress(forCrew: true, success: true)
        } catch {
            if !streamedReply.isEmpty { persistCrewChatConversations() }
            finishAgentProgress(forCrew: true, success: false)
            pageError = error.localizedDescription
        }
    }

    func saveCrewBot() async {
        await performPageAction {
            let localAgentID = "local:workshed-agent"
            let existing = self.crewDashboard?.bots.first { $0.id == self.crewBotEditingID }
            let members = self.crewBotSelectedMemberIDs.sorted().map {
                ["agent_id": $0, "required": !self.crewBotOptionalMemberIDs.contains($0)] as [String: Any]
            }
            guard !members.isEmpty else {
                throw NativeAPIError.message("Choose at least one Crew member.")
            }
            let coordinator = self.crewBotCoordinatorID.isEmpty ? localAgentID : self.crewBotCoordinatorID
            guard self.crewBotSelectedMemberIDs.contains(coordinator) else {
                throw NativeAPIError.message("The coordinator must also be a Crew member.")
            }
            guard !self.crewBotExecutionLocationDraft.isEmpty else {
                throw NativeAPIError.message("Choose an execution location before saving this Bot.")
            }
            let selectedProfile = self.crewBotExecutionCatalog?.environmentProfiles.first {
                $0.selectionID == self.crewBotEnvironmentProfileSelection
            }
            if self.crewBotExecutionLocationDraft != "legacy_inference" && selectedProfile == nil {
                throw NativeAPIError.message("Choose an environment profile for this execution location.")
            }
            if let selectedProfile,
               selectedProfile.executionLocation != self.crewBotExecutionLocationDraft {
                throw NativeAPIError.message("The environment profile must match the selected execution location.")
            }
            let environmentProfile: Any
            if let selectedProfile {
                environmentProfile = ["id": selectedProfile.id, "version": selectedProfile.version]
            } else {
                environmentProfile = NSNull()
            }
            let environmentSettings: Any
            if selectedProfile != nil {
                environmentSettings = [
                    "schema_version": "workshed.bot.environment.v1",
                    "resources": [
                        "cpu_count": self.crewBotCPUCountDraft,
                        "memory_mib": self.crewBotMemoryMiBDraft,
                        "disk_gib": self.crewBotDiskGiBDraft,
                    ],
                    "permissions": [
                        "network_mode": self.crewBotNetworkAccessDraft ? "outbound" : "none",
                        "host_mounts": false,
                        "host_credentials": false,
                    ],
                ] as [String: Any]
            } else {
                environmentSettings = NSNull()
            }
            _ = try await self.requestJSON(
                "api/crew/bots",
                method: "POST",
                body: [
                    "id": existing?.id as Any? ?? NSNull(),
                    "name": self.crewBotNameDraft,
                    "description": self.crewBotDescriptionDraft,
                    "instructions": self.crewBotInstructionsDraft,
                    "starters": existing?.starters ?? [],
                    "knowledge_files": existing?.knowledgeFiles ?? [],
                    "tool_scopes": existing?.toolScopes ?? [],
                    "members": members,
                    "coordinator_agent_id": coordinator,
                    "execution_location": self.crewBotExecutionLocationDraft,
                    "environment_profile": environmentProfile,
                    "environment_settings": environmentSettings,
                ]
            )
            self.crewBotNameDraft = ""
            self.crewBotDescriptionDraft = ""
            self.crewBotInstructionsDraft = ""
            self.crewBotExecutionLocationDraft = ""
            self.crewBotEnvironmentProfileSelection = ""
            self.crewBotCPUCountDraft = 2
            self.crewBotMemoryMiBDraft = 512
            self.crewBotDiskGiBDraft = 2
            self.crewBotNetworkAccessDraft = false
            self.crewBotEditingID = nil
            self.crewBotBuilderPrompt = ""
            self.isShowingBotComposer = false
            await self.loadCrew()
            self.pageNotice = existing == nil ? "Bot saved." : "Bot updated."
        }
    }

    func createCrewBotInstance(_ bot: CrewBot, retry: Bool = false) async {
        await performPageAction {
            let action = retry ? "retry" : "create"
            _ = try await self.requestJSON(
                "api/crew/bots/\(bot.id)/instance/\(action)",
                method: retry ? "POST" : "POST"
            )
            try await self.refreshCrewSnapshot()
            self.pageNotice = retry ? "Mirage VM setup was retried." : "Mirage VM setup was started."
        }
    }

    func cancelCrewBotInstance(_ bot: CrewBot) async {
        await performPageAction {
            _ = try await self.requestJSON(
                "api/crew/bots/\(bot.id)/instance/cancel",
                method: "POST"
            )
            try await self.refreshCrewSnapshot()
            self.pageNotice = "Workshed will confirm cleanup before marking this VM cancelled."
        }
    }

    func openBotComposer(editing bot: CrewBot? = nil) {
        crewBotEditingID = bot?.id
        crewBotNameDraft = bot?.name ?? ""
        crewBotDescriptionDraft = bot?.description ?? ""
        crewBotInstructionsDraft = bot?.instructions ?? ""
        crewBotSelectedMemberIDs = Set(bot?.members.map(\.agentId) ?? ["local:workshed-agent"])
        crewBotOptionalMemberIDs = Set(bot?.members.filter { !$0.required }.map(\.agentId) ?? [])
        crewBotCoordinatorID = bot?.coordinatorAgentId ?? "local:workshed-agent"
        crewBotExecutionLocationDraft = bot?.executionLocation ?? "legacy_inference"
        crewBotEnvironmentProfileSelection = bot?.environmentProfile?.selectionID ?? ""
        crewBotCPUCountDraft = bot?.environmentSettings?.resources.cpuCount ?? 2
        crewBotMemoryMiBDraft = bot?.environmentSettings?.resources.memoryMiB ?? 512
        crewBotDiskGiBDraft = bot?.environmentSettings?.resources.diskGiB ?? 2
        crewBotNetworkAccessDraft = bot?.environmentSettings?.permissions.networkMode == "outbound"
        isShowingBotComposer = true
    }

    func buildCrewBotDraft() async {
        await performPageAction {
            let localAgentID = "local:workshed-agent"
            let members = self.crewBotSelectedMemberIDs.sorted().map {
                ["agent_id": $0, "required": !self.crewBotOptionalMemberIDs.contains($0)] as [String: Any]
            }
            let draft: [String: Any] = [
                "name": self.crewBotNameDraft,
                "description": self.crewBotDescriptionDraft,
                "instructions": self.crewBotInstructionsDraft,
                "starters": self.crewDashboard?.bots.first { $0.id == self.crewBotEditingID }?.starters ?? [],
                "knowledge_files": self.crewDashboard?.bots.first { $0.id == self.crewBotEditingID }?.knowledgeFiles ?? [],
                "tool_scopes": self.crewDashboard?.bots.first { $0.id == self.crewBotEditingID }?.toolScopes ?? [],
                "members": members.isEmpty ? [["agent_id": localAgentID, "required": true]] : members,
                "coordinator_agent_id": self.crewBotCoordinatorID,
            ]
            let response = try await self.requestJSON(
                "api/crew/builder",
                method: "POST",
                body: ["prompt": self.crewBotBuilderPrompt, "draft": draft]
            )
            guard let candidate = response["draft"] as? [String: Any] else {
                throw NativeAPIError.message("Workshed-Agent did not return a Bot draft.")
            }
            self.crewBotNameDraft = candidate["name"] as? String ?? self.crewBotNameDraft
            self.crewBotDescriptionDraft = candidate["description"] as? String ?? self.crewBotDescriptionDraft
            self.crewBotInstructionsDraft = candidate["instructions"] as? String ?? self.crewBotInstructionsDraft
            if let members = candidate["members"] as? [[String: Any]] {
                self.crewBotSelectedMemberIDs = Set(members.compactMap { $0["agent_id"] as? String })
                self.crewBotOptionalMemberIDs = Set(members.compactMap {
                    ($0["required"] as? Bool == false) ? $0["agent_id"] as? String : nil
                })
            }
            self.crewBotCoordinatorID = candidate["coordinator_agent_id"] as? String ?? self.crewBotCoordinatorID
            self.crewBotBuilderPrompt = ""
            self.pageNotice = "Workshed-Agent drafted the Bot changes. Review them before saving."
        }
    }

    func createCrewTask() async {
        await performPageAction {
            let response = try await self.requestJSON(
                "api/crew/tasks",
                method: "POST",
                body: [
                    "bot_id": self.crewTaskBotID,
                    "title": self.crewTaskTitleDraft,
                    "prompt": self.crewTaskPromptDraft,
                    "materials": [],
                ]
            )
            guard let item = response["item"] as? [String: Any],
                  let taskID = item["id"] as? String else {
                throw NativeAPIError.message("The server did not return the new task.")
            }
            self.crewTaskTitleDraft = ""
            self.crewTaskPromptDraft = ""
            self.isShowingTaskComposer = false
            await self.loadCrew()
            self.pageNotice = "Task queued. Use Run to start it."
            _ = taskID
        }
    }

    func runCrewTask(_ task: CrewTask) async {
        await performPageAction {
            _ = try await self.requestJSON("api/crew/tasks/\(task.id)/run", method: "POST")
            await self.loadCrew()
            self.pageNotice = "Task finished."
        }
    }

    func cancelCrewTask(_ task: CrewTask) async {
        await performPageAction {
            _ = try await self.requestJSON("api/crew/tasks/\(task.id)/cancel", method: "POST")
            await self.loadCrew()
            self.pageNotice = "Cancellation requested."
        }
    }

    func createWorkOrder() async {
        await performPageAction {
            _ = try await self.requestJSON(
                "api/manager/workshed/work-orders",
                method: "POST",
                body: ["work_order": ["name": self.workOrderNameDraft]]
            )
            self.workOrderNameDraft = ""
            self.isShowingWorkOrderComposer = false
            await self.loadWorkshed()
            self.pageNotice = "Work order created. Open the block editor to configure its steps."
        }
    }

    var workOrderEditorBlocks: [NativeRecord] {
        let blocks = workOrderEditorOrder?["blocks"] as? [[String: Any]] ?? []
        return blocks.sorted { ($0["order"] as? Int ?? 0) < ($1["order"] as? Int ?? 0) }
            .map(NativeRecord.init)
    }

    var workOrderEditorDefinitions: [[String: Any]] {
        let definitions = workshedCapabilities["blocks"] as? [[String: Any]] ?? []
        return definitions.filter {
            ($0["type_id"] as? String) != "model_development" &&
                ($0["available"] as? Bool ?? true)
        }
    }

    func openWorkOrderEditor(_ order: NativeRecord) {
        workOrderEditorOrder = order.data
        workshedPreflight = nil
        acceptedWorkOrderConsents = []
        quantizationWorkflowError = nil
        quantizationWorkflowNotice = nil
        workOrderEditorSearch = ""
        workOrderEditorCategory = "all"
        if !workOrderEditorDefinitions.contains(where: { $0["type_id"] as? String == workOrderEditorNewBlockType }) {
            workOrderEditorNewBlockType = workOrderEditorDefinitions.first?["type_id"] as? String ?? ""
        }
        isEditingWorkOrderInPage = true
    }

    var quantizationWorkflowHasEditableSteps: Bool {
        let blocks = workOrderEditorOrder?["blocks"] as? [[String: Any]] ?? []
        return blocks.contains { $0["locked"] as? Bool != true }
    }

    func generateQuantizationWorkflowFromDescription() async {
        guard let existing = workOrderEditorOrder else {
            quantizationWorkflowError = "Open a saved Work Order before generating steps."
            return
        }
        let description = quantizationWorkflowDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !description.isEmpty else {
            quantizationWorkflowError = "Describe the quantization request first."
            return
        }
        guard !isGeneratingQuantizationWorkflow else { return }
        isGeneratingQuantizationWorkflow = true
        quantizationWorkflowError = nil
        quantizationWorkflowNotice = nil
        defer { isGeneratingQuantizationWorkflow = false }
        do {
            let response = try await requestJSON(
                "api/manager/workshed/quantization-workflow-draft",
                method: "POST",
                body: ["description": description]
            )
            guard let workflow = response["workflow"] as? [String: Any],
                  let generatedBlocks = workflow["blocks"] as? [[String: Any]],
                  generatedBlocks.count == 3,
                  let generatedEdges = workflow["edges"] as? [[String: Any]],
                  generatedEdges.count == 2 else {
                throw NativeAPIError.message("The generator did not return the three checked quantization steps.")
            }
            var draft = existing
            let existingBlocks = draft["blocks"] as? [[String: Any]] ?? []
            var lockedRoot = existingBlocks.filter { $0["locked"] as? Bool == true }
            if let targetModel = workflow["target_model"] as? String,
               !targetModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               let rootIndex = lockedRoot.firstIndex(where: { $0["type_id"] as? String == "model_development" }) {
                var params = lockedRoot[rootIndex]["params"] as? [String: Any] ?? [:]
                if (params["model_name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    params["model_name"] = targetModel
                    lockedRoot[rootIndex]["params"] = params
                    var origins = lockedRoot[rootIndex]["param_origins"] as? [String: Any] ?? [:]
                    origins["model_name"] = ["kind": "user"]
                    lockedRoot[rootIndex]["param_origins"] = origins
                }
            }
            draft["name"] = workflow["title"] as? String ?? existing["name"]
            draft["blocks"] = lockedRoot + generatedBlocks
            draft["edges"] = generatedEdges
            workOrderEditorOrder = draft
            workshedPreflight = nil
            acceptedWorkOrderConsents = []
            let modelMissing = workflow["model_missing"] as? Bool == true
            quantizationWorkflowNotice = modelMissing
                ? "Added three editable steps. Choose a local model in the first step; nothing was saved or run."
                : "Added three editable steps to this Work Order. Review or edit them, then Save or Run. Nothing was saved or run."
        } catch {
            quantizationWorkflowError = error.localizedDescription
        }
    }

    func cancelWorkOrderEditor() {
        isEditingWorkOrderInPage = false
        workOrderEditorOrder = nil
        workOrderEditorSearch = ""
        workOrderEditorCategory = "all"
    }

    func setWorkOrderName(_ value: String) {
        guard var draft = workOrderEditorOrder else { return }
        draft["name"] = value
        workOrderEditorOrder = draft
        workshedPreflight = nil
    }

    func setWorkOrderBlockLane(_ blockID: String, lane: String) {
        updateWorkOrderBlock(blockID) { $0["lane"] = lane }
    }

    func setWorkOrderBlockParameter(_ blockID: String, key: String, value: Any) {
        updateWorkOrderBlock(blockID) { block in
            var params = block["params"] as? [String: Any] ?? [:]
            params[key] = value
            block["params"] = params
            var origins = block["param_origins"] as? [String: Any] ?? [:]
            origins[key] = ["kind": "user"]
            block["param_origins"] = origins
        }
    }

    func addWorkOrderBlock() {
        guard var draft = workOrderEditorOrder,
              let definition = workOrderEditorDefinitions.first(where: {
                  $0["type_id"] as? String == workOrderEditorNewBlockType
              }),
              let typeID = definition["type_id"] as? String else { return }
        var blocks = draft["blocks"] as? [[String: Any]] ?? []
        let safeID = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let blockID = "\(typeID)_\(safeID)"
        let category = (definition["category"] as? String ?? "").lowercased()
        let preferredLane: String = switch category {
        case "models", "data": "source"
        case "test_compare": "verify"
        case "deliver": "deliver"
        default: "improve"
        }
        let allowedLanes = definition["allowed_lanes"] as? [String] ?? []
        let lane = allowedLanes.contains(preferredLane) || allowedLanes.isEmpty
            ? preferredLane : (allowedLanes.first ?? "improve")
        let newBlock: [String: Any] = [
            "id": blockID,
            "type_id": typeID,
            "lane": lane,
            "order": blocks.count,
            "definition_version": definition["definition_version"] as? Int ?? 1,
            "params": [String: Any](),
            "param_origins": [String: Any](),
            "input_bindings": [String: Any](),
        ]
        let previousBlocks = blocks
        blocks.append(newBlock)
        draft["blocks"] = blocks
        var edges = draft["edges"] as? [[String: Any]] ?? []
        let inputs = definition["inputs"] as? [[String: Any]] ?? []
        for input in inputs {
            guard let inputName = input["name"] as? String,
                  let inputType = input["type"] as? String else { continue }
            var upstream: (String, String, String)?
            for candidate in previousBlocks.reversed() {
                guard let candidateID = candidate["id"] as? String,
                      let candidateType = candidate["type_id"] as? String,
                      let sourceDefinition = workshedCapabilities["blocks"] as? [[String: Any]] else { continue }
                let sourceOutputs = sourceDefinition.first(where: { $0["type_id"] as? String == candidateType })?["outputs"] as? [[String: Any]] ?? []
                if let output = sourceOutputs.first(where: { output in
                    guard let outputType = output["type"] as? String else { return false }
                    return outputType == inputType || Set([outputType, inputType]).isSubset(of: ["Number", "Integer"])
                }), let outputName = output["name"] as? String, let outputType = output["type"] as? String {
                    upstream = (candidateID, outputName, outputType)
                    break
                }
            }
            if let (sourceID, outputName, outputType) = upstream {
                edges.append([
                    "from": ["block_id": sourceID, "port": outputName, "type": outputType],
                    "to": ["block_id": blockID, "port": inputName, "type": inputType],
                ])
            }
        }
        draft["edges"] = edges
        workOrderEditorOrder = draft
        workshedPreflight = nil
    }

    func removeWorkOrderBlock(_ blockID: String) {
        guard var draft = workOrderEditorOrder else { return }
        let blocks = (draft["blocks"] as? [[String: Any]] ?? []).filter {
            ($0["id"] as? String) != blockID && ($0["locked"] as? Bool != true)
        }
        draft["blocks"] = blocks.enumerated().map { index, block in
            var value = block
            value["order"] = index
            return value
        }
        draft["edges"] = (draft["edges"] as? [[String: Any]] ?? []).filter { edge in
            let source = edge["from"] as? [String: Any] ?? [:]
            let target = edge["to"] as? [String: Any] ?? [:]
            return (source["block_id"] as? String) != blockID && (target["block_id"] as? String) != blockID
        }
        workOrderEditorOrder = draft
        workshedPreflight = nil
    }

    func saveWorkOrderEditor() async {
        await performPageAction {
            guard let draft = self.workOrderEditorOrder,
                  let orderID = draft["id"] as? String else {
                throw NativeAPIError.message("Select a saved work order before editing it.")
            }
            let revision = draft["revision"] as? Int ?? 1
            _ = try await self.requestJSON(
                "api/manager/workshed/work-orders/\(orderID)",
                method: "PUT",
                body: ["work_order": draft, "expected_revision": revision]
            )
            self.isEditingWorkOrderInPage = false
            self.workOrderEditorOrder = nil
            await self.loadWorkshed()
            self.pageNotice = "Work order saved. Review the run plan before starting it."
        }
    }

    func runWorkOrderEditor() async {
        await performPageAction {
            guard let draft = self.workOrderEditorOrder,
                  let orderID = draft["id"] as? String else {
                throw NativeAPIError.message("Select a saved Work Order before running it.")
            }
            let revision = draft["revision"] as? Int ?? 1
            let saveResponse = try await self.requestJSON(
                "api/manager/workshed/work-orders/\(orderID)",
                method: "PUT",
                body: ["work_order": draft, "expected_revision": revision]
            )
            self.workOrderEditorOrder = saveResponse["work_order"] as? [String: Any] ?? draft
            let preflight = try await self.requestJSON(
                "api/manager/workshed/preflight",
                method: "POST",
                body: ["work_order_id": orderID]
            )
            self.workshedPreflight = preflight
            guard preflight["ok"] as? Bool == true,
                  let preflightID = preflight["preflight_id"] as? String else {
                self.isEditingWorkOrderInPage = true
                self.pageNotice = "Run is blocked. See the step-specific issues in the run plan."
                return
            }
            let requiredConsents = preflight["required_consents"] as? [String] ?? []
            guard requiredConsents.isEmpty else {
                self.isEditingWorkOrderInPage = false
                self.workOrderEditorOrder = nil
                try await self.refreshWorkshedSnapshot()
                self.pageNotice = "Review the required consent before starting this run."
                return
            }
            self.isEditingWorkOrderInPage = false
            self.workOrderEditorOrder = nil
            self.acceptedWorkOrderConsents = []
            _ = try await self.requestJSON(
                "api/manager/workshed/runs",
                method: "POST",
                body: ["preflight_id": preflightID, "accepted_consent_ids": [String]()]
            )
            self.workshedPreflight = nil
            try await self.refreshWorkshedSnapshot()
            self.pageNotice = "Run started. Generating and saving alone never starts a run."
        }
    }

    private func updateWorkOrderBlock(_ blockID: String, update: (inout [String: Any]) -> Void) {
        guard var draft = workOrderEditorOrder else { return }
        var blocks = draft["blocks"] as? [[String: Any]] ?? []
        guard let index = blocks.firstIndex(where: { ($0["id"] as? String) == blockID }) else { return }
        update(&blocks[index])
        draft["blocks"] = blocks
        workOrderEditorOrder = draft
        workshedPreflight = nil
        acceptedWorkOrderConsents = []
    }

    func preflightWorkOrder(_ order: NativeRecord) async {
        selectedWorkOrderID = order.id
        acceptedWorkOrderConsents = []
        await performPageAction {
            let response = try await self.requestJSON(
                "api/manager/workshed/preflight",
                method: "POST",
                body: ["work_order_id": order.id]
            )
            self.workshedPreflight = response
            if response["ok"] as? Bool == true {
                self.pageNotice = "Review the run plan and any required consent before starting."
            }
        }
    }

    func selectWorkOrder(_ order: NativeRecord) {
        selectedWorkOrderID = order.id
        workshedPreflight = nil
        acceptedWorkOrderConsents = []
    }

    func startWorkOrder() async {
        guard let preflight = workshedPreflight,
              let preflightID = preflight["preflight_id"] as? String else { return }
        await performPageAction {
            _ = try await self.requestJSON(
                "api/manager/workshed/runs",
                method: "POST",
                body: [
                    "preflight_id": preflightID,
                    "accepted_consent_ids": Array(self.acceptedWorkOrderConsents),
                ]
            )
            self.workshedPreflight = nil
            await self.loadWorkshed()
            self.pageNotice = "Run started. The run list will show its current state."
        }
    }

    func loadWorkshed() async {
        await loadPageData {
            try await self.refreshWorkshedSnapshot()
        }
        await loadWorkflowDrafts()
    }

    func loadWorkflowDrafts() async {
        guard !isLoadingWorkflowDrafts else { return }
        isLoadingWorkflowDrafts = true
        defer { isLoadingWorkflowDrafts = false }
        do {
            let response = try await requestJSON("api/manager/workshed/workflow-drafts")
            let items = response["items"] as? [[String: Any]] ?? []
            savedWorkflowDrafts = items.compactMap { item in
                guard let id = item["id"] as? String,
                      let draft = item["draft"] as? [String: Any],
                      let title = draft["title"] as? String else { return nil }
                return SavedWorkflowDraft(id: id, title: title, updatedAt: item["updated_at"] as? String ?? "")
            }
            if !selectedWorkflowDraftID.isEmpty,
               !savedWorkflowDrafts.contains(where: { $0.id == selectedWorkflowDraftID }) {
                selectedWorkflowDraftID = ""
            }
        } catch {
            workflowDraftError = "Saved text drafts could not be loaded: \(error.localizedDescription)"
        }
    }

    func openWorkflowDraft(_ id: String) async {
        guard !id.isEmpty, !isRunningWorkflowDraft else { return }
        workflowDraftError = nil
        workflowDraftNotice = nil
        clearWorkflowRunResults()
        do {
            let response = try await requestJSON("api/manager/workshed/workflow-drafts/\(id)")
            guard let item = response["item"] as? [String: Any],
                  let savedID = item["id"] as? String,
                  let draft = item["draft"] as? [String: Any] else {
                throw NativeAPIError.message("The saved workflow draft response was incomplete.")
            }
            let parsed = try validatedWorkflowDraft(draft)
            workflowDraftID = savedID
            selectedWorkflowDraftID = savedID
            workflowDraftTitle = parsed.title
            workflowDraftSteps = parsed.steps
            workflowDraftNotice = "Opened a saved text draft. It has not been run."
        } catch {
            workflowDraftError = "Saved text draft could not be opened: \(error.localizedDescription)"
        }
    }

    func saveWorkflowDraft() async {
        guard !workflowDraftSteps.isEmpty, !isSavingWorkflowDraft, !isRunningWorkflowDraft else { return }
        let trimmedTitle = workflowDraftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty, trimmedTitle.count <= 80 else {
            workflowDraftError = "Draft title must be between 1 and 80 characters."
            return
        }
        isSavingWorkflowDraft = true
        workflowDraftError = nil
        workflowDraftNotice = nil
        defer { isSavingWorkflowDraft = false }

        let draft: [String: Any] = [
            "version": 1,
            "title": trimmedTitle,
            "steps": workflowDraftSteps.map { step -> [String: Any] in
                if step.kind == "translate" {
                    return ["kind": step.kind, "language": step.language]
                }
                return ["kind": step.kind, "limit": step.limit]
            },
        ]
        let isUpdate = workflowDraftID != nil
        let path = isUpdate
            ? "api/manager/workshed/workflow-drafts/\(workflowDraftID!)"
            : "api/manager/workshed/workflow-drafts"
        do {
            let response = try await requestJSON(
                path,
                method: isUpdate ? "PUT" : "POST",
                body: ["draft": draft]
            )
            guard let item = response["item"] as? [String: Any],
                  let id = item["id"] as? String else {
                throw NativeAPIError.message("The saved workflow draft response was incomplete.")
            }
            workflowDraftID = id
            selectedWorkflowDraftID = id
            workflowDraftTitle = trimmedTitle
            clearWorkflowRunResults()
            await loadWorkflowDrafts()
            workflowDraftNotice = isUpdate ? "Draft changes saved locally. Nothing was run." : "Draft saved locally. Nothing was run."
        } catch {
            workflowDraftError = "Text draft could not be saved: \(error.localizedDescription)"
        }
    }

    private func validatedWorkflowDraft(_ draft: [String: Any]) throws -> (title: String, steps: [WorkflowDraftStep]) {
        guard draft["version"] as? Int == 1,
              let title = draft["title"] as? String,
              !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              title.count <= 80,
              let rawSteps = draft["steps"] as? [[String: Any]],
              (1...6).contains(rawSteps.count) else {
            throw NativeAPIError.message("The model returned an invalid workflow draft.")
        }

        let supportedLanguages = Set(["en", "zh-Hans", "zh-Hant", "fr", "de", "ja", "es", "ko"])
        var steps: [WorkflowDraftStep] = []
        for rawStep in rawSteps {
            guard let kind = rawStep["kind"] as? String else {
                throw NativeAPIError.message("The workflow draft contains an invalid step.")
            }
            switch kind {
            case "summarize", "extract_key_points":
                guard let limit = rawStep["limit"] as? Int, (1...8).contains(limit) else {
                    throw NativeAPIError.message("The workflow draft contains an invalid step parameter.")
                }
                steps.append(WorkflowDraftStep(kind: kind, limit: limit, language: "en"))
            case "translate":
                guard let language = rawStep["language"] as? String,
                      supportedLanguages.contains(language) else {
                    throw NativeAPIError.message("The workflow draft contains an unsupported translation language.")
                }
                steps.append(WorkflowDraftStep(kind: kind, limit: 3, language: language))
            default:
                throw NativeAPIError.message("The workflow draft contains an unsupported step.")
            }
        }
        return (title, steps)
    }

    func generateWorkflowDraft() async {
        let description = workflowDraftDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !description.isEmpty, description.count <= 2_000 else {
            workflowDraftError = "Describe the workflow in 1–2,000 characters."
            return
        }
        guard !isGeneratingWorkflowDraft, !isRunningWorkflowDraft else { return }

        isGeneratingWorkflowDraft = true
        workflowDraftError = nil
        workflowDraftNotice = nil
        clearWorkflowRunResults()
        defer { isGeneratingWorkflowDraft = false }

        do {
            let response = try await requestJSON(
                "api/manager/workshed/workflow-draft",
                method: "POST",
                body: ["description": description]
            )
            guard let draft = response["draft"] as? [String: Any] else {
                throw NativeAPIError.message("The configured model returned an invalid workflow draft. Nothing was saved or run.")
            }
            let parsed = try validatedWorkflowDraft(draft)
            workflowDraftID = nil
            selectedWorkflowDraftID = ""
            workflowDraftTitle = parsed.title
            workflowDraftSteps = parsed.steps
            workflowDraftNotice = "Draft generated for review. Save it explicitly to keep it. Nothing was run."
        } catch {
            workflowDraftError = error.localizedDescription
        }
    }

    func setWorkflowDraftStepKind(_ kind: String, at index: Int) {
        guard workflowDraftSteps.indices.contains(index),
              ["summarize", "extract_key_points", "translate"].contains(kind) else { return }
        workflowDraftSteps[index].kind = kind
        clearWorkflowRunResults()
    }

    func setWorkflowDraftStepLimit(_ limit: Int, at index: Int) {
        guard workflowDraftSteps.indices.contains(index) else { return }
        workflowDraftSteps[index].limit = min(8, max(1, limit))
        clearWorkflowRunResults()
    }

    func setWorkflowDraftStepLanguage(_ language: String, at index: Int) {
        guard workflowDraftSteps.indices.contains(index),
              ["en", "zh-Hans", "zh-Hant", "fr", "de", "ja", "es", "ko"].contains(language) else { return }
        workflowDraftSteps[index].language = language
        clearWorkflowRunResults()
    }

    func clearWorkflowRunResults() {
        workflowRunResults = []
        workflowRunModel = ""
        workflowRunError = nil
    }

    func runWorkflowDraft() async {
        guard let draftID = workflowDraftID, !draftID.isEmpty else {
            workflowRunError = "Save or open this text draft before running it."
            return
        }
        let inputText = workflowRunInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !inputText.isEmpty, inputText.count <= 32_000 else {
            workflowRunError = "Enter text between 1 and 32,000 characters."
            return
        }
        guard !isRunningWorkflowDraft, !isGeneratingWorkflowDraft, !isSavingWorkflowDraft else { return }

        clearWorkflowRunResults()
        isRunningWorkflowDraft = true
        defer { isRunningWorkflowDraft = false }

        let draft: [String: Any] = [
            "version": 1,
            "title": workflowDraftTitle.trimmingCharacters(in: .whitespacesAndNewlines),
            "steps": workflowDraftSteps.map { step -> [String: Any] in
                if step.kind == "translate" {
                    return ["kind": step.kind, "language": step.language]
                }
                return ["kind": step.kind, "limit": step.limit]
            },
        ]
        do {
            let response = try await requestJSON(
                "api/manager/workshed/workflow-drafts/\(draftID)/run",
                method: "POST",
                body: ["input_text": inputText, "draft": draft],
                timeoutInterval: 1_200
            )
            guard response["ok"] as? Bool == true,
                  let rawResults = response["results"] as? [[String: Any]],
                  let finalOutput = response["final_output"] as? String else {
                throw NativeAPIError.message("The workflow returned an incomplete result.")
            }
            workflowRunResults = rawResults.compactMap { item in
                guard let index = item["index"] as? Int,
                      let kind = item["kind"] as? String,
                      let output = item["output"] as? String else { return nil }
                return WorkflowDraftRunStep(index: index, kind: kind, output: output)
            }
            guard workflowRunResults.count == workflowDraftSteps.count,
                  workflowRunResults.last?.output == finalOutput else {
                clearWorkflowRunResults()
                throw NativeAPIError.message("The workflow returned an incomplete step result.")
            }
            workflowRunModel = response["model"] as? String ?? "Configured SGLang model"
        } catch {
            workflowRunError = error.localizedDescription
        }
    }

    private func refreshWorkshedSnapshot() async throws {
        async let capabilities = requestJSON("api/manager/workshed/capabilities")
        async let orders = requestJSON("api/manager/workshed/work-orders")
        async let runs = requestJSON("api/manager/workshed/runs")
        async let artifacts = requestJSON("api/manager/workshed/artifacts")
        let (capabilityResponse, orderResponse, runResponse, artifactResponse) = try await (
            capabilities, orders, runs, artifacts
        )
        workshedCapabilities = capabilityResponse
        workshedOrders = (orderResponse["work_orders"] as? [[String: Any]] ?? []).map(NativeRecord.init)
        workshedRuns = (runResponse["runs"] as? [[String: Any]] ?? []).map(NativeRecord.init)
        workshedArtifacts = (artifactResponse["artifacts"] as? [[String: Any]] ?? []).map(NativeRecord.init)
        if selectedWorkOrderID == nil {
            selectedWorkOrderID = workshedOrders.first?.id
        }
    }

    func performPageAction(_ operation: () async throws -> Void) async {
        pageError = nil
        pageNotice = nil
        pageIsLoading = true
        defer { pageIsLoading = false }
        do {
            try await operation()
        } catch {
            pageError = error.localizedDescription
        }
    }

    private func loadPageData(_ operation: () async throws -> Void) async {
        pageError = nil
        pageIsLoading = true
        defer { pageIsLoading = false }
        do {
            try await operation()
        } catch {
            pageError = error.localizedDescription
        }
    }

    private func requestJSON(
        _ path: String,
        method: String = "GET",
        body: [String: Any]? = nil,
        timeoutInterval: TimeInterval = 300
    ) async throws -> [String: Any] {
        guard let url = URL(string: path, relativeTo: apiBase)?.absoluteURL else {
            throw NativeAPIError.message("This local service address is invalid.")
        }
        var request = URLRequest(url: url, timeoutInterval: timeoutInterval)
        request.httpMethod = method
        request.setValue(appSessionToken, forHTTPHeaderField: "X-Token-Workshed-App-Session")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw NativeAPIError.message("The local service returned an invalid response.")
        }
        let payload = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard (200..<300).contains(http.statusCode) else {
            let detail = payload["detail"] as? String ?? "Request failed (\(http.statusCode))."
            throw NativeAPIError.message(detail)
        }
        return payload
    }

    private func waitUntilReady() async {
        let configURL = apiBase.appendingPathComponent("api/config")
        var request = URLRequest(url: configURL, timeoutInterval: 2.0)
        request.httpMethod = "GET"

        for _ in 0..<90 {
            if Task.isCancelled { return }
            do {
                let (_, response) = try await URLSession.shared.data(for: request)
                if let httpResponse = response as? HTTPURLResponse,
                   (200..<300).contains(httpResponse.statusCode) {
                    isReady = true
                    startupMessage = "Local manager ready"
                    return
                }
            } catch {
                // The service can take a few seconds to bind its loopback port.
            }
            try? await Task.sleep(for: .milliseconds(500))
        }
        startupMessage = "The local manager did not respond. Check that port \(apiBase.port ?? 7872) is available."
    }

    private static func urlArgument(
        _ option: String,
        defaultPort: Int,
        arguments: [String]
    ) -> URL {
        let value = arguments.firstIndex(of: option).flatMap { index in
            arguments.indices.contains(index + 1) ? Int(arguments[index + 1]) : nil
        } ?? defaultPort
        return URL(string: "http://127.0.0.1:\(value)/")!
    }

    private static func forwardedArguments(_ arguments: [String]) -> [String] {
        var forwarded: [String] = []
        var index = 1
        while index < arguments.count {
            let argument = arguments[index]
            if ["--serve-only", "--no-model-autostart", "--allow-remote-ui"].contains(argument) {
                index += 1
                continue
            }
            forwarded.append(argument)
            index += 1
            if ["--initial-page", "--server-host", "--server-port", "--ui-host", "--ui-port", "--max-tokens", "--temperature"].contains(argument),
               index < arguments.count {
                forwarded.append(arguments[index])
                index += 1
            }
        }
        return forwarded
    }

    private static func makeSessionToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 48)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        if status == errSecSuccess {
            return Data(bytes).base64EncodedString()
                .replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
        }
        return UUID().uuidString + UUID().uuidString
    }
}

private enum NativeAPIError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        if case let .message(message) = self { return message }
        return nil
    }
}

@MainActor
private final class WorkshedAppDelegate: NSObject, NSApplicationDelegate {
    weak var backend: BackendController?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationWillTerminate(_ notification: Notification) {
        backend?.stop()
    }
}

@main
struct TokenWorkshedMacApp: App {
    @NSApplicationDelegateAdaptor(WorkshedAppDelegate.self) private var appDelegate
    @StateObject private var backend: BackendController

    init() {
        let backend = BackendController()
        _backend = StateObject(wrappedValue: backend)
    }

    var body: some Scene {
        WindowGroup {
            HStack(spacing: 0) {
                if backend.isNavigationRailVisible {
                    sidebar
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }
                detail
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(minWidth: 1080, minHeight: 700)
            .background(Color(nsColor: .windowBackgroundColor))
            .tint(.primary)
            .animation(.easeInOut(duration: 0.18), value: backend.isNavigationRailVisible)
            .task {
                appDelegate.backend = backend
                backend.start()
            }
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(backend.selectedPage == .agent ? "Chat" : (backend.selectedPage?.title ?? "Token Workshed"))
                        .font(.headline)
                        .lineLimit(1)
                        .accessibilityAddTraits(.isHeader)
                }
                ToolbarItem(placement: .primaryAction) {
                    BackendStatusBadge(isReady: backend.isReady, message: backend.startupMessage)
                }
            }
            .toolbarBackground(Color.white, for: .windowToolbar)
            .toolbarBackground(.visible, for: .windowToolbar)
        }
        .defaultSize(width: 1360, height: 900)
        .windowResizability(.contentMinSize)
        .windowToolbarStyle(.unified(showsTitle: false))
        .windowStyle(.titleBar)
    }

    private var sidebar: some View {
        NativeNavigationRail(backend: backend, selectedPage: $backend.selectedPage)
    }

    @ViewBuilder
    private var detail: some View {
        Group {
            if let selectedPage = backend.selectedPage {
                if selectedPage == .about {
                    AboutNativeView()
                } else if backend.isReady {
                    switch selectedPage {
                    case .agent: AgentNativeView(backend: backend)
                    case .models: ModelsNativeView(backend: backend)
                    case .server: ServerNativeView(backend: backend)
                    case .community: CommunityNativeView(backend: backend)
                    case .workshed: WorkshedNativeView(backend: backend)
                    case .crew: CrewNativeView(backend: backend)
                    case .runtime: RuntimeNativeView(backend: backend)
                    case .terminal: TerminalNativeView(backend: backend)
                    case .settings: SettingsNativeView(backend: backend)
                    case .about: AboutNativeView()
                    }
                } else {
                    StartupView(message: backend.startupMessage)
                }
            } else {
                ContentUnavailableView("Choose a workspace", systemImage: "sidebar.left")
            }
        }
        .task(id: "\(backend.selectedPage?.rawValue ?? "none")-\(backend.isReady)") {
            guard backend.isReady, let page = backend.selectedPage else { return }
            await backend.loadNativePage(page)
            await backend.refreshDashboardWhileVisible(page)
        }
    }
}

private struct NativeNavigationRail: View {
    @ObservedObject var backend: BackendController
    @Binding var selectedPage: WorkshedPage?
    @State private var itemFrames: [WorkshedPage: CGRect] = [:]

    private let workspacePages: [WorkshedPage] = [
        .agent, .models, .server, .workshed, .crew, .runtime, .terminal, .community,
    ]
    private let appPages: [WorkshedPage] = [.settings, .about]

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                if let hoveredPage = backend.hoveredNavigationPage,
                   let frame = itemFrames[hoveredPage] {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.clear)
                        .modifier(NativeRailHoverSurface())
                        .frame(width: frame.width, height: frame.height)
                        .position(x: frame.midX, y: frame.midY)
                        .transition(.opacity.combined(with: .scale(scale: 0.9)))
                        .animation(.spring(response: 0.24, dampingFraction: 0.76), value: hoveredPage)
                        .allowsHitTesting(false)
                }

                VStack(spacing: 4) {
                    VStack(spacing: 4) {
                        ForEach(workspacePages) { page in
                            pageButton(page)
                        }
                    }

                    Spacer(minLength: 18)

                    Rectangle()
                        .fill(Color.primary.opacity(0.09))
                        .frame(width: 16, height: 1)
                        .padding(.vertical, 5)

                    VStack(spacing: 4) {
                        ForEach(appPages) { page in
                            pageButton(page)
                        }
                    }
                }
                .padding(.horizontal, 3)
                .padding(.top, 8)
                .padding(.bottom, 8)
            }
            .frame(width: 42, height: geometry.size.height, alignment: .topLeading)
            .background(.regularMaterial)
            .overlay(alignment: .trailing) {
                Rectangle()
                    .fill(Color.primary.opacity(0.07))
                    .frame(width: 1)
                    .ignoresSafeArea()
            }
            .coordinateSpace(name: "workshedNavigationRail")
            .onPreferenceChange(NativeNavigationRailFramePreferenceKey.self) { itemFrames = $0 }
            .onContinuousHover { phase in
                switch phase {
                case .active(let location):
                    let nearestPage = itemFrames.min {
                        abs($0.value.midY - location.y) < abs($1.value.midY - location.y)
                    }?.key
                    guard backend.hoveredNavigationPage != nearestPage else { return }
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.76)) {
                        backend.hoveredNavigationPage = nearestPage
                    }
                case .ended:
                    withAnimation(.easeOut(duration: 0.14)) {
                        backend.hoveredNavigationPage = nil
                    }
                }
            }
            .onDisappear { backend.hoveredNavigationPage = nil }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Workspace navigation")
        }
        .frame(width: 42)
        .frame(maxHeight: .infinity)
    }

    private func pageButton(_ page: WorkshedPage) -> some View {
        NativeNavigationRailButton(
            backend: backend,
            page: page,
            isSelected: selectedPage == page
        ) {
            selectedPage = page
        }
    }
}

private struct NativeNavigationRailFramePreferenceKey: PreferenceKey {
    static var defaultValue: [WorkshedPage: CGRect] = [:]

    static func reduce(
        value: inout [WorkshedPage: CGRect],
        nextValue: () -> [WorkshedPage: CGRect]
    ) {
        value.merge(nextValue(), uniquingKeysWith: { _, next in next })
    }
}

private struct NativeNavigationRailButton: View {
    @ObservedObject var backend: BackendController
    let page: WorkshedPage
    let isSelected: Bool
    let action: () -> Void
    @State private var bounceScale: CGFloat = 1
    @State private var bounceTask: Task<Void, Never>?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        let isHovering = backend.hoveredNavigationPage == page

        Button {
            playSelectionBounce()
            action()
        } label: {
            railIcon
                .foregroundStyle(isSelected ? Color.black : Color.secondary)
                .frame(width: 36, height: 36)
                .scaleEffect((isHovering ? 1.16 : 1) * bounceScale)
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .help(page.title)
        .accessibilityLabel(page.title)
        .accessibilityValue(isSelected ? "Selected" : "")
        .background {
            GeometryReader { proxy in
                Color.clear.preference(
                    key: NativeNavigationRailFramePreferenceKey.self,
                    value: [page: proxy.frame(in: .named("workshedNavigationRail"))]
                )
            }
        }
        .animation(.spring(response: 0.24, dampingFraction: 0.72), value: isHovering)
        .onDisappear { bounceTask?.cancel() }
    }

    private func playSelectionBounce() {
        bounceTask?.cancel()
        bounceTask = Task { @MainActor in
            withAnimation(.spring(response: 0.11, dampingFraction: 0.62)) {
                bounceScale = 1.25
            }
            try? await Task.sleep(for: .milliseconds(75))
            guard !Task.isCancelled else { return }
            withAnimation(.spring(response: 0.13, dampingFraction: 0.58)) {
                bounceScale = 0.88
            }
            try? await Task.sleep(for: .milliseconds(90))
            guard !Task.isCancelled else { return }
            withAnimation(.spring(response: 0.23, dampingFraction: 0.62)) {
                bounceScale = 1
            }
        }
    }

    @ViewBuilder
    private var railIcon: some View {
        if page == .community {
            NativeHuggingFaceMark(color: isSelected ? Color.black : Color.secondary)
                .frame(width: 18, height: 18)
        } else {
            Image(systemName: page.symbol)
                .resizable()
                .scaledToFit()
                .font(.system(size: 16, weight: .regular))
                .frame(width: 18, height: 18)
        }
    }
}

private struct NativeRailHoverSurface: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        if #available(macOS 26.0, *) {
            content.glassEffect(.regular.interactive(), in: shape)
        } else {
            content
                .background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
        }
    }
}

private struct NativeHuggingFaceMark: View {
    let color: Color

    var body: some View {
        Canvas { context, size in
            let side = min(size.width, size.height)
            var drawing = context
            drawing.translateBy(x: (size.width - side) / 2, y: (size.height - side) / 2)
            drawing.scaleBy(x: side / 24, y: side / 24)
            let stroke = StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round)

            var arms = Path()
            arms.move(to: CGPoint(x: 6.6, y: 15.6))
            arms.addCurve(to: CGPoint(x: 3.1, y: 12.4), control1: CGPoint(x: 4.4, y: 16.2), control2: CGPoint(x: 2.8, y: 14.5))
            arms.addCurve(to: CGPoint(x: 5.6, y: 8.7), control1: CGPoint(x: 3.2, y: 10.0), control2: CGPoint(x: 4.0, y: 9.0))
            arms.addCurve(to: CGPoint(x: 7.3, y: 5.1), control1: CGPoint(x: 5.4, y: 7.1), control2: CGPoint(x: 5.9, y: 5.0))
            arms.addCurve(to: CGPoint(x: 9.0, y: 8.0), control1: CGPoint(x: 8.8, y: 5.0), control2: CGPoint(x: 8.9, y: 6.8))
            arms.move(to: CGPoint(x: 17.4, y: 15.6))
            arms.addCurve(to: CGPoint(x: 20.9, y: 12.4), control1: CGPoint(x: 19.6, y: 16.2), control2: CGPoint(x: 21.2, y: 14.5))
            arms.addCurve(to: CGPoint(x: 18.4, y: 8.7), control1: CGPoint(x: 20.8, y: 10.0), control2: CGPoint(x: 20.0, y: 9.0))
            arms.addCurve(to: CGPoint(x: 16.7, y: 5.1), control1: CGPoint(x: 18.6, y: 7.1), control2: CGPoint(x: 18.1, y: 5.0))
            arms.addCurve(to: CGPoint(x: 15.0, y: 8.0), control1: CGPoint(x: 15.2, y: 5.0), control2: CGPoint(x: 15.1, y: 6.8))
            arms.move(to: CGPoint(x: 6.6, y: 14.8))
            arms.addCurve(to: CGPoint(x: 12.0, y: 19.7), control1: CGPoint(x: 7.9, y: 19.0), control2: CGPoint(x: 9.5, y: 19.7))
            arms.addCurve(to: CGPoint(x: 17.4, y: 14.8), control1: CGPoint(x: 14.5, y: 19.7), control2: CGPoint(x: 16.1, y: 19.0))
            drawing.stroke(arms, with: .color(color), style: stroke)

            let faceRect = CGRect(x: 6.4, y: 4.3, width: 11.2, height: 13.4)
            drawing.stroke(Path(ellipseIn: faceRect), with: .color(color), style: stroke)

            var eyes = Path()
            eyes.addEllipse(in: CGRect(x: 9.0, y: 9.5, width: 1.1, height: 1.3))
            eyes.addEllipse(in: CGRect(x: 13.9, y: 9.5, width: 1.1, height: 1.3))
            drawing.fill(eyes, with: .color(color))

            var smile = Path()
            smile.move(to: CGPoint(x: 9.3, y: 13.0))
            smile.addCurve(to: CGPoint(x: 14.7, y: 13.0), control1: CGPoint(x: 10.7, y: 15.1), control2: CGPoint(x: 13.3, y: 15.1))
            drawing.stroke(smile, with: .color(color), style: stroke)
        }
        .accessibilityHidden(true)
    }
}

private struct StartupView: View {
    let message: String

    var body: some View {
        VStack(spacing: 16) {
            ProgressView()
                .controlSize(.large)
            Text(message)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 440)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct NativeGlassSurface: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        if #available(macOS 26.0, *) {
            content.glassEffect(.regular, in: shape)
        } else {
            content
                .background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(0.07), lineWidth: 1))
        }
    }
}

private struct NativeChatBubbleSurface: ViewModifier {
    let isAssistant: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        if isAssistant {
            content
                .background(Color.primary.opacity(0.075), in: shape)
        } else if #available(macOS 26.0, *) {
            content
                .glassEffect(.regular, in: shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.8))
        } else {
            content
                .background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.8))
        }
    }
}

private extension View {
    func nativeGlassSurface() -> some View {
        modifier(NativeGlassSurface())
    }

    func nativePrimaryActionButton() -> some View {
        buttonStyle(NativePrimaryActionButtonStyle())
    }
}

private struct NativePrimaryActionButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let backgroundOpacity = isEnabled
            ? (configuration.isPressed ? 0.82 : 1.0)
            : 0.66
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        return configuration.label
            .foregroundStyle(Color.white)
            .padding(.horizontal, 13)
            .padding(.vertical, 7)
            .background(Color.black.opacity(backgroundOpacity), in: shape)
            .overlay(shape.strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8))
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

private struct NativePageHeader: View {
    let title: String
    let subtitle: String
    let symbol: String
    let isLoading: Bool
    let refresh: () -> Void
    let createTitle: String?
    let create: (() -> Void)?
    var secondaryTitle: String? = nil
    var secondarySymbol: String = "plus"
    var secondaryAction: (() -> Void)? = nil
    var usesHuggingFaceMark: Bool = false
    var showRefresh: Bool = true

    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            NativePageTitle(
                title: title,
                subtitle: subtitle,
                symbol: symbol,
                usesHuggingFaceMark: usesHuggingFaceMark
            )
            Spacer(minLength: 12)
            HStack(spacing: 10) {
                if showRefresh {
                    Button(action: refresh) {
                        if isLoading {
                            ProgressView().controlSize(.small)
                        } else {
                            Label("Refresh", systemImage: "arrow.clockwise")
                        }
                    }
                    .disabled(isLoading)
                }
                if let secondaryTitle, let secondaryAction {
                    Button(action: secondaryAction) {
                        Label(secondaryTitle, systemImage: secondarySymbol)
                    }
                    .buttonStyle(.bordered)
                    .disabled(isLoading)
                }
                if let createTitle, let create {
                    Button(action: create) {
                        Label(createTitle, systemImage: "plus")
                            .foregroundStyle(.white)
                    }
                    .nativePrimaryActionButton()
                    .disabled(isLoading)
                }
            }
        }
        .padding(.bottom, 4)
    }
}

private struct NativePageTitle: View {
    let title: String
    let subtitle: String
    let symbol: String
    var usesHuggingFaceMark = false

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            Group {
                if usesHuggingFaceMark {
                    NativeHuggingFaceMark(color: .primary)
                        .frame(width: 25, height: 25)
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: 25, weight: .medium))
                }
            }
                .frame(width: 52, height: 52)
                .foregroundStyle(.tint)
                .nativeGlassSurface()
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.title2.weight(.semibold))
                Text(subtitle).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct NativeMessageBanner: View {
    let text: String
    let isError: Bool

    var body: some View {
        Label(text, systemImage: isError ? "exclamationmark.triangle" : "checkmark.circle")
            .font(.callout)
            .foregroundStyle(isError ? Color.orange : Color.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(13)
            .nativeGlassSurface()
    }
}

private struct ModelSwitchErrorBanner: View {
    let text: String
    @State private var isExpanded = false

    private var summary: String {
        var value = text
        if let range = value.range(of: " Startup output:") {
            value = String(value[..<range.lowerBound]) + " Startup details are available below."
        }
        if let range = value.range(of: " Retry failed:") {
            value = String(value[..<range.lowerBound]) + " Retry and recovery details are available below."
        }
        if value.count > 240 { value = String(value.prefix(237)) + "…" }
        return value
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(summary, systemImage: "exclamationmark.triangle")
                .font(.callout)
                .foregroundStyle(Color.orange)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
            DisclosureGroup("Technical details", isExpanded: $isExpanded) {
                ScrollView {
                    Text(text)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 6)
                }
                .frame(maxHeight: 150)
            }
            .font(.caption)
        }
        .padding(13)
        .nativeGlassSurface()
    }
}

private struct NativePageContainer<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                content
            }
            .padding(30)
            .frame(maxWidth: 1380, alignment: .topLeading)
            .frame(maxWidth: .infinity, alignment: .top)
        }
    }
}

private struct NativeChatTextEditor: NSViewRepresentable {
    @Binding var text: String
    let onSubmit: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false

        let textView = NativeChatTextView()
        textView.delegate = context.coordinator
        textView.onSubmit = onSubmit
        textView.string = text
        textView.font = .systemFont(ofSize: NSFont.systemFontSize)
        textView.textColor = .labelColor
        textView.backgroundColor = .clear
        textView.isRichText = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainerInset = NSSize(width: 0, height: 4)
        textView.textContainer?.widthTracksTextView = true
        textView.minSize = .zero
        textView.maxSize = NSSize(
            width: CGFloat.greatestFiniteMagnitude,
            height: CGFloat.greatestFiniteMagnitude
        )
        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = scrollView.documentView as? NativeChatTextView else { return }
        if textView.string != text {
            textView.string = text
        }
        textView.onSubmit = onSubmit
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: NativeChatTextEditor

        init(parent: NativeChatTextEditor) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            parent.text = textView.string
        }
    }
}

private final class NativeChatTextView: NSTextView {
    var onSubmit: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        guard event.keyCode == 36 || event.keyCode == 76 else {
            super.keyDown(with: event)
            return
        }

        let modifiers = event.modifierFlags.intersection([.shift, .control, .option, .command])
        if modifiers.contains(.shift) || !modifiers.isDisjoint(with: [.control, .option, .command]) {
            super.keyDown(with: event)
        } else {
            onSubmit?()
        }
    }
}

private struct AgentNativeView: View {
    @ObservedObject var backend: BackendController

    private var models: [String] { backend.modelsPayload["available_models"] as? [String] ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            NativePageTitle(
                title: "Chat",
                subtitle: "Send prompts, switch models, and review your local chat.",
                symbol: "bubble.left.and.text.bubble.right"
            )

            HStack(spacing: 12) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(backend.isReady ? Color.green : Color.orange)
                        .frame(width: 8, height: 8)
                    Text(backend.isReady ? "Local manager ready" : backend.startupMessage)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Picker("Model", selection: $backend.selectedModel) {
                    ForEach(models, id: \.self) { model in Text(model).tag(model) }
                }
                .frame(maxWidth: 270)
                .disabled(models.isEmpty || backend.isSendingChat)

                Button("Clear Chat", systemImage: "trash") { backend.clearChat() }
                    .buttonStyle(.bordered)
                    .disabled(backend.chatMessages.isEmpty || backend.isSendingChat)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            ScrollViewReader { proxy in
                HStack(alignment: .top, spacing: 10) {
                    chatPanel(proxy: proxy)
                    Rectangle()
                        .fill(Color.primary.opacity(0.08))
                        .frame(width: 1)
                        .padding(.vertical, 8)
                    dashboardPanel()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(30)
        .frame(maxWidth: 1380, alignment: .topLeading)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func chatPanel(proxy: ScrollViewProxy) -> some View {
        VStack(spacing: 0) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    if backend.chatMessages.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "sparkles")
                                .font(.title2).foregroundStyle(.tint)
                            Text("Start a conversation with Workshed-Agent.")
                                .font(.headline)
                            Text("You can tune settings in the Settings page.")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 380)
                    }

                    ForEach(backend.chatMessages) { message in
                        AgentMessageBubble(message: message)
                            .transition(.opacity)
                            .id(message.id)
                    }

                    if backend.isSendingChat {
                        AgentProgressTimeline(steps: backend.chatProgressSteps)
                            .padding(.vertical, 8)
                        .id("agent-working")
                    }
                }
                .frame(maxWidth: 760)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .top)
            }
            .onChange(of: backend.chatMessages.count) { _, _ in
                if let last = backend.chatMessages.last {
                    withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
            .onChange(of: backend.chatMessages.last?.content) { _, _ in
                guard backend.isSendingChat, let last = backend.chatMessages.last else { return }
                proxy.scrollTo(last.id, anchor: .bottom)
            }
            .onChange(of: backend.activeChatConversationID) { _, _ in
                if let first = backend.chatMessages.first {
                    withAnimation { proxy.scrollTo(first.id, anchor: .top) }
                }
            }
            .task(id: backend.activeChatConversationID) {
                guard let last = backend.chatMessages.last else { return }
                await Task.yield()
                proxy.scrollTo(last.id, anchor: .bottom)
            }
            .onChange(of: backend.isSendingChat) { _, sending in
                if sending { withAnimation { proxy.scrollTo("agent-working", anchor: .bottom) } }
            }

            if let error = backend.pageError {
                NativeMessageBanner(text: error, isError: true)
                    .padding(.horizontal, 10)
                    .padding(.top, 8)
            }

            Divider().padding(.horizontal, 10)
            chatComposer
                .padding(10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var chatComposer: some View {
        ZStack(alignment: .topLeading) {
            NativeChatTextEditor(text: $backend.chatDraft) {
                Task { await backend.sendChatMessage() }
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 36)
            .accessibilityLabel("Message Workshed-Agent")

            if backend.chatDraft.isEmpty {
                Text("Type your message…")
                    .font(.body)
                    .foregroundStyle(.tertiary)
                    .padding(.top, 8)
                    .padding(.leading, 12)
                    .allowsHitTesting(false)
            }

            VStack {
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                Label("Workshed-Agent", systemImage: "bubble.left.and.text.bubble.right")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Color.primary.opacity(0.045), in: Capsule())

                Spacer()

                ThinkingDepthControl(backend: backend, isDisabled: backend.isSendingChat)

                Button {
                    Task { await backend.sendChatMessage() }
                } label: {
                    if backend.isSendingChat {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 14, weight: .semibold))
                    }
                }
                .buttonStyle(.plain)
                .frame(width: 30, height: 30)
                .background(backend.isSendingChat ? Color.secondary.opacity(0.55) : Color.black, in: Circle())
                .foregroundStyle(Color.white)
                .disabled(backend.isSendingChat)
                .help("Send message")
                .accessibilityLabel("Send")
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 4)
            }
        }
        .frame(height: 84)
        .padding(8)
        .nativeGlassSurface()
    }

    private func dashboardPanel() -> some View {
        let conversations = backend.chatConversations
            .filter { !$0.messages.isEmpty }
            .sorted { $0.updatedAt > $1.updatedAt }
        let performance = backend.dashboardPerformanceSnapshot
        let gpuPercent = backend.gpuUtilizationPercent
        let memoryPercent = dashboardNumber(performance["unified_memory_percent"])
        let memoryValue: String = {
            guard let used = dashboardNumber(performance["unified_memory_used_gb"]),
                  let total = dashboardNumber(performance["unified_memory_total_gb"]),
                  total > 0 else { return "— / — GB" }
            return String(format: "%.1f / %.1f GB", used, total)
        }()
        let tokenSpeedValue = backend.hasChatTokenRateSample
            ? String(format: "%.1f tok/s", backend.chatTokensPerSecond)
            : (backend.isSendingChat ? "0.0 tok/s" : "— tok/s")
        let tokenSpeedDetail: String = {
            guard backend.hasChatTokenRateSample else {
                return backend.isSendingChat
                    ? "Waiting for generated tokens"
                    : "No response speed recorded yet"
            }
            let state = backend.isSendingChat
                ? (backend.isChatTokenSpeedEstimated ? "Live estimate" : "Live runtime reading")
                : (backend.isChatTokenSpeedEstimated ? "Estimated last response" : "Last response")
            return "\(state) · tokens per second"
        }()
        return ScrollView {
            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    Text("Live metrics").font(.headline)
                    Spacer()
                    Button {
                        Task { await backend.loadChatDashboard() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.plain)
                    .disabled(backend.pageIsLoading)
                    .help("Refresh live metrics")
                }
                Text("Live · refreshes twice per second")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                ChatDashboardMetric(
                    title: "GPU consumption",
                    value: dashboardPercentText(gpuPercent),
                    gauge: .percentage(gpuPercent),
                    detail: backend.gpuUtilizationDetail,
                    actionTitle: backend.gpuTelemetryActionTitle,
                    action: backend.gpuTelemetryActionTitle == nil ? nil : { backend.performGPUAccessAction() }
                )
                ChatDashboardMetric(
                    title: "Memory consumption",
                    value: memoryValue,
                    gauge: .percentage(memoryPercent),
                    detail: "Host unified memory used / total"
                )
                ChatDashboardMetric(
                    title: "Token speed",
                    value: tokenSpeedValue,
                    gauge: .none,
                    detail: tokenSpeedDetail
                )
                ChatDashboardMetric(
                    title: "Temperature",
                    value: dashboardTemperatureText(backend.temperatureC),
                    gauge: .temperature(backend.temperatureC),
                    detail: backend.temperatureDetail
                )

                Divider().padding(.vertical, 2)

                HStack {
                    Text("Chat History").font(.headline)
                    Spacer()
                    Text("\(conversations.count)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                        .animation(.snappy(duration: 0.28), value: conversations.count)
                    Button {
                        backend.createChatConversation()
                    } label: {
                        Image(systemName: "plus")
                    }
                    .buttonStyle(.plain)
                    .disabled(backend.isSendingChat)
                    .help("New chat")
                    .accessibilityLabel("New chat")
                }
                if conversations.isEmpty {
                    Text("Your conversations will appear here.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 6)
                } else {
                    LazyVStack(spacing: 7) {
                        ForEach(conversations) { conversation in
                            Button {
                                backend.selectChatConversation(conversation.id)
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(conversation.title)
                                        .font(.callout.weight(.medium))
                                        .lineLimit(1)
                                    Text(conversation.lastMessagePreview)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 7)
                                .background {
                                    if conversation.id == backend.activeChatConversationID {
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(Color.primary.opacity(0.06))
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .disabled(backend.isSendingChat)
                            .help("Open conversation: \(conversation.title)")
                            .accessibilityLabel("Conversation: \(conversation.title)")
                            .accessibilityValue(conversation.id == backend.activeChatConversationID ? "Selected" : "")
                        }
                    }
                }
            }
            .padding(.leading, 12)
            .padding(.vertical, 10)
        }
        .frame(width: 300)
        .frame(maxHeight: .infinity, alignment: .topLeading)
    }

    private func dashboardPercentText(_ value: Double?) -> String {
        guard let value else { return "—" }
        return String(format: "%.1f%%", min(100, max(0, value)))
    }

    private func dashboardTemperatureText(_ value: Double?) -> String {
        guard let value else { return "—" }
        return String(format: "%.1f°C", value)
    }

    private func dashboardNumber(_ value: Any?) -> Double? {
        if let number = value as? NSNumber {
            let result = number.doubleValue
            return result.isFinite ? result : nil
        }
        if let string = value as? String, let result = Double(string), result.isFinite {
            return result
        }
        return nil
    }
}

private enum ChatDashboardGauge {
    case percentage(Double?)
    case temperature(Double?)
    case none
}

private struct ChatDashboardMetric: View {
    let title: String
    let value: String
    let gauge: ChatDashboardGauge
    let detail: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(title)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 4)
                LiveMetricValue(value: value, font: .title3.weight(.semibold))
            }
            switch gauge {
            case .percentage(let value):
                PercentageGauge(value: value)
            case .temperature(let value):
                TemperatureGauge(value: value)
            case .none:
                EmptyView()
            }
            HStack(spacing: 6) {
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                if let actionTitle, let action {
                    Button(actionTitle, action: action)
                        .font(.caption2.weight(.semibold))
                        .buttonStyle(.plain)
                }
            }
        }
        .padding(.vertical, 3)
    }
}

private struct PercentageGauge: View {
    let value: Double?
    private let marks = [20, 40, 60, 80, 100]

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { proxy in
                let width = proxy.size.width
                let normalized = CGFloat(min(100, max(0, value ?? 0)))
                let markerX = min(width - 5, max(5, width * normalized / 100))
                let lineY: CGFloat = 12
                let markerY: CGFloat = 5
                ZStack(alignment: .topLeading) {
                    Rectangle()
                        .fill(Color.secondary.opacity(0.3))
                        .frame(height: 1)
                        .offset(y: lineY)
                    if value != nil {
                        Rectangle()
                            .fill(Color.black)
                            .frame(width: width * normalized / 100, height: 3)
                            .offset(y: lineY - 1)
                        Image(systemName: "arrowtriangle.down.fill")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.black)
                            .position(x: markerX, y: markerY)
                    }
                    ForEach(marks, id: \.self) { mark in
                        Rectangle()
                            .fill(Color.secondary.opacity(0.4))
                            .frame(width: 1, height: 5)
                            .position(x: width * CGFloat(mark) / 100, y: lineY)
                    }
                }
                .animation(.spring(response: 0.52, dampingFraction: 0.72), value: value)
            }
            .frame(height: 17)

            GeometryReader { proxy in
                let width = proxy.size.width
                ZStack(alignment: .topLeading) {
                    ForEach(marks, id: \.self) { mark in
                        Text("\(mark)%")
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                            .frame(width: 32, alignment: mark == 100 ? .trailing : .center)
                            .position(x: mark == 100 ? width - 16 : width * CGFloat(mark) / 100, y: 5)
                    }
                }
            }
            .frame(height: 10)
        }
    }
}

private struct TemperatureGauge: View {
    let value: Double?
    private let marks = [0, 20, 40, 60, 80, 100]

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { proxy in
                let width = proxy.size.width
                let normalized = CGFloat(min(100, max(0, value ?? 0)))
                let markerX = min(width - 5, max(5, width * normalized / 100))
                ZStack(alignment: .topLeading) {
                    Rectangle()
                        .fill(Color.secondary.opacity(0.3))
                        .frame(height: 1)
                        .offset(y: 12)
                    if value != nil {
                        Rectangle()
                            .fill(Color.black)
                            .frame(width: width * normalized / 100, height: 3)
                            .offset(y: 11)
                        Image(systemName: "arrowtriangle.down.fill")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.black)
                            .position(x: markerX, y: 5)
                    }
                    ForEach(marks, id: \.self) { mark in
                        Rectangle()
                            .fill(Color.secondary.opacity(0.4))
                            .frame(width: 1, height: 5)
                            .position(x: width * CGFloat(mark) / 100, y: 12)
                    }
                }
                .animation(.spring(response: 0.52, dampingFraction: 0.72), value: value)
            }
            .frame(height: 17)

            GeometryReader { proxy in
                let width = proxy.size.width
                ZStack(alignment: .topLeading) {
                    ForEach(marks, id: \.self) { mark in
                        let labelX = mark == 0 ? 16 : (mark == 100 ? width - 16 : width * CGFloat(mark) / 100)
                        Text("\(mark)°C")
                            .font(.system(size: 8.5))
                            .foregroundStyle(.secondary)
                            .frame(width: 32, alignment: mark == 0 ? .leading : (mark == 100 ? .trailing : .center))
                            .position(x: labelX, y: 5)
                    }
                }
            }
            .frame(height: 10)
        }
    }
}

private enum NativeMarkdownBlock {
    case paragraph(String)
    case heading(Int, String)
    case unorderedList([String])
    case orderedList([(String, String)])
    case quote(String)
    case code(String, String)
    case table([String], [[String]])
    case divider
}

private struct NativeMarkdownView: View {
    let content: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var textAnimation: Animation? {
        reduceMotion ? nil : .easeOut(duration: 0.12)
    }

    private var blocks: [NativeMarkdownBlock] {
        Self.parseBlocks(content)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                blockView(block)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func blockView(_ block: NativeMarkdownBlock) -> some View {
        switch block {
        case .paragraph(let source):
            inlineText(source)
        case .heading(let level, let source):
            let size: CGFloat = switch level {
            case 1: 20
            case 2: 18
            case 3: 16
            default: 14.5
            }
            inlineText(source, size: size, weight: .semibold)
                .padding(.top, level < 3 ? 4 : 1)
        case .unorderedList(let items):
            VStack(alignment: .leading, spacing: 4) {
                ForEach(items.indices, id: \.self) { index in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•").font(.system(size: 13.875, weight: .medium))
                        inlineText(items[index])
                    }
                }
            }
            .padding(.leading, 4)
        case .orderedList(let items):
            VStack(alignment: .leading, spacing: 4) {
                ForEach(items.indices, id: \.self) { index in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(items[index].0 + ".")
                            .font(.system(size: 13.875, weight: .medium))
                            .monospacedDigit()
                        inlineText(items[index].1)
                    }
                }
            }
            .padding(.leading, 4)
        case .quote(let source):
            HStack(alignment: .top, spacing: 9) {
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(Color.primary.opacity(0.32))
                    .frame(width: 3)
                inlineText(source)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, 2)
        case .code(let language, let source):
            VStack(alignment: .leading, spacing: 7) {
                if !language.isEmpty {
                    Text(language.uppercased())
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color.secondary)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    Text(source)
                        .font(.system(size: 12.5, weight: .regular, design: .monospaced))
                        .foregroundStyle(Color.primary)
                        .fixedSize(horizontal: true, vertical: true)
                        .textSelection(.enabled)
                        .contentTransition(.opacity)
                        .animation(textAnimation, value: source)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
            Color.primary.opacity(0.055),
                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
            )
        case .table(let headers, let rows):
            markdownTable(headers: headers, rows: rows)
        case .divider:
            Divider().padding(.vertical, 2)
        }
    }

    private func inlineText(
        _ source: String,
        size: CGFloat = 13.875,
        weight: Font.Weight = .regular
    ) -> some View {
        Text(Self.parseInline(source))
            .font(.system(size: size, weight: weight))
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
            .contentTransition(.opacity)
            .animation(textAnimation, value: source)
    }

    private func markdownTable(headers: [String], rows: [[String]]) -> some View {
        let allRows = [headers] + rows
        let columnCount = max(1, allRows.map(\.count).max() ?? 1)
        return VStack(spacing: 0) {
            ForEach(allRows.indices, id: \.self) { rowIndex in
                HStack(alignment: .top, spacing: 12) {
                    ForEach(0..<columnCount, id: \.self) { columnIndex in
                        let value = columnIndex < allRows[rowIndex].count
                            ? allRows[rowIndex][columnIndex]
                            : ""
                        inlineText(value, weight: rowIndex == 0 ? .semibold : .regular)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.vertical, 7)
                if rowIndex == 0 { Divider() }
            }
        }
        .padding(.horizontal, 10)
        .background(
            Color.primary.opacity(0.045),
            in: RoundedRectangle(cornerRadius: 9, style: .continuous)
        )
    }

    private static func parseInline(_ source: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace,
            failurePolicy: .returnPartiallyParsedIfPossible
        )
        return (try? AttributedString(markdown: source, options: options)) ?? AttributedString(source)
    }

    private static func parseBlocks(_ source: String) -> [NativeMarkdownBlock] {
        let normalized = source
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
        var blocks: [NativeMarkdownBlock] = []
        var paragraph: [String] = []

        func flushParagraph() {
            guard !paragraph.isEmpty else { return }
            let text = paragraph.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { blocks.append(.paragraph(text)) }
            paragraph.removeAll(keepingCapacity: true)
        }

        var index = 0
        while index < lines.count {
            let rawLine = lines[index]
            let line = rawLine.trimmingCharacters(in: .whitespaces)

            if line.isEmpty {
                flushParagraph()
                index += 1
                continue
            }

            if let fence = fenceMarker(in: line) {
                flushParagraph()
                index += 1
                var codeLines: [String] = []
                while index < lines.count {
                    let candidate = lines[index].trimmingCharacters(in: .whitespaces)
                    if candidate.hasPrefix(fence.marker) {
                        index += 1
                        break
                    }
                    codeLines.append(lines[index])
                    index += 1
                }
                blocks.append(.code(fence.language, codeLines.joined(separator: "\n")))
                continue
            }

            if let heading = headingLine(line) {
                flushParagraph()
                blocks.append(.heading(heading.level, heading.text))
                index += 1
                continue
            }

            if isHorizontalRule(line) {
                flushParagraph()
                blocks.append(.divider)
                index += 1
                continue
            }

            if line.hasPrefix(">") {
                flushParagraph()
                var quoteLines: [String] = []
                while index < lines.count {
                    let candidate = lines[index].trimmingCharacters(in: .whitespaces)
                    guard candidate.hasPrefix(">") else { break }
                    var text = String(candidate.dropFirst())
                    if text.first?.isWhitespace == true { text.removeFirst() }
                    quoteLines.append(text)
                    index += 1
                }
                blocks.append(.quote(quoteLines.joined(separator: "\n")))
                continue
            }

            if index + 1 < lines.count,
               let headers = tableCells(line),
               let dividerCells = tableCells(lines[index + 1].trimmingCharacters(in: .whitespaces)),
               isTableDivider(dividerCells) {
                flushParagraph()
                index += 2
                var rows: [[String]] = []
                while index < lines.count,
                      let row = tableCells(lines[index].trimmingCharacters(in: .whitespaces)) {
                    rows.append(row)
                    index += 1
                }
                blocks.append(.table(headers, rows))
                continue
            }

            if let firstItem = unorderedItem(line) {
                flushParagraph()
                var items = [firstItem]
                index += 1
                while index < lines.count, let item = unorderedItem(lines[index]) {
                    items.append(item)
                    index += 1
                }
                blocks.append(.unorderedList(items))
                continue
            }

            if let firstItem = orderedItem(line) {
                flushParagraph()
                var items = [firstItem]
                index += 1
                while index < lines.count, let item = orderedItem(lines[index]) {
                    items.append(item)
                    index += 1
                }
                blocks.append(.orderedList(items))
                continue
            }

            paragraph.append(rawLine)
            index += 1
        }

        flushParagraph()
        return blocks
    }

    private static func fenceMarker(in line: String) -> (marker: String, language: String)? {
        guard line.hasPrefix("```") || line.hasPrefix("~~~") else { return nil }
        let marker = String(line.prefix(3))
        let language = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
        return (marker, language)
    }

    private static func headingLine(_ line: String) -> (level: Int, text: String)? {
        let level = line.prefix { $0 == "#" }.count
        guard (1...6).contains(level) else { return nil }
        let remainder = line.dropFirst(level)
        guard remainder.first?.isWhitespace == true else { return nil }
        return (level, remainder.trimmingCharacters(in: .whitespaces))
    }

    private static func isHorizontalRule(_ line: String) -> Bool {
        let compact = line.filter { !$0.isWhitespace }
        guard compact.count >= 3, let marker = compact.first, "-*_".contains(marker) else { return false }
        return compact.allSatisfy { $0 == marker }
    }

    private static func unorderedItem(_ line: String) -> String? {
        let text = line.trimmingCharacters(in: .whitespaces)
        guard let marker = text.first, "-*+".contains(marker) else { return nil }
        let remainder = text.dropFirst()
        guard remainder.first?.isWhitespace == true else { return nil }
        return String(remainder.drop(while: { $0.isWhitespace }))
    }

    private static func orderedItem(_ line: String) -> (String, String)? {
        let text = line.trimmingCharacters(in: .whitespaces)
        let number = text.prefix { $0.isNumber }
        guard !number.isEmpty else { return nil }
        let remainder = text.dropFirst(number.count)
        guard let marker = remainder.first, marker == "." || marker == ")" else { return nil }
        let content = remainder.dropFirst()
        guard content.first?.isWhitespace == true else { return nil }
        return (String(number), String(content.drop(while: { $0.isWhitespace })))
    }

    private static func tableCells(_ line: String) -> [String]? {
        guard line.contains("|") else { return nil }
        var cells = line.split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        if cells.first?.isEmpty == true { cells.removeFirst() }
        if cells.last?.isEmpty == true { cells.removeLast() }
        return cells.isEmpty ? nil : cells
    }

    private static func isTableDivider(_ cells: [String]) -> Bool {
        !cells.isEmpty && cells.allSatisfy { cell in
            let compact = cell.filter { !$0.isWhitespace }
            return compact.contains("-") && compact.allSatisfy { $0 == "-" || $0 == ":" }
        }
    }
}

private struct AgentMessageBubble: View {
    let message: NativeChatMessage

    private var bubbleWidth: CGFloat {
        let font = NSFont.systemFont(ofSize: 13.875)
        let widestLine = message.content
            .components(separatedBy: .newlines)
            .map { ($0 as NSString).size(withAttributes: [.font: font]).width }
            .max() ?? 0
        return min(720, max(84, ceil(widestLine) + 40))
    }

    private var bubbleText: some View {
        NativeMarkdownView(content: message.content)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var bubbleBody: some View {
        bubbleText
            .foregroundStyle(Color.primary)
            .frame(width: max(44, bubbleWidth - 32), alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 5)
            .modifier(NativeChatBubbleSurface(isAssistant: message.role == "assistant"))
    }

    var body: some View {
        let isUser = message.role == "user"
        return HStack(alignment: .top, spacing: 0) {
            if isUser {
                Spacer(minLength: 64)
                bubbleBody
            } else {
                bubbleBody
                Spacer(minLength: 64)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

private struct AgentProgressTimeline: View {
    let steps: [AgentProgressStep]

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach(Array(steps.suffix(5))) { step in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Group {
                        switch step.state {
                        case .active:
                            ProgressView().controlSize(.small)
                        case .complete:
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.secondary)
                        case .failed:
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.red)
                        }
                    }
                    .frame(width: 14, height: 14)

                    Text(step.title)
                        .font(.caption)
                        .foregroundStyle(step.state == .active ? Color.primary : Color.secondary)
                        .lineLimit(2)
                        .truncationMode(.tail)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 22)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Agent progress")
    }
}

private struct ThinkingDepthControl: View {
    @ObservedObject var backend: BackendController
    var isDisabled = false

    private var sliderValue: Binding<Double> {
        Binding(
            get: { Double(backend.requestThinkingLevel) },
            set: { backend.setRequestThinkingLevel(Int($0.rounded())) }
        )
    }

    var body: some View {
        HStack(spacing: 5) {
            Label("Thinking", systemImage: "brain.head.profile")
                .font(.caption2)
                .foregroundStyle(.secondary)
            Slider(value: sliderValue, in: 1...5, step: 1)
                .labelsHidden()
                .frame(width: 100)
                .tint(Color.black)
                .accessibilityLabel("Thinking depth")
                .accessibilityValue(backend.requestThinkingLevelName)
            Text(backend.requestThinkingLevelName)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: 52, alignment: .leading)
        }
        .help("Thinking depth: \(backend.requestThinkingLevelName). Some models may ignore reasoning controls their chat template does not support.")
        .accessibilityElement(children: .contain)
        .disabled(isDisabled)
    }
}

private struct ModelsNativeView: View {
    @ObservedObject var backend: BackendController

    private var models: [String] { backend.modelsPayload["available_models"] as? [String] ?? [] }
    private var activeModel: String { backend.modelsPayload["active_model"] as? String ?? "" }
    private var details: [NativeRecord] {
        (backend.modelsPayload["model_details"] as? [[String: Any]] ?? []).map(NativeRecord.init)
    }

    var body: some View {
        NativePageContainer {
            NativePageHeader(
                title: "Models",
                subtitle: "Review local model availability and choose the model served by SGLang.",
                symbol: "square.stack.3d.up",
                isLoading: backend.pageIsLoading,
                refresh: { Task { await backend.loadManagerModels() } },
                createTitle: nil,
                create: nil
            )
            if let error = backend.pageError { ModelSwitchErrorBanner(text: error) }
            if let notice = backend.pageNotice { NativeMessageBanner(text: notice, isError: false) }
            HStack(spacing: 14) {
                NativeStatCard(title: "Available models", value: "\(models.count)", symbol: "square.stack.3d.up")
                NativeStatCard(title: "SGLang", value: backend.sglangStatus, symbol: "server.rack")
                NativeStatCard(title: "Active model", value: activeModel.isEmpty ? "None" : activeModel, symbol: "checkmark.circle")
            }
            VStack(alignment: .leading, spacing: 13) {
                Text("Local models").font(.title2.weight(.semibold))
                if models.isEmpty {
                    ContentUnavailableView("No local models found", systemImage: "square.stack.3d.up", description: Text("Download a compatible checkpoint from Community, then return here to activate it."))
                        .frame(minHeight: 220)
                } else {
                    ForEach(models, id: \.self) { model in
                        let detail = details.first { $0.id == model }?.data ?? [:]
                        ModelRow(
                            model: model,
                            detail: detail,
                            isActive: model == activeModel,
                            isLoading: backend.pageIsLoading,
                            activate: { Task { await backend.switchModel(model) } },
                            remove: { backend.pendingModelDeletion = model }
                        )
                    }
                }
            }
            .padding(20).nativeGlassSurface()
        }
        .confirmationDialog("Remove this model from the local cache?", isPresented: Binding(
            get: { backend.pendingModelDeletion != nil }, set: { if !$0 { backend.pendingModelDeletion = nil } }
        ), titleVisibility: .visible) {
            if let modelToDelete = backend.pendingModelDeletion {
                Button("Remove \(modelToDelete)", role: .destructive) { Task { await backend.deleteModel(modelToDelete) } }
            }
            Button("Cancel", role: .cancel) { backend.pendingModelDeletion = nil }
        } message: {
            Text("This deletes the selected model files from this Mac's local cache.")
        }
    }
}

private struct ModelRow: View {
    let model: String
    let detail: [String: Any]
    let isActive: Bool
    let isLoading: Bool
    let activate: () -> Void
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: isActive ? "checkmark.circle.fill" : "cpu")
                .font(.title3).foregroundStyle(isActive ? Color.green : Color.secondary)
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 5) {
                Text(model).font(.callout.weight(.semibold)).textSelection(.enabled)
                HStack(spacing: 8) {
                    Text(detail["source"] as? String ?? "Local")
                    if let quant = detail["quantization"] as? String, !quant.isEmpty { Text("· \(quant)") }
                    if let backend = detail["backend"] as? String, !backend.isEmpty { Text("· \(backend)") }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if isActive {
                Label("Active", systemImage: "checkmark")
                    .font(.caption.weight(.medium)).foregroundStyle(.green)
            } else {
                Button("Use Model", action: activate).nativePrimaryActionButton().disabled(isLoading)
            }
            Button(role: .destructive, action: remove) { Image(systemName: "trash") }
                .buttonStyle(.bordered).help("Remove this model")
                .disabled(isLoading || isActive)
        }
        .padding(15)
        .background(.background.opacity(0.5), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

private struct NativeStatCard: View {
    let title: String
    let value: String
    let symbol: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.title3).foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 3) {
                Text(value).font(.headline.weight(.semibold)).lineLimit(1).textSelection(.enabled)
                Text(title).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .nativeGlassSurface()
    }
}

private struct ServerNativeView: View {
    @ObservedObject var backend: BackendController

    private var mode: String { backend.serverConnection["mode"] as? String ?? "local" }
    private var connected: Bool { backend.serverConnection["connected"] as? Bool == true }
    private var target: [String: Any] { backend.serverConnection["target"] as? [String: Any] ?? [:] }

    var body: some View {
        NativePageContainer {
            NativePageHeader(
                title: "Server",
                subtitle: "Manage local SGLang serving and a verified SSH connection to RoboServer.",
                symbol: "server.rack",
                isLoading: backend.pageIsLoading,
                refresh: { Task { await backend.loadServerConnection() } },
                createTitle: nil,
                create: nil
            )
            if let error = backend.pageError { NativeMessageBanner(text: error, isError: true) }
            if let notice = backend.pageNotice { NativeMessageBanner(text: notice, isError: false) }
            HStack(spacing: 14) {
                NativeStatCard(title: "Connection mode", value: mode.capitalized, symbol: "point.3.connected.trianglepath.dotted")
                NativeStatCard(title: "Remote host", value: connected ? (target["host"] as? String ?? "Connected") : "Not connected", symbol: "globe")
                NativeStatCard(title: "Inference endpoint", value: backend.serverBase.absoluteString, symbol: "network")
            }
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 15) {
                    Text("Local server").font(.title2.weight(.semibold))
                    VStack(alignment: .leading, spacing: 14) {
                        Toggle("Keep the service running in the background", isOn: Binding(
                            get: { backend.localServerEnabled },
                            set: { value in Task { await backend.setLocalServerEnabled(value) } }
                        ))
                        Text("When enabled, closing this window leaves Token Workshed available from the menu bar.")
                            .font(.callout).foregroundStyle(.secondary)
                        HStack {
                            Label(
                                backend.sglangIsRunning.map { $0 ? "SGLang is running" : "SGLang is stopped" } ?? "Checking SGLang",
                                systemImage: "circle.fill"
                            )
                            .font(.callout)
                            .foregroundStyle(backend.sglangIsRunning == true ? Color.green : Color.secondary)
                            Spacer()
                            Button("Stop SGLang", role: .destructive) { Task { await backend.stopModelServer() } }
                                .buttonStyle(.bordered)
                                .disabled(backend.pageIsLoading || backend.sglangIsRunning != true)
                        }
                    }
                    .padding(20).nativeGlassSurface()
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)

                VStack(alignment: .leading, spacing: 15) {
                    HStack {
                        Text("RoboServer connection").font(.title2.weight(.semibold))
                        Spacer()
                        if connected {
                            Button("Disconnect", systemImage: "xmark.circle") { Task { await backend.disconnectRemoteServer() } }
                                .buttonStyle(.bordered)
                                .disabled(backend.pageIsLoading)
                        }
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        if connected {
                            NativeValueRow(title: "Host", value: target["host"] as? String ?? "Connected")
                            NativeValueRow(title: "User", value: target["username"] as? String ?? "—")
                            Text("Remote connection is protected by the pinned SSH host key.")
                                .font(.callout).foregroundStyle(.secondary)
                        } else {
                            Text("Connect to a RoboServer on another Mac using SSH.")
                                .font(.callout).foregroundStyle(.secondary)
                            TextField("Host name or IP address", text: $backend.serverHostDraft)
                                .textFieldStyle(.roundedBorder)
                            HStack(spacing: 10) {
                                TextField("SSH user", text: $backend.serverUsernameDraft).textFieldStyle(.roundedBorder)
                                TextField("Port", text: $backend.serverPortDraft).textFieldStyle(.roundedBorder).frame(width: 80)
                            }
                            TextField("SSH identity file (optional)", text: $backend.serverIdentityDraft)
                                .textFieldStyle(.roundedBorder)
                            TextField("RoboServer app path", text: $backend.serverAppPathDraft)
                                .textFieldStyle(.roundedBorder)
                            Button("Inspect SSH host key", systemImage: "checkmark.shield") {
                                Task { await backend.inspectRemoteServer() }
                            }
                            .buttonStyle(.bordered)
                            .disabled(backend.pageIsLoading || backend.serverHostDraft.isEmpty || backend.serverUsernameDraft.isEmpty)
                            if !backend.inspectedFingerprints.isEmpty {
                                Picker("Verified host fingerprint", selection: $backend.selectedFingerprint) {
                                    ForEach(backend.inspectedFingerprints.indices, id: \.self) { index in
                                        let fingerprint = backend.inspectedFingerprints[index]["fingerprint"] as? String ?? ""
                                        Text(fingerprint).tag(fingerprint)
                                    }
                                }
                                Button("Connect to RoboServer", systemImage: "link") {
                                    Task { await backend.connectRemoteServer() }
                                }
                                .nativePrimaryActionButton()
                                .disabled(backend.pageIsLoading || backend.selectedFingerprint.isEmpty)
                            }
                        }
                    }
                    .padding(20).nativeGlassSurface()
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
        .task(id: backend.selectedPage) {
            if backend.selectedPage == .server { await backend.loadManagerModels() }
        }
    }
}

private struct NativeValueRow: View {
    let title: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).foregroundStyle(.secondary)
            Spacer(minLength: 16)
            Text(value).multilineTextAlignment(.trailing).textSelection(.enabled)
        }
        .font(.callout)
    }
}

private struct CommunityNativeView: View {
    @ObservedObject var backend: BackendController
    @State private var onlyCompatible = true
    @State private var includeGated = false
    @State private var pendingSearch: Task<Void, Never>?

    private var jobModel: String { backend.communityJob?["model"] as? String ?? "" }
    private var jobStatus: String { backend.communityJob?["status"] as? String ?? "No active job" }
    private var jobProgressFraction: Double? {
        guard let job = backend.communityJob else { return nil }
        let status = (job["status"] as? String ?? "").lowercased()
        let downloaded = max(0, (job["progress_downloaded_bytes"] as? NSNumber)?.int64Value ?? 0)
        let total = max(0, (job["progress_total_bytes"] as? NSNumber)?.int64Value ?? 0)
        if total > 0 {
            return min(max(Double(downloaded) / Double(total), 0), 1)
        }
        if let percent = (job["progress_percent"] as? NSNumber)?.doubleValue, percent > 0 {
            return min(max(percent / 100, 0), 1)
        }
        return status == "completed" ? 1 : nil
    }

    private var jobProgressSummary: String? {
        guard let job = backend.communityJob else { return nil }
        let status = (job["status"] as? String ?? "").lowercased()
        let downloaded = max(0, (job["progress_downloaded_bytes"] as? NSNumber)?.int64Value ?? 0)
        let total = max(0, (job["progress_total_bytes"] as? NSNumber)?.int64Value ?? 0)
        let progressMessage = (job["progress_message"] as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if total > 0 {
            let percent = Int(((Double(downloaded) / Double(total)) * 100).rounded())
            var summary = "\(formatJobBytes(downloaded)) of \(formatJobBytes(total)) · \(percent)%"
            if let eta = (job["progress_eta_seconds"] as? NSNumber)?.intValue, eta > 0 {
                summary += " · ETA \(formatJobETA(eta))"
            }
            return summary
        }
        if downloaded > 0 {
            var summary = "\(formatJobBytes(downloaded)) downloaded"
            if let percent = (job["progress_percent"] as? NSNumber)?.doubleValue,
               percent > 0 {
                summary += " · \(Int(percent.rounded()))%"
            }
            if !progressMessage.isEmpty {
                summary += " · \(progressMessage)"
            }
            return summary
        }
        if let percent = (job["progress_percent"] as? NSNumber)?.doubleValue,
           percent > 0 {
            let rounded = Int(percent.rounded())
            return progressMessage.isEmpty
                ? "\(rounded)%"
                : "\(rounded)% · \(progressMessage)"
        }
        if status == "completed" { return "Download complete." }
        if !progressMessage.isEmpty { return progressMessage }
        return status == "queued" || status == "downloading" || status == "canceling"
            ? "Waiting for download progress…"
            : nil
    }

    private func formatJobBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private func formatJobETA(_ seconds: Int) -> String {
        if seconds < 60 { return "\(seconds)s" }
        if seconds < 3_600 { return "\(seconds / 60)m \(seconds % 60)s" }
        return "\(seconds / 3_600)h \((seconds % 3_600) / 60)m"
    }

    private var visibleResults: [NativeRecord] {
        backend.communityResults.filter { result in
            let compatible = result.data["pullable"] as? Bool == true
            let gated = result.data["gated"] as? Bool == true
            return (!onlyCompatible || compatible) && (includeGated || !gated)
        }
    }

    var body: some View {
        NativePageContainer {
            NativePageHeader(
                title: "Hugging Face",
                subtitle: "Discover text-generation models and download checkpoints for SGLang.",
                symbol: "person.3",
                isLoading: backend.pageIsLoading,
                refresh: { Task { await backend.loadCommunity() } },
                createTitle: nil,
                create: nil,
                usesHuggingFaceMark: true
            )
            if let error = backend.pageError { NativeMessageBanner(text: error, isError: true) }
            if let notice = backend.pageNotice { NativeMessageBanner(text: notice, isError: false) }
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.secondary)
                TextField(
                    "Search model names or paste a Hugging Face model URL",
                    text: $backend.communityQuery
                )
                .textFieldStyle(.plain)
                .onSubmit { searchImmediately() }
                if backend.pageIsLoading { ProgressView().controlSize(.small) }
                if !backend.communityQuery.isEmpty {
                    Button {
                        backend.communityQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                    .help("Clear search")
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 54)
            .nativeGlassSurface()

            HStack(alignment: .top, spacing: 22) {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Filters")
                        .font(.headline)
                    VStack(alignment: .leading, spacing: 12) {
                        Text("COMPATIBILITY")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Toggle("SGLang ready", isOn: $onlyCompatible)
                            .toggleStyle(.checkbox)
                        Text("Only show checkpoints Workshed can load.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        Text("ACCESS")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Toggle("Include gated models", isOn: $includeGated)
                            .toggleStyle(.checkbox)
                    }
                    VStack(alignment: .leading, spacing: 7) {
                        Text("MODEL FORMAT")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Label("Transformers", systemImage: "shippingbox")
                            .font(.callout)
                        Label("Text generation", systemImage: "text.bubble")
                            .font(.callout)
                    }
                }
                .font(.callout)
                .frame(width: 190, alignment: .topLeading)
                .padding(.top, 4)

                Divider()

                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        Text("Models")
                            .font(.title2.weight(.semibold))
                        if backend.pageIsLoading { ProgressView().controlSize(.small) }
                        Spacer(minLength: 12)
                        Text("\(visibleResults.count) shown")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Picker("Sort by", selection: $backend.communitySort) {
                            Text("Best match").tag("relevance")
                            Text("Most downloads").tag("downloads")
                            Text("Most likes").tag("likes")
                            Text("Recently updated").tag("recent")
                        }
                        .pickerStyle(.menu)
                        .fixedSize()
                    }

                    if let job = backend.communityJob {
                        communityJobView(job)
                    }

                    if visibleResults.isEmpty {
                        if backend.pageIsLoading {
                            ProgressView("Searching Hugging Face…")
                                .frame(maxWidth: .infinity, minHeight: 180)
                        } else if backend.communityResults.isEmpty {
                            ContentUnavailableView(
                                backend.communityQuery.isEmpty ? "Browse Hugging Face models" : "No models found",
                                systemImage: "magnifyingglass",
                                description: Text(
                                    backend.communityQuery.isEmpty
                                        ? "Search by model name, paste an owner/model ID, or paste a Hugging Face URL."
                                        : "Try a shorter model name, such as qwen3 or llama, or paste the exact model URL."
                                )
                            )
                            .frame(maxWidth: .infinity, minHeight: 220)
                        } else {
                            ContentUnavailableView(
                                "No models match these filters",
                                systemImage: "line.3.horizontal.decrease.circle",
                                description: Text("Turn off a filter to see more Hugging Face results.")
                            )
                            .frame(maxWidth: .infinity, minHeight: 180)
                        }
                    } else {
                        LazyVStack(spacing: 0) {
                            ForEach(visibleResults) { result in
                                CommunityModelRow(
                                    result: result,
                                    isLoading: backend.pageIsLoading,
                                    download: { Task { await backend.downloadCommunityModel(result.id) } }
                                )
                                if result.id != visibleResults.last?.id {
                                    Divider().padding(.leading, 50)
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
        .onChange(of: backend.communityQuery) { _, query in scheduleSearch(query) }
        .onChange(of: backend.communitySort) { _, _ in scheduleSearch(backend.communityQuery, delay: 0) }
        .onDisappear { pendingSearch?.cancel() }
    }

    @ViewBuilder
    private func communityJobView(_ job: [String: Any]) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 9) {
                Label("Download", systemImage: "arrow.down.circle")
                    .font(.callout.weight(.semibold))
                Text(jobStatus.capitalized)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                if !((job["done"] as? Bool) ?? false) {
                    Button("Cancel", role: .destructive) {
                        Task { await backend.controlCommunityJob("cancel") }
                    }
                    .buttonStyle(.bordered).controlSize(.small)
                }
            }
            Text(jobModel.isEmpty ? "Model download" : jobModel)
                .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            if let message = job["message"] as? String, !message.isEmpty {
                Text(message).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            if !((job["done"] as? Bool) ?? false) || jobProgressFraction != nil {
                if let progress = jobProgressFraction {
                    ProgressView(value: progress, total: 1)
                        .progressViewStyle(.linear)
                        .tint(.primary)
                        .controlSize(.large)
                } else {
                    ProgressView()
                        .tint(.primary)
                }
                if let progressSummary = jobProgressSummary {
                    Text(progressSummary)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Download progress")
                        .accessibilityValue(progressSummary)
                }
            }
        }
        .padding(13)
        .nativeGlassSurface()
    }

    private func scheduleSearch(_ query: String, delay: UInt64 = 380_000_000) {
        pendingSearch?.cancel()
        pendingSearch = Task {
            if delay > 0 {
                do {
                    try await Task.sleep(nanoseconds: delay)
                } catch {
                    return
                }
            }
            guard !Task.isCancelled, backend.communityQuery == query else { return }
            await backend.searchCommunity()
        }
    }

    private func searchImmediately() {
        pendingSearch?.cancel()
        Task { await backend.searchCommunity() }
    }
}

private struct CommunityModelRow: View {
    let result: NativeRecord
    let isLoading: Bool
    let download: () -> Void

    private var isLocal: Bool { result.data["local"] as? Bool == true }
    private var isGated: Bool { result.data["gated"] as? Bool == true }
    private var isCompatible: Bool { result.data["pullable"] as? Bool == true }
    private var description: String {
        (result.data["description"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: isLocal ? "checkmark.circle.fill" : (isCompatible ? "cube.transparent" : "exclamationmark.circle"))
                .font(.system(size: 21, weight: .medium))
                .foregroundStyle(isLocal ? Color.green : Color.primary)
                .frame(width: 32, height: 30)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(result.id).font(.callout.weight(.semibold)).textSelection(.enabled)
                    if isGated { Label("Gated", systemImage: "lock.fill").font(.caption2).foregroundStyle(.secondary) }
                }
                if !description.isEmpty {
                    Text(description)
                        .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                HStack(spacing: 13) {
                    if let downloads = compactCount(result.data["downloads"]) {
                        Label(downloads, systemImage: "arrow.down")
                    }
                    if let likes = compactCount(result.data["likes"]) {
                        Label(likes, systemImage: "heart")
                    }
                    if let size = result.data["param_size_label"] as? String, size != "-" {
                        Text(size)
                    }
                    if let quant = result.data["quantization_label"] as? String, quant != "-" {
                        Text(quant)
                    }
                    if let date = result.data["last_modified"] as? String, date.count >= 10 {
                        Text("Updated \(date.prefix(10))")
                    }
                }
                .font(.caption2).foregroundStyle(.secondary)
            }

            Spacer(minLength: 16)

            VStack(alignment: .trailing, spacing: 7) {
                if isLocal {
                    Label("Downloaded", systemImage: "checkmark")
                        .font(.caption.weight(.medium)).foregroundStyle(.green)
                } else if isCompatible {
                    Button("Download", systemImage: "arrow.down.to.line", action: download)
                        .buttonStyle(.bordered).controlSize(.small).disabled(isLoading)
                } else {
                    Label("Not SGLang ready", systemImage: "xmark.circle")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 14)
    }

    private func compactCount(_ value: Any?) -> String? {
        guard let number = value as? NSNumber else { return nil }
        return number.intValue.formatted(.number.notation(.compactName))
    }
}

private struct SettingsNativeView: View {
    @ObservedObject var backend: BackendController
    @AppStorage("workshed.appearance") private var appearance = "system"

    var body: some View {
        NativePageContainer {
            NativePageHeader(
                title: "Settings",
                subtitle: "Set the app appearance and default generation options for Workshed-Agent.",
                symbol: "gearshape",
                isLoading: backend.pageIsLoading,
                refresh: { Task { await backend.loadManagerModels() } },
                createTitle: nil,
                create: nil
            )
            if let error = backend.pageError { NativeMessageBanner(text: error, isError: true) }
            if let notice = backend.pageNotice { NativeMessageBanner(text: notice, isError: false) }
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Appearance").font(.title2.weight(.semibold))
                    VStack(alignment: .leading, spacing: 14) {
                        Picker("Color scheme", selection: $appearance) {
                            Text("System").tag("system")
                            Text("Light").tag("light")
                            Text("Dark").tag("dark")
                        }
                        .pickerStyle(.segmented)
                        Text("Uses native macOS colors and controls throughout the workspace.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    .padding(20).nativeGlassSurface()
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)

                VStack(alignment: .leading, spacing: 14) {
                    Text("Request defaults").font(.title2.weight(.semibold))
                    VStack(alignment: .leading, spacing: 18) {
                        Stepper(value: $backend.requestMaxTokens, in: 128...32768, step: 128) {
                            NativeValueRow(title: "Maximum response tokens", value: "\(backend.requestMaxTokens)")
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            NativeValueRow(title: "Temperature", value: String(format: "%.2f", backend.requestTemperature))
                            Slider(value: $backend.requestTemperature, in: 0...2, step: 0.05)
                        }
                        Text("These values apply to new chat requests. Model-specific limits may adjust them.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    .padding(20).nativeGlassSurface()
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            NativeValueRow(title: "API server", value: backend.apiBase.absoluteString)
                .padding(18).nativeGlassSurface()
        }
        .preferredColorScheme(appearance == "light" ? .light : appearance == "dark" ? .dark : nil)
        .onChange(of: backend.requestMaxTokens) { _, value in UserDefaults.standard.set(value, forKey: "workshed.maxTokens") }
        .onChange(of: backend.requestTemperature) { _, value in UserDefaults.standard.set(value, forKey: "workshed.temperature") }
    }
}

private struct AboutNativeView: View {
    var body: some View {
        NativePageContainer {
            NativePageHeader(
                title: "About Token Workshed",
                subtitle: "A native macOS workspace for local AI and SGLang.",
                symbol: "info.circle",
                isLoading: false,
                refresh: {},
                createTitle: nil,
                create: nil,
                showRefresh: false
            )
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 18) {
                    Image(systemName: "hammer.fill")
                        .font(.system(size: 30, weight: .medium)).foregroundStyle(.tint)
                        .frame(width: 76, height: 76).nativeGlassSurface()
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Token Workshed 0.3.0").font(.title2.weight(.semibold))
                        Text("Built with native Apple interface frameworks")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
                Divider()
                NativeValueRow(title: "Interface", value: "SwiftUI and AppKit")
                NativeValueRow(title: "Inference runtime", value: "SGLang")
                NativeValueRow(title: "Agent", value: "Workshed-Agent")
                Text("The local manager runs in the background to coordinate model serving, agent tools, and Workshed workflows.")
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: 660, alignment: .leading)
            }
            .padding(26).nativeGlassSurface()
        }
    }
}

private struct CrewNativeView: View {
    @ObservedObject var backend: BackendController

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            NativePageHeader(
                title: "Workshed Crew",
                subtitle: "Give each Bot one ongoing room with its own role and history.",
                symbol: "person.3.sequence",
                isLoading: backend.pageIsLoading,
                refresh: { Task { await backend.loadCrew() } },
                createTitle: "New Bot",
                create: { backend.openBotComposer() }
            )
            if let notice = backend.pageNotice { NativeMessageBanner(text: notice, isError: false) }
            if let dashboard = backend.crewDashboard {
                HStack(alignment: .top, spacing: 14) {
                    botNavigator(dashboard)
                    if backend.isShowingCrewTasks {
                        taskWorkspace(dashboard)
                    } else if let bot = backend.selectedCrewBot {
                        CrewBotChatView(backend: backend, bot: bot, agents: dashboard.agents)
                    } else {
                        ContentUnavailableView(
                            "Create your first Bot",
                            systemImage: "person.crop.circle.badge.plus",
                            description: Text("Give it a role, then open its private chat.")
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(maxHeight: .infinity)
            } else if backend.pageIsLoading {
                ProgressView("Loading Workshed Crew…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = backend.pageError {
                NativeMessageBanner(text: error, isError: true)
            }
        }
        .padding(24)
        .frame(maxWidth: 1480, maxHeight: .infinity, alignment: .topLeading)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .sheet(isPresented: $backend.isShowingBotComposer) {
            CrewBotComposer(backend: backend)
        }
        .sheet(isPresented: $backend.isShowingTaskComposer) {
            CrewTaskComposer(backend: backend)
        }
        .confirmationDialog(
            "Delete \(backend.crewBotPendingDeletion?.name ?? "Bot")?",
            isPresented: Binding(
                get: { backend.crewBotPendingDeletion != nil },
                set: { if !$0 { backend.crewBotPendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let bot = backend.crewBotPendingDeletion {
                Button("Delete Bot", role: .destructive) { Task { await backend.deleteCrewBot(bot) } }
                    .disabled(backend.isSendingCrewChat || backend.pageIsLoading)
            }
            Button("Cancel", role: .cancel) { backend.crewBotPendingDeletion = nil }
        } message: {
            if let bot = backend.crewBotPendingDeletion,
               bot.executionLocation == "local_mirage" || bot.managedInstance?.instanceId != nil {
                Text("This permanently deletes the Bot profile, revisions, task history, and chat room, then removes only this Bot's dedicated Mirage VM and disk. The shared Alpine base image and other Bots are kept.")
            } else {
                Text("This permanently deletes the Bot profile, revisions, multi-member task history, routines, and its chat room from this Mac.")
            }
        }
    }

    private func botNavigator(_ dashboard: CrewDashboard) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Bots").font(.headline)
                Spacer()
                Button { backend.openBotComposer() } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(.plain)
                .help("Create Bot")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(dashboard.bots) { bot in
                        CrewBotSidebarRow(
                            bot: bot,
                            selected: backend.selectedCrewBotID == bot.id && !backend.isShowingCrewTasks,
                            action: { backend.selectCrewBot(bot) }
                        )
                    }
                    if dashboard.bots.isEmpty {
                        Text("Your Bots will appear here.")
                            .font(.callout).foregroundStyle(.secondary)
                            .padding(.vertical, 8)
                    }
                }
            }
            Spacer(minLength: 0)
            Divider()
            Button {
                backend.openCrewTaskWorkspace()
            } label: {
                Label("Multi-member tasks", systemImage: "checklist")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 9).padding(.vertical, 8)
            .background(backend.isShowingCrewTasks ? Color.primary.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 9))
            HStack(spacing: 7) {
                Circle().fill(dashboard.agents.contains(where: { $0.status == "ready" }) ? Color.green : Color.orange).frame(width: 7, height: 7)
                Text("\(dashboard.agents.filter { $0.status == "ready" }.count) Crew members ready")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 9).padding(.top, 2)
        }
        .padding(13)
        .frame(minWidth: 238, idealWidth: 238, maxWidth: 238, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        .nativeGlassSurface()
    }

    private func taskWorkspace(_ dashboard: CrewDashboard) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Multi-member tasks").font(.title2.weight(.semibold))
                    Text("Coordinate text work across the selected Crew members.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button("New task") {
                    backend.crewTaskBotID = backend.selectedCrewBotID ?? dashboard.bots.first?.id ?? ""
                    backend.isShowingTaskComposer = true
                }
                .nativePrimaryActionButton()
                .disabled(dashboard.bots.isEmpty || backend.pageIsLoading)
            }
            if let error = backend.pageError { NativeMessageBanner(text: error, isError: true) }
            ScrollView {
                LazyVStack(spacing: 12) {
                    if dashboard.tasks.isEmpty {
                        ContentUnavailableView("No tasks yet", systemImage: "checklist", description: Text("Start a task from one of your Bots."))
                            .frame(minHeight: 240)
                    }
                    ForEach(dashboard.tasks) { task in
                        CrewTaskCard(
                            task: task,
                            botName: dashboard.bots.first { $0.id == task.botId }?.name ?? "Bot",
                            isLoading: backend.pageIsLoading,
                            run: { Task { await backend.runCrewTask(task) } },
                            cancel: { Task { await backend.cancelCrewTask(task) } }
                        )
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .padding(17)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct CrewBotSidebarRow: View {
    let bot: CrewBot
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: "bubble.left.and.bubble.right")
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 20)
                    .foregroundStyle(selected ? Color.primary : Color.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(bot.name).font(.callout.weight(selected ? .semibold : .medium)).lineLimit(1)
                    Text(bot.description.isEmpty ? "Personal Agent" : bot.description)
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9).padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(RoundedRectangle(cornerRadius: 9))
            .background(selected ? Color.primary.opacity(0.085) : .clear, in: RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
        .help(bot.description)
    }
}

private struct CrewHandoffConfirmationSheet: View {
    @ObservedObject var backend: BackendController
    let bot: CrewBot
    let agents: [CrewAgent]

    private var configuredAgents: [CrewAgent] {
        let memberIDs = Set(bot.members.map(\.agentId))
        return agents.filter { memberIDs.contains($0.id) }
    }

    private var selectedAgent: CrewAgent? {
        configuredAgents.first { $0.id == backend.crewHandoffAgentID }
    }

    private var vmExecutionBlocked: Bool {
        ["local_mirage", "remote_roboserver"].contains(bot.executionLocation ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("Hand off one task")
                .font(.title2.weight(.semibold))
            Text("This sends one plain-text request to an Agent already configured for \(bot.name). You will see its status and result in this Bot chat.")
                .font(.callout).foregroundStyle(.secondary)

            if configuredAgents.isEmpty {
                ContentUnavailableView(
                    "No configured Agent",
                    systemImage: "person.crop.circle.badge.questionmark",
                    description: Text("Add an Agent to this Bot before handing off a task.")
                )
                .frame(minHeight: 110)
            } else {
                Picker("Configured Agent", selection: $backend.crewHandoffAgentID) {
                    ForEach(configuredAgents) { agent in
                        Text("\(agent.name) · \(agent.status == "ready" ? "Ready" : "Offline")")
                            .tag(agent.id)
                    }
                }
                .pickerStyle(.menu)

                if selectedAgent?.status != "ready" {
                    Label("This Agent is offline. The task will not be created or redirected.", systemImage: "wifi.slash")
                        .font(.caption).foregroundStyle(.orange)
                }
            }

            Text("Task")
                .font(.headline)
            TextEditor(text: $backend.crewHandoffPromptDraft)
                .font(.body)
                .frame(minHeight: 130, maxHeight: 220)
                .scrollContentBackground(.hidden)
                .padding(8)
                .nativeGlassSurface()
                .accessibilityLabel("Text-only Agent task")

            Label(
                vmExecutionBlocked
                    ? "VM execution profiles cannot use this handoff. No VM will start."
                    : "One inference request only: no tools, shell, files, network actions, VM, background follow-up, or automatic retry.",
                systemImage: vmExecutionBlocked ? "exclamationmark.triangle" : "lock.shield"
            )
            .font(.caption).foregroundStyle(vmExecutionBlocked ? Color.orange : Color.secondary)

            HStack {
                Spacer()
                Button("Cancel") { backend.isShowingCrewHandoffConfirmation = false }
                    .keyboardShortcut(.cancelAction)
                Button("Confirm handoff") {
                    Task { await backend.confirmCrewAgentHandoff() }
                }
                .nativePrimaryActionButton()
                .keyboardShortcut(.defaultAction)
                .disabled(
                    configuredAgents.isEmpty || selectedAgent?.status != "ready"
                        || vmExecutionBlocked
                        || backend.crewHandoffPromptDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        || backend.isRunningCrewHandoff
                )
            }
        }
        .padding(22)
        .frame(minWidth: 480, idealWidth: 520, minHeight: 420)
    }
}

private struct CrewBotChatView: View {
    @ObservedObject var backend: BackendController
    let bot: CrewBot
    let agents: [CrewAgent]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "person.crop.square")
                    .font(.system(size: 21, weight: .medium))
                    .frame(width: 46, height: 46)
                    .nativeGlassSurface()
                VStack(alignment: .leading, spacing: 3) {
                    Text(bot.name).font(.title2.weight(.semibold))
                    Text(bot.description.isEmpty ? "Personal Agent" : bot.description)
                        .font(.callout).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer(minLength: 8)
                Label(
                    backend.crewChatAgentToolsAvailable == false ? "Chat only" : "Agent mode",
                    systemImage: backend.crewChatAgentToolsAvailable == false ? "bubble.left" : "sparkles"
                )
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Color.primary.opacity(0.045), in: Capsule())
                managedInstanceControls
                Button("Edit role") { backend.openBotComposer(editing: bot) }
                    .buttonStyle(.bordered)
                Button(role: .destructive) {
                    backend.crewBotPendingDeletion = bot
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.bordered)
                .disabled(backend.isSendingCrewChat || backend.pageIsLoading)
                .help("Delete \(bot.name)")
            }
            .padding(.horizontal, 17).padding(.vertical, 13)
            Divider()

            ScrollViewReader { proxy in
                ScrollView {
                    if backend.selectedCrewChatMessages.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 28, weight: .light)).foregroundStyle(.secondary)
                            Text("Chat with \(bot.name)").font(.title3.weight(.semibold))
                            Text("This is the ongoing room for this Bot. Send follow-up messages here; its history stays separate from other Bots.")
                                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                                .frame(maxWidth: 420)
                            Button("Edit role") { backend.openBotComposer(editing: bot) }
                                .buttonStyle(.bordered)
                            if !bot.members.isEmpty {
                                Text("Crew: " + bot.members.compactMap { member in agents.first { $0.id == member.agentId }?.name }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(.tertiary).padding(.top, 4)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 360)
                        .padding(.vertical, 28)
                    } else {
                        LazyVStack(alignment: .leading, spacing: 15) {
                            ForEach(backend.selectedCrewChatMessages) { message in
                                VStack(alignment: message.role == "user" ? .trailing : .leading, spacing: 5) {
                                    if backend.crewEditingMessageID == message.id {
                                        VStack(alignment: .leading, spacing: 8) {
                                            TextEditor(text: $backend.crewEditingMessageDraft)
                                                .font(.body)
                                                .frame(minHeight: 84, maxHeight: 190)
                                                .scrollContentBackground(.hidden)
                                                .padding(7)
                                                .nativeGlassSurface()
                                            Text("Saving replaces this message and regenerates the later reply.")
                                                .font(.caption).foregroundStyle(.secondary)
                                            HStack {
                                                Button("Cancel") { backend.cancelEditingCrewMessage() }
                                                    .buttonStyle(.bordered)
                                                Button("Save & resend") {
                                                    Task { await backend.saveAndResendEditedCrewMessage(message.id) }
                                                }
                                                .nativePrimaryActionButton()
                                                .disabled(backend.crewEditingMessageDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || backend.isSendingCrewChat)
                                            }
                                        }
                                        .frame(maxWidth: 680, alignment: .trailing)
                                    } else {
                                        AgentMessageBubble(message: message)
                                        if let state = message.handoffState {
                                            HStack(spacing: 9) {
                                                Label(
                                                    "Agent handoff · \(state.replacingOccurrences(of: "_", with: " ").capitalized)",
                                                    systemImage: state == "completed" ? "checkmark.circle" : (state == "failed" ? "exclamationmark.circle" : "arrowshape.turn.up.right")
                                                )
                                                .font(.caption)
                                                .foregroundStyle(state == "failed" ? Color.orange : Color.secondary)
                                                if let taskID = message.handoffTaskID,
                                                   ["queued", "running", "cancel_requested"].contains(state),
                                                   let conversationID = backend.selectedCrewConversationID {
                                                    Button("Cancel") {
                                                        Task {
                                                            await backend.cancelCrewAgentHandoff(
                                                                taskID: taskID,
                                                                botID: bot.id,
                                                                conversationID: conversationID,
                                                                messageID: message.id
                                                            )
                                                        }
                                                    }
                                                    .buttonStyle(.bordered)
                                                    .controlSize(.small)
                                                }
                                            }
                                            .padding(.top, 3)
                                        }
                                        if message.role == "user" {
                                            Button("Edit") { backend.beginEditingCrewMessage(message) }
                                                .buttonStyle(.plain)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .disabled(backend.isSendingCrewChat)
                                        }
                                    }
                                }
                                .frame(maxWidth: 760, alignment: message.role == "user" ? .trailing : .leading)
                                .transition(.opacity)
                                .id(message.id)
                            }
                            if backend.isSendingCrewChat {
                                AgentProgressTimeline(steps: backend.crewChatProgressSteps)
                                    .padding(.vertical, 8)
                                .id("crew-agent-working")
                            }
                        }
                        .frame(maxWidth: 760)
                        .padding(.horizontal, 20).padding(.vertical, 18)
                        .frame(maxWidth: .infinity, alignment: .top)
                    }
                }
                .task(id: backend.selectedCrewConversationID) {
                    guard let last = backend.selectedCrewChatMessages.last else { return }
                    await Task.yield()
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
                .onChange(of: backend.selectedCrewChatMessages.count) { _, _ in
                    if let last = backend.selectedCrewChatMessages.last {
                        withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }
                .onChange(of: backend.selectedCrewChatMessages.last?.content) { _, _ in
                    guard let last = backend.selectedCrewChatMessages.last else { return }
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
                .onChange(of: backend.selectedCrewConversationID) { _, _ in
                    if let last = backend.selectedCrewChatMessages.last {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
                .onChange(of: backend.isSendingCrewChat) { _, sending in
                    if sending { proxy.scrollTo("crew-agent-working", anchor: .bottom) }
                }
            }

            if let error = backend.pageError {
                NativeMessageBanner(text: error, isError: true)
                    .padding(.horizontal, 16).padding(.vertical, 8)
            }
            if backend.crewChatAgentToolsAvailable == false {
                Text("This model is responding in chat mode. Tool use needs a model with SGLang tool-call support.")
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: 760, alignment: .leading)
                    .padding(.horizontal, 18).padding(.bottom, 8)
            }
            Divider()
            chatComposer
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sheet(isPresented: $backend.isShowingCrewHandoffConfirmation) {
            CrewHandoffConfirmationSheet(backend: backend, bot: bot, agents: agents)
        }
    }

    private var chatComposer: some View {
        ZStack(alignment: .topLeading) {
            NativeChatTextEditor(text: $backend.crewChatDraft) {
                Task { await backend.sendCrewChatMessage() }
            }
            .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 36)
            .accessibilityLabel("Message \(bot.name)")
            if backend.crewChatDraft.isEmpty {
                Text("Message \(bot.name)…")
                    .font(.body).foregroundStyle(.tertiary)
                    .padding(.top, 8).padding(.leading, 12).allowsHitTesting(false)
            }
            VStack {
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    Label(bot.name, systemImage: "sparkles")
                        .font(.caption).foregroundStyle(.secondary)
                        .padding(.horizontal, 9).padding(.vertical, 5)
                        .background(Color.primary.opacity(0.045), in: Capsule())
                    Button {
                        backend.beginCrewAgentHandoff()
                    } label: {
                        Label("Hand off to Agent", systemImage: "arrowshape.turn.up.right")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(
                        backend.isSendingCrewChat || backend.isRunningCrewHandoff
                            || backend.crewChatDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    )
                    .help("Review and explicitly confirm one text-only task for a configured Bot Agent.")
                    Spacer()
                    ThinkingDepthControl(backend: backend, isDisabled: backend.isSendingCrewChat)
                    Button { Task { await backend.sendCrewChatMessage() } } label: {
                        if backend.isSendingCrewChat {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "arrow.up").font(.system(size: 14, weight: .semibold))
                        }
                    }
                    .buttonStyle(.plain)
                    .frame(width: 30, height: 30)
                    .background(backend.isSendingCrewChat ? Color.secondary.opacity(0.55) : Color.black, in: Circle())
                    .foregroundStyle(Color.white)
                    .disabled(backend.isSendingCrewChat || backend.isRunningCrewHandoff || backend.crewChatDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .help("Send message")
                    .accessibilityLabel("Send")
                }
                .padding(.horizontal, 8).padding(.bottom, 4)
            }
        }
        .frame(height: 84)
        .padding(8)
        .nativeGlassSurface()
        .padding(12)
    }

    @ViewBuilder
    private var managedInstanceControls: some View {
        if bot.executionLocation == "local_mirage" {
            let state = bot.managedInstance?.state ?? "not_created"
            let managerAvailable = backend.crewBotExecutionCatalog?.locations.first {
                $0.id == "local_mirage"
            }?.available ?? false
            HStack(spacing: 7) {
                if ["provisioning", "creating", "cancelling", "deleting"].contains(state) {
                    ProgressView().controlSize(.small)
                }
                Label(instanceStateTitle(state), systemImage: instanceStateSymbol(state))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(state == "failed" || state == "delete_failed" || state == "unknown" ? Color.orange : Color.secondary)
                if ["provisioning", "creating"].contains(state) {
                    Button("Cancel setup") { Task { await backend.cancelCrewBotInstance(bot) } }
                        .buttonStyle(.bordered)
                        .disabled(backend.pageIsLoading)
                } else if state == "delete_failed" {
                    Button("Retry cleanup") { Task { await backend.cancelCrewBotInstance(bot) } }
                        .buttonStyle(.bordered)
                        .disabled(backend.pageIsLoading || !managerAvailable)
                } else {
                    Text("Legacy local VM · cleanup only").font(.caption).foregroundStyle(.secondary)
                }
            }
            .help(bot.managedInstance?.error ?? "Each Bot uses its own managed Mirage VM and disk.")
        }
    }

    private func instanceStateTitle(_ state: String) -> String {
        switch state {
        case "provisioning": "Preparing Alpine"
        case "prepared": "Alpine prepared"
        case "creating": "Starting VM"
        case "ready": "Mirage VM ready"
        case "failed": "Setup failed"
        case "unknown": "VM status unavailable"
        case "cancelling": "Cleaning up"
        case "cancelled": "Setup cancelled"
        case "stopped": "VM stopped"
        case "crashed": "VM stopped unexpectedly"
        case "deleting": "Removing VM"
        case "delete_failed": "Cleanup needs retry"
        case "deleted": "VM removed"
        default: "VM not set up"
        }
    }

    private func instanceStateSymbol(_ state: String) -> String {
        switch state {
        case "ready": "checkmark.circle.fill"
        case "failed", "unknown", "delete_failed", "crashed": "exclamationmark.triangle"
        case "provisioning", "prepared", "creating", "cancelling", "deleting": "arrow.triangle.2.circlepath"
        default: "shippingbox"
        }
    }
}

private struct CrewMetric: View {
    let title: String
    let value: String
    let symbol: String

    var body: some View {
        HStack(spacing: 13) {
            Image(systemName: symbol).font(.title3).foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 3) {
                LiveMetricValue(value: value, font: .title3.weight(.semibold))
                Text(title).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .nativeGlassSurface()
    }
}

private struct CrewBotCard: View {
    let bot: CrewBot
    let selected: Bool
    let agents: [CrewAgent]
    let select: () -> Void
    let edit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                Button(action: select) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(bot.name).font(.headline).foregroundStyle(.primary)
                        Text(bot.description.isEmpty ? "No description" : bot.description)
                            .font(.callout).foregroundStyle(.secondary).lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Button("Edit", action: edit).buttonStyle(.bordered)
            }
            HStack(spacing: 7) {
                ForEach(bot.members) { member in
                    Text(agents.first { $0.id == member.agentId }?.name ?? member.agentId)
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 9).padding(.vertical, 5)
                        .background(.quaternary, in: Capsule())
                }
                Spacer()
                Text("v\(bot.revision)").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .overlay(alignment: .leading) {
            if selected { RoundedRectangle(cornerRadius: 3).fill(.tint).frame(width: 3).padding(.vertical, 12) }
        }
        .nativeGlassSurface()
    }
}

private struct CrewTaskCard: View {
    let task: CrewTask
    let botName: String
    let isLoading: Bool
    let run: () -> Void
    let cancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .firstTextBaseline) {
                Text(task.title.isEmpty ? "Untitled task" : task.title).font(.headline)
                Spacer()
                Text(task.state.capitalized).font(.caption.weight(.medium)).foregroundStyle(task.state == "completed" ? Color.green : Color.secondary)
            }
            Text("With \(botName)").font(.caption).foregroundStyle(.secondary)
            Text(task.prompt).font(.callout).lineLimit(3).frame(maxWidth: .infinity, alignment: .leading)
            if !task.result.isEmpty {
                Text(task.result).font(.callout).textSelection(.enabled).padding(11).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
            }
            if !task.error.isEmpty {
                Text(task.error).font(.caption).foregroundStyle(.orange).textSelection(.enabled)
            }
            HStack {
                if task.state == "queued" {
                    Button("Run", action: run).nativePrimaryActionButton().disabled(isLoading)
                } else if task.state == "running" {
                    Button("Cancel", action: cancel).buttonStyle(.bordered).disabled(isLoading)
                }
                Spacer()
                if !task.memberStatus.isEmpty {
                    Text(task.memberStatus.values.filter { $0 == "ready" }.count.description + " ready members")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .nativeGlassSurface()
    }
}

private struct NativeGlassSurfacePlaceholder<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content.padding(16).frame(maxWidth: .infinity, alignment: .leading).nativeGlassSurface()
    }
}

private struct CrewBotComposer: View {
    @ObservedObject var backend: BackendController

    var body: some View {
        let catalog = backend.crewBotExecutionCatalog
        let selectedLocation = catalog?.locations.first {
            $0.id == backend.crewBotExecutionLocationDraft
        }
        let locationProfiles = catalog?.environmentProfiles.filter {
            $0.executionLocation == backend.crewBotExecutionLocationDraft
        } ?? []
        let selectedProfile = locationProfiles.first {
            $0.selectionID == backend.crewBotEnvironmentProfileSelection
        }
        VStack(alignment: .leading, spacing: 16) {
            Text(backend.crewBotEditingID == nil ? "Create a Bot" : "Edit Bot")
                .font(.title2.weight(.semibold))
            Text("Set a distinct role and working style for this Bot's private Agent chats.")
                .font(.callout).foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 13) {
                TextField("Name", text: $backend.crewBotNameDraft)
                    .textFieldStyle(.roundedBorder)
                TextField("Role summary (for example, research assistant)", text: $backend.crewBotDescriptionDraft, axis: .vertical).lineLimit(2...4)
                    .textFieldStyle(.roundedBorder)
                VStack(alignment: .leading, spacing: 7) {
                    Text("Role instructions").font(.headline)
                    Text("Describe its expertise, tone, and boundaries.")
                        .font(.caption).foregroundStyle(.secondary)
                    TextEditor(text: $backend.crewBotInstructionsDraft)
                        .frame(height: 130)
                        .scrollContentBackground(.hidden)
                        .padding(6)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Tool execution location").font(.headline)
                    Text("This setting is separate from the model, role, and chat history.")
                        .font(.caption).foregroundStyle(.secondary)
                    Picker("Execution location", selection: $backend.crewBotExecutionLocationDraft) {
                        Text("Choose a location…").tag("")
                        ForEach((catalog?.locations ?? []).filter { location in
                            location.id != "local_mirage"
                                && (location.id == backend.crewBotExecutionLocationDraft
                                    || (location.available && !["legacy_inference", "local_direct"].contains(location.id)))
                        }) { location in
                            Text("\(location.label)\(location.available ? "" : " · Unavailable")")
                                .tag(location.id)
                        }
                    }
                    Picker("Environment profile", selection: $backend.crewBotEnvironmentProfileSelection) {
                        Text("No separate profile").tag("")
                        ForEach(locationProfiles) { profile in
                            Text("\(profile.label) · \(profile.architecture)\(profile.available ? "" : " · Unavailable")")
                                .tag(profile.selectionID)
                        }
                    }
                    if backend.crewBotEditingID == nil,
                       !(catalog?.locations.contains(where: { $0.id == "remote_roboserver" && $0.available }) ?? false) {
                        Text("Remote RoboServer MVM will appear after an authorized MVM host is connected. Its current text-inference connection does not provide command access.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if let selectedLocation, !selectedLocation.available {
                        Label("Unavailable", systemImage: "xmark.circle")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(selectedLocation.reason)
                            .font(.caption).foregroundStyle(.secondary)
                        Text("Text chats keep their existing inference route. Tool calls are blocked until this execution location is available; there is no fallback.")
                            .font(.caption).foregroundStyle(.secondary)
                    } else if backend.crewBotExecutionLocationDraft == "legacy_inference" {
                        Text("Existing text inference and Bot chat behavior stay unchanged.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if let selectedProfile {
                        let resourceLimitSummary = selectedProfile.resourceLimits
                            .compactMap { key, value in value.map { "\(key): \($0)" } }
                            .sorted()
                            .joined(separator: " · ")
                        Text("\(selectedProfile.operatingSystem) · \(selectedProfile.architecture) · Tools: \(selectedProfile.availableTools.isEmpty ? "none verified" : selectedProfile.availableTools.joined(separator: ", "))")
                            .font(.caption).foregroundStyle(.secondary)
                        Text("Resource limits: \(resourceLimitSummary.isEmpty ? "not configured" : resourceLimitSummary)")
                            .font(.caption).foregroundStyle(.secondary)
                        if !selectedProfile.available {
                            Text(selectedProfile.reason)
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        if backend.crewBotExecutionLocationDraft == "remote_roboserver" {
                            VStack(alignment: .leading, spacing: 9) {
                                Text("Virtual machine resources").font(.headline)
                                Stepper(
                                    "CPU cores: \(backend.crewBotCPUCountDraft)",
                                    value: $backend.crewBotCPUCountDraft,
                                    in: 1...8
                                )
                                Picker("Memory", selection: $backend.crewBotMemoryMiBDraft) {
                                    Text("512 MiB · Recommended").tag(512)
                                    Text("1 GiB").tag(1024)
                                    Text("2 GiB").tag(2048)
                                    Text("4 GiB").tag(4096)
                                    Text("8 GiB").tag(8192)
                                    Text("16 GiB").tag(16384)
                                }
                                Picker("Disk", selection: $backend.crewBotDiskGiBDraft) {
                                    Text("1 GiB").tag(1)
                                    Text("2 GiB").tag(2)
                                    Text("4 GiB").tag(4)
                                    Text("8 GiB").tag(8)
                                    Text("16 GiB").tag(16)
                                    Text("32 GiB").tag(32)
                                    Text("64 GiB").tag(64)
                                }
                                DisclosureGroup("Permissions") {
                                    Toggle(
                                        "Allow outbound network",
                                        isOn: $backend.crewBotNetworkAccessDraft
                                    )
                                    Text("Off by default. Host folders and host credentials are never shared with this Bot.")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                .padding(.top, 2)
                            }
                            .padding(12)
                            .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
                        }
                    } else if backend.crewBotExecutionLocationDraft.isEmpty {
                        Text("Choose an execution location. New Bots do not inherit a host tool runner.")
                            .font(.caption).foregroundStyle(.secondary)
                    } else if backend.crewBotExecutionLocationDraft != "legacy_inference" {
                        Text("Choose the matching environment profile. Unsupported locations remain blocked; there is no fallback.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if let note = catalog?.note {
                        Text(note).font(.caption2).foregroundStyle(.tertiary)
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Multi-member task Crew").font(.headline)
                    Text("These members coordinate the separate task workflow. Bot chats use the local Workshed-Agent session and its configured Agent tools.")
                        .font(.caption).foregroundStyle(.secondary)
                    ForEach(backend.crewDashboard?.agents ?? []) { agent in
                        HStack {
                            Toggle(isOn: Binding(
                                get: { backend.crewBotSelectedMemberIDs.contains(agent.id) },
                                set: { enabled in
                                    if enabled { backend.crewBotSelectedMemberIDs.insert(agent.id) }
                                    else {
                                        backend.crewBotSelectedMemberIDs.remove(agent.id)
                                        backend.crewBotOptionalMemberIDs.remove(agent.id)
                                    }
                                }
                            )) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(agent.name)
                                    Text(agent.status.capitalized).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .toggleStyle(.checkbox)
                            Spacer(minLength: 12)
                            if backend.crewBotSelectedMemberIDs.contains(agent.id) {
                                Toggle("Required", isOn: Binding(
                                    get: { !backend.crewBotOptionalMemberIDs.contains(agent.id) },
                                    set: { required in
                                        if required { backend.crewBotOptionalMemberIDs.remove(agent.id) }
                                        else { backend.crewBotOptionalMemberIDs.insert(agent.id) }
                                    }
                                ))
                                .toggleStyle(.checkbox)
                                .help("When enabled, this member must be online to start a task.")
                            }
                        }
                    }
                    Picker("Coordinator", selection: $backend.crewBotCoordinatorID) {
                        ForEach(backend.crewDashboard?.agents.filter { backend.crewBotSelectedMemberIDs.contains($0.id) } ?? []) { agent in
                            Text(agent.name).tag(agent.id)
                        }
                    }
                }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Workshed-Agent Builder").font(.headline)
                        HStack(spacing: 10) {
                            TextField("Describe this Bot's role or changes", text: $backend.crewBotBuilderPrompt, axis: .vertical)
                                .lineLimit(2...3)
                                .textFieldStyle(.roundedBorder)
                            Button("Draft") { Task { await backend.buildCrewBotDraft() } }
                                .disabled(backend.pageIsLoading || backend.crewBotBuilderPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                        Text("The Builder drafts profile text only. Review the role before saving.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if let error = backend.pageError { Text(error).font(.callout).foregroundStyle(.orange) }
            HStack {
                Spacer()
                Button("Cancel") { backend.isShowingBotComposer = false }
                Button("Save Bot") { Task { await backend.saveCrewBot() } }
                    .nativePrimaryActionButton()
                    .disabled(backend.pageIsLoading || backend.crewBotNameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || backend.crewBotInstructionsDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(22)
        .frame(width: 600, height: 660)
    }
}

private struct CrewTaskComposer: View {
    @ObservedObject var backend: BackendController

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("New Crew task").font(.title2.weight(.semibold))
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                Picker("Bot", selection: $backend.crewTaskBotID) {
                    ForEach(backend.crewDashboard?.bots ?? []) { bot in Text(bot.name).tag(bot.id) }
                }
                .pickerStyle(.menu)
                TextField("Task name", text: $backend.crewTaskTitleDraft)
                    .textFieldStyle(.roundedBorder)
                VStack(alignment: .leading, spacing: 7) {
                    Text("What should the Crew do?").font(.headline)
                    TextEditor(text: $backend.crewTaskPromptDraft)
                        .frame(height: 160)
                        .scrollContentBackground(.hidden)
                        .padding(6)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
                }
                }
            }
            Text("Multi-member tasks use text inference only. Bot chats are available from each Bot's page.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel") { backend.isShowingTaskComposer = false }
                Button("Queue task") { Task { await backend.createCrewTask() } }
                    .nativePrimaryActionButton()
                    .disabled(backend.pageIsLoading || backend.crewTaskBotID.isEmpty || backend.crewTaskPromptDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(22)
        .frame(width: 520, height: 480)
    }
}

private struct WorkshedNativeView: View {
    @ObservedObject var backend: BackendController

    private var selectedOrder: NativeRecord? {
        backend.workshedOrders.first { $0.id == backend.selectedWorkOrderID }
    }
    private var orderedBlocks: [NativeRecord] {
        let blocks = selectedOrder?.data["blocks"] as? [[String: Any]] ?? []
        return blocks
            .sorted { ($0["order"] as? Int ?? 0) < ($1["order"] as? Int ?? 0) }
            .map(NativeRecord.init)
    }
    private var editorBlocks: [NativeRecord] { backend.workOrderEditorBlocks }
    private var filteredBlockDefinitions: [[String: Any]] {
        let query = backend.workOrderEditorSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        return backend.workOrderEditorDefinitions.filter { definition in
            let category = definition["category"] as? String ?? "other"
            let typeID = definition["type_id"] as? String ?? ""
            let label = definition["label"] as? String ?? typeID
            let matchesCategory = backend.workOrderEditorCategory == "all"
                || category == backend.workOrderEditorCategory
            let matchesSearch = query.isEmpty
                || label.localizedCaseInsensitiveContains(query)
                || typeID.localizedCaseInsensitiveContains(query)
            return matchesCategory && matchesSearch
        }
    }
    private var blockCategories: [String] {
        Array(Set(backend.workOrderEditorDefinitions.compactMap { $0["category"] as? String })).sorted()
    }
    private var preflightErrors: [[String: Any]] {
        backend.workshedPreflight?["errors"] as? [[String: Any]] ?? []
    }
    private var requiredConsents: [String] {
        backend.workshedPreflight?["required_consents"] as? [String] ?? []
    }
    private var canStartRun: Bool {
        backend.workshedPreflight?["ok"] as? Bool == true &&
            requiredConsents.allSatisfy { backend.acceptedWorkOrderConsents.contains($0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            NativePageHeader(
                title: "Workshed",
                subtitle: "Build a workflow, review its run plan, and follow results.",
                symbol: "hammer",
                isLoading: backend.pageIsLoading,
                refresh: { Task { await backend.loadWorkshed() } },
                createTitle: "New work order",
                create: { backend.isShowingWorkOrderComposer = true },
                secondaryTitle: backend.isEditingWorkOrderInPage ? nil : "Add block",
                secondarySymbol: "plus",
                secondaryAction: backend.isEditingWorkOrderInPage ? nil : { beginEditingSelectedOrder() }
            )
            if let error = backend.pageError { NativeMessageBanner(text: error, isError: true) }
            if let notice = backend.pageNotice { NativeMessageBanner(text: notice, isError: false) }

            workspace
                .frame(maxHeight: .infinity)

            runFooter
        }
        .padding(24)
        .frame(maxWidth: 1480, maxHeight: .infinity, alignment: .topLeading)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .sheet(isPresented: $backend.isShowingWorkOrderComposer) {
            VStack(alignment: .leading, spacing: 18) {
                Text("New work order").font(.title2.weight(.semibold))
                Text("Create a saved SGLang work order, then add and configure blocks in the native editor.")
                    .font(.callout).foregroundStyle(.secondary)
                TextField("Work order name", text: $backend.workOrderNameDraft)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    Spacer()
                    Button("Cancel") { backend.isShowingWorkOrderComposer = false }
                    Button("Create") { Task { await backend.createWorkOrder() } }
                        .nativePrimaryActionButton()
                        .disabled(backend.pageIsLoading || backend.workOrderNameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(24)
            .frame(width: 460, height: 230)
        }
    }

    private var workflowDraftPanel: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 9) {
                Image(systemName: "sparkles")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 30, height: 30)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Generate from a description").font(.headline)
                    Text("Create an editable, ordered text workflow draft.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            HStack(alignment: .bottom, spacing: 10) {
                TextField("For example: summarize this text in three points, then translate it into English", text: $backend.workflowDraftDescription, axis: .vertical)
                    .lineLimit(2...3)
                    .textFieldStyle(.roundedBorder)
                    .disabled(backend.isGeneratingWorkflowDraft || backend.isRunningWorkflowDraft)
                Button {
                    Task { await backend.generateWorkflowDraft() }
                } label: {
                    if backend.isGeneratingWorkflowDraft {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Generate", systemImage: "wand.and.stars")
                    }
                }
                .nativePrimaryActionButton()
                .disabled(backend.isGeneratingWorkflowDraft || backend.isRunningWorkflowDraft || backend.workflowDraftDescription.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            Label("Uses only the model and SGLang server configured in Workshed. If unavailable, generation stops and shows an error; it never switches providers.", systemImage: "server.rack")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 9) {
                Menu {
                    if backend.savedWorkflowDrafts.isEmpty {
                        Text("No saved drafts")
                    } else {
                        ForEach(backend.savedWorkflowDrafts) { draft in
                            Button(draft.title) {
                                Task { await backend.openWorkflowDraft(draft.id) }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 8) {
                        Text(
                            backend.savedWorkflowDrafts.first(where: { $0.id == backend.selectedWorkflowDraftID })?.title
                                ?? (backend.savedWorkflowDrafts.isEmpty ? "No saved drafts" : "Open a saved draft…")
                        )
                        .lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption2)
                    }
                }
                .frame(maxWidth: 280, alignment: .leading)
                .disabled(backend.isRunningWorkflowDraft)
                .accessibilityIdentifier("workflow-draft-open-picker")

                Button {
                    Task { await backend.loadWorkflowDrafts() }
                } label: {
                    Image(systemName: backend.isLoadingWorkflowDrafts ? "hourglass" : "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .disabled(backend.isLoadingWorkflowDrafts || backend.isRunningWorkflowDraft)
                .help("Refresh saved drafts")

                Spacer(minLength: 8)
                if !backend.workflowDraftSteps.isEmpty {
                    Button {
                        Task { await backend.saveWorkflowDraft() }
                    } label: {
                        if backend.isSavingWorkflowDraft {
                            ProgressView().controlSize(.small)
                        } else {
                            Label(backend.workflowDraftID == nil ? "Save draft" : "Save changes", systemImage: "square.and.arrow.down")
                        }
                    }
                    .nativePrimaryActionButton()
                    .disabled(backend.isSavingWorkflowDraft || backend.isGeneratingWorkflowDraft || backend.isRunningWorkflowDraft)
                    .accessibilityIdentifier("workflow-draft-save")
                }
            }

            if let notice = backend.workflowDraftNotice {
                Label(notice, systemImage: "checkmark.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("workflow-draft-save-notice")
            }

            if let error = backend.workflowDraftError {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text(error).font(.callout).textSelection(.enabled)
                    Spacer(minLength: 8)
                    if error.localizedCaseInsensitiveContains("unavailable")
                        || error.localizedCaseInsensitiveContains("start a supported model") {
                        Button("Open Models") { backend.selectedPage = .models }
                            .buttonStyle(.bordered)
                    }
                }
                .padding(10)
                .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityIdentifier("workflow-draft-offline-error")
            }

            if !backend.workflowDraftSteps.isEmpty {
                Divider()
                HStack(spacing: 10) {
                    Text("Draft title").font(.subheadline.weight(.medium))
                    TextField("Workflow title", text: $backend.workflowDraftTitle)
                        .textFieldStyle(.roundedBorder)
                        .disabled(backend.isRunningWorkflowDraft)
                        .onChange(of: backend.workflowDraftTitle) { _, _ in backend.clearWorkflowRunResults() }
                        .accessibilityIdentifier("workflow-draft-title")
                }

                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(backend.workflowDraftSteps.indices, id: \.self) { index in
                            let step = backend.workflowDraftSteps[index]
                            HStack(alignment: .center, spacing: 12) {
                                Text(String(format: "%02d", index + 1))
                                    .font(.caption.monospacedDigit().weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 28, alignment: .leading)
                                Picker("Operation", selection: Binding(
                                    get: { backend.workflowDraftSteps[index].kind },
                                    set: { backend.setWorkflowDraftStepKind($0, at: index) }
                                )) {
                                    Text("Summarize").tag("summarize")
                                    Text("Extract key points").tag("extract_key_points")
                                    Text("Translate").tag("translate")
                                }
                                .labelsHidden()
                                .pickerStyle(.menu)
                                .frame(maxWidth: 220, alignment: .leading)

                                Spacer(minLength: 8)
                                if step.kind == "translate" {
                                    Picker("Language", selection: Binding(
                                        get: { backend.workflowDraftSteps[index].language },
                                        set: { backend.setWorkflowDraftStepLanguage($0, at: index) }
                                    )) {
                                        Text("English").tag("en")
                                        Text("简体中文").tag("zh-Hans")
                                        Text("繁體中文").tag("zh-Hant")
                                        Text("French").tag("fr")
                                        Text("German").tag("de")
                                        Text("Japanese").tag("ja")
                                        Text("Spanish").tag("es")
                                        Text("Korean").tag("ko")
                                    }
                                    .pickerStyle(.menu)
                                    .frame(maxWidth: 160, alignment: .trailing)
                                } else {
                                    Stepper("Points: \(step.limit)", value: Binding(
                                        get: { backend.workflowDraftSteps[index].limit },
                                        set: { backend.setWorkflowDraftStepLimit($0, at: index) }
                                    ), in: 1...8)
                                    .frame(maxWidth: 150, alignment: .trailing)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                }
                .frame(
                    minHeight: min(190, CGFloat(backend.workflowDraftSteps.count * 48)),
                    maxHeight: 190
                )
                .disabled(backend.isRunningWorkflowDraft)
                .accessibilityIdentifier("workflow-draft-ordered-steps")

                Text("Ordered text steps only. The current draft format has no explicit input/output bindings.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Label("Save and reopen never run the draft. Only the explicit Run button below sends text to SGLang.", systemImage: "eye")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Divider()
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Manual run").font(.subheadline.weight(.semibold))
                        Text("Runs the saved version, one text step at a time, using the configured SGLang model.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        Task { await backend.runWorkflowDraft() }
                    } label: {
                        if backend.isRunningWorkflowDraft {
                            ProgressView().controlSize(.small)
                        } else {
                            Label("Run saved draft", systemImage: "play.fill")
                        }
                    }
                    .nativePrimaryActionButton()
                    .disabled(
                        backend.workflowDraftID == nil
                            || backend.workflowRunInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            || backend.isRunningWorkflowDraft
                            || backend.isSavingWorkflowDraft
                    )
                    .accessibilityIdentifier("workflow-draft-run")
                }

                TextEditor(text: $backend.workflowRunInput)
                    .font(.body)
                    .frame(minHeight: 90, maxHeight: 150)
                    .padding(5)
                    .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                    }
                    .disabled(backend.isRunningWorkflowDraft)
                    .onChange(of: backend.workflowRunInput) { _, _ in backend.clearWorkflowRunResults() }
                    .accessibilityIdentifier("workflow-draft-run-input")

                if backend.workflowDraftID == nil {
                    Text("Save this draft before running it.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let error = backend.workflowRunError {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        Text(error).font(.callout).textSelection(.enabled)
                        Spacer(minLength: 8)
                        if error.localizedCaseInsensitiveContains("unavailable")
                            || error.localizedCaseInsensitiveContains("start it in Workshed") {
                            Button("Open Models") { backend.selectedPage = .models }
                                .buttonStyle(.bordered)
                        }
                    }
                    .padding(10)
                    .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .accessibilityIdentifier("workflow-draft-run-error")
                }

                if !backend.workflowRunResults.isEmpty {
                    VStack(alignment: .leading, spacing: 9) {
                        HStack {
                            Text("Run results").font(.subheadline.weight(.semibold))
                            Spacer()
                            Text(backend.workflowRunModel)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        ForEach(backend.workflowRunResults) { result in
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Step \(result.index) · \(result.kind.replacingOccurrences(of: "_", with: " ").capitalized)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Text(result.output)
                                    .font(.callout)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(10)
                            .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                    .accessibilityIdentifier("workflow-draft-run-results")
                }
            }
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .nativeGlassSurface()
        .accessibilityIdentifier("workflow-draft-panel")
    }

    @ViewBuilder
    private var workspace: some View {
        let panels = HStack(alignment: .top, spacing: 14) {
            workOrderCanvas
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .nativeGlassSurface()
            if backend.isEditingWorkOrderInPage {
                blockLibraryPanel
            } else {
                activityPanel
            }
        }
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: 14) {
                panels
            }
        } else {
            panels
        }
    }

    private var workOrderCanvas: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(backend.isEditingWorkOrderInPage
                         ? "Edit workflow"
                         : (selectedOrder?.name ?? "Work order"))
                        .font(.title3.weight(.semibold))
                        .lineLimit(1)
                    Text(canvasSubtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if !backend.isEditingWorkOrderInPage {
                    Picker("Work order", selection: Binding(
                        get: { backend.selectedWorkOrderID ?? "" },
                        set: { id in
                            guard let order = backend.workshedOrders.first(where: { $0.id == id }) else { return }
                            backend.selectWorkOrder(order)
                        }
                    )) {
                        Text("Choose work order").tag("")
                        ForEach(backend.workshedOrders) { order in
                            Text(order.name).tag(order.id)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(maxWidth: 230)
                    .disabled(backend.workshedOrders.isEmpty)
                    Button("Edit blocks", systemImage: "slider.horizontal.3") {
                        beginEditingSelectedOrder()
                    }
                    .buttonStyle(.bordered)
                    .disabled(selectedOrder == nil || backend.pageIsLoading)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 15)

            Divider().opacity(0.55)

            ScrollView {
                if backend.isEditingWorkOrderInPage {
                    workOrderEditorContent
                } else if let selectedOrder {
                    VStack(alignment: .leading, spacing: 18) {
                        HStack(spacing: 12) {
                            Image(systemName: "point.3.connected.trianglepath.dotted")
                                .font(.system(size: 18, weight: .medium))
                                .frame(width: 38, height: 38)
                                .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Workflow")
                                    .font(.headline)
                                let edges = selectedOrder.data["edges"] as? [[String: Any]] ?? []
                                Text("\(orderedBlocks.count) blocks · \(edges.count) connections")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Add or configure", systemImage: "plus") {
                                beginEditingSelectedOrder()
                            }
                            .buttonStyle(.bordered)
                        }

                        if orderedBlocks.isEmpty {
                            ContentUnavailableView(
                                "No workflow blocks",
                                systemImage: "point.3.connected.trianglepath.dotted",
                                description: Text("Add blocks to define what this work order will run.")
                            )
                            .frame(maxWidth: .infinity, minHeight: 210)
                        } else {
                            VStack(spacing: 0) {
                                ForEach(Array(orderedBlocks.indices), id: \.self) { index in
                                    let block = orderedBlocks[index]
                                    let typeID = block.data["type_id"] as? String ?? "block"
                                    let definitions = backend.workshedCapabilities["blocks"] as? [[String: Any]] ?? []
                                    let definition = definitions.first { $0["type_id"] as? String == typeID }
                                    let label = definition?["label"] as? String
                                        ?? typeID.replacingOccurrences(of: "_", with: " ").capitalized
                                    let params = block.data["params"] as? [String: Any] ?? [:]
                                    WorkOrderFlowNode(
                                        step: index + 1,
                                        label: label,
                                        typeID: typeID,
                                        lane: block.data["lane"] as? String ?? "improve",
                                        parameterCount: params.count,
                                        isLast: index == orderedBlocks.count - 1
                                    )
                                }
                            }
                        }

                        if let preflight = backend.workshedPreflight {
                            WorkOrderPreflightCard(
                                preflight: preflight,
                                errors: preflightErrors,
                                requiredConsents: requiredConsents,
                                accepted: $backend.acceptedWorkOrderConsents
                            )
                        }
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                } else if backend.workshedOrders.isEmpty {
                    ContentUnavailableView(
                        "No work orders yet",
                        systemImage: "hammer",
                        description: Text("Create a work order, then add workflow blocks here.")
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ContentUnavailableView(
                        "Choose a work order",
                        systemImage: "square.stack.3d.up",
                        description: Text("Select a saved work order from the menu above.")
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var canvasSubtitle: String {
        if backend.isEditingWorkOrderInPage {
            return "Add blocks and configure their settings in this workspace."
        }
        guard let selectedOrder else { return "Choose or create a work order to begin." }
        return "Revision \(selectedOrder.data["revision"] as? Int ?? 1) · \(orderedBlocks.count) workflow blocks"
    }

    private var workOrderEditorContent: some View {
        let draft = backend.workOrderEditorOrder ?? [:]
        return VStack(alignment: .leading, spacing: 17) {
            HStack(alignment: .firstTextBaseline) {
                Text("Work order name").font(.headline)
                Spacer()
                Text("Revision \(draft["revision"] as? Int ?? 1)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            TextField("Name", text: Binding(
                get: { backend.workOrderEditorOrder?["name"] as? String ?? "" },
                set: { backend.setWorkOrderName($0) }
            ))
            .textFieldStyle(.roundedBorder)

            VStack(alignment: .leading, spacing: 9) {
                Label("Generate steps into this Workflow Order", systemImage: "sparkles")
                    .font(.headline)
                Text("Describe the task in one sentence. The checked MLX flow is added here as editable steps; generation and Save never run it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    TextField(
                        "把这个模型量化到更小",
                        text: $backend.quantizationWorkflowDescription
                    )
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("quantization-workflow-description")
                    Button {
                        if backend.quantizationWorkflowHasEditableSteps {
                            backend.isShowingQuantizationReplacementConfirmation = true
                        } else {
                            Task { await backend.generateQuantizationWorkflowFromDescription() }
                        }
                    } label: {
                        if backend.isGeneratingQuantizationWorkflow {
                            ProgressView().controlSize(.small)
                        } else {
                            Label("Generate", systemImage: "sparkles")
                        }
                    }
                    .nativePrimaryActionButton()
                    .disabled(
                        backend.isGeneratingQuantizationWorkflow
                            || backend.quantizationWorkflowDescription.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    )
                    .accessibilityIdentifier("quantization-workflow-generate")
                }
                Text("Generation fills this Workflow Order. If editable steps already exist, you will confirm before they are replaced. Nothing is saved or run until you choose Save or Run.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let notice = backend.quantizationWorkflowNotice {
                    Label(notice, systemImage: "checkmark.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("quantization-workflow-notice")
                }
                if let error = backend.quantizationWorkflowError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .textSelection(.enabled)
                        .accessibilityIdentifier("quantization-workflow-error")
                }
            }
            .padding(13)
            .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color.primary.opacity(0.07), lineWidth: 1)
            }
            .confirmationDialog(
                "Replace the editable steps in this Workflow Order?",
                isPresented: $backend.isShowingQuantizationReplacementConfirmation,
                titleVisibility: .visible
            ) {
                Button("Generate and replace steps", role: .destructive) {
                    Task { await backend.generateQuantizationWorkflowFromDescription() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("After the generated workflow is validated, it will replace the existing editable steps. Locked input blocks remain. Nothing will be saved or run.")
            }

            Divider()

            HStack {
                Text("Workflow blocks").font(.headline)
                Spacer()
                Text("\(editorBlocks.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            if editorBlocks.isEmpty {
                ContentUnavailableView(
                    "Start with a block",
                    systemImage: "square.grid.2x2",
                    description: Text("Choose a block from the library on the right.")
                )
                .frame(maxWidth: .infinity, minHeight: 160)
            } else {
                ForEach(editorBlocks) { block in
                    VStack(alignment: .leading, spacing: 7) {
                        WorkOrderBlockEditorCard(backend: backend, block: block)
                        if let message = editorStepValidationMessage(for: block) {
                            Label(message, systemImage: "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundStyle(.orange)
                                .padding(.leading, 8)
                                .accessibilityIdentifier("work-order-step-validation-\(block.id)")
                        }
                    }
                }
            }
            Text("Missing model or required settings are shown on the step that needs attention. Run performs the preflight check and starts only when the plan is valid; Save only saves.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var activityPanel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Recent runs").font(.headline)
                        Spacer()
                        Text("\(backend.workshedRuns.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    if backend.workshedRuns.isEmpty {
                        Text("Runs will appear here after a work order starts.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
                    } else {
                        ForEach(backend.workshedRuns.prefix(6)) { run in
                            RunSummaryCard(run: run)
                        }
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Artifacts").font(.headline)
                        Spacer()
                        Text("\(backend.workshedArtifacts.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    if backend.workshedArtifacts.isEmpty {
                        Text("Outputs from completed runs will appear here.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
                    } else {
                        ForEach(backend.workshedArtifacts.prefix(8)) { artifact in
                            ArtifactSummaryCard(artifact: artifact)
                        }
                    }
                }
            }
            .padding(17)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .frame(maxHeight: .infinity)
        .frame(width: 310)
        .nativeGlassSurface()
    }

    private var blockLibraryPanel: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .firstTextBaseline) {
                Text("Add block").font(.headline)
                Spacer()
                Text("\(filteredBlockDefinitions.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            TextField("Search blocks", text: $backend.workOrderEditorSearch)
                .textFieldStyle(.roundedBorder)

            Picker("Category", selection: $backend.workOrderEditorCategory) {
                Text("All categories").tag("all")
                ForEach(blockCategories, id: \.self) { category in
                    Text(category.replacingOccurrences(of: "_", with: " ").capitalized)
                        .tag(category)
                }
            }
            .pickerStyle(.menu)
            .frame(maxWidth: .infinity, alignment: .leading)

            Divider()

            ScrollView {
                VStack(spacing: 0) {
                    if filteredBlockDefinitions.isEmpty {
                        Text("No blocks match this search.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 90, alignment: .leading)
                    } else {
                        ForEach(Array(filteredBlockDefinitions.indices), id: \.self) { index in
                            let definition = filteredBlockDefinitions[index]
                            let typeID = definition["type_id"] as? String ?? "block"
                            let label = definition["label"] as? String
                                ?? typeID.replacingOccurrences(of: "_", with: " ").capitalized
                            let category = (definition["category"] as? String ?? "other")
                                .replacingOccurrences(of: "_", with: " ").capitalized
                            Button {
                                backend.workOrderEditorNewBlockType = typeID
                                backend.addWorkOrderBlock()
                            } label: {
                                HStack(alignment: .top, spacing: 10) {
                                    Image(systemName: "plus.circle")
                                        .font(.callout)
                                        .foregroundStyle(.primary)
                                        .padding(.top, 2)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(label).font(.callout.weight(.medium))
                                        Text("\(typeID) · \(category)")
                                            .font(.caption.monospaced())
                                            .foregroundStyle(.secondary)
                                            .lineLimit(2)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .padding(.vertical, 10)
                            if index < filteredBlockDefinitions.count - 1 {
                                Divider().opacity(0.45)
                            }
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(maxHeight: .infinity)
        .frame(width: 310)
        .nativeGlassSurface()
    }

    @ViewBuilder
    private var runFooter: some View {
        if backend.isEditingWorkOrderInPage {
            editorFooter
        } else {
            runFooterContent
        }
    }

    private var runFooterContent: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(footerStatus)
                    .font(.callout.weight(.medium))
                Text(footerDetail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 12)
            Button(action: performPrimaryAction) {
                Label(footerActionTitle, systemImage: footerActionSymbol)
            }
            .nativePrimaryActionButton()
            .disabled(selectedOrder == nil || backend.pageIsLoading || requiresConsentAcceptance)
        }
        .padding(.top, 12)
        .overlay(alignment: .top) { Divider() }
    }

    private var editorFooter: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Editing work order")
                    .font(.callout.weight(.medium))
                Text("Changes are saved to this work order when you choose Save.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            Button("Cancel", role: .cancel) {
                backend.cancelWorkOrderEditor()
            }
            .disabled(backend.pageIsLoading)
            Button("Run", systemImage: "play.fill") {
                Task { await backend.runWorkOrderEditor() }
            }
            .nativePrimaryActionButton()
            .disabled(
                backend.pageIsLoading
                    || !editorBlocks.isEmpty && editorBlocks.contains { editorStepValidationMessage(for: $0) != nil }
            )
            .accessibilityIdentifier("work-order-run")
            Button("Save work order", systemImage: "checkmark") {
                Task { await backend.saveWorkOrderEditor() }
            }
            .buttonStyle(.bordered)
            .disabled(backend.pageIsLoading || editorBlocks.isEmpty)
        }
        .padding(.top, 12)
        .overlay(alignment: .top) { Divider() }
    }

    private func beginEditingSelectedOrder() {
        guard !backend.isEditingWorkOrderInPage,
              !backend.pageIsLoading,
              let selectedOrder else { return }
        backend.openWorkOrderEditor(selectedOrder)
    }

    private func editorStepValidationMessage(for block: NativeRecord) -> String? {
        let blockID = block.data["id"] as? String ?? block.id
        if let remoteIssue = preflightErrors.first(where: { ($0["block_id"] as? String) == blockID }),
           let message = remoteIssue["message"] as? String {
            return message
        }
        let typeID = block.data["type_id"] as? String ?? ""
        let quantizationFlow = editorBlocks.contains { ($0.data["type_id"] as? String) == "quantize_mlx" }
        let params = block.data["params"] as? [String: Any] ?? [:]
        switch typeID {
        case "load_model" where quantizationFlow:
            let sourceKind = params["source_kind"] as? String ?? ""
            let reference = params["ref"] as? String ?? ""
            if reference.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return "Choose a downloaded local model for this step."
            }
            if sourceKind != "local" {
                return "MLX quantization requires a local model snapshot."
            }
        case "quantize_mlx":
            if params["bits"] as? Int == nil || params["group_size"] as? Int == nil
                || (params["mode"] as? String)?.isEmpty != false {
                return "Set bits, group size, and quantization mode for this step."
            }
            if (params["output_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false {
                return "Set a safe output name for the new model copy."
            }
        case "mlx_smoke_test":
            if (params["prompt"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false {
                return "Enter a short prompt to load and verify the quantized model."
            }
            if params["max_new_tokens"] as? Int == nil {
                return "Set the maximum number of test tokens."
            }
        default:
            break
        }
        return nil
    }

    private var footerStatus: String {
        guard let preflight = backend.workshedPreflight else {
            return selectedOrder == nil ? "Ready" : "Work order selected"
        }
        return preflight["ok"] as? Bool == true ? "Run plan ready" : "Run plan needs attention"
    }

    private var footerDetail: String {
        guard backend.workshedPreflight != nil else {
            return selectedOrder == nil ? "Create or select a work order to continue." : "Review the workflow before starting a run."
        }
        if backend.workshedPreflight?["ok"] as? Bool == true {
            return requiredConsents.isEmpty ? "Preflight passed. Start the run when ready." : "Accept the required items in the workflow panel to continue."
        }
        return "Fix the listed items, then run preflight again."
    }

    private var footerActionTitle: String {
        guard let preflight = backend.workshedPreflight else { return "Review run plan" }
        if preflight["ok"] as? Bool == true {
            return canStartRun ? "Start run" : "Complete consent"
        }
        return "Run preflight again"
    }

    private var footerActionSymbol: String {
        canStartRun ? "play.fill" : "checklist"
    }

    private var requiresConsentAcceptance: Bool {
        backend.workshedPreflight?["ok"] as? Bool == true && !canStartRun
    }

    private func performPrimaryAction() {
        guard let selectedOrder else { return }
        Task {
            if canStartRun {
                await backend.startWorkOrder()
            } else {
                await backend.preflightWorkOrder(selectedOrder)
            }
        }
    }
}

private struct WorkOrderFlowNode: View {
    let step: Int
    let label: String
    let typeID: String
    let lane: String
    let parameterCount: Int
    let isLast: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                Circle()
                    .fill(Color.primary.opacity(0.075))
                    .overlay(Circle().strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
                    .overlay(Text("\(step)").font(.caption2.weight(.semibold)))
                    .frame(width: 25, height: 25)
                if !isLast {
                    Rectangle()
                        .fill(Color.primary.opacity(0.13))
                        .frame(width: 1, height: 45)
                }
            }
            .frame(width: 25)

            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(label).font(.callout.weight(.semibold))
                        Text(typeID).font(.caption.monospaced()).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Text(lane.capitalized)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(Color.primary.opacity(0.055), in: Capsule())
                }
                Label(
                    parameterCount == 1 ? "1 parameter" : "\(parameterCount) parameters",
                    systemImage: "slider.horizontal.3"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.055), lineWidth: 0.8)
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct WorkOrderBlockEditorCard: View {
    @ObservedObject var backend: BackendController
    let block: NativeRecord

    private var typeID: String { block.data["type_id"] as? String ?? "block" }
    private var definition: [String: Any] {
        backend.workOrderEditorDefinitions.first { $0["type_id"] as? String == typeID } ?? [:]
    }
    private var params: [String: Any] { block.data["params"] as? [String: Any] ?? [:] }
    private var properties: [String: Any] {
        let schema = definition["param_schema"] as? [String: Any] ?? [:]
        return schema["properties"] as? [String: Any] ?? [:]
    }
    private var lanes: [String] { definition["allowed_lanes"] as? [String] ?? [block.data["lane"] as? String ?? "improve"] }
    private var isLocked: Bool { block.data["locked"] as? Bool == true }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: isLocked ? "lock.fill" : "square.grid.2x2")
                    .foregroundStyle(.tint).frame(width: 24)
                VStack(alignment: .leading, spacing: 3) {
                    Text(definition["label"] as? String ?? typeID.replacingOccurrences(of: "_", with: " ").capitalized)
                        .font(.headline)
                    Text(typeID).font(.caption.monospaced()).foregroundStyle(.secondary)
                }
                Spacer()
                Picker("Lane", selection: Binding(
                    get: { block.data["lane"] as? String ?? lanes.first ?? "improve" },
                    set: { backend.setWorkOrderBlockLane(block.id, lane: $0) }
                )) {
                    ForEach(lanes, id: \.self) { lane in Text(lane.capitalized).tag(lane) }
                }
                .frame(width: 150)
                if !isLocked {
                    Button(role: .destructive) { backend.removeWorkOrderBlock(block.id) } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.bordered)
                    .help("Remove block")
                }
            }
            if properties.isEmpty {
                Text("This block has no editable parameters.").font(.callout).foregroundStyle(.secondary)
            } else {
                VStack(spacing: 10) {
                    ForEach(properties.keys.sorted(), id: \.self) { key in
                        let schema = properties[key] as? [String: Any] ?? [:]
                        WorkOrderParameterControl(
                            label: schema["title"] as? String ?? key.replacingOccurrences(of: "_", with: " ").capitalized,
                            schema: schema,
                            value: params[key] ?? NSNull(),
                            changed: { backend.setWorkOrderBlockParameter(block.id, key: key, value: $0) }
                        )
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.055), lineWidth: 0.8)
        )
    }
}

private struct WorkOrderParameterControl: View {
    let label: String
    let schema: [String: Any]
    let value: Any
    let changed: (Any) -> Void

    private var kind: String {
        if let type = schema["type"] as? String { return type }
        if let types = schema["type"] as? [String] { return types.first(where: { $0 != "null" }) ?? "string" }
        return "string"
    }

    private var textValue: String {
        if value is NSNull { return "" }
        if let string = value as? String { return string }
        if let strings = value as? [String] { return strings.joined(separator: ", ") }
        return String(describing: value)
    }

    var body: some View {
        if let options = schema["enum"] as? [String] {
            Picker(label, selection: Binding(
                get: { value as? String ?? options.first ?? "" },
                set: { changed($0) }
            )) {
                ForEach(options, id: \.self) { option in Text(option.capitalized).tag(option) }
            }
        } else if kind == "boolean" {
            Toggle(label, isOn: Binding(
                get: { value as? Bool ?? false },
                set: { changed($0) }
            ))
        } else {
            TextField(label, text: Binding(
                get: { textValue },
                set: { raw in
                    switch kind {
                    case "integer":
                        if let parsed = Int(raw) { changed(parsed) } else { changed(raw) }
                    case "number":
                        if let parsed = Double(raw) { changed(parsed) } else { changed(raw) }
                    case "array": changed(raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) })
                    default: changed(raw)
                    }
                }
            ))
            .textFieldStyle(.roundedBorder)
        }
    }
}

private struct WorkOrderPreflightCard: View {
    let preflight: [String: Any]
    let errors: [[String: Any]]
    let requiredConsents: [String]
    @Binding var accepted: Set<String>

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text("Run plan review").font(.headline)
            if errors.isEmpty {
                Label("Preflight passed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                Label("Resolve these items in the block editor", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                ForEach(Array(errors.enumerated()), id: \.offset) { _, error in
                    Text("• \(error["message"] as? String ?? "Unknown preflight issue")")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            let steps = preflight["steps"] as? [[String: Any]] ?? preflight["normalized_steps"] as? [[String: Any]] ?? []
            if !steps.isEmpty {
                Text("\(steps.count) planned steps").font(.callout.weight(.medium))
            }
            if !requiredConsents.isEmpty {
                Divider()
                Text("Required before starting").font(.subheadline.weight(.semibold))
                ForEach(requiredConsents, id: \.self) { consent in
                    Toggle(isOn: Binding(
                        get: { accepted.contains(consent) },
                        set: { enabled in
                            if enabled { accepted.insert(consent) }
                            else { accepted.remove(consent) }
                        }
                    )) {
                        Text(consentLabel(consent)).font(.callout)
                    }
                }
            }
            Text("Preflight expires after 15 minutes.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(17)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.055), lineWidth: 0.8)
        )
    }

    private func consentLabel(_ consent: String) -> String {
        switch consent {
        case "toolchain_install": "Allow installation of required toolchains"
        case "trust_remote_code": "Allow this work order to run trusted model code"
        default: consent.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }
}

private struct RunSummaryCard: View {
    let run: NativeRecord

    private var quantizationResult: [String: Any]? {
        let steps = run.data["steps"] as? [[String: Any]] ?? []
        guard let step = steps.first(where: { $0["type_id"] as? String == "quantize_mlx" }) else { return nil }
        return step["result"] as? [String: Any]
    }

    private var inferenceOutput: String? {
        let steps = run.data["steps"] as? [[String: Any]] ?? []
        guard let step = steps.first(where: { $0["type_id"] as? String == "mlx_smoke_test" }),
              let result = step["result"] as? [String: Any],
              let output = result["output"] as? String,
              !output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return output
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(run.name).font(.callout.weight(.medium)).lineLimit(1)
                Spacer(minLength: 6)
                Text(run.state.capitalized).font(.caption).foregroundStyle(run.state == "completed" ? Color.green : Color.secondary)
            }
            Text(run.data["run_id"] as? String ?? run.id).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            if let result = quantizationResult,
               let sourceBytes = (result["source_bytes"] as? NSNumber)?.int64Value,
               let outputBytes = (result["output_bytes"] as? NSNumber)?.int64Value,
               let reduction = result["reduction_percent"] as? Double {
                Text("\(ByteCountFormatter.string(fromByteCount: sourceBytes, countStyle: .file)) → \(ByteCountFormatter.string(fromByteCount: outputBytes, countStyle: .file)) · \(reduction, specifier: "%.1f")% smaller")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("quantization-size-comparison")
            }
            if let inferenceOutput {
                Text("MLX check: \(inferenceOutput)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .lineLimit(3)
                    .accessibilityIdentifier("quantization-inference-result")
            }
        }
        .padding(.vertical, 5)
    }
}

private struct ArtifactSummaryCard: View {
    let artifact: NativeRecord

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "doc.text").foregroundStyle(.primary)
            VStack(alignment: .leading, spacing: 3) {
                Text(artifact.name).font(.callout.weight(.medium)).lineLimit(1)
                Text(artifact.data["kind"] as? String ?? artifact.data["path"] as? String ?? "Workshed artifact")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 5)
    }
}

private struct RuntimeNativeView: View {
    @ObservedObject var backend: BackendController

    private var runtime: [String: Any] { backend.runtimeSnapshot["runtime"] as? [String: Any] ?? [:] }
    private var config: [String: Any] { runtime["runtime_config"] as? [String: Any] ?? [:] }
    private var performance: [String: Any] { backend.runtimeSnapshot["performance"] as? [String: Any] ?? [:] }
    private var agent: [String: Any] { backend.runtimeSnapshot["agent"] as? [String: Any] ?? [:] }
    private var serverMode: [String: Any] { backend.runtimeSnapshot["server_mode"] as? [String: Any] ?? [:] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                NativePageHeader(
                    title: "Runtime & Agent",
                    subtitle: "Monitor the local SGLang runtime, host resources, and Workshed-Agent services.",
                    symbol: "slider.horizontal.3",
                    isLoading: backend.pageIsLoading,
                    refresh: { Task { await backend.loadRuntime() } },
                    createTitle: nil,
                    create: nil
                )
                if let error = backend.pageError { NativeMessageBanner(text: error, isError: true) }
                HStack(spacing: 14) {
                    RuntimeMetric(
                        title: "SGLang",
                        value: runtime["running"] as? Bool == true ? "Running" : "Stopped",
                        detail: runtime["active_model"] as? String ?? "No active model",
                        symbol: "server.rack"
                    )
                    RuntimeMetric(
                        title: "CPU",
                        value: percent(performance["cpu_utilization_percent"]),
                        detail: "\(performance["logical_cpu_count"] as? Int ?? 0) logical cores",
                        symbol: "cpu"
                    )
                    RuntimeMetric(
                        title: "Unified memory",
                        value: "\(number(performance["unified_memory_used_gb"])) / \(number(performance["unified_memory_total_gb"])) GB",
                        detail: "\(percent(performance["unified_memory_percent"])) in use",
                        symbol: "memorychip"
                    )
                    RuntimeMetric(
                        title: "GPU memory",
                        value: percent(performance["gpu_memory_percent"]),
                        detail: "\(number(performance["gpu_memory_used_gb"])) GB SGLang Metal memory",
                        symbol: "memorychip"
                    )
                }
                HStack(alignment: .top, spacing: 18) {
                    VStack(alignment: .leading, spacing: 15) {
                        Text("Runtime settings").font(.title2.weight(.semibold))
                        NativeGlassSurfacePlaceholder {
                            VStack(alignment: .leading, spacing: 13) {
                                RuntimeValueRow(title: "Active model", value: runtime["active_model"] as? String ?? "None selected")
                                RuntimeValueRow(title: "Server address", value: runtime["active_server_url"] as? String ?? backend.serverBase.absoluteString)
                                RuntimeValueRow(title: "Inference engine", value: "SGLang")
                                Divider()
                                ForEach([
                                    ("continuous_batching", "Continuous batching"),
                                    ("use_paged_cache", "Paged KV cache"),
                                    ("kv_cache_quantization", "KV cache quantization"),
                                    ("enable_mtp", "Multi-token prediction"),
                                ], id: \.0) { key, title in
                                    RuntimeValueRow(title: title, value: config[key].map { String(describing: $0) } ?? "Default")
                                }
                            }
                        }
                        NativeGlassSurfacePlaceholder {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    Text("Workshed-Agent").font(.headline)
                                    Spacer()
                                    Label("\(agent["skill_count"] as? Int ?? 0) skills", systemImage: "sparkles")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                RuntimeValueRow(title: "Memories", value: "\(agent["memory_count"] as? Int ?? 0)")
                                RuntimeValueRow(title: "Scheduled jobs", value: "\(agent["scheduled_jobs"] as? Int ?? 0)")
                                RuntimeValueRow(title: "MCP connections", value: mcpStatusSummary(agent["mcp_servers"]))
                                Text("Agent tools keep their separate permissions and session controls.")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)

                    VStack(alignment: .leading, spacing: 15) {
                        Text("Connection").font(.title2.weight(.semibold))
                        NativeGlassSurfacePlaceholder {
                            VStack(alignment: .leading, spacing: 12) {
                                RuntimeValueRow(
                                    title: "Local server",
                                    value: serverMode["enabled"] as? Bool == true ? "Enabled" : "Disabled"
                                )
                                RuntimeValueRow(title: "Platform", value: "macOS · Apple Silicon")
                                Text("Model and connection controls are available from the Models and Server pages.")
                                    .font(.callout).foregroundStyle(.secondary)
                            }
                        }
                        if let error = performance["error"] as? String {
                            NativeMessageBanner(text: error, isError: true)
                        }
                    }
                    .frame(maxWidth: 360, alignment: .topLeading)
                }
            }
            .padding(28)
            .frame(maxWidth: 1380, alignment: .topLeading)
            .frame(maxWidth: .infinity, alignment: .top)
        }
    }

    private func percent(_ value: Any?) -> String {
        guard let value = value as? NSNumber else { return "—" }
        return "\(value.stringValue)%"
    }

    private func number(_ value: Any?) -> String {
        guard let value = value as? NSNumber else { return "—" }
        return value.stringValue
    }

    private func mcpStatusSummary(_ value: Any?) -> String {
        if let items = value as? [[String: Any]] { return "\(items.count) configured" }
        if let items = value as? [String: Any] { return "\(items.count) configured" }
        return "0 configured"
    }
}

private struct RuntimeMetric: View {
    let title: String
    let value: String
    let detail: String
    let symbol: String

    var body: some View {
        HStack(spacing: 13) {
            Image(systemName: symbol).font(.title3).foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                LiveMetricValue(value: value, font: .title3.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .nativeGlassSurface()
    }
}

private struct LiveMetricValue: View {
    let value: String
    let font: Font

    var body: some View {
        Text(value)
            .font(font)
            .lineLimit(1)
            .minimumScaleFactor(0.78)
            .contentTransition(.numericText())
            .animation(.spring(response: 0.32, dampingFraction: 0.62), value: value)
    }
}

private struct RuntimeValueRow: View {
    let title: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text(title).foregroundStyle(.secondary)
            Spacer(minLength: 10)
            Text(value).multilineTextAlignment(.trailing).textSelection(.enabled)
        }
        .font(.callout)
    }
}

private enum TerminalConsoleMode: String, CaseIterable, Identifiable {
    case sglang = "SGLang Live"
    case shell = "Local Shell"

    var id: String { rawValue }
}

private struct TerminalConsoleGlassSurface: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        Group {
            if #available(macOS 26.0, *) {
                content
                    .background(Color.white.opacity(0.94), in: shape)
                    .glassEffect(.regular.tint(.white).interactive(), in: shape)
            } else {
                content.background(Color.white.opacity(0.92), in: shape)
            }
        }
        .overlay {
            shape.strokeBorder(Color.black.opacity(0.08), lineWidth: 1)
        }
    }
}

private struct TerminalNativeView: View {
    @ObservedObject var backend: BackendController

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            NativePageHeader(
                title: "Terminal",
                subtitle: "Monitor live SGLang output or use the local Workshed shell.",
                symbol: "terminal",
                isLoading: backend.pageIsLoading,
                refresh: { Task { await backend.loadTerminal() } },
                createTitle: nil,
                create: nil
            )

            HStack(spacing: 14) {
                Picker("Console", selection: $backend.terminalConsoleMode) {
                    ForEach(TerminalConsoleMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 300)

                Spacer(minLength: 12)

                if backend.terminalConsoleMode == .sglang {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(backend.sglangTerminalIsRunning ? Color.green : Color.secondary)
                            .frame(width: 8, height: 8)
                        Text(backend.sglangTerminalIsRunning ? "Live" : "Stopped")
                            .font(.callout.weight(.medium))
                        if !backend.sglangTerminalModel.isEmpty {
                            Text(backend.sglangTerminalModel)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
            }

            if backend.terminalConsoleMode == .sglang {
                sglangConsole
            } else {
                shellConsole
            }
        }
        .padding(30)
        .frame(maxWidth: 1380, alignment: .topLeading)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .task {
            while !Task.isCancelled {
                await backend.refreshSGLangTerminal()
                try? await Task.sleep(for: .milliseconds(750))
            }
        }
    }

    private var sglangConsole: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 5) {
                    if backend.sglangTerminalLines.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            if let error = backend.sglangTerminalError {
                                Text("Could not read SGLang output: \(error)")
                                    .foregroundStyle(Color.black)
                            } else if backend.sglangTerminalIsRunning {
                                Text("Waiting for SGLang output…")
                                    .foregroundStyle(Color.black.opacity(0.9))
                            } else {
                                Text("SGLang is stopped.")
                                    .foregroundStyle(Color.black.opacity(0.9))
                                Text("Start a model from the Server page to see startup and runtime logs here.")
                                    .foregroundStyle(Color.black.opacity(0.62))
                            }
                        }
                        .font(.system(.body, design: .monospaced))
                        .frame(maxWidth: .infinity, minHeight: 110, alignment: .topLeading)
                    }

                    ForEach(Array(backend.sglangTerminalLines.enumerated()), id: \.offset) { index, line in
                        Text(line.isEmpty ? " " : line)
                            .font(.system(.body, design: .monospaced))
                            .foregroundStyle(Color.black.opacity(0.9))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id(index)
                    }
                }
                .padding(18)
            }
            .onChange(of: backend.sglangTerminalLines.last) { _, _ in
                let lastIndex = backend.sglangTerminalLines.count - 1
                if lastIndex >= 0 { proxy.scrollTo(lastIndex, anchor: .bottom) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(TerminalConsoleGlassSurface())
    }

    private var shellConsole: some View {
        let console = VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text("$")
                    .font(.system(.body, design: .monospaced).weight(.semibold))
                    .foregroundStyle(Color.black.opacity(0.72))
                TextField("Enter a command", text: $backend.terminalCommandDraft, axis: .vertical)
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(Color.black)
                    .tint(.black)
                    .lineLimit(1...4)
                    .textFieldStyle(.plain)
                    .onSubmit { Task { await backend.sendTerminalCommand() } }
                Button("Run") { Task { await backend.sendTerminalCommand() } }
                    .buttonStyle(.bordered)
                    .tint(.black)
                    .keyboardShortcut(.return, modifiers: [.command])
                    .disabled(backend.pageIsLoading || backend.terminalCommandDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 5) {
                        if backend.terminalLines.isEmpty {
                            Text("Workshed shell is ready. Enter a command above.")
                                .foregroundStyle(Color.black.opacity(0.56))
                                .font(.system(.body, design: .monospaced))
                        }
                        ForEach(Array(backend.terminalLines.enumerated()), id: \.offset) { index, line in
                            Text(line.isEmpty ? " " : line)
                                .font(.system(.body, design: .monospaced))
                                .foregroundStyle(Color.black.opacity(0.9))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(index)
                        }
                    }
                    .padding(18)
                }
                .onChange(of: backend.terminalLines.last) { _, _ in
                    let lastIndex = backend.terminalLines.count - 1
                    if lastIndex >= 0 { proxy.scrollTo(lastIndex, anchor: .bottom) }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)

        return console.modifier(TerminalConsoleGlassSurface())
    }
}

private struct BackendStatusBadge: View {
    let isReady: Bool
    let message: String

    var body: some View {
        StatusContents(isReady: isReady, message: message)
        .help("Local manager: \(message). SGLang inference readiness is shown separately on Models.")
    }
}

private struct StatusContents: View {
    let isReady: Bool
    let message: String

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(isReady ? Color.green : Color.orange)
                .frame(width: 7, height: 7)
            Text(isReady ? "Manager ready" : "Manager starting")
                .font(.callout.weight(.medium))
        }
        .accessibilityLabel(message)
    }
}

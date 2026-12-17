import CADAssistantTools
import CADModel
import CADModelKernel
import SwiftUI
import SwiftUIAssistant

@MainActor
struct ContentView: View {
    let document: CADModelDocument
    @Environment(APIKeyStore.self) private var apiKeys
    @SceneStorage("inspectorShown") private var inspectorShown = true
    @SceneStorage("inspectorTab") private var inspectorTab = InspectorTab.assistant
    @State private var framingRequest = 0
    @Environment(\.undoManager) private var undoManager
    @State private var session: CADSession
    @State private var driver: JointDriver
    @State private var selection: UUID?
    @State private var assistant: Assistant?
    @State private var refusal: String?
    /// The content the user chose; nil follows the document.
    @State private var chosenContent: ViewportContent?
    @State private var isExporting = false
    @State private var importFailure: String?

    init(document: CADModelDocument) {
        self.document = document
        let session = CADSession.forApp(document: document.model)
        session.exportDirectory = CADSession.assistantDirectory
        session.importDirectory = CADSession.assistantDirectory
        _session = State(wrappedValue: session)
        _driver = State(wrappedValue: JointDriver { [session] document in try await session.preview(document) })
    }

    var body: some View {
        NavigationSplitView {
            FeatureOutlineView(
                model: document.model,
                result: session.result,
                selection: $selection,
                setSuppressed: setSuppressed,
                delete: delete
            )
            .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 300)
        } detail: {
            Viewport3DView(
                result: driver.preview ?? session.result, content: viewportContent, framingRequest: framingRequest)
                .overlay(alignment: .top) {
                    if !document.model.instances.isEmpty {
                        Picker("Show", selection: viewportContentBinding) {
                            ForEach(ViewportContent.allCases) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .fixedSize()
                        .padding()
                    }
                }
                .overlay(alignment: .bottom) {
                    ModelStatisticsView(result: driver.preview ?? session.result, content: viewportContent)
                        .padding()
                }
        }
        .inspector(isPresented: $inspectorShown) {
            InspectorView(
                instance: selection.flatMap { id in document.model.instances.first { $0.id == id } },
                joint: selection.flatMap { id in document.model.joints.first { $0.id == id } },
                jointResult: selection.flatMap { session.result?.assembly?.joint(id: $0) },
                model: document.model,
                instanceResult: selection.flatMap { session.result?.assembly?.instance(id: $0) },
                feature: selection.flatMap(document.model.feature(id:)),
                featureResult: selection.flatMap { session.result?.feature(id: $0) },
                sketchResult: selection.flatMap { session.result?.sketch(id: $0) },
                assistant: assistant,
                tab: $inspectorTab,
                driver: driver,
                moveJoint: moveJoint,
                setAppearance: setAppearance
            )
            .inspectorColumnWidth(min: 280, ideal: 340, max: 500)
        }
        .frame(minWidth: 900, minHeight: 600)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    inspectorShown.toggle()
                } label: {
                    Label("Inspector", systemImage: "sidebar.trailing")
                }
                .help("Toggle Inspector (⌃⌘I)")
            }
        }
        .task(id: apiKeys.key) {
            setupAssistant()
        }
        .focusedSceneValue(\.exportAction, ExportAction { isExporting = true })
        .focusedSceneValue(\.importSTEPAction, WindowAction { importSTEP() })
        .focusedSceneValue(\.toggleAssistantAction, WindowAction { toggleAssistant() })
        .focusedSceneValue(\.frameAllAction, WindowAction { framingRequest += 1 })
        .sheet(isPresented: $isExporting) {
            ExportSheet(session: session, scopes: ExportScope.choices(for: document.model, result: session.result))
        }
        .task(id: document.model) {
            await session.load(document.model)
            driver.clear()
        }
        .onChange(of: selection) { _, selection in
            driver.clear()
            if let content = ViewportContent.following(selection: selection, in: document.model) {
                chosenContent = content
            }
        }
        .onChange(of: undoManager, initial: true) { _, undoManager in
            document.connect(session, undoManager: undoManager)
        }
        .alert(
            "Can't Import", isPresented: Binding(get: { importFailure != nil }, set: { if !$0 { importFailure = nil } }),
            presenting: importFailure
        ) { _ in
            Button("OK") {}
        } message: { message in
            Text(message)
        }
        .alert(
            "Can't Delete", isPresented: Binding(get: { refusal != nil }, set: { if !$0 { refusal = nil } }),
            presenting: refusal
        ) { _ in
            Button("OK") {}
        } message: { message in
            Text(message)
        }
    }

    private var viewportContent: ViewportContent {
        guard !document.model.instances.isEmpty else { return .parts }
        return chosenContent ?? ViewportContent.automatic(for: document.model)
    }

    private var viewportContentBinding: Binding<ViewportContent> {
        Binding(get: { viewportContent }, set: { chosenContent = $0 })
    }

    // MARK: - Edits

    private func setSuppressed(_ feature: Feature, _ suppressed: Bool) {
        let action = suppressed ? "Suppress \(feature.name)" : "Unsuppress \(feature.name)"
        document.edit(action, undoManager: undoManager) { model in
            model.updateFeature(id: feature.id) { $0.suppressed = suppressed }
        }
    }

    private func moveJoint(_ joint: Joint, to value: Double) {
        document.edit("Move \(joint.name)", undoManager: undoManager) { model in
            guard let index = model.joints.firstIndex(where: { $0.id == joint.id }) else { return }
            model.assembly?.joints[index].value = .number(value)
        }
    }

    private func setAppearance(_ target: AppearanceTarget, _ appearance: Appearance?) {
        document.edit(
            "\(appearance == nil ? "Clear" : "Set") appearance of \(target.name(in: document.model))",
            coalescing: "appearance \(target)", undoManager: undoManager
        ) { model in
            target.apply(appearance, to: &model)
        }
    }

    /// Goes through the session so body references are repaired, or the delete refused, as with delete_feature.
    private func delete(_ feature: Feature) {
        Task {
            refusal = await session.deleteFeature(id: feature.id)
        }
    }

    private func importSTEP() {
        Task {
            do throws(STEPImportError) {
                guard let file = try await STEPImport.chooseFile() else { return }
                var featureID: UUID?
                document.edit("Import \(file.name)", undoManager: undoManager) { model in
                    featureID = STEPImport.add(fileName: file.name, data: file.data, selection: selection, to: &model)
                }
                selection = featureID
            } catch {
                importFailure = error.message
            }
        }
    }

    private func toggleAssistant() {
        var state = InspectorState(isPresented: inspectorShown, tab: inspectorTab)
        state.toggleAssistant()
        inspectorShown = state.isPresented
        inspectorTab = state.tab
    }

    // MARK: - Assistant Setup

    /// Rebuilt whenever the key changes, so a key entered in Settings reaches open windows.
    private func setupAssistant() {
        guard !apiKeys.key.isEmpty else {
            assistant = nil
            return
        }

        assistant = Assistant(
            provider: ClaudeProvider(apiKey: apiKeys.key),
            tools: CADTools.all(session: session),
            contextProvider: { [session] in session.assistantContext() },
            configuration: CADAssistantPrompt.configuration
        )
    }
}

// MARK: - Inspector

@MainActor
struct InspectorView: View {
    let instance: Instance?
    let joint: Joint?
    let jointResult: JointResult?
    let model: CADDocument
    let instanceResult: InstanceResult?
    let feature: Feature?
    let featureResult: FeatureResult?
    let sketchResult: SketchResult?
    let assistant: Assistant?
    @Binding var tab: InspectorTab
    let driver: JointDriver
    let moveJoint: (Joint, Double) -> Void
    let setAppearance: (AppearanceTarget, Appearance?) -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("Inspector", selection: $tab) {
                    ForEach(InspectorTab.allCases) { tab in
                        Text(tab.label).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                if tab == .assistant, let assistant {
                    ClearConversationButton(assistant: assistant)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Divider()

            switch tab {
            case .properties:
                if let instance {
                    InstanceInspectorView(
                        instance: instance, partName: model.part(id: instance.part)?.name, result: instanceResult,
                        partAppearance: model.part(id: instance.part)?.appearance,
                        setAppearance: { setAppearance(.instance(instance.id), $0) })
                } else if let joint {
                    JointInspectorView(
                        joint: joint, model: model, result: jointResult, driver: driver,
                        move: { moveJoint(joint, $0) }
                    )
                    // Fresh slider and value-field state per joint: a value typed for one never applies to another
                    .id(joint.id)
                } else {
                    let part = feature.flatMap { feature in
                        model.parts.first { $0.features.contains { $0.id == feature.id } }
                    }
                    FeatureInspectorView(
                        feature: feature, result: featureResult, sketch: sketchResult, part: part,
                        setPartAppearance: part.map { part in { setAppearance(.part(part.id), $0) } })
                }
            case .assistant:
                if let assistant {
                    AssistantView(assistant: assistant)
                } else {
                    AssistantNotConfiguredView()
                }
            }
        }
    }
}

@MainActor
private struct ClearConversationButton: View {
    let assistant: Assistant

    var body: some View {
        Button {
            assistant.clearHistory()
        } label: {
            Label("Clear Conversation", systemImage: "trash")
                .labelStyle(.iconOnly)
        }
        .buttonStyle(.borderless)
        .help("Clear conversation")
        .disabled(!assistant.canClearHistory)
    }
}

private struct AssistantNotConfiguredView: View {
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "key.fill")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text("Assistant Not Configured")
                .font(.headline)
            Text("Add your API key in Settings to enable the AI assistant.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            SettingsLink {
                Text("Open Settings")
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#Preview {
    ContentView(document: CADModelDocument())
        .environment(APIKeyStore(storage: InMemorySecretStorage()))
}

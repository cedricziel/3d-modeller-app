import Testing

@testable import _D_Modeller

@Suite("Inspector state")
struct InspectorStateTests {
    @Test("A new window shows the inspector on the assistant tab")
    func initialState() {
        let state = InspectorState()
        #expect(state.isPresented)
        #expect(state.tab == .assistant)
    }

    @Test("Toggling the assistant hides the inspector when the assistant is showing")
    func hidesShowingAssistant() {
        var state = InspectorState()
        state.toggleAssistant()
        #expect(!state.isPresented)
    }

    @Test("Toggling the assistant switches to it when another tab is showing")
    func switchesToAssistant() {
        var state = InspectorState(isPresented: true, tab: .properties)
        state.toggleAssistant()
        #expect(state.isPresented)
        #expect(state.tab == .assistant)
    }

    @Test("Toggling the assistant shows the inspector on the assistant tab when it is hidden")
    func showsHiddenInspector() {
        var state = InspectorState(isPresented: false, tab: .properties)
        state.toggleAssistant()
        #expect(state.isPresented)
        #expect(state.tab == .assistant)
    }

    @Test("Tabs are stored by name, so a window restores the tab it had")
    func tabRawValues() {
        #expect(InspectorTab.allCases.map(\.rawValue) == ["properties", "assistant"])
        #expect(InspectorTab.allCases.map(\.label) == ["Properties", "Assistant"])
    }
}

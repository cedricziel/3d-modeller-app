import SwiftUIAssistant

public enum CADTools {
    /// Every CAD tool, operating on `session`.
    public static func all(session: CADSession) -> [any AssistantTool] {
        [
            GetListingTool(session: session),
            FindGeometryTool(session: session),
            MeasureTool(session: session),
            RenderViewsTool(session: session),
            GetSketchTool(session: session),
        ] + writes(session: session) + [
            BatchTool(session: session),
            ExportTool(session: session),
            ImportSTEPTool(session: session),
            ListSkillsTool(library: CADSkills.library),
            GetSkillTool(library: CADSkills.library),
        ]
    }

    /// The tools that edit the document, which `batch` can combine.
    static func writes(session: CADSession) -> [any AssistantTool] {
        [
            SetParameterTool(session: session),
            AddFeatureTool(session: session),
            EditFeatureTool(session: session),
            DeleteFeatureTool(session: session),
            RenameFeatureTool(session: session),
            SuppressFeatureTool(session: session),
            AddSketchTool(session: session),
            EditSketchTool(session: session),
            AddPartTool(session: session),
            RenamePartTool(session: session),
            DeletePartTool(session: session),
            SetAppearanceTool(session: session),
            AddInstanceTool(session: session),
            EditInstanceTool(session: session),
            DeleteInstanceTool(session: session),
            AddJointTool(session: session),
            EditJointTool(session: session),
            DeleteJointTool(session: session),
            MoveJointTool(session: session),
        ]
    }
}

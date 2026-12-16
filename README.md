# 3D Modeller

An AI-first parametric CAD application for macOS. A model is a list of parameters and features that the app rebuilds with the Open CASCADE kernel; a chat assistant builds and changes models through typed tools.

## Features

- **Parametric documents** - `.cadmodel` files: plain, key-sorted JSON in millimetres, rebuilt on open
- **Parameters** - Named values and expressions (`width / 2 + t`) usable in every numeric field
- **Feature trees** - Box, cylinder, sphere, cone and torus with placements; booleans and transforms; fillet, chamfer and shell by named faces and edges or filters (`edges parallel Z`); each solid starts a new body or joins, cuts or intersects an existing one
- **Sketches** - Points, lines, arcs and circles on a plane or a face, with constraints solved by FreeCAD's PlaneGCS; extrude and revolve their closed profiles
- **Parts and assemblies** - Several parts per document, placed as instances and mated by fixed, revolute, slider, cylindrical, ball and planar joints solved by FreeCAD's OndselSolver
- **Motion** - Joint limits, degrees of freedom per joint and instance, drive a joint to a value, and animate it through its range
- **Robust rebuild** - Each feature, sketch, instance and joint reports its status and the reason it failed; one failure never stops the rest
- **Export** - STEP with the assembly's structure, names and colours; binary STL and 3MF for printing (File ▸ Export… or the assistant's `export` tool)
- **Undo/Redo** - Every edit, the assistant's included, is one step in the window's undo history (⌘Z)
- **AI assistant** - Chat panel backed by Claude that reads a text listing of the model and edits it through typed tools, measures it and renders views to check its work
- **Benchmark** - `cadbench` runs build and modify tasks through the assistant headlessly and grades the results (`Bench/README.md`)

## Requirements

- macOS 27.0+ on Apple Silicon
- Xcode 27+ (Swift 6)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)
- An Anthropic API key (for Claude integration)

## Getting Started

### Build with Xcode

```bash
# Generate the Xcode project
xcodegen generate

# Open in Xcode
open 3DModellerApp.xcodeproj
```

Then build and run with ⌘R.

### Build with Swift Package Manager

```bash
xcrun swift build
xcrun swift run 3DModellerApp
```

Use `xcrun swift`, not a bare `swift`, so the toolchain matches the active Xcode SDK.

### Run Tests

```bash
# App tests
xcodebuild -project 3DModellerApp.xcodeproj -scheme 3DModellerApp test

# Package tests
(cd Packages/SwiftUIAssistant && xcrun swift test)
(cd Packages/SwiftUIAssistantTools && xcrun swift test)
(cd Packages/CADKernel && xcrun swift test)
(cd Packages/CADModel && xcrun swift test)
(cd Packages/CADAssistantTools && xcrun swift test)
(cd Packages/CADSolvers && xcrun swift test)
```

### Configure API Key

1. Launch the app
2. Open Settings (⌘,)
3. Enter your Anthropic API key

## Usage

Open or create a `.cadmodel` document. A small example, a plate with a hole:

```json
{
  "format": 1,
  "units": "mm",
  "parameters": [{ "name": "t", "expression": 10 }],
  "parts": [
    {
      "name": "Plate",
      "features": [
        { "name": "Base", "kind": { "type": "box", "width": 60, "depth": 40, "height": "t" } },
        {
          "name": "Hole",
          "kind": {
            "type": "cylinder", "radius": 5, "height": "t",
            "placement": { "translation": { "x": 30, "y": 20 } },
            "operation": { "mode": "cut", "body": "Body1" }
          }
        }
      ]
    }
  ],
  "assembly": null
}
```

The outline lists parameters, features, instances and joints with their rebuild status; select a feature to see its values in the inspector. Right-click a feature to suppress or delete it. With an API key in Settings, ask the assistant to build or change the model ("a 60 × 40 × 10 plate with a 5.5 mm hole in the middle"); every change it makes appears in the outline and can be undone with ⌘Z. File ▸ Export… writes STEP, STL or 3MF of the whole model, a part, a body or an instance. View ▸ Toggle Assistant (⌘\) shows or hides the assistant, and View ▸ Frame All (⌘0) fits the whole model in the viewport.

## Architecture

```
├── Packages/
│   ├── SwiftUIAssistant/      # Reusable AI assistant library
│   ├── SwiftUIAssistantTools/ # Common tools (fetch, calculator, time)
│   ├── CADKernel/             # Open CASCADE geometry (the only OCCT importer)
│   ├── CADSolvers/            # PlaneGCS and OndselSolver (the only C++ solver code)
│   ├── CADModel/              # Document, parameters, features, sketches, assembly, rebuild, export
│   │                          # (+ CADModelKernel and CADModelSolvers: the adapters)
│   └── CADAssistantTools/     # Headless session, listing and CAD tools for the assistant
│
└── 3DModellerApp/             # Main application
    ├── App/                   # Entry point, global state
    ├── Document/              # .cadmodel document type and undo
    ├── Viewport/              # RealityKit scene built from rebuild results
    └── Views/                 # Outline, inspector, viewport, assistant UI
```

### SwiftUIAssistant

A standalone Swift package that can be reused to add AI assistant capabilities to any SwiftUI app. Key protocols:

- `LLMProvider` - Pluggable AI backend interface
- `AssistantTool` - Define tools the AI can execute
- `AssistantContext` - Provide app state to the AI

`ClaudeProvider` defaults to Claude Opus 5.5 (`claude-opus-5-5`) at `medium` effort. Pass `model:` and `effort:` to change them.

### SwiftUIAssistantTools

Ready-made `AssistantTool`s any host app can register: `FetchTool`, `CalculatorTool`, `TimeTool`. The CAD app no longer registers them.

### CADAssistantTools

The agent-facing surface, usable without the app: a `CADSession` that owns a document and its rebuild, the text listing the assistant sees each turn, and the tools that read (`get_listing`, `find_geometry`, `measure`, `render_views`), edit (parameters, features, sketches, parts, instances, joints, `move_joint`) and `export` the model. The same package holds `cadbench`.

### Technology Stack

| Component | Technology |
|-----------|------------|
| UI Framework | SwiftUI |
| 3D Rendering | RealityKit |
| AI Integration | Claude API |
| State Management | @Observable, @MainActor |
| Geometry | Open CASCADE via OCCTSwift |
| File Format | JSON (Codable), `.cadmodel` |

## Acknowledgements

This app uses [Open CASCADE Technology](https://dev.opencascade.org) (LGPL 2.1 with the Open CASCADE Exception) through [OCCTSwift](https://github.com/SecondMouseAU/OCCTSwift) (LGPL 2.1). See [NOTICE](NOTICE).

## License

Licensed under the [Apache License 2.0](LICENSE).

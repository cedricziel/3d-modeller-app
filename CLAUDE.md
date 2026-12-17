# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Documentation

Always use context7 when I need code generation, setup or configuration steps, or
library/API documentation. This means you should automatically use the Context7 MCP
tools to resolve library id and get library docs without me having to explicitly ask.

## Development Approach

This project follows **Test-Driven Development (TDD)**:

1. Write tests first that define expected behavior
2. Run tests to confirm they fail
3. Implement the minimum code to make tests pass
4. Refactor while keeping tests green

## Build Commands

```bash
# Generate/regenerate Xcode project (after modifying project.yml)
xcodegen generate

# Build via Xcode
open 3DModellerApp.xcodeproj
# Or from command line:
xcodebuild -project 3DModellerApp.xcodeproj -scheme 3DModellerApp build

# Run app tests
xcodebuild -project 3DModellerApp.xcodeproj -scheme 3DModellerApp test

# Build via Swift Package Manager (alternative)
xcrun swift build

# Run package tests
cd Packages/SwiftUIAssistant && xcrun swift test
cd Packages/SwiftUIAssistantTools && xcrun swift test
cd Packages/CADKernel && xcrun swift test
cd Packages/CADModel && xcrun swift test
cd Packages/CADAssistantTools && xcrun swift test   # includes the CADBench tests
cd Packages/CADSolvers && xcrun swift test

# Benchmark (calls the Claude API; see Bench/README.md)
xcrun swift run --package-path Packages/CADAssistantTools cadbench run

# Run a single test
xcrun swift test --filter SwiftUIAssistantTests.AssistantTests/testSendMessage
```

Always use `xcrun swift`, not bare `swift`: the `swift` on `$PATH` may be a toolchain that doesn't match the Xcode SDK and fails or hangs.

## Architecture

This is an AI-first parametric CAD app for macOS. A document holds parameters, parts with feature trees, and an assembly of placed part instances; a rebuild engine replays the features through the Open CASCADE kernel. The chat assistant reads a text listing of the document and edits it through typed tools (see `docs/superpowers/specs/2026-09-26-cad-roadmap-design.md`).

### Package Structure

**SwiftUIAssistant** (`Packages/SwiftUIAssistant/`) - Standalone, reusable library for adding AI assistant capabilities to any SwiftUI app:

- `LLMProvider` protocol - Abstraction for AI backends (Claude implemented; `ClaudeProvider` defaults to `claude-opus-5-5`, effort `medium`, 64000 max tokens, summarized adaptive thinking, automatic prompt caching and server-side refusal fallbacks (`fallbacks: "default"`); it retries overloaded, rate-limited and dropped requests twice before any output was reported)
- Tool calls show as expandable rows (`ToolExecutionView`): `Assistant` stores each call's status, `result`, `duration` and label (`AssistantTool.summary(arguments:)`, default nil = the tool name) on `Message.toolCalls`; `ClaudeProvider` sends `eager_input_streaming` on every tool and reports `LLMStreamEvent.toolUseStarted(name:)` when a `tool_use` block starts, shown as `StreamingReply.writingTool` ("Writing add_sketch…"). `toolResult` messages stay in the history but are not drawn. CAD tools label themselves through `ToolLabel`
- Assistant replies render block markdown: `MarkdownBlock.parse` (pure; the full markdown parse grouped by `PresentationIntent` into paragraphs, headings, nested lists, code, quotes, tables and rules, tolerant of any streamed prefix) feeds `MarkdownView` (SwiftUI, selectable text, links kept; code scrolls horizontally, wide tables scroll). `MessageBubbleView` uses it for assistant and system messages, the streaming reply included; a user's own message keeps inline-only rendering
- `Assistant` reports refusals, cut-off replies and the tool-round cap (200 rounds) through `currentError`, which `AssistantView` shows as a banner
- `AssistantTool` protocol - Define executable tools the AI can invoke
- `Assistant` class - Orchestrates LLM calls and tool execution loops
- `AssistantContext` protocol - Host app provides scene state to AI. With `AssistantConfiguration.attachesContextToMessages` the context travels with each user message (`Message.context`) instead of the system prompt, which stays fixed per conversation
- `ToolParameter.custom` - a parameter with its own JSON Schema (unions, nested objects, arrays)
- SwiftUI views: `AssistantPanel`, `AssistantView`, `MessageBubbleView`, etc.
- Credentials - `SecretStorage` (read/save/delete by account) with `KeychainSecretStorage(service:)` (generic passwords in the file-based login keychain, so `cadbench` can read the app's item once the user allows it), `InMemorySecretStorage` (tests, previews, the app as test host) and `APIKeyStore` (`@MainActor @Observable`: `key`, `save`, `delete`, `migrateLegacyKey(from:key:)`)
- Skills - `SkillLibrary(directory:)` loads each subfolder with a `SKILL.md` (frontmatter `name` = folder name, `description`) as a `Skill` with its other files; `ListSkillsTool` (`list_skills`) and `GetSkillTool` (`get_skill(name, file?)`, only the skill's listed text files). Nothing in a skill is executed

**SwiftUIAssistantTools** (`Packages/SwiftUIAssistantTools/`) - Common `AssistantTool`s: `FetchTool`, `CalculatorTool`, `TimeTool`

**CADKernel** (`Packages/CADKernel/`) - The only code that imports OCCTSwift/Open CASCADE (pinned to OCCTSwift `4.0.2`, arm64 only). Static `Kernel` functions over opaque `Solid` values: placed primitives, booleans, transforms, `metrics`, `tessellate` (plain `KernelMesh` triangles, Z-up), `writeSTEP` (an XDE document: `STEPProduct`s placed by `STEPOccurrence`s under one assembly, with names and colours, AP214 in mm), `readSTEP` (for round-trip checks) and `importSTEP` (STEP bytes → one `Solid`: every solid of the file, a compound when there are several, scaled to mm from the file's unit, placed, faces `<feature>.face[<n>]` in file order, and with the colours the file stores, read through XDE: a face's own colour, else its solid's or its occurrence's, else its product's; the last four parsed files are cached because every rebuild replays the import). A face an operation splits (`Naming.carry`) numbers its pieces by centroid x, then y, then z at that moment and keeps the number as an extra face name `<primary>[k]`, so later features never renumber a piece; splitting a numbered piece again leaves its number on the largest part and numbers the others after the highest number in use. `TopologyNames` shows the stored number (`Plate.top[1]`) and falls back to the centroid order only for faces without one. A `Solid` keeps colours by face name in `palette` (`faceColors` lists them per face, nil for none, `FaceInfo.color` reports them), so they follow a face wherever `Naming.carry` carries its names (booleans, fillets, transforms; patterns and mirrors re-key them with the same prefix); a fresh sketch, sweep or loft solid has none. `tessellate` returns `KernelMesh.colorRuns` when any face has a colour: the triangles of coloured faces are reordered after the uncoloured ones and grouped into one run per colour. `writeSTEP` still writes one colour per product, so a re-export of an imported body loses its face colours. `sweep` moves a `Profile`'s regions along a chain of `PathCurve`s (a corrected-Frenet pipe shell, mitred corners) and `loft` builds a solid through two or more one-region profiles, ruled or smooth; both cut holes as separate solids. Angles are radians.

**CADSolvers** (`Packages/CADSolvers/`) - The only C++ solver code: FreeCAD's PlaneGCS (LGPL-2.1, pinned commit) with an Eigen 3.4.1 header subset (MPL-2.0), vendored unmodified under `Sources/PlaneGCS/include` with small shims for the FreeCAD/Boost headers it includes (see `Sources/PlaneGCS/VENDORED.md`; `Scripts/vendor-planegcs.sh` rebuilds the tree). `CPlaneGCS` is a C shim (opaque handle; catches every C++ exception). Swift API: `SketchSolver().solve(Sketch)` → `SketchSolution` (entities, `SketchState`: fullyConstrained / underConstrained(dof:) / overConstrained(conflicting:) / redundant / failed, DOF). Entities: point, line, circle, arc (radians, counter-clockwise), construction flag. Constraints reference entities by index and points by `SketchPointRef` (`.point/.start/.end/.center`); invalid input throws `SketchSolverError` before any C++ runs. Use `tangentAt` for tangent joints: coincident plus edge `tangent` only converges to about 1e-5. Unoptimised (debug) builds are about 20× slower than release: a 100-line sketch takes about 1.3 s in debug and 0.06 s in release. arm64 only (the Eigen subset has no SSE headers).
  It also vendors FreeCAD's OndselSolver (LGPL-2.1, pinned commit) unmodified under `Sources/OndselSolver/include/OndselSolver` (see its `VENDORED.md`; `Scripts/vendor-ondselsolver.sh` rebuilds it; five files that narrow `size_t` compile through `NarrowingWrappers.cpp`). `COndselSolver` builds an `ASMTAssembly` as FreeCAD's Assembly workbench does (parts with markers, grounding fixed joints, `runPreDrag`), catches every exception, serialises solves with a mutex and mutes the solver's stdout logging. Swift API: `AssemblySolver().solve(AssemblySystem)` → `AssemblySolution` (placements, `JointState` per joint: satisfied / redundant / conflicting / notConnected / unsatisfied(distance:angle:), failure text, attempts). Bodies have a `RigidPlacement` and a grounded flag; joints (`fixed`, `revolute`, `slider`, `cylindrical`, `ball`, `planar`) join marker frames given in each body's coordinates, with z axes pointing the same way. Joints are judged geometrically after the solve (OndselSolver's direction constraints accept flipped axes), and a solve that leaves one unsatisfied is retried once from placements where each joint's frames coincide. Bodies not joined to a grounded body are left where they are.

**CADModel** (`Packages/CADModel/`) - Pure Swift, no OCCT:

- `CADDocument` - the `.cadmodel` value: `format` 1, `units` "mm", `parameters`, `parts` (each a feature list), `assembly` (optional: `instances`, each `{id, name, part (part id), body?, placement, grounded}`, and `joints`, each `{id, name, kind, a, b, flip, limits? {min?, max?}, value?}` with sides `{instance (id), body?, face, edge?, offset? {x, y, z, angle}}`; `value` drives the joint's motion and `limits` bound it, in degrees for a revolute and mm for a slider or cylindrical). JSON with sorted keys; `CADDocument(json:)` / `jsonData()`
- `Scalar` - every numeric field: a JSON number or an expression string (`"width / 2"`, `"r * cos(22.5)"`: + - * /, parentheses, `pi` and the functions of `ExpressionFunction`, trigonometry in degrees); `ParameterTable` evaluates parameters in dependency order and reports cycles and unknown names
- `Feature` - `{id, name, suppressed, kind}`; kinds: box/cylinder/sphere/cone/torus (with `Placement` in degrees and a `SolidOperation`: newBody, join/cut/intersect into a named body), boolean, transform, fillet/chamfer/shell, pattern (a body joined with copies of itself, `count` in all with the original: linear along a direction every `spacing` mm, or circular about an axis over `angle` degrees; copy k's faces are `<feature>.copy<k>[<face>]`) and mirror (the body joined with its image across a `SketchPlane`; image faces `<feature>.image[<face>]`) and hole (drills a planar face of a body at `positions` in the face's sketch coordinates, `diameter`, `depth` or through all when left out, an optional counterbore or countersink head; hole n's faces are `<feature>.p<n>.side`, `.bottom`, `.bore.*`, `.sink.*`) and stepImport (`STEPImportFeature`: a STEP file's bytes, base64 in the JSON, with its `fileName`, a `Placement` and a `SolidOperation`; built through `GeometryKernel.importSTEP`, so unreadable data fails the feature). The n-th newBody feature in a part owns `Body<n>`
- `FaceDescriptor.color` and `BodyMesh.colorRuns` (the same triangle layout as `KernelMesh.colorRuns`) carry a STEP import's face colours; both are optional, empty for bodies without colours, and survive `RigidTransform`.
- `GeometryKernel` protocol and `RebuildEngine` - replays features off the main actor (`@concurrent`, cancellable) into an immutable `RebuildResult`: per-feature `FeatureStatus` (ok / failed / skipped(dependsOn) / suppressed), bodies with `BodyMetrics` and `BodyMesh`, evaluated parameters. A failure never aborts the rebuild
- `CADModelKernel` target - `OCCTGeometryKernel`, the adapter to CADKernel (degrees → radians happen here). `CADModelTests` use a fake kernel; `CADModelKernelTests` use the real one
- `Part.createdBodies()` / `affectedBodies()` and `FeatureKind.bodyReferences` / `renameBodyReferences` - body naming shared by the rebuild and the tools
- Sketches - `sketch` features (plane `XY`/`XZ`/`YZ` or a planar face of a body, offset; on a face x is `SketchFrame.xReference(for:)` projected onto it, X for faces perpendicular to X, Y for faces facing ±X, blended smoothly in between with its one unavoidable zero about 40° off ±X away from every coordinate plane, y = normal × x; entities point/line/circle/arc with stored names `line1`…; constraints `c1`… by name, values as `Scalar`, angles in degrees; `angle` runs counter-clockwise from the first line's direction to the second's) are compiled into a `SolverSketch` and solved through the `SketchSolving` protocol on every rebuild; the stored geometry is only the starting guess and is never written back. `SketchProfiles` finds closed loops of non-construction curves and nests them into regions with holes. `extrude` (distance, symmetric, throughAll, upToFace; reversed) and `revolve` (sketch line, X/Y/Z, body edge; degrees) sweep regions through `GeometryKernel.extrude`/`revolve`; faces are named `Extrude1.side[Sketch1.line3]`, `Extrude1.start`, `Extrude1.end`. `sweep` moves a sketch's regions along a `SweepPath` (a sketch's lines and arcs, all solid curves or the named `entities`, or body edges), chained end to end by `PathChain` into `PathSegment`s starting nearest the profile; `loft` runs through ordered `LoftSection`s (sketch, one region), `ruled` or smooth. Their faces are `Sweep1.start`/`.end`/`.side[Bend.circle1]` and `Loft1.start`/`.end`/`.side[Base.line1]` (the first section's curves), through `GeometryKernel.sweep`/`loft`. `FeatureKind.sketchReferences` lists every sketch a feature uses. `PartResult.sketches` carries each solved sketch (frame, entities, `SketchSolveState`, profiles). Over-constrained or failed sketches fail and their users are skipped; `RebuildEngine(kernel:sketchSolver:)` without a solver fails every sketch
- Assemblies - after the parts rebuild, `AssemblyBuilder` moves each instance's part bodies with `GeometryKernel.transform` (the part is built once, however often it is placed); meshes and topology are moved in Swift by `RigidTransform`, metrics come from the kernel. `RebuildResult.assembly` holds an `InstanceResult` per instance (status ok / failed(reason), transform, bodies in assembly coordinates). `ModelGeometry` measures bodies by `BodyKey(owner: .part(id) | .instance(id), body:)`. `InstanceResult.element(_:_:body:parameters:)` resolves the part's face and edge names on an instance, and `frame(face:edge:body:parameters:)` / `GeometryFrame` derive an origin and axes from a face and an optional edge. Joints: `JointResolver` turns each side into a marker frame on the part's own faces (then the offset, then, for side b, half a turn about x so faces meet flush unless `flip`), `AssemblySolving` (protocol) solves them, and instances the joints move are re-transformed to the solved placement (`InstanceResult.transform`, `movedByJoints`). The document placement is only the starting guess and is never overwritten. `AssemblyResult.joints` holds a `JointResult` per joint (ok / redundant / failed(reason), `motion`, `value` (driven, or measured on the solved pose), `minimum`/`maximum`, `driven`, `freedoms`). Motion: `JointDrive` evaluates a joint's value and limits and folds a drive into side a's marker before the solve (revolute at θ → fixed turned θ about z; slider at d → fixed moved d along z; cylindrical at d → revolute moved d); a value or limits that do not fit fail the joint, which is then solved undriven. `Mobility` computes each instance's remaining freedoms (`InstanceResult.freedoms`) from the rank of the joints' linearised constraints at the solved pose, so redundant loops count correctly. `RebuildEngine(kernel:sketchSolver:assemblySolver:)`: without an assembly solver every joint fails
- Export - `ExportPlan.scene(_:in:built:)` turns an `ExportTarget` (document, part, body, instance) and a `RebuildResult` into an `ExportScene` of products (a part's bodies, unmoved, named and coloured from `ExportPalette`) and occurrences (an instance's solved transform); the document target is the assembly when it places an instance, else every part; failed instances and unbuilt bodies are skipped and listed. `ModelGeometry.export(_:of:as:to:tolerance:)` writes STEP through `GeometryKernel.writeSTEP`, or tessellates with `GeometryKernel.mesh(of:tolerance:)` (default 0.01 mm) and writes binary STL (`STLWriter`) or 3MF (`ThreeMFWriter`, a stored zip from `ZipArchive`). `STLReader`, `ThreeMFReader` and `OCCTGeometryKernel.inspectSTEP(at:)` read files back for tests
- `CADModelSolvers` target - `PlaneGCSSketchSolver` and `OndselAssemblySolver`, the adapters to CADSolvers; `CADModelSolversTests` run sketches and assemblies through the solvers and OCCT together

**CADAssistantTools** (`Packages/CADAssistantTools/`) - Headless agent surface over CADModel (no UI, no OCCT import):

- `CADSession` - `@MainActor @Observable`; owns a `CADDocument`, a rebuild engine for any `GeometryKernel` and the latest `RebuildResult`. `apply(_:actionName:)` commits an edit (calls `onCommit`, then rebuilds); `adopt(_:)` takes over a host change at once, `load(_:)` adopts and rebuilds. Callers share one running rebuild, which only a newer document cancels; a rebuild of an older document never replaces a newer result
- `DocumentListing` - the compact text listing (parameters with values; per part, one line per feature: name, summary with expressions, → body, status). `CADSession.assistantContext()` returns it as `ListingContext`, readable from any isolation
- Tools (`CADTools.all(session:)`): `get_listing`, `find_geometry`, `measure`, `render_views`, `set_parameter`, `add_feature` (incl. extrude, revolve, sweep with `path`/`pathEntities` or `edges`, loft with `sections` and `ruled`), `edit_feature`, `delete_feature`, `rename_feature`, `suppress_feature`, `add_sketch`, `edit_sketch`, `get_sketch`, `add_part`, `rename_part`, `delete_part`, `add_instance`, `edit_instance`, `delete_instance`, `add_joint`, `edit_joint`, `delete_joint`, `move_joint` (drives a joint within its limits; `free: true` releases it), `batch` (runs a list of write-tool calls in order against a staged document, `CADSession.staged`, and commits them as one undo step and one rebuild, or nothing if any fails; `CADTools.writes` lists what it accepts), `export` (step, stl or 3mf of the document, a part, a body or an instance; writes only inside `CADSession.exportDirectory`, a relative path, never over an existing file without `overwrite: true`; `ExportPath` enforces it), `import_step` (adds a stepImport feature from a `.step`/`.stp` file inside `CADSession.importDirectory`: a relative path without `..` or hidden names, opened without following any symbolic link, a regular file of at most `STEPImportFeature.maximumSize`; `ImportPath` enforces it; not part of `batch`), `list_skills`, `get_skill`. `CADSession.export(_:as:to:tolerance:)` is the shared export entry point. `measure` and `find_geometry` take `{"instance": …}` operands in assembly coordinates; `render_views` shows the assembly when it has instances (`show: parts|assembly`). Its software renderer (`ViewRenderer`) shades a triangle in a `BodyMesh.colorRuns` run in that run's colour and the rest in the body's appearance or palette colour, the same rule as the viewport. Pass `sketchSolver: PlaneGCSSketchSolver()` and `assemblySolver: OndselAssemblySolver()` to `CADSession` wherever sketches and joints must build (the app uses `CADSession.forApp(document:)`). Every write is one commit: it is validated first (unknown names, duplicates, bad arguments, and any expression that would newly fail are refused with nothing changed), body references are renumbered when body-creating features move, and the result reports the feature's status, status changes elsewhere, every body's validity/volume/bounds (a body a STEP import creates or joins into, `Part.importedBodies()`, may hold several solids) and the changed listing lines
- `CADAssistantPrompt.system` / `.configuration` - the modelling system prompt (mm, degrees, check statuses after each write) with per-message context
- Tests use a fake kernel, plus `OCCTGeometryKernel` for integration and a scripted `LLMProvider` driving the `Assistant` loop
- `CADBench` (library) and `cadbench` (executable, `Sources/CADBenchCLI`) in the same package: task loading (`Bench/tasks/<id>/`), the `Grader` (gate, counts, bounds, volume, parameters, feature counts, instance count and bounds, no interference between instances, overlap with a reference, unchanged-elsewhere), the headless `BenchRunner` with a usage-recording provider, and the pass@k report. Each run also keeps `final.step` and grants the `export` tool its `exports/` folder. How to run it and add tasks: `Bench/README.md`
- Skills - `Sources/CADAssistantTools/Resources/Skills/<name>/SKILL.md`, bundled with `.copy` and loaded once by `CADSkills.library`: `sketches` (with sweeps and lofts), `assemblies`, `joints` (with motion), `batch`. `CADAssistantPrompt.system` keeps the core (the model, faces and edges, working) and lists the skills; the model loads one before its first write of that kind

**3DModellerApp** - The main application:

- `CADModelDocument` - a `@MainActor @Observable` class adopting SwiftUI's `Document` (macOS 27) for `.cadmodel` files holding a `CADDocument` value; read and written through `FileWrapper` readers/writers off the main actor. `edit(_:undoManager:_:)` registers the previous value on the window's `UndoManager` (Edit ▸ Undo, ⌘Z); SwiftUI only autosaves changes registered there. `apply(snapshot:previous:)` (open, revert) replaces the model without an undo step and reports it through `onChange`
- `ContentView` - owns a `CADSession`; `.task(id: document.model)` calls `session.load`, so each edit cancels the previous rebuild. `CADModelDocument.connect(_:undoManager:)` routes session commits through `edit`, one named undo step per tool call, and hands every other change (UI edit, undo, redo) to `session.adopt` synchronously through `CADModelDocument.onChange`
- `FeatureOutlineView` (parameters, parts → features with status icons; context menu Suppress/Delete; an Assembly section with instances and joints), `FeatureInspectorView`, `InstanceInspectorView` (read-only), `JointInspectorView` (with `JointMotionView`: a slider within the limits, a value field, Animate/Stop and Keep), `ModelStatisticsView`
- `JointDriver` - previews a joint at values the document does not hold: rebuilds off the main actor through `CADSession.preview`, one rebuild in flight with the newest value queued, and animates a sweep at a fixed rate; the viewport shows `driver.preview ?? session.result`. Only releasing the slider, entering a value or Keep edits the document (one undo step "Move <joint>")
- `Viewport3DView` + `ViewportScene` - draws the result's meshes: the parts, or the assembly's instances (`ViewportContent`; the assembly when there are instances, switched by a picker or by selecting a feature, instance or joint); `ViewportStatistics` (the status pill, `ModelStatisticsView`) counts what that content draws: the parts' bodies, or in the assembly the placed instances, their bodies and triangles; `ViewportFrame` converts model millimetres, Z-up, to RealityKit metres, Y-up. A body with `BodyMesh.colorRuns` is one entity whose `MeshDescriptor.materials` is `.perFace`: material 0 is the body or part appearance, material `n` is run `n - 1`'s stored colour (with the appearance's metallic and roughness); a stored face colour wins over the appearance's colour
- File ▸ Import STEP… (⇧⌘I, a focused `importSTEPAction`) asks for a `.step`/`.stp` file with `NSOpenPanel` (sandbox: user-selected files) and adds a stepImport feature through `CADModelDocument.edit`, one undo step: at the end of the selected feature's part, else in a new part named after the file (`STEPImport.add`)
- File ▸ Export… (⇧⌘E, `ImportExportCommands` through a focused `ExportAction`) opens `ExportSheet`: format, scope (`ExportScope.choices`), mesh tolerance, then `NSSavePanel`, and exports through `CADSession.export`. The assistant's `export` tool writes to, and its `import_step` tool reads from, `~/Downloads/3D Modeller Exports` (`CADSession.assistantDirectory`, entitlement `files.downloads.read-write`)
- Per-window state: the inspector's visibility and tab (`InspectorState`, `@SceneStorage`), and View ▸ Toggle Assistant (⌘\) / Frame All (⌘0) through focused `WindowAction`s (`ViewCommands`). The API key lives in the login keychain: `APIKeyStore.forApp()` (service and account from `AppCredentials` in CADAssistantTools, which `cadbench --app-key` reads too) is created once in `ModellerApp`, moves a key an older version left in `UserDefaults` (`llmApiKey`) into the keychain, and reaches `ContentView` and `SettingsView` through the environment; `ContentView` rebuilds its `Assistant` whenever the key changes
- Assistant: `CADTools.all(session:)` with the listing as per-message context (`CADAssistantPrompt.configuration`); the generic SwiftUIAssistantTools are no longer registered

### Key Data Flow

1. The document opens → `CADModelDocument` decodes `CADDocument`
2. `ContentView` loads it into its `CADSession`, which rebuilds off the main actor → `RebuildResult`
3. The outline, inspector, status bar and viewport read `session.result`
4. A UI edit (`CADModelDocument.edit`) changes the value and registers undo → the task calls `session.load` → rebuild
5. The assistant (`Assistant.send()` → `LLMProvider` → CAD tool) edits through `CADSession.apply` → `onCommit` → `CADModelDocument.edit` (undo step) → rebuild; the tool result reports statuses, bodies and listing changes

### Important Patterns

- The document is a value; every edit goes through `CADModelDocument.edit` with an action name, including assistant edits (via `CADSession.onCommit`)
- Body names are ordinal (`Body<n>` = n-th newBody feature). Tool edits that add, delete or change a body-creating feature renumber later references to keep them on the same creating feature, and refuse the edit if a used body would disappear
- Claude Opus 5.5 always thinks, and its thinking blocks must go back to the API unchanged. `ClaudeProvider` keeps each response's content blocks in `Message.rawContent` and replays them verbatim. Never rebuild or edit an assistant turn that has `rawContent`
- Only `CADKernel` imports OCCTSwift; every OCCT call runs inside `OCCTSerial.withLock {}`
- Only `CADSolvers` contains C++ solver code; vendored files are never edited by hand (change the shims or the pins)

## Project Configuration

- Xcode project generated via XcodeGen (`project.yml`)
- macOS 27.0 deployment target (Xcode 27)
- Swift 6.0 with strict concurrency
- Document type: `com.example.3dmodeller.cadmodel` (`.cadmodel` extension, conforms to `public.json`)

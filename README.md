# SVG Editor

**A standalone, topology-based editor for creating and exporting game-ready 2D vector assets.**

SVG Editor is a pure GDScript desktop application built with Godot 4. It combines a grid-based vector drawing workspace with SVG import, hand-painted textures, procedural tools, and a shared atlas export pipeline for game projects.

## Features

- **Two asset workflows**
  - Edit native grid documents with named layers, vertices, edges, faces, and open lines.
  - Import, inspect, and edit SVG documents as their own SVG asset kind.
- **Precise vector editing**
  - 0.1-grid snapping, selection, snapping guides, zoom, pan, and undo/redo.
  - Straight, quadratic, and cubic curve editing.
  - Vertex, edge, face, shape, curve, and layer modes.
- **Topology operations**
  - Split, hull, bridge, grow, simplify, mirror, subtract, fit, and outline operations.
  - Compound shapes, holes, seams, clipped regions, and orphan-geometry detection.
- **Layers and components**
  - Independent named layers, asset sessions, visibility controls, and recycle bin.
  - Shape components and instances for reusable artwork.
- **Painting and procedural content**
  - Flat fills, per-face gradients, vertex colours, textures, and outline styles.
  - Procedural texture node graphs and reference-image tracing.
- **SVG workflow**
  - Import SVG files or pasted SVG markup.
  - Flatten, filter, recolour, inspect, and convert supported SVG content.
- **Game asset export**
  - Manual shared-atlas export with SDF and colour pages.
  - Packed textures, a JSON manifest, a runtime shader, and generated static/dynamic asset classes.
  - Cached unchanged assets and an export progress log.
- **Asset library**
  - Multiple assets in one `.svgartdb` library with drafts, categories, and recyclable deletions.
  - Native `.svgart` save/export for individual documents.

## Native file formats

| Format | Purpose |
| --- | --- |
| `.svgart` | Individual native editor document; preserves exact topology and is suitable for lossless re-editing. |
| `.svgartdb` | Shared asset library containing multiple named assets and the recycle bin. |
| `.svg` | Imported vector artwork and save-copy interoperability. |

The primary asset store is `projects/library.svgartdb`. Atlas export settings, page size, and the target directory are stored in the editor settings.

## Requirements

- **Godot 4.7.1** for the development and test workflow documented in this repository.
- A Windows build can be produced with the included PowerShell export scripts.
- The project declares Godot 4.6 compatibility in `project.godot`.

## Run from source

1. Install Godot 4.7.1 or a compatible 4.x release.
2. Open `project.godot` in Godot.
3. Press **Run Project**.

The project does not require third-party GDScript packages.

## Tests

The test suite runs headlessly through the `tests/test_main.tscn` scene.

From PowerShell on Windows:

```powershell
tests\run_tests.ps1
```

Run a filtered suite while iterating:

```powershell
tests\run_tests.ps1 topology
```

Set `GODOT_BIN` to override the default Godot executable path.

## Build a Windows executable

Install the Godot 4.7.1 export templates, then run:

```powershell
build_exe.ps1
```

The release executable is written to `build\svg-editor.exe`. Debug builds can include the console wrapper:

```powershell
build_exe.ps1 -Debug
```

## Export game assets

Open **Export now** in the status bar or press **Ctrl+E** to bake the asset library. Export creates the configured atlas pages and accompanying manifest, shader, texture registry, and generated game-facing asset classes.

Export is manual: editing the library does not trigger a background rebuild.

## Project layout

```text
core/       Settings, autosave, file safety, and shared state
documents/  Native document models and import/export formats
features/   Pure geometry, topology, painting, tracing, and asset operations
main/       Application shell, controllers, and export coordination
ui/         Canvas, panels, dock, menus, and editor widgets
tests/      Headless unit and integration test suites
tools/      CLI utilities and headless benchmark/export tools
projects/   Example projects and the asset library
theme/      Shared Godot theme
```

## Documentation

The repository includes focused implementation documents in `.claude/docs/`, covering the major editor subsystems and their invariants.

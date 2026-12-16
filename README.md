# Godot Scene Shot Runner

**Deterministic, scriptable screenshots of any Godot 4.7 scene — from the CLI or a friendly Editor panel.**

Built for two workflows that belong together:
- **AI coding agents & CI pipelines** that need fast, repeatable PNG captures of a 3D or 2D scene to inspect layout, lighting, shaders, or UI visually.
- **Human developers** who rarely write CLI flags by hand and just want to click **Capture Shot** inside the Godot Editor, preview the PNG immediately, and copy the exact CLI command when handing work off to an agent.

![Demo Coastal Lighthouse Diorama — Hero 3/4 Capture](docs/demo_hero.png)

*Real output captured directly from `res://demo/demo_scene.tscn` using `addons/scene_shot_runner/shot_runner.tscn` (`1280x720`, GL Compatibility).*

---

## What It Does (In Plain English)

Instead of manually opening a scene, flying a camera around, and taking OS screenshots, **Scene Shot Runner** launches a lightweight Godot runner scene (`res://addons/scene_shot_runner/shot_runner.tscn`) that:

1. Instantiates any target `.tscn` (3D world, standalone prop/asset, or 2D/UI screen).
2. Positions the camera using your choice of mode:
   - the scene's own active `Camera3D` (or auto-framed fallback if a 3D scene has no camera),
   - a **named `Camera3D`** inside the scene (or **`all`** cameras at once),
   - one or more **explicit `--cam=x,y,z`** coordinates with optional `--look-at=x,y,z` and `--fov`,
   - **`--auto-frame`** to automatically fit all visible 3D meshes in the viewport, or
   - **`--turntable=N`** to capture an evenly spaced 360-degree orbit gallery.
3. Waits for frames to settle, writes crisp PNG file(s) (creating output folders automatically), and quits cleanly.

---

## 60-Second Quick Start

This repository is a complete, runnable **Godot 4.7** (GL Compatibility) project with the plugin already enabled and a stylized 3D lighthouse diorama in `demo/demo_scene.tscn`.

### Option A — Try the Editor UI (No CLI Needed)

1. Open this folder in **Godot 4.7**.
2. Click **Shot Runner** in the bottom panel bar.
3. Notice `res://demo/demo_scene.tscn` is already pre-selected. Pick any **Camera Mode** (or leave `Scene Default Camera`).
4. Click **Capture Shot**.
5. The rendered PNG appears immediately in the **Captured Preview** pane on the right. Click **Copy CLI Command** anytime to grab the equivalent command for scripts or AI agents.

### Option B — Run a Single CLI Command

From the repository root (replace `godot` with your Godot 4.7 binary path, e.g. `D:\Godot_v4.7.2-stable_win64.exe`):

**Bash / macOS / Linux:**
```bash
godot --path . res://addons/scene_shot_runner/shot_runner.tscn --quit-after 600 --resolution 1280x720 -- \
  --scene=res://demo/demo_scene.tscn --out=reports/demo_hero --size=1280x720
```

**Windows PowerShell 5.1:**
```powershell
Start-Process -FilePath "D:\Godot_v4.7.2-stable_win64.exe" -Wait -PassThru -NoNewWindow -ArgumentList @(
  "--path", ".",
  "res://addons/scene_shot_runner/shot_runner.tscn",
  "--quit-after", "600",
  "--resolution", "1280x720",
  "--",
  "--scene=res://demo/demo_scene.tscn",
  "--out=reports/demo_hero",
  "--size=1280x720"
)
```

Or use the included PowerShell helper script (which resolves `GODOT_BIN` or `-Godot` and waits cleanly on Windows):

```powershell
.\scripts\capture_demo.ps1 -Godot "D:\Godot_v4.7.2-stable_win64.exe"
```

Open `reports/demo_hero.png` to inspect your capture!

---

## Installing Into Your Own Godot 4.7 Project

1. Copy the `addons/scene_shot_runner/` folder into your project's `addons/` directory.
2. *(Optional — for the Editor bottom panel)* In Godot, go to **Project → Project Settings → Plugins** and enable **Scene Shot Runner**.
3. Even without enabling the editor plugin, CLI tools and AI agents can invoke `res://addons/scene_shot_runner/shot_runner.tscn` immediately. Zero autoloads or project-specific dependencies are required.

---

## Editor UI Walkthrough (**Shot Runner** Bottom Panel)

The bottom panel is split into **Capture Settings** on the left and **Captured Preview + CLI Command** on the right:

- **Target Scene**
  - Type any `res://...tscn` path, click **Use Current** to grab the scene currently open in the Godot Editor, or click **Browse...** to pick a scene file.
- **Camera Mode**
  - **Scene Default Camera**: Uses the scene's active `Camera3D` (or auto-frames 3D geometry if the scene has no camera; captures directly for 2D/UI scenes).
  - **Named Camera in Scene**: Automatically inspects the `.tscn` (`PackedScene.get_state()`) to list every `Camera3D` without running scene scripts. Choose a specific camera or **All Cameras**; click **Rescan** after adding new cameras.
  - **Custom Position & Look-At**: Use one-click presets (**Hero 3/4**, **Front**, **Side**, **Top-Down**) or fine-tune **Pos** (`X, Y, Z`), toggle **Look At** (`X, Y, Z`), and optionally toggle **Override FOV**.
  - **Auto-Frame (Fit 3D Bounds)**: Computes the combined world-space AABB of all visible 3D meshes and positions a 3/4 camera using **Framing Padding** (default `1.25`).
  - **Turntable Orbit (360 deg)**: Set **Shots** (`2..36`), **Start Deg**, and either **Auto Radius & Height from Scene Bounds** or manual **Radius** and **Height Y**.
- **Resolution & Output**
  - Pick a resolution preset (`1280 x 720 (HD)`, `1920 x 1080 (Full HD)`, `1024 x 1024 (Square)`, `800 x 600 (Compact)`, or `Custom`), set **Output Prefix** (default `reports/editor_shot`), click **Open Folder** to view saved PNGs in your OS file manager, and optionally adjust **Wait Frames** or **Transparent BG**.
- **Capture Shot / Cancel**
  - Launches `shot_runner.tscn` in a non-blocking Godot subprocess using the exact same CLI flags shown on the right — guaranteeing 100% WYSIWYG parity between Editor captures and AI agent CLI captures.
- **Captured Preview**
  - Displays the captured PNG right away. For multi-shot captures (turntables, multi-`--cam`, or **All Cameras**), step through every shot with **`< Prev`** and **`Next >`**.
- **Equivalent CLI Command**
  - Live-updated command line matching every UI control. Click **Copy CLI Command** to paste it straight into your terminal, CI workflow, or AI agent instructions.

---

## Complete CLI Reference

All Scene Shot Runner options come **after `--`** (Godot's user-argument separator). Engine flags like `--path`, `--quit-after`, and `--resolution` go **before `--`**.

```text
godot --path <project_dir> res://addons/scene_shot_runner/shot_runner.tscn --quit-after 600 [--resolution WxH] -- \
  --scene=<res://path/to/scene.tscn> [options]
```

| Flag | Default | Description |
| :--- | :--- | :--- |
| `--scene=<path>` | *(required)* | Target scene to instantiate and capture (e.g. `res://demo/demo_scene.tscn`). |
| `--out=<prefix>` | `reports/shot` | Output path prefix without `.png` (trailing `.png` is stripped if passed). Relative paths resolve under `res://`; `res://`, `user://`, and absolute OS paths are also supported. Parent directories are created automatically. |
| `--cam=x,y,z` | *(none)* | Repeatable. Moves the active `Camera3D` to each `(x,y,z)` position and saves `<out>_1.png` .. `<out>_N.png`. Spawns a fallback `Camera3D` if the scene has none. |
| `--cam-node=<name\|all>` | *(none)* | Switches to a named `Camera3D` (by node path or case-insensitive name) and saves `<out>.png`. Pass `all` to capture every `Camera3D` in the scene as `<out>_<CameraName>.png`. |
| `--look-at=x,y,z` | *(none)* | Points the camera at world coordinate `(x,y,z)` (safely handles vertical top-down angles without up-vector errors). |
| `--fov=<degrees>` | *(keep)* | Overrides `Camera3D.fov` (valid range: `1` to `179`). |
| `--auto-frame` | `false` | Fits all visible 3D geometry in the scene into a 3/4 hero framing. |
| `--padding=<factor>` | `1.25` | Framing margin multiplier for `--auto-frame` and auto `--turntable` distance. |
| `--turntable=<N>` | `0` | Captures `N` evenly spaced 360-degree orbit shots saved as `<out>_turn_01.png` .. `<out>_turn_NN.png`. |
| `--center=x,y,z` | *(auto AABB)* | Orbit target center for `--turntable`. |
| `--radius=<float>` | *(auto AABB)* | Horizontal orbit radius for `--turntable`. |
| `--height=<float>` | *(auto AABB)* | Camera world Y height for `--turntable`. |
| `--start-angle=<deg>` | `35` | Starting azimuth angle in degrees for `--turntable`. |
| `--size=WxH` | *(window)* | Ensures output PNG dimensions match `WxH` (e.g. `1280x720`). Pair with `--resolution WxH` before `--` for native window sizing. |
| `--wait-frames=<N>` | `5` | Number of process frames to render after loading the scene before the first capture. |
| `--settle-frames=<N>` | `3` | Number of process frames to render after each camera move. |
| `--transparent` | `false` | Enables `Viewport.transparent_bg = true` (useful for isolated asset renders with no sky). |
| `--help`, `-h` | — | Prints CLI usage text and exits with code `0` (works even with `--headless`). |

### Common CLI Recipes

**1. Capture a specific named camera (`CameraTopDown`):**
```powershell
.\scripts\capture_demo.ps1 -Godot "D:\Godot_v4.7.2-stable_win64.exe" -Out "reports/topdown" -ExtraArgs @("--cam-node=CameraTopDown")
```

![Demo Coastal Lighthouse Diorama — Named Top-Down Camera Capture](docs/demo_topdown.png)

**2. Capture every `Camera3D` in the demo scene (`CameraHero`, `CameraFront`, `CameraTopDown`, `CameraCloseUp`):**
```powershell
.\scripts\capture_demo.ps1 -Godot "D:\Godot_v4.7.2-stable_win64.exe" -Out "reports/all_cams" -ExtraArgs @("--cam-node=all")
```

**3. Capture 2 custom angles looking at the same focal point:**
```powershell
.\scripts\capture_demo.ps1 -Godot "D:\Godot_v4.7.2-stable_win64.exe" -Out "reports/angles" -ExtraArgs @(
  "--cam=10.4,7.2,11.4", "--cam=-10.4,7.2,-11.4", "--look-at=0,2.4,0"
)
```

**4. Capture a 4-angle 360-degree turntable (auto-framed from scene bounds):**
```powershell
.\scripts\capture_demo.ps1 -Godot "D:\Godot_v4.7.2-stable_win64.exe" -Out "reports/orbit" -ExtraArgs @("--turntable=4")
```

**5. Auto-frame a standalone 3D prop scene that has no `Camera3D`:**
```powershell
.\scripts\capture_demo.ps1 -Godot "D:\Godot_v4.7.2-stable_win64.exe" -Scene "res://demo/demo_scene.tscn" -Out "reports/auto" -ExtraArgs @("--auto-frame")
```

**6. Print CLI help (fast, headless-safe):**
```powershell
Start-Process -FilePath "D:\Godot_v4.7.2-stable_win64.exe" -Wait -PassThru -NoNewWindow -ArgumentList @(
  "--path", ".", "--headless", "res://addons/scene_shot_runner/shot_runner.tscn", "--quit-after", "600", "--", "--help"
)
```

---

## Using With AI Coding Agents

If your AI agent modifies `.tscn` layouts, 3D props, lighting, or UI, give it a short visual-verification rule in your `AGENTS.md` / system instructions:

```markdown
## Visual Verification with Scene Shot Runner
After editing a scene, capture a real screenshot and inspect the PNG before finishing:
- Always include `--quit-after 600` and do NOT pass `--headless` (GPU rendering requires a window).
- On Windows PowerShell, invoke Godot with `Start-Process -Wait` or use `scripts/capture_demo.ps1` so the PNG finishes writing before reading it.
- Example:
  godot --path . res://addons/scene_shot_runner/shot_runner.tscn --quit-after 600 --resolution 1280x720 -- \
    --scene=res://path/to/edited_scene.tscn --out=reports/verify_shot --auto-frame --size=1280x720
```

Tip: Open the **Shot Runner** bottom panel in Godot, dial in the exact angle you want your agent to check, click **Copy CLI Command**, and paste it directly into your prompt!

---

## Running the Automated Tests

The included Godot 4.7 test suite (`res://tests/test_shot_runner.tscn`) runs 62 checks covering CLI parsing/validation, `PackedScene.get_state()` camera discovery, `--help` / `--headless` error guards, and **real end-to-end GPU PNG captures** (default camera, multi-`--cam` + `--look-at`, `--cam-node`, `--auto-frame`, and `--turntable=3`) verifying exact output dimensions, non-blank pixel variance, and visual differences across camera angles.

**Windows PowerShell 5.1:**
```powershell
Start-Process -FilePath "D:\Godot_v4.7.2-stable_win64.exe" -Wait -PassThru -NoNewWindow -ArgumentList @(
  "--path", ".", "--headless", "res://tests/test_shot_runner.tscn", "--quit-after", "1200"
)
```

**Console Godot binary / macOS / Linux:**
```bash
godot --path . --headless res://tests/test_shot_runner.tscn --quit-after 1200
```

Expect `ALL TESTS PASSED (62/62)` and exit code `0`. *(The test harness itself runs cleanly under `--headless` while spawning windowed child `shot_runner.tscn` processes for real GPU captures.)*

---

## Project Layout

```text
godot-scene-shot-runner/
├── addons/
│   └── scene_shot_runner/
│       ├── plugin.cfg                  # Godot Asset-Library-ready plugin manifest
│       ├── plugin.gd                   # EditorPlugin registering the "Shot Runner" bottom panel
│       ├── shot_runner.tscn            # CLI entry scene
│       ├── scene_shot_runner.gd        # Core capture engine (single, multi-cam, named, auto-frame, turntable)
│       ├── shot_runner_config.gd       # Shared CLI arg parser, validator, and command builder
│       └── editor/
│           └── shot_runner_dock.gd     # Bottom-panel Editor UI with live PNG preview & CLI copy
├── demo/
│   ├── demo_scene.tscn                 # Stylized 3D lighthouse diorama with 4 named Camera3D presets
│   └── demo_scene.gd                   # Optional interactive 1-4 camera switcher when running the demo
├── docs/
│   ├── demo_hero.png                   # Captured hero screenshot shown in README
│   └── demo_topdown.png                # Captured top-down screenshot shown in README
├── scripts/
│   └── capture_demo.ps1                # Convenience Windows PowerShell capture wrapper
├── tests/
│   ├── test_shot_runner.tscn           # Automated test suite entry scene
│   └── test_shot_runner.gd             # 62 unit + end-to-end GPU screenshot verification assertions
├── icon.svg
├── LICENSE                             # MIT License
├── project.godot                       # Godot 4.7 GL Compatibility project (plugin enabled)
└── README.md
```

---

## Troubleshooting FAQ

### Why does `--headless` fail when taking screenshots?
Godot's `--headless` flag disables the display server and selects the **dummy renderer**, which allocates no GPU framebuffer (`DisplayServer.get_name() == "headless"`). Scene Shot Runner detects this immediately and exits with code `2` and an explanation.
- **On Windows / macOS / Linux desktop**: Omit `--headless` and keep `--quit-after 600` so the window closes automatically as soon as the PNG is saved.
- **On headless Linux CI / containers**: Run windowed under a virtual framebuffer such as Xvfb (`Xvfb :99 -screen 0 1280x720x24 &` with `DISPLAY=:99`).

### Why did Windows PowerShell finish before my PNG appeared?
The standard Windows executable (`Godot_v4.7.2-stable_win64.exe`) is a GUI-subsystem binary, so invoking it directly in PowerShell can return immediately while Godot is still rendering in the background. Use one of:
- `Start-Process -FilePath ... -Wait -PassThru -NoNewWindow -ArgumentList ...`
- The companion console executable (`Godot_v4.7.2-stable_win64_console.exe`)
- The included `.\scripts\capture_demo.ps1` wrapper.

### Why should I always pass `--quit-after 600`?
If a target scene contains a runtime error or an infinite `await`, `--quit-after 600` guarantees Godot terminates automatically after 600 frames instead of leaving a stranded window open during automated runs.

### What if my 3D scene has no `Camera3D`?
No problem. When a scene contains 3D geometry (`GeometryInstance3D`) and has no active `Camera3D`, Scene Shot Runner automatically spawns a temporary `Camera3D` and frames the scene bounds (unless you explicitly supplied `--cam` coordinates). For pure 2D / `Control` scenes, no 3D camera is added and the 2D viewport is captured directly.

### Why do my screenshots look slightly incomplete on complex scenes?
Scenes with asynchronous `_ready()` setup, procedural geometry, or slow shader compilation may need a few extra frames before capture. Pass `--wait-frames=10` (or higher) and `--settle-frames=5`.

---

## License

Released under the [MIT License](LICENSE).

# Guide 3: Spotlight Cinematics & Automated Player Tutorials

Combine **NeuralBridge Lens** (`play_camera_spline` + `capture_clean_screenshot`) with your AI assistant to record smooth HUD-free spotlight flythroughs and turn your captured images directly into polished player documentation.

`play_camera_spline` smoothly moves the client camera through an ordered list of `(x, y, z, targetX, targetY, targetZ)` keyframes using **Catmull-Rom interpolation** tick-by-tick on `ClientTickEvent`, automatically hiding the HUD for the entire sequence.

---

## Prerequisites

- **Installed modules:** `neuralbridge-core` + `neuralbridge-lens`
- **Recording software (for video):** OBS Studio, ShadowPlay, or any screen recorder capturing your Minecraft window
- **AI client:** A multimodal assistant (such as Claude or Gemini) capable of reading the PNGs generated in `neuralbridge_media/`

---

## Step-by-Step Workflow

### Step 1: Capture Keyframe Reference Shots

First, capture a clean screenshot at each visual angle you plan to feature in the tutorial (and confirm your coordinates look good before recording).

**Copy-paste prompt:**

> My factory floor is centered at `(10.5, 65.0, 10.5)`. Capture 3 reference PNGs using `capture_clean_screenshot`:
> 1. `tut_01_overview.png` from `(20.0, 74.0, 20.0)` looking at `(10.5, 65.0, 10.5)`
> 2. `tut_02_input.png` from `(14.0, 66.5, 13.5)` looking at `(10.5, 64.5, 10.5)`
> 3. `tut_03_output.png` from `(7.0, 66.5, 7.5)` looking at `(10.5, 64.5, 10.5)`
>
> List the absolute file paths returned.

---

### Step 2: Plan and Play a Smooth Curved Camera Spline

When you're ready to record your spotlight clip, start your screen recorder (e.g., OBS) and ask your AI assistant to execute a smooth curved orbit around your build using `play_camera_spline`.

**Copy-paste prompt:**

> Call `play_camera_spline` with `durationSeconds: 12` to fly a smooth curved arc around my build at `(10.5, 65.0, 10.5)` using these 5 keyframes:
> 1. `(20.0, 72.0, 20.0)` → `(10.5, 65.0, 10.5)` (wide establishing shot)
> 2. `(18.0, 69.0, 10.5)` → `(10.5, 65.0, 10.5)` (sweeping right)
> 3. `(13.0, 66.5, 4.0)` → `(10.5, 65.0, 10.5)` (low rear-side pass)
> 4. `(5.0, 68.0, 10.5)` → `(10.5, 65.0, 10.5)` (rising left arc)
> 5. `(10.5, 71.0, 19.0)` → `(10.5, 65.0, 10.5)` (closing front hero shot)

**Tools called:**
- `play_camera_spline` (`keyframes`, `durationSeconds`)

> **Tip:** `play_camera_spline` requires at least **2 keyframes** and `durationSeconds > 0`. Using 4–6 evenly spaced keyframes around your target produces silky Catmull-Rom arcs without sudden turns.

---

### Step 3: Verify Playback Status

If you want to confirm when the spline finishes (or verify the HUD is restored before triggering another tool), check client status:

**Copy-paste prompt:**

> Call `lens_client_status` to verify whether the camera spline playback has completed and the HUD is visible again.

---

### Step 4: Generate Player Documentation from Your Captures

Now feed the absolute paths of the PNGs from `neuralbridge_media/` to Claude or Gemini (or ask your coding agent to read them directly from disk) and generate a ready-to-publish player guide or wiki page.

**Copy-paste prompt:**

> Look at the three screenshots I just captured in `neuralbridge_media/`:
> - `tut_01_overview.png`
> - `tut_02_input.png`
> - `tut_03_output.png`
>
> Using what you see in those images, write a concise player-facing Markdown tutorial for my CurseForge/Modrinth page titled **"Getting Started with the Crusher"**:
> - Include an **Overview** section referencing `tut_01_overview.png`.
> - Add a **Step 1: Input & Power Setup** section referencing `tut_02_input.png`.
> - Add a **Step 2: Output Automation** section referencing `tut_03_output.png`.
> - Keep the tone clear and approachable for survival players.

---

## Ideas for Reuse

- **Release changelogs:** Script a 10-second orbit of every new multiblock or biome added in an update.
- **Documentation regression checks:** Re-run the exact same `capture_clean_screenshot` coordinates after texture or model updates to refresh your Modrinth gallery in seconds.
- **Interactive wiki pages:** Pair `inspect_block` output from Probe with `capture_clean_screenshot` images from Lens so your AI documents both the *visual* setup and the *exact* energy/item I/O faces accurately.

---

## Related Guides

- [Guide 1: Testing and Debugging Your Mod with NeuralBridge Probe](guide-1-probe-debugging.md)
- [Guide 2: Clean CurseForge & Modrinth Screenshots with NeuralBridge Lens](guide-2-clean-screenshots.md)

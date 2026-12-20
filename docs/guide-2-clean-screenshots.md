# Guide 2: Clean CurseForge & Modrinth Screenshots with NeuralBridge Lens

**NeuralBridge Lens** (`neuralbridge-lens`) is a 100% client-side module that automates camera framing and clean image capture. It teleports the camera to an exact position, calculates precise yaw/pitch toward a target coordinate, **hides the HUD automatically**, waits 2 client ticks for rendering to settle, saves a PNG into `neuralbridge_media/`, and restores the HUD.

Use this workflow to produce crisp, repeatable hero shots and gallery images for CurseForge, Modrinth, and README pages.

---

## Prerequisites

- **Installed modules:** `neuralbridge-core` + `neuralbridge-lens` (optional: `neuralbridge-probe` if you want the AI to set time/weather or place blocks first)
- **Game state:** Singleplayer world loaded with your build/machine in view
- **Output folder:** `<minecraft-instance>/neuralbridge_media/`

---

## Step-by-Step Workflow

### Step 1: Check Client Camera Status

Before taking shots, make sure a world is loaded, check the viewport dimensions, and verify no camera spline playback is already running.

**Copy-paste prompt:**

> Call `lens_client_status` to confirm my Minecraft client has a world loaded, check the viewport resolution, and verify that HUD hiding and camera playback are idle.

**Tools called:**
- `lens_client_status`

---

### Step 2: Set the Scene (Optional, with Probe)

If you also have **NeuralBridge Probe** installed, let your assistant freeze daylight and clear the weather so every gallery screenshot has consistent lighting.

**Copy-paste prompt:**

> Using `run_mc_command`, set the time to noon (`time set 6000`), clear the weather (`weather clear`), and disable the daylight cycle (`gamerule doDaylightCycle false`) so lighting stays consistent across all screenshots.

**Tools called:**
- `run_mc_command`

---

### Step 3: Capture a High-Angle Hero Shot

Frame your machine or structure from an elevated three-quarter angle (high-angle / bird's-eye view) and save it directly into `neuralbridge_media/`.

Suppose your machine sits at `(10, 64, 10)`:

**Copy-paste prompt:**

> Use `capture_clean_screenshot` to take a high-angle hero shot of my machine centered at `targetX: 10.5, targetY: 65.0, targetZ: 10.5`:
> - Camera position: `x: 16.5, y: 70.0, z: 16.5`
> - Filename: `crusher_hero_angle.png`
>
> Then return the absolute file path where it was saved so I can open it from `neuralbridge_media/`.

**Tools called:**
- `capture_clean_screenshot` (`x`, `y`, `z`, `targetX`, `targetY`, `targetZ`, `filename`)

> **Note:** The `.png` extension is appended automatically if omitted. All captures are saved inside `neuralbridge_media/` in your Minecraft game/instance directory.

---

### Step 4: Capture a Multi-Angle Gallery Set

Generate a cohesive set of listing images—front close-up, high-angle overview, and rear cabling view—in one prompt.

**Copy-paste prompt:**

> Take 3 clean screenshots of my setup centered at `(10.5, 65.0, 10.5)` using `capture_clean_screenshot`:
> 1. `gallery_01_front.png` — eye-level front shot from `(10.5, 65.5, 15.5)`
> 2. `gallery_02_topdown.png` — high-angle overview from `(16.0, 72.0, 16.0)`
> 3. `gallery_03_back.png` — rear/side view showing pipes and wiring from `(5.5, 66.5, 5.5)`
>
> Return the absolute path of each PNG inside `neuralbridge_media/`.

---

## Retrieving Your Screenshots

- Each `capture_clean_screenshot` call returns the **absolute path** to the saved PNG file.
- In a standard development workspace, look in `run/neuralbridge_media/`.
- In a launcher instance (Prism, Modrinth App, CurseForge), look in `<instance-dir>/neuralbridge_media/`.

### Tips for Storefront-Ready Captures

- Use a **16:9** Minecraft window resolution (e.g., `1920x1080` or `1280x720`) before running captures.
- Aim `targetY` slightly above the block's base coordinate (e.g., `blockY + 0.5` or `blockY + 1.0`) for balanced vertical framing.
- Avoid placing the camera inside solid blocks; leave at least 2–3 blocks of clearance behind the eye coordinate.

---

## Related Guides

- [Guide 1: Testing and Debugging Your Mod with NeuralBridge Probe](guide-1-probe-debugging.md)
- [Guide 3: Spotlight Cinematics and Player Tutorials](guide-3-cinematics-and-docs.md)

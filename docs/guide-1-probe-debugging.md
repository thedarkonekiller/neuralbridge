# Guide 1: Testing and Debugging Your Mod with NeuralBridge Probe

**NeuralBridge Probe** (`neuralbridge-probe`) gives your AI assistant direct, main-thread access to server diagnostics, mod registries, block/capability inspection, command execution, and recent runtime logs.

Use this workflow to catch registration bugs, verify energy/item/fluid capabilities, and diagnose crashes without alt-tabbing between your IDE and Minecraft.

---

## Prerequisites

- **Installed modules:** `neuralbridge-core` + `neuralbridge-probe`
- **Game state:** Singleplayer world loaded (or local NeoForge dev server running)
- **MCP endpoint:** `http://127.0.0.1:25580/mcp`

---

## Step-by-Step Workflow

### Step 1: Verify Connectivity and Discover Your Mod's Registries

Start by confirming the MCP server is responsive and inspecting every block, item, fluid, and BlockEntity registered under your `modId`.

**Copy-paste prompt:**

> Check that NeuralBridge is connected using `ping`, then call `probe_server_status` to confirm the server is running smoothly. Next, run `list_mod_registries` with `modId: "my_mod"` and summarize all registered blocks, items, fluids, and BlockEntity types. Flag anything that looks missing or misnamed.

**Tools called:**
- `ping`
- `probe_server_status`
- `list_mod_registries` (`modId`)

---

### Step 2: Place a Test Block and Power It Up

Use `run_mc_command` to clear a flat test pad, place your machine at known coordinates, and optionally insert a fuel/item or place a power source next to it.

**Copy-paste prompt:**

> Using `run_mc_command` in `minecraft:overworld`, place `my_mod:crusher` at `10 64 10` (use `setblock 10 64 10 my_mod:crusher replace`). Then insert 16 `minecraft:iron_ore` into it or run a quick `/data` or test setup command if needed. Confirm the command output.

**Tools called:**
- `run_mc_command` (`command`, optional `dimension`)

> **Tip:** Commands run on the server main thread with `OWNER` permissions, and a leading `/` is optional.

---

### Step 3: Inspect State, Capabilities, and BlockEntity NBT

Check whether your block exposes the expected NeoForge transfer capabilities (Energy, Item, Fluid), verify its live BlockEntity NBT, and inspect DataComponents.

**Copy-paste prompt:**

> Call `inspect_block` at `x: 10, y: 64, z: 10` in `minecraft:overworld` with `side: "all"`. Check:
> 1. The exact block state and properties.
> 2. Whether Energy, Item, and Fluid capabilities are exposed on each face (and unsided).
> 3. The current BlockEntity NBT (stored energy, progress, inventory slots).
> 4. Any DataComponents attached.
>
> Report any mismatch with what a crusher block should expose.

**Tools called:**
- `inspect_block` (`x`, `y`, `z`, optional `dimension`, optional `side`: `"all"` | `"unsided"` | `"down"` | `"up"` | `"north"` | `"south"` | `"west"` | `"east"`)

---

### Step 4: Read Recent Warnings, Errors, and Crashes

After interacting with the block or triggering a recipe/tick, inspect the recent Log4j2 ring buffer (up to the last 40 `WARN`, `ERROR`, and `FATAL` entries).

**Copy-paste prompt:**

> Call `get_recent_logs` with `level: "ERROR"` and `limit: 20`. If any stack traces or errors mention `my_mod`, pinpoint the exact root cause and propose a fix. If there are no errors, check `level: "WARN"` to catch missing models, textures, or loot tables.

**Tools called:**
- `get_recent_logs` (optional `level`: `"ALL"` | `"WARN"` | `"ERROR"` | `"FATAL"`, optional `limit`: `1..40`)

---

## One-Shot Automated Smoke Test Prompt

Once you're comfortable with the tools, you can run the whole check in a single prompt:

> Run a smoke test on `my_mod`:
> 1. Call `list_mod_registries` for `my_mod`.
> 2. Place `my_mod:crusher` at `10 64 10` using `run_mc_command`.
> 3. Inspect `10 64 10` with `inspect_block` (`side: "all"`) and verify its Energy/Item capabilities and NBT.
> 4. Call `get_recent_logs` (`level: "ALL"`, `limit: 40`) and report any warnings or errors introduced during the test.
> Give me a concise pass/fail checklist at the end.

---

## Related Guides

- [Guide 2: Clean CurseForge & Modrinth Screenshots with NeuralBridge Lens](guide-2-clean-screenshots.md)
- [Guide 3: Spotlight Cinematics and Player Tutorials](guide-3-cinematics-and-docs.md)

# NeuralBridge

**NeuralBridge** is a modular NeoForge ecosystem that embeds a local **Model Context Protocol (MCP)** Streamable HTTP server directly inside Minecraft, letting AI coding assistants and agents inspect, probe, and film your live game world.

> **Supported Versions:** Minecraft **1.21.1**, **26.1.2**, and **26.2** (NeoForge)
>
> **Current modules (same on all three):** Core **0.2.0**, Probe **0.5.0**, Lens **0.4.1**

---

## Modules

| Module | Description |
| :--- | :--- |
| **NeuralBridge Core** (`neuralbridge-core`) | Embedded local Streamable HTTP MCP server (`http://127.0.0.1:25580/mcp`), main-thread dispatcher, public tool registration API (`RegisterMcpToolsEvent`), and health check tool. |
| **NeuralBridge Probe** (`neuralbridge-probe`) | Inspection and control tools: run commands, inspect blocks, capabilities and NBT, place schematics, read recent logs. On a client, also play as the player does: use blocks, click in menus, move the mouse, read tooltips and sounds. |
| **NeuralBridge Lens** (`neuralbridge-lens`) | Client-side camera & capture tools: clean screenshots (HUD hidden), camera paths and orbits, MP4 recording, frame sequences and image comparison. |

The **[NeuralBridge Test Kit](testkit/README.md)** (`testkit/`) uses Probe and Lens to automate in-game test cases of your own mod with a real client. Start with [Guide 4](docs/guide-4-automated-ingame-testing.md).

---

## MCP Client Configuration

By default, NeuralBridge binds strictly to local loopback:

```
http://127.0.0.1:25580/mcp
```

You can customize `host`, `port`, `endpoint`, `executionTimeoutSeconds`, and `keepAliveSeconds` in the `neuralbridge_core` NeoForge config.

### Claude Desktop / Antigravity / Cursor

Add the following entry to your MCP client configuration file:

```json
{
  "mcpServers": {
    "neuralbridge": {
      "url": "http://127.0.0.1:25580/mcp"
    }
  }
}
```

> **Note:** For clients that use `serverUrl` or `httpUrl` instead of `url`, replace the key accordingly (e.g., `"serverUrl": "http://127.0.0.1:25580/mcp"`).

---

## Available MCP Tools (57)

A client with all three modules exposes 57 tools. A dedicated server exposes 15: `ping` and the 14 Probe tools of the first two tables.

> **Security:** Probe runs commands with owner rights. Keep the server on `127.0.0.1` and never put Probe on a public server.

### Core (1)

| Tool | Description |
| :--- | :--- |
| `ping` | Check the connection to the MCP server and that the game answers. |

### Probe: world and server (10)

| Tool | Description |
| :--- | :--- |
| `probe_server_status` | Server type, tick count, player count and running state. |
| `run_mc_command` / `run_mc_commands` | Run one command, or an ordered batch of up to 100, with owner rights, and return the output. |
| `inspect_block` | Block state, energy/item/fluid and other block capabilities, NBT and data components at a position. |
| `scan_region` | List the blocks of a region (up to 32,768 blocks). |
| `list_mod_registries` | Blocks, items, fluids and block entity types registered by a mod. |
| `get_player_status` / `teleport_entity` / `get_entities_in_radius` | Read a player's state, move a player or entity, list nearby entities. |
| `get_recent_logs` | Up to the last 40 `WARN`, `ERROR` and `FATAL` log entries. |

### Probe: schematics (4)

| Tool | Description |
| :--- | :--- |
| `list_schematics` / `place_schematic` | List and place `.schem`, `.litematic` and `.nbt` files, at once or layer by layer. |
| `schematic_job_status` / `cancel_schematic` | Follow or cancel a progressive placement. |

### Probe: real client (30, client only)

| Tool | Description |
| :--- | :--- |
| `client_world_load` / `client_world_leave` / `client_server_connect` | Create, load or leave a world, join a server. |
| `client_use_block` / `client_break_block` / `client_use_item` / `client_select_hotbar` | Act in the world as the player. |
| `client_open_inventory` / `client_screen_info` / `client_close_screen` | Open, describe and close a screen. |
| `client_click_slot` / `client_click_widget` / `client_click_screen` / `client_scroll` / `client_type_text` / `client_key_press` | Use the open screen. |
| `client_input_begin` / `client_input_end` | Start and end a simulated mouse and keyboard session inside the game. |
| `client_mouse_move` / `client_mouse_button` / `client_mouse_drag` / `client_mouse_scroll` / `client_key` / `client_look_at` | Hover, click, drag, scroll, hold keys and aim, through Minecraft's own input handlers. |
| `client_get_tooltip` / `client_get_sounds` | Read the last tooltip and the sounds played. |
| `client_perf_sample` / `client_reload_resources` | Measure frame times, reload resource packs. |
| `client_send_payload` | Send one of a mod's own packets to check that the server validates it (singleplayer and loopback servers only). |
| `client_screenshot` | Capture what the player sees, open screen included. |

### Lens (12, client only)

| Tool | Description |
| :--- | :--- |
| `lens_client_status` | Client, camera and recording state. |
| `capture_clean_screenshot` | Screenshot from a chosen position, HUD hidden. |
| `lens_capture_sequence` / `lens_compare_images` | Capture 2 to 64 frames at a fixed tick interval, measure the pixels that changed between images. |
| `play_camera_spline` / `orbit_camera` | Play a smooth camera path or an orbit; an orbit can also be recorded. |
| `record_camera_spline` / `recording_status` / `stop_recording` | Record a camera path to MP4 (needs FFmpeg). |
| `save_camera_preset` / `load_camera_preset` / `list_camera_presets` | Store and replay camera paths. |

---

## Guides & Tutorials

Step-by-step workflows with ready-to-copy prompts:

1. [Guide 1: Testing and Debugging Your Mod with NeuralBridge Probe](docs/guide-1-probe-debugging.md) — List registries, place test blocks, inspect Energy/Item/Fluid capabilities & NBT with `inspect_block`, and read crashes with `get_recent_logs`.
2. [Guide 2: Clean CurseForge & Modrinth Screenshots with NeuralBridge Lens](docs/guide-2-clean-screenshots.md) — Frame high-angle HUD-free hero shots with `capture_clean_screenshot` and retrieve PNGs from `neuralbridge_media/`.
3. [Guide 3: Spotlight Cinematics & Automated Player Tutorials](docs/guide-3-cinematics-and-docs.md) — Fly smooth Catmull-Rom arcs with `play_camera_spline` and turn your captures into player documentation with Claude/Gemini.
4. [Guide 4: Automated In-Game Testing with the NeuralBridge Test Kit](docs/guide-4-automated-ingame-testing.md) — Install the kit in your mod, write a test sheet, run a campaign with Claude Code, read the results, and know what still needs a person.

---

## Issues & Feedback

Found a bug or have a feature request? Please open an issue using the provided templates in `.github/ISSUE_TEMPLATE/`:

- [Bug Report](../../issues/new?template=bug_report.yml)
- [Feature Request](../../issues/new?template=feature_request.yml)

Questions? Ask on [Discord](https://thedok-projects.com/discord), in French or English.

---

## License

This project's documentation and public metadata are licensed under the [MIT License](LICENSE).

# NeuralBridge

**NeuralBridge** is a modular NeoForge ecosystem that embeds a local **Model Context Protocol (MCP)** Streamable HTTP server directly inside Minecraft, letting AI coding assistants and agents inspect, probe, and film your live game world.

> **Supported Versions:** NeoForge **1.21.1**, **26.1**, and **26.2**

---

## Modules

| Module | Description |
| :--- | :--- |
| **NeuralBridge Core** (`neuralbridge-core`) | Embedded local Streamable HTTP MCP server (`http://127.0.0.1:25580/mcp`), main-thread dispatcher, public tool registration API (`RegisterMcpToolsEvent`), and health check tool. |
| **NeuralBridge Probe** (`neuralbridge-probe`) | Server/client diagnostics & introspection tools: execute Minecraft commands, inspect block states/NBT, list mod registries, read recent logs, and probe server status. |
| **NeuralBridge Lens** (`neuralbridge-lens`) | Client-side camera & capture tools: clean screenshots (HUD hidden) and smooth camera spline playback for showcases and visual verification. |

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

## Available MCP Tools (9)

### Core
1. `ping` — Verify connectivity to the embedded MCP server and report runtime status.

### Probe
2. `probe_server_status` — Retrieve server status (TPS, MSPT, player count, loaded dimensions, etc.).
3. `run_mc_command` — Execute a Minecraft command on the server main thread and return its output.
4. `inspect_block` — Inspect block state, properties, and block entity data at specific coordinates.
5. `list_mod_registries` — List registered mod entries across Minecraft/NeoForge registries.
6. `get_recent_logs` — Fetch recent log lines captured from the game runtime.

### Lens
7. `lens_client_status` — Query client camera/rendering status and active Lens state.
8. `capture_clean_screenshot` — Capture a clean screenshot of the current game view.
9. `play_camera_spline` — Play a smooth interpolated camera spline path across waypoints.

---

## Guides & Tutorials

Step-by-step workflows with ready-to-copy prompts:

1. [Guide 1: Testing and Debugging Your Mod with NeuralBridge Probe](docs/guide-1-probe-debugging.md) — List registries, place test blocks, inspect Energy/Item/Fluid capabilities & NBT with `inspect_block`, and read crashes with `get_recent_logs`.
2. [Guide 2: Clean CurseForge & Modrinth Screenshots with NeuralBridge Lens](docs/guide-2-clean-screenshots.md) — Frame high-angle HUD-free hero shots with `capture_clean_screenshot` and retrieve PNGs from `neuralbridge_media/`.
3. [Guide 3: Spotlight Cinematics & Automated Player Tutorials](docs/guide-3-cinematics-and-docs.md) — Fly smooth Catmull-Rom arcs with `play_camera_spline` and turn your captures into player documentation with Claude/Gemini.

---

## Issues & Feedback

Found a bug or have a feature request? Please open an issue using the provided templates in `.github/ISSUE_TEMPLATE/`:

- [Bug Report](../../issues/new?template=bug_report.yml)
- [Feature Request](../../issues/new?template=feature_request.yml)

---

## License

This project's documentation and public metadata are licensed under the [MIT License](LICENSE).

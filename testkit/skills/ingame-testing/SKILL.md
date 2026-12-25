---
name: ingame-testing
description: Use when asked to test a NeoForge mod in game, to run an in-game test sheet or beta campaign, or to check a block, item, GUI, sound or render in a running Minecraft, in a project that has testkit.json or the nb-server / nb-client1 MCP servers.
---

# In-game testing (NeuralBridge Test Kit)

A case passes only on evidence taken from the running game, in this session. Source code, a successful build or a unit test is not evidence.

The bench: a dedicated server and one or two real clients, each with its own NeuralBridge MCP server. The `client_*` tools act as the player does. `testkit.json` at the project root describes the bench; `testkit/README.md` lists its fields.

## Start the bench

1. **Prepare** the instances, in PowerShell:

   ```powershell
   powershell -ExecutionPolicy Bypass -File testkit/scripts/nb-setup.ps1 -Profile bare
   ```

   `bare` = no third-party mod; other profiles are declared in testkit.json.

   If testkit.json has `modJars`, build those mods first (the jar task of the project; its CLAUDE.md or README may name it). The script copies the jars that are there, however old: a stale jar tests old code.

   The server needs the Minecraft EULA. Add `-AcceptEula` only after the user has said, in this conversation, that they accept https://aka.ms/MinecraftEULA; asking for tests is not accepting it. Until then, run what needs no server with `-Instances client1` and ask.

2. **Start** each instance as its own background command: `./gradlew runQaServer`, `./gradlew runQaClient1` (and `runQaClient2` with `"clients": 2`); prefix with `runProject` of testkit.json if it has one (`:mymod:runQaClient1`). A run ends only when its game closes, so never wait for it in the foreground. The first launch downloads for several minutes; `--offline` works afterwards.

   No `runQa*` task means the `build.gradle` of the game project lacks this line, after its `net.neoforged.moddev` plugin: `apply from: "$rootDir/testkit/gradle/nb-testkit.gradle"`. Ask before adding it.

3. **Wait** until `ping` answers: ports 25580 (server), 25581 (client1), 25582 (client2), unless `ports` says otherwise. If the run exits instead, read `logs/latest.log` and `crash-reports/` of the instance.

Instance folders are `<qaRoot>/server`, `client1`, `client2` (`qaRoot` defaults to `../_qa-run/<minecraftVersion>`): logs, config, and captures in `neuralbridge_media/`. INFO lines are only in `logs/latest.log`: `get_recent_logs` returns warnings and errors.

**Call the tools** through the MCP servers `nb-server`, `nb-client1`, `nb-client2`. The game was probably closed when the session started: calling a tool by name (`mcp__nb-client1__ping`) reconnects. Without them, use `testkit/scripts/nb-call.ps1 -Port 25581 -Tool <name|list> -Arguments '<json>'` from a PowerShell prompt, after `Set-ExecutionPolicy -Scope Process Bypass` if scripts are blocked (`powershell -File` strips the JSON quotes).

**Enter a world.** Solo: `client_world_load {"name": "<new name>"}` creates a flat creative world with cheats (`"preset": "default"` for worldgen). A name already used reopens that world as it was left and ignores those settings: use a new name for each campaign and check `created: true` in the answer. `config/` also survives between runs: delete the mod's config files before a first-start case. The server tools then answer on client1 itself. Dedicated server: `client_server_connect` on the client (127.0.0.1:25565), server tools on `nb-server`. "Restart" cases: `client_world_leave` then load again.

## Which tool

| To check or do | Tools |
| --- | --- |
| Set the scene: blocks, items, position | `run_mc_command(s)`, `teleport_entity` |
| Block state, energy / items / fluids, other capabilities, NBT | `inspect_block` |
| Areas, entities, registered content | `scan_region`, `get_entities_in_radius`, `list_mod_registries` |
| Place, use, break, hold | `client_select_hotbar`, `client_use_block`, `client_use_item`, `client_break_block` |
| Menus | `client_open_inventory`, `client_screen_info`, `client_click_slot` (`QUICK_MOVE` = shift-click), `client_click_widget`, `client_type_text`, `client_close_screen` |
| Hover, drag, held keys or buttons, exact aim, anything listening to real input (JEI, EMI, guide keys) | `client_input_begin`, then `client_mouse_move` / `_button` / `_drag` / `_scroll`, `client_key`, `client_look_at`, then `client_input_end` |
| Tooltip text (check `onScreen`) | `client_get_tooltip` |
| Sounds: note `currentTick`, act, read with `sinceTick` | `client_get_sounds` |
| Frame rate, resource reload | `client_perf_sample`, `client_reload_resources` |
| The server rejects a forged packet (local only) | `client_send_payload` |
| What the player sees, screens included | `client_screenshot` |
| World from a fixed camera (moves the player) | `capture_clean_screenshot` |
| Animation, flicker, shake | `lens_capture_sequence`, `lens_compare_images` |

Read an element's position with `client_screen_info` just before clicking it: toasts and lists move. With JEI and EMI both installed, only EMI shows its item list.

## One case at a time

1. **Write the pass criterion first**, before acting or capturing: value, tick count, element present, sound id, share of changed pixels above what a still scene gives.
2. Set the scene and record the state before.
3. Act through the player path (`client_*`). Writing the expected result with a command or NBT tests nothing.
4. Read the state after.
5. **"Nothing happens" needs a control** (refused action, locked slot, no duplication): first do the same action where it must work. If the control changes nothing, the case proves nothing.
6. Write the row in the results file now, not at the end.

## Statuses

Exactly these five:

| Status | Use when | Evidence column |
| --- | --- | --- |
| `OK (measured)` | criterion met, read from numbers or text | value, log line, sound entry, tooltip line |
| `OK (images)` | criterion judged on captures | path of the PNG or sheet, and what it shows |
| `KO` | criterion not met, crash, lost or duplicated item | the same, plus steps to reproduce |
| `Human` | only an ear or a feeling can decide | what was measured, and what is left to judge |
| `Blocked` | it cannot be run here, or the user ended the session first | why: missing tool, mod, EULA, impossible setup, or "not finished: <what is missing>" |

A case that can still be run has no status yet: run it, control and captures included.

A case that claims several things ("smooth animation, pleasant chime") becomes rows 4a, 4b, each with one status. There is no "partial" and no OK with a reservation: missing proof means the case is not finished, so finish it.

## Results

Test cases live in `docs/beta-tests/*.json` (format `testkit/schemas/test-sheet.schema.json`). With no sheet, write one from `testkit/templates/test-sheet.json` and show it to the user before running. Report in `docs/qa/ingame-results-<minecraftVersion>.md`, shaped like `testkit/templates/results.md`.

## Defects: record, do not fix

The campaign reports. Do not edit the mod's code, even for a one-line fix, unless the user asks: a change during the run invalidates rows already passed. Write how to reproduce and the suspected `file:line`, then go on with the next case.

## End of session

1. `client_input_end`, then `client_world_leave`.
2. Stop the processes you started, and only those: `stop` on the server, then each run by its task id. A game's Java process can outlive its Gradle task, even after `stop` with its port free: list the Java processes whose command line names both your run (`qaServer`, `qaClient1`) and your project folder, since another project may run a bench too, and stop those PIDs. Never stop Java by name.
3. Report: counts per status, KO first, then what the run did not prove.

## What the bench cannot prove

Sound quality, feel and balance (a sound is proven played, not pleasant). Z-fighting from angles that were not captured. Frame rate on other computers. Never describe a campaign as replacing human testers.

Probe runs commands with owner rights and the QA server is in offline mode: keep both on this computer.

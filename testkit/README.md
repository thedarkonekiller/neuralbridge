# NeuralBridge Test Kit

Automates in-game test cases of a NeoForge mod with a real client. It starts a dedicated server and one or two clients from your Gradle project, lets an AI agent drive them through NeuralBridge MCP tools, and records one status and one piece of evidence per case.

## Requirements

- A ModDevGradle project (`net.neoforged.moddev`, Groovy build script) for Minecraft 1.21.1, 26.1.2 or 26.2.
- Windows PowerShell 5.1. PowerShell 7 and other systems are not tested.
- NeuralBridge jars for your Minecraft version: Core 0.2.0+, Probe 0.5.0+, Lens 0.4.1+. The kit downloads nothing.
- For the `ingame-testing` skill: Claude Code. Other MCP clients can use the tools and follow the skill file by hand.

## Install

From a copy of this folder:

```powershell
powershell -ExecutionPolicy Bypass -File testkit\scripts\nb-init.ps1 -Target C:\my-mod -ModId mymod -MinecraftVersion 26.2
```

`-Target` is the root of the Gradle build. `-ExecutionPolicy Bypass` lets this one run the scripts, which Windows blocks by default. To type the shorter forms in a window, run `Set-ExecutionPolicy -Scope Process Bypass` in it first.

| Written in your project | |
| --- | --- |
| `testkit/` | the kit |
| `.claude/skills/ingame-testing/` | the method, as a Claude Code skill |
| `testkit.json` | created once, then yours |
| `.mcp.json` | the `nb-*` servers are added, other entries are not changed |

`build.gradle` and `CLAUDE.md` are never written: the script prints the lines to add.

Run it again to upgrade. It replaces the files of `testkit/` and of the skill, so do not edit them.

## First run

1. Put the NeuralBridge jars in the folder named by `neuralbridgeJars` (default `../neuralbridge-jars`).
2. Add the printed line to `build.gradle` and, for Claude Code, the printed block to `CLAUDE.md`.
3. Read the [Minecraft EULA](https://aka.ms/MinecraftEULA). If you accept it: `powershell -ExecutionPolicy Bypass -File testkit\scripts\nb-setup.ps1 -Profile bare -AcceptEula`.
4. Start a new Claude Code session in the project, approve the `nb-*` MCP servers and ask: `test my mod in game`.

The skill prepares and starts the instances itself. To do it by hand: `nb-setup.ps1`, then `gradlew runQaServer`, `gradlew runQaClient1`, each in its own terminal.

## testkit.json

Relative paths start from its folder. Schema: [`testkit.schema.json`](testkit.schema.json).

| Field | Default | |
| --- | --- | --- |
| `modId` | required | mod loaded from source by the runs |
| `minecraftVersion` | required | as written in the NeuralBridge jar names |
| `neuralbridgeJars` | required | folder of the NeuralBridge jars |
| `qaRoot` | `../_qa-run/<version>` | game folders; give each mod its own if several projects sit side by side |
| `modJars` | `build/libs` | built jars of your other mods; rebuild them before `nb-setup.ps1`, stale ones are copied as they are |
| `excludeModJars` | `[]` | mod ids of `modJars` not to copy |
| `profiles` | `{"bare": []}` | named sets of folders of third-party jars that you provide |
| `clients` | `1` | 1 or 2 |
| `ports` | 25580, 25581, 25582 | MCP ports of `server`, `client1`, `client2` |
| `runProject` | `:` | Gradle project that runs the game |

If you change `ports` or `clients` after the install, edit `.mcp.json` to match.

## Test sheets and results

A sheet is a JSON file with a campaign and its cases ([schema](schemas/test-sheet.schema.json), [example](templates/test-sheet.json)). Results go in a Markdown table ([template](templates/results.md)) with five statuses: `OK (measured)`, `OK (images)`, `KO`, `Human`, `Blocked`.

## Limits

- The bench proves that a sound plays, not that it sounds good. Feel and balance stay with people.
- Visual defects are only seen from the angles captured.
- Frame rates hold for the machine that ran the test.

## Safety

The MCP servers listen on `127.0.0.1` only. **Probe runs commands with owner rights: never put it on a public server.** The QA server runs in offline mode with the test players as operators; do not open it to a network.

## Tests of the kit

In the NeuralBridge repository; they are not copied into your project.

```powershell
testkit\tests\run-tests.ps1
testkit\tests\run-tests.ps1 -Gradle C:\my-mod\gradlew.bat
```

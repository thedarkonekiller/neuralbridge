# Guide 4: Automated In-Game Testing with the NeuralBridge Test Kit

The **NeuralBridge Test Kit** automates in-game test cases of a NeoForge mod with a real client. It starts a dedicated server and one or two Minecraft clients from your Gradle project. An AI agent then places blocks, clicks in menus, reads values and takes captures through **NeuralBridge Probe** and **NeuralBridge Lens**, and writes one status and one piece of evidence per test case.

It does not judge everything: sound quality, feel and balance stay with you. See [Limits](#limits).

---

## Prerequisites

- A mod project that uses **ModDevGradle** (`net.neoforged.moddev`) with a Groovy `build.gradle`, for Minecraft **1.21.1**, **26.1.2** or **26.2**.
- **Windows PowerShell 5.1**. PowerShell 7 and other systems are not tested.
- The NeuralBridge jars for your Minecraft version: **Core 0.2.0+**, **Probe 0.5.0+**, **Lens 0.4.1+**. The kit downloads nothing.
- **Claude Code**, to use the `ingame-testing` skill. Other MCP clients can call the same tools, but you then follow the [method](../testkit/skills/ingame-testing/SKILL.md) by hand.

> **Security:** Probe runs commands with owner rights, and the QA server runs in offline mode. Both listen on `127.0.0.1` only. Never put them on a public server.

---

## Step 1: Install the Kit

Clone or download this repository, then run this from its root, with your own values:

```powershell
powershell -ExecutionPolicy Bypass -File testkit\scripts\nb-init.ps1 -Target C:\my-mod -ModId mymod -MinecraftVersion 26.2
```

The script copies the kit and the skill into your project, creates `testkit.json` and adds the `nb-*` servers to `.mcp.json`. It never writes to `build.gradle` or `CLAUDE.md`: it prints what to add.

Then, in your project:

1. Put the three NeuralBridge jars in the folder named by `neuralbridgeJars` in `testkit.json` (default: `../neuralbridge-jars`).
2. Add this line to `build.gradle`, after the ModDevGradle plugin:

   ```groovy
   apply from: "$rootDir/testkit/gradle/nb-testkit.gradle"
   ```

3. Paste the printed block into `CLAUDE.md`. It tells Claude Code what it may start, read and stop.
4. Read the [Minecraft EULA](https://aka.ms/MinecraftEULA). If you accept it, prepare the game folders:

   ```powershell
   powershell -ExecutionPolicy Bypass -File testkit\scripts\nb-setup.ps1 -Profile bare -AcceptEula
   ```

`bare` means no third-party mod. To test with JEI, EMI or others, put their jars in a folder and declare a profile. All fields are in the [kit README](../testkit/README.md#testkitjson).

---

## Step 2: Write Your First Test Sheet

A sheet is a JSON file in `docs/beta-tests/`. Start with one or two cases:

```json
{
  "campaign": {
    "slug": "mymod-26-2",
    "title": "My Mod, Minecraft 26.2",
    "mc_version": "26.2"
  },
  "cases": [
    {
      "category": "Blocks",
      "title": "The generator produces energy from coal",
      "description": "Setup: one generator, one coal.\n\nSteps:\n1. Place the generator.\n2. Right-click it with the coal.\n3. Wait 100 ticks.\n\nExpected: stored energy goes from 0 to 2000 FE and the coal is consumed.",
      "sort_order": 10
    }
  ]
}
```

What makes a case usable:

- **The expected result can be observed:** a number, a message, a sound id, an item count. "Works correctly" cannot be checked.
- **One claim per case.** "Smooth animation and pleasant chime" is two cases, and the second one needs your ears.
- **"Nothing happens" needs a control.** To prove that a locked slot refuses an item, first show that the same click works on an unlocked slot.

See the [five-case example](../testkit/templates/test-sheet.json) and the [schema](../testkit/schemas/test-sheet.schema.json). If you have no sheet, the skill drafts one and shows it to you before running it.

---

## Step 3: Run a Campaign

Start a **new** Claude Code session in your project and approve the `nb-*` MCP servers.

**Copy-paste prompt:**

> Test my mod in game with the sheet in `docs/beta-tests/`. Record the results, do not fix anything.

The agent prepares the game folders, starts the server and the client, waits for `ping` to answer, then plays the cases one by one. The first launch downloads the game files and takes several minutes.

For each case it writes the pass criterion first, acts as the player would, then reads the result:

| To check | Tools used |
| :--- | :--- |
| Energy, items, fluids, NBT | `inspect_block` |
| Clicks, shift-clicks, typing in a menu | `client_click_slot`, `client_click_widget`, `client_type_text` |
| Hover, drag, held keys, overlays such as JEI and EMI | `client_input_begin`, `client_mouse_move`, `client_mouse_drag`, `client_key`, `client_input_end` |
| Tooltip text, sounds played | `client_get_tooltip`, `client_get_sounds` |
| Animation, flicker | `lens_capture_sequence`, `lens_compare_images` |
| Server-side checks on your own packets | `client_send_payload` (singleplayer and loopback only) |

Defects are recorded, not fixed: changing the code during a run would invalidate the rows already passed.

---

## Step 4: Read the Results

Results go to `docs/qa/ingame-results-<minecraft version>.md`, one row per case, with one of five statuses:

| Status | Meaning | What you do |
| :--- | :--- | :--- |
| `OK (measured)` | Criterion met, read from numbers or text | Spot-check the evidence column |
| `OK (images)` | Criterion judged by the agent on captures | **Open the images**: this is the agent's reading, not a measurement |
| `KO` | Criterion not met | Read the steps to reproduce, then fix and replay the case |
| `Human` | Only an ear or a feeling can decide | Play it yourself |
| `Blocked` | Could not be run here | Read the reason: missing mod, missing tool, impossible setup |

An `OK` without evidence is not a result: ask for the case to be played again. The end of the file lists the defects, and what the run did not prove.

Captures and logs stay in the QA folder (default: `../_qa-run/<minecraft version>`), outside your repository.

---

## Limits

What stays with a person:

- **Sound:** the kit proves that a sound event was played, not that it sounds good.
- **Feel and balance:** pace, difficulty, comfort of a menu, fun.
- **Look:** an agent can compare frames and describe a capture. Whether it looks good is your call.

What a run does not prove:

- **Rendering from other angles.** Z-fighting is only seen from the positions captured.
- **Performance elsewhere.** Frame rates hold for the computer that ran the test.
- **Cases you did not write.** The sheet sets the coverage.

The agent can also misread a capture or write a weak criterion. Review the sheet before the run and the evidence after it.

---

## Troubleshooting

| Symptom | Cause and fix |
| :--- | :--- |
| `port 25581 (client1) is already in use` | A game from an earlier run is still open. Close it, or change `ports` in `testkit.json` and `.mcp.json` |
| `the dedicated server needs your agreement to the Minecraft EULA` | Run `nb-setup.ps1` once with `-AcceptEula`, if you accept it |
| No `runQaServer` task | The `apply from` line is missing from `build.gradle` |
| `apply this script after the net.neoforged.moddev plugin` | The `apply from` line is above the `plugins` block that loads ModDevGradle, or `runProject` names the wrong project |
| The `nb-*` servers are not connected | Normal while the game is closed. They connect again when a tool is called |
| The test ran old code of a second mod | Jars in `modJars` are copied as they are: build them before `nb-setup.ps1` |

---

## Related Guides

- [Guide 1: Testing and Debugging Your Mod with NeuralBridge Probe](guide-1-probe-debugging.md)
- [Guide 2: Clean CurseForge & Modrinth Screenshots with NeuralBridge Lens](guide-2-clean-screenshots.md)
- [Guide 3: Spotlight Cinematics and Player Tutorials](guide-3-cinematics-and-docs.md)

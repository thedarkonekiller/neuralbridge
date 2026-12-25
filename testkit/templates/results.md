# In-game test results: <mod> (Minecraft <version>)

Bench: profile <name>, mod <version or commit>, NeuralBridge Core <version>, Probe <version>, Lens <version>, <YYYY-MM-DD>.
Evidence paths are relative to the QA folder (`qaRoot` of testkit.json), which is not committed.
Statuses: `OK (measured)`, `OK (images)`, `KO`, `Human`, `Blocked`.

## <campaign title> (`<sheet file>`)

| # | Category | Case | Status | Evidence | Notes |
| --- | --- | --- | --- | --- | --- |
| 1 | Startup | The mod loads without errors | OK (measured) | `client1/logs/latest.log`: "<line>", 0 `ERROR` | |

Summary: <n> rows: <n> OK (measured), <n> OK (images), <n> KO, <n> Human, <n> Blocked.

## Defects

### KO1: <one line>

- Case: <#>
- Reproduce: <steps and coordinates>
- Observed: <what happened> / Expected: <what the sheet says>
- Suspected cause (not fixed): `<File.java>:<line>`

## Not proven by this run

- <sound quality, feel, angles not captured, versions not run...>

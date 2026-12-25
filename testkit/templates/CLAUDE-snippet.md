## In-game testing (NeuralBridge Test Kit)

In an in-game test session (when I ask you to test the mod in game), you may:

- run `testkit/scripts/nb-setup.ps1`, then `./gradlew runQaServer`, `runQaClient1` and `runQaClient2`, each as its own background command;
- read files and screenshots under the QA folder (`qaRoot` of testkit.json, default `../_qa-run/<minecraft version>`);
- stop the processes you started, by task id or PID.

You may not accept the Minecraft EULA for me (pass `-AcceptEula` only after I say I accept it), stop processes you did not start, or make the QA server or MCP ports reachable from another computer.

The method is in the skill `ingame-testing`.

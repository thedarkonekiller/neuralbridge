<#
.SYNOPSIS
  Tests of the NeuralBridge Test Kit. No game, no network: fake jars in a temporary folder.

.DESCRIPTION
  Works with Windows PowerShell 5.1 and PowerShell 7. The scripts under test run in the same edition as this file.
  Exit code 1 if a test fails.

  sheets-match-schema checks the sheet template against the sheet schema. With -Sheets, it also checks your own
  sheets (every .json of the folder).

  The gradle-* tests configure a real ModDevGradle project, so they need Gradle: pass -Gradle, otherwise they are
  reported as SKIP. The first run downloads ModDevGradle unless it is already in the Gradle cache.

.EXAMPLE
  testkit\tests\run-tests.ps1
  testkit\tests\run-tests.ps1 -Only port-busy,eula-required
  testkit\tests\run-tests.ps1 -Gradle C:\my-mod\gradlew.bat
  testkit\tests\run-tests.ps1 -Only sheets-match-schema -Sheets C:\my-mod\docs\beta-tests
#>
param(
    [string[]]$Only,
    [string]$Gradle,
    [string]$Sheets,
    [string]$ModDevGradleVersion = '2.0.150'
)

$ErrorActionPreference = 'Stop'
# "powershell -File" passes a comma list as one string
$Only = @($Only | Where-Object { $_ } | ForEach-Object { $_ -split ',' })
$kit = Split-Path -Parent $PSScriptRoot
$nbSetup = Join-Path $kit 'scripts/nb-setup.ps1'
$nbCall = Join-Path $kit 'scripts/nb-call.ps1'
$gradleScript = Join-Path $kit 'gradle/nb-testkit.gradle'
$nbInit = Join-Path $kit 'scripts/nb-init.ps1'
$psExe = (Get-Process -Id $PID).Path
$tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("nb-testkit-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

# ---------------------------------------------------------------- helpers

function Write-Text([string]$path, [string]$text) {
    [void][System.IO.Directory]::CreateDirectory((Split-Path -Parent $path))
    [System.IO.File]::WriteAllText($path, $text, (New-Object System.Text.UTF8Encoding($false)))
}

# Fake jar: a real zip. With -ModId it carries the mods.toml a real mod has. Without -Version, the version is left to
# the manifest (-ManifestVersion) as in many mods, and without manifest only the file name tells it.
function New-Jar([string]$dir, [string]$name, [string]$ModId, [string]$Version = '${file.jarVersion}', [string]$ManifestVersion) {
    [void][System.IO.Directory]::CreateDirectory($dir)
    $zip = [System.IO.Compression.ZipFile]::Open((Join-Path $dir $name), 'Create')
    try {
        if ($ManifestVersion) {
            $writer = New-Object System.IO.StreamWriter($zip.CreateEntry('META-INF/MANIFEST.MF').Open())
            $writer.Write("Manifest-Version: 1.0`r`nImplementation-Version: $ManifestVersion`r`n")
            $writer.Dispose()
        }
        if ($ModId) {
            $writer = New-Object System.IO.StreamWriter($zip.CreateEntry('META-INF/neoforge.mods.toml').Open())
            $writer.Write("modLoader=`"javafml`"`n[[mods]]`nmodId=`"$ModId`"`nversion=`"$Version`"`n[[dependencies.$ModId]]`nmodId=`"neoforge`"`n")
            $writer.Dispose()
        }
    } finally { $zip.Dispose() }
}

# Project folder with the NeuralBridge jars in ./nb and the given testkit.json content.
function New-Project([string]$name, [hashtable]$config, [string]$mc = '26.2') {
    $dir = Join-Path $tempRoot $name
    foreach ($m in 'core-{0}-0.2.0', 'probe-{0}-0.5.0', 'lens-{0}-0.4.1') {
        New-Jar (Join-Path $dir 'nb') ("neuralbridge_$m.jar" -f $mc)
    }
    Write-Text (Join-Path $dir 'testkit.json') (ConvertTo-Json $config -Depth 6)
    return $dir
}

function New-Config([hashtable]$extra = @{}) {
    $c = @{ modId = 'mymod'; minecraftVersion = '26.2'; neuralbridgeJars = 'nb'; qaRoot = 'qa' }
    foreach ($k in $extra.Keys) { $c[$k] = $extra[$k] }
    return $c
}

function Invoke-Setup([string]$project, [string[]]$arguments) {
    $ErrorActionPreference = 'Continue'
    $config = Join-Path $project 'testkit.json'
    $out = & $psExe -NoProfile -ExecutionPolicy Bypass -File $nbSetup -Config $config @arguments 2>&1 | Out-String
    return [pscustomobject]@{ Code = $LASTEXITCODE; Out = $out }
}

function Assert([bool]$condition, [string]$message) { if (-not $condition) { throw $message } }

function Assert-Ok($run) { Assert ($run.Code -eq 0) "exit code $($run.Code), expected 0:`n$($run.Out)" }

function Assert-Fails($run, [string]$mustMention) {
    Assert ($run.Code -eq 1) "exit code $($run.Code), expected 1:`n$($run.Out)"
    # the console may wrap long messages
    $flat = $run.Out -replace '\s+', ' '
    Assert ($flat.Contains($mustMention)) "output does not mention '$mustMention':`n$($run.Out)"
}

function Assert-Jars([string]$instanceDir, [string[]]$expected) {
    $mods = Join-Path $instanceDir 'mods'
    Assert (Test-Path -LiteralPath $mods) "missing folder $mods"
    $actual = @(Get-ChildItem -LiteralPath $mods | ForEach-Object { $_.Name } | Sort-Object) -join ', '
    $want = @($expected | Sort-Object) -join ', '
    Assert ($actual -eq $want) "jars of $instanceDir`n  expected: $want`n  actual:   $actual"
}

function Read-Text([string]$path) {
    Assert (Test-Path -LiteralPath $path) "missing file $path"
    return [System.IO.File]::ReadAllText($path)
}

$serverNb = 'neuralbridge_core-26.2-0.2.0.jar', 'neuralbridge_probe-26.2-0.5.0.jar'
$clientNb = $serverNb + 'neuralbridge_lens-26.2-0.4.1.jar'

# One canned answer per JSON-RPC method, served on 127.0.0.1 by a background runspace. Requests are recorded.
function Start-FakeMcp([string]$toolResponse, [switch]$Sse, [string]$ToolStatus = '200 OK') {
    $listener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, 0)
    $listener.Start()
    $state = [hashtable]::Synchronized(@{ Listener = $listener; Requests = New-Object System.Collections.ArrayList })
    $ps = [powershell]::Create()
    [void]$ps.AddScript({
        param($state, $toolResponse, $sse, $toolStatus)
        while ($true) {
            try { $client = $state.Listener.AcceptTcpClient() } catch { return }
            try {
                $stream = $client.GetStream()
                $bytes = New-Object System.Collections.Generic.List[byte]
                $head = ''
                while (-not $head.EndsWith("`r`n`r`n")) {
                    $b = $stream.ReadByte()
                    if ($b -lt 0) { break }
                    $head += [char]$b
                }
                $length = 0
                if ($head -match '(?i)content-length:\s*(\d+)') { $length = [int]$Matches[1] }
                if ($head -match '(?i)expect:\s*100-continue') {
                    $go = [System.Text.Encoding]::ASCII.GetBytes("HTTP/1.1 100 Continue`r`n`r`n")
                    $stream.Write($go, 0, $go.Length)
                }
                while ($bytes.Count -lt $length) { $bytes.Add([byte]$stream.ReadByte()) }
                $body = [System.Text.Encoding]::UTF8.GetString($bytes.ToArray())
                [void]$state.Requests.Add([pscustomobject]@{ Head = $head; Body = $body })

                $answer = ''
                if ($body -match '"method":"initialize"') { $answer = '{"jsonrpc":"2.0","id":1,"result":{}}' }
                elseif ($body -match '"method":"tools/') { $answer = $toolResponse }
                $type = 'application/json'
                if ($sse -and $answer) { $type = 'text/event-stream'; $answer = "event: message`ndata: $answer`n`n" }
                $payload = [System.Text.Encoding]::UTF8.GetBytes($answer)
                $status = if (-not $answer) { '202 Accepted' } elseif ($body -match '"method":"tools/') { $toolStatus } else { '200 OK' }
                $h = [System.Text.Encoding]::ASCII.GetBytes("HTTP/1.1 $status`r`nContent-Type: $type`r`nMcp-Session-Id: s-42`r`nContent-Length: $($payload.Length)`r`nConnection: close`r`n`r`n")
                $stream.Write($h, 0, $h.Length)
                $stream.Write($payload, 0, $payload.Length)
                $stream.Flush()
            } finally { $client.Close() }
        }
    }).AddArgument($state).AddArgument($toolResponse).AddArgument([bool]$Sse).AddArgument($ToolStatus)
    [void]$ps.BeginInvoke()
    return [pscustomobject]@{ Port = $listener.LocalEndpoint.Port; State = $state }
}

function Stop-FakeMcp($fake) { $fake.State.Listener.Stop() }

# ---------------------------------------------------------------- tests

$tests = [ordered]@{}

# Three fields are enough. The mod itself is loaded from source by the Gradle run: its jar must not be copied,
# or the game would find the same mod twice.
$tests['minimal-config'] = {
    $p = New-Project 'minimal/mymod' @{ modId = 'mymod'; minecraftVersion = '26.2'; neuralbridgeJars = 'nb' }
    New-Jar (Join-Path $p 'build/libs') 'My-Mod-neoforge-1.0.0.jar' -ModId 'mymod'
    Assert-Ok (Invoke-Setup $p @('-Profile', 'bare', '-AcceptEula'))

    $qa = Join-Path $tempRoot 'minimal/_qa-run/26.2'
    Assert-Jars (Join-Path $qa 'server') $serverNb
    Assert-Jars (Join-Path $qa 'client1') $clientNb
    Assert (-not (Test-Path -LiteralPath (Join-Path $qa 'client2'))) 'client2 prepared although clients defaults to 1'
    Assert ((Read-Text (Join-Path $qa 'server/config/neuralbridge_core-common.toml')) -match '(?m)^port = 25580$') 'server MCP port is not 25580'
    Assert ((Read-Text (Join-Path $qa 'client1/config/neuralbridge_core-common.toml')) -match '(?m)^port = 25581$') 'client1 MCP port is not 25581'
}

$tests['minimal-config-without-build'] = {
    $p = New-Project 'nobuild' (New-Config)
    Assert-Ok (Invoke-Setup $p @('-Profile', 'bare', '-Instances', 'client1'))
    Assert-Jars (Join-Path $p 'qa/client1') $clientNb
}

# Spaces, accents and square brackets (a PowerShell wildcard) in every configured path.
$tests['setup-paths'] = {
    $odd = 'Mes mods ' + [char]0xE9 + 't' + [char]0xE9 + ' [wip]'
    $p = New-Project $odd (New-Config @{
        neuralbridgeJars = "nb $odd"; qaRoot = "qa $odd"; modJars = "jars $odd"; profiles = @{ full = @("third $odd") }
    })
    [System.IO.Directory]::Move((Join-Path $p 'nb'), (Join-Path $p "nb $odd"))
    New-Jar (Join-Path $p "jars $odd") 'addon-26.2-1.0.0.jar' -ModId 'addon'
    New-Jar (Join-Path $p "third $odd") 'jei-26.2-neoforge-30.1.0.jar'
    Assert-Ok (Invoke-Setup $p @('-Profile', 'full', '-AcceptEula'))
    Assert-Jars (Join-Path $p "qa $odd/server") ($serverNb + 'addon-26.2-1.0.0.jar' + 'jei-26.2-neoforge-30.1.0.jar')
}

# testkit.json found from the current directory, without -Config. The script is copied out of the kit: next to an
# installed kit it would find, and prepare, the real project.
$tests['config-found-from-current-directory'] = {
    $p = New-Project 'cwd' (New-Config)
    $sub = Join-Path $p 'src/main'
    [void][System.IO.Directory]::CreateDirectory($sub)
    $script = Join-Path $tempRoot 'kit-copy/nb-setup.ps1'
    Write-Text $script (Read-Text $nbSetup)
    Push-Location -LiteralPath $sub
    try {
        $ErrorActionPreference = 'Continue'
        $out = & $psExe -NoProfile -ExecutionPolicy Bypass -File $script -Profile bare -Instances client1 2>&1 | Out-String
        Assert ($LASTEXITCODE -eq 0) "exit code $LASTEXITCODE`n$out"
    } finally { Pop-Location }
    Assert-Jars (Join-Path $p 'qa/client1') $clientNb
}

$tests['port-busy'] = {
    $listener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, 0)
    $listener.Start()
    try {
        $busy = $listener.LocalEndpoint.Port
        $p = New-Project 'port' (New-Config @{ ports = @{ client1 = $busy } })
        Assert-Fails (Invoke-Setup $p @('-Profile', 'bare', '-Instances', 'client1')) "port $busy"
        Assert (-not (Test-Path -LiteralPath (Join-Path $p 'qa'))) 'instance files written although the port is busy'
    } finally { $listener.Stop() }
}

# The dedicated server also needs the port of the game itself.
$tests['game-port-busy'] = {
    $listener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, 25565)
    # already taken on this computer: just as good for this test
    try { $listener.Start() } catch [System.Net.Sockets.SocketException] { }
    try {
        $p = New-Project 'gameport' (New-Config)
        Assert-Fails (Invoke-Setup $p @('-Profile', 'bare', '-AcceptEula')) 'port 25565'
        Assert-Ok (Invoke-Setup $p @('-Profile', 'bare', '-Instances', 'client1'))
    } finally { $listener.Stop() }
}

$tests['ports-must-differ'] = {
    $p = New-Project 'sameport' (New-Config @{ ports = @{ server = 25590; client1 = 25590 } })
    Assert-Fails (Invoke-Setup $p @('-Profile', 'bare', '-AcceptEula')) '25590'
}

$tests['eula-required'] = {
    $p = New-Project 'eula' (New-Config)
    $eula = Join-Path $p 'qa/server/eula.txt'
    Assert-Fails (Invoke-Setup $p @('-Profile', 'bare')) '-AcceptEula'
    Assert (-not (Test-Path -LiteralPath (Join-Path $p 'qa'))) 'instance files written although the EULA is not accepted'

    Assert-Ok (Invoke-Setup $p @('-Profile', 'bare', '-AcceptEula'))
    Assert ((Read-Text $eula) -match '(?m)^eula=true$') 'eula.txt does not record the acceptance'

    # already accepted by the user in this instance: not asked again
    Assert-Ok (Invoke-Setup $p @('-Profile', 'bare'))
}

$tests['bare-has-no-third-party'] = {
    $p = New-Project 'bare' (New-Config @{ profiles = @{ bare = @(); full = @('third') } })
    New-Jar (Join-Path $p 'third') 'jei-26.2-neoforge-30.1.0.jar'
    Assert-Ok (Invoke-Setup $p @('-Profile', 'full', '-Instances', 'client1'))
    Assert-Jars (Join-Path $p 'qa/client1') ($clientNb + 'jei-26.2-neoforge-30.1.0.jar')
    # switching back removes the third-party jar of the previous profile
    Assert-Ok (Invoke-Setup $p @('-Profile', 'bare', '-Instances', 'client1'))
    Assert-Jars (Join-Path $p 'qa/client1') $clientNb
}

$tests['unknown-profile'] = {
    $p = New-Project 'unknownprofile' (New-Config)
    Assert-Fails (Invoke-Setup $p @('-Profile', 'full', '-Instances', 'client1')) "'full'"
}

$tests['empty-profile-folder'] = {
    $p = New-Project 'emptyprofile' (New-Config @{ profiles = @{ full = @('emptydir42') } })
    [void][System.IO.Directory]::CreateDirectory((Join-Path $p 'emptydir42'))
    Assert-Fails (Invoke-Setup $p @('-Profile', 'full', '-Instances', 'client1')) 'emptydir42'
}

# 1.10.0 > 1.9.0 (not alphabetical), whichever side of the mod version the Minecraft version is on.
$tests['latest-jar-wins'] = {
    $p = New-Project 'latest' (New-Config)
    $libs = Join-Path $p 'build/libs'
    foreach ($v in '1.10.0', '1.9.0') {
        New-Jar $libs "addona-26.2-$v.jar" -ModId 'addona'
        New-Jar $libs "addonb-$v+26.2.jar" -ModId 'addonb'
        New-Jar $libs "addonc-$v.jar" -ModId 'addonc'
    }
    New-Jar $libs 'addona-26.2-1.10.0-sources.jar'
    New-Jar (Join-Path $p 'nb') 'neuralbridge_core-26.2-0.10.0.jar'
    # built for another Minecraft version: not picked when a jar names the right one, even with a higher version
    New-Jar (Join-Path $p 'nb') 'neuralbridge_core-26.2.1-0.11.0.jar'
    New-Jar $libs 'addona-26.1.2-3.0.0.jar' -ModId 'addona'
    Assert-Ok (Invoke-Setup $p @('-Profile', 'bare', '-Instances', 'client1'))
    Assert-Jars (Join-Path $p 'qa/client1') @(
        'addona-26.2-1.10.0.jar', 'addonb-1.10.0+26.2.jar', 'addonc-1.10.0.jar',
        'neuralbridge_core-26.2-0.10.0.jar', 'neuralbridge_probe-26.2-0.5.0.jar', 'neuralbridge_lens-26.2-0.4.1.jar')
}

# The version declared by the mod wins over numbers of the file name that belong to NeoForge or Minecraft.
$tests['latest-by-declared-version'] = {
    $p = New-Project 'declared' (New-Config @{ minecraftVersion = '1.21.1' }) '1.21.1'
    $libs = Join-Path $p 'build/libs'
    New-Jar $libs 'addona-1.10.0+mc26.jar' -ModId 'addona' -Version '1.10.0'
    New-Jar $libs 'addona-1.9.0-neoforge-26.2.0.95.jar' -ModId 'addona' -Version '1.9.0'
    # the older version is the newer file, and both names end with the same number
    New-Jar $libs 'addonb-1.10.0+mc1.21.jar' -ModId 'addonb' -ManifestVersion '1.10.0+mc1.21'
    New-Jar $libs 'addonb-1.9.0+mc1.21.jar' -ModId 'addonb' -ManifestVersion '1.9.0+mc1.21'
    (Get-Item -LiteralPath (Join-Path $libs 'addonb-1.9.0+mc1.21.jar')).LastWriteTime = (Get-Date).AddHours(1)
    Assert-Ok (Invoke-Setup $p @('-Profile', 'bare', '-Instances', 'client1'))
    Assert-Jars (Join-Path $p 'qa/client1') @(
        'addona-1.10.0+mc26.jar', 'addonb-1.10.0+mc1.21.jar', 'neuralbridge_core-1.21.1-0.2.0.jar',
        'neuralbridge_probe-1.21.1-0.5.0.jar', 'neuralbridge_lens-1.21.1-0.4.1.jar')
}

# API, slim or other-loader jars of a build folder are not the mod.
$tests['secondary-jars-ignored'] = {
    $p = New-Project 'secondary' (New-Config)
    $libs = Join-Path $p 'build/libs'
    New-Jar $libs 'addon-26.2-1.0.0.jar' -ModId 'addon'
    New-Jar $libs 'addon-26.2-1.0.0-slim.jar' -ModId 'addon'
    New-Jar $libs 'addon-26.2-1.0.0-api.jar'
    New-Jar $libs 'My-Mod-neoforge-1.0.0-api.jar'
    Write-Text (Join-Path $libs 'broken-1.0.0.jar') 'not a zip'
    (Get-Item -LiteralPath (Join-Path $libs 'addon-26.2-1.0.0.jar')).LastWriteTime = (Get-Date).AddHours(-1)
    $run = Invoke-Setup $p @('-Profile', 'bare', '-Instances', 'client1')
    Assert-Ok $run
    Assert-Jars (Join-Path $p 'qa/client1') ($clientNb + 'addon-26.2-1.0.0.jar')
    foreach ($name in 'My-Mod-neoforge-1.0.0-api.jar', 'broken-1.0.0.jar') {
        Assert ($run.Out.Contains($name)) "the skipped jar $name is not reported:`n$($run.Out)"
    }
}

# One folder for all downloaded jars: Lens stays off the server and Core is there once.
$tests['neuralbridge-in-shared-folder'] = {
    $p = New-Project 'shared' (New-Config @{ modJars = 'nb'; profiles = @{ full = @('nb') } })
    New-Jar (Join-Path $p 'nb') 'neuralbridge_core-26.2-0.1.0.jar' -ModId 'neuralbridge_core'
    New-Jar (Join-Path $p 'nb') 'neuralbridge_lens-26.2-0.3.0.jar' -ModId 'neuralbridge_lens'
    New-Jar (Join-Path $p 'nb') 'addon-26.2-1.0.0.jar' -ModId 'addon'
    Assert-Ok (Invoke-Setup $p @('-Profile', 'full', '-AcceptEula', '-Instances', 'server'))
    Assert-Jars (Join-Path $p 'qa/server') ($serverNb + 'addon-26.2-1.0.0.jar')
}

$tests['source-folder-is-an-instance'] = {
    $p = New-Project 'selfcopy' (New-Config @{ profiles = @{ full = @('qa/client1/mods/') } })
    New-Jar (Join-Path $p 'qa/client1/mods') 'jei-1.0.jar'
    Assert-Fails (Invoke-Setup $p @('-Profile', 'full', '-Instances', 'client1')) 'mods'
    Assert-Jars (Join-Path $p 'qa/client1') 'jei-1.0.jar'
}

$tests['read-only-jars'] = {
    $p = New-Project 'readonly' (New-Config)
    $jar = Get-Item -LiteralPath (Join-Path $p 'nb/neuralbridge_core-26.2-0.2.0.jar')
    $jar.IsReadOnly = $true
    try {
        Assert-Ok (Invoke-Setup $p @('-Profile', 'bare', '-Instances', 'client1'))
        Assert-Ok (Invoke-Setup $p @('-Profile', 'bare', '-Instances', 'client1'))
    } finally { $jar.IsReadOnly = $false }
}

# Gradle runs in "client1": on Linux, "Client1" would be another folder.
$tests['instance-name-case'] = {
    $p = New-Project 'case' (New-Config)
    Assert-Ok (Invoke-Setup $p @('-Profile', 'bare', '-Instances', 'Client1'))
    $name = (Get-ChildItem -LiteralPath (Join-Path $p 'qa')).Name
    Assert ($name -ceq 'client1') "prepared folder: $name"
}

$tests['excluded-jars'] = {
    $p = New-Project 'excluded' (New-Config @{ modJars = 'jars'; excludeModJars = @('mylib') })
    New-Jar (Join-Path $p 'jars') 'mylib-26.2-1.0.0.jar' -ModId 'mylib'
    New-Jar (Join-Path $p 'jars') 'addon-26.2-1.0.0.jar' -ModId 'addon'
    Assert-Ok (Invoke-Setup $p @('-Profile', 'bare', '-Instances', 'client1'))
    Assert-Jars (Join-Path $p 'qa/client1') ($clientNb + 'addon-26.2-1.0.0.jar')
}

$tests['missing-mod-jars-folder'] = {
    $p = New-Project 'nomodjars' (New-Config @{ modJars = 'jars' })
    Assert-Fails (Invoke-Setup $p @('-Profile', 'bare', '-Instances', 'client1')) 'jars'
}

$tests['missing-neuralbridge'] = {
    $p = New-Project 'nonb' (New-Config @{ minecraftVersion = '1.21.1' })
    Assert-Fails (Invoke-Setup $p @('-Profile', 'bare', '-Instances', 'client1')) 'neuralbridge_core'
}

$tests['invalid-config'] = {
    $p = New-Project 'missingfield' @{ modId = 'mymod'; neuralbridgeJars = 'nb' }
    Assert-Fails (Invoke-Setup $p @('-Profile', 'bare')) 'minecraftVersion'
    $p = New-Project 'typo' (New-Config @{ exludeModJars = @('mylib') })
    Assert-Fails (Invoke-Setup $p @('-Profile', 'bare')) 'exludeModJars'
}

# Every property of the schema is accepted by the script (both lists must evolve together).
$tests['schema-matches-script'] = {
    $values = @{
        '$schema' = './testkit.schema.json'; modId = 'mymod'; minecraftVersion = '26.2'; neuralbridgeJars = 'nb'
        qaRoot = 'qa'; modJars = 'jars'; excludeModJars = @(); profiles = @{ bare = @() }; clients = 2
        ports = @{ server = 25590; client1 = 25591; client2 = 25592 }; runProject = ':app'
    }
    $schema = Read-Text (Join-Path $kit 'testkit.schema.json') | ConvertFrom-Json
    $config = @{}
    foreach ($name in $schema.properties.PSObject.Properties.Name) {
        Assert ($values.ContainsKey($name)) "schema property '$name' is not covered by this test"
        $config[$name] = $values[$name]
    }
    $run = Invoke-Setup (New-Project 'schemafields' (New-Config @{ nosuchfield = 1 })) @('-Profile', 'bare')
    Assert (($run.Out -replace '\s+', ' ') -match '\(known: ([^)]+)\)') "known fields not listed:`n$($run.Out)"
    $accepted = @($Matches[1] -split ', ' | Sort-Object) -join ', '
    Assert ($accepted -eq (@($config.Keys | Sort-Object) -join ', ')) "fields accepted by the script: $accepted"
    $p = New-Project 'schema' $config
    New-Jar (Join-Path $p 'jars') 'addon-26.2-1.0.0.jar' -ModId 'addon'
    $run = Invoke-Setup $p @('-Profile', 'bare', '-AcceptEula')
    Assert-Ok $run
    Assert ($run.Out.Contains(':app:runQaClient2')) "next commands do not use runProject:`n$($run.Out)"
}

# "powershell -File" passes a comma list as one string.
$tests['two-clients'] = {
    $p = New-Project 'two' (New-Config @{ clients = 2 })
    Assert-Ok (Invoke-Setup $p @('-Profile', 'bare', '-Instances', 'client1,client2'))
    Assert-Jars (Join-Path $p 'qa/client2') $clientNb
    Assert (-not (Test-Path -LiteralPath (Join-Path $p 'qa/server'))) 'server prepared although not requested'

    $p = New-Project 'one' (New-Config)
    Assert-Fails (Invoke-Setup $p @('-Profile', 'bare', '-Instances', 'client2')) 'client2'
}

# The QA players join in offline mode and are operators: the server must stay on this computer.
$tests['server-files'] = {
    $p = New-Project 'server' (New-Config)
    $world = Join-Path $p 'qa/server/world/level.dat'
    Write-Text $world 'save'
    Assert-Ok (Invoke-Setup $p @('-Profile', 'bare', '-AcceptEula'))
    $props = Read-Text (Join-Path $p 'qa/server/server.properties')
    foreach ($line in 'online-mode=false', 'server-ip=127.0.0.1', 'spawn-protection=0') {
        Assert (($props -split "`n") -contains $line) "server.properties lacks $line"
    }
    $opsText = Read-Text (Join-Path $p 'qa/server/ops.json')
    Assert ($opsText.TrimStart().StartsWith('[')) 'ops.json is not a JSON array'
    $ops = @($opsText | ConvertFrom-Json)
    Assert ($ops.Count -eq 1 -and $ops[0].name -eq 'QA1' -and $ops[0].level -eq 4) "unexpected operators: $opsText"
    # UUID the game itself gives to the offline player QA1
    Assert ($ops[0].uuid -eq '000e1930-4058-3b60-a7f0-dc27ab354c2d') "wrong offline UUID: $($ops[0].uuid)"
    Assert ((Read-Text $world) -eq 'save') 'the world was modified'
}

# A client that loses the focus would open the pause menu, and a solo world would stop ticking.
$tests['client-does-not-pause'] = {
    $p = New-Project 'pause' (New-Config @{ clients = 2 })
    $options = Join-Path $p 'qa/client1/options.txt'
    Write-Text $options "version:4671`nfov:0.5`npauseOnLostFocus:true`nlang:fr_fr`n"
    Assert-Ok (Invoke-Setup $p @('-Profile', 'bare', '-AcceptEula'))
    Assert ((Read-Text $options) -ceq "version:4671`nfov:0.5`npauseOnLostFocus:false`nlang:fr_fr`n") "client1 options:`n$(Read-Text $options)"
    Assert ((Read-Text (Join-Path $p 'qa/client2/options.txt')) -ceq "pauseOnLostFocus:false`n") 'client2 options'
    Assert (-not (Test-Path -LiteralPath (Join-Path $p 'qa/server/options.txt'))) 'options.txt written for the server'

    # a file of the user without the setting keeps its lines
    Write-Text $options "fov:0.5"
    Assert-Ok (Invoke-Setup $p @('-Profile', 'bare', '-Instances', 'client1'))
    Assert ((Read-Text $options) -ceq "fov:0.5`npauseOnLostFocus:false`n") "client1 options:`n$(Read-Text $options)"
}

$tests['call-prints-text'] = {
    $accent = 'caf' + [char]0xE9
    foreach ($sse in $false, $true) {
        $fake = Start-FakeMcp ('{"jsonrpc":"2.0","id":2,"result":{"content":[{"type":"text","text":"' + $accent + '"}],"isError":false}}') -Sse:$sse
        try {
            $out = & $nbCall -Port $fake.Port -Tool 'ping' -Arguments '{"when":"2026-01-02T03:04:05Z","list":[1]}'
            Assert ($LASTEXITCODE -eq 0) "exit code $LASTEXITCODE (sse: $sse)"
            Assert ($out -eq $accent) "printed '$out' (sse: $sse)"
            $call = $fake.State.Requests[$fake.State.Requests.Count - 1]
            Assert ($call.Head -match '(?i)mcp-session-id:\s*s-42') 'session id not sent back'
            # arguments reach the tool as typed: PowerShell 7 would rewrite the date
            Assert ($call.Body.Contains('"arguments":{"when":"2026-01-02T03:04:05Z","list":[1]}')) "sent: $($call.Body)"
            Assert ($call.Body.Contains('"name":"ping"')) "sent: $($call.Body)"
        } finally { Stop-FakeMcp $fake }
    }
}

$tests['call-tool-error'] = {
    $fake = Start-FakeMcp '{"jsonrpc":"2.0","id":2,"result":{"content":[{"type":"text","text":"no such block"}],"isError":true}}'
    try {
        $out = & $nbCall -Port $fake.Port -Tool 'inspect_block'
        Assert ($LASTEXITCODE -eq 1) "exit code $LASTEXITCODE, expected 1"
        Assert ($out -eq 'no such block') "printed '$out'"
    } finally { Stop-FakeMcp $fake }
}

# The game answers but refuses the request: do not blame a stopped instance.
$tests['call-refused'] = {
    $fake = Start-FakeMcp '{"error":"bad json"}' -ToolStatus '400 Bad Request'
    try {
        $ErrorActionPreference = 'Continue'
        $out = & $psExe -NoProfile -ExecutionPolicy Bypass -File $nbCall -Port $fake.Port -Tool ping -Arguments "{'a':1}" 2>&1 | Out-String
        Assert-Fails ([pscustomobject]@{ Code = $LASTEXITCODE; Out = $out }) 'HTTP 400'
        Assert (-not $out.Contains('is the instance running')) $out
    } finally { Stop-FakeMcp $fake }
}

# Valid JSON that ConvertFrom-Json of Windows PowerShell rejects.
$tests['call-arguments-not-judged-by-powershell'] = {
    $fake = Start-FakeMcp '{"jsonrpc":"2.0","id":2,"result":{"content":[{"type":"text","text":"ok"}],"isError":false}}'
    try {
        $out = & $nbCall -Port $fake.Port -Tool 'ping' -Arguments '{"a":1,"A":2}'
        Assert ($out -eq 'ok') "printed '$out'"
    } finally { Stop-FakeMcp $fake }
}

$tests['call-list'] = {
    $fake = Start-FakeMcp '{"jsonrpc":"2.0","id":2,"result":{"tools":[{"name":"ping"},{"name":"inspect_block"}]}}'
    try {
        $out = & $nbCall -Port $fake.Port -Tool 'list'
        Assert (($out -join ',') -eq 'ping,inspect_block') "printed '$out'"
    } finally { Stop-FakeMcp $fake }
}

$tests['call-no-server'] = {
    $listener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, 0)
    $listener.Start(); $free = $listener.LocalEndpoint.Port; $listener.Stop()
    $ErrorActionPreference = 'Continue'
    $out = & $psExe -NoProfile -ExecutionPolicy Bypass -File $nbCall -Port $free -Tool ping 2>&1 | Out-String
    Assert-Fails ([pscustomobject]@{ Code = $LASTEXITCODE; Out = $out }) "127.0.0.1:$free"
}

# Real ModDevGradle project. $layout: 'root' (mod in the root project) or 'module' (runProject = :app).
function Invoke-GradleRuns([string]$name, [hashtable]$config, [string]$layout, [switch]$Bom) {
    $p = New-Project $name $config
    # as saved by "Out-File -Encoding utf8" in Windows PowerShell
    if ($Bom) { [System.IO.File]::WriteAllText((Join-Path $p 'testkit.json'), (ConvertTo-Json $config), [System.Text.Encoding]::UTF8) }
    $url = ([uri]$gradleScript).AbsoluteUri
    $mod = @"
neoForge {
    version = '26.2.0.95'
    mods { mymod { sourceSet(sourceSets.main) } }
}
apply from: '$url'
tasks.register('printQaRuns') {
    def lines = provider {
        neoForge.runs.findAll { it.name.startsWith('qa') }.collect {
            "RUN `${it.name}|`${it.type.get()}|`${it.gameDirectory.get().asFile.canonicalPath}|`${it.programArguments.get().join(' ')}|task=`${tasks.names.contains('run' + it.name.capitalize())}"
        }
    }
    doLast { new File(rootDir, 'runs.txt').setText(lines.get().join('\n'), 'UTF-8') }
}
"@
    $plugin = "plugins { id 'java-library'; id 'net.neoforged.moddev' version '$ModDevGradleVersion' }`n"
    $settings = "pluginManagement { repositories { gradlePluginPortal(); maven { url = 'https://maven.neoforged.net/releases' } } }`nrootProject.name = 'sample'`n"
    if ($layout -eq 'module') {
        Write-Text (Join-Path $p 'settings.gradle') ($settings + "include(':app')`n")
        Write-Text (Join-Path $p 'app/build.gradle') ($plugin + $mod)
    } else {
        Write-Text (Join-Path $p 'settings.gradle') $settings
        Write-Text (Join-Path $p 'build.gradle') ($plugin + $mod)
    }
    $ErrorActionPreference = 'Continue'
    $out = & $Gradle -p $p printQaRuns --no-daemon --console=plain 2>&1 | Out-String
    Assert ($LASTEXITCODE -eq 0) "Gradle failed:`n$out"
    return [pscustomobject]@{ Project = $p; Runs = @((Read-Text (Join-Path $p 'runs.txt')) -split "`n") }
}

$tests['gradle-one-client'] = {
    $odd = 'gradle ' + [char]0xE9
    $r = Invoke-GradleRuns $odd (New-Config) 'root'
    $qa = Join-Path $r.Project 'qa'
    $want = @(
        "RUN qaClient1|client|$(Join-Path $qa 'client1')|--username QA1|task=true",
        "RUN qaServer|server|$(Join-Path $qa 'server')|--nogui|task=true")
    Assert (($r.Runs -join "`n") -eq ($want -join "`n")) "runs:`n$($r.Runs -join "`n")`nexpected:`n$($want -join "`n")"
}

$tests['gradle-two-clients-in-module'] = {
    $config = New-Config @{ clients = 2; runProject = ':app' }
    $config.Remove('qaRoot')
    $r = Invoke-GradleRuns 'gradle-module/mods' $config 'module' -Bom
    $client2 = Join-Path (Split-Path -Parent $r.Project) (Join-Path '_qa-run' (Join-Path '26.2' 'client2'))
    Assert ($r.Runs.Count -eq 3) "runs:`n$($r.Runs -join "`n")"
    Assert ($r.Runs -contains "RUN qaClient2|client|$client2|--username QA2|task=true") "runs:`n$($r.Runs -join "`n")"
}

$tests['gradle-without-moddevgradle'] = {
    $p = New-Project 'gradle-noplugin' (New-Config)
    Write-Text (Join-Path $p 'settings.gradle') "rootProject.name = 'sample'`n"
    Write-Text (Join-Path $p 'build.gradle') "apply from: '$(([uri]$gradleScript).AbsoluteUri)'`n"
    $ErrorActionPreference = 'Continue'
    $out = & $Gradle -p $p help --no-daemon --console=plain 2>&1 | Out-String
    Assert-Fails ([pscustomobject]@{ Code = $LASTEXITCODE; Out = $out }) 'after the net.neoforged.moddev plugin'
}

# ---------------------------------------------------------------- nb-init

function Invoke-Init([string]$target, [string[]]$arguments = @('-ModId', 'mymod', '-MinecraftVersion', '26.2'), [string]$script = $nbInit) {
    $ErrorActionPreference = 'Continue'
    $out = & $psExe -NoProfile -ExecutionPolicy Bypass -File $script -Target $target @arguments 2>&1 | Out-String
    return [pscustomobject]@{ Code = $LASTEXITCODE; Out = $out }
}

# A mod project as it is before the installation
function New-Mod([string]$name) {
    $dir = Join-Path $tempRoot $name
    Write-Text (Join-Path $dir 'settings.gradle') "rootProject.name = 'sample'`n"
    Write-Text (Join-Path $dir 'build.gradle') "plugins { id 'net.neoforged.moddev' version '2.0.150' }`n"
    Write-Text (Join-Path $dir 'src/main/java/MyMod.java') "class MyMod {}`n"
    return $dir
}

# One "relative path + content hash" line per file
function Get-Snapshot([string]$dir) {
    return @(Get-ChildItem -LiteralPath $dir -Recurse -File -Force | Sort-Object FullName | ForEach-Object {
        "$($_.FullName.Substring($dir.Length)) $((Get-FileHash -LiteralPath $_.FullName).Hash)"
    }) -join "`n"
}

function Read-Mcp([string]$dir) { return (Read-Text (Join-Path $dir '.mcp.json') | ConvertFrom-Json).mcpServers }

function Get-Names($object) { return @($object.PSObject.Properties.Name | Sort-Object) -join ', ' }

$tests['init-after-crlf-checkout'] = {
    $p = New-Mod 'init-crlf'
    Assert-Ok (Invoke-Init $p)
    # what a checkout does with core.autocrlf=true, the default of Git for Windows
    $installed = @(Get-ChildItem -LiteralPath (Join-Path $p 'testkit'), (Join-Path $p '.claude') -Recurse -File)
    foreach ($file in $installed) { Write-Text $file.FullName ((Read-Text $file.FullName) -replace "`r?`n", "`r`n") }
    $checkedOut = Get-Snapshot $p

    $run = Invoke-Init $p
    Assert-Ok $run
    Assert ($run.Out.Contains('0 installed, 0 updated')) "identical files reported as changed:`n$($run.Out)"
    Assert ((Get-Snapshot $p) -eq $checkedOut) 'identical files were rewritten'

    # a real difference is still replaced
    $readme = Join-Path $p 'testkit/README.md'
    Write-Text $readme ((Read-Text $readme) + "old line`r`n")
    $run = Invoke-Init $p
    Assert ($run.Out.Contains('updated testkit/README.md')) "changed file not updated:`n$($run.Out)"
    Assert (-not (Read-Text $readme).Contains('old line')) 'changed file not replaced'
}

$tests['init-idempotent'] = {
    $p = New-Mod ('init ' + [char]0xE9 + ' [1]')
    $before = Read-Text (Join-Path $p 'build.gradle')
    $run = Invoke-Init $p
    Assert-Ok $run
    foreach ($file in 'testkit/scripts/nb-setup.ps1', 'testkit/scripts/nb-call.ps1', 'testkit/scripts/nb-init.ps1',
            'testkit/gradle/nb-testkit.gradle', 'testkit/testkit.schema.json', 'testkit/schemas/test-sheet.schema.json',
            'testkit/templates/test-sheet.json', 'testkit/templates/results.md', 'testkit/README.md',
            '.claude/skills/ingame-testing/SKILL.md') {
        Assert (Test-Path -LiteralPath (Join-Path $p $file)) "not installed: $file"
    }
    Assert (-not (Test-Path -LiteralPath (Join-Path $p 'testkit/tests'))) 'the tests of the kit were installed'
    $config = Read-Text (Join-Path $p 'testkit.json') | ConvertFrom-Json
    Assert ($config.modId -eq 'mymod' -and $config.minecraftVersion -eq '26.2' -and $config.neuralbridgeJars) "testkit.json: $config"
    $mcp = Read-Mcp $p
    Assert ((Get-Names $mcp) -eq 'nb-client1, nb-server') "servers: $(Get-Names $mcp)"
    Assert ($mcp.'nb-server'.url -eq 'http://127.0.0.1:25580/mcp' -and $mcp.'nb-client1'.url -eq 'http://127.0.0.1:25581/mcp') 'wrong MCP URL'
    Assert ($mcp.'nb-server'.type -eq 'http') 'MCP type is not http'

    # what the user adds is shown, never written
    foreach ($text in 'powershell -ExecutionPolicy Bypass -File testkit\scripts\nb-setup.ps1', 'apply from: "$rootDir/testkit/gradle/nb-testkit.gradle"', '## In-game testing (NeuralBridge Test Kit)', 'Minecraft EULA') {
        Assert ($run.Out.Contains($text)) "output does not show '$text':`n$($run.Out)"
    }
    Assert ((Read-Text (Join-Path $p 'build.gradle')) -eq $before) 'build.gradle was modified'
    Assert (-not (Test-Path -LiteralPath (Join-Path $p 'CLAUDE.md'))) 'CLAUDE.md was written'

    $first = Get-Snapshot $p
    Assert-Ok (Invoke-Init $p)
    Assert ((Get-Snapshot $p) -eq $first) "second run changed the project:`n$(Get-Snapshot $p)`nbefore:`n$first"
    # and the installed copy of the script can be run again too
    Assert-Ok (Invoke-Init $p -script (Join-Path $p 'testkit/scripts/nb-init.ps1'))
    Assert ((Get-Snapshot $p) -eq $first) 'run of the installed nb-init changed the project'

    # already applied: say so instead of asking again
    Write-Text (Join-Path $p 'build.gradle') ($before + "apply from: `"`$rootDir/testkit/gradle/nb-testkit.gradle`"`n")
    Write-Text (Join-Path $p 'CLAUDE.md') (Read-Text (Join-Path $p 'testkit/templates/CLAUDE-snippet.md'))
    $run = Invoke-Init $p
    Assert-Ok $run
    Assert (-not $run.Out.Contains('apply from:')) "asks again for the Gradle line:`n$($run.Out)"
    Assert (-not $run.Out.Contains('## In-game testing')) "shows the CLAUDE.md snippet again:`n$($run.Out)"
}

# The installed kit prepares the instances of the project it was installed in.
$tests['init-then-setup'] = {
    $p = New-Mod 'initsetup/mymod'
    Assert-Ok (Invoke-Init $p)
    foreach ($m in 'core-26.2-0.2.0', 'probe-26.2-0.5.0', 'lens-26.2-0.4.1') {
        New-Jar (Join-Path $tempRoot 'initsetup/neuralbridge-jars') "neuralbridge_$m.jar"
    }
    $ErrorActionPreference = 'Continue'
    $out = & $psExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $p 'testkit/scripts/nb-setup.ps1') -Profile bare -Instances client1 2>&1 | Out-String
    Assert ($LASTEXITCODE -eq 0) "nb-setup of the installed kit failed:`n$out"
    Assert-Jars (Join-Path $tempRoot 'initsetup/_qa-run/26.2/client1') $clientNb
}

$tests['init-keeps-existing'] = {
    $p = New-Mod 'keeps'
    # a configuration of the user, saved with a byte order mark
    $config = '{ "modId": "mymod", "minecraftVersion": "26.2", "neuralbridgeJars": "nb", "clients": 2, "ports": { "server": 25600 } }'
    [System.IO.File]::WriteAllText((Join-Path $p 'testkit.json'), $config, [System.Text.Encoding]::UTF8)
    $mcpText = "{`n    `"mcpServers`": {`n        `"mine`": { `"command`": `"x`", `"args`": [`"<a&b>`", `"2026-01-02T03:04:05Z`"] },`n        `"nb-client1`": { `"type`": `"http`", `"url`": `"http://127.0.0.1:9999/mcp`" }`n    }`n}`n"
    Write-Text (Join-Path $p '.mcp.json') $mcpText
    Write-Text (Join-Path $p 'CLAUDE.md') "# My rules`n"
    $kept = 'testkit.json', 'CLAUDE.md', 'build.gradle', 'settings.gradle', 'src/main/java/MyMod.java'
    $hashes = @($kept | ForEach-Object { (Get-FileHash -LiteralPath (Join-Path $p $_)).Hash }) -join ' '

    $run = Invoke-Init $p @('-ModId', 'other', '-MinecraftVersion', '1.21.1')
    Assert-Ok $run
    Assert ((@($kept | ForEach-Object { (Get-FileHash -LiteralPath (Join-Path $p $_)).Hash }) -join ' ') -eq $hashes) 'a file of the mod was modified'
    $flat = $run.Out -replace '\s+', ' '
    Assert ($flat.Contains('testkit.json kept') -and $flat.Contains('other') -and $flat.Contains('1.21.1')) "differences not reported:`n$($run.Out)"
    Assert ($run.Out.Contains('9999')) "the different nb-client1 entry is not reported:`n$($run.Out)"

    $mcp = Read-Mcp $p
    Assert ((Get-Names $mcp) -eq 'mine, nb-client1, nb-client2, nb-server') "servers: $(Get-Names $mcp)"
    Assert ($mcp.'nb-client1'.url -eq 'http://127.0.0.1:9999/mcp') 'an existing entry was replaced'
    Assert ($mcp.'nb-server'.url -eq 'http://127.0.0.1:25600/mcp') 'port of testkit.json ignored'
    $text = Read-Text (Join-Path $p '.mcp.json')
    foreach ($line in ($mcpText -split "`n" | Where-Object { $_.Contains('"mine"') -or $_.Contains('nb-client1') })) {
        Assert ($text.Contains($line)) "existing line rewritten: $line`nfile:`n$text"
    }
}

$tests['init-mcp-shapes'] = {
    $n = 0
    foreach ($content in '{}', "{`n}`n", '{"other": 1}', '{ "mcpServers": {} }') {
        $p = New-Mod "shape$($n++)"
        Write-Text (Join-Path $p '.mcp.json') $content
        Assert-Ok (Invoke-Init $p)
        Assert ((Get-Names (Read-Mcp $p)) -eq 'nb-client1, nb-server') "from '$content':`n$(Read-Text (Join-Path $p '.mcp.json'))"
    }
}

# A .mcp.json that cannot be merged is left alone, and the entries to add are shown.
$tests['init-unreadable-mcp'] = {
    $p = New-Mod 'badmcp'
    Write-Text (Join-Path $p '.mcp.json') '{ "mcpServers": { // comment'
    $run = Invoke-Init $p
    Assert-Ok $run
    Assert ((Read-Text (Join-Path $p '.mcp.json')) -eq '{ "mcpServers": { // comment') '.mcp.json was modified'
    Assert ($run.Out.Contains('http://127.0.0.1:25581/mcp')) "entries not shown:`n$($run.Out)"
    # what is shown can be pasted as the content of an empty "mcpServers"
    $shown = @($run.Out -split "`r?`n" | Where-Object { $_ -match '^\s+"nb-' }) -join "`n"
    try { $pasted = "{ $shown }" | ConvertFrom-Json } catch { throw "the entries shown are not valid JSON:`n$shown" }
    Assert ((Get-Names $pasted) -eq 'nb-client1, nb-server') "shown: $shown"

    # valid JSON that the script will not complete
    Write-Text (Join-Path $p '.mcp.json') '{ "mcpServers": null }'
    $run = Invoke-Init $p
    Assert-Ok $run
    Assert ((Read-Text (Join-Path $p '.mcp.json')) -eq '{ "mcpServers": null }') '.mcp.json was modified'
    Assert (($run.Out -replace '\s+', ' ').Contains('left unchanged')) "not reported:`n$($run.Out)"
}

# A file saved in ANSI would lose its accented characters if it was read as UTF-8 and written back.
$tests['init-mcp-not-utf8'] = {
    $p = New-Mod 'ansimcp'
    $path = Join-Path $p '.mcp.json'
    $text = '{ "mcpServers": { "mine": { "command": "C:/Andr' + [char]0xE9 + '/x" } } }'
    [System.IO.File]::WriteAllBytes($path, [System.Text.Encoding]::GetEncoding(28591).GetBytes($text))
    $before = (Get-FileHash -LiteralPath $path).Hash
    $run = Invoke-Init $p
    Assert-Ok $run
    Assert ((Get-FileHash -LiteralPath $path).Hash -eq $before) '.mcp.json was rewritten'
    Assert ($run.Out.Contains('http://127.0.0.1:25581/mcp')) "entries not shown:`n$($run.Out)"
}

# testkit.json and the apply line only work at the root of the Gradle build.
$tests['init-needs-gradle-root'] = {
    $p = New-Mod 'multi'
    Write-Text (Join-Path $p 'app/build.gradle') "plugins { }`n"
    $before = Get-Snapshot $p
    Assert-Fails (Invoke-Init (Join-Path $p 'app')) 'settings.gradle'
    Assert ((Get-Snapshot $p) -eq $before) 'files written outside the root of the build'

    Move-Item -LiteralPath (Join-Path $p 'settings.gradle') -Destination (Join-Path $p 'settings.gradle.kts')
    Assert-Ok (Invoke-Init $p)
}

$tests['init-refuses-foreign-folders'] = {
    $p = New-Mod 'foreign'
    Write-Text (Join-Path $p 'testkit/README.md') 'my own test kit'
    $before = Get-Snapshot $p
    Assert-Fails (Invoke-Init $p) 'testkit'
    Assert ((Get-Snapshot $p) -eq $before) 'files written although the testkit folder belongs to the mod'

    $n = 0
    foreach ($content in 'my own skill', "# Mine`nBuilt on top of the NeuralBridge Test Kit.`n") {
        $p = New-Mod "foreignskill$($n++)"
        $skill = Join-Path $p '.claude/skills/ingame-testing/SKILL.md'
        Write-Text $skill $content
        $run = Invoke-Init $p
        Assert-Ok $run
        Assert ((Read-Text $skill) -eq $content) 'a skill of the user was replaced'
        Assert (($run.Out -replace '\s+', ' ').Contains('not replaced')) "not reported:`n$($run.Out)"
    }
}

$tests['init-invalid-arguments'] = {
    $p = New-Mod 'badargs'
    $before = Get-Snapshot $p
    Assert-Fails (Invoke-Init $p @('-ModId', 'My Mod', '-MinecraftVersion', '26.2')) 'My Mod'
    Assert ((Get-Snapshot $p) -eq $before) 'files written with an invalid modId'
    Assert-Fails (Invoke-Init (Join-Path $tempRoot 'nowhere')) 'nowhere'

    Write-Text (Join-Path $p 'testkit.json') '{ not json'
    $before = Get-Snapshot $p
    Assert-Fails (Invoke-Init $p) 'testkit.json'
    Assert ((Get-Snapshot $p) -eq $before) 'files written with an invalid testkit.json'
}

# ---------------------------------------------------------------- test sheets

# The part of JSON Schema used by the sheet schema (Windows PowerShell has no Test-Json). An unknown keyword is an
# error, so that the schema cannot ask for something this function silently ignores.
function Get-SchemaErrors($value, $schema, [string]$path = '$') {
    $known = '$schema', 'title', 'description', 'examples', 'default', 'type', 'required', 'properties',
        'additionalProperties', 'items', 'minItems', 'minLength', 'maxLength', 'minimum'
    foreach ($key in $schema.PSObject.Properties.Name) {
        if ($known -cnotcontains $key) { throw "keyword '$key' of the schema is not checked by this test" }
    }
    $ok = switch ($schema.type) {
        'object' { $value -is [System.Management.Automation.PSCustomObject] }
        'array' { $value -is [array] }
        'string' { $value -is [string] }
        'integer' { $value -is [int] -or $value -is [long] }
        'boolean' { $value -is [bool] }
        default { throw "type '$_' is not checked by this test" }
    }
    if (-not $ok) { return "$path is not of type $($schema.type)" }
    switch ($schema.type) {
        'object' {
            $names = @($value.PSObject.Properties.Name)
            foreach ($r in $schema.required) { if ($names -cnotcontains $r) { "$path.$r is missing" } }
            foreach ($n in $names) {
                $sub = $schema.properties.PSObject.Properties[$n]
                if ($sub) { Get-SchemaErrors $value.PSObject.Properties[$n].Value $sub.Value "$path.$n" }
                elseif ($schema.additionalProperties -eq $false) { "$path.$n is not allowed" }
            }
        }
        'array' {
            if ($schema.minItems -and $value.Count -lt $schema.minItems) { "$path has less than $($schema.minItems) items" }
            for ($i = 0; $i -lt $value.Count; $i++) { Get-SchemaErrors $value[$i] $schema.items "$path[$i]" }
        }
        'string' {
            if ($schema.minLength -and $value.Length -lt $schema.minLength) { "$path is too short" }
            if ($schema.maxLength -and $value.Length -gt $schema.maxLength) { "$path is longer than $($schema.maxLength)" }
        }
        'integer' { if ($null -ne $schema.minimum -and $value -lt $schema.minimum) { "$path is below $($schema.minimum)" } }
    }
}

$tests['sheets-match-schema'] = {
    $schema = Read-Text (Join-Path $kit 'schemas/test-sheet.schema.json') | ConvertFrom-Json
    $template = Read-Text (Join-Path $kit 'templates/test-sheet.json')
    $errors = @(Get-SchemaErrors ($template | ConvertFrom-Json) $schema)
    Assert (-not $errors) "templates/test-sheet.json:`n$($errors -join "`n")"

    # the schema does reject broken sheets
    $broken = $template | ConvertFrom-Json
    $broken.cases[0].PSObject.Properties.Remove('title')
    $broken.cases[1].sort_order = 'first'
    $broken.campaign | Add-Member -NotePropertyName mcversion -NotePropertyValue '26.2'
    $errors = @(Get-SchemaErrors $broken $schema) -join "`n"
    foreach ($expected in 'cases[0].title is missing', 'cases[1].sort_order is not of type integer', 'campaign.mcversion is not allowed') {
        Assert ($errors.Contains($expected)) "not reported: $expected`n$errors"
    }

    if ($Sheets) {
        $files = @(Get-ChildItem -LiteralPath $Sheets -Filter '*.json' -File)
        Assert ($files.Count -gt 0) "no .json in $Sheets"
        foreach ($file in $files) {
            $errors = @(Get-SchemaErrors (Read-Text $file.FullName | ConvertFrom-Json) $schema)
            Assert (-not $errors) "$($file.Name):`n$($errors -join "`n")"
        }
        Write-Host "     $($files.Count) sheets of $Sheets checked"
    }
}

# Every path the skill names is one the installation creates.
$tests['skill-frontmatter-and-paths'] = {
    $skill = Read-Text (Join-Path $kit 'skills/ingame-testing/SKILL.md')
    Assert ($skill -match '(?s)\A---\r?\n(.*?)\r?\n---\r?\n') 'no frontmatter'
    $front = $Matches[1]
    Assert ($front -match '(?m)^name: ingame-testing\s*$') "name: $front"
    Assert ($front -match '(?m)^description: Use when ') "description: $front"
    Assert ($front.Length -le 1024) "frontmatter of $($front.Length) characters"
    $paths = @([regex]::Matches($skill, 'testkit/[\w\-./]+\.(ps1|json|md|gradle)') | ForEach-Object { $_.Value } | Sort-Object -Unique)
    Assert ($paths.Count -ge 4) "paths named by the skill: $($paths -join ', ')"
    foreach ($path in $paths) {
        Assert (Test-Path -LiteralPath (Join-Path (Split-Path -Parent $kit) $path)) "the skill names a missing file: $path"
    }
}

# ---------------------------------------------------------------- runner

$passed = 0; $failed = 0; $skipped = 0
[void][System.IO.Directory]::CreateDirectory($tempRoot)
Write-Host "PowerShell $($PSVersionTable.PSVersion)"
try {
    foreach ($name in $tests.Keys) {
        if ($Only -and $Only -notcontains $name) { continue }
        if ($name -like 'gradle-*' -and -not $Gradle) {
            Write-Host "SKIP $name (needs -Gradle <path to gradle or gradlew>)"
            $skipped++
            continue
        }
        try {
            [void](& $tests[$name])
            Write-Host "PASS $name"
            $passed++
        } catch {
            Write-Host "FAIL $name : $($_.Exception.Message)"
            $failed++
        }
    }
} finally {
    Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host "$passed passed, $failed failed, $skipped skipped"
if ($failed -or -not ($passed + $skipped)) { exit 1 }
exit 0

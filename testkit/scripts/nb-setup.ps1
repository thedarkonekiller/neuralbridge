<#
.SYNOPSIS
  Prepares the QA game instances (dedicated server + 1 or 2 clients) described by testkit.json.

.DESCRIPTION
  For each instance under <qaRoot>: replaces the jars of mods/ and rewrites config/neuralbridge_core-common.toml.
  For a client, also sets pauseOnLostFocus:false in options.txt, so that the game keeps running while you use another
  window. For the server, also rewrites eula.txt, server.properties and ops.json. Worlds and saves are never touched.

  Jars copied: NeuralBridge Core + Probe, Lens on clients, the latest jar of each mod found in modJars, and the
  third-party jars of the chosen profile. The mod named by modId is not copied: the Gradle run loads it from source.
  Nothing is downloaded, and nothing is written if a check fails.

  The server runs in offline mode with QA players as operators, so it only listens on 127.0.0.1.
  Never use these instances as a public server.

.PARAMETER Profile
  Name of a profile of testkit.json. "bare" (no third-party mod) always exists.

.PARAMETER Instances
  server, client1, client2. Default: the server and every client enabled by "clients".

.PARAMETER AcceptEula
  States that you accept the Minecraft EULA (https://aka.ms/MinecraftEULA). Needed once per server instance.

.PARAMETER Config
  Path of testkit.json. Default: looked up from this script's folder, then from the current directory, upwards.

.EXAMPLE
  testkit\scripts\nb-setup.ps1 -Profile bare -AcceptEula
  testkit\scripts\nb-setup.ps1 -Profile full -Instances client1
#>
param(
    [Parameter(Mandatory = $true)][string]$Profile,
    [string[]]$Instances,
    [switch]$AcceptEula,
    [string]$Config
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem

function Fail([string]$message) {
    [Console]::Error.WriteLine("nb-setup: $message")
    exit 1
}

function Write-Utf8NoBom([string]$path, [string]$text) {
    [System.IO.File]::WriteAllText($path, $text, (New-Object System.Text.UTF8Encoding($false)))
}

# ---------------------------------------------------------------- testkit.json

function Find-Config {
    foreach ($start in $PSScriptRoot, (Get-Location -PSProvider FileSystem).ProviderPath) {
        for ($dir = $start; $dir; $dir = [System.IO.Path]::GetDirectoryName($dir)) {
            $candidate = Join-Path $dir 'testkit.json'
            if (Test-Path -LiteralPath $candidate -PathType Leaf) { return $candidate }
        }
    }
    Fail 'no testkit.json in the parent folders of the kit or of the current directory. Create one at the root of your mod, or pass -Config'
}

if ($Config) {
    $configPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Config)
    if (-not (Test-Path -LiteralPath $configPath -PathType Leaf)) { Fail "missing $configPath" }
} else {
    $configPath = Find-Config
}
$projectDir = [System.IO.Path]::GetDirectoryName($configPath)
try { $settings = [System.IO.File]::ReadAllText($configPath) | ConvertFrom-Json }
catch { Fail "$configPath is not valid JSON: $($_.Exception.Message)" }

# Keep in step with testkit.schema.json
$knownFields = '$schema', 'modId', 'minecraftVersion', 'neuralbridgeJars', 'qaRoot', 'modJars', 'excludeModJars',
    'profiles', 'clients', 'ports', 'runProject'
foreach ($field in $settings.PSObject.Properties.Name) {
    if ($knownFields -cnotcontains $field) { Fail "unknown field '$field' in $configPath (known: $($knownFields -join ', '))" }
}
foreach ($field in 'modId', 'minecraftVersion', 'neuralbridgeJars') {
    if (-not $settings.$field) { Fail "missing field '$field' in $configPath" }
}

function Resolve-ProjectPath([string]$path) { return [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($projectDir, $path)) }

$mc = [string]$settings.minecraftVersion
$qaRoot = Resolve-ProjectPath $(if ($settings.qaRoot) { $settings.qaRoot } else { "../_qa-run/$mc" })
$nbDir = Resolve-ProjectPath $settings.neuralbridgeJars
$modJarsDir = Resolve-ProjectPath $(if ($settings.modJars) { $settings.modJars } else { 'build/libs' })
$excluded = @($settings.modId) + @($settings.excludeModJars)
$clientCount = if ($null -eq $settings.clients) { 1 } else { $settings.clients }
if (@(1, 2) -notcontains $clientCount) { Fail "'clients' must be 1 or 2 in $configPath" }

$available = @('server', 'client1', 'client2')[0..$clientCount]
$ports = @{ server = 25580; client1 = 25581; client2 = 25582 }
if ($settings.ports) {
    foreach ($entry in $settings.ports.PSObject.Properties) {
        if (-not $ports.ContainsKey($entry.Name)) { Fail "unknown instance '$($entry.Name)' in 'ports' (server, client1, client2)" }
        $port = $entry.Value -as [int]
        if ($port -lt 1024 -or $port -gt 65535) { Fail "port of '$($entry.Name)' must be between 1024 and 65535" }
        $ports[$entry.Name] = $port
    }
}
$samePort = $available | Group-Object { $ports[$_] } | Where-Object { $_.Count -gt 1 } | Select-Object -First 1
if ($samePort) { Fail "port $($samePort.Name) is used by several instances: $($samePort.Group -join ', ')" }

# "powershell -File" passes "client1,client2" as a single string
$selected = @($Instances | Where-Object { $_ } | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim().ToLowerInvariant() } | Where-Object { $_ } | Select-Object -Unique)
if (-not $selected) { $selected = $available }
foreach ($name in $selected) {
    if ($available -notcontains $name) { Fail "unknown instance '$name' (available with clients = ${clientCount}: $($available -join ', '))" }
}

# ---------------------------------------------------------------- jars

function Get-Jars([string]$dir) {
    # -Filter '*.jar' would also match .jar_ files on Windows
    return @(Get-ChildItem -LiteralPath $dir -File | Where-Object { $_.Extension -eq '.jar' -and $_.BaseName -notmatch '-(sources|javadoc)$' })
}

# NeuralBridge itself only comes from 'neuralbridgeJars', even if the same folder is used for other mods
function Get-OtherJars([string]$dir) {
    if (-not (Test-Path -LiteralPath $dir -PathType Container)) { return @() }
    return @(Get-Jars $dir | Where-Object { $_.Name -notmatch '^neuralbridge_(core|probe|lens)-' })
}

function Read-ZipText($zip, [string]$name) {
    $entry = $zip.GetEntry($name)
    if (-not $entry) { return '' }
    $reader = New-Object System.IO.StreamReader($entry.Open())
    try { return $reader.ReadToEnd() } finally { $reader.Dispose() }
}

# The Minecraft version as a whole number group: 26.2 is not found in 26.2.1
$mcToken = "(?<!\d)(?<!\d\.)$([regex]::Escape($mc))(?!\.?\d)"

function ConvertTo-Version([string]$text) {
    if ($text -notmatch '\d+(\.\d+){0,3}') { return [version]'0.0' }
    $number = $Matches[0]
    if (-not $number.Contains('.')) { $number += '.0' }
    $parsed = $number -as [version]
    if ($parsed) { return $parsed }
    return [version]'0.0'
}

# From the file name: its last dotted number, without the Minecraft version
function Get-FileVersion($file) {
    $numbers = @([regex]::Matches(($file.BaseName -replace $mcToken, ''), '\d+(\.\d+)+') | ForEach-Object { $_.Value })
    return ConvertTo-Version $(if ($numbers) { $numbers[-1] } else { '' })
}

# Id and version declared by a NeoForge mod jar; nothing for any other jar (API, other loader, broken file)
function Read-ModInfo($file) {
    try { $zip = [System.IO.Compression.ZipFile]::OpenRead($file.FullName) }
    catch [System.IO.InvalidDataException] { return }
    try {
        $toml = Read-ZipText $zip 'META-INF/neoforge.mods.toml'
        if ($toml -notmatch '(?ms)^\s*\[\[mods\]\](.*?)(?=^\s*\[|\z)') { return }
        $mod = $Matches[1]
        if ($mod -notmatch '(?m)^\s*modId\s*=\s*["'']([^"'']+)') { return }
        $id = $Matches[1]
        $declared = if ($mod -match '(?m)^\s*version\s*=\s*["'']([^"'']+)') { $Matches[1] } else { '' }
        if ($declared.Contains('${')) {
            $declared = if ((Read-ZipText $zip 'META-INF/MANIFEST.MF') -match '(?m)^Implementation-Version:\s*(\S+)') { $Matches[1] } else { '' }
        }
    } finally { $zip.Dispose() }
    $declared = $declared -replace $mcToken, ''
    $version = if ($declared -match '\d') { ConvertTo-Version $declared } else { Get-FileVersion $file }
    return [pscustomobject]@{ File = $file; Id = $id; Version = $version }
}

# One jar per mod: named for this Minecraft version if there is one, then highest version, then the main jar rather
# than a -slim or -api one, then newest file.
function Select-Latest($mods) {
    return @($mods | Group-Object Id | ForEach-Object {
        $_.Group | Sort-Object { $_.File.BaseName -match $mcToken }, Version,
            { $_.File.BaseName -notmatch '-(api|slim|dev|all)$' }, { $_.File.LastWriteTime } | Select-Object -Last 1
    })
}

if (-not (Test-Path -LiteralPath $nbDir -PathType Container)) { Fail "missing folder $nbDir ('neuralbridgeJars'): put the NeuralBridge jars there" }
$nbJars = @{}
foreach ($module in 'core', 'probe', 'lens') {
    $pattern = "^neuralbridge_$module-$([regex]::Escape($mc))-"
    $nbJars[$module] = Get-Jars $nbDir | Where-Object { $_.Name -match $pattern } |
        Sort-Object { Get-FileVersion $_ }, LastWriteTime | Select-Object -Last 1
    $needed = $module -ne 'lens' -or ($selected -match '^client')
    if ($needed -and -not $nbJars[$module]) { Fail "no neuralbridge_$module-$mc-<version>.jar in $nbDir" }
}

$foundMods = @()
foreach ($file in (Get-OtherJars $modJarsDir)) {
    $info = Read-ModInfo $file
    if ($info) { $foundMods += $info } else { Write-Host "Skipped $($file.Name): not a NeoForge mod jar" }
}
# With the default folder this is normal: a single mod is loaded from source, without being built
if ($settings.modJars -and -not $foundMods) { Fail "no NeoForge mod jar in $modJarsDir ('modJars'): build your mods first" }
$modJars = @(Select-Latest $foundMods | Where-Object { $excluded -notcontains $_.Id } | ForEach-Object { $_.File })

$profiles = @{ bare = @() }
if ($settings.profiles) {
    foreach ($entry in $settings.profiles.PSObject.Properties) { $profiles[$entry.Name] = @($entry.Value) }
}
if (-not $profiles.ContainsKey($Profile)) { Fail "unknown profile '$Profile' (in ${configPath}: $(($profiles.Keys | Sort-Object) -join ', '))" }
$thirdParty = @()
$sourceDirs = @($nbDir, $modJarsDir)
foreach ($folder in $profiles[$Profile]) {
    $dir = Resolve-ProjectPath $folder
    $sourceDirs += $dir
    $found = @(Get-OtherJars $dir)
    if (-not $found) { Fail "no jar in $dir (profile '$Profile'): put the third-party mods there" }
    $thirdParty += $found
}

# ---------------------------------------------------------------- checks before writing

# The jars of these folders are deleted before the copy
$separators = [char[]]'\/'
foreach ($name in $selected) {
    $mods = Join-Path (Join-Path $qaRoot $name) 'mods'
    if (@($sourceDirs | ForEach-Object { $_.TrimEnd($separators) }) -contains $mods) {
        Fail "$mods belongs to the instance and is emptied by this script: keep your jars in another folder"
    }
}

$listening = [System.Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners() | ForEach-Object { $_.Port }
foreach ($name in $selected) {
    if ($listening -contains $ports[$name]) {
        Fail "port $($ports[$name]) ($name) is already in use. Stop the program that uses it (a game still running?) or change 'ports' in $configPath"
    }
}

$gamePort = 25565
if ($selected -contains 'server' -and $listening -contains $gamePort) {
    Fail "port $gamePort (Minecraft server) is already in use. Stop the other Minecraft server first"
}

$eulaPath = Join-Path (Join-Path $qaRoot 'server') 'eula.txt'
if ($selected -contains 'server' -and -not $AcceptEula) {
    $accepted = (Test-Path -LiteralPath $eulaPath) -and [System.IO.File]::ReadAllText($eulaPath) -match '(?m)^\s*eula\s*=\s*true\s*$'
    if (-not $accepted) {
        Fail 'the dedicated server needs your agreement to the Minecraft EULA (https://aka.ms/MinecraftEULA). Read it, then run again with -AcceptEula'
    }
}

# ---------------------------------------------------------------- instances

# UUID the game derives from the name of a player in offline mode
function Get-OfflineUuid([string]$name) {
    $md5 = [System.Security.Cryptography.MD5]::Create()
    $b = $md5.ComputeHash([System.Text.Encoding]::UTF8.GetBytes("OfflinePlayer:$name"))
    $b[6] = ($b[6] -band 0x0f) -bor 0x30
    $b[8] = ($b[8] -band 0x3f) -bor 0x80
    $h = ($b | ForEach-Object { $_.ToString('x2') }) -join ''
    return '{0}-{1}-{2}-{3}-{4}' -f $h.Substring(0, 8), $h.Substring(8, 4), $h.Substring(12, 4), $h.Substring(16, 4), $h.Substring(20, 12)
}

Write-Host "Config: $configPath"
if (-not $modJars) { Write-Host "No other mod jar in $modJarsDir ($($settings.modId) is loaded from source)" }
foreach ($name in $selected) {
    $dir = Join-Path $qaRoot $name
    $mods = Join-Path $dir 'mods'
    $cfg = Join-Path $dir 'config'
    [void][System.IO.Directory]::CreateDirectory($mods)
    [void][System.IO.Directory]::CreateDirectory($cfg)
    Get-ChildItem -LiteralPath $mods -File | Where-Object { $_.Extension -eq '.jar' } | ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force }

    $jars = @($nbJars.core, $nbJars.probe) + $modJars + $thirdParty
    if ($name -ne 'server') { $jars += $nbJars.lens }
    foreach ($jar in $jars) { [System.IO.File]::Copy($jar.FullName, (Join-Path $mods $jar.Name), $true) }

    Write-Utf8NoBom (Join-Path $cfg 'neuralbridge_core-common.toml') "[mcp_server]`nhost = `"127.0.0.1`"`nport = $($ports[$name])`nexecutionTimeoutSeconds = 120`n"

    if ($name -ne 'server') {
        # only this line of the options of the game is changed
        $options = Join-Path $dir 'options.txt'
        $text = if (Test-Path -LiteralPath $options) { [System.IO.File]::ReadAllText($options) } else { '' }
        if ($text -match '(?m)^pauseOnLostFocus:') {
            $text = $text -replace '(?m)^pauseOnLostFocus:[^\r\n]*', 'pauseOnLostFocus:false'
        } else {
            if ($text -and -not $text.EndsWith("`n")) { $text += "`n" }
            $text += "pauseOnLostFocus:false`n"
        }
        Write-Utf8NoBom $options $text
    }

    if ($name -eq 'server') {
        Write-Utf8NoBom $eulaPath "eula=true`n"
        Write-Utf8NoBom (Join-Path $dir 'server.properties') "server-ip=127.0.0.1`nonline-mode=false`nspawn-protection=0`n"
        $ops = @(1..$clientCount | ForEach-Object {
            [ordered]@{ uuid = (Get-OfflineUuid "QA$_"); name = "QA$_"; level = 4; bypassesPlayerLimit = $false }
        })
        Write-Utf8NoBom (Join-Path $dir 'ops.json') (ConvertTo-Json -InputObject $ops -Depth 4)
    }

    Write-Host "== $name  (MCP http://127.0.0.1:$($ports[$name])/mcp)  $dir"
    $jars | Sort-Object Name | ForEach-Object { Write-Host "   $($_.Name)" }
}

$prefix = ([string]$settings.runProject).TrimEnd(':') + ':'
Write-Host "OK: $($selected -join ', ') ready, Minecraft $mc, profile $Profile. Start each one in its own terminal:"
foreach ($name in $selected) { Write-Host "   ./gradlew ${prefix}runQa$($name.Substring(0, 1).ToUpperInvariant())$($name.Substring(1))" }

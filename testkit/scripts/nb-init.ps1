<#
.SYNOPSIS
  Installs the NeuralBridge Test Kit in a mod project.

.DESCRIPTION
  Copies the kit to <Target>/testkit and the "ingame-testing" skill to <Target>/.claude/skills, creates testkit.json
  and adds the nb-* servers to .mcp.json. Then shows what to add to build.gradle and CLAUDE.md: those two files are
  yours and are never written.

  Safe to run again, also to upgrade: files of testkit/ and of the skill are replaced by the ones of this kit, so do
  not edit them. An existing testkit.json is kept, and existing .mcp.json entries are not changed.

.PARAMETER Target
  Root folder of the Gradle build of the mod (where settings.gradle is).

.PARAMETER ModId
  Id of the mod under test.

.PARAMETER MinecraftVersion
  Exact Minecraft version, e.g. 1.21.1, 26.1.2 or 26.2.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File testkit\scripts\nb-init.ps1 -Target C:\my-mod -ModId mymod -MinecraftVersion 26.2
#>
param(
    [Parameter(Mandatory = $true)][string]$Target,
    [Parameter(Mandatory = $true)][string]$ModId,
    [Parameter(Mandatory = $true)][string]$MinecraftVersion
)

$ErrorActionPreference = 'Stop'
$utf8 = New-Object System.Text.UTF8Encoding($false)
$marker = 'NeuralBridge Test Kit'

function Fail([string]$message) {
    [Console]::Error.WriteLine("nb-init: $message")
    exit 1
}

function Write-File([string]$path, [byte[]]$bytes) {
    [void][System.IO.Directory]::CreateDirectory([System.IO.Path]::GetDirectoryName($path))
    [System.IO.File]::WriteAllBytes($path, $bytes)
}

# Content with LF line endings, one character per byte: Git may have checked the files out with CRLF
function Read-Content([byte[]]$bytes) {
    return [System.Text.Encoding]::GetEncoding(28591).GetString($bytes).Replace("`r`n", "`n")
}

# 'installed', 'updated' or 'unchanged'
function Install-File([string]$source, [string]$destination) {
    $bytes = [System.IO.File]::ReadAllBytes($source)
    $state = 'installed'
    if (Test-Path -LiteralPath $destination -PathType Leaf) {
        if ((Read-Content ([System.IO.File]::ReadAllBytes($destination))) -ceq (Read-Content $bytes)) { return 'unchanged' }
        $state = 'updated'
    }
    Write-File $destination $bytes
    return $state
}

# Nothing if the file is not UTF-8: decoding it anyway and writing it back would damage it
function Read-Utf8Strict([string]$path) {
    $reader = New-Object System.IO.StreamReader($path, (New-Object System.Text.UTF8Encoding($false, $true)), $true)
    try { return $reader.ReadToEnd() } catch [System.Text.DecoderFallbackException] { return } finally { $reader.Dispose() }
}

function Test-Contains([string]$path, [string]$text) {
    return (Test-Path -LiteralPath $path -PathType Leaf) -and [System.IO.File]::ReadAllText($path).Contains($text)
}

# ---------------------------------------------------------------- checks before writing

$kit = Split-Path -Parent $PSScriptRoot
$projectDir = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Target)
if (-not (Test-Path -LiteralPath $projectDir -PathType Container)) { Fail "no folder $projectDir" }
if ($ModId -cnotmatch '^[a-z][a-z0-9_]{1,63}$') { Fail "'$ModId' is not a mod id (lowercase letters, digits and _)" }
if (-not $MinecraftVersion.Trim()) { Fail '-MinecraftVersion is empty' }
if (-not (@('settings.gradle', 'settings.gradle.kts') | Where-Object { Test-Path -LiteralPath (Join-Path $projectDir $_) })) {
    Fail "no settings.gradle in ${projectDir}: -Target must be the root of the Gradle build"
}

$kitDir = Join-Path $projectDir 'testkit'
if ((Test-Path -LiteralPath $kitDir) -and (Get-ChildItem -LiteralPath $kitDir -Force | Select-Object -First 1) -and
        -not (Test-Path -LiteralPath (Join-Path $kitDir 'scripts/nb-setup.ps1'))) {
    Fail "$kitDir already exists and is not the $marker. Move it, then run again"
}

$configPath = Join-Path $projectDir 'testkit.json'
$settings = $null
if (Test-Path -LiteralPath $configPath) {
    try { $settings = [System.IO.File]::ReadAllText($configPath) | ConvertFrom-Json }
    catch { Fail "$configPath is not valid JSON, fix it first: $($_.Exception.Message)" }
}

# ---------------------------------------------------------------- kit and skill

Write-Host "Installing the $marker in $projectDir"
$counts = @{ installed = 0; updated = 0; unchanged = 0 }
foreach ($part in 'testkit.schema.json', 'scripts', 'gradle', 'schemas', 'templates', 'skills', 'README.md') {
    foreach ($file in (Get-ChildItem -LiteralPath (Join-Path $kit $part) -Recurse -File)) {
        $relative = $file.FullName.Substring($kit.Length).TrimStart('\', '/')
        $state = Install-File $file.FullName (Join-Path $kitDir $relative)
        $counts[$state]++
        if ($state -eq 'updated') { Write-Host "  updated testkit/$($relative.Replace('\', '/'))" }
    }
}
Write-Host "testkit/: $($counts.installed) installed, $($counts.updated) updated, $($counts.unchanged) unchanged"

$skill = '.claude/skills/ingame-testing/SKILL.md'
$skillPath = Join-Path $projectDir $skill
# ours if it has the title of the skill of the kit, not merely a mention of the kit
if ((Test-Path -LiteralPath $skillPath) -and
        -not [regex]::IsMatch([System.IO.File]::ReadAllText($skillPath), "(?m)^# In-game testing \($marker\)\r?$")) {
    Write-Host "${skill}: yours, not replaced. The skill of the kit is testkit/skills/ingame-testing/SKILL.md"
} else {
    Write-Host "${skill}: $(Install-File (Join-Path $kit 'skills/ingame-testing/SKILL.md') $skillPath)"
}

# ---------------------------------------------------------------- testkit.json

if ($settings) {
    $differences = @()
    if ($settings.modId -cne $ModId) { $differences += "modId is '$($settings.modId)', not '$ModId'" }
    if ($settings.minecraftVersion -cne $MinecraftVersion) { $differences += "minecraftVersion is '$($settings.minecraftVersion)', not '$MinecraftVersion'" }
    Write-Host "testkit.json kept$(if ($differences) { ' (' + ($differences -join '; ') + ': edit it if that is wrong)' })"
} else {
    $text = "{`n  `"`$schema`": `"./testkit/testkit.schema.json`",`n  `"modId`": $(ConvertTo-Json $ModId),`n" +
        "  `"minecraftVersion`": $(ConvertTo-Json $MinecraftVersion),`n  `"neuralbridgeJars`": `"../neuralbridge-jars`"`n}`n"
    Write-File $configPath $utf8.GetBytes($text)
    $settings = $text | ConvertFrom-Json
    Write-Host 'testkit.json created'
}

# ---------------------------------------------------------------- .mcp.json

$template = (Get-Content -LiteralPath (Join-Path $kit 'templates/mcp.json') -Raw | ConvertFrom-Json).mcpServers
$instances = @('server', 'client1')
if ($settings.clients -eq 2) { $instances += 'client2' }
$wanted = [ordered]@{}
foreach ($instance in $instances) {
    $entry = $template."nb-$instance"
    $port = if ($settings.ports) { $settings.ports.$instance }
    if ($port) { $entry.url = $entry.url -replace ':\d+/', ":$port/" }
    $wanted["nb-$instance"] = $entry
}

function Get-EntryLines($names) {
    return @($names | ForEach-Object { "$(ConvertTo-Json $_): $(ConvertTo-Json $wanted[$_] -Compress)" })
}

# The file is edited as text: rewriting it from the parsed JSON would reformat, and could alter, what is already there.
# Returns nothing if the text cannot be completed safely.
function Add-McpServers([string]$text, $current, [string[]]$names) {
    $nl = if ($text.Contains("`r`n")) { "`r`n" } else { "`n" }
    $entries = (Get-EntryLines $names) -join ",$nl    "
    if ($current.PSObject.Properties['mcpServers']) {
        if ($current.mcpServers -isnot [System.Management.Automation.PSCustomObject]) { return }
        $at = [regex]::Match($text, '"mcpServers"\s*:\s*\{')
        $block = "$nl    $entries"
        $others = @($current.mcpServers.PSObject.Properties).Count
    } else {
        $at = [regex]::Match($text, '\{')
        $block = "$nl  `"mcpServers`": {$nl    $entries$nl  }"
        $others = @($current.PSObject.Properties).Count
    }
    if (-not $at.Success) { return }
    $result = $text.Insert($at.Index + $at.Length, $block + $(if ($others) { ',' } else { $nl }))
    try { $servers = ($result | ConvertFrom-Json).mcpServers } catch { return }
    foreach ($name in $names) { if (-not $servers.$name) { return } }
    return $result
}

$mcpPath = Join-Path $projectDir '.mcp.json'
if (-not (Test-Path -LiteralPath $mcpPath)) {
    $text = "{`n  `"mcpServers`": {`n    $((Get-EntryLines $wanted.Keys) -join ",`n    ")`n  }`n}`n"
    Write-File $mcpPath $utf8.GetBytes($text)
    Write-Host ".mcp.json created: $($wanted.Keys -join ', ')"
} else {
    $text = Read-Utf8Strict $mcpPath
    try { $current = $text | ConvertFrom-Json } catch { $current = $null }
    $missing = @($wanted.Keys)
    $merged = $null
    if ($current -is [System.Management.Automation.PSCustomObject]) {
        $missing = @($wanted.Keys | Where-Object { -not $current.mcpServers.$_ })
        foreach ($name in @($wanted.Keys | Where-Object { $current.mcpServers.$_ })) {
            $url = $current.mcpServers.$name.url
            if ($url -ne $wanted[$name].url) {
                Write-Host ".mcp.json: '$name' kept as it is ($url), while testkit.json expects $($wanted[$name].url)"
            }
        }
        if ($missing) { $merged = Add-McpServers $text $current $missing }
    }
    if (-not $missing) {
        Write-Host '.mcp.json already has the nb-* servers'
    } elseif ($merged) {
        Write-File $mcpPath $utf8.GetBytes($merged)
        Write-Host ".mcp.json: added $($missing -join ', ')"
    } else {
        Write-Host ".mcp.json cannot be completed safely (invalid JSON, not UTF-8, or unexpected layout): left unchanged."
        Write-Host 'Add under "mcpServers":'
        Write-Host "    $((Get-EntryLines $missing) -join ",`n    ")"
    }
}

# ---------------------------------------------------------------- what the user does

$runDir = $projectDir
if ($settings.runProject) { $runDir = Join-Path $projectDir ($settings.runProject.Trim(':') -replace ':', '/') }
$applied = foreach ($dir in $projectDir, $runDir) {
    foreach ($name in 'build.gradle', 'build.gradle.kts') { Test-Contains (Join-Path $dir $name) 'nb-testkit.gradle' }
}
$snippet = [System.IO.File]::ReadAllText((Join-Path $kit 'templates/CLAUDE-snippet.md'))
$heading = ($snippet -split "`r?`n")[0]
$jarsDir = [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($projectDir, [string]$settings.neuralbridgeJars))

Write-Host ''
Write-Host 'Left to you:'
Write-Host "- NeuralBridge Core, Probe and Lens jars for Minecraft $($settings.minecraftVersion) in $jarsDir"
if (-not ($applied -contains $true)) {
    Write-Host '- In the build.gradle of the project that runs the game, after the net.neoforged.moddev plugin:'
    Write-Host '      apply from: "$rootDir/testkit/gradle/nb-testkit.gradle"'
}
if (-not (Test-Contains (Join-Path $projectDir 'CLAUDE.md') $heading)) {
    Write-Host '- In CLAUDE.md, if you want Claude Code to run the bench, paste:'
    Write-Host ''
    Write-Host $snippet
}
Write-Host '- Prepare the instances. -AcceptEula states that you accept the Minecraft EULA (https://aka.ms/MinecraftEULA):'
Write-Host '      powershell -ExecutionPolicy Bypass -File testkit\scripts\nb-setup.ps1 -Profile bare -AcceptEula'
Write-Host '- Start a new Claude Code session, approve the nb-* MCP servers, and ask: test my mod in game'

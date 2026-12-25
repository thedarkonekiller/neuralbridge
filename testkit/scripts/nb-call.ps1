<#
.SYNOPSIS
  Calls one NeuralBridge MCP tool of a running game, on this computer only (127.0.0.1).

.DESCRIPTION
  Prints the text of the answer. Exit code 1 if the tool reports an error or the call fails.
  Call it from a PowerShell prompt: "powershell -File" strips the quotes of the JSON arguments.

.PARAMETER Port
  MCP port of the instance ("ports" in testkit.json). Defaults: server 25580, client1 25581, client2 25582.

.PARAMETER Tool
  Tool name, or "list" to print the names of the available tools.

.PARAMETER Arguments
  Tool arguments, as a JSON object.

.PARAMETER Raw
  Prints the JSON-RPC answer unchanged.

.EXAMPLE
  testkit\scripts\nb-call.ps1 -Tool list
  testkit\scripts\nb-call.ps1 -Port 25581 -Tool client_screen_info -Arguments '{"includeSlots":false}'
#>
param(
    [int]$Port = 25580,
    [Parameter(Mandatory = $true)][string]$Tool,
    [string]$Arguments = '{}',
    [switch]$Raw
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$url = "http://127.0.0.1:$Port/mcp"
$headers = @{ 'Accept' = 'application/json, text/event-stream'; 'Content-Type' = 'application/json' }

function Fail([string]$message) {
    [Console]::Error.WriteLine("nb-call: $message")
    exit 1
}

function Send-Mcp([string]$json) {
    try {
        $r = Invoke-WebRequest -Uri $url -Method Post -Headers $headers -Body ([System.Text.Encoding]::UTF8.GetBytes($json)) -UseBasicParsing -TimeoutSec 180
    } catch {
        $refusal = $_.Exception.Response
        if ($refusal) { Fail "127.0.0.1:$Port refused the request (HTTP $([int]$refusal.StatusCode)). Check that -Arguments is valid JSON, with its double quotes: $Arguments" }
        Fail "no answer from 127.0.0.1:$Port, is the instance running? $($_.Exception.Message)"
    }
    $session = $r.Headers['Mcp-Session-Id'] | Select-Object -First 1
    if ($session) { $headers['Mcp-Session-Id'] = [string]$session }

    # Decoded here: Windows PowerShell reads an answer without charset as ISO-8859-1
    $text = [System.Text.Encoding]::UTF8.GetString($r.RawContentStream.ToArray()).Trim()
    if ($text.StartsWith('{')) { return $text }
    # Server-sent events: the answer is the last "data:" line
    $data = $null
    foreach ($line in ($text -split "`r?`n")) {
        if ($line.StartsWith('data:')) { $data = $line.Substring(5).Trim() }
    }
    return $data
}

# Only the server judges the JSON: ConvertFrom-Json accepts invalid objects and refuses some valid ones
if ($Arguments.Trim() -notmatch '(?s)^\{.*\}$') { Fail "-Arguments is not a JSON object: $Arguments" }

[void](Send-Mcp '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"nb-call","version":"1.0"}}}')
[void](Send-Mcp '{"jsonrpc":"2.0","method":"notifications/initialized"}')

if ($Tool -eq 'list') {
    $request = '{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}'
} else {
    # -Arguments is inserted as typed: a round trip through ConvertTo-Json could alter dates and deep objects
    $request = '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":' + (ConvertTo-Json $Tool) + ',"arguments":' + $Arguments + '}}'
}
$response = Send-Mcp $request
if (-not $response) { Fail "empty answer from 127.0.0.1:$Port" }
$answer = $response | ConvertFrom-Json

if ($Raw) {
    Write-Output $response
} elseif ($answer.error) {
    Write-Output "MCP error: $($answer.error.message)"
} elseif ($Tool -eq 'list') {
    $answer.result.tools | ForEach-Object { $_.name }
} else {
    foreach ($item in $answer.result.content) {
        if ($item.type -eq 'text') { Write-Output $item.text } else { Write-Output "[$($item.type)]" }
    }
}
if ($answer.error -or $answer.result.isError) { exit 1 }
exit 0

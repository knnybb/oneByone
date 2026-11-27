[CmdletBinding()]
param(
    [string]$BindHost = $(if ($env:BREEZE_HOST) { $env:BREEZE_HOST } else { "127.0.0.1" }),
    [int]$Port = $(if ($env:BREEZE_PORT) { [int]$env:BREEZE_PORT } else { 8080 }),
    [switch]$Cpu,
    [switch]$TeCpu,
    [switch]$NoWait
)

$ErrorActionPreference = "Stop"

$HealthUrl = "http://${BindHost}:${Port}/health"
try {
    $null = Invoke-WebRequest -Uri $HealthUrl -TimeoutSec 2 -UseBasicParsing
    Write-Host "Breeze Windows TTS is already running: $HealthUrl"
    exit 0
} catch {
}

$RepoBreezeWin = $PSScriptRoot
$LocalAppDataRoot = if ($env:LOCALAPPDATA) {
    Join-Path $env:LOCALAPPDATA "oneByone\BreezeWin"
} else {
    Join-Path $HOME "AppData\Local\oneByone\BreezeWin"
}

$SearchRoots = @()
if ($env:BREEZE_WIN_HOME) { $SearchRoots += $env:BREEZE_WIN_HOME }
$SearchRoots += @($RepoBreezeWin, $LocalAppDataRoot)

$ServerExe = $null
if ($env:BREEZE_SERVER_BIN -and (Test-Path -LiteralPath $env:BREEZE_SERVER_BIN)) {
    $ServerExe = $env:BREEZE_SERVER_BIN
} else {
    foreach ($root in $SearchRoots) {
        $rt = Join-Path $root "runtime"
        if (Test-Path -LiteralPath $rt) {
            $found = Get-ChildItem -Path $rt -Filter "breeze-server.exe" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($found) {
                $ServerExe = $found.FullName
                break
            }
        }
    }
}

if (-not $ServerExe) {
    Write-Error "breeze-server.exe not found. Run: work\BreezeWin\download_model.bat"
    exit 1
}

$PreferredNames = @(
    "breeze-tts-2-q8_0.gguf",
    "breeze-tts-2-q6_k.gguf",
    "breeze-tts-2-q4_k.gguf",
    "breeze-tts-2-f16.gguf",
    "breeze-tts-2-q8_0-dd4.gguf",
    "breeze-tts-2-q8_0-dd2.gguf",
    "breeze-tts-2-q4_k-dd2.gguf"
)

$ModelPath = $null
if ($env:BREEZE_MODEL -and (Test-Path -LiteralPath $env:BREEZE_MODEL)) {
    $ModelPath = $env:BREEZE_MODEL
} else {
    foreach ($root in $SearchRoots) {
        $cache = Join-Path $root "cache"
        if (-not (Test-Path -LiteralPath $cache)) { continue }
        foreach ($name in $PreferredNames) {
            $candidate = Join-Path $cache $name
            if ((Test-Path -LiteralPath $candidate) -and ((Get-Item -LiteralPath $candidate).Length -ge 1000000000)) {
                $ModelPath = $candidate
                break
            }
        }
        if ($ModelPath) { break }
        $anyGguf = Get-ChildItem -Path $cache -Filter "*.gguf" -Recurse -ErrorAction SilentlyContinue |
            Where-Object { $_.Length -ge 1000000000 } |
            Sort-Object LastWriteTime -Descending |
            Select-Object -First 1
        if ($anyGguf) {
            $ModelPath = $anyGguf.FullName
            break
        }
    }
}

if (-not $ModelPath) {
    Write-Error "Breeze-TTS-2 GGUF weights not found. Run: work\BreezeWin\download_model.bat"
    exit 1
}

$VoicesDir = Join-Path $RepoBreezeWin "voices"
if (-not (Test-Path -LiteralPath $VoicesDir)) {
    New-Item -ItemType Directory -Path $VoicesDir -Force | Out-Null
}

$ArgsList = @(
    "`"$ModelPath`"",
    "--host", $BindHost,
    "--port", "$Port",
    "--voices-dir", "`"$VoicesDir`"",
    "--cors"
)

if ($Cpu -or ($env:BREEZE_CPU -eq "1")) {
    $ArgsList += "--cpu"
}
if ($TeCpu -or ($env:BREEZE_TE_CPU -eq "1")) {
    $ArgsList += "--te-cpu"
}
if ($env:BREEZE_NO_WARMUP -eq "1") {
    $ArgsList += "--no-warmup"
}
if ($env:BREEZE_PARALLEL) {
    $ArgsList += @("--parallel", $env:BREEZE_PARALLEL)
}

$LogOut = Join-Path $env:TEMP "breeze-win-server.log"
$LogErr = Join-Path $env:TEMP "breeze-win-server.err.log"

Write-Host "Starting Breeze-TTS-2 Windows service ..."
Write-Host "  Binary : $ServerExe"
Write-Host "  Model  : $ModelPath"
Write-Host "  Logs   : $LogOut"

$proc = Start-Process -FilePath $ServerExe `
    -ArgumentList $ArgsList `
    -WorkingDirectory (Split-Path -Parent $ServerExe) `
    -RedirectStandardOutput $LogOut `
    -RedirectStandardError $LogErr `
    -WindowStyle Hidden `
    -PassThru

if ($NoWait) {
    Write-Host "Spawned PID $($proc.Id). Health endpoint: $HealthUrl"
    exit 0
}

for ($i = 0; $i -lt 90; $i++) {
    if ($proc.HasExited) {
        Write-Error "breeze-server.exe exited early (code $($proc.ExitCode)). Check $LogErr"
        exit 1
    }
    try {
        $null = Invoke-WebRequest -Uri $HealthUrl -TimeoutSec 2 -UseBasicParsing
        Write-Host "Ready: $HealthUrl (PID $($proc.Id))"
        exit 0
    } catch {
        Start-Sleep -Seconds 1
    }
}

Write-Error "Startup timed out waiting for $HealthUrl. Check $LogOut and $LogErr"
exit 1

[CmdletBinding()]
param(
    [int]$TutorPort = $(if ($env:TUTOR_PORT) { [int]$env:TUTOR_PORT } else { 8787 }),
    [switch]$CpuTts
)

$ErrorActionPreference = "Stop"

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$BackendScript = Join-Path $RepoRoot "work\TutorBackend\server.py"
$OutputsDir = Join-Path $RepoRoot "outputs"
$WebHtmlItem = Get-ChildItem -Path $OutputsDir -Filter "02-*.html" -File -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $WebHtmlItem) {
    throw "Web UI HTML (02-*.html) not found under $OutputsDir"
}
$WebFile = $WebHtmlItem.FullName

$LocalAppDataRoot = if ($env:LOCALAPPDATA) {
    Join-Path $env:LOCALAPPDATA "oneByone\BreezeWin"
} else {
    Join-Path $HOME "AppData\Local\oneByone\BreezeWin"
}

$SearchRoots = @()
if ($env:BREEZE_WIN_HOME) { $SearchRoots += $env:BREEZE_WIN_HOME }
$SearchRoots += @($PSScriptRoot, $LocalAppDataRoot)

function Test-BreezeWinInstalled {
    $hasModel = $false
    if ($env:BREEZE_MODEL -and (Test-Path -LiteralPath $env:BREEZE_MODEL)) {
        $hasModel = $true
    } else {
        foreach ($root in $SearchRoots) {
            $cache = Join-Path $root "cache"
            if (Test-Path -LiteralPath $cache) {
                $gguf = Get-ChildItem -Path $cache -Filter "*.gguf" -Recurse -ErrorAction SilentlyContinue |
                    Where-Object { $_.Length -ge 1000000000 } |
                    Select-Object -First 1
                if ($gguf) { $hasModel = $true; break }
            }
        }
    }

    $hasExe = $false
    if ($env:BREEZE_SERVER_BIN -and (Test-Path -LiteralPath $env:BREEZE_SERVER_BIN)) {
        $hasExe = $true
    } else {
        foreach ($root in $SearchRoots) {
            $rt = Join-Path $root "runtime"
            if (Test-Path -LiteralPath $rt) {
                $exe = Get-ChildItem -Path $rt -Filter "breeze-server.exe" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
                if ($exe) { $hasExe = $true; break }
            }
        }
    }

    return ($hasModel -and $hasExe)
}

$BreezeUrl = "http://127.0.0.1:8080/health"
try {
    $null = Invoke-WebRequest -Uri $BreezeUrl -TimeoutSec 1 -UseBasicParsing
} catch {
    if (Test-BreezeWinInstalled) {
        Write-Host "Starting local Breeze-TTS-2 Windows voice server on port 8080 ..."
        try {
            if ($CpuTts) {
                & (Join-Path $PSScriptRoot "start.ps1") -Cpu
            } else {
                & (Join-Path $PSScriptRoot "start.ps1")
            }
        } catch {
            Write-Warning "Breeze-TTS-2 failed to start; Web UI will fall back to browser speechSynthesis."
        }
    } else {
        Write-Host "Local Breeze-TTS-2 GGUF not installed yet; using browser speechSynthesis."
        Write-Host "To install Breeze-TTS-2 for Windows, run: work\BreezeWin\download_model.bat"
    }
}

$PythonCmd = Get-Command "python" -ErrorAction SilentlyContinue
if (-not $PythonCmd) {
    $PythonCmd = Get-Command "python3" -ErrorAction SilentlyContinue
}

$TargetUrl = ([Uri]$WebFile).AbsoluteUri
if ($PythonCmd -and (Test-Path -LiteralPath $BackendScript)) {
    $TutorHealth = "http://127.0.0.1:${TutorPort}/health"
    $BackendUp = $false
    try {
        $null = Invoke-WebRequest -Uri $TutorHealth -TimeoutSec 1 -UseBasicParsing
        $BackendUp = $true
    } catch {
    }

    if (-not $BackendUp) {
        $env:TUTOR_ALLOW_DEV_ANON = "1"
        $env:TUTOR_ALLOW_FILE_ORIGIN = "0"
        $env:TUTOR_PORT = "$TutorPort"
        $BackendOut = Join-Path $env:TEMP "tutor-backend-win.log"
        $BackendErr = Join-Path $env:TEMP "tutor-backend-win.err.log"
        Write-Host "Starting TutorBackend on http://127.0.0.1:${TutorPort} ..."
        Start-Process -FilePath $PythonCmd.Source `
            -ArgumentList "`"$BackendScript`"" `
            -WorkingDirectory $RepoRoot `
            -RedirectStandardOutput $BackendOut `
            -RedirectStandardError $BackendErr `
            -WindowStyle Hidden | Out-Null

        for ($i = 0; $i -lt 20; $i++) {
            try {
                $null = Invoke-WebRequest -Uri $TutorHealth -TimeoutSec 1 -UseBasicParsing
                $BackendUp = $true
                break
            } catch {
                Start-Sleep -Milliseconds 300
            }
        }
    }

    if ($BackendUp) {
        $TargetUrl = "http://127.0.0.1:${TutorPort}/"
    }
} else {
    Write-Warning "Python 3 not found in PATH; opening offline Web file directly."
}

$BrowserCandidates = @(
    "$env:ProgramFiles(x86)\Microsoft\Edge\Application\msedge.exe",
    "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe",
    "$env:ProgramFiles\Google\Chrome\Application\chrome.exe",
    "$env:ProgramFiles(x86)\Google\Chrome\Application\chrome.exe",
    "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe"
)
$BrowserExe = $BrowserCandidates | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1

if ($BrowserExe) {
    $ProfileDir = Join-Path $env:LOCALAPPDATA "oneByone\BrowserProfile"
    New-Item -ItemType Directory -Path $ProfileDir -Force | Out-Null
    Write-Host "Opening oneByone desktop window: $TargetUrl"
    Start-Process -FilePath $BrowserExe -ArgumentList @(
        "--app=$TargetUrl",
        "--user-data-dir=`"$ProfileDir`"",
        "--no-first-run",
        "--no-default-browser-check",
        "--window-size=1440,900"
    ) | Out-Null
} else {
    Write-Host "Opening default browser: $TargetUrl"
    Start-Process $TargetUrl | Out-Null
}

[CmdletBinding()]
param(
    [ValidateSet("q8_0", "q6_k", "q4_k", "f16", "q8_0-dd4", "q8_0-dd2", "q4_k-dd2")]
    [string]$Variant = "q8_0",

    [ValidateSet("hf-mirror", "huggingface")]
    [string]$Source = "hf-mirror",

    [ValidateSet("auto", "repo", "localappdata")]
    [string]$Target = "auto",

    [string]$Dir = "",
    [string]$ImportModel = "",
    [string]$ImportRuntime = "",
    [switch]$SkipRuntime,
    [switch]$SkipModel,
    [switch]$Help
)

$ErrorActionPreference = "Stop"

$CppReleaseTag = "v0.1.7"
$CppZipName = "breeze-tts-2-v0.1.7-windows-x64-vulkan.zip"
$CppReleaseUrl = "https://github.com/HoppouAI/Breeze-TTS-2.cpp/releases/download/$CppReleaseTag/$CppZipName"
$HfRepo = "HoppouAI/Breeze-TTS-2.cpp"
$HfRevision = "e4fae6493ffb8bbeacc402d1b36f18dfa18fc8d5"
$ModelFile = "breeze-tts-2-$Variant.gguf"

if ($Help) {
    @"
oneByone - Windows Breeze-TTS-2.cpp runtime & GGUF model installer

Usage:
  powershell -ExecutionPolicy Bypass -File work\BreezeWin\download_model.ps1 [options]

Options:
  -Variant <q8_0|q6_k|q4_k|f16|q8_0-dd4|q8_0-dd2|q4_k-dd2>
                        GGUF quantization variant (default: q8_0, ~3.57 GB / ~4 GB VRAM)
                        Tip: use -Variant q4_k (~2.54 GB / ~3 GB VRAM) for tighter GPUs/CPU
  -Source <hf-mirror|huggingface>
                        GGUF download mirror (default: hf-mirror)
  -Target <auto|repo|localappdata>
                        Install root (default: auto -> repo work\BreezeWin if present)
  -Dir <path>           Custom root folder (uses <Dir>\runtime and <Dir>\cache)
  -ImportModel <path>   Copy a local .gguf file (or directory containing one)
  -ImportRuntime <path> Import local windows-x64-vulkan.zip or directory with breeze-server.exe
  -SkipRuntime          Skip downloading breeze-server.exe runtime
  -SkipModel            Skip downloading GGUF model weights
  -Help                 Show this help
"@ | Write-Host
    exit 0
}

function Resolve-RepoBreezeWinRoot {
    if ($PSScriptRoot) {
        $launcher = Join-Path $PSScriptRoot "bin\launch_server.py"
        if (Test-Path -LiteralPath $launcher) {
            return $PSScriptRoot
        }
    }
    $cwdCandidate = Join-Path (Get-Location).Path "work\BreezeWin"
    if (Test-Path -LiteralPath (Join-Path $cwdCandidate "bin\launch_server.py")) {
        return $cwdCandidate
    }
    return $null
}

function Invoke-ResumableDownload {
    param(
        [Parameter(Mandatory = $true)][string]$Url,
        [Parameter(Mandatory = $true)][string]$Destination
    )

    $destDir = Split-Path -Parent $Destination
    if (-not (Test-Path -LiteralPath $destDir)) {
        New-Item -ItemType Directory -Path $destDir -Force | Out-Null
    }

    $curlCmd = Get-Command "curl.exe" -ErrorAction SilentlyContinue
    if ($curlCmd) {
        & $curlCmd.Source -fL --retry 3 --retry-delay 2 -C - -o $Destination $Url
        if ($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath $Destination)) {
            return
        }
        Write-Warning "curl.exe exited with code $LASTEXITCODE, falling back to Invoke-WebRequest..."
    }

    Invoke-WebRequest -Uri $Url -OutFile $Destination -UseBasicParsing
}

$RepoBreezeWin = Resolve-RepoBreezeWinRoot
$LocalAppDataRoot = if ($env:LOCALAPPDATA) {
    Join-Path $env:LOCALAPPDATA "oneByone\BreezeWin"
} else {
    Join-Path $HOME "AppData\Local\oneByone\BreezeWin"
}

if ($Dir) {
    $InstallRoot = $Dir
} elseif ($Target -eq "repo" -and $RepoBreezeWin) {
    $InstallRoot = $RepoBreezeWin
} elseif ($Target -eq "localappdata") {
    $InstallRoot = $LocalAppDataRoot
} elseif ($RepoBreezeWin) {
    $InstallRoot = $RepoBreezeWin
} else {
    $InstallRoot = $LocalAppDataRoot
}

$RuntimeDir = Join-Path $InstallRoot "runtime"
$CacheDir = Join-Path $InstallRoot "cache"
$VoicesDir = Join-Path $InstallRoot "voices"
New-Item -ItemType Directory -Path $RuntimeDir, $CacheDir, $VoicesDir -Force | Out-Null

Write-Host "============================================================"
Write-Host " oneByone - Windows Breeze-TTS-2.cpp Setup"
Write-Host " Model   : $HfRepo ($ModelFile)"
Write-Host " Runtime : $RuntimeDir"
Write-Host " Cache   : $CacheDir"
Write-Host "============================================================"

if (-not $SkipRuntime) {
    $existingServer = Get-ChildItem -Path $RuntimeDir -Filter "breeze-server.exe" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($ImportRuntime) {
        if (-not (Test-Path -LiteralPath $ImportRuntime)) {
            throw "ImportRuntime path not found: $ImportRuntime"
        }
        if ((Get-Item -LiteralPath $ImportRuntime) -is [System.IO.DirectoryInfo]) {
            Write-Host "[1/2] Copying runtime directory from $ImportRuntime ..."
            Copy-Item -Path (Join-Path $ImportRuntime "*") -Destination $RuntimeDir -Recurse -Force
        } elseif ($ImportRuntime -match "\.zip$") {
            Write-Host "[1/2] Extracting runtime zip $ImportRuntime ..."
            Expand-Archive -Path $ImportRuntime -DestinationPath $RuntimeDir -Force
        } else {
            throw "ImportRuntime must be a .zip file or directory: $ImportRuntime"
        }
    } elseif ($existingServer) {
        Write-Host "[1/2] breeze-server.exe already installed: $($existingServer.FullName)"
    } else {
        $zipPath = Join-Path $env:TEMP $CppZipName
        Write-Host "[1/2] Downloading Windows Vulkan runtime ($CppReleaseTag) ..."
        Invoke-ResumableDownload -Url $CppReleaseUrl -Destination $zipPath
        Write-Host "[1/2] Extracting $CppZipName -> $RuntimeDir ..."
        Expand-Archive -Path $zipPath -DestinationPath $RuntimeDir -Force
    }

    $serverExe = Get-ChildItem -Path $RuntimeDir -Filter "breeze-server.exe" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $serverExe) {
        throw "breeze-server.exe not found inside $RuntimeDir after installation."
    }
    Write-Host "OK: Runtime ready at $($serverExe.FullName)"
}

if (-not $SkipModel) {
    $destModel = Join-Path $CacheDir $ModelFile
    if ($ImportModel) {
        if (-not (Test-Path -LiteralPath $ImportModel)) {
            throw "ImportModel path not found: $ImportModel"
        }
        $srcGguf = $null
        if ((Get-Item -LiteralPath $ImportModel) -is [System.IO.DirectoryInfo]) {
            $found = Get-ChildItem -Path $ImportModel -Filter "*.gguf" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
            if (-not $found) {
                throw "No .gguf file found under $ImportModel"
            }
            $srcGguf = $found.FullName
            $destModel = Join-Path $CacheDir $found.Name
        } else {
            $srcGguf = $ImportModel
            $destModel = Join-Path $CacheDir (Split-Path -Leaf $ImportModel)
        }
        Write-Host "[2/2] Importing local GGUF model -> $destModel ..."
        Copy-Item -LiteralPath $srcGguf -Destination $destModel -Force
    } else {
        $baseHost = if ($Source -eq "hf-mirror") { "https://hf-mirror.com" } else { "https://huggingface.co" }
        $modelUrl = "$baseHost/$HfRepo/resolve/$HfRevision/$ModelFile"
        Write-Host "[2/2] Downloading $ModelFile from $Source (resumable) ..."
        Invoke-ResumableDownload -Url $modelUrl -Destination $destModel
    }

    $bytes = (Get-Item -LiteralPath $destModel).Length
    if ($bytes -lt 1000000000) {
        throw "GGUF file size looks incomplete ($bytes bytes): $destModel. Re-run to resume download."
    }
    $gb = [Math]::Round($bytes / 1GB, 2)
    Write-Host "OK: Model ready at $destModel ($gb GB)"
}

Write-Host ""
Write-Host "Setup complete! Next step:"
Write-Host "  1) Start Breeze Windows TTS:  work\BreezeWin\start.bat"
Write-Host "  2) Or launch full Tutor Web:  work\BreezeWin\start_tutor_win.bat"

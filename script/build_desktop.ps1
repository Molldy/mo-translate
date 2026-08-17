<#
.SYNOPSIS
    Build the MoTranslate (MoTranslate-next) Windows desktop + CLI bundle locally.

.DESCRIPTION
    Mirrors .github/workflows/exe-build.yml and produces a portable folder:

        build/
          MoTranslate.exe   # desktop app (PyWebView window, no console)
          pdf2zh.exe             # CLI / browser mode
          _pystand_static.int    # PyStand bootstrap script
          icon.ico / icon.png    # app icon
          runtime/               # embedded Python
          site-packages/         # all Python deps
          offline_assets_*.zip   # babeldoc models/fonts/CMap (~217 MB)

    Downloads are verified (zip signature + size) and fall back to China mirrors
    (Huawei Cloud, npmmirror) when python.org / GitHub are unreachable.

.PARAMETER OutputDir
    Output directory name, default "build".

.PARAMETER PythonVersion
    Embedded Python version, default 3.13.3 (same as CI).

.PARAMETER SkipOfflineAssets
    Skip generating the babeldoc offline asset package (requires downloading ~400 MB model cache on first run).

.EXAMPLE
    .\script\build_desktop.ps1
    .\script\build_desktop.ps1 -OutputDir dist -SkipOfflineAssets

.NOTES
    Requires: uv (https://docs.astral.sh/uv/), internet access.
    The output folder is portable - copy it anywhere and double-click MoTranslate.exe.
    See USAGE.md for packaging & installation details.
#>
[CmdletBinding()]
param(
    [string]$OutputDir = "build",
    [string]$PythonVersion = "3.13.3",
    [switch]$SkipOfflineAssets
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$build = Join-Path $root $OutputDir
$dep = Join-Path $root "dep_build"

function Step([string]$name) { Write-Host "`n==== $name ====" -ForegroundColor Cyan }

# ---------- helpers ----------
function Test-ZipFile {
    param([string]$Path, [int]$MinSize = 50000)
    if (-not (Test-Path $Path)) { return $false }
    $len = (Get-Item $Path).Length
    if ($len -lt $MinSize) { return $false }
    # Validate by scanning the tail for the End-Of-Central-Directory signature
    # "PK\x05\x06" (the last 22..65557 bytes of a zip). This rejects truncated
    # or corrupt downloads that a header-only check would pass.
    try {
        $tailLen = [math]::Min($len, 65557)
        $fs = [System.IO.File]::OpenRead($Path)
        try {
            $null = $fs.Seek($len - $tailLen, [System.IO.SeekOrigin]::Begin)
            $buf = New-Object byte[] $tailLen
            $read = $fs.Read($buf, 0, $tailLen)
        } finally {
            $fs.Close()
        }
        for ($i = 0; $i -lt $read - 4; $i++) {
            if ($buf[$i] -eq 0x50 -and $buf[$i + 1] -eq 0x4B -and `
                $buf[$i + 2] -eq 0x05 -and $buf[$i + 3] -eq 0x06) {
                return $true
            }
        }
        return $false
    } catch {
        return $false
    }
}

function Get-ZipWithFallback {
    param([string[]]$Urls, [string]$OutFile, [string]$Desc, [int]$MinSize = 50000)
    if (Test-ZipFile $OutFile $MinSize) {
        Write-Host "  cached: $OutFile"
        return $true
    }
    if (Test-Path $OutFile) { Remove-Item $OutFile -Force }
    foreach ($u in $Urls) {
        try {
            Write-Host "  downloading: $u"
            Invoke-WebRequest -Uri $u -OutFile $OutFile -TimeoutSec 300
            if (Test-ZipFile $OutFile $MinSize) {
                Write-Host "  OK ($((Get-Item $OutFile).Length) bytes)"
                return $true
            }
            Write-Host "  invalid file from this source, trying next"
        } catch {
            Write-Host "  failed: $($_.Exception.Message)"
        }
    }
    Write-Host "ERROR: could not download $Desc from any source" -ForegroundColor Red
    Write-Host "HINT: download it manually and place a valid file at: $OutFile" -ForegroundColor Yellow
    Write-Host "      then re-run the script." -ForegroundColor Yellow
    return $false
}

# ---------- 0. preflight ----------
Step "Check tools"
if (-not (Get-Command uv -ErrorAction SilentlyContinue)) {
    Write-Host "uv not found. Install it first: winget install astral-sh.uv" -ForegroundColor Red
    exit 1
}

Step "Create directories"
New-Item -ItemType Directory -Force -Path $build, "$build/runtime", $dep | Out-Null
Write-Host "Output dir: $build"

# ---------- 1. embedded Python ----------
Step "Download embedded Python $PythonVersion"
$pythonZip = Join-Path $dep "python.zip"
$pyUrls = @(
    "https://www.python.org/ftp/python/$PythonVersion/python-$PythonVersion-embed-amd64.zip",
    "https://mirrors.huaweicloud.com/python/$PythonVersion/python-$PythonVersion-embed-amd64.zip",
    "https://mirrors.tuna.tsinghua.edu.cn/python/$PythonVersion/python-$PythonVersion-embed-amd64.zip",
    "https://registry.npmmirror.com/-/binary/python/$PythonVersion/python-$PythonVersion-embed-amd64.zip"
)
if (-not (Get-ZipWithFallback -Urls $pyUrls -OutFile $pythonZip -Desc "embedded Python")) { exit 1 }
try {
    Expand-Archive -Path $pythonZip -DestinationPath "$build/runtime" -Force
} catch {
    Write-Host "ERROR: expand python.zip failed: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
if (-not (Test-Path "$build/runtime/python.exe")) {
    Write-Host "ERROR: python.exe missing in runtime/ after extraction" -ForegroundColor Red
    exit 1
}

# ---------- 2. PyStand ----------
Step "Download PyStand"
$pystandZip = Join-Path $dep "PyStand.zip"
$psUrls = @(
    "https://github.com/skywind3000/PyStand/releases/download/1.1.4/PyStand-v1.1.4-exe.zip",
    "https://ghfast.top/https://github.com/skywind3000/PyStand/releases/download/1.1.4/PyStand-v1.1.4-exe.zip"
)
$pystandDir = Join-Path $dep "PyStand"
if (-not (Test-Path (Join-Path $pystandDir "PyStand-x64-GUI/PyStand.exe"))) {
    if (-not (Get-ZipWithFallback -Urls $psUrls -OutFile $pystandZip -Desc "PyStand")) { exit 1 }
    try {
        Expand-Archive -Path $pystandZip -DestinationPath $pystandDir -Force
    } catch {
        Write-Host "ERROR: expand PyStand.zip failed: $($_.Exception.Message)" -ForegroundColor Red
        exit 1
    }
}
if (-not (Test-Path (Join-Path $pystandDir "PyStand-x64-CLI/PyStand.exe")) -or
    -not (Test-Path (Join-Path $pystandDir "PyStand-x64-GUI/PyStand.exe"))) {
    Write-Host "ERROR: PyStand exes not found after extraction" -ForegroundColor Red
    exit 1
}
Copy-Item (Join-Path $pystandDir "PyStand-x64-CLI/PyStand.exe") (Join-Path $build "pdf2zh.exe") -Force
Copy-Item (Join-Path $pystandDir "PyStand-x64-GUI/PyStand.exe") (Join-Path $build "MoTranslate.exe") -Force
Write-Host "exe ready"

# ---------- 3. dependencies ----------
Step "Create venv and install deps (incl. pywebview)"
$venv = Join-Path $dep "venv"
$py = Join-Path $venv "Scripts/python.exe"
uv venv $venv
Push-Location $root
try {
    uv pip install --python $py .
    uv pip install --python $py "pywebview>=5,<6"
}
finally {
    Pop-Location
}

Step "Copy site-packages to build/"
Copy-Item (Join-Path $venv "Lib/site-packages") (Join-Path $build "site-packages") -Recurse -Force

# ---------- 4. bootstrap + icon ----------
Step "Copy bootstrap script and icon"
Copy-Item (Join-Path $root "script/_pystand_static.int") (Join-Path $build "_pystand_static.int") -Force
Copy-Item (Join-Path $root "pdf2zh_next/assets/icon.ico") (Join-Path $build "icon.ico") -Force
Copy-Item (Join-Path $root "pdf2zh_next/assets/icon.png") (Join-Path $build "icon.png") -Force

# ---------- 5. babeldoc offline assets ----------
if (-not $SkipOfflineAssets) {
    Step "Generate babeldoc offline assets (first run downloads ~400 MB model cache)"
    & (Join-Path $venv "Scripts/babeldoc.exe") --generate-offline-assets $build
    if ($LASTEXITCODE -ne 0) { Write-Host "offline assets generation failed" -ForegroundColor Red; exit 1 }
} else {
    Write-Host "Skipped offline assets (-SkipOfflineAssets)"
}

# ---------- 6. exe icon + version info ----------
Step "Set exe icon and version info (rcedit)"
$rcedit = Join-Path $dep "rcedit-x64.exe"
if (-not (Test-Path $rcedit)) {
    $rcUrls = @(
        "https://github.com/electron/rcedit/releases/download/v2.0.0/rcedit-x64.exe",
        "https://ghfast.top/https://github.com/electron/rcedit/releases/download/v2.0.0/rcedit-x64.exe"
    )
    $ok = $false
    foreach ($u in $rcUrls) {
        try {
            Invoke-WebRequest -Uri $u -OutFile $rcedit -TimeoutSec 120
            if ((Get-Item $rcedit).Length -gt 100000) { $ok = $true; break }
        } catch { }
    }
    if (-not $ok) { Write-Host "ERROR: rcedit download failed (icons will be skipped)" -ForegroundColor Yellow }
}
if (Test-Path $rcedit) {
    & $rcedit (Join-Path $build "MoTranslate.exe") --set-icon (Join-Path $build "icon.ico") `
        --set-version-string "ProductName" "MoTranslate" `
        --set-version-string "FileDescription" "MoTranslate" `
        --set-file-version "2.8.2.0" --set-product-version "2.8.2.0"
    & $rcedit (Join-Path $build "pdf2zh.exe") --set-icon (Join-Path $build "icon.ico") `
        --set-version-string "ProductName" "MoTranslate" `
        --set-version-string "FileDescription" "MoTranslate - PDF Translator" `
        --set-file-version "2.8.2.0" --set-product-version "2.8.2.0"
} else {
    Write-Host "WARNING: skipping rcedit icon/version step" -ForegroundColor Yellow
}

# ---------- 7. summary ----------
Step "Build finished"
Get-ChildItem $build | Select-Object Name, @{n='SizeMB';e={[math]::Round($_.Length/1MB,1)}} | Format-Table -AutoSize
$zip = Get-ChildItem (Join-Path $build "offline_assets_*.zip") -ErrorAction SilentlyContinue | Select-Object -First 1
Write-Host "Desktop: $(Join-Path $build 'MoTranslate.exe')" -ForegroundColor Green
Write-Host "CLI:     $(Join-Path $build 'pdf2zh.exe')" -ForegroundColor Green
if ($zip) { Write-Host "Offline assets: $($zip.Name) ($([math]::Round($zip.Length/1MB,1)) MB)" -ForegroundColor Green }
Write-Host ""
Write-Host "Install: the '$build' folder is the portable app. Copy it anywhere and double-click MoTranslate.exe. See USAGE.md."

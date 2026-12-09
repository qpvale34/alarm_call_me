param(
  [string]$Serial = "",
  [string]$Package = "com.example.notecaller",
  [string]$ArtifactRoot = "artifacts/android-smoke",
  [switch]$ClearLogcat
)

$ErrorActionPreference = "Stop"

function Invoke-Adb {
  param([string[]]$Arguments)

  if ($Serial -ne "") {
    & adb -s $Serial @Arguments
  } else {
    & adb @Arguments
  }
}

if (-not (Get-Command adb -ErrorAction SilentlyContinue)) {
  throw "adb was not found on PATH."
}

if ($Serial -eq "") {
  $devices = (& adb devices) |
    Select-String -Pattern "device$" |
    ForEach-Object { ($_ -split "\s+")[0] }

  if ($devices.Count -eq 0) {
    throw "No adb device is connected."
  }

  if ($devices.Count -gt 1) {
    throw "Multiple adb devices are connected. Pass -Serial <serial>."
  }

  $Serial = $devices[0]
}

$timestamp = Get-Date -Format "yyyyMMdd-HHmmss"
$artifactDir = Join-Path $ArtifactRoot $timestamp
New-Item -ItemType Directory -Force -Path $artifactDir | Out-Null

if ($ClearLogcat) {
  Invoke-Adb -Arguments @("logcat", "-c") | Out-Null
}

$metadata = @(
  "serial=$Serial"
  "package=$Package"
  "timestamp=$timestamp"
  "device=$((Invoke-Adb -Arguments @("shell", "getprop", "ro.product.model")) -join ' ')"
  "android=$((Invoke-Adb -Arguments @("shell", "getprop", "ro.build.version.release")) -join ' ')"
  "sdk=$((Invoke-Adb -Arguments @("shell", "getprop", "ro.build.version.sdk")) -join ' ')"
)
$metadata | Set-Content -Path (Join-Path $artifactDir "metadata.txt") -Encoding UTF8

Invoke-Adb -Arguments @("shell", "cmd", "package", "resolve-activity", "--brief", $Package) |
  Set-Content -Path (Join-Path $artifactDir "activity.txt") -Encoding UTF8

Invoke-Adb -Arguments @("shell", "dumpsys", "package", $Package) |
  Set-Content -Path (Join-Path $artifactDir "package.txt") -Encoding UTF8

Invoke-Adb -Arguments @("exec-out", "uiautomator", "dump", "/dev/tty") |
  Set-Content -Path (Join-Path $artifactDir "ui.xml") -Encoding UTF8

$screenPath = Join-Path $artifactDir "screen.png"
if ($Serial -ne "") {
  & adb -s $Serial exec-out screencap -p > $screenPath
} else {
  & adb exec-out screencap -p > $screenPath
}

Invoke-Adb -Arguments @("shell", "dumpsys", "gfxinfo", $Package) |
  Set-Content -Path (Join-Path $artifactDir "gfxinfo.txt") -Encoding UTF8

Invoke-Adb -Arguments @("shell", "dumpsys", "gfxinfo", $Package, "framestats") |
  Set-Content -Path (Join-Path $artifactDir "gfxinfo-framestats.txt") -Encoding UTF8

Invoke-Adb -Arguments @("logcat", "-d") |
  Set-Content -Path (Join-Path $artifactDir "logcat.txt") -Encoding UTF8

Invoke-Adb -Arguments @("logcat", "-b", "crash", "-d") |
  Set-Content -Path (Join-Path $artifactDir "crash.txt") -Encoding UTF8

Write-Host "Android smoke artifacts written to $artifactDir"

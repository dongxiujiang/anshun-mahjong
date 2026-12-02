param(
    [string]$GodotExe = "C:\Users\xiu\Desktop\Godot_v4.7.2-stable_win64.exe",
    [string]$Preset = "Android Internal QA",
    [string]$OutputApk = "C:\Users\xiu\Desktop\Mahjong-Godot\build\dongxiu-remake-25d.apk",
    [switch]$Release,
    [string]$JavaHome = "",
    [string]$AndroidHome = ""
)

$ErrorActionPreference = "Stop"

function Get-Java17Output([string]$JavaBin) {
    if (-not (Test-Path -LiteralPath $JavaBin -PathType Leaf)) { return }

    $ErrorActionPreference = "Continue"
    $output = (& $JavaBin -XshowSettings:properties -version 2>&1) -join "`n"
    if ($LASTEXITCODE -eq 0 -and $output -match '(?m)^(?:openjdk|java) version "17(?:[.+-][^"]*)?"') {
        return $output
    }
}

function Find-JavaHome([string]$RequestedHome, [string]$BuildDir) {
    $roots = @(
        (Join-Path $BuildDir "tools\java"),
        "C:\Program Files\Eclipse Adoptium",
        "C:\Program Files\Microsoft",
        "C:\Program Files\Java"
    )
    $candidates = @($RequestedHome, $env:JAVA_HOME) + @(foreach ($root in $roots) {
        Get-ChildItem -LiteralPath $root -Directory -Filter "jdk-17*" -ErrorAction SilentlyContinue |
            Sort-Object -Property @{
                Expression = {
                    if ($_.Name -match '^jdk-(17(?:\.\d+){1,3})') { [version]$Matches[1] } else { [version]'17.0' }
                }
            }, @{
                Expression = { if ($_.Name -match '\+(\d+)') { [int]$Matches[1] } else { 0 } }
            }, Name -Descending | Select-Object -ExpandProperty FullName
    })
    foreach ($candidate in $candidates) {
        if ($candidate -and (Get-Java17Output (Join-Path $candidate "bin\java.exe"))) {
            return (Resolve-Path -LiteralPath $candidate).Path
        }
    }

    foreach ($java in (Get-Command java.exe -CommandType Application -All -ErrorAction SilentlyContinue)) {
        $output = Get-Java17Output $java.Source
        if ($output -match '(?m)^\s*java\.home\s*=\s*(.+)$') {
            $candidate = $Matches[1].Trim()
            if (Test-Path -LiteralPath (Join-Path $candidate "bin\java.exe") -PathType Leaf) {
                return $candidate
            }
        }
    }

    throw 'No usable JDK 17 found. Install it under build\tools\java\jdk-17... with bin\java.exe, pass -JavaHome, or set $env:JAVA_HOME to the JDK 17 directory.'
}

function Find-AndroidHome([string]$RequestedHome, [string]$BuildDir) {
    $candidates = @($RequestedHome, $env:ANDROID_HOME, $env:ANDROID_SDK_ROOT, (Join-Path $BuildDir "tools\android-sdk"))
    if ($env:LOCALAPPDATA) { $candidates += Join-Path $env:LOCALAPPDATA "Android\Sdk" }
    foreach ($candidate in $candidates) {
        if (-not $candidate) { continue }
        foreach ($component in @("platforms", "build-tools", "platform-tools")) {
            if (Test-Path -LiteralPath (Join-Path $candidate $component) -PathType Container) {
                return (Resolve-Path -LiteralPath $candidate).Path
            }
        }
    }

    throw 'No Android SDK found. Install it under build\tools\android-sdk, pass -AndroidHome, or set $env:ANDROID_HOME or $env:ANDROID_SDK_ROOT to the SDK directory. It must contain platforms, build-tools, or platform-tools.'
}

function Assert-ReleaseEngine($ApkArchive, [string]$TemplatePath) {
    $template = [System.IO.Compression.ZipFile]::OpenRead($TemplatePath)
    try {
        $engines = @($ApkArchive.Entries | Where-Object { $_.FullName -match '^lib/[^/]+/libgodot_android\.so$' })
        if ($engines.Count -eq 0) { throw "APK has no Godot engine libraries." }
        foreach ($engine in $engines) {
            $expected = $template.GetEntry(($engine.FullName -replace '^lib/', 'jni/'))
            if ($null -eq $expected) { throw "Release template does not contain $($engine.FullName)." }
            $actualStream = $engine.Open()
            $expectedStream = $expected.Open()
            try {
                $actualHash = (Get-FileHash -InputStream $actualStream -Algorithm SHA256).Hash
                $expectedHash = (Get-FileHash -InputStream $expectedStream -Algorithm SHA256).Hash
                if ($actualHash -ne $expectedHash) {
                    throw "Release verification failed: $($engine.FullName) is not the release engine."
                }
            } finally {
                $actualStream.Dispose()
                $expectedStream.Dispose()
            }
        }
    } finally { $template.Dispose() }
}

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$GameDir = Join-Path $RepoRoot "remake\game"
$Version = Get-Content (Join-Path $RepoRoot "remake\version.json") -Raw | ConvertFrom-Json
$projectConfig = Get-Content (Join-Path $GameDir "project.godot")
if ($projectConfig -notcontains "version_code=$($Version.version_code)" -or
    $projectConfig -notcontains ('config/version="{0}"' -f $Version.version)) {
    throw "The in-game update version must match remake/version.json before export."
}
$BuildDir = Join-Path $RepoRoot "build"
$JavaHome = Find-JavaHome $JavaHome $BuildDir
$AndroidHome = Find-AndroidHome $AndroidHome $BuildDir
$AndroidUserHome = Join-Path $BuildDir "android-home"
$GradleTmp = Join-Path $BuildDir "gradle-tmp"
$StaleAssetsDir = Join-Path $GameDir "android\build\src\main\assets"
$StaleOutputsDir = Join-Path $GameDir "android\build\build\outputs\apk"

New-Item -ItemType Directory -Force -Path $AndroidUserHome, $GradleTmp, (Split-Path -Parent $OutputApk) | Out-Null

$env:JAVA_HOME = $JavaHome
$env:ANDROID_HOME = $AndroidHome
$env:ANDROID_SDK_ROOT = $AndroidHome
$env:ANDROID_USER_HOME = $AndroidUserHome
$env:TEMP = $GradleTmp
$env:TMP = $GradleTmp
$env:GRADLE_OPTS = "-Djava.io.tmpdir=$GradleTmp"
$env:PATH = "$(Join-Path $JavaHome 'bin');$env:PATH"

if (-not (Test-Path $GodotExe)) {
    throw "Godot executable not found: $GodotExe"
}

if ((Split-Path -Leaf $OutputApk) -match '^dongxiu-mahjong-\d' -and -not $Release) {
    throw "Published APK filenames require -Release. Use a QA filename for a debug build."
}

$JavaBin = Join-Path $JavaHome "bin\java.exe"
Write-Host "[1/4] Checking Java runtime..." -ForegroundColor Cyan
$prevPref = $ErrorActionPreference
$ErrorActionPreference = "Continue"
& $JavaBin -version
$javaExit = $LASTEXITCODE
$ErrorActionPreference = $prevPref
if ($javaExit -ne 0) {
    throw "Java runtime failed to start (exit code $javaExit). If running inside a restricted sandbox, run this script directly in your local PowerShell terminal."
}

Write-Host "[2/4] Cleaning stale Android export cache..." -ForegroundColor Cyan
# Resolve deletion targets before cleaning generated files.
foreach ($target in @($StaleAssetsDir, $StaleOutputsDir)) {
    $absolute = [System.IO.Path]::GetFullPath($target)
    if (-not $absolute.StartsWith($GameDir + [System.IO.Path]::DirectorySeparatorChar, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "Export cache target is outside the game directory: $absolute"
    }
}
if (Test-Path $StaleAssetsDir) {
    Remove-Item -Recurse -Force $StaleAssetsDir
}
if (Test-Path $StaleOutputsDir) {
    Remove-Item -Recurse -Force $StaleOutputsDir
}
if (Test-Path $OutputApk) {
    Remove-Item -Force $OutputApk
}

Write-Host "[3/4] Exporting Android APK via Godot ($Preset)..." -ForegroundColor Cyan
$ExportFlag = if ($Release) { "--export-release" } else { "--export-debug" }
# Quote arguments explicitly for Windows PowerShell 5.1 Start-Process compatibility
$ExportArgs = @(
    "--headless",
    "--path", "`"$GameDir`"",
    $ExportFlag, "`"$Preset`"",
    "`"$OutputApk`""
)
$proc = Start-Process -FilePath $GodotExe -ArgumentList $ExportArgs -Wait -PassThru -NoNewWindow
$godotExit = $proc.ExitCode
if ($godotExit -ne 0 -or -not (Test-Path $OutputApk)) {
    throw "Godot Android export failed (exit code $godotExit)."
}

Write-Host "[4/4] Verifying APK signature and metadata..." -ForegroundColor Cyan
Write-Host "  Expected version: $($Version.version) (code $($Version.version_code))"
$BuildToolsPath = Join-Path $AndroidHome "build-tools"
$BuildToolsDir = if (Test-Path -LiteralPath $BuildToolsPath -PathType Container) {
    Get-ChildItem -LiteralPath $BuildToolsPath -Directory | Sort-Object Name -Descending | Select-Object -First 1
}
if ($BuildToolsDir) {
    $ApkSigner = Join-Path $BuildToolsDir.FullName "apksigner.bat"
    if (Test-Path $ApkSigner) {
        $ErrorActionPreference = "Continue"
        & $ApkSigner verify --print-certs $OutputApk
        $signExit = $LASTEXITCODE
        $ErrorActionPreference = $prevPref
        if ($signExit -ne 0) {
            throw "APK signature verification failed (exit code $signExit)."
        }
    }
    $Aapt2 = Join-Path $BuildToolsDir.FullName "aapt2.exe"
    if (Test-Path $Aapt2) {
        $ErrorActionPreference = "Continue"
        $badging = (& $Aapt2 dump badging $OutputApk 2>&1) -join "`n"
        $aaptExit = $LASTEXITCODE
        $ErrorActionPreference = $prevPref
        if ($aaptExit -ne 0) { throw "aapt2 dump badging failed (exit code $aaptExit)." }
        if ($badging -notmatch "package: name='com\.anshun\.mahjong\.remake\.qa'\s+versionCode='$($Version.version_code)'\s+versionName='$([regex]::Escape($Version.version))'") {
            $firstLine = ($badging -split "`n" | Select-Object -First 1)
            throw "APK manifest verification failed: expected com.anshun.mahjong.remake.qa $($Version.version) ($($Version.version_code)), got: $firstLine"
        }
        if ($Release) {
            $ErrorActionPreference = "Continue"
            $manifestTree = (& $Aapt2 dump xmltree $OutputApk --file AndroidManifest.xml 2>&1) -join "`n"
            $ErrorActionPreference = $prevPref
            if ($manifestTree -match 'android:debuggable[^\r\n]*=(true|0xffffffff)') {
                throw "Release verification failed: AndroidManifest.xml has debuggable=true."
            }
        }
    }
}

Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip = [System.IO.Compression.ZipFile]::OpenRead($OutputApk)
try {
    if ($Release) {
        Assert-ReleaseEngine $zip (Join-Path $GameDir "android\build\libs\release\godot-lib.template_release.aar")
    }
    $names = @($zip.Entries | ForEach-Object { $_.FullName })
    $mustHave = @("TileResinSmooth", "MainLobbyBuilder", "LeaveConfirmOverlay", "PatchBoot", "UpdateManager", "UpdateDialog", "TableTheme", "CareerPanel", "TingAssistantOverlay", "StatusTelemetryBar", "MahjongNames", "FlipChickenReveal", "table-layout.json", "tile_select", "master_policy_v1.bin", "pro_policy_v2.bin", "ProFeatures", "MasterPolicy", "RoundReviewPanel", "NovicePolicy", "AiStylePolicy")
    $mustNotHave = @("LayoutDesigner", "SeatedCharacter", "character_01_seated", "assets/tests/")
    foreach ($token in $mustHave) {
        if (-not ($names | Where-Object { $_ -like "*$token*" } | Select-Object -First 1)) {
            throw "APK verification failed: missing expected asset/script matching '$token'."
        }
    }
    foreach ($token in $mustNotHave) {
        if ($names | Where-Object { $_ -like "*$token*" } | Select-Object -First 1) {
            throw "APK verification failed: stale/excluded entry still present matching '$token'."
        }
    }
} finally {
    $zip.Dispose()
}

$Info = Get-Item $OutputApk
$Hash = (Get-FileHash $OutputApk -Algorithm SHA256).Hash
$SizeMB = [math]::Round($Info.Length / 1MB, 2)

Write-Host ""
Write-Host "APK build and verification succeeded!" -ForegroundColor Green
Write-Host "  Output : $($Info.FullName)"
Write-Host "  Size   : $SizeMB MB"
Write-Host "  SHA256 : $Hash"

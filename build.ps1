param(
    [string]$Version = '1.0.3'
)

$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$src = Join-Path $root 'module'
$dist = Join-Path $root 'dist'
$zip = Join-Path $dist "USB-Mode-v$Version.zip"

if (-not (Test-Path $src)) {
    throw "module directory not found: $src"
}

$propFile = Join-Path $src 'module.prop'
$versionLine = Select-String -Path $propFile -Pattern '^version=' | Select-Object -First 1
$propVersion = if ($versionLine) { ($versionLine.Line -split '=', 2)[1].Trim() } else { '' }
if ($propVersion -ne "v$Version") {
    throw "module.prop version '$propVersion' does not match -Version 'v$Version'"
}

New-Item -ItemType Directory -Force -Path $dist | Out-Null
if (Test-Path $zip) {
    Remove-Item $zip -Force
}

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

# Build the zip manually so entry names always use forward slashes
# (ZipFile.CreateFromDirectory on Windows PowerShell writes backslashes,
#  which some Android module installers do not accept).
$fileStream = [System.IO.File]::Open($zip, [System.IO.FileMode]::Create)
$archive = New-Object System.IO.Compression.ZipArchive($fileStream, [System.IO.Compression.ZipArchiveMode]::Create)
try {
    Get-ChildItem -Path $src -Recurse -File | ForEach-Object {
        $relative = $_.FullName.Substring($src.Length + 1).Replace('\', '/')
        $entry = $archive.CreateEntry($relative, [System.IO.Compression.CompressionLevel]::Optimal)
        $entry.LastWriteTime = $_.LastWriteTime
        $entryStream = $entry.Open()
        try {
            $input = [System.IO.File]::OpenRead($_.FullName)
            try {
                $input.CopyTo($entryStream)
            } finally {
                $input.Dispose()
            }
        } finally {
            $entryStream.Dispose()
        }
    }
} finally {
    $archive.Dispose()
    $fileStream.Dispose()
}

# Verify zip layout and required files
$readArchive = [System.IO.Compression.ZipFile]::OpenRead($zip)
try {
    $names = @($readArchive.Entries | ForEach-Object { $_.FullName })
    $required = @(
        'module.prop',
        'customize.sh',
        'post-fs-data.sh',
        'service.sh',
        'action.sh',
        'uninstall.sh',
        'usb_mode.sh',
        'webroot/index.html',
        'webroot/app.js',
        'webroot/style.css',
        'META-INF/com/google/android/update-binary',
        'META-INF/com/google/android/updater-script'
    )
    foreach ($item in $required) {
        if ($names -notcontains $item) {
            throw "zip is missing: $item"
        }
    }
    if ($names -contains 'module/module.prop') {
        throw 'zip layout error: module.prop must be at zip root'
    }
} finally {
    $readArchive.Dispose()
}

$size = [math]::Round((Get-Item $zip).Length / 1KB, 1)
Write-Host "Built: $zip ($size KB)" -ForegroundColor Green
Write-Host "Module id: usb_mode, version: v$Version"

# Keep the manager-facing update manifest in sync with every build.
$codeLine = Select-String -Path $propFile -Pattern '^versionCode=' | Select-Object -First 1
$versionCode = if ($codeLine) { [int](($codeLine.Line -split '=', 2)[1].Trim()) } else { 0 }
if ($versionCode -le 0) {
    throw "module.prop versionCode is missing or invalid"
}
$updateJson = [ordered]@{
    version     = "v$Version"
    versionCode = $versionCode
    zipUrl      = "https://github.com/kazaf080726/usb-mode-controller/releases/download/v$Version/USB-Mode-v$Version.zip"
    changelog   = "https://raw.githubusercontent.com/kazaf080726/usb-mode-controller/main/module/CHANGELOG.md"
}
$updatePath = Join-Path $root 'update.json'
$json = $updateJson | ConvertTo-Json
[System.IO.File]::WriteAllText($updatePath, $json + "`n", (New-Object System.Text.UTF8Encoding($false)))
Write-Host "Update manifest: $updatePath (versionCode=$versionCode)" -ForegroundColor Green


param(
    [string]$Mod,
    [string]$OutDir
)

$ErrorActionPreference = "Stop"
$root = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
if (-not $OutDir) { $OutDir = Join-Path $root "dist" }
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

if ($Mod) {
    $dirs = @(Get-Item (Join-Path $root $Mod))
} else {
    $dirs = @(Get-ChildItem $root -Directory | Where-Object { Test-Path (Join-Path $_.FullName "info.json") })
}

if ($dirs.Count -eq 0) {
    throw "No mod directories with info.json found in $root"
}

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

foreach ($dir in $dirs) {
    $infoPath = Join-Path $dir.FullName "info.json"
    if (-not (Test-Path $infoPath)) { throw "Missing info.json in $($dir.FullName)" }

    $info = Get-Content $infoPath -Raw | ConvertFrom-Json
    $name = $info.name
    $version = $info.version
    if (-not $name -or -not $version) { throw "info.json in $($dir.FullName) must define name and version" }

    $folder = "${name}_${version}"
    $zip = Join-Path $OutDir "${folder}.zip"
    if (Test-Path $zip) { Remove-Item $zip -Force }

    $fs = [IO.File]::Open($zip, [IO.FileMode]::Create)
    try {
        $archive = New-Object IO.Compression.ZipArchive($fs, [IO.Compression.ZipArchiveMode]::Create)
        try {
            Get-ChildItem $dir.FullName -Recurse -File | Sort-Object FullName | ForEach-Object {
                $rel = $_.FullName.Substring($dir.FullName.Length + 1).Replace("\", "/")
                $entryName = "$folder/$rel"
                [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
                    $archive, $_.FullName, $entryName, [IO.Compression.CompressionLevel]::Optimal)
            }
        } finally {
            $archive.Dispose()
        }
    } finally {
        $fs.Dispose()
    }

    Write-Host "Built $zip"
}

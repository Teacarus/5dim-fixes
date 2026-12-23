param(
    [Parameter(Mandatory = $true)]
    [string]$Mod,
    [string]$ModsDir
)

$ErrorActionPreference = "Stop"
$root = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
if (-not $ModsDir) { $ModsDir = Join-Path $env:APPDATA "Factorio\mods" }

$infoPath = Join-Path $root (Join-Path $Mod "info.json")
if (-not (Test-Path $infoPath)) { throw "No mod '$Mod' with info.json in $root" }
$info = Get-Content $infoPath -Raw | ConvertFrom-Json
$folder = "$($info.name)_$($info.version)"

$zip = Join-Path $root "dist\$folder.zip"
if (-not (Test-Path $zip)) {
    & (Join-Path $PSScriptRoot "build.ps1") -Mod $Mod
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path $zip)) { throw "Build failed for $Mod" }
}

New-Item -ItemType Directory -Force -Path $ModsDir | Out-Null
$unpacked = Join-Path $ModsDir $folder
if (Test-Path $unpacked) { Remove-Item $unpacked -Recurse -Force }
Copy-Item $zip (Join-Path $ModsDir "$folder.zip") -Force

$listPath = Join-Path $ModsDir "mod-list.json"
if (Test-Path $listPath) {
    $list = Get-Content $listPath -Raw | ConvertFrom-Json
    $entry = $list.mods | Where-Object { $_.name -eq $info.name }
    if ($entry) {
        $entry.enabled = $true
    } else {
        $list.mods += [pscustomobject]@{ name = $info.name; enabled = $true }
    }
    [IO.File]::WriteAllText($listPath, ($list | ConvertTo-Json -Depth 5), (New-Object Text.UTF8Encoding($false)))
}

Write-Host "Installed $folder to $ModsDir"

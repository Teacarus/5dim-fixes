# Factorio Mods

Source repository for Factorio 2.1 mods by [Teacarus](https://github.com/Teacarus).

## Layout

Each top-level directory with an `info.json` is one mod:

```
mods/
  teacarus-5dim-fixes/       # mod source (matches <name>_<version>)
  scripts/
    build.ps1                # packs each mod into dist/<name>_<version>.zip
    install.ps1              # copies a built zip to the local Factorio mods folder
  dist/                      # build output, not tracked
```

A mod directory keeps the regular Factorio mod layout (`info.json`, `data.lua`, `data-final-fixes.lua`, `control.lua`, `settings.lua`, `locale/`, `changelog.txt`, `thumbnail.png`).

## Build

```powershell
.\scripts\build.ps1                    # build all mods
.\scripts\build.ps1 -Mod teacarus-5dim-fixes
```

The script reads `name` and `version` from `info.json` and writes `dist/<name>_<version>.zip` with the `<name>_<version>/` folder at the archive root, as Factorio expects.

## Local testing

```powershell
.\scripts\install.ps1 -Mod teacarus-5dim-fixes
```

The script copies the latest built zip to `%APPDATA%\Factorio\mods` and removes an unpacked folder with the same name if present, so Factorio does not report a duplicate mod. Enable the mod in the game's mod list or in `mod-list.json`.

Headless data-stage check (uses the full local mod set):

```powershell
& "E:\SteamLibrary\steamapps\common\Factorio\bin\x64\factorio.exe" `
  --mod-directory "$env:APPDATA\Factorio\mods" --dump-data --disable-audio
Select-String -Path "$env:APPDATA\Factorio\factorio-current.log" -Pattern "Error|Script @__"
```

## Releasing

1. Bump `version` in the mod's `info.json` and add an entry to its `changelog.txt`.
2. Commit and push `main`.
3. Push a version tag:

```powershell
git tag v1.0.0
git push origin v1.0.0
```

The `release` workflow builds every mod and attaches the zips to a GitHub Release for that tag. Those zips are the files to upload to the [Factorio Mod Portal](https://mods.factorio.com/); the portal upload itself is manual (it needs a portal API key).

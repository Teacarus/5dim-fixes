# Teacarus' 5Dim Fixes

Source repository for the Factorio 2.1 mod [Teacarus' 5Dim Fixes](https://mods.factorio.com/mod/teacarus-5dim-fixes) by [Teacarus](https://github.com/Teacarus).

A bundle of three compatibility fixes for Factorio 2.1. Each fix only acts when the affected mods are installed:

- **5Dim fusion generator throughput** — rescales `max_fluid_usage` from each generator's nominal output, so every 5Dim tier reaches its rated power instead of capping at 50 MW. Controlled by startup settings.
- **5Dim main menu simulations** — removes obsolete `map_settings.steering` lines from `5dim_enemies` menu simulations, fixing `LuaMapSettings: unknown path steering`.
- **Alien Biomes water-cane autoplace** — restores the vanilla `water-cane` autoplace specification stripped by Alien Biomes, fixing the `yeters` planet load error with `5dim_yeters`.

It replaces the earlier standalone mods `5dim-fusion-flow-fix`, `zzz-5dim-menu-sim-fix` and `zzz-alien-biomes-water-cane-fix`.

## Layout

```
teacarus-5dim-fixes/   # mod source (matches <name>_<version>)
scripts/
  build.ps1            # packs the mod into dist/<name>_<version>.zip
  install.ps1          # copies the built zip to the local Factorio mods folder
dist/                  # build output, not tracked
```

The mod directory keeps the regular Factorio mod layout (`info.json`, `data-final-fixes.lua`, `settings.lua`, `locale/`, `changelog.txt`, `thumbnail.png`).

## Build

```powershell
.\scripts\build.ps1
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

1. Bump `version` in `teacarus-5dim-fixes/info.json` and add an entry to its `changelog.txt`.
2. Commit and push `main`.
3. Push a version tag:

```powershell
git tag v1.0.1
git push origin v1.0.1
```

The `release` workflow builds the mod and attaches the zip to a GitHub Release for that tag. Upload the zip to the [Factorio Mod Portal](https://mods.factorio.com/mod/teacarus-5dim-fixes/manage) manually (the portal upload needs an API key).

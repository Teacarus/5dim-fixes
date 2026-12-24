# 5Dim Fixes

Source repository for the Factorio 2.1 mod [5Dim Fixes](https://mods.factorio.com/mod/5dim-fixes) by [Teacarus](https://github.com/Teacarus).

## Fixes

- **5Dim fusion generators** — rescales `max_fluid_usage` so every tier reaches its nominal output.
- **5Dim main-menu simulations** — removes obsolete `map_settings.steering` lines and updates removed `LuaEntity.fluidbox` and furnace inventory APIs.
- **Alien Biomes water-cane** — restores the autoplace specification required by 5Dim Yeters.
- **5Dim roboports** — restores the recharge threshold on tiers 5–10 so roboports recover after a power outage.

## Build

```powershell
.\scripts\build.ps1
```

The script reads `name` and `version` from `info.json` and writes `dist/<name>_<version>.zip` with the `<name>_<version>/` folder at the archive root.

## Testing

Run a headless data-stage check with your Factorio executable and mod directory:

```powershell
factorio.exe --mod-directory <mods> --dump-data --disable-audio
Select-String -Path factorio-current.log -Pattern "Error|Script @__"
```

## Release

1. Bump `version` in `5dim-fixes/info.json` and add an entry to `5dim-fixes/changelog.txt`.
2. Commit and push `main`.
3. Push a version tag. The `release` workflow builds the mod and attaches the zip to a GitHub Release.
4. Upload the zip to the [Factorio Mod Portal](https://mods.factorio.com/mod/5dim-fixes/manage).

```powershell
git tag v1.0.2
git push origin v1.0.2
```

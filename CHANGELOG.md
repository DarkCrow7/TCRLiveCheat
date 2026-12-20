# Changelog

All notable changes to **TCR Live Cheat Menu (`TCRLiveCheat`)** are documented in this file.

## [1.0.4] - 2026-12-19

### Fixed
- **`Unlock Entire Research Tree Now (Player Only)`:** Fixed `GI.SavedGlobalWorld.Factions` vs. `PC.GlobalMapWorld.Factions` `ResearchesComplete` desync, filtered to live (`/Engine/Transient`) research widgets, called `GI:AddResearcheData`, prevented duplicate `GS:AddResearch` entries, and preserved `unlockResearchYear` overrides so cards never re-lock.

### Added
- **Fast / Instant Troop Replenishment (Player Only):** Added **`Replenish Armies & Garrisons Now`** (25-pass burst across `TCR_City_C:Reinforcements Army/Garrison/Wound Garrison`, `BoS_GlobalMapPawn_C:Update Field Reinforcements/Update Wounds/UpdateWidget`, and `Supply Player Army`) and **`Fast Troop Replenish & Heal (Player Only)`** toggle (auto-computes each general's Logistic/Fortitude level for a safe `+0.05` / 20× speed scale without going negative, sets `SupplyConvoyDelay = 5.0` & `NextSupplyConvoyTime = 0.0`, restores originals when toggled off).
- **UE4 Modding Reference:** Added `docs/UE4_MODDING_NOTES.md` documenting all verified UE 4.27.2 classes, `UFunction` signatures, GUID-suffixed Blueprint struct fields, formulas, and zero-lag UE4SS patterns for *Total Conflict: Resistance* (v86).

## [1.0.3] - 2026-12-19

### Fixed
- **Instant Laws & Child Law Unlocks:** Laws now complete natively via `OW_PlayerState_C:Add Player Law`, sync `PlayerState.PlayerState_Laws` to `GameInstance.PlayerState_Laws` (so laws persist across battles and saves), clear `Current Player Law`, and invoke `TCR_WidgetPoliticHUD_C:Update All Laws()` on the live Politics HUD widget. Verified live (`psLaws=5 giLaws=5 phRefreshed=1`).
- **Politics Header Sync:** `Auto-Maintain Minimums` (`minPolitic`, `minStability`, `minAuthority`) now calls the game's native `Add * Points` functions so the Politics UI header updates immediately.
- **Micro-Pauses / Audio Stutters:** Replaced 5s 272-widget `FindAllOf` + `UpdateResearch()`/`Check Disable Law()` rebuilds with cached live (`/Engine/Transient`) dirty-only 30s checks, throttled `minCash` to 10s with early exit, throttled city refresh to 30s and hidden `state.json` heartbeats to 15s, and stopped WPF polling while hidden in the System Tray.
- **Overlay Close Button (`×`):** Clicking `×` or pressing `Alt+F4` now hides to the System Tray so `F8` keeps working; right-click the tray icon → **Exit** to quit.

## [1.0.2] - 2026-12-19

### Fixed
- Fixed Politics / Laws getting stuck at `0 d.` (`1h`): `Instant Laws`, `Finish ALL Active`, and `Finish` now cap `Current Player Law` to **1 day (`24h`)** instead of `1h`, and perform a one-time rescue for any law previously stuck at `1h`.
- Fixed CI Lua validator to ignore comment lines so both `main` and release tag builds pass green.

### Changed
- Updated overlay toggle label to `Instant Laws (cap active law at 1d / 24h)`.
- Added read-only `## Law Internals` diagnostics to `ipc\diagnostics.txt`.

## [1.0.1] - 2026-12-19

### Fixed
- Switched release packaging from `PublishSingleFile=true` to a standard framework-dependent publish (`TCRLiveMenu.exe`, `TCRLiveMenu.dll`, `TCRLiveMenu.deps.json`, `TCRLiveMenu.runtimeconfig.json`), eliminating the appended PE overlay blob that triggered a low-confidence CrowdStrike Falcon ML false positive (`1/69` on VirusTotal).

### Added
- Full Windows PE assembly and version metadata (`Product`, `AssemblyTitle`, `Description`, `Company`, `Authors`, `Copyright`, `Version 1.0.1`) in `app/TCRLiveMenu.csproj`.
- Windows GitHub Actions CI build workflow (`.github/workflows/build.yml`) that validates `mod/scripts/main.lua`, compiles with `--warnaserror`, publishes the framework-dependent Win64 package, records SHA-256 checksums, and uploads verifiable artifacts.
- `SECURITY.md`, `CHANGELOG.md`, and an explicit single-player / unofficial mod disclaimer in `README.md`.

## [1.0.0] - 2026-12-19

### Added
- Initial public release for **Total Conflict: Resistance** (Global Campaign v86, UE 4.27, Windows x64).
- Off-GameThread UE4SS Lua live engine (`mod/scripts/main.lua`) with cached actor references and single-pass `CityCargo` updates.
- Dark `F8` WPF overlay with single-instance `Mutex`, native Windows System Tray icon, Win32 `HWND_TOPMOST` raising, and crash logging to `ipc\ui_error.log`.
- Continuous Repeatables toggles (`Off`, `Instant (1h)`, `Cap 6h`, `Cap 24h`, `5x Speed`, `10x Speed`), 100% Factory Efficiency, Instant Laws, and Auto-Maintain Minimums.
- Player-only year/lock bypass for Research and Laws, plus `Unlock Entire Research Tree Now (Player Only)`.
- Bulk resource/item grants, faction-aware **Best of the Best** elite packs, city boosts, army resupply, live combat percentage toggles, Fog of War toggle, and dev console runner.

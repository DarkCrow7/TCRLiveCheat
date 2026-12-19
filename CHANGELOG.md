# Changelog

All notable changes to **TCR Live Cheat Menu (`TCRLiveCheat`)** are documented in this file.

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

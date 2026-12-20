# TCR Live Cheat Menu (`TCRLiveCheat`)

A lightweight, **live on-the-fly cheat menu & F8 overlay** for **Total Conflict: Resistance** (Global Campaign v86, Unreal Engine 4.27, Windows x64). Edit resources, complete repeatables, bypass research year locks **for your faction only**, and spawn curated **"Best of the Best"** elite loadouts **without saving, exporting, or reloading**.

> **Disclaimer (Single-Player / Unofficial Mod):** This is an unofficial, fan-made modification intended strictly for **single-player / private offline campaigns**. It is not affiliated with or endorsed by the developers of *Total Conflict: Resistance*. Do not use it in multiplayer or where prohibited by a game's terms of service.

> **Zero third-party binaries bundled.** This repository contains only plain readable Lua (`mod/scripts/main.lua`) and C# / WPF source (`app/`). Install official **RE-UE4SS** separately from its GitHub releases. See [SECURITY.md](SECURITY.md) for verification details.

---

## Features

- **Repeatables (Continuous Toggles)**
  - `Off`, `Instant (1h)`, `Cap 6h`, `Cap 24h`, `5x Speed`, and `10x Speed` for **Research**, **Construction**, and **Production**
  - **100% Factory Efficiency** lock for active production lines
  - **Instant Laws** toggle (completes the active player law immediately via `Add Player Law`)
  - One-click **`Finish ALL Active`** + individual **`Finish`** buttons in the **Active Jobs** tab
  - **Auto-Maintain Minimums**: Political Power ≥ 500, National Cash ≥ 50K, Stability ≥ 100, Authority ≥ 100
- **Player-Only Unlocks (AI Unaffected)**
  - **Bypass Research Year & Lock Gates (Player Only)** — removes year & lock gates on your live `TCR_WidgetResearchElement_C` UI widgets only (`WorldDate` and AI factions remain locked)
  - **Bypass War-Only Law Locks (Player Only)** — clears `Is War Only` on your live `TCR_Widget_Laws_C` widgets only
  - **Unlock Entire Research Tree Now (Player Only)** — calls `AddResearch` strictly for your faction
- **Resources & Bulk Grants**
  - **`+100K All Resources / Town`** (all 23 campaign resources to every owned town in a single pass)
  - **`+100K All Items / Town`** (all 329 non-legacy catalog items)
  - **`+Visible`** (grant custom amount to every item matching your Search / Category filter)
  - Searchable catalog with **Scope** selector (`Capital City ★`, `All (Distribute)`, `Each Owned City`, or single town)
- **★ Best of the Best Elite Pack**
  - Auto-matches your faction bloc (**West / NATO**, **East / USSR**, or **Combined** for Islands/mixed), plus a manual dropdown override
  - Smart scaled quantities: **`+500`** top tanks/IFVs/artillery/planes/helicopters/UCAVs/ships/LCACs, **`+10,000`** top weapons/uniforms/optics/silencers, **`+100,000`** matching ammunition, shells & combat supplies
  - Follows your chosen **Scope** dropdown (`Capital City ★`, `All (Distribute)`, `Each Owned City`, or single town)
- **Cities, Army & Combat**
  - **Zero Hunger**, **Max Happiness (100)**, **+1,000 Population**, **+500 Reservists**
  - **Army Resupply & Fast Troop Replenish (Player Only)** — **`Replenish Armies & Garrisons Now`** (multi-pass burst across owned cities & battalions + `Supply Player Army`) and **`Fast Troop Replenish & Heal (Player Only)`** toggle (auto-scaled 20× per-general Logistic/Fortitude speed + continuous field/garrison reinforcement ticks, AI unaffected)
  - Live combat percentage toggles (originals restored when toggled off): **God Mode (0% Enemy Damage)**, **500% Player & Squad Damage**, **15% Weak Enemy Damage**
  - **Disable Fog of War** toggle + built-in Developer Console toggle & command runner
- **Zero-Lag Architecture**
  - All JSON encoding/decoding and disk I/O runs off the UE4 GameThread on `LoopAsync`'s background thread
  - Cached live actor references & single-pass `CityCargo` updates (**0ms** GameThread overhead when idle)
  - Framework-dependent `TCRLiveMenu.exe` (+ `TCRLiveMenu.dll`, `.deps.json`, `.runtimeconfig.json` — no single-file PE overlay to avoid antivirus ML false positives) with **single-instance `Mutex`**, native **Windows System Tray icon**, Win32 `HWND_TOPMOST` raising over Borderless games, and global crash logging to `ipc\ui_error.log`

---

## Requirements

1. Official **[RE-UE4SS](https://github.com/UE4SS-RE/RE-UE4SS/releases)** (`v4.0.0` or newer) installed in:
   `Total Conflict Resistance\TotalConflictResistance\Binaries\Win64\`
2. **[.NET 10 Desktop Runtime (x64)](https://dotnet.microsoft.com/en-us/download/dotnet/10.0)** to run `TCRLiveMenu.exe`.
3. Game display mode set to **Borderless** or **Windowed** (for the `F8` overlay).

---

## Installation (Release Zip / Nexus Mods)

1. Install official **RE-UE4SS** (`dwmapi.dll` + `ue4ss\` folder) into `...\Total Conflict Resistance\TotalConflictResistance\Binaries\Win64\`.
2. Extract **all** files from the release zip to a folder of your choice (keep `TCRLiveMenu.exe`, `TCRLiveMenu.dll`, `TCRLiveMenu.deps.json`, and `TCRLiveMenu.runtimeconfig.json` together in the same folder — releases are intentionally not bundled as a single-file PE overlay to prevent antivirus ML false positives).
3. Copy the extracted `ue4ss\` folder into `...\Binaries\Win64\` (merges into `ue4ss\Mods\TCRLiveCheat\`).
4. Add `TCRLiveCheat : 1` to `...\Binaries\Win64\ue4ss\Mods\mods.txt` (above `Keybinds : 1`).
5. Recommended: in `ue4ss\UE4SS-settings.ini`, keep `GuiConsoleEnabled = 0`.
6. Launch **Total Conflict: Resistance**, load or start a **Global Campaign**, and double-click **`TCRLiveMenu.exe`** (no `.bat` file needed!).
   - Press **`F8`** in-game to show/hide the overlay. *(Do **NOT** press `F9` — that is the game's built-in QuickLoad key.)*
   - Closing/hiding to the **System Tray** keeps it alive; double-clicking `TCRLiveMenu.exe` again brings the existing window right back to the front.

---

## Build From Source

Requires the **.NET 10 SDK** on Windows:

```powershell
dotnet publish app\TCRLiveMenu.csproj -c Release -r win-x64 --self-contained false -o nexus-release
```

To deploy the Lua mod locally (after installing official RE-UE4SS):

```powershell
.\tools\deploy.ps1
```

---

## Project Structure

- `.github/workflows/build.yml` — Windows CI build, Lua safety validation, packaging, and SHA-256 checksum summary
- `mod/scripts/main.lua` — UE4SS Lua live runtime engine (single-pass cargo edits, repeatables, player-only unlocks, off-GameThread IPC)
- `mod/enabled.txt` — UE4SS mod enable marker
- `app/` — .NET 10 WPF + WinForms tray overlay (`TCRLiveMenu.exe` + `TCRLiveMenu.dll`)
- `tools/deploy.ps1` — Local deployment helper script
- `docs/UE4_MODDING_NOTES.md` — Verified UE 4.27.2 classes, `UFunction` signatures, GUID struct fields, formulas, and zero-lag UE4SS patterns for *Total Conflict: Resistance* (v86)
- `CHANGELOG.md` — Release history and changes
- `SECURITY.md` — Security scope, IPC boundaries, and verification guide

---

## Troubleshooting

- Check `%LOCALAPPDATA%\TotalConflictResistance\TCRLiveCheat\live.log` and `%LOCALAPPDATA%\TotalConflictResistance\TCRLiveCheat\ipc\ui_error.log`.
- If `Instant (1h)` sets jobs to `1h`, unpause for ~1–2 in-game hours so the game fires its completion callback cleanly.

## License

MIT — see [LICENSE](LICENSE).

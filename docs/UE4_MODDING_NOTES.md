# Total Conflict: Resistance — UE 4.27.2 Live Modding Notes (Global Campaign v86)

A practical, verified reference compiled while building **TCRLiveCheat** (`RE-UE4SS v4.0.0` Lua runtime + `.NET 10` WPF overlay). All class names, properties, `UFunction` signatures, GUID-suffixed Blueprint struct fields, formulas, and runtime quirks below were verified live against **Global Campaign v86** on Windows x64.

---

## 1. Engine, RE-UE4SS v4.0.0 Setup & Critical Pitfalls

- **Engine:** Unreal Engine `4.27.2-18319896` (Win64 Shipping, no anti-cheat).
- **RE-UE4SS Install Path:** `<GameDir>\TotalConflictResistance\Binaries\Win64\` (`dwmapi.dll` + `ue4ss\`).
- **Official Release:** Download only from `https://github.com/UE4SS-RE/RE-UE4SS/releases` (never bundle third-party DLLs inside mod repos).
- **Recommended `ue4ss\UE4SS-settings.ini` settings:**
  - `ConsoleEnabled = 0`
  - `GuiConsoleEnabled = 0` — **CRITICAL:** Leaving `GuiConsoleEnabled = 1` spawns an unused DX11 ExternalThread that causes a **120-second `GameThread timed out waiting for RenderThread` crash** and ~4.5s startup stall.
  - `GuiConsoleVisible = 0`
  - `GraphicsAPI = dx11`
  - `bUseUObjectArrayCache = false`
  - `EnableHotReloadSystem = 1` (`HotReloadKey = R` → press **`Ctrl+R`** in-game to hot-reload Lua mods)
  - `EnableAutoReloadingLuaMods = 1` (note: in practice, always rely on manual `Ctrl+R` when iterating live)
- **Keybind Rules:**
  - **NEVER bind `F5` or `F9`:** `F5` is QuickSave and `F9` is QuickLoad (`InpActEvt_QuickLoad`), which will reload an old save and can break the camera/state if the save is from an older campaign version (e.g., v85).
  - External overlays should use a free key like **`F8`** (`RegisterHotKey` + `MOD_NOREPEAT`).
- **Forbidden inside UE4 Lua:**
  - **Zero `os.execute` / `io.popen`:** Spawning `cmd.exe` from the GameThread stalls startup by several seconds.
  - **Zero GameThread disk I/O or JSON serialization:** Encoding 30–40 KB JSON and writing to disk every second on the GameThread produces noticeable 1–2s micro-stutters.

---

## 2. Zero-Lag Runtime Patterns (UE4SS Lua)

1. **Off-GameThread IPC (`LoopAsync` + `ExecuteInGameThread`):**
   - Run *all* JSON encoding/decoding, file reads/writes, atomic `.tmp` renames, and log flushes inside `LoopAsync(400, ...)`.
   - Use `ExecuteInGameThread(function() ... end)` strictly for reading/writing live UE4 properties and calling `UFunction`s.
   - Skip `ExecuteInGameThread` completely when no command is pending, no toggle is active, and no state write is due (**0ms** overhead when idle).
2. **Cache Actor Singletons & Widgets:**
   - Cache `BP_PMM_GameInstance_C`, `OW_PlayerController_C`, `OW_GameState_C`, `OW_PlayerState_C`, `TCR_GlobalMapHUD_C`, and owned `TCR_City_C` refs. Only call `FindFirstOf` / `FindAllOf` when refs become invalid or on throttled refreshes (e.g., every 30s).
3. **Filter Out Dead `/Game/...` Template Widgets:**
   - `FindAllOf` on UMG widget classes returns **double** the count: Blueprint template objects under `/Game/...` (`imgCompleteVis=nil`) AND live runtime instances under `/Engine/Transient...`.
   - Always guard widget iteration with:
     ```lua
     local function is_live_widget(w)
         if not is_valid(w) or is_cdo(w) then return false end
         return safe_fullname(w):find("Transient", 1, true) ~= nil
     end
     ```
4. **Dirty-Only Widget Updates:**
   - Calling `UpdateResearch()` or `Check Disable Law()` across 272 widgets every 5 seconds causes periodic GameThread hitches (even affecting background audio playback). Cache widget refs, re-check every ~30s, and **only** write/refresh if a property actually reverted.
5. **Throttling & Early Exits:**
   - Throttle expensive `CityCargo` scans (e.g., `minCash` every 10s with `if total >= target then break end`).
   - Use an overlay `ui.json` heartbeat (`visible`, `tab`, `ts`) so hidden overlays drop `state.json` refreshes to 15s and skip full `CityCargo` reads unless the Resources tab is open.
   - In WPF overlays, return immediately in `PollLiveState()` when `Visibility != Visibility.Visible`, and trigger a fresh read when `F8` reopens the window.
6. **IPC Numeric Typing:**
   - Many UE4 numeric stats (`PlayerState_PoliticPoints`, `StabilityPoints`, `AuthorityPoints`) are **`FloatProperty`** and gain decimals after daily ticks (`1000.42`). Always deserialize IPC numbers as `double` (not `int`) in C# with `AllowReadingFromString`.

---

## 3. Core Live Classes & Singletons (GlobalMap)

| Class | Role / Key Notes |
| --- | --- |
| `BP_PMM_GameInstance_C` | Persistent across battle/map transitions. Holds `SavedGlobalWorld`, `AliveFactions`, `WorldDate`, `Game_DaysPassed`, `WorldTradePrices`, `Current Player Law`, `PlayerState_Laws`, `PlayerState_PoliticPoints`, `Settings_DamagePlayer`, `Settings_DamageEnemy`, `bGame_FogOfWar`, `Game_PlayerProductionsEffectivity`, `ResearchesData` (len 338), `Game_Campaign_PlayerFaction`, `InitPlayerSide`. |
| `OW_PlayerController_C` | Global map controller. Holds `PlayerSide`, `PlayerFaction`, `PlayerCities`, `PlayerBattalions`, `PlayerFleets`, `PlayerAirForces`, `CityAll`, `CityPortsAll`, `CityAirFieldsAll`, `TCR Structure Global Map World`, `GameSpeedTimes` (`[1.0, 3.0, 5.0]`), `WoundFortitude`. Key function: `Supply Player Army(Pawn)`. |
| `OW_GameState_C` | Holds `PlayerResearchBonus`, `PlayerConstructBonus`, `LastCreatedFleet`, `Current Season`. Key functions: `AddResearch(...)`, `UpdateTime()`, `AddWorldTimeHour()`, `Check City Bonuses(...)`, `UpdateWorld_Day()`. |
| `OW_PlayerState_C` | Per-map player state (reset on map transitions if not synced to `GI`). Holds `PlayerState_PoliticPoints`, `PlayerState_AuthorityPoints`, `PlayerState_StabilityPoints`, `PlayerState_Laws`, `PlayerState_DictatorShip`, `ResearchQueue`, `RepublicCargo`. Key functions: `Add Politic Points(Float)`, `Add Authority Points(Float)`, `Add Stability Points(Float)`, `Add Player Law(Name)`, `Get Player Laws(Name, out Bool)`, `UpdateRepublicCargo()`. |
| `TCR_GlobalMapHUD_C` | Blueprint HUD actor. Key functions: `AddItemToCity(ItemName, ItemCount, CityName)`, `UnlockResearches(Str)`, `ReceiveReserches(Str)`, `ResearchCompletedFromQueue(Name)`, `ShowConsole(Bool)`, `SetGameDate(...)`. |
| `TCR_City_C` | City/town actor. Holds `MapName`, `CityName`, `Display City Name`, `Faction`, `StateSide`, `isPlayerCity`, `isCapital`, `PeoplesCount`, `ReservistsCount`, `HappyPeople`, `HungryLevel`, `CityCargo`, `Constructions`, `ConstructionsTime`, `ProductionInProgress`, `ProductionsTime`, `ProductionEffectivity`, `Buildings`, `CityUnit`, `ReinforceUnit`, `FieldUnits`, `CityFleet`, `CityAirForce`, `Port`. |
| `BoS_GlobalMapPawn_C` | Live army/battalion pawn on the Global Map. Holds soldier counts, logistic/fortitude modifiers, supply range, convoy delays, and field reinforcement functions. |
| `BoS_PlayerControllerGlobalMap_C` | Selection/movement component (`PlayerSelectedUnit`, `PlayerSelectedCity`, `PlayerSelectedUnit_Fleet`, `PlayerSelectedUnit_AirForce`). |
| `TCR_WidgetPoliticHUD_C` | Owns all 45 live `TCR_Widget_Laws` instances. Exposes `Update All Laws()`. |
| `TCR_WidgetResearchHUD_C` | Owns research UI. Exposes `GetAllResearches`, `GetCategoryResearches`, `FindResearchElementByName`, `SwitchCurrentResearch`, `ReceiveNewResearchFromQueue`. |
| `AC_ConsoleCommandManager_C` | Dev console command router. Exposes `ExecuteCommand(COMMAND:StrProperty)` (command handlers: `CityManager`, `City`, `Laws`, `GameSpeed`, `Researches`, `AddPoints`, `InfiniteAmmo`, `AddResources`, `FinishMatch`, `FogOfWar`, `Immortality`, `GameDate`). |

---

## 4. Exact Blueprint `UserDefinedStruct` GUID Field Names (v86)

In UE4SS v4, calling `s:GetClass()` on a Blueprint `UserDefinedStruct` returns the meta-class `UserDefinedStruct` (`Status, Guid`), not its field definitions. Pre-seed these exact GUID-suffixed names extracted from v86 save data:

- **`TCR_StructureNameAndCount`:**
  - `Name`: `Name_19_89BDE9E8452D2212B57DCC97A0709E9A`
  - `Count`: `Count_20_D28F74204BB64E443F98DC8F050A7F4D`
- **`TCR_StructureGlobalMapWorld`:**
  - `Factions`: `Factions_11_61A480394765F499A91A3AB4547E8CEF`
  - `CityAll`: `CityAll_6_A5F25D894B5C8C8BA6C7959BB56CD7F6`
- **Faction Struct** (inside `GI.SavedGlobalWorld.Factions`, `PC.TCR Structure Global Map World.Factions`, and `GI.AliveFactions`):
  - `Factionname`: `Factionname_3_B7F091B94D2855CB91D73A9FFCEEF89A`
  - `ResearcheCurrent`: `ResearcheCurrent_35_2339AD63412180A13FE4CDA29660A84A`
  - `ResearcheCurrentTime`: `ResearcheCurrentTime_36_43E4D6A24E5962D3433A3F819005479D`
  - `ResearchesComplete`: `ResearchesComplete_16_84DAB8E446969EB168BA89A5B7ECB7F6`
  - `CapitalMapName`: `CapitalMapName_40_63ED3DFB4A381D635D8A6DBFAD66747C`
- **Cargo Items (older/alternate struct variants):**
  - `CargoItems_37_F3EABE6F457FD8612E0EAC991784669E`
  - `CargoItems_26_C6ACA1DA4DD9BD73D1DD9EA3B1415BBA`

> **Tip:** Always match the player's faction struct by exact `Factionname` (never by capital city alone, which can accidentally match `Rebel_*` factions). Note that `PC.TCR Structure Global Map World` can be empty on a fresh new game until populated; always check `GI.AliveFactions`, `GI.SavedGlobalWorld.Factions`, and `PC.GlobalMapWorld.Factions`.

---

## 5. Research System (Player-Only)

- **Dual-Struct Desync Gotcha:** In live play, `GI.SavedGlobalWorld.Factions[player].ResearchesComplete` and `PC.TCR Structure Global Map World.Factions[player].ResearchesComplete` can diverge (observed `89` vs `38`!).
- **Verified Signatures:**
  - `OW_GameState_C:AddResearch(Faction:NameProperty, Research:NameProperty, ...)`
  - `BP_PMM_GameInstance_C:AddResearcheData(ResearchName:NameProperty)`
  - `TCR_GlobalMapHUD_C:UnlockResearches(Param3:StrProperty)`
  - `TCR_GlobalMapHUD_C:ResearchCompletedFromQueue(Name:NameProperty)`
- **Player-Only Unlock Widgets (`TCR_WidgetResearchElement_C`):**
  - Properties: `Research Name [NameProperty]`, `Year [IntProperty]`, `Blocked [BoolProperty]`, `bForceUnlocked [BoolProperty]`, `ButtonResearch`, `Image_Complete`, `Image_Complete_Mod`, `TextBlock_Time`, `TextBlock_Year`.
  - Function: `UpdateResearch()` (0 args). AI never touches these widgets, so editing them bypasses year/lock gates strictly for the player.
- **Unlocking the Entire Tree Cleanly (No Duplicates, No Re-Locks):**
  1. Collect unique `Research Name` values from **live** (`/Engine/Transient`) `TCR_WidgetResearchElement_C` widgets only.
  2. Merge with existing `ResearchesComplete` across all `player_faction_structs` into a deduplicated `FName` array.
  3. Write directly to `entry.ref[F_RESEARCHES_COMPLETE]` on **every** player faction struct (only fall back to `GS:AddResearch` if the direct array write fails — calling both creates duplicate entries!).
  4. Call `GI:AddResearcheData(fn_r)` for newly added techs.
  5. Call `w:UpdateResearch()` on live widgets, and re-assert `Year = 0, Blocked = false, bForceUnlocked = true` if year-unlock bypass is active.

---

## 6. Politics & Laws System (Player-Only)

- **Why Timer-Capping Laws Breaks:** `GI["Current Player Law"]` is a `TCR_StructureNameAndCount` where `Count` is in **hours** (`days * 24`). Capping it to `1` (`0 d.`) or even `24` (`1 d.`) leaves the law permanently stuck without completing.
- **Verified Signatures:**
  - `OW_PlayerState_C["Add Player Law"](Law:NameProperty)`
  - `OW_PlayerState_C["Get Player Laws"](Law:NameProperty, FindLaw:BoolProperty)`
  - `OW_PlayerState_C["Add Politic Points"](Politic:FloatProperty)`
  - `OW_PlayerState_C["Add Stability Points"](...)` / `["Add Authority Points"](...)`
  - `TCR_WidgetPoliticHUD_C["Update All Laws"]()` (0 args)
  - `TCR_Widget_Laws_C["Check Disable Law"]()` (0 args)
  - `TCR_Widget_Laws_C["Set Law"](LawName:NameProperty, ResultQuestion:TextProperty, New ResultQuestion:TextProperty)` (do **not** call this for UI refresh — it triggers law adoption confirmation)
- **Correct Native Law Completion Sequence:**
  1. Guard against duplicate calls using `PlayerState_Laws` lookup + a per-law guard map.
  2. Call `ctx.ps["Add Player Law"](ctx.ps, make_fname(lname))`.
  3. **Sync `PS.PlayerState_Laws` → `GI.PlayerState_Laws`:** `Add Player Law` only populates `PlayerState`, leaving `GameInstance.PlayerState_Laws` empty (`0`), which wipes enacted laws on map transitions/battles!
  4. Clear `GI["Current Player Law"]` (`Name = "None"`, `Count = 0`).
  5. Call `ph["Update All Laws"](ph)` on the live `/Engine/Transient` `TCR_WidgetPoliticHUD_C` and `Check Disable Law()` on live `TCR_Widget_Laws_C` widgets.
- **Politics Header Sync Gotcha:** Writing `PlayerState_PoliticPoints` directly leaves the Politics screen showing stale text (e.g. `4`). Always call `PS["Add Politic Points"](PS, diff)` (and likewise for Stability/Authority) so the UI refreshes immediately.
- **War-Only Law Bypass:** Set `Is War Only = false` on live `TCR_Widget_Laws_C` widgets and call `Check Disable Law()`.

---

## 7. Cities, Cargo, Construction & Production

- **Adding Existing vs. New Cargo:**
  - If an item already exists in `City.CityCargo`, update `Count` in-place via `write_nc_count` (fast, zero Blueprint overhead).
  - If missing, call `TCR_GlobalMapHUD_C:AddItemToCity(make_fname(item_id), qty, make_fname(city_map_name))` (verify by reading back `CityCargo`), then call `OW_PlayerState_C:UpdateRepublicCargo()` once after a bulk batch.
- **Live Item Catalog:** Read `GI.WorldTradePrices` (`TCR_StructureNameAndCount` array, ~333 case-sensitive IDs). Filter out legacy/invalid IDs when running bulk grants.
- **Construction & Production Timers:**
  - Parallel arrays on `TCR_City_C`: `Constructions` / `ConstructionsTime`, `ProductionInProgress` / `ProductionsTime`, `ProductionEffectivity`.
  - Cap timers to `1.0` hour (not `0.0`!) so the game's hourly callback completes cleanly without skipping rewards.
  - Lock `ProductionEffectivity` entries to `100.0` (and `GI.Game_PlayerProductionsEffectivity` to `2.0` if baseline `<= 5.0` else `100.0`).
- **City Stats:** `HungryLevel = 0`, `HappyPeople = 100`, `PeoplesCount`, `ReservistsCount` (also keep `"Reservists"` cargo row synced).

---

## 8. Armies, Troop Replenishment & Healing (`BoS_GlobalMapPawn_C`)

- **City Reinforcement Functions (`TCR_City_C`):**
  - `Reinforcements Army(...)`
  - `Reinforcements Garrison(...)`
  - `Reinforcements Wound Garrison(...)`
  - `Get Army Reinforcements Scale(Scale:FloatProperty, ...)`
- **Player Controller Function:**
  - `OW_PlayerController_C["Supply Player Army"](Pawn:ObjectProperty)` (iterate `PC.PlayerBattalions`)
- **Live Battalion Properties (`BoS_GlobalMapPawn_C`):**
  - `SoldiersCurrentCount [IntProperty]`, `SoldiersMaxCount [IntProperty]`, `VehiclesCurrentCount [IntProperty]`
  - `ReinforcementsTimeLogistic [FloatProperty]` (default observed: `0.045`)
  - `WoundsTimeFortitude [FloatProperty]` (default observed: `0.045`)
  - `SupplyConvoyDelay [FloatProperty]` (default observed: `60.0`), `NextSupplyConvoyTime [FloatProperty]`
  - `SupplyRangeBase` (`3000.0`), `SupplyRangeGeneral` (`6000.0`), `SupplyRangeLogistic` (`300.0`), `SupplyRangeLevel` (`4.0`)
  - `SpeedScale`, `SpeedLogistic`, `AmbushRadius`, `AmbushRadiusStealth`
  - `MyDefendCity`, `MyRegion`, `MyFleet`, `MyAirForce`, `AttachToFleet`, `AttachToAirForce`
  - `UnitTimeInHours`, `TimerInt`, `NeededSupply`
- **Live Battalion Functions:**
  - `Update Field Reinforcements()`, `Update Wounds()`, `Update Supply()`, `Update Supply Convoy()`, `UpdateWidget()`
  - `Get Reinforcements Scale(out Scale:FloatProperty)`, `Get Wounds Scale(out Scale:FloatProperty)`
  - `AddXP(Added XP:IntProperty)`, `SetNewFaction`, `MoveToLocation`, `SetVehicleModel`, `Set Char Skin`, `CustomInit`
- **CRITICAL Scale Formula (Do NOT Use a Flat Constant!):**
  - The game computes:
    - `rScale = 1.0 - (LogisticLevel * ReinforcementsTimeLogistic)`
    - `wScale = 1.0 - (FortitudeLevel * WoundsTimeFortitude)`
  - Setting a flat `0.90` makes Level 1 generals `0.10`, **but pushes Level 2–3 generals negative** (`-0.80` / `-1.70`)!
  - **Safe Per-General Formula (20× faster, always positive):**
    ```lua
    level = math.max(1, math.min(20, math.floor(((1.0 - baseScale) / math.max(baseTime, 0.001)) + 0.5)))
    targetTime = 0.95 / level   -- yields Scale ≈ +0.05 (20x faster)
    ```
- **UI Refresh Gotcha:** `SoldiersCurrentCount` lags behind reinforcement calls until **`batt:UpdateWidget()`** is invoked! Always call `batt:UpdateWidget()` inside each burst pass and before reporting before/after deltas.

---

## 9. Navy, Air Force & Workshop DataTables

- **Fleet & Air Widget Hooks (`TCR_WidgetSquadsList_C` / `TCR_ButtonStandart_C`):**
  - `Custom_CreateNavyBattalion`, `Custom_CreateFleetSquad`, `Custom_ExitDesant_Fleet`
  - `Custom_CreateAirForceBattalion`, `Custom_CreateSquad_AirForce`, `Custom_ExitDesant_AirForce`
- **Auto-Selection Behavior (v86):**
  - Clicking **Create a ship** / **Add Aircraft** does *not* open a hull picker — it automatically picks the **highest-priority implemented asset** sitting in that port/airfield's Supply.
  - **Navy (v86):** **`LCM-12`** is the highest currently playable landing craft. `LCAC1`, `DDG102`, `CVN76`, `ZUBR`, and `SOVREMENNY` exist in the item catalog and tech tree (without the amphibious anchor badge), but are WIP placeholders without playable Navy Battalion squads wired up yet.
  - **Air Force (v86):** **`TYPHOON`** is the top West fighter (`Capacity: 0 soldier + 0 vehicles`). To form a custom transport (`C130J`), heli (`AH64D`), or strike (`B2`/`A10`) squadron, temporarily move higher-priority aircraft out of that airfield's Supply while clicking **Add Aircraft**.
- **Official Workshop JSON DataTables:**
  - Located under `<GameDir>\Workshop\TotalConflictWorkshop\Content\Data\DataTables\`:
    - `DT_FactionsInfo.json` (used to map NATO/West vs USSR/East vs Island blocs)
    - `DT_VehiclesInfo.json`, `DT_WeaponsInfo.json`, `DT_TurretsInfo.json`, `DT_CharactersInfo.json`, `DT_Squads.json`, `DT_SquadsInfo.json`, `DT_TagsInfo.json`

---

## 10. Combat, Fog of War, Dev Console & Clean Packaging

- **Combat Multipliers (on `BP_PMM_GameInstance_C`, restore originals on toggle off):**
  - `Settings_DamageEnemy` (`0` = God Mode, `15` = Weak Enemies)
  - `Settings_DamagePlayer` (`500` = 500% Player & Squad Damage)
  - `bGame_FogOfWar` (`false` = Disable Fog of War)
- **Built-In Dev Console:**
  - Toggle UI: `TCR_GlobalMapHUD_C:ShowConsole(bool)`
  - Execute command: `AC_ConsoleCommandManager_C:ExecuteCommand(str)`
- **Antivirus / VirusTotal Clean Packaging (`.NET 10`):**
  - Avoid `PublishSingleFile=true` on unsigned small `.NET` binaries — the appended PE `overlay` blob triggers low-confidence CrowdStrike Falcon ML false positives (`1/69`).
  - Publish standard framework-dependent files (`dotnet publish -c Release -r win-x64 --self-contained false --warnaserror`) so `OverlayBytes == 0`, populate full PE metadata (`Product`, `Company`, `Description`, `Copyright`, `Version`), and build via public GitHub Actions CI (`windows-latest`) with SHA-256 checksums.
  - Always strip `.pdb` files and avoid bundling third-party DLLs (`RE-UE4SS`).
- **WPF Tray Behavior:**
  - Cancel `Closing` unless `_allowRealClose == true` (set only by System Tray **Exit**) so `×` and `Alt+F4` hide to the tray and `F8` stays active.
  - Use a single-instance `Mutex` + `EventWaitHandle` raise signal so double-clicking the `.exe` brings the running overlay forward instead of spawning duplicates.

---

## 11. Quick Diagnostic Workflow for Future Mods

When exploring a new class or feature in *Total Conflict: Resistance*:
1. Add a temporary read-only block inside `build_diagnostics_text(ctx)` using `dump_fn_props(obj, fn_name)` and `cls:ForEachProperty` / `cls:ForEachFunction` (prefer depth `0` first to avoid noisy `Actor`/`Pawn` base members).
2. Deploy `main.lua`, press **`Ctrl+R`** in-game, and inspect `%LOCALAPPDATA%\TotalConflictResistance\TCRLiveCheat\ipc\diagnostics.txt` and `live.log`.
3. Verify any `UFunction` signature and array side-effects (especially `PS` vs `GI` sync!) before mutating game state, and remove or gate heavy probes once verified.

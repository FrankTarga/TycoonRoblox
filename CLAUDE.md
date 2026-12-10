# Dinosaur Fossil Tycoon (Roblox, Luau)

Tycoon / collection game. Loop: **dig** a fossil (dirt mounds in 4 zones) → **clean** it (brush minigame) →
**DNA Extractor** (makes an **egg**) → egg hatches in the **cage** → dinosaur in the **cage** (passive income) → buy tools, upgrades, zones. Later systems:
Merge Station, Dinosaur Index + Variant Album, missions, level rewards, daily rewards/codes, events, trading,
leaderboards, visits.

**Core rule:** one fossil part is enough for a species' DNA (no skeleton sets / multi-part assembly unless asked).
Each species has exactly one fossil.

## Working rules (from the owner)
- Reply to the user in **Portuguese**; all in-game text in **English**.
- Start Play / playtests **only when asked**. Saving is not publishing: the user publishes and restarts servers.
- After every change, without asking: verify the scripts in Studio → `save_place` → commit and push
  (write the message to a file, then `git add -A; git commit -q -F <file>; git push -q origin main`).
- Never run `rojo serve` (the user runs it). Ask before stopping a Play session the user started.
- Never claim something is tested unless the specs ran or it was played; say which.

## Repo and Studio
- `src/` is synced to Studio by Rojo (`default.project.json`): `src/shared` → `ReplicatedStorage`
  (`Configurations/`, `Modules/`, `Tests/`), `src/server` → `ServerScriptService` (`Services/`, `MapBuild/`,
  `Main.server.lua`, `TestRunner.server.lua`), `src/client` → `StarterPlayerScripts` (`Controllers/`, `UI/`).
- Place 100132937755624 (Team Create). Get the studio id with `list_roblox_studios`; open with `open_place` if needed.
- **Rojo quirks:** it can drop an edit or **duplicate a new ModuleScript**. After editing, check in the Edit DM
  that the Source contains the change and that new modules exist once (delete the extra copy).
- Compile check in Edit: `pcall(loadstring, script.Source)`. To call config/module functions, clone
  `ReplicatedStorage.Configurations` and `.Modules` into a Folder in ServerStorage and require the copies
  (`ReplicatedStorage` itself can't be cloned; a command-bar require is a fresh instance, not the live service).

### Lives only in the place file (not in git)
- `ReplicatedStorage.Assets` (kept by `$ignoreUnknownInstances`):
  - `Dinosaurs.<DinosaurID>`: AI-generated MeshPart models. Pivot at the feet, head towards −Z, PrimaryPart `Body`,
    parts `Head`, `Tail`, `Arms`, `LeftLeg`/`RightLeg` or `FrontLeftLeg`…`BackRightLeg`, all non-colliding, CanQuery off.
    Attribute `SourceAssetId` = published model, used for `DinosaurConfig.Icon` (`rbxthumb://type=Asset&id=…`).
    Owner-made Blender models replace them one by one (TREX = brick style, asset 118316594436446): export a copy
    (studs simplified, ≤20k tris per part, colours as a small palette texture via UVs), upload to an approved folder
    (`Desktop/claude roblox/exports`), unlink the package, flatten to named MeshParts. Old models: `ServerStorage.DinoBackups`.
    Optional part `Jaw`, exported **closed**: `CageDinoAnimator` moves it with the head and opens it around its
    back-top edge every few seconds. Any later part re-export: include Body and align the new parts by it.
  - `Npcs.<NpcID>` (PROF_CROC, MAYA, DR_FROST, IGNIS): AI-generated humanoids, pivot at the feet facing −Z,
    PrimaryPart `Torso` (its PivotOffset holds the feet pivot), parts `Head`, `Torso`, `LeftArm`/`RightArm`,
    `LeftLeg`/`RightLeg`, `Hat` or `Hair`, `Accessory`; attribute `SourceAssetId`. Spawned by `NpcService`
    at server start into `Workspace.Npcs` (never saved in the map). Spot = marker `Workspace.NpcSpots.<NpcID>`
    (translucent box, front face = where the NPC looks; removed at runtime), else `NpcConfig` Position/Facing.
  - `Npcs.DINO_TRADER`: the merchant of the Dino Trader tent (same conventions), cloned by `DinoTraderService`,
    which builds the tent at runtime into `Workspace.DinoTrader` on the marker `Workspace.DinoTraderSpot`
    (deck-sized box right of the leaderboards; front face = counter side; removed at runtime).
  - `Eggs.<SizeTier>` (Small…Colossal): AI-generated egg MeshPart `Egg` (cream with green spots), pivot at the bottom,
    height `HatchConfig.CageHeight`; attribute `SourceAssetId`. Built with the skin's shell by `Modules/EggVisuals`.
  - `Shovels.<EquipmentID>` (MeshPart `Handle`, attribute `GripY`; missing → BASIC_SHOVEL).
    Obsidian = Studio-only recolour of the Golden mesh.
  - `Items`, `DirtyFossils`, brush models: generated at runtime by `Modules/FossilAssets` (hand-placed ones are kept).
- `ServerStorage.PlotTemplates`, `ServerStorage.MapAssets` (free Creator Store models).
- `Workspace`: `Plots/Plot1..4`, `DigZones` (one spot model per zone, mounds `DirtMound_<n>`; all slots stay in the
  world, `MoundService` gives each player 4 of their own per zone via the attribute `ActiveMounds` and the client
  hides the rest), `ToolShop`,
  `MergeStation`, `Leaderboards`, `Map/`, Terrain.
- Map builders (Edit DM, then save the place):
  `local f = game.ServerScriptService.MapBuild:Clone(); for _, n in {"Terrain","Plaza","Zones","Nature","Plots"} do require(f[n]).build() end`

## Architecture
Server services in `src/server/Services` own all state; clients only display and send requests. Every remote
re-validates ownership, distance (`PlotService.validateInteraction`) and item state. Main ones:
- `DataService` — UpdateAsync + session lock, migration in `validateAndMigrate` (add new PlayerData fields to
  `Types.getDefaultPlayerData` **and** sanitize them there). With Studio API access off it uses an unsaved default.
- `InventoryService`, `CarryingService`, `BackpackService` — inventory is the source of truth; each item is a
  Backpack Tool; holding the tool = carrying the item.
- `DiggingService` (+ `MoundService`), `CleaningService`, `DNAExtractorService` (dual slot; its output is an Egg),
  `MergeService` — machine state lives in `PlayerData.MachineStates` and resumes offline.
- `CageService` — one cage per plot, slots `CAGE_1…`; capacity/skin from `PlayerData.CageLevel` (`CageConfig`,
  4 levels: 6/9/12/15, sequential `upgradeCage`; skins applied by `CageSkins` with props from `MapAssets`;
  "Cage limit reached" on every add path; old saves over capacity keep all dinosaurs); income, Index discovery (`registerDiscovery`),
  Variant Album (`registerVariant`), bonus XP via `fireXPUpdate(…, bonus=true)` (capped by `EconomyConfig.capBonusXP`).
- `QuestService` — NPC missions (`QuestConfig.Chains[NpcID]`, 5 per NPC; saves store `NpcQuests[NpcID] = { Step, Accepted }`,
  so append, never reorder): talk → dialog (NpcDialog) → Accept / Claim (RemoteFunction NpcQuestAction); "!"/"?" over
  the NPC; collapsible tracker (QuestController). Counts use lifetime `Statistics` (incl. `ZoneDigs`,
  `UncommonPlusCleaned`, `TotalMerges`). The old automatic chain (`QuestIndex`) is gone. Also level rewards
  (`RewardConfig.getLevelReward`, paid through `RewardService.grant`).
- `EggService` — eggs hatching in the cage (`PlayerData.CageEggs` = { Item, StartTime, Spot? }; placed by clicking the
  cage floor while holding the egg (not the E prompt): `CageController` raycasts → `RequestPlaceEgg(cage, point)` →
  `CageService.placeEggAt` checks the `CageFloor` and reach, `Spot` = CageFloor-local X/Z where it shows; no slot, no income; hatch time
  `HatchConfig` 40 × size × rarity, fixed at creation; max 6 eggs incl. backpack and extractor slots; no trade/sale).
  Open → dinosaur + hatch XP + Index discovery. Window `EggController` ("Growing Eggs", Grow All = open the ready ones).
  The Incubator was removed; old DNA / incubator saves migrate to eggs in `DataService`.
- `DinoTraderService` — the Dino Trader tent buys hatched dinosaurs from the backpack (RemoteFunction
  `SellDinosaurs`, price `ItemUtils.getDinosaurSellPrice`); window `DinoTraderController`.
- Others: `PlotService`, `ShopService`, `ProgressionService`, `UnlockService`, `ParkUpgradeService`, `TravelService`,
  `RewardService`, `AnnounceService`, `EventService`, `LeaderboardService`, `FriendService`, `VisitService`, `TradeService`.
- UI is built in code (`src/client/UI/UIKit.lua` for windows, buttons, side buttons).

Tuning lives in `src/shared/Configurations`: `DinosaurConfig`, `FossilConfig`, `ZoneConfig` (pools + `FossilWeights`),
`EconomyConfig` (XP curve, rewards), `VariantConfig` (sizes/skins), `AlbumConfig`, `RewardConfig`, `EquipmentConfig`,
`MachineConfig`, `HatchConfig` (eggs), `UpgradeConfig`, `CageConfig`, `MergeConfig`, `QuestConfig`, `RarityConfig`, `EventConfig`.

## Design rules to keep
- Each area drops its own species plus at most 6% (by weight) from the area just before it, never older ones
  (test "Earlier areas fade out"). Newer areas' species out-earn older ones of the same rarity.
- Colossal and Prismatic are 1% each, hard cap `VariantConfig.MaxTopTierChance`; luck upgrades raise fossil rarity
  only. More top tiers come from the Merge Station (3 identical → 1 tier up).
- One-time XP bonuses (discovery, Index milestones, album rows, missions) arriving within 15 s share one
  budget of one level's XP (`capBonusXP`). Curve `300 × (L−1)^1.5`. Aim: a level every 3–5 minutes.
- Server announcements: size Titanic/Colossal or Prismatic skin, and first discoveries of Rare+ fossils.

## Adding a dinosaur species
1. `generate_mesh` (async, `segmentation = "explicit"`, parts `body, head, tail, left leg, right leg, arms` or the 4-leg
   set, ~4000 triangles, "cute stylized low poly cartoon …"). Keep the `publishedAssetId` from `wait_job_finished`.
2. Find the generated model by its `Assistant-<id>` tag, rename parts (Body, Head, …), anchor, no collision/query,
   pivot at the feet rotated 180°, `PivotTo(CFrame.new())`, set `SourceAssetId`, move it to `Assets.Dinosaurs.<ID>`,
   check that Head Z < 0 < Tail Z.
3. `DinosaurConfig` (Icon from the asset id, or `rbxassetid://0` = generic icon), `FossilConfig`, the zone's
   `AvailableFossils` + `FossilWeights`, `DinoModels.CageLength`, a `BUILDERS.<FOSSIL_ID>` in `FossilAssets`,
   `AlbumConfig.BadgeIds`, and a suite in `Tests/Expansion.spec.lua`.

## Tests
`.spec.lua` suites in `src/shared/Tests`, run automatically by `TestRunner.server.lua` when Play starts (output in the
console). They must exercise the real Luau code.
- **Write a new test only** when a change touches saved data (load/save/migration), items (inventory, trade, merge:
  duplication or loss) or money/rewards paid to the player (e.g. a claim paying twice).
- **No new tests** for tuning numbers (prices, XP, counts), UI, or content (texts, NPC lines): the owner checks those by playing.
- Existing tests: fix one only when a change breaks it; read values from the configs instead of hard-coding them.

## Studio tool notes
- `user_mouse_input` x/y are in GUI space (below the 58 px top bar); `GetMouseLocation` = GUI y + 58.
- `BillboardGui.StudsOffsetWorldSpace` follows the adornee's orientation (round pads are sideways cylinders).
- ClickDetectors don't fire while a Tool is held (clients raycast and fire a remote instead).
- Translucent Glass hides transparent parts behind it; use SmoothPlastic.

## Open items
- Roblox badges for Species Mastery: `AlbumConfig.BadgeIds` are all 0 until the owner creates them.
- Iguanodon, Maiasaura, Gallimimus, Ouranosaurus, Edmontosaurus, Cryolophosaurus use the generic hotbar icon
  (their published model ids were lost when Studio restarted).
- Not verified: 2-player test, save/restore with API access on, phone-sized UI. Max Players should be 4 (4 plots).

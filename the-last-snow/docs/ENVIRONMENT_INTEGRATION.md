# Environment Integration Documentation — NUTCRACKER: THE LAST SNOW

## 1. Source & Imported Environment Paths

- **Final Blender Source**: `res://assets/models/environment/christmas_parlor_arena_final.blend` (33.0 × 27.0 × 6.8 m room, 4 complete walls, single window, clean parquet floor; `.blend` auto-import is intentionally disabled in `project.godot` so Godot uses the clean exported GLB without re-importing backups).
- **Imported GLB Asset (Active)**: `res://assets/models/environment/christmas_parlor_arena.glb` (glTF 2.0 binary, +Y Up, 65 `MeshInstance3D` nodes, 52,817 triangles total including both intact and broken glass states, 53 shared `StandardMaterial3D` materials, 12 embedded textures ≤ 1024×1024).
- **Main Level Scene (Editable Wrapper)**: `res://scenes/levels/christmas_parlor.tscn`
- **Environment Controller Script**: `res://scripts/environment/room_environment.gd` (`class_name RoomEnvironment`)
- **Debug Testing Scene**: `res://scenes/debug/environment_test.tscn` (`res://scripts/debug/environment_test.gd`)
- **Temporary Debug Player**: `res://scenes/debug/environment_test_player.tscn` (`res://scripts/debug/environment_test_player.gd`) — excluded from release exports via `export_presets.cfg`.

---

## 2. Actual Scene Hierarchy (`res://scenes/levels/christmas_parlor.tscn`)

```text
ChristmasParlor (Node3D — room_environment.gd)
├── Environment (Node3D)
│   └── RoomModel (instance of christmas_parlor_arena.glb)
│       ├── Floor_Parquet
│       ├── Walls_Always_Visible (Node3D)
│       │   ├── Wall_North, Wall_East
│       │   ├── Victorian_Paintings_North, Christmas_Wreaths, Christmas_Garlands, Wall_Sconces
│       ├── Walls_Camera_Occlusion (Node3D)
│       │   ├── Wall_South, Wall_West
│       │   ├── Door_Frame, Door_Panel (Door_Handle, Christmas_Wreath_Door)
│       │   ├── Victorian_Paintings_South, Victorian_Paintings_West
│       │   ├── Wall_Sconces_Occlusion, Christmas_Garlands_Occlusion, Christmas_Wreath_South
│       ├── Victorian_Window_Root (Window_Frame, Window_Glass_Intact, Window_Glass_Shards, Window_Handle, Curtain_Left, Curtain_Right, Window_Exterior_Background)
│       ├── SnowGlobe_Root (Globe_Base, Globe_Miniature_Village, Globe_Glass_Intact, Globe_Glass_Broken, Globe_Shards)
│       ├── ChristmasTree_Root (Tree_Trunk, Tree_Branches, Tree_Ornaments, Tree_Lights, Tree_Star)
│       ├── ToyCastle_Root (Castle_Body, Castle_Gate, Castle_Windows, Castle_Gears, Castle_Rug)
│       ├── Fireplace_Root (Fireplace_Body, Fireplace_Grate, Fireplace_Fire, Firewood_Pile)
│       ├── GrandfatherClock_Root (Clock_Body, Clock_Face, Clock_Hour_Hand, Clock_Minute_Hand, Clock_Pendulum)
│       ├── Hole_A, Hole_B, Hole_C, BuildSlot_Markers, HeatZone_Ring, Catapult_Stone, Wood_Chunk
│       └── 19 Spatial Reference Nodes (converted from Blender Empties)
├── WorldEnvironment (Compatibility-safe midnight ambient environment)
├── Lighting (Node3D)
│   ├── Moonlight (DirectionalLight3D, shadow_enabled = true)
│   ├── WindowMoonFill (OmniLight3D, shadow_enabled = false)
│   ├── FireplaceLight (OmniLight3D, shadow_enabled = true, dynamic heat range/energy)
│   ├── CastleLight (OmniLight3D, shadow_enabled = false)
│   ├── ChristmasAmbientLight (OmniLight3D, shadow_enabled = false)
│   └── SnowGlobeLight (OmniLight3D, shadow_enabled = false)
├── CollisionGeometry (Node3D — independent of visual wall visibility)
│   ├── FloorCollision (BoxShape3D 33.0 × 0.4 × 27.0)
│   ├── BoundaryNorth, BoundarySouth, BoundaryWest, BoundaryEast
│   ├── FurnitureCollisions (13 primitive Box/Cylinder StaticBody3D colliders)
│   └── CastleCollision (StaticBody3D on Layer 1 World + Layer 7 Castle)
├── GameplayMarkers (Node3D)
│   └── CinematicCameraMarkers (Camera_Intro_Room, Camera_Intro_Clock, Camera_Intro_Window, Camera_Intro_Globe, Camera_Intro_Nutcracker)
├── Navigation (Node3D — RouteA, RouteB, RouteC waypoint markers)
├── Cameras (Node3D — GameplayCamera [Orthogonal], IntroCamera [Perspective])
├── DynamicSnow (Node3D — empty runtime container for future dynamic snow system)
├── Entities (Node3D — Player, Enemies, Buildings, Snowballs runtime containers)
├── Effects (Node3D)
└── CinematicController (Node)
```

---

## 3. Physics Collision Layers (`project.godot`)

Preserves all 6 existing project layers and extends with layers 7–8:

| Layer | Name | Usage in `ChristmasParlor` |
| :---: | :--- | :--- |
| 1 | `World` | `FloorCollision`, `BoundaryNorth/South/East/West`, `FurnitureCollisions`, `CastleCollision` |
| 2 | `Player` | `EnvironmentTestPlayer` (debug) and future Nutcracker character |
| 3 | `Enemies` | Future mouse army & Mouse King |
| 4 | `Buildings` | Future snow barricades / ice patches |
| 5 | `Projectiles` | Future snowballs |
| 6 | `Zones` | Future heat / accumulation / trigger zones |
| 7 | `Castle` | `CastleCollision` (combined bitmask `65` = World \| Castle) |
| 8 | `Interactables` | Reserved for future wood pickup / interactable prompts |

> Auto-imported GLB boundary bodies inside `RoomModel/Collision_Proxies_Root` are explicitly disabled in `RoomEnvironment._disable_duplicate_imported_proxies()` so `CollisionGeometry` is the single editable source of truth with zero duplicate colliders.

---

## 4. Gameplay & Cinematic Markers (All 19 Verified)

All markers are imported directly from Blender Empties inside `RoomModel` and exposed via `parlor.get_marker(name)` / `parlor.get_marker_position(name)`:

- **Player / Intro**: `Player_Spawn` `(0, 0, 3.20)`, `Nutcracker_Intro_Position` `(-1.60, 0, 2.60)`, `Nutcracker_Camera_Target` `(-1.60, 0.95, 2.60)`
- **Castle**: `Castle_Target` `(0, 1.00, 0)`, `Castle_Damage_Effect_Origin` `(0, 1.55, 1.15)`
- **Enemy Spawns**: `Mouse_Spawn_A` `(-14.20, 0, -12.55)`, `Mouse_Spawn_B` `(14.20, 0, -12.55)`, `Mouse_Spawn_C` `(0, 0, 12.15)`
- **Snow System**: `Snow_Window_Source` `(16.15, 4.25, -5.20)`, `Snow_Accumulation_Zone` `(13.20, 0, -5.20)`, `SnowGlobe_Magic_Origin` `(-8.20, 1.45, 9.60)`
- **Fireplace / Heat**: `HeatZone_Origin` `(12.20, 0, 4.60)`, `Firewood_Drop_Target` `(13.80, 0, 4.60)`, `Fire_Particles_Origin` `(14.80, 0.95, 4.60)`
- **Wood Sabotage Sources**: `Wood_Source_A` `(2.20, 0, 12.20)` (beside damaged toy chest `Hole_C`), `Wood_Source_B` `(10.40, 0, -11.30)` (beside side table)
- **Intro Stone Trajectory**: `Stone_Start` `(21.00, 5.40, -7.20)` → `Stone_Window_Impact` `(16.42, 4.35, -5.20)` → `Stone_Globe_Impact` `(-8.20, 1.65, 9.60)` (verified passing `Z = +4.67, Y = 2.55` at `X = 0`, cleanly clear of `CastleCollision`).

---

## 5. Camera & Environment Controller API (`RoomEnvironment`)

### Cameras
- **`GameplayCamera`**: Orthographic (`projection = ORTHOGONAL`), positioned at `(-27, 41, 27)` looking at `(0, 1.4, 0)` (exact 45° horizontal diagonal, 46.0° downward pitch), `size = 35.5` — verified via frustum projection that all four floor corners, the castle, all 3 mouse entrances, the broken window, the fireplace, and the snow globe fit inside 16:9 (`1920×1080` and `1280×720`).
- **`IntroCamera`**: Perspective (`fov = 48°`), snaps cleanly to any preset under `GameplayMarkers/CinematicCameraMarkers` via `set_active_camera_intro(preset_name)`.

### Public Controller Methods
- **Wall Visibility**: `set_cinematic_mode(switch_camera := false)` / `set_gameplay_mode(switch_camera := false)` — toggles `Walls_Camera_Occlusion` (front South & West walls, entrance door, wreath, paintings, sconces, garlands) without affecting `CollisionGeometry`.
- **Window States**: `set_window_intact()` / `set_window_broken()` — switches `Window_Glass_Intact` vs. `Window_Glass_Shards`.
- **Snow Globe States**: `set_snow_globe_intact()` / `set_snow_globe_broken()` — switches `Globe_Glass_Intact` vs. `Globe_Glass_Broken` + `Globe_Shards` while preserving shared `Globe_Base` and `Globe_Miniature_Village`.
- **Tree & Castle Illumination**: `set_tree_lights_enabled(bool)`, `set_tree_lights_intensity(float)`, `set_castle_lights_enabled(bool)`, `set_castle_lights_intensity(float)` — each uses a duplicated unique `StandardMaterial3D` override so changing one never affects another.
- **Fireplace Heat Control**: `set_fireplace_heat_level(normalized_heat: float)` — interpolates `FireplaceLight` (`fireplace_base_energy = 2.6` → `fireplace_max_energy = 7.5`, `fireplace_base_range = 11.0` → `fireplace_max_range = 21.0`) and `Fireplace_Fire` emission (`4.5` → `11.5`).
- **Clock & Route Accessors**: `get_clock_parts()` (exposes separate `Clock_Body`, `Clock_Face`, `Clock_Hour_Hand`, `Clock_Minute_Hand`, `Clock_Pendulum` with preserved local pivots) and `get_invasion_routes()`.

---

## 6. Implemented vs. Planned Functionality

| Status | Scope |
| :--- | :--- |
| **Implemented Now** | Imported GLB parlor environment, `christmas_parlor.tscn`, `room_environment.gd`, Compatibility lighting (2 shadow casters), primitive arena/furniture/castle collisions, wall visibility toggling, intact/broken window & snow globe states, independent tree/castle/fireplace light controls, all 19 markers, 3 waypoint routes, 5 intro camera presets, debug scene (`environment_test.tscn`) with `F1–F6` controls & temporary test capsule. |
| **Planned Next (Out of Scope Here)** | Final Nutcracker character model & controller, dynamic `SnowGrid` integration inside `DynamicSnow`, snowball rolling/combat, snow barricades & ice patches, sabotage & invasion mouse AI, Seven-Headed Mouse King boss, real-time intro cutscene choreography (`CinematicController`), full HUD & audio hookup. |

---

## 7. Renderer, Optimization & Validation Results

- **Renderer**: `gl_compatibility` (WebGL 2 safe; zero SDFGI, VoxelGI, SSR, volumetric fog, or Forward+-only effects).
- **Web Export Cleanup**: `export_presets.cfg` excludes `tests/*`, `addons/godot_mcp_toolkit/*`, `scenes/debug/*`, `scripts/debug/*`, `*.blend*`, and `*_v1.*` backup files.
- **Automated Validation (Godot 4.7.2 Headless + Jolt Physics)**:
  - `validate_integration.gd`: **27 / 27 checks passed** (scene loading, all 19 markers, cinematic/gameplay wall & door hiding with zero floating props, window & snow globe states, independent tree/castle/fireplace emission & light scaling, clock pivots, 2 shadow-casting lights, zero static floor snow, real Jolt physics floor landing, hidden-wall South/West arena containment, castle collision, stone trajectory clearance).
  - `check_camera_resolutions.gd`: **PASS** at 16:9 (`1920×1080` and `1280×720`) with `GameplayCamera.size = 35.5`.
  - Existing project test suite (`res://tests/run_tests.gd`): **43 / 43 tests passed** (0 regressions).

## 8. Known Limitations & Notes

- Headless CLI validation verified logic, scene loading, material isolation, camera frustum, and Jolt physics containment; real-time WebGL FPS on an integrated-GPU laptop has not yet been benchmarked in a browser and should be measured once the dynamic snow grid and entities are integrated.
- The legacy prototype scene (`res://scenes/game.tscn`) remains untouched as the project's `run/main_scene` until the gameplay systems are migrated to `res://scenes/levels/christmas_parlor.tscn`.
- The final Nutcracker character model, mouse enemy models, and intro audio assets are not yet present and remain planned for the next milestone.

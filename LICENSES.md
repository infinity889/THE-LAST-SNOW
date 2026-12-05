# Licenses & Asset Attribution

## Project Code & Original Content

All gameplay scripts (`the-last-snow/scripts/`), scenes (`the-last-snow/scenes/`), tests (`the-last-snow/tests/`), specifications, and documentation in this repository were created originally for **NUTCRACKER: THE LAST SNOW** during the 56-hour Christmas Gamedev Hackathon.

## 3D Visuals

- All in-game 3D models (Mechanical Castle, Nutcracker, Snow Grid MultiMesh, Snowballs, Snow Barricades, Ice Patches, Footman & Armored Brute Mice, Seven-Headed Mouse King & Crowns, Marie's Slipper, Living Room Arena props) are constructed from Godot built-in primitive meshes and custom materials with zero third-party copyrighted assets.

## Audio (Music & SFX)

- Background winter celesta / music-box waltz loop and all 12 sound effects (`clock`, `snow_crunch`, `launch`, `hit`, `build`, `wall_break`, `ice`, `sword`, `crown`, `boss_alert`, `victory`, `defeat`) are procedurally synthesized at runtime in `the-last-snow/scripts/audio/audio_manager.gd` as original 16-bit PCM `AudioStreamWAV` streams.
- No copyrighted audio recordings (including commercial recordings of Tchaikovsky's *The Nutcracker*) are bundled in the repository or exported builds.

## Engine & Editor Tooling

- **Godot Engine 4.7.2** — MIT License (https://godotengine.org/license)
- **Godot MCP Toolkit** (editor-only dev helper, excluded from Web and Windows exports via `export_presets.cfg`) — bundled in `the-last-snow/addons/godot_mcp_toolkit/` for development only.

# Licenses & Asset Attribution

## Project Code, Shaders, Scenes & Tests

All gameplay scripts (`the-last-snow/scripts/`, `the-last-snow/menu/`), Godot scenes (`the-last-snow/scenes/`), custom shaders (`the-last-snow/shaders/`), automated tests (`the-last-snow/tests/`), specifications, and documentation in this repository were created originally for **NUTCRACKER: THE LAST SNOW** during the 56-hour Christmas Gamedev Hackathon.

## 3D Models, Textures & 2D Artwork

All 3D models, character/environment textures, and menu artwork were generated specifically for this project using AI generation tools and edited/configured by the author for Godot 4 (`GL Compatibility`). No third-party stock packs or copyrighted external models/artworks were copied or bundled:

- `the-last-snow/assets/models/environment/christmas_parlor_arena.glb` & accompanying textures (including the custom Kazakhstan Flag & Terricon Valley parlor paintings texture) — AI-generated & author-edited for this project
- `the-last-snow/assets/models/props/mechanical_castle.glb` & textures — AI-generated & author-edited for this project
- `the-last-snow/assets/models/characters/nutcracker.glb`, `nutcracker_fp_arms.glb`, `nutcracker_sword.glb` & textures — AI-generated & author-edited for this project
- `the-last-snow/assets/models/characters/mouse_soldier.glb`, `mouse_archer.glb`, `rat_king_animated.glb` & textures — AI-generated & author-edited for this project
- `the-last-snow/menu/parlor.webp` & SVG ornamental UI trims (`trim_about.svg`, `trim_settings.svg`, `trim_quit.svg`) — AI-generated / created originally for this project

## Music & Sound Effects (Audio)

- **Music tracks** (`the-last-snow/menu/main_menu_music.mp3`, `the-last-snow/assets/audio/cutscene_music.mp3`, `wave_1_music.mp3`, `wave_2_music.mp3`, `wave_3_music.mp3`, `preparation_music.mp3`, `boss_music.mp3`): generated using AI music generation tools specifically for **NUTCRACKER: THE LAST SNOW**. No third-party commercial recordings (including commercial recordings of Tchaikovsky's *The Nutcracker*) are used.
- **Menu & Gameplay SFX** (`the-last-snow/menu/midnight.wav`, `clash.wav`, plus all procedural combat, snow, ice, wall, gift, boss, and ambient wind effects in `the-last-snow/scripts/audio/parlor_audio_controller.gd` and `audio_manager.gd`): created originally / procedurally synthesized at runtime as 16-bit PCM `AudioStreamWAV` streams.

## Fonts (Open-Source Licenses)

- **Cormorant Garamond** (`the-last-snow/fonts/CormorantGaramond.ttf`)
  - Copyright 2015 The Cormorant Project Authors (`https://github.com/CatharsisFonts/Cormorant`)
  - License: **SIL Open Font License, Version 1.1** — full license text bundled at `the-last-snow/fonts/CormorantGaramond-OFL.txt`
- **Manrope** (`the-last-snow/fonts/Manrope.ttf`)
  - Copyright 2018 The Manrope Project Authors (`https://github.com/googlefonts/manrope`)
  - License: **SIL Open Font License, Version 1.1** — full license text bundled at `the-last-snow/fonts/Manrope-OFL.txt`

## Engine & Editor Tooling

- **Godot Engine 4.7.2** — MIT License (`https://godotengine.org/license`)
- **Godot MCP Toolkit** (`the-last-snow/addons/godot_mcp_toolkit/`) — editor-only development helper, excluded from Web and Windows exports via `the-last-snow/export_presets.cfg`.

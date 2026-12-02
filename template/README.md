# Odin + Godot project

This project was generated from the `odin_godot` SDK template.

## Requirements

- Godot 4.7.x
- Odin compiler available as `odin.exe` on `PATH`
- `ODIN_GODOT_ROOT` set to the root of the `odin_godot` SDK checkout
- PowerShell 7 (`pwsh.exe`) on `PATH`
- The MSVC x64 linker and Windows SDK available in the environment (run from the **x64 Native Tools Command Prompt for Visual Studio**)

## Build

Run `build.bat` from a terminal. It builds the SDK core and this project's Odin scripts, then copies the Windows core DLL into `bin/`.

Open this folder in Godot and run the main scene. The starter script prints a greeting to the Output panel.

Generated binaries, Godot's `.godot/` cache, and `*.gen.odin` files are excluded by `.gitignore`.

# Build and export Box3D

Build the pinned native backend, select it explicitly when building scripts, and
keep the deployed backend with its SDK core. Use the checkout's Nix shell for
the compiler, CMake, and export tools.

## Build the backend

To select body, joint, asset, and byte limits for the game, follow
[Configure capacities](capacities.md). A build without an override uses the
SDK's default capacity profile.

From the repository root:

```sh
nix develop
bash build/build_box3d.sh Release "$PWD/.box3d-cache"
```

The script fetches the pinned source, applies the SDK's patches, builds the
backend, runs its registered native checks, and records a build manifest. Its
output includes `.box3d-cache/build/Release/libogb3.a`, the platform's shared
library, and `build-manifest.json`. Keep these together.

## Build a project

On macOS:

```sh
export BOX3D_NATIVE_LIBRARY="$PWD/.box3d-cache/build/Release/libogb3.dylib"
bash build/build_scripts.sh /absolute/path/to/your/project
"$GODOT" --editor --path /absolute/path/to/your/project
```

Linux uses `libogb3.so`. The builder verifies the backend's metadata and deploys
one shared image beside the core. All gameplay modules in the process must use
that image. The ordinary bridge and native-free framework packages can build
without selecting Box3D.

The backend applies only when a script in `scripts/` or `modules/` imports
`godot:box3d`, directly or through a package such as `godot:kit/physics` or
`godot:replay/physics`. Other projects build as ordinary projects: the builder
prints one line saying it ignored the selected or remembered backend, and leaves
any files an earlier Box3D build deployed in place.

In a Box3D project, every script library may link only the backend and a few
system libraries: `/usr/lib/libSystem.B.dylib` and Cocoa on macOS, or
`libc.so.6`, `libm.so.6` and the dynamic loader on Linux. The core refuses to
load a script library with any other dynamic dependency, so the build fails and
names it. Link such libraries statically; for SQLite, add
`-define:REPLAY_SQLITE_LIBRARY=/absolute/path/to/libsqlite3.a` to
`SCRIPT_BUILD_FLAGS`.

The successful build remembers this backend selection locally for its target.
You can reopen from Project Manager: save-time builds reuse it without needing
`BOX3D_NATIVE_LIBRARY` in the editor's environment. Existing deployments also
record their source backend in `box3d-runtime.json`. Keep the source library and
adjacent build evidence available; the builder still validates them on reuse.
If they move or are deleted, rebuild the backend and select its new path once.

If the build reports a changed runtime, stop Godot before rebuilding
with `BOX3D_REPLACE_RUNTIME=1`. Reloading scripts does not replace a native
backend that still owns worlds or snapshots.

## Export desktop builds

Use the normal [Godot export workflow](../exporting.md). The export subprocess
reuses the remembered tools and backend for its target. When first building a
different target, select a backend built for that target with
`BOX3D_NATIVE_LIBRARY`; each target's selection is kept separately.
The export plugin deploys the backend
beside the exported core and modules; keep these files together.

The authored Kit and Replay samples provide `macOS arm64` and `Linux x86_64`
presets. The macOS preset uses a universal Godot launcher with arm64 SDK/backend
libraries, so it does not provide an Intel-compatible SDK bundle. Signing and
notarization for public distribution require your own configuration.

## Cross-build a desktop backend

Build the native reference first. For a Windows x64 target, run the following from the repository root.

```sh
nix develop .#cross
python3 -B build/box3d_cross.py windows "$PWD/.box3d-cache/build/Release/libogb3.dylib" "$PWD/.box3d-cache"
```

The last line gives the target DLL path. Set `BOX3D_NATIVE_LIBRARY` to that path and `BOX3D_CROSS=1` for the matching target export only. Keep the manifest, import library and engine image together. Use `linux` for Linux x64 or `macos --arch x86_64` for an Intel slice on Apple Silicon. The helper verifies source and capacity agreement with a tested native build and records binary checks separately from target execution. Run the exported game as a further check.

For a Linux ARM64 client, use `python3 -B build/box3d_cross.py linux "$PWD/.box3d-cache/build/Release/libogb3.dylib" "$PWD/.box3d-cache" --arch arm64` inside the cross shell. Select that backend for both core and script compilation. The build checks the ELF machine and capacity profile against the native reference.

The supported Windows cross-export path uses a MinGW x64 DLL named `ogb3.dll`. Its paired import library is used for linking. The integration test uses Box3D for cosmetic client debris. No cross-target physics history is exchanged.

## Export the offline browser example

```sh
nix develop --command bash examples/box3d_offline/export_web.sh
nix develop --command bash build/serve.sh examples/box3d_offline/out/web
```

The first browser build selects `BOX3D_WEB_ARCHIVE`; successful builds remember
it separately from the native backends. The browser build links that backend into the game's module rather
than loading a desktop `.dylib` or `.so`. Use the example's export helper and
presets. A threaded browser build requires cross-origin isolation; the local
server supplies the headers.

The desktop authored samples and the offline web example have different
deployment paths. Read [Support](support.md) before combining a browser export
with multiplayer physics or selecting another platform.

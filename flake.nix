{
  description = "odin_godot — Odin as a first-class Godot scripting language (GDExtension)";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    # Only emscripten is taken from this one; see the toolchain note below.
    nixpkgs-emscripten.url = "github:NixOS/nixpkgs/nixos-26.11";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs = { self, nixpkgs, nixpkgs-emscripten, flake-utils }:
    flake-utils.lib.eachDefaultSystem (system:
      let
        pkgs = import nixpkgs { inherit system; };
        emscripten = (import nixpkgs-emscripten { inherit system; }).emscripten;

        # The pinned April compiler can mutate shared generic array dimensions
        # during threaded overload probes (Odin #6526). Backport the focused
        # upstream #7052 fix without changing the compiler/core-library API set.
        # Remove the backport when the nixpkgs pin includes ca878a1de7e90b.
        odin = pkgs.odin.overrideAttrs (previous: {
          __intentionallyOverridingVersion = true;
          version = previous.version + "-checker-fix";
          patches = (previous.patches or []) ++ [ ./build/patches/odin-polymorphic-probes.patch ];
          # An archive build otherwise reports the wall-clock month as its
          # compiler version, hiding that this is a patched April toolchain.
          postPatch = (previous.postPatch or "") + ''
            substituteInPlace build_odin.sh \
              --replace-fail 'GIT_DATE=$(date +"%Y-%m")' 'GIT_DATE="${pkgs.lib.removePrefix "dev-" previous.version}-checker-fix"'
          '';
        });

        # Cross toolchains for the distributable desktop targets. Odin's OWN linker driver
        # refuses to cross-LINK a dll ("Linking for cross compilation … not yet supported"),
        # so we emit a single relocatable object with Odin (`-build-mode:obj
        # -use-single-module -target:<t>`) and hand it to one of these gcc wrappers, which
        # knows the target glibc / mingw sysroot. We expose ONLY the triple-prefixed
        # compiler as an env var (NOT on PATH) so the unprefixed native `cc`/`clang` used by
        # the macOS + wasm builds is never shadowed. build/build_cross.sh consumes these.
        #
        # NOTE: with this pinned nixpkgs the cross gcc wrappers (gcc-15.2.0) come straight
        # from cache.nixos.org — `nix develop .#cross` / `nix build .#dist-cross` fetch, not
        # build, them. They live in a SEPARATE `devShells.cross` (below) rather than the
        # default shell so a plain `nix develop` pulls nothing extra.
        # build/build_cross.sh reads these from ODIN_CROSS_{LINUX,LINUX_ARM64,WINDOWS}_CC.
        crossLinuxCC   = "${pkgs.pkgsCross.gnu64.stdenv.cc}/bin/x86_64-unknown-linux-gnu-gcc";
        crossArm64CC = "${pkgs.pkgsCross.aarch64-multiplatform.stdenv.cc}/bin/aarch64-unknown-linux-gnu-gcc";
        crossWindowsCC = "${pkgs.pkgsCross.mingwW64.stdenv.cc}/bin/x86_64-w64-mingw32-gcc";
        # mingw's default `mcf` thread model auto-pulls -lmcfgthread; we static-link it for a
        # self-contained DLL, so build_cross.sh needs its lib dir (-L) at link time.
        crossWindowsLibdirs = "${pkgs.pkgsCross.mingwW64.windows.mcfgthreads}/lib";

        # Toolchain. Godot itself is NOT pinned here: we target 4.8 stable, expected at
        # /Applications/Godot.app on macOS (nixpkgs ships an older Godot), so headless
        # tests + interface dumps use $GODOT (default below), overridable.
        #
        # emscripten: Godot 4.8 stable's web templates were built with emscripten 6.0.12
        # (the installed web_dlink template's godot.js does `allocString("6.0.12")`; 4.7.1
        # and 4.6.2 used 4.0.20). The nixpkgs rev pinned for the rest of the toolchain ships
        # 5.0.6, so the shell takes emscripten 6.0.9 from the `nixpkgs-emscripten` input.
        #
        # The exact version does not have to match the engine's, but 5.0.6 is too old for
        # 4.8. A module built with it plays fine, yet when a threaded export quits the whole
        # engine the page hangs: the engine's main thread waits forever for one of its
        # threads. Built with 6.0.9 or 6.0.12 the engine exits cleanly.
        # `tests/web_memory/run.py OUT --engine-exit --modes threads` shows the difference.
        #
        # The full extension (core + binding + scripts) links to an Emscripten SIDE_MODULE.
        # With `-sSUPPORT_LONGJMP=wasm` the longjmp ABI is self-contained in the wasm and
        # the dylink format is cross-compatible, which is why a nearby version works.
        #
        # To build with the engine's exact version anyway: `EMCC=/path/to/emsdk/.../emcc
        # bash build/build_web.sh`. An emsdk install (`./emsdk install 6.0.12`) fetches the
        # matching prebuilt LLVM.
        toolchain = [
          odin
          emscripten    # 6.0.9, from nixpkgs-emscripten; builds the web SIDE_MODULE (EMCC= to pin 6.0.12)
        ] ++ (with pkgs; [
          ols           # Odin language server — backs editor autocomplete (_complete_code)
          llvm
          lld
          clang
          binutils      # objcopy / ld for native link + symbol steps
          gnumake
          cmake         # Isolated pinned Box3D C engine/shim native build
          lz4           # Native reference oracle for Replay’s pure-Odin codec tests
          sqlite        # Replay authority service: durable, transactional decision ledger
          python3       # Replay content/baseline extraction tools; avoid macOS SDK shims
          nodejs        # web milestone: COOP/COEP serve.sh + headless-browser drive.mjs
          ripgrep       # Source/render audits and gameplay log assertions invoke rg
          coreutils     # Bound every suite child with GNU timeout
          curl          # Local service readiness and deployment probes
          unzip         # Export-template and addon archive fixtures
          git           # Frozen source snapshots and build provenance
          openssl       # Native authority-service fixtures generate local TLS certificates
          file          # Inspect native and exported binary formats
        ]);

        # GODOT is exported from shellHook (NOT a mkShell env attr): an env attr would
        # CLOBBER a caller's exported GODOT, breaking the documented `GODOT=… nix develop`
        # override. The shellHook default respects the environment.
        #   darwin: default to the installed app bundle, expected to be 4.8.
        #   linux:  no meaningful default — leave empty and tell the user once.
        godotHook =
          if pkgs.stdenv.isDarwin then ''
            export GODOT="''${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"
          '' else ''
            export GODOT="''${GODOT:-}"
            [ -n "$GODOT" ] || echo "note: set GODOT to a Godot 4.8 binary (headless tests + api dumps need it)"
          '';
      in
      {
        devShells.default = pkgs.mkShell {
          name = "odin_godot-dev";
          packages = toolchain;
          LZ4_LIB_DIR = "${pkgs.lz4.lib}/lib";

          shellHook = ''
            ${godotHook}
            echo "odin_godot dev shell  (target: Godot 4.8 stable)"
            echo "  odin:  $(command -v odin)  $(odin version 2>/dev/null | head -1)"
            echo "  emcc:  $(command -v emcc)"
            echo "  godot: $GODOT"
          '';
        };

        # API documentation parses source; it needs no Godot, native physics,
        # Emscripten, or platform cross toolchains.
        devShells.docs = pkgs.mkShell {
          name = "odin_godot-docs";
          packages = [ odin ] ++ (with pkgs; [ clang nodejs python3 ]);
        };

        devShells.capacity = pkgs.mkShell {
          name = "odin_godot-capacity";
          packages = [ odin ] ++ (with pkgs; [ clang cmake gnumake python3 ]);
        };

        # Cross-compile shell: the default toolchain PLUS the Linux/Windows cross C
        # compilers, exposed as env vars (NOT on PATH — they keep their triple prefix so
        # they never shadow the native `cc`/`clang`). Enter with:
        #   nix develop .#cross --command bash -c 'bash build/build_cross.sh linux'
        # The pinned cross gcc wrappers are fetched from cache.nixos.org (see note above).
        devShells.cross = pkgs.mkShell {
          name = "odin_godot-cross";
          packages = toolchain;
          ODIN_CROSS_LINUX_CC = crossLinuxCC;
          ODIN_CROSS_LINUX_ARM64_CC = crossArm64CC;
          ODIN_CROSS_WINDOWS_CC = crossWindowsCC;
          ODIN_CROSS_WINDOWS_LIBDIRS = crossWindowsLibdirs;
          shellHook = ''
            ${godotHook}
            echo "odin_godot CROSS shell"
            echo "  linux  CC: $ODIN_CROSS_LINUX_CC"
            echo "  arm64   CC: $ODIN_CROSS_LINUX_ARM64_CC"
            echo "  windows CC: $ODIN_CROSS_WINDOWS_CC"
          '';
        };

        # Focused build-helper contract gate. PowerShell is intentionally kept out of
        # the default shell (~200 MiB installed): this shell lets CI/maintainers execute
        # the real Windows helper policy on any host without taxing normal iteration.
        devShells.build-parity = pkgs.mkShell {
          name = "odin_godot-build-parity";
          packages = with pkgs; [ bash coreutils powershell ];
        };

        # ----------------------------------------------------------------------
        # `nix build` → the reproducible drop-in addon `addons/odin_godot/`.
        #
        # Contents (see docs/distribution.md):
        #   odin_godot.gdextension     multi-platform [libraries] (macos/linux/windows/web)
        #   bin/<platform>/libodin_godot.<ext>   prebuilt CORE dll(s)
        #   core/ godot/ gdext/ libgd/ runtime/   the Odin `godot:` collection a consumer
        #                                         compiles its scripts against
        #   scriptgen/                 the //gd: codegen preprocessor (sources)
        #   build/                     build_scripts.sh etc. — the consumer compiles ITS
        #                              OWN scripts dll with these
        #   extension_api.json, gdextension_interface.h
        #
        # `packages.default` builds the macOS core dll natively (always works with the
        # nixpkgs `odin`). The Linux/Windows core dlls are added by `packages.dist-cross`,
        # which pulls in the heavy cross toolchains — kept as a SEPARATE package so the
        # default `nix build` does not drag in a from-source glibc/gcc.
        # ----------------------------------------------------------------------
        packages.odin = odin;

        packages.default = pkgs.callPackage ./build/dist.nix {
          inherit odin;
          src = self;
          crossLinuxCC = null;
          crossWindowsCC = null;
        };

        packages.dist-cross = pkgs.callPackage ./build/dist.nix {
          inherit odin;
          src = self;
          crossLinuxCC = pkgs.pkgsCross.gnu64.stdenv.cc;
          crossArm64CC = pkgs.pkgsCross.aarch64-multiplatform.stdenv.cc;
          crossWindowsCC = pkgs.pkgsCross.mingwW64.stdenv.cc;
          crossWindowsLibdirs = "${pkgs.pkgsCross.mingwW64.windows.mcfgthreads}/lib";
        };

        # `nix build .#release` → ONE publishable archive in ./result/:
        #   odin_godot-<version>.zip   + SHA256SUMS
        #
        # This is the "ship an update" command. It wraps the FULL cross addon
        # (packages.dist-cross: macOS + Linux + Windows prebuilt cores, the Odin `godot:`
        # collection, scriptgen, and the build scripts) into a single zip a consumer
        # downloads and extracts into their project's `res://addons/`. Web has no prebuilt
        # core by design (core+scripts AOT-link into one Emscripten SIDE_MODULE per project),
        # so the addon ships `build/build_web.sh` for consumers to build web themselves.
        #
        # Release a new version: bump `version` in build/dist.nix, then
        #   nix build .#release && ls -l result/
        # and attach result/odin_godot-<version>.zip to the published release.
        packages.release =
          let addon = self.packages.${system}.dist-cross;
          in pkgs.runCommand "odin_godot-release-${addon.version}"
            { nativeBuildInputs = [ pkgs.zip pkgs.coreutils ]; }
            ''
              mkdir -p $out
              # `addons/` at the archive root so it extracts straight into a project's res://.
              #
              # STAGE A WRITABLE COPY FIRST: zipping the store path directly bakes the
              # nix store's read-only modes (dr-xr-xr-x / r--r--r--) into the archive,
              # and an installed read-only addon breaks the EDITOR — Godot must write
              # .import/.uid sidecars beside addon resources (icon.svg first), and the
              # failure cascades from icon-load spam into editor crashes. u+w restores
              # normal 755/644-with-exec modes; go-w keeps the archive polite.
              cp -r ${addon}/addons ./addons
              chmod -R u+w,go-w ./addons
              zip -rX "$out/odin_godot-${addon.version}.zip" addons
              ( cd $out && sha256sum ./*.zip > SHA256SUMS )
            '';
      });
}

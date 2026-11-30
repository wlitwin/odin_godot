# build_scripts.ps1 — Windows: compile the odin_godot CORE dll + a project's SCRIPTS dll(s) natively.
#
# The Windows counterpart of build/build_scripts.sh (bash, hardcodes .dylib). Building NATIVELY on
# Windows with the MSVC toolchain (Visual Studio Build Tools) is the SUPPORTED Odin Windows path and
# avoids the cross-compile stack-probe (__chkstk) ABI mismatch the macOS-cross prebuilt dll hit. By
# default it builds:
#   - the CORE  -> <Root>\bin\windows\libodin_godot.dll   (the GDExtension; the .gdextension points here)
#   - scriptgen -> the codegen preprocessor
#   - the SCRIPTS dll -> <Project>\bin\libodinscripts.dll (core loads this at res://bin/libodinscripts.dll)
#   - one dll per script MODULE: <Project>\modules\<name> -> <Project>\bin\libodinscripts_<name>.dll
#     (KEEP IN SYNC with build/build_scripts.sh — dll_leaf_for_dir / the modules/* loop — and
#     build/common.sh — check_module_isolation; -SkipModules is the ps1 spelling of the bash
#     BUILD_MODULES=0 opt-out)
# Pass -SkipCore to build only the scripts; -ScriptsDir to build ONE specific scripts dir (the
# per-module reload rebuild passes a single modules\<name> dir here, plus -SkipModules).
#
# NOTE: tests/build_helpers executes this pipeline under PowerShell Core and pins its cache,
# cleanup, failure-recovery, module, flag, and concurrent-publish behavior against Bash.
# Native MSVC compilation/runtime still needs a Windows host; the policy code is no longer
# an unparsed best-effort port.
#
# SPACES IN PATHS: Odin's argument parser splits a path at spaces (e.g. a "...\Downloads\foo (1)\..."
# download folder breaks `-out:`). We sidestep that by running everything FROM the project directory and
# passing only RELATIVE paths to odin — a project's internal paths (addons\odin_godot, scripts, bin) have
# no spaces even when the parent folder does. (Still: a space-free project path is the most reliable.)
#
# Requirements: odin.exe (on PATH or -Odin) AND a working Odin link toolchain — run this from a
# "x64 Native Tools Command Prompt for VS" so link.exe + the Windows SDK are set up. See SETUP-WINDOWS.md.
#
# Usage (from that prompt, in the project folder):
#   powershell -ExecutionPolicy Bypass -File addons\odin_godot\build\build_scripts.ps1 `
#       -Root addons\odin_godot -Project . -Odin C:\odin\odin.exe
#
# Both dlls are built WITH debug info (-debug) so a crash yields a real backtrace.

param(
    [Parameter(Mandatory = $true)][string]$Root,     # addons\odin_godot (collection root + core/ source)
    [Parameter(Mandatory = $true)][string]$Project,  # the Godot project (must contain scripts\)
    [string]$Odin = "odin",                           # odin.exe, or an absolute path to it
    [switch]$SkipCore,
    # The ONE scripts dir to build (default: the project's main scripts\). The per-module
    # reload rebuild (core/reload.odin) passes a single modules\<name> dir here.
    [string]$ScriptsDir = "scripts",
    [string]$ScriptsOutputDir = "bin",
    [string]$Optimization = "",
    # Don't chain the modules\* loop after the main build — the BUILD_MODULES=0 equivalent
    # of build_scripts.sh (KEEP IN SYNC). reload.odin passes this so each of its per-module
    # invocations stays scoped to exactly the one -ScriptsDir it names.
    [switch]$SkipModules
)

$ErrorActionPreference = "Stop"

# Resolve to absolute, then work FROM the project dir using RELATIVE paths for everything handed to odin
# (relative paths under the project contain no spaces, which odin's arg parser can't handle).
$projAbs = (Resolve-Path $Project).Path
$rootAbs = (Resolve-Path $Root).Path
Set-Location -LiteralPath $projAbs

# Same disposable local cache as the Bash build and editor resolver. Native
# Windows setup does not need Python just to remember the compiler.
$toolchainDirectory = Join-Path $projAbs ".godot/odin_godot/toolchain"
$toolchainCache = @{}
if (Test-Path -LiteralPath $toolchainDirectory) {
    $cachedOdin = Join-Path $toolchainDirectory "odin"
    if (Test-Path -LiteralPath $cachedOdin) {
        $toolchainCache["odin"] = [IO.File]::ReadAllText($cachedOdin).TrimEnd([char[]]"`r`n")
    }
}
if (-not $PSBoundParameters.ContainsKey("Odin") -and $env:ODIN) { $Odin = $env:ODIN }
$odinResolved = Get-Command $Odin -ErrorAction SilentlyContinue
if (-not $odinResolved -and $Odin -eq "odin" -and $toolchainCache.ContainsKey("odin")) {
    $odinResolved = Get-Command $toolchainCache["odin"] -ErrorAction SilentlyContinue
}
if (-not $odinResolved) { throw "Odin compiler not found. Pass -Odin with its executable or build once from the toolchain shell." }
$Odin = $odinResolved.Source

function Initialize-VsDeveloperEnvironment {
    # Already running inside a configured Visual Studio environment?
    if (Get-Command link.exe -ErrorAction SilentlyContinue) {
        Write-Host "build_scripts.ps1: MSVC linker already available"
        return
    }

    Write-Host "build_scripts.ps1: initializing Visual Studio environment..."

    $vswhere = Join-Path ${env:ProgramFiles(x86)} `
        "Microsoft Visual Studio\Installer\vswhere.exe"

    if (-not (Test-Path -LiteralPath $vswhere)) {
        throw "Visual Studio Installer vswhere.exe not found."
    }

    $vsInstall = & $vswhere `
        -latest `
        -products '*' `
        -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 `
        -property installationPath

    if ($LASTEXITCODE -ne 0 -or -not $vsInstall) {
        throw "Visual Studio C++ Build Tools installation not found."
    }

    $vsDevCmd = Join-Path $vsInstall `
        "Common7\Tools\VsDevCmd.bat"

    if (-not (Test-Path -LiteralPath $vsDevCmd)) {
        throw "VsDevCmd.bat not found: $vsDevCmd"
    }

    # Run VsDevCmd in a temporary batch process and capture its environment.
    $bootstrap = Join-Path ([IO.Path]::GetTempPath()) `
        ("odin_godot_vsdev_{0}.cmd" -f [guid]::NewGuid().ToString("N"))

    $batch = @(
        "@echo off"
        "call `"$vsDevCmd`" -no_logo -arch=amd64 -host_arch=amd64"
        "if errorlevel 1 exit /b 1"
        "set"
    )

    [IO.File]::WriteAllLines(
        $bootstrap,
        $batch,
        [Text.Encoding]::ASCII
    )

    try {
        $cmdExe = if ($env:ComSpec) { $env:ComSpec } else { "cmd.exe" }

        $environmentLines = & $cmdExe /d /c "`"$bootstrap`""
        $bootstrapExitCode = $LASTEXITCODE
    }
    finally {
        Remove-Item -LiteralPath $bootstrap `
            -Force -ErrorAction SilentlyContinue
    }

    if ($bootstrapExitCode -ne 0) {
        throw "VsDevCmd.bat failed to initialize the build environment."
    }

    # Import the environment into this PowerShell process.
    foreach ($line in $environmentLines) {
        $separator = $line.IndexOf('=')

        # Ignore CMD's special drive-current-directory variables.
        if ($separator -le 0) {
            continue
        }

        $name = $line.Substring(0, $separator)
        $value = $line.Substring($separator + 1)

        [Environment]::SetEnvironmentVariable(
            $name,
            $value,
            [EnvironmentVariableTarget]::Process
        )
    }

    $linker = Get-Command link.exe -ErrorAction SilentlyContinue

    if (-not $linker) {
        throw "Visual Studio initialized, but link.exe is still unavailable."
    }

    Write-Host "build_scripts.ps1: MSVC environment initialized"
    Write-Host "build_scripts.ps1: linker = $($linker.Source)"
}

Initialize-VsDeveloperEnvironment

$RootRel = (Resolve-Path -LiteralPath $rootAbs -Relative)   # e.g. .\addons\odin_godot  (space-free inside)
$Bin     = $ScriptsOutputDir
$WinBin  = Join-Path $RootRel "bin\windows"

New-Item -ItemType Directory -Force -Path $Bin | Out-Null

if (-not $SkipCore) {
    New-Item -ItemType Directory -Force -Path $WinBin | Out-Null
}

# The requested scripts dir, RELATIVE to the project cwd (reload.odin passes it absolute;
# a project-internal relative path is space-free even when the project's parent isn't).
$Scripts = $ScriptsDir
if (Test-Path -LiteralPath $Scripts) {
    $Scripts = (Resolve-Path -LiteralPath $Scripts -Relative)
}

if (-not (Test-Path $Scripts) -or -not (Get-ChildItem -Path $Scripts -Filter *.odin -ErrorAction SilentlyContinue)) {
    throw @"
no Odin scripts found at '$Scripts' (project: $projAbs).
odin_godot ships the engine core; your .odin scripts are yours and go in a 'scripts'
folder. Registration and boot code are generated automatically. Quick start:
copy the bundled template, then re-run:
  Copy-Item -Recurse "$RootRel\template\scripts" "$projAbs\scripts"
(the template lives at addons\odin_godot\template\ — see its README.md)
"@
}
if ($projAbs -match ' ') {
    Write-Host "WARNING: the project path contains a space ($projAbs)."
    Write-Host "         Using relative paths to work around it; if odin still errors, move the project"
    Write-Host "         to a space-free path like C:\odin_survivors and re-run."
}

function Run([string]$exe, [string[]]$argv) {
    Write-Host "> $exe $($argv -join ' ')"
    & $exe @argv
    if ($LASTEXITCODE -ne 0) { throw "command failed (exit $LASTEXITCODE): $exe $($argv -join ' ')" }
}

# Remove stages abandoned by PowerShell processes that no longer exist. The PID in the
# directory name protects simultaneous editor/CLI builds; a hard-killed producer is
# reclaimed by the next build of the same output (the PowerShell twin of
# odin_gd_prune_stale_stages in build/common.sh).
function RemoveStaleBuildStages([string]$dir, [string]$base) {
    if (-not (Test-Path -LiteralPath $dir -PathType Container)) { return }
    $prefix = ".$base.build."
    $stages = Get-ChildItem -LiteralPath $dir -Directory -Force |
        Where-Object { $_.Name.StartsWith($prefix, [System.StringComparison]::Ordinal) }
    foreach ($stage in $stages) {
        $tail = $stage.Name.Substring($prefix.Length)
        $producerText = ($tail -split '\.', 2)[0]
        $producer = 0
        if (-not [int]::TryParse($producerText, [ref]$producer)) { continue }
        if (Get-Process -Id $producer -ErrorAction SilentlyContinue) {
            continue
        }
        Remove-Item -LiteralPath $stage.FullName -Recurse -Force -ErrorAction SilentlyContinue
    }
}

# Atomically publish one file over an optional existing destination. Move-Item -Force
# has a check-then-move race (two successful compilers can make one report "already
# exists"). Modern .NET exposes File.Move(source, destination, overwrite=true). Windows
# PowerShell 5.1 does not, so its fallback uses same-volume File.Replace when a destination
# exists and retries the one race where another publisher creates it after our check.
function PublishFileAtomic([string]$source, [string]$destination) {
    # PowerShell's provider location and .NET's process working directory can differ
    # (notably on Unix PowerShell). Resolve through the provider before using System.IO.
    $providerCwd = (Get-Location).ProviderPath
    if (-not [System.IO.Path]::IsPathRooted($source)) {
        $source = [System.IO.Path]::GetFullPath((Join-Path $providerCwd $source))
    }
    if (-not [System.IO.Path]::IsPathRooted($destination)) {
        $destination = [System.IO.Path]::GetFullPath((Join-Path $providerCwd $destination))
    }
    $overwriteMove = [System.IO.File].GetMethods() |
        Where-Object {
            $_.Name -eq "Move" -and
            $_.GetParameters().Count -eq 3 -and
            $_.GetParameters()[2].ParameterType -eq [bool]
        } |
        Select-Object -First 1
    if ($null -ne $overwriteMove) {
        [void]$overwriteMove.Invoke($null, @($source, $destination, $true))
        return
    }

    for ($attempt = 1; $attempt -le 3; $attempt++) {
        try {
            if (Test-Path -LiteralPath $destination -PathType Leaf) {
                [System.IO.File]::Replace($source, $destination, $null)
            } else {
                [System.IO.File]::Move($source, $destination)
            }
            return
        } catch [System.IO.IOException] {
            # Destination presence may have flipped between Test-Path and Move/Replace.
            # The source still exists in that race; observe again and retry.
            if ($attempt -eq 3 -or -not (Test-Path -LiteralPath $source -PathType Leaf)) {
                throw
            }
        }
    }
}

# Build a dll to a TEMP path, then atomically move it into place — mirrors atomic_odin_dll
# in build/common.sh (KEEP IN SYNC — the bash builds all publish through that one helper).
# `odin build -out:X` truncates X up front and writes over several seconds;
# if THIS build is interrupted or fails (e.g. the editor reload-on-save coordinator in
# core/reload.odin kicks it on a worker thread and the editor quits mid-build), publishing
# via Move means the previously-built dll is never left missing/half-written — which on
# macOS deterministically caused "failed to load scripts dll" / "No loader found". PE has no
# two-level namespace, but the atomic-publish invariant is identical, so keep them in sync.
function BuildDll([string]$pkg, [string]$finalOut, [string[]]$extra) {
    $dir  = Split-Path -Parent $finalOut
    $leaf = Split-Path -Leaf   $finalOut
    $base = [System.IO.Path]::GetFileNameWithoutExtension($leaf)
    RemoveStaleBuildStages $dir $base
    $stage = Join-Path $dir (".$base.build.$PID." + [System.Guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Force -Path $stage | Out-Null
    $tmp  = Join-Path $stage $leaf
    $tmpPdb = [System.IO.Path]::ChangeExtension($tmp, ".pdb")
    try {
        # -use-single-module: keeps the debug info in one build unit so the PDB carries
        # complete line tables (mirrors atomic_odin_dll in build/common.sh — keep in sync).
        Run $Odin (@("build", $pkg, "-collection:godot=$RootRel", "-build-mode:dll", "-use-single-module", "-out:$tmp", "-debug") + $extra)

        # Reached only on success (Run throws on a non-zero exit). A build without a
        # PDB invalidates an older sidecar; never leave symbols describing another DLL.
        PublishFileAtomic $tmp $finalOut
        $finalPdb = [System.IO.Path]::ChangeExtension($finalOut, ".pdb")
        if (Test-Path $tmpPdb) {
            PublishFileAtomic $tmpPdb $finalPdb
        } else {
            Remove-Item -Force -ErrorAction SilentlyContinue $finalPdb
        }
    } finally {
        # One bounded cleanup removes the candidate plus any .obj/.lib/.exp sidecars
        # Odin/MSVC placed beside it. Unique stages make simultaneous builds independent.
        Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue
    }
}

# 1. CORE GDExtension dll (native MSVC build — the path that avoids the cross-compile crash).
if (-not $SkipCore) {
    $core = Join-Path $WinBin "libodin_godot.dll"
    BuildDll (Join-Path $RootRel "core") $core @()
}

# 2. scriptgen preprocessor — content-addressed in a writable USER cache, never the
#    addon (which may be read-only and must not collect exported build artifacts).
#    The key mirrors build/common.sh: exact compiler binary/version + host + every
#    scriptgen and godot:decl source. SGEN_BIN remains an explicit override for CI.
function GetStringSha256([string]$text) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($text)
        return (($sha.ComputeHash($bytes) | ForEach-Object { $_.ToString("x2") }) -join "")
    } finally {
        $sha.Dispose()
    }
}

if ($env:SGEN_BIN -and (Test-Path -LiteralPath $env:SGEN_BIN -PathType Leaf)) {
    $scriptgenExe = $env:SGEN_BIN
    Write-Host "build_scripts.ps1: using prebuilt scriptgen (SGEN_BIN=$scriptgenExe)"
} else {
    $odinCommand = (Get-Command $Odin -ErrorAction Stop).Source
    $odinVersion = (& $Odin version 2>&1 | Out-String).Trim()
    if ($LASTEXITCODE -ne 0) { throw "failed to query Odin version: $odinVersion" }
    $compilerHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $odinCommand).Hash.ToLowerInvariant()

    $sourceRecords = foreach ($sourceRoot in @(
        (Join-Path $rootAbs "scriptgen"),
        (Join-Path $rootAbs "decl")
    )) {
        Get-ChildItem -LiteralPath $sourceRoot -Filter *.odin -File -Recurse -ErrorAction SilentlyContinue
    }
    $sourceRecords = $sourceRecords |
        Sort-Object FullName |
        ForEach-Object {
            $relative = $_.FullName.Substring($rootAbs.Length).TrimStart('\', '/') -replace '\\', '/'
            $digest = (Get-FileHash -Algorithm SHA256 -LiteralPath $_.FullName).Hash.ToLowerInvariant()
            "$relative`0$digest"
        }
    $keyMaterial = @(
        "odin_godot-scriptgen-cache-v1",
        "host=windows/$env:PROCESSOR_ARCHITECTURE",
        "compiler-path=$odinCommand",
        "compiler-version=$odinVersion",
        "compiler-sha256=$compilerHash"
    ) + $sourceRecords
    $cacheKey = GetStringSha256 ($keyMaterial -join "`0")

    if ($env:ODIN_GODOT_TOOL_CACHE_DIR) {
        $cacheBase = $env:ODIN_GODOT_TOOL_CACHE_DIR
    } elseif ($env:LOCALAPPDATA) {
        $cacheBase = Join-Path $env:LOCALAPPDATA "odin_godot\tools"
    } else {
        $cacheBase = Join-Path ([System.IO.Path]::GetTempPath()) "odin_godot-tools"
    }
    $scriptgenDir = Join-Path (Join-Path $cacheBase "scriptgen") $cacheKey
    $scriptgenExe = Join-Path $scriptgenDir "scriptgen.exe"
    if (Test-Path -LiteralPath $scriptgenExe -PathType Leaf) {
        Write-Host "build_scripts.ps1: scriptgen cache hit ($cacheKey)"
    } else {
        New-Item -ItemType Directory -Force -Path $scriptgenDir | Out-Null
        RemoveStaleBuildStages $scriptgenDir "scriptgen"
        $candidateStage = Join-Path $scriptgenDir (".scriptgen.build.$PID." + [System.Guid]::NewGuid().ToString("N"))
        New-Item -ItemType Directory -Force -Path $candidateStage | Out-Null
        $candidate = Join-Path $candidateStage "scriptgen.exe"
        $candidatePdb = [System.IO.Path]::ChangeExtension($candidate, ".pdb")
        try {
            Run $Odin @("build", (Join-Path $RootRel "scriptgen"), "-collection:godot=$RootRel", "-out:$candidate", "-debug")
            $finalPdb = [System.IO.Path]::ChangeExtension($scriptgenExe, ".pdb")
            PublishFileAtomic $candidate $scriptgenExe
            if (Test-Path -LiteralPath $candidatePdb) {
                PublishFileAtomic $candidatePdb $finalPdb
            } else {
                Remove-Item -Force -ErrorAction SilentlyContinue $finalPdb
            }
        } finally {
            Remove-Item -LiteralPath $candidateStage -Recurse -Force -ErrorAction SilentlyContinue
        }
        Write-Host "build_scripts.ps1: cached scriptgen ($cacheKey)"
    }
}

# ---------------------------------------------------------------------------
# Multi-module support — the Windows mirror of build/build_scripts.sh (KEEP IN SYNC):
#   scripts          -> bin\libodinscripts.dll            (the MAIN module)
#   modules\<name>   -> bin\libodinscripts_<name>.dll     (one dll per module)
# Each module is its OWN Odin package compiled STANDALONE. A project without a
# modules\ dir behaves exactly as before.
# ---------------------------------------------------------------------------

# Map a scripts dir to its output dll leaf name (mirror of dll_leaf_for_dir).
function DllLeafForDir([string]$dir) {
    $abs    = (Resolve-Path -LiteralPath $dir).Path
    $name   = Split-Path -Leaf $abs
    $parent = Split-Path -Leaf (Split-Path -Parent $abs)
    if ($parent -eq "modules") { return "libodinscripts_$name.dll" }
    return "libodinscripts.dll"
}

# Normalize `.`/`..` segments PURELY LEXICALLY (no filesystem access, so a mistyped
# target that does not exist still normalizes) — the ps1 twin of lex_norm_path in
# build/common.sh and scriptgen's resolve_lexical. Input must be absolute; the result
# uses '/' separators, which is all the comparisons below need.
function LexNormPath([string]$path) {
    $out = New-Object System.Collections.ArrayList
    foreach ($seg in ($path -replace '\\', '/').Split('/')) {
        if ($seg -eq '' -or $seg -eq '.') { continue }
        if ($seg -eq '..') {
            if ($out.Count -gt 0) { $out.RemoveAt($out.Count - 1) }
            continue
        }
        [void]$out.Add($seg)
    }
    return ($out -join '/')
}

# HARD RULE: no imports between script modules (mirror of check_module_isolation in
# build/common.sh — KEEP IN SYNC, including the regex). Odin happily compiles a
# relative `import "../other_module"` — but a package imported by two script dlls
# duplicates its package GLOBALS per dll (the shared blackboard would silently fork).
# So a `..` relative import in a script module is rejected here, at build time.
# Cross-module communication goes through the ENGINE: signals, methods, autoloads.
#
# THE ONE EXEMPTION: `<project>\shared\…` — read-only VOCABULARY (types, constants,
# pure procs; no state to fork), importable by every module. A `..` import passes
# exactly when it RESOLVES into that tree (project dir = the module dir's parent, or
# its grandparent under `modules`); an unresolvable one is illegal like any other
# escape. scriptgen then verifies the tree really is state-free.
#
# TOP-LEVEL FILES ONLY (no -Recurse), matching common.sh: at the module root a `..`
# import always escapes; in subdirs it can be a legal sibling-helper import, which
# only scriptgen's lexical AST check can tell apart.
function CheckModuleIsolation([string]$dir) {
    $pattern = '^\s*(@\(require\)\s*)?import\s+([A-Za-z_][A-Za-z0-9_]*\s+)?"\.\.'
    $hits = Get-ChildItem -Path $dir -Filter *.odin -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -notlike "*.gen.odin" } |
        Select-String -Pattern $pattern
    if (-not $hits) { return }

    $abs    = (Resolve-Path -LiteralPath $dir).Path
    $parent = Split-Path -Parent $abs
    $proj   = if ((Split-Path -Leaf $parent) -eq "modules") { Split-Path -Parent $parent } else { $parent }
    $shared = LexNormPath (Join-Path $proj "shared")

    $bad = @()
    foreach ($h in $hits) {
        $imp = $null
        if ($h.Line -match '"(\.\.[^"]*)"') { $imp = $Matches[1] }
        $resolved = if ($imp) { LexNormPath (Join-Path $abs $imp) } else { "" }
        if ($resolved -eq $shared -or $resolved.StartsWith("$shared/")) { continue }
        $bad += "  $($h.Path):$($h.LineNumber): $($h.Line.Trim())"
    }
    if ($bad.Count -gt 0) {
        $lines = ($bad -join "`n")
        throw @"
ILLEGAL cross-module import in '$dir':
$lines
  Script modules are ISOLATED packages: a package imported by two script dlls
  duplicates its globals per dll (shared state would silently fork). Talk to
  other modules through the engine (signals / methods / autoloads) instead,
  or move the shared state into exactly one module.
  For types, constants and pure procs — a vocabulary with no state to fork —
  put the package under '$shared' instead: any module may import it, and
  scriptgen verifies that tree stays state-free.
"@
    }

    $optimizationFlags = @()

    if ($Optimization) {
        $validOptimizations = @(
            "none",
            "minimal",
            "size",
            "speed",
            "aggressive"
        )

        if ($validOptimizations -notcontains $Optimization) {
            throw "Invalid optimization '$Optimization'."
        }

        $optimizationFlags = @("-o:$Optimization")
    }
}

# scriptgen + odin build one scripts dir into its dll (atomic temp+move publish — see
# BuildDll). The -custom-attribute flags: KEEP IN SYNC with build/common.sh
# (ODIN_GD_ATTRS) — every scripts build (bash native/web/cross + this Windows-native
# one) must pass the same set, or @(gd_method)/@(gd_connect)/@(gd_rpc)/@(gd_command)
# fail to compile.
# (No return value: a PowerShell function's output stream would also capture the odin/
# scriptgen stdout `& $exe` emits inside Run — the built path is tracked via $builtDlls.)
$builtDlls = @()
$scriptAttributes = @(
    "-custom-attribute:gd_method", "-custom-attribute:gd_connect",
    "-custom-attribute:gd_rpc", "-custom-attribute:gd_command", "-custom-attribute:gd_interaction",
    "-custom-attribute:gd_tick", "-custom-attribute:gd_input",
    "-custom-attribute:gd_sample", "-custom-attribute:gd_step",
    "-custom-attribute:gd_event",
    "-custom-attribute:gd_half", "-custom-attribute:gd_message"
)
$scriptBuildFlags = @()
if ($env:SCRIPT_BUILD_FLAGS) {
    # Matches bash's intentional whitespace splitting of SCRIPT_BUILD_FLAGS.
    $scriptBuildFlags = @($env:SCRIPT_BUILD_FLAGS -split '\s+' | Where-Object { $_ })
}

function GetAuthoredSourcesFingerprint([string]$dir) {
    $dirAbs = (Resolve-Path -LiteralPath $dir).Path.TrimEnd('\', '/')
    $records = Get-ChildItem -LiteralPath $dirAbs -Filter *.odin -File -Recurse -ErrorAction SilentlyContinue |
        Where-Object {
            $_.Name -notlike "*.gen.odin" -and
            $_.FullName.Substring($dirAbs.Length).TrimStart('\', '/') -notmatch '(^|[\\/])(\.[^\\/]*|bin)([\\/]|$)'
        } |
        Sort-Object FullName |
        ForEach-Object {
            $relative = $_.FullName.Substring($dirAbs.Length).TrimStart('\', '/') -replace '\\', '/'
            try {
                $digest = (Get-FileHash -Algorithm SHA256 -LiteralPath $_.FullName -ErrorAction Stop).Hash.ToLowerInvariant()
            } catch {
                # A delete racing this observation is a changed fingerprint, not a reason
                # to abort before the generation/build transaction gets its retry.
                $digest = "missing-during-scan"
            }
            "$relative`0$digest"
        }
    return (GetStringSha256 ($records -join "`0"))
}

function BuildOneScriptsDir([string]$dir) {
    CheckModuleIsolation $dir
    $out = Join-Path $Bin (DllLeafForDir $dir)

    # Mirror build_scripts.sh's source transaction: create/delete/save bursts can land
    # between generation and compile. Retry a changed snapshot instead of surfacing the
    # generated #load_hash guard as a false persistent compiler error.
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        $before = GetAuthoredSourcesFingerprint $dir
        $buildError = $null
        try {
            # -godot:<root> resolves nested `using` bundles imported from godot:kit/*.
            Run $scriptgenExe @($dir, "-godot:$RootRel", "-project:$projAbs")
            BuildDll $dir $out ($scriptAttributes + $optimizationFlags + $scriptBuildFlags)
        } catch {
            $buildError = $_
        }
        $after = GetAuthoredSourcesFingerprint $dir
        if ($before -ne $after) {
            if ($attempt -lt 3) {
                Write-Host "build_scripts.ps1: authored sources changed during build; regenerating (attempt $($attempt + 1)/3)"
                continue
            }
            throw "authored sources kept changing during 3 build attempts; save again when the edit burst settles"
        }
        if ($null -ne $buildError) { throw $buildError }
        $script:builtDlls += $out
        return
    }
}

# 3+4. Build the requested scripts dir; when it is the MAIN one, also build each
#      modules\<name> (-SkipModules opts out — the per-module reload rebuild passes
#      exactly one dir per invocation and must not chain the others).
BuildOneScriptsDir $Scripts
$scriptsParent = Split-Path -Leaf (Split-Path -Parent (Resolve-Path -LiteralPath $Scripts).Path)
$isModuleDir = ($scriptsParent -eq "modules")
if (-not $SkipModules -and -not $isModuleDir -and (Test-Path "modules")) {
    foreach ($mdir in (Get-ChildItem -Path "modules" -Directory | Sort-Object Name)) {
        $mrel = Resolve-Path -LiteralPath $mdir.FullName -Relative
        if (-not (Get-ChildItem -Path $mrel -Filter *.odin -File -ErrorAction SilentlyContinue)) {
            Write-Host "build_scripts: skipping module '$($mdir.Name)' (no .odin sources)"
            continue
        }
        BuildOneScriptsDir $mrel
    }
}

Write-Host ""
if (-not $SkipCore) { Write-Host "Built core:    $(Join-Path $WinBin 'libodin_godot.dll')" }
foreach ($d in $builtDlls) { Write-Host "Built scripts: $d" }
Write-Host "Open the project in Godot and press Play."

$toolchainCache = @{odin = $Odin; root = $rootAbs}
foreach ($tool in @("ols", "odinfmt", "emcc", "python3")) {
    $candidate = [Environment]::GetEnvironmentVariable($tool.ToUpperInvariant())
    if (-not $candidate) { $candidate = $tool }
    $command = Get-Command $candidate -ErrorAction SilentlyContinue
    if ($command) { $toolchainCache[$tool] = $command.Source }
}
New-Item -ItemType Directory -Force -Path $toolchainDirectory | Out-Null
foreach ($key in $toolchainCache.Keys) {
    $toolchainTemporary = Join-Path $toolchainDirectory (".tools.$PID." + [Guid]::NewGuid().ToString("N"))
    try {
        [IO.File]::WriteAllText($toolchainTemporary, $toolchainCache[$key] + "`n", [Text.UTF8Encoding]::new($false))
        PublishFileAtomic $toolchainTemporary (Join-Path $toolchainDirectory $key)
    } finally {
        Remove-Item -LiteralPath $toolchainTemporary -Force -ErrorAction SilentlyContinue
    }
}

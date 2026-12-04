# Contributing

Use this section when changing the SDK, its build tools, or its documentation.
For game development, start with [Scripting](../scripting/index.md) and the
framework guides instead.

## Source map

| Directory | Responsibility |
| --- | --- |
| `bindgen/`, `godot/` | Generated engine bindings and hand-written engine helpers |
| `gdext/`, `libgd/` | GDExtension C ABI support |
| `core/` | Language registration, script loading, instances, reload, editor tooling, export |
| `runtime/` | Contract shared by core and compiled scripts |
| `scriptgen/` | Script declarations and generated registration/protocol code |
| `build/` | Native/web compilation, addon packaging, export helpers |
| `kit/`, `play/` | Kit sessions, replication, simulation, and gameplay blocks |
| `replay/` | Frame history, network runners, Godot adapters, recovery, and gameplay helpers |
| `box3d/`, `addons/box3d_authoring/` | Native physics, adapters, collision authoring, editor tooling |
| `events/`, `flow/`, `flowgd/` | Event and sequencing libraries |
| `examples/`, `tests/` | Example games and regression/integration fixtures |
| `docs/` | Maintained user documentation and contributor guides |

## Validate a change

The Nix shells and addon builds use the pinned April Odin compiler with the
[upstream threaded-overload fix](https://github.com/odin-lang/Odin/pull/7052)
backported. It addresses [intermittent checker crashes](https://github.com/odin-lang/Odin/issues/6526)
without changing the pinned core-library APIs. `nix build .#odin` builds that
compiler directly. After changing toolchains, build a project once from the shell
so editor reopen uses its newly remembered compiler path.

`tests/compiler_probes/run.sh` checks generic overload selection and dimensions
with normal compiler threading, natively and in WASM type checking. Compiler
failures stop the gate; they are not retried or treated as game-test failures.

Other races remain in the compiler's worker threads: now and then, most often on
a loaded machine, a parse, check or code-generation step ends with SIGSEGV or
SIGBUS. Every other check in `tests/run_all.sh` runs such a crashed `odin build`,
`check` or `test` once more, prints a warning in that check's log and lists the
crash in `compiler-crashes.log` beside the suite report. Ordinary compile errors
are never retried.

Enter `nix develop` and run the [component core](testing.md) for the behavior you
changed. For example:

```sh
nix develop --command bash tests/run_core.sh kit
nix develop --command bash tests/run_core.sh replay --unit
```

The [CI review](ci-review.md) explains which failures warranted framework fixes
and which came from brittle fixtures. The full acceptance suite remains explicit:

```sh
nix develop --command bash tests/run_all.sh
```

Browser tests require their browser setup. Native Box3D tests require a coherent
backend built from the current inputs; use the corresponding fixture README.
Some test directories retain historical names containing `spike`; the suite still
uses those as regression coverage.

## Documentation

The site uses VitePress and an explicit sidebar for each layer. Guides stay in
Markdown; built HTML, caches, and dependency directories are ignored. GitHub
Pages builds and publishes the site from source.

```sh
cd docs
npm ci
npm run check
npm run build
npm run dev
```

Open `http://localhost:5173/odin_godot/` for live preview. `npm run preview` serves
the production build. Follow [Writing documentation](writing-docs.md) for page
types, working examples, code verification, and link rules.

## Architecture and releases

- [Core and scripts boundary](native-boundary.md): compatibility, callbacks, and ownership.
- [SDK architecture](architecture.md): build, load, reload, and export responsibilities.
- [Documentation maintenance](documentation.md): publication, link checks, and adding tutorials.
- [Publishing the addon](../publishing.md): release-branch and Asset Library procedure.

Detailed physics contracts and raw validation records remain beside their source
and tests. They are engineering material rather than a game developer's learning
path. Keep obsolete proposals and progress journals in Git history.

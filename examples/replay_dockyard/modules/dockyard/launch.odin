package dockyard_duo

// The prefixes of Dockyard's launch settings: those it shares with the other
// Box3D samples (BOX3D_SAMPLE_ROLE, _PORT, _TICKS and _SCRIPTED) and its own
// (DOCKYARD_LATENCY and the rest). Each is read from the environment variable,
// else --name on the command line, else ?name= in the page URL (see
// godot:launch).
SAMPLE_ENV :: "BOX3D_SAMPLE"
DOCK_ENV :: "DOCKYARD"

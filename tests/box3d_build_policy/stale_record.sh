#!/usr/bin/env bash
# A project whose scripts do not import godot:box3d, carrying the backend an earlier
# Box3D build left behind, builds and loads as an ordinary project.
exec bash "$(dirname "$0")/run.sh" stale

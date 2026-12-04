#!/usr/bin/env bash
# A Box3D project whose script library links a dynamic library the Box3D host refuses
# fails at build time, and the build agrees with the host's admission rule.
exec bash "$(dirname "$0")/run.sh" refusal

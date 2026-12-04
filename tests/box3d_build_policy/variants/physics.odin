package box3d_policy_probe

import b "godot:box3d"

// Calling one backend procedure makes the script library a Box3D consumer.
@(gd_method)
probe_backend_fingerprint :: proc(self: ^Probe) -> bool {
    return b.build_fingerprint() != 0
}

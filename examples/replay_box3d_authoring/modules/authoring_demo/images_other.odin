#+build !darwin
#+build !linux
package replay_authoring_demo

// Counting the loaded Box3D native libraries needs the process's image list,
// which only the darwin and linux files can read. Elsewhere the count is
// unknown, reported as -1, which the startup check treats as a failure.
native_image_count :: proc() -> int {
    return -1
}

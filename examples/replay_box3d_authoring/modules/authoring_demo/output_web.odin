#+build freestanding
package replay_authoring_demo

// A web build has no file system to write evidence files to, so a run that
// asks for them is told that nothing could be written.
evidence_write :: proc(path: string, bytes: []byte) -> bool {
    return false
}

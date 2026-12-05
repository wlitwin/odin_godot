package replay_assets_wasm
import assets "godot:replay/assets"

check :: proc() {
    c: assets.Cache
    assets.cache_init(&c)
    defer assets.cache_destroy(&c)
    bytes := [2]u8{1, 2}
    ref, _ := assets.cache_put(&c, bytes[:])
    assets.cache_pin(&c, ref)
    root := [1]u8{3}
    refs := [1]assets.Ref{ref}
    bundle, _ := assets.bundle_encode(root[:], refs[:], &c, {epoch = 1, content = 7})
    defer delete(bundle)
    replaced, _ := assets.bundle_replace_root(bundle, bytes[:], 7)
    defer delete(replaced)
    assets.cache_read(&c, ref, bytes[:])
    assets.cache_unpin(&c, ref)
    assets.cache_discard(&c, ref)
}

package admission_test

import "core:testing"
import c "godot:core"

// Synthetic, non-executable metadata for the supported PE32+ subset.
put_le :: proc(a: []u8, at: int, value: u32, width := 4) {
    for j in 0 ..< width {
        a[at + j] = u8(value >> uint(8 * j))
    }
}

@(test)
windows_shared_image :: proc(t: ^testing.T) {
    buf: [1024]u8
    data := buf[:]
    copy(data, transmute([]u8)string("MZ"))
    put_le(data, 60, 64)
    put_le(data, 64, 0x4550)
    put_le(data, 68, 0x8664, 2)
    put_le(data, 70, 1, 2)
    put_le(data, 84, 240, 2)
    put_le(data, 86, 0x2000, 2)
    opt :: 88
    put_le(data, opt, 0x20b, 2)
    put_le(data, opt + 108, 16)
    put_le(data, opt + 120, 4096)
    put_le(data, opt + 124, 40)
    // One section maps the import directory at RVA 4096 into offset 512.
    put_le(data, opt + 240 + 12, 4096)
    put_le(data, opt + 240 + 16, 512)
    put_le(data, opt + 240 + 20, 512)
    put_le(data, 512, 4160)
    put_le(data, 524, 4192)
    put_le(data, 528, 4160)
    put_le(data, 576, 4224)
    copy(data[608:], transmute([]u8)string("ogb3.dll"))
    copy(data[642:], transmute([]u8)string("ogb3_world_create"))
    probe := c.box3d_binary_admit(data, .X86_64)
    testing.expect(t, probe.error == .None && probe.canonical_native && probe.native_imports == 1)
    testing.expect(t, c.box3d_binary_admit(data, .ARM64).error == .Wrong_Architecture)
    testing.expect(t, c.box3d_binary_admit(data[:641], .X86_64).error == .Malformed)
    data[608] = 'x'
    testing.expect(t, c.box3d_binary_admit(data, .X86_64).error == .Noncanonical_Native)
    data[608] = 'o'
    put_le(data, opt + 112 + 13 * 8, 4096)
    testing.expect(t, c.box3d_binary_admit(data, .X86_64).error == .Unsupported)
}

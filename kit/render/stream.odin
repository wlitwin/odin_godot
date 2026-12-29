// Retained CPU rows for a dense 3D instance batch. No renderer, allocator
// globals or simulation clock. A stream has one producer and one consumer.
package kit_render

Vec3 :: [3]f32
Row :: [16]f32 // three affine rows (translation in 3,7,11), then linear RGBA

Stream :: struct {
    rows: [dynamic]Row,
    used, published: int,
    dirty: bool,
}

destroy :: proc(s: ^Stream) {
    delete(s.rows)
    s^ = {}
}

// Refill the visible prefix in draw order. Keep storage and previously
// submitted rows across empty frames. Mark clean only after publication.
begin :: proc(s: ^Stream) {
    s.used = 0
}

push :: proc(s: ^Stream, row: Row) {
    if s.used == len(s.rows) {
        append(&s.rows, row)
        s.dirty = true
    } else if s.rows[s.used] != row {
        s.rows[s.used] = row
        s.dirty = true
    }
    s.used += 1
}

submitted :: proc(s: ^Stream) {
    s.published, s.dirty = s.used, false
}

// The hidden tail repeats valid transforms to keep automatic MultiMesh
// bounds local. A growth after shrink must upload again, since padding
// overwrote the previously hidden rows.
needs_upload :: #force_inline proc(s: ^Stream) -> bool {
    return s.used > 0 && (s.dirty || s.used > s.published)
}

pack :: proc(s: ^Stream, dst: []f32, stride: int) -> bool {
    if (stride != 12 && stride != 16) || len(dst) % stride != 0 || s.used > len(dst)/stride {return false}
    if s.used == 0 {return true}
    n := s.used * stride
    if stride == 16 {
        copy(dst[:n], ([^]f32)(raw_data(s.rows))[:n])
    } else {
        for &row, i in s.rows[:s.used] {copy(dst[i*12:][:12], row[:12])}
    }
    for n < len(dst) {
        n += copy(dst[n:], dst[:min(n,len(dst)-n)])
    }
    return true
}

// Planes face outwards and are relative to eye. Pass a conservative
// margin for movement since the last query, mesh extents and wind.
View :: struct {
    eye, forward: Vec3,
    sides: [4]Vec3,
    reach, margin: f32,
    focal_pixels, detail_pixels: f32,
}

Detail :: enum { Hidden, Full, Reduced }

dot :: #force_inline proc(a, b: Vec3) -> f32 {
    return a.x*b.x + a.y*b.y + a.z*b.z
}

classify :: proc(view: ^View, p: Vec3, radius: f32) -> Detail {
    offset := p - view.eye
    if view.reach > 0 && dot(offset, offset) > view.reach * view.reach {return .Hidden}
    for normal in view.sides {
        if dot(offset, normal) > radius + view.margin {return .Hidden}
    }
    // Depth along the optical axis keeps near objects at the corners
    // detailed. Non-perspective and unknown projections stay full size.
    if view.focal_pixels > 0 && view.detail_pixels > 0 && radius > 0 {
        depth := dot(offset, view.forward) - radius
        if depth * view.detail_pixels > radius * view.focal_pixels {return .Reduced}
    }
    return .Full
}

partition :: proc(view: ^View, rows: []Row, radius: f32, full, reduced: ^Stream) {
    begin(full)
    begin(reduced)
    for &row in rows {
        switch classify(view, {row[3],row[7],row[11]}, radius) {
        case .Full: push(full, row)
        case .Reduced: push(reduced, row)
        case .Hidden:
        }
    }
}

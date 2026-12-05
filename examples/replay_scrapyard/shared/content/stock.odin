package scrapyard_content

import schema "godot:replay/schema"
import definitions "godot:replay/definitions"

// Committed output of the same typed Godot bake used by interactive content_load.
// Loading is a cold-path operation; the returned catalog is an independent value.
stock :: proc() -> Catalog {
    codec: schema.Schema
    report := schema.init(&codec, Catalog)
    defer schema.destroy(&codec)

    if report.error != .None {
        panic("invalid stock schema")
    }

    value: Catalog
    _, report = schema.unpack(
        &codec,
        &value,
        #load("stock.rpldef", []u8),
        {kind = definitions.ARTIFACT_KIND, epoch = 1, content = SEMANTIC},
    )

    if report.error != .None || !valid(value) {
        panic("invalid baked stock catalog; run tools/stock.py --check")
    }

    return value
}

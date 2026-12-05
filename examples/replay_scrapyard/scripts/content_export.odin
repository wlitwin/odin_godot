//gd:extends Node
//gd:class ScrapContentExport
package replay_scrapyard

import "core:fmt"
import gd "godot:godot"
import "godot:launch"
import definitions "godot:replay/definitions"
import content "../shared/content"
import "defs"
import rgd "godot:replay/godot"
import storagegd "godot:replay/godot/storage"

// Runs the exact extractor used by interactive play, including nested Resources.
ScrapContentExport :: struct {
    owner: gd.Node,
}

scrap_content_export_ready :: proc(self: ^ScrapContentExport) {
    gd.print(
        fmt.tprintf(
            "RSY_BAKE_CODE guard=%d catalog=%d",
            u32(#load_hash("odin_godot_guard.gen.odin", "crc32")),
            u32(#load_hash("../shared/content/content.odin", "crc32")),
        ),
    )
    code := gd.Int(1)
    defer gd.scene_tree_quit(gd.get_tree(self.owner), code)
    store: definitions.Store(content.Catalog)
    report := definitions.init(&store, 1)
    defer definitions.destroy(&store)

    if report.error != .None {
        content_report(&report)
        return
    }

    ref: definitions.Ref
    ref, report = rgd.bake(&store, u8(0), content.SEMANTIC, content_extract)

    if report.error == .None && launch.setting(SCRAP_ENV, "authoring_ability") != "" {
        catalog, _ := definitions.get(&store, ref)
        candidate, ok := authoring_ability_catalog(catalog, launch.setting(SCRAP_ENV, "authoring_ability"))

        if !ok {
            return
        }

        resource := gd.load(launch.setting(SCRAP_ENV, "authoring_ability"))
        defer gd.release_ref(resource)
        ctx: rgd.Bake_Context
        id, _ := defs.bake_ability(resource, &ctx, "$selection")

        if ctx.report.error != .None {
            return
        }

        gd.print(fmt.tprintf("RSY_AUTHORING_SELECTED id=%d", id))
        definitions.remove(&store, ref)
        ref, report = definitions.publish(&store, candidate, content.SEMANTIC)
    }

    if report.error != .None {
        content_report(&report)
        return
    }

    bytes: []u8
    bytes, report = definitions.artifact_export(&store, ref, u64(launch.setting_int(SCRAP_ENV, "bake_source", 0)))

    if report.error != .None {
        content_report(&report)
        return
    }

    defer delete(bytes)

    if storagegd.storage_write(
           launch.setting(SCRAP_ENV, "bake_output", "user://catalog.rpldef"),
           bytes,
           1024 * 1024,
       ) !=
       .None {
        gd.print("RSY_BAKE_WRITE_FAILED")
        return
    }

    gd.print(
        fmt.tprintf(
            "RSY_BAKE_OK semantic=%d schema=%d content=%d bytes=%d",
            ref.semantic,
            ref.schema,
            ref.content,
            len(bytes),
        ),
    )
    code = 0
}

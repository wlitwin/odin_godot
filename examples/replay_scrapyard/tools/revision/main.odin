package main

import "core:fmt"
import "core:os"
import evolution "godot:replay/evolution"
import definitions "godot:replay/definitions"
import game "../../shared/game"
import content "../../shared/content"

main :: proc() {
    if len(os.args) != 2 {
        fmt.eprintln("usage: revision OUTPUT_DIRECTORY (must already exist)")
        os.exit(1)
    }

    directory := os.args[1]

    names := [4]string{"Catalog", "World", "Control", "Action"}
    stems := [4]string{"catalog", "world", "control", "action"}

    for t, i in ([4]typeid{content.Catalog, game.World, game.Control, game.Action}) {
        source, report := evolution.freeze(t, "scrapyard_current_contract", names[i])

        if report.error != .None {
            fail(report)
        }

        defer delete(source)
        manifest, result := evolution.contract(t, i == 0 ? content.SEMANTIC : game.CONTENT)

        if result.error != .None {
            fail(result)
        }

        defer delete(manifest)

        if os.write_entire_file(fmt.tprintf("%s/%s.odin", directory, stems[i]), transmute([]u8)source) != nil ||
           os.write_entire_file(fmt.tprintf("%s/%s.json", directory, stems[i]), manifest) != nil {
            panic("write current contract")
        }
    }

    fmt.println("SCRAPYARD_REVISIONS_OK")
}

fail :: proc(report: definitions.Report) {
    report := report
    fmt.eprintln(definitions.report_path(&report), definitions.report_message(&report))
    os.exit(1)
}

package scriptgen

import "core:fmt"
import "core:strings"

parse_interaction :: proc(config: string, loc: Loc) -> Interaction_Info {
    info := Interaction_Info {
        declared = true,
    }

    for raw in strings.split(config, ",", context.temp_allocator) {
        item := strings.trim_space(raw)

        if item == "advance" && !info.advance {
            info.advance = true
            continue
        }

        sep := strings.index_byte(item, '=')

        if sep < 1 {
            error_at(loc, "invalid gd_interaction option %q", item)
            continue
        }

        key, value := item[:sep], item[sep + 1:]
        valid := len(value) > 0 && !(value[0] >= '0' && value[0] <= '9')

        for i in 0 ..< len(value) {
            valid &= is_ident_byte(value[i])
        }

        if valid && key == "revision" && info.revision == "" {
            info.revision = value
        } else if valid && key == "origin" && info.origin == "" {
            info.origin = value
        } else {
            error_at(
                loc,
                "gd_interaction: invalid or repeated option %q; use revision=field, advance, origin=sampler",
                item,
            )
        }
    }

    if info.advance && info.revision == "" || info.revision == "" && info.origin == "" {
        error_at(loc, "gd_interaction requires revision or origin; advance requires revision")
    }

    return info
}

validate_interaction :: proc(s: ^Script, c: ^Command_Info) {
    info := c.interaction

    if len(c.path) != 0 || c.then_proc != "" || c.payload_count != 0 {
        error_at(c.loc, "gd_interaction requires a direct authority decision returning only bool")
    }

    if info.revision == "" {
        return
    }

    for field in s.replicates {
        if len(field.path) == 1 &&
           field.field == info.revision &&
           field.type_text == "u32" &&
           !field.owner &&
           !field.predict &&
           field.codec == "" &&
           field.wire == "" {
            return
        }
    }

    error_at(
        c.loc,
        "gd_interaction revision %q must be a reliable, uncompressed replicated u32 on %s",
        info.revision,
        s.struct_name,
    )
}

emit_interaction_decision :: proc(b: ^strings.Builder, c: Command_Info, qual, recv: string) {
    info := c.interaction
    at := info.authored_args

    if c.then_proc != "" {
        error_at(c.loc, "gd_interaction cannot attach a separate consequence")
    }

    if info.revision != "" {
        fmt.sbprintf(b, "\tif self.%s != _a%d {{return false}}\n", info.revision, at)

        if info.advance {
            fmt.sbprintf(b, "\tif self.%s == max(u32) {{return false}}\n", info.revision)
        }

        at += 1
    }

    if info.origin != "" {
        fmt.sbprintf(b, "\torigin := [3]f32{{_a%d, _a%d, _a%d}}\n", at, at + 1, at + 2)
        strings.write_string(b, "\tif !knet.interaction_origin_valid(origin) {return false}\n")
    }

    fmt.sbprintf(b, "\t_ok := %s%s(%s, game", qual, command_call_name(c), recv)

    if c.wants_by {
        strings.write_string(b, ", env.by")
    }

    if info.origin != "" {
        strings.write_string(b, ", origin")
    }

    for i in 0 ..< info.authored_args {
        fmt.sbprintf(b, ", _a%d", i)
    }

    strings.write_string(b, ")\n")

    if info.advance {
        fmt.sbprintf(b, "\tif _ok {{self.%s = _a%d + 1}}\n", info.revision, info.authored_args)
    }

    strings.write_string(b, "\treturn _ok\n}\n\n")
}

emit_interaction_helpers :: proc(b: ^strings.Builder, c: Command_Info, wrapper, cls, upper: string) {
    info := c.interaction
    action := fmt.tprintf("%s_CMD_%s", upper, strings.to_upper(c.name))
    fmt.sbprintf(
        b,
        "%s_capture :: proc(b: ^kboot.Boot, self: ^%s) -> (sample: knet.Interaction_Sample, ok: bool) {{\n",
        wrapper,
        cls,
    )
    fmt.sbprintf(b, "\tsample.target, sample.command, sample.by = self.net_id, %s, b.ses.ctx.me\n", action)

    if info.revision != "" {
        fmt.sbprintf(b, "\tsample.revision = self.%s\n", info.revision)
    }

    if info.origin != "" {
        fmt.sbprintf(
            b,
            "\tif b.ses.ctx.game_user == nil {{return}}\n\tsample.origin, ok = %s(cast(^%s)b.ses.ctx.game_user, sample.by)\n",
            info.origin,
            c.authority_game,
        )
        strings.write_string(b, "\tif !ok || !knet.interaction_origin_valid(sample.origin) {return {}, false}\n")
    }

    strings.write_string(b, "\treturn sample, true\n}\n\n")
    fmt.sbprintf(
        b,
        "%s_pending :: proc(b: ^kboot.Boot, self: ^%s) -> bool {{return ksess.session_command_pending(b.ses, self.net_id, %s)}}\n\n",
        wrapper,
        cls,
        action,
    )
    fmt.sbprintf(b, "%s_request :: proc(b: ^kboot.Boot, self: ^%s", wrapper, cls)

    for a in c.args[:info.authored_args] {
        fmt.sbprintf(b, ", %s: %s", a.name, a.type_text)
    }

    fmt.sbprintf(
        b,
        ") -> ksess.Action_Receipt {{\n\treturn ksess.session_action_receipt(b.ses, %s_cmd(b, self",
        wrapper,
    )

    for a in c.args[:info.authored_args] {
        fmt.sbprintf(b, ", %s", a.name)
    }

    strings.write_string(b, "))\n}\n\n")
}

emit_interaction_capture_args :: proc(b: ^strings.Builder, c: Command_Info, wrapper, upper: string) {
    fmt.sbprintf(
        b,
        "\t_sample: knet.Interaction_Sample\n\tif captured == nil {{\n\t\t_ok: bool\n\t\t_sample, _ok = %s_capture(b,self)\n\t\tif !_ok {{return knet.action_outcome(.Rejected, .Predicate)}}\n\t}} else {{_sample = captured^}}\n",
        wrapper,
    )
    fmt.sbprintf(
        b,
        "\tif _sample.target != self.net_id || _sample.by != ctx.me || _sample.command != %s_CMD_%s {{return knet.action_outcome(.Rejected, .Stale)}}\n",
        upper,
        strings.to_upper(c.name),
    )

    if c.interaction.revision != "" {
        strings.write_string(b, "\t_use_revision := _sample.revision\n")
    }

    if c.interaction.origin != "" {
        strings.write_string(
            b,
            "\tif !knet.interaction_origin_valid(_sample.origin) {return knet.action_outcome(.Rejected, .Malformed)}\n\t_use_x, _use_y, _use_z := _sample.origin.x, _sample.origin.y, _sample.origin.z\n",
        )
    }
}

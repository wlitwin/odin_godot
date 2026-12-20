package core

// The MinGW desktop exporter emits PE32+ DLLs. Resolve addresses against
// the section's file-backed bytes only, before loading the script image.
@(private)
B3_PE :: struct {
    p: ^B3A,
    sections, count: u64,
}

@(private)
b3a_pe_offset :: proc "contextless" (pe: B3_PE, rva, length: u64) -> u64 {
    p := pe.p

    for i in 0 ..< pe.count {
        at := pe.sections + 40 * i
        start := b3a_num(p, at + 12, 4)
        size := b3a_num(p, at + 16, 4)

        if rva >= start && rva - start < size && length <= size - (rva - start) {
            offset := b3a_num(p, at + 20, 4) + (rva - start)

            if b3a_range(p, offset, length) {
                return offset
            }

            break
        }
    }

    b3a_fail(p, .Malformed, rva)
    return 0
}

@(private)
b3a_pe_name :: proc "contextless" (pe: B3_PE, rva: u64) -> string {
    off := b3a_pe_offset(pe, rva, 1)

    if pe.p.diag.error != .None {
        return ""
    }

    name := b3a_name(pe.p, off, u64(len(pe.p.data)))
    _ = b3a_pe_offset(pe, rva, u64(len(name)) + 1)
    return name
}

@(private)
b3a_dll_name :: proc "contextless" (name, expected: string) -> bool {
    if len(name) != len(expected) {
        return false
    }

    for i in 0 ..< len(name) {
        c := name[i]

        if c >= 'A' && c <= 'Z' {
            c += 'a' - 'A'
        }

        if c != expected[i] {
            return false
        }
    }

    return true
}

@(private)
b3a_pe :: proc "contextless" (p: ^B3A) {
    header := b3a_num(p, 60, 4)

    if header < 64 || b3a_num(p, header, 4) != 0x4550 || b3a_num(p, header + 22, 2) & 0x2000 == 0 {
        b3a_fail(p, .Malformed, header)
        return
    }

    if p.arch != .X86_64 || b3a_num(p, header + 4, 2) != 0x8664 {
        b3a_fail(p, .Wrong_Architecture, header + 4)
        return
    }

    opt := header + 24
    size := b3a_num(p, header + 20, 2)
    pe := B3_PE{p, opt + size, b3a_num(p, header + 6, 2)}

    if pe.count == 0 ||
       pe.count > 96 ||
       size < 240 ||
       !b3a_range(p, pe.sections, pe.count * 40) ||
       b3a_num(p, opt, 2) != 0x20b ||
       b3a_num(p, opt + 108, 4) != 16 {
        b3a_fail(p, .Malformed, opt)
        return
    }

    // Only normal imports are part of the SDK contract. Reject bound
    // and delay-load tables and a managed runtime descriptor.
    dirs := opt + 112

    for i in ([3]u64{11, 13, 14}) {
        if b3a_num(p, dirs + i * 8, 8) != 0 {
            b3a_fail(p, .Unsupported, dirs + i * 8)
            return
        }
    }

    exports := b3a_num(p, dirs, 4)

    if exports != 0 {
        at := b3a_pe_offset(pe, exports, 40)
        count := b3a_num(p, at + 24, 4)

        if count > 65536 {
            b3a_fail(p, .Too_Large, at)
            return
        }

        table := b3a_pe_offset(pe, b3a_num(p, at + 32, 4), count * 4)

        for i in 0 ..< count {
            if p.diag.error != .None {
                return
            }

            name := b3a_pe_name(pe, b3a_num(p, table + i * 4, 4))
            p.diag.symbols += 1

            if b3a_native(name) {
                b3a_fail(p, .Defined_Native, table + i * 4)
                return
            }
        }
    }

    imports := b3a_num(p, dirs + 8, 4)
    bytes := b3a_num(p, dirs + 12, 4)

    if imports == 0 && bytes == 0 {
        return
    }

    for i := u64(0); i < 256 && (i + 1) * 20 <= bytes; i += 1 {
        at := b3a_pe_offset(pe, imports + 20 * i, 20)

        if p.diag.error != .None {
            return
        }

        lookup := b3a_num(p, at, 4)
        name_rva := b3a_num(p, at + 12, 4)
        table := b3a_num(p, at + 16, 4)

        if name_rva == 0 && lookup == 0 && table == 0 {
            return
        }

        name := b3a_pe_name(pe, name_rva)
        native := b3a_dll_name(name, "ogb3.dll")

        if native && p.diag.canonical_native ||
           !native &&
               !b3a_dll_name(name, "kernel32.dll") &&
               !b3a_dll_name(name, "msvcrt.dll") &&
               !b3a_dll_name(name, "bcrypt.dll") &&
               !b3a_dll_name(name, "dbghelp.dll") {
            b3a_fail(p, .Noncanonical_Native, at)
            return
        }

        p.diag.canonical_native = p.diag.canonical_native || native
        p.diag.dependencies += 1

        if lookup == 0 {
            lookup = table
        }

        for j := u64(0);; j += 1 {
            thunk := b3a_pe_offset(pe, lookup + 8 * j, 8)
            _ = b3a_pe_offset(pe, table + 8 * j, 8)

            if p.diag.error != .None {
                return
            }

            value := b3a_num(p, thunk, 8)

            if value == 0 {
                break
            }

            if value > 0xffffffff || p.diag.symbols >= 131072 {
                b3a_fail(p, .Unsupported, thunk)
                return
            }

            symbol := b3a_pe_name(pe, value + 2)

            if len(symbol) == 0 || b3a_native(symbol) != native {
                b3a_fail(p, .Noncanonical_Native, thunk)
                return
            }

            p.diag.symbols += 1

            if native {
                p.diag.native_imports += 1
            }
        }
    }

    b3a_fail(p, .Malformed, imports)
}

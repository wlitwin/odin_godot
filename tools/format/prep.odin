// Helper for tools/format/format.sh (see there for the whole pipeline).
//
//   prep split  LIST   rewrite each file named in LIST (one path per line) in place so every
//                      statement starts its own line: non-empty one-line blocks are opened,
//                      `do` bodies become braced blocks, `;`-joined statements are split, and
//                      block constructs (if/for/switch/when/blocks, procedure and type
//                      declarations) get a blank line between them and their neighbours.
//                      Blank lines between an attribute and its declaration are removed.
//                      Only line breaks change (plus `do` -> `{ }`); odinfmt reindents after.
//                      odinfmt cannot do this itself: it keeps single-line blocks as written.
//   prep tidy   LIST   rewrite each file in place after odinfmt, changing only spaces, line
//                      indentation and line-continuation backslashes:
//                      - alignment is capped: consecutive fields align in runs, and a field
//                        that would give some field of its run more than MAX_ALIGN_PADDING
//                        spaces of padding starts a new run (struct fields, field values in
//                        compound literals, enum values, both columns of bit_field fields);
//                      - a multi-line return is `return (` ... `)`, without the `\` that
//                        odinfmt writes before the closing parenthesis;
//                      - the arguments of a call broken after `(` sit one level deeper than
//                        the line holding the `(`.
//                      odinfmt recomputes all of this from the syntax tree on every run, so
//                      tidying its fresh output keeps the pipeline idempotent.
//   prep verify LIST   each line of LIST is `ORIGINAL<TAB>FORMATTED`. A pair passes when both
//                      parse and have the same tokens, comments and AST shape, ignoring only
//                      what formatting legitimately changes: semicolons, `do`, braces and
//                      grouping and attribute parentheses (the AST shape still pins block
//                      structure and precedence), trailing commas, and the `_:` odinfmt gives
//                      unnamed parameters (`proc(u32)` and `proc(_: u32)` are the same type).
//                      Whitespace and line-continuation backslashes are not tokens.
//
// Each prints one `PATH<TAB>REASON` line per file it rejects and exits 1 if there was any.
package odinfmt_prep

import "core:encoding/json"
import "core:fmt"
import "core:odin/ast"
import "core:odin/parser"
import "core:odin/tokenizer"
import "core:os"
import "core:reflect"
import "core:slice"
import "core:strings"
import "core:unicode/utf8"

main :: proc() {
    if len(os.args) != 3 || (os.args[1] != "split" && os.args[1] != "tidy" && os.args[1] != "verify") {
        fmt.eprintln("usage: prep split LIST | prep tidy LIST | prep verify LIST")
        os.exit(2)
    }

    list, err := os.read_entire_file_from_path(os.args[2], context.allocator)

    if err != nil {
        fmt.eprintfln("prep: cannot read %s: %v", os.args[2], err)
        os.exit(2)
    }

    failed := 0

    for line in strings.split_lines(string(list)) {
        if line == "" {
            continue
        }

        reason: string
        path := line

        if os.args[1] == "split" {
            reason = split_file(line)
        } else if os.args[1] == "tidy" {
            reason = tidy_file(line)
        } else {
            orig, _, formatted := strings.partition(line, "\t")
            path = orig
            reason = verify_pair(orig, formatted)
        }

        if reason != "" {
            fmt.printfln("%s\t%s", path, reason)
            failed += 1
        }

        free_all(context.temp_allocator)
    }

    os.exit(failed > 0 ? 1 : 0)
}

// ---------------------------------------------------------------------------
// split
// ---------------------------------------------------------------------------

Edit :: struct {
    offset: int, // byte offset in the original source
    remove: int, // bytes replaced at offset
    text:   string,
    seq:    int, // insertion order breaks ties at one offset
}

Splitter :: struct {
    src:   string,
    edits: [dynamic]Edit,
}

split_file :: proc(path: string) -> string {
    context.allocator = context.temp_allocator
    data, err := os.read_entire_file_from_path(path, context.allocator)

    if err != nil {
        return fmt.tprintf("cannot read: %v", err)
    }

    file, ok := parse(path, string(data))

    if !ok {
        return "does not parse"
    }

    s := Splitter {
        src = file.src,
    }
    split_list(&s, file.decls[:])
    v := ast.Visitor {
        visit = split_visit,
        data  = &s,
    }

    for decl in file.decls {
        ast.walk(&v, decl)
    }

    if len(s.edits) == 0 {
        return ""
    }

    out, applied := apply(s.src, s.edits[:])

    if !applied {
        return "overlapping edits"
    }

    if werr := os.write_entire_file(path, out); werr != nil {
        return fmt.tprintf("cannot write: %v", werr)
    }

    return ""
}

split_visit :: proc(v: ^ast.Visitor, node: ^ast.Node) -> ^ast.Visitor {
    if node == nil {
        return nil
    }

    s := (^Splitter)(v.data)

    #partial switch n in node.derived {
    case ^ast.Block_Stmt:
        split_block(s, n)
    case ^ast.Case_Clause:
        if len(n.body) > 0 {
            if n.body[0].pos.line == n.terminator.pos.line {
                add(s, n.terminator.pos.offset + len(n.terminator.text), 0, "\n")
            }

            split_list(s, n.body)
        }
    case ^ast.Value_Decl:
        attach_attributes(s, n.attributes[:], n.pos)
    case ^ast.Foreign_Block_Decl:
        attach_attributes(s, n.attributes[:], n.pos)
    case ^ast.Foreign_Import_Decl:
        attach_attributes(s, n.attributes[:], n.pos)
    case ^ast.Import_Decl:
        attach_attributes(s, n.attributes[:], n.pos)
    }

    return v
}

// An attribute belongs to the declaration below it: blank lines after each attribute, up
// to the next attribute or the declaration, are removed. Comments in between stay.
attach_attributes :: proc(s: ^Splitter, attributes: []^ast.Attribute, decl: tokenizer.Pos) {
    if len(attributes) == 0 {
        return
    }

    // The parser records nested attributes innermost first.
    sorted := slice.clone(attributes, context.temp_allocator)
    slice.sort_by(sorted, proc(a, b: ^ast.Attribute) -> bool {
        return a.pos.offset < b.pos.offset
    })

    for a, i in sorted {
        to := i + 1 < len(sorted) ? sorted[i + 1].pos.offset : decl.offset
        line := strings.index_byte(s.src[a.end.offset:to], '\n')

        if line < 0 {
            continue
        }

        // Each line that starts after a newline in the gap and holds only whitespace.
        start := a.end.offset + line + 1

        for start < to {
            eol := strings.index_byte(s.src[start:to], '\n')

            if eol < 0 {
                break
            }

            if strings.trim_space(s.src[start:start + eol]) == "" {
                add(s, start, eol + 1, "")
            }

            start += eol + 1
        }
    }
}

split_block :: proc(s: ^Splitter, b: ^ast.Block_Stmt) {
    if len(b.stmts) == 0 {
        return
    }

    if b.uses_do {
        // The parser keeps no position for `do` itself: the block opens at its one statement.
        at := find_do(s.src, b.open.offset)

        if at < 0 {
            return // a comment between `do` and its statement: leave it as written
        }

        same_line := strings.index_byte(s.src[at:b.open.offset], '\n') < 0
        add(s, at, len("do"), same_line ? "{\n" : "{")
        add(s, b.close.offset, 0, "\n}")
        return
    }

    open, close := b.open, b.close

    if open.line == 0 {
        // Switch bodies record only their extent: `{` through just past `}`.
        open, close = b.pos, b.end
        close.offset -= 1
    }

    if s.src[open.offset] != '{' || s.src[close.offset] != '}' {
        return // positions the parser left in an unexpected place: leave the block as written
    }

    if b.stmts[0].pos.line == open.line {
        add(s, open.offset + 1, 0, "\n")
    }

    split_list(s, b.stmts)

    if b.stmts[len(b.stmts) - 1].end.line == close.line {
        add(s, close.offset, 0, "\n")
    }
}

// Statements that share a line are broken right after the earlier one (and its `;`), so
// prefixes on the later one (labels, `#partial`, …) stay put. A block construct is also set
// off from its neighbours by a blank line, placed after the earlier statement's line so the
// later one keeps its comments and attributes.
split_list :: proc(s: ^Splitter, stmts: []^ast.Stmt) {
    for i in 1 ..< len(stmts) {
        prev, next := stmts[i - 1], stmts[i]
        blank := is_construct(prev) || is_construct(next)

        if prev.end.line == next.pos.line {
            at := prev.end.offset

            for at < len(s.src) && (s.src[at] == ' ' || s.src[at] == '\t') {
                at += 1
            }

            if at < len(s.src) && s.src[at] == ';' {
                at += 1
            }

            add(s, at, 0, blank ? "\n\n" : "\n")
            continue
        }

        if !blank {
            continue
        }

        eol := strings.index_byte(s.src[prev.end.offset:], '\n')

        if eol < 0 {
            continue
        }

        eol += prev.end.offset

        if !has_blank_line(s.src, eol, lead_offset(next)) {
            // After the newline, not at prev's end: a `do` body's closing `}` goes there.
            add(s, eol + 1, 0, "\n")
        }
    }
}

// Where a statement begins, counting the attributes above a declaration: the blank line
// that sets a construct off goes above them, and attach_attributes removes any below.
lead_offset :: proc(stmt: ^ast.Stmt) -> int {
    attributes: []^ast.Attribute

    #partial switch n in stmt.derived {
    case ^ast.Value_Decl:
        attributes = n.attributes[:]
    case ^ast.Foreign_Block_Decl:
        attributes = n.attributes[:]
    case ^ast.Foreign_Import_Decl:
        attributes = n.attributes[:]
    case ^ast.Import_Decl:
        attributes = n.attributes[:]
    }

    offset := stmt.pos.offset

    for a in attributes {
        offset = min(offset, a.pos.offset)
    }

    return offset
}

// Block statements, and declarations of procedures and multi-line types.
is_construct :: proc(stmt: ^ast.Stmt) -> bool {
    #partial switch n in stmt.derived {
    case ^ast.If_Stmt, ^ast.When_Stmt, ^ast.For_Stmt, ^ast.Range_Stmt, ^ast.Inline_Range_Stmt:
        return true
    case ^ast.Switch_Stmt, ^ast.Type_Switch_Stmt, ^ast.Block_Stmt, ^ast.Foreign_Block_Decl:
        return true
    case ^ast.Defer_Stmt:
        return n.stmt != nil && is_construct(n.stmt)
    case ^ast.Value_Decl:
        for value in n.values {
            if is_construct_value(value) {
                return true
            }
        }
    }

    return false
}

is_construct_value :: proc(expr: ^ast.Expr) -> bool {
    #partial switch v in expr.derived {
    case ^ast.Proc_Lit:
        return v.body != nil
    case ^ast.Distinct_Type:
        return is_construct_value(v.type)
    case ^ast.Struct_Type, ^ast.Union_Type, ^ast.Enum_Type, ^ast.Bit_Field_Type:
        return true
    }

    return false
}

// Whether a whitespace-only line sits between the newline at `eol` and offset `to`.
has_blank_line :: proc(src: string, eol, to: int) -> bool {
    start := eol + 1

    for i in eol + 1 ..< to {
        if src[i] == '\n' {
            if strings.trim_space(src[start:i]) == "" {
                return true
            }

            start = i + 1
        }
    }

    return false
}

find_do :: proc(src: string, body: int) -> int {
    i := body

    for i > 0 && strings.is_space(rune(src[i - 1])) {
        i -= 1
    }

    if i < 2 || src[i - 2:i] != "do" {
        return -1
    }

    if i > 2 && is_ident_byte(src[i - 3]) {
        return -1
    }

    return i - 2
}

is_ident_byte :: proc(c: byte) -> bool {
    return c == '_' || c >= 0x80 || (c >= '0' && c <= '9') || (c | 0x20 >= 'a' && c | 0x20 <= 'z')
}

add :: proc(s: ^Splitter, offset, remove: int, text: string) {
    append(&s.edits, Edit{offset = offset, remove = remove, text = text, seq = len(s.edits)})
}

apply :: proc(src: string, edits: []Edit) -> (string, bool) {
    slice.sort_by(edits, proc(a, b: Edit) -> bool {
        return a.offset != b.offset ? a.offset < b.offset : a.seq < b.seq
    })
    out := strings.builder_make()
    at := 0

    for e in edits {
        if e.offset < at {
            return "", false
        }

        strings.write_string(&out, src[at:e.offset])
        strings.write_string(&out, e.text)
        at = e.offset + e.remove
    }

    strings.write_string(&out, src[at:])
    return strings.to_string(out), true
}

// ---------------------------------------------------------------------------
// tidy
// ---------------------------------------------------------------------------

// The most spaces alignment may put between a name and what follows it. odinfmt aligns
// a whole list to its longest name; above this, the list is aligned in runs instead.
MAX_ALIGN_PADDING :: 12

Tidier :: struct {
    src:      string,
    indent:   string, // one indentation level, as odinfmt.json sets it
    edits:    [dynamic]Edit,
    calls:    [dynamic]^ast.Call_Expr, // calls broken after `(`
    frozen:   [dynamic][2]int, // line ranges between `odinfmt: disable` and `enable`
    verbatim: [dynamic]bool, // per line: starts inside a multi-line string or comment
}

Aligned :: struct {
    width: int, // columns before the padding, from the start of the line
    pad:   int, // spaces odinfmt put there
    at:    int, // offset of the padding
}

tidy_file :: proc(path: string) -> string {
    context.allocator = context.temp_allocator
    data, err := os.read_entire_file_from_path(path, context.allocator)

    if err != nil {
        return fmt.tprintf("cannot read: %v", err)
    }

    src := string(data)
    indent := indent_unit(path)

    // A fix can move lines that another fix measured (an outer call's arguments hold an
    // inner call), so each round reparses and the fixes repeat until nothing changes.
    for _ in 0 ..< 16 {
        file, ok := parse(path, src)

        if !ok {
            return "formatted copy does not parse"
        }

        t := Tidier {
            src    = src,
            indent = indent,
        }
        scan_lines(&t, file, path)
        v := ast.Visitor {
            visit = tidy_visit,
            data  = &t,
        }

        for decl in file.decls {
            ast.walk(&v, decl)
        }

        indent_calls(&t)

        if len(t.edits) == 0 {
            if src != string(data) {
                if werr := os.write_entire_file(path, src); werr != nil {
                    return fmt.tprintf("cannot write: %v", werr)
                }
            }

            return ""
        }

        out, applied := apply(src, t.edits[:])

        if !applied {
            return "overlapping edits"
        }

        src = out
    }

    return "tidy does not settle"
}

tidy_visit :: proc(v: ^ast.Visitor, node: ^ast.Node) -> ^ast.Visitor {
    if node == nil {
        return nil
    }

    t := (^Tidier)(v.data)

    #partial switch n in node.derived {
    case ^ast.Struct_Type:
        if n.fields != nil {
            fields: [dynamic]Aligned

            for f in n.fields.list {
                if len(f.names) > 0 && f.type != nil {
                    append_aligned(t, &fields, f.names[len(f.names) - 1].end.offset, ':', f.type.pos.offset)
                }
            }

            cap_alignment(t, fields[:])
        }
    case ^ast.Bit_Field_Type:
        // Two aligned columns, `name: type | size`; the second is measured once the first
        // has settled in an earlier round.
        names, bars: [dynamic]Aligned
        own_lines := true

        for f, i in n.fields {
            append_aligned(t, &names, f.name.end.offset, ':', f.type.pos.offset)
            own_lines &&= i == 0 || f.pos.line != n.fields[i - 1].pos.line
        }

        if !cap_alignment(t, names[:]) && own_lines {
            for f in n.fields {
                bar := f.type.end.offset

                for bar < f.bit_size.pos.offset && t.src[bar] == ' ' {
                    bar += 1
                }

                if t.src[bar] == '|' {
                    append_aligned(t, &bars, f.type.end.offset, 0, bar)
                }
            }

            cap_alignment(t, bars[:], shrink_only = false)
        }
    case ^ast.Comp_Lit:
        align_values(t, n.elems)
    case ^ast.Enum_Type:
        align_values(t, n.fields)
    case ^ast.Return_Stmt:
        plain_return(t, n)
    case ^ast.Call_Expr:
        if len(n.args) > 0 && n.args[0].pos.line > n.open.line {
            append(&t.calls, n)
        }
    }

    return v
}

// `name = value` elements, aligned on the `=`.
align_values :: proc(t: ^Tidier, elems: []^ast.Expr) {
    values: [dynamic]Aligned

    for e in elems {
        if fv, ok := e.derived.(^ast.Field_Value); ok {
            append_aligned(t, &values, fv.field.end.offset, 0, fv.sep.offset)
        }
    }

    cap_alignment(t, values[:])
}

// Records the padding that ends at `to`: after the `sep` byte that follows `from` (or
// right at `from` when sep is 0). Members whose padding is not plain spaces on one line
// are not aligned by odinfmt and are skipped.
append_aligned :: proc(t: ^Tidier, list: ^[dynamic]Aligned, from: int, sep: byte, to: int) {
    at := from

    if sep != 0 {
        for at < to && t.src[at] == ' ' {
            at += 1
        }

        if at >= to || t.src[at] != sep {
            return
        }

        at += 1
    }

    if at >= to || is_frozen(t, at) {
        return
    }

    for i in at ..< to {
        if t.src[i] != ' ' {
            return
        }
    }

    start := line_start(t.src, at)
    append(list, Aligned{width = utf8.rune_count(t.src[start:at]), pad = to - at, at = at})
}

// Consecutive members align in runs: a member starts a new run when joining the current
// one would give some member of the run more than MAX_ALIGN_PADDING spaces. With
// shrink_only, padding never grows, so a list odinfmt left unaligned stays unaligned.
// Returns whether any padding changed.
cap_alignment :: proc(t: ^Tidier, members: []Aligned, shrink_only := true) -> (changed: bool) {
    for first := 0; first < len(members); {
        lo, hi := members[first].width, members[first].width
        last := first + 1

        for last < len(members) {
            w := members[last].width

            if max(hi, w) - min(lo, w) + 1 > MAX_ALIGN_PADDING {
                break
            }

            lo, hi = min(lo, w), max(hi, w)
            last += 1
        }

        for m in members[first:last] {
            pad := hi + 1 - m.width

            if shrink_only {
                pad = min(pad, m.pad)
            }

            if pad != m.pad {
                add_edit(t, m.at, m.pad, strings.repeat(" ", pad, context.temp_allocator))
                changed = true
            }
        }

        first = last
    }

    return
}

// odinfmt breaks a long single-value return as `return(` ... ` \` `)`: the backslash is a
// line continuation, which a parenthesis makes redundant. Write `return (` and drop it.
plain_return :: proc(t: ^Tidier, r: ^ast.Return_Stmt) {
    if len(r.results) != 1 {
        return
    }

    p, ok := r.results[0].derived.(^ast.Paren_Expr)

    if !ok || p.expr.pos.line == p.open.line || is_frozen(t, p.open.offset) {
        return
    }

    if t.src[p.open.offset - 1] != ' ' {
        add_edit(t, p.open.offset, 0, " ")
    }

    at := p.expr.end.offset

    for at < p.close.offset && (t.src[at] == ' ' || t.src[at] == '\t') {
        at += 1
    }

    if at < p.close.offset && t.src[at] == '\\' {
        add_edit(t, p.expr.end.offset, at + 1 - p.expr.end.offset, "")
    }
}

// odinfmt leaves the arguments of some broken calls at the depth of the line holding the
// `(` (a call whose last argument is a compound or procedure literal and that contains a
// comment). Those lines move one level deeper. Calls inside another call that moves wait
// for the next round, when their lines have moved with it.
indent_calls :: proc(t: ^Tidier) {
    slice.sort_by(t.calls[:], proc(a, b: ^ast.Call_Expr) -> bool {
        return a.open.offset < b.open.offset
    })
    moved_until := -1

    for c in t.calls {
        if c.open.offset < moved_until {
            continue
        }

        base := line_indent(t.src, c.open.offset)
        first := t.src[line_start(t.src, c.args[0].pos.offset):c.args[0].pos.offset]

        if strings.trim_space(first) != "" || len(first) >= len(base) + len(t.indent) || is_frozen(t, c.open.offset) {
            continue
        }

        shift := strings.repeat(t.indent[:1], len(base) + len(t.indent) - len(first), context.temp_allocator)
        start := line_start(t.src, c.args[0].pos.offset)
        // The `)` keeps the depth of the line holding the `(` unless an argument ends there.
        last := c.close.line

        if strings.trim_space(t.src[line_start(t.src, c.close.offset):c.close.offset]) == "" {
            last -= 1
        }

        for line := c.args[0].pos.line; line <= last; line += 1 {
            eol := strings.index_byte(t.src[start:], '\n')

            if eol < 0 {
                break
            }

            if strings.trim_space(t.src[start:start + eol]) != "" && !t.verbatim[line] {
                add_edit(t, start, 0, shift)
            }

            start += eol + 1
        }

        moved_until = c.close.offset
    }
}

add_edit :: proc(t: ^Tidier, offset, remove: int, text: string) {
    append(&t.edits, Edit{offset = offset, remove = remove, text = text, seq = len(t.edits)})
}

// Lines that must keep their bytes: those that start inside a multi-line string or block
// comment, and those odinfmt leaves alone between `// odinfmt: disable` and `enable`.
scan_lines :: proc(t: ^Tidier, file: ^ast.File, path: string) {
    t.verbatim = make([dynamic]bool, strings.count(t.src, "\n") + 2)
    tz: tokenizer.Tokenizer
    tokenizer.init(&tz, t.src, path, quiet)

    for tok := tokenizer.scan(&tz); tok.kind != .EOF; tok = tokenizer.scan(&tz) {
        lines := strings.count(tok.text, "\n")

        for l in tok.pos.line + 1 ..= tok.pos.line + lines {
            t.verbatim[l] = true
        }
    }

    disabled := -1

    for group in file.comments {
        for c in group.list {
            if !strings.has_prefix(c.text, "//") {
                continue
            }

            text := strings.trim_space(c.text[2:])

            if !strings.has_prefix(text, "odinfmt:") {
                continue
            }

            action := strings.trim_space(text[len("odinfmt:"):])

            if action == "disable" {
                disabled = c.pos.line
            } else if action == "enable" && disabled >= 0 {
                append(&t.frozen, [2]int{disabled, c.pos.line})
                disabled = -1
            }
        }
    }
}

is_frozen :: proc(t: ^Tidier, offset: int) -> bool {
    if len(t.frozen) == 0 {
        return false
    }

    line := strings.count(t.src[:offset], "\n") + 1

    for r in t.frozen {
        if line >= r[0] && line <= r[1] {
            return true
        }
    }

    return false
}

line_start :: proc(src: string, offset: int) -> int {
    return strings.last_index_byte(src[:offset], '\n') + 1
}

line_indent :: proc(src: string, offset: int) -> string {
    start := line_start(src, offset)
    end := start

    for end < len(src) && (src[end] == ' ' || src[end] == '\t') {
        end += 1
    }

    return src[start:end]
}

// One indentation level as odinfmt picks it: from the nearest odinfmt.json at or above
// the file, else odinfmt's default (tabs).
indent_unit :: proc(path: string) -> string {
    Style :: struct {
        tabs:   bool,
        spaces: int,
    }

    style := Style {
        tabs   = true,
        spaces = 4,
    }
    dir := path

    for {
        i := strings.last_index_byte(dir, '/')

        if i < 0 {
            break
        }

        dir = dir[:i]
        config := strings.concatenate({dir, "/odinfmt.json"})

        if data, err := os.read_entire_file_from_path(config, context.temp_allocator); err == nil {
            if json.unmarshal(data, &style) != nil {
                style = {
                    tabs   = true,
                    spaces = 4,
                }
            }

            break
        }
    }

    return style.tabs ? "\t" : strings.repeat(" ", max(style.spaces, 1))
}

// ---------------------------------------------------------------------------
// verify
// ---------------------------------------------------------------------------

Shape :: struct {
    tokens:   [dynamic]string,
    comments: [dynamic]string,
    nodes:    [dynamic]Node_Sig,
}

Node_Sig :: struct {
    depth: int,
    kind:  typeid,
}

Shape_Walk :: struct {
    shape:   ^Shape,
    depth:   int,
    counted: [dynamic]bool, // per open node: did it take a depth level?
    parens:  map[int]bool, // offsets of grouping `(` and `)`
}

verify_pair :: proc(orig, formatted: string) -> string {
    context.allocator = context.temp_allocator
    a, a_err := os.read_entire_file_from_path(orig, context.allocator)
    b, b_err := os.read_entire_file_from_path(formatted, context.allocator)

    if a_err != nil || b_err != nil {
        return "cannot read"
    }

    if slice.equal(a, b) {
        return ""
    }

    sa, ok_a := shape_of(orig, string(a))

    if !ok_a {
        return "does not parse"
    }

    sb, ok_b := shape_of(formatted, string(b))

    if !ok_b {
        return "formatted copy does not parse"
    }

    if !slice.equal(sa.tokens[:], sb.tokens[:]) {
        return fmt.tprintf("tokens differ (%s)", first_difference(sa.tokens[:], sb.tokens[:]))
    }

    if !slice.equal(sa.comments[:], sb.comments[:]) {
        return fmt.tprintf("comments differ (%s)", first_difference(sa.comments[:], sb.comments[:]))
    }

    if !slice.equal(sa.nodes[:], sb.nodes[:]) {
        return "AST shape differs"
    }

    return ""
}

shape_of :: proc(path, src: string) -> (shape: Shape, ok: bool) {
    file := parse(path, src) or_return

    // The AST first: it also finds which parentheses only group.
    w := Shape_Walk {
        shape = &shape,
    }
    v := ast.Visitor {
        visit = shape_visit,
        data  = &w,
    }

    for decl in file.decls {
        ast.walk(&v, decl)
    }

    raw: [dynamic]tokenizer.Token
    t: tokenizer.Tokenizer
    tokenizer.init(&t, src, path, quiet)

    for tok := tokenizer.scan(&t); tok.kind != .EOF; tok = tokenizer.scan(&t) {
        #partial switch tok.kind {
        case .Comment:
            append(&shape.comments, strings.join(strings.fields(tok.text), " "))
        case .Semicolon:
        case:
            append(&raw, tok)
        }
    }

    for i := 0; i < len(raw); i += 1 {
        tok := raw[i]

        #partial switch tok.kind {
        case .Do, .Open_Brace, .Close_Brace:
            continue
        case .Open_Paren, .Close_Paren:
            if w.parens[tok.pos.offset] {
                continue
            }
        case .Comma:
            if i + 1 < len(raw) {
                #partial switch raw[i + 1].kind {
                case .Close_Paren, .Close_Bracket, .Close_Brace:
                    continue // trailing comma
                }
            }
        case .Ident:
            if tok.text == "_" && i > 0 && i + 1 < len(raw) && raw[i + 1].kind == .Colon {
                #partial switch raw[i - 1].kind {
                case .Open_Paren, .Comma:
                    i += 1 // `_:` naming a parameter
                    continue
                }
            }
        }

        append(&shape.tokens, tok.text)
    }

    return shape, true
}

shape_visit :: proc(v: ^ast.Visitor, node: ^ast.Node) -> ^ast.Visitor {
    w := (^Shape_Walk)(v.data)

    if node == nil {
        if pop(&w.counted) {
            w.depth -= 1
        }

        return nil
    }

    counted := true

    #partial switch n in node.derived {
    case ^ast.Paren_Expr:
        w.parens[n.open.offset] = true
        w.parens[n.close.offset] = true
        counted = false
    case ^ast.Attribute:
        if n.open.line != 0 {
            // odinfmt spells `@thread_local` as `@(thread_local)`
            w.parens[n.open.offset] = true
            w.parens[n.close.offset] = true
        }
    case ^ast.Ident:
        counted = n.name != "_" // see `_:` above; every other `_` still shows in the tokens
    case ^ast.Comment_Group:
        counted = false // compared as text; where odinfmt attaches a comment is not semantic
    }

    if counted {
        append(&w.shape.nodes, Node_Sig{w.depth, reflect.union_variant_typeid(node.derived)})
        w.depth += 1
    }

    append(&w.counted, counted)
    return v
}

first_difference :: proc(a, b: []string) -> string {
    for i in 0 ..< min(len(a), len(b)) {
        if a[i] != b[i] {
            lead := strings.join(a[max(i - 4, 0):i], " ")
            return fmt.tprintf("after `%s`: %q vs %q", lead, a[i], b[i])
        }
    }

    return fmt.tprintf("%d vs %d entries", len(a), len(b))
}

// ---------------------------------------------------------------------------

parse :: proc(path, src: string) -> (file: ^ast.File, ok: bool) {
    file = new(ast.File)
    file.fullpath = path
    file.src = src
    p := parser.default_parser()
    p.err = quiet
    p.warn = quiet

    if !parser.parse_file(&p, file) || p.error_count > 0 {
        return nil, false
    }

    return file, true
}

quiet :: proc(pos: tokenizer.Pos, msg: string, args: ..any) {}

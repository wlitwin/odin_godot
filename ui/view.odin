package ui

// The plain values the lobby, chat box and scoreboard draw. A netcode layer
// fills them from its own state: kit/boot reads a Kit Session and Comms
// (kboot.session_roster_view, kboot.comms_chat_view) and replay/godot/ui reads
// a Replay lobby, session and comms. The widgets read nothing else, so this
// package imports no session, chat or transport code.
//
// Strings and slices only need to live for the refresh call that receives
// them. The adapters allocate them from the temp allocator.

// A player's muster lamp.
Ready :: enum u8 {
    Unknown, // no lamp: the game is not counting ready players
    Waiting, // hollow lamp
    Ready, // filled lamp
}

// One player as the lobby and the scoreboard show them. Rows that should not
// appear at all, such as a dedicated server's seat, are left out by the adapter.
Roster_Row :: struct {
    id:       int, // the framework's player id or seat, for the game's own use; the widgets ignore it
    name:     string,
    leader:   bool, // starts the game; shown with the leader marker
    host:     bool, // runs the authority; reads "host" where a ping would be
    local:    bool, // the player at this machine; reads "(you)"
    present:  bool, // connected now; a departed player reads "(away)" and keeps a score row
    watching: bool, // a spectator seat: listed in the lobby, left off the scoreboard
    ready:    Ready,
    ping_ms:  i64, // measured round trip; 0 = not measured
    cells:    []string, // scoreboard cells, one per Roster.columns entry
}

Roster :: struct {
    rows:      []Roster_Row, // display order
    columns:   []string, // scoreboard column titles, after the player name column
    can_start: bool, // the local player may start the game now; pass it to lobby_show_menu
}

// One chat log line, oldest first in the slice chat_refresh receives.
Chat_Line :: struct {
    name:   string, // the speaker as displayed; unused for system lines
    text:   string,
    system: bool, // narration with no speaker, drawn as "* text"
}

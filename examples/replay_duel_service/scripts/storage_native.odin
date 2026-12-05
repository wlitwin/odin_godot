#+build darwin, linux
package replay_duel_service

import p2p_provision_sqlite "godot:replay/p2p/provision/sqlite"

// The private room inventory lives in a SQLite database, which desktop and
// server builds include. storage_other.odin declares the same names for other
// targets, where the service stops when it opens storage.
Store :: p2p_provision_sqlite.Store
Store_Error :: p2p_provision_sqlite.Error

store_open :: p2p_provision_sqlite.open
store_close :: p2p_provision_sqlite.close
store_load_all :: p2p_provision_sqlite.load_all
store_commit :: p2p_provision_sqlite.commit

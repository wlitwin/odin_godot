# Raw WebSocket transport

Use the raw WebSocket adapter for reliable messages, including binary control
RPCs and text signaling. `websocket_host` owns a native TCP listener and bounded
WebSocketPeer connections.
`websocket_join` works natively and in browser exports. The adapter uses no
MultiplayerAPI or Godot scene RPCs. Keep the owner at a stable address; close its
public transport or call `websocket_close` to release it.

The Transport view accepts **Reliable** messages only and preserves the 64 KiB
logical packet limit. `Unreliable` returns `Invalid`; this adapter does not provide
an unordered channel. Accepted sends copy bytes. Small destination buffers retain
the next packet. Connection IDs are assigned by the native listener and are never
reused during its lifetime; a client addresses its server as peer 1.

`websocket_host` listens on one address, `127.0.0.1` by default. The bind address
`localhost` (`WEBSOCKET_LOOPBACK`) listens on both loopback addresses, `127.0.0.1`
and `::1`, so a client that dials `localhost` reaches the host whichever of the two
its resolver returns first; a Godot client tries only that first address. On a host
without IPv6 loopback, such as many containers, it listens on `127.0.0.1` alone and
prints one line saying so. `optional_ip` names such a second address for any other
bind address. The bind address must listen; the second may be skipped only when
the host lacks that address or its address family, and any other failure, such as
its port being in use, fails the host.

Defaults allow 16 connections, 64 queued engine packets, 256 KiB input/output
buffers per connection, and a ten-second handshake deadline. Each listener accepts
at most eight sockets per poll. Full connection tables reject incoming sockets;
full outgoing buffers return backpressure. Incomplete handshakes and disconnected
peers release their references. The ordinary Transport receive path discards text
messages with a bounded loop.

Services that multiplex JSON signaling and binary control messages can use
`websocket_receive` (including its `text` flag) and `websocket_send_text` directly.
Packet identities come from the socket, never a field in received JSON. This
identifies the connection without authenticating its participant. Authority
traffic still requires its MAC, request correlation, identity checks, and
durable coordinator decisions.

`Room_Options.control_backend = .Websocket` interprets `coordinator` as a WebSocket
URL. Its default remains Enet. Control reconnection preserves the RPC client and
request frontier. Gameplay may use ENet or the [authenticated RTC path](../rendezvous.md);
selecting WebSocket control alone does not configure the gameplay destination.

The native listener accepts plain WebSocket connections by default. Supply server
TLS options to `websocket_host` to terminate TLS in the adapter, or use a
deployment's TLS endpoint/reverse proxy for `wss://` clients. The
[provisioning connection](../../provision/protocol.md#godot-connection-and-tls)
describes the verified-TLS contract. Public TLS/origin configuration still needs
deployment acceptance beyond the local fixture.

`websocket_requested_path(w, peer, buffer)` returns the path an accepted peer asked
for in its handshake (`/replay-room/golf`), without query or fragment. A gateway that
forwards several public paths to one listener keeps the original path, so a service
can serve each path differently; the room service uses it to tell games apart.

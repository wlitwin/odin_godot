#!/usr/bin/env python3
"""Dial a WebSocket listener at one literal address and complete the opening handshake.

Usage: dial.py ws|wss HOST PORT [--ca CERT] [--refused]

Prints DIAL_OK when the listener answers the handshake with 101 and the matching
Sec-WebSocket-Accept value. With wss, the TLS certificate must verify against CERT for
HOST itself (an IP address subject alternative name). With --refused, prints
DIAL_REFUSED when nothing listens at the address and fails if the connection opens.
"""

import argparse
import base64
import hashlib
import os
import socket
import ssl
import sys

WEBSOCKET_GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("scheme", choices=["ws", "wss"])
    parser.add_argument("host")
    parser.add_argument("port", type=int)
    parser.add_argument("--ca")
    parser.add_argument("--refused", action="store_true")
    args = parser.parse_args()

    ipv6 = ":" in args.host
    authority = f"[{args.host}]:{args.port}" if ipv6 else f"{args.host}:{args.port}"
    url = f"{args.scheme}://{authority}"
    sock = socket.socket(socket.AF_INET6 if ipv6 else socket.AF_INET, socket.SOCK_STREAM)
    sock.settimeout(10)

    try:
        sock.connect((args.host, args.port))
    except ConnectionRefusedError:
        sock.close()
        if args.refused:
            print(f"DIAL_REFUSED {url}")
            return 0
        print(f"DIAL_FAIL {url} connection refused")
        return 1

    if args.refused:
        sock.close()
        print(f"DIAL_FAIL {url} accepted a connection that should be refused")
        return 1

    if args.scheme == "wss":
        context = ssl.create_default_context(cafile=args.ca)
        sock = context.wrap_socket(sock, server_hostname=args.host)

    key = base64.b64encode(os.urandom(16)).decode()
    request = (
        "GET / HTTP/1.1\r\n"
        f"Host: {authority}\r\n"
        "Upgrade: websocket\r\n"
        "Connection: Upgrade\r\n"
        f"Sec-WebSocket-Key: {key}\r\n"
        "Sec-WebSocket-Version: 13\r\n"
        "\r\n"
    )
    sock.sendall(request.encode())
    response = b""

    while b"\r\n\r\n" not in response and len(response) < 65536:
        chunk = sock.recv(4096)
        if not chunk:
            break
        response += chunk

    sock.close()
    lines = response.split(b"\r\n\r\n", 1)[0].decode("latin-1").split("\r\n")
    headers = {}

    for line in lines[1:]:
        name, _, value = line.partition(":")
        headers[name.strip().lower()] = value.strip()

    expected = base64.b64encode(hashlib.sha1((key + WEBSOCKET_GUID).encode()).digest()).decode()

    if not lines[0].startswith("HTTP/1.1 101") or headers.get("sec-websocket-accept") != expected:
        print(f"DIAL_FAIL {url} answered {lines[0]!r}")
        return 1

    print(f"DIAL_OK {url}")
    return 0


if __name__ == "__main__":
    sys.exit(main())

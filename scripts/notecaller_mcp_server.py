#!/usr/bin/env python3
"""Zero-dependency local MCP stdio server for NoteCaller Codemap & Caveman Compression.

Supports standard MCP newline-delimited JSON-RPC 2.0 (2024-11-05 / 2025-03-26)
as well as Content-Length framed messages.
"""

from __future__ import annotations

import argparse
import io
import json
import sys
from pathlib import Path
from typing import Any

SCRIPTS_DIR = Path(__file__).resolve().parent
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import caveman_compress  # noqa: E402
import codemap_indexer  # noqa: E402

SERVER_INFO = {
    "name": "notecaller-codemap",
    "version": "1.0.0",
}
PROTOCOL_VERSION = "2024-11-05"

TOOLS: list[dict[str, Any]] = [
    {
        "name": "search_symbols",
        "description": (
            "Search Dart, Kotlin, XML, and test symbols in NoteCaller using SQLite FTS5/BM25. "
            "Returns file paths and exact StartLine-EndLine ranges so you only read needed slices."
        ),
        "inputSchema": {
            "type": "object",
            "properties": {
                "query": {"type": "string", "description": "Symbol name, class, method, or keyword."},
                "limit": {"type": "integer", "description": "Maximum results (default 12).", "default": 12},
            },
            "required": ["query"],
        },
    },
    {
        "name": "get_file_outline",
        "description": "Return only classes, functions, methods, and XML IDs with line ranges for a file.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "file_path": {
                    "type": "string",
                    "description": "Relative path or filename suffix (e.g. lib/main.dart or HomeNoteWidgetProvider.kt).",
                }
            },
            "required": ["file_path"],
        },
    },
    {
        "name": "get_symbol_snippet",
        "description": "Return bounded source code lines directly for a Dart/Kotlin symbol without reading the whole file.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "name": {"type": "string", "description": "Exact or partial class/function/method name."},
                "max_lines": {"type": "integer", "description": "Max lines per snippet (default 120).", "default": 120},
            },
            "required": ["name"],
        },
    },
    {
        "name": "get_architecture_links",
        "description": (
            "Inspect cross-layer bindings: MethodChannels, notecaller:// deep links, "
            "HomeWidgetPreferences keys, SQLite tables, and BroadcastReceiver actions."
        ),
        "inputSchema": {
            "type": "object",
            "properties": {
                "category": {
                    "type": "string",
                    "description": "Optional filter: method_channel, deep_link, widget_pref, sqlite_table, broadcast_action.",
                }
            },
        },
    },
    {
        "name": "compress_text",
        "description": "Compress markdown, notes, or handoff text with Caveman rules while keeping paths/links/code intact.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "text": {"type": "string", "description": "Input text or markdown."},
                "mode": {
                    "type": "string",
                    "enum": ["lite", "full", "ultra"],
                    "default": "full",
                    "description": "Compression level.",
                },
            },
            "required": ["text"],
        },
    },
]


def _text_result(payload: Any) -> dict[str, Any]:
    text = payload if isinstance(payload, str) else json.dumps(payload, indent=2, ensure_ascii=False)
    return {
        "content": [{"type": "text", "text": text}],
        "isError": False,
    }


def dispatch_tool(name: str, args: dict[str, Any]) -> dict[str, Any]:
    codemap_indexer.build_index(if_stale=True)
    if name == "search_symbols":
        query = str(args.get("query", "")).strip()
        limit = max(1, min(50, int(args.get("limit", 12))))
        rows = codemap_indexer.query_symbols(query, limit=limit)
        formatted = [
            f"{r['file_path']}#L{r['start_line']}-L{r['end_line']} [{r['kind']}] {r['name']} :: {r['signature']}"
            for r in rows
        ]
        return _text_result("\n".join(formatted) if formatted else f"No symbols matched '{query}'.")

    if name == "get_file_outline":
        fpath = str(args.get("file_path", "")).strip()
        rows = codemap_indexer.get_file_outline(fpath)
        formatted = [
            f"{r['file_path']}#L{r['start_line']}-L{r['end_line']} [{r['kind']}] {r['name']} :: {r['signature']}"
            for r in rows
        ]
        return _text_result("\n".join(formatted) if formatted else f"No outline entries for '{fpath}'.")

    if name == "get_symbol_snippet":
        sym_name = str(args.get("name", "")).strip()
        max_lines = max(10, min(250, int(args.get("max_lines", 120))))
        snippets = codemap_indexer.get_symbol_snippet(sym_name, max_lines=max_lines)
        if not snippets:
            return _text_result(f"Symbol '{sym_name}' not found.")
        chunks = [
            f"=== {s['file_path']}#L{s['start_line']}-L{s['returned_end_line']} ({s['name']}) ===\n{s['code']}"
            for s in snippets
        ]
        return _text_result("\n\n".join(chunks))

    if name == "get_architecture_links":
        cat = args.get("category")
        cat_str = str(cat).strip() if cat else None
        rows = codemap_indexer.get_arch_links(cat_str)
        formatted = [
            f"[{r['category']}] {r['identifier']} -> {r['file_path']}#L{r['line']}"
            for r in rows
        ]
        return _text_result("\n".join(formatted) if formatted else "No architectural links matched.")

    if name == "compress_text":
        text = str(args.get("text", ""))
        mode = str(args.get("mode", "full"))
        compressed, stats = caveman_compress.compress_text(text, mode=mode)
        return _text_result({"compressed": compressed, "stats": stats})

    raise KeyError(f"Unknown tool: {name}")


def handle_message(msg: dict[str, Any]) -> dict[str, Any] | None:
    req_id = msg.get("id")
    method = msg.get("method")
    params = msg.get("params") or {}

    if req_id is None:
        # JSON-RPC notification: no response allowed.
        return None

    try:
        if method == "initialize":
            result = {
                "protocolVersion": params.get("protocolVersion") or PROTOCOL_VERSION,
                "capabilities": {"tools": {"listChanged": False}},
                "serverInfo": SERVER_INFO,
            }
        elif method == "ping":
            result = {}
        elif method == "tools/list":
            result = {"tools": TOOLS}
        elif method == "tools/call":
            tool_name = str(params.get("name", ""))
            tool_args = params.get("arguments") or {}
            result = dispatch_tool(tool_name, tool_args)
        else:
            return {
                "jsonrpc": "2.0",
                "id": req_id,
                "error": {"code": -32601, "message": f"Method not found: {method}"},
            }
        return {"jsonrpc": "2.0", "id": req_id, "result": result}
    except Exception as exc:
        return {
            "jsonrpc": "2.0",
            "id": req_id,
            "error": {"code": -32603, "message": str(exc)},
        }


def read_frame(stream: io.BufferedReader) -> tuple[dict[str, Any] | None, str]:
    """Read one JSON-RPC message; returns (payload, framing_mode)."""
    while True:
        line_bytes = stream.readline()
        if not line_bytes:
            return None, "ndjson"
        if line_bytes in (b"\r\n", b"\n"):
            continue
        if line_bytes.lower().startswith(b"content-length:"):
            headers = {"content-length": int(line_bytes.split(b":", 1)[1].strip())}
            while True:
                h_line = stream.readline()
                if not h_line or h_line in (b"\r\n", b"\n"):
                    break
                if b":" in h_line:
                    k, v = h_line.split(b":", 1)
                    headers[k.decode("ascii", "ignore").strip().lower()] = v.decode("ascii", "ignore").strip()
            body = stream.read(int(headers["content-length"]))
            return json.loads(body.decode("utf-8")), "lsp"
        text = line_bytes.decode("utf-8").strip()
        if text:
            return json.loads(text), "ndjson"


def write_frame(stream: io.BufferedWriter, payload: dict[str, Any], mode: str) -> None:
    encoded = json.dumps(payload, ensure_ascii=False).encode("utf-8")
    if mode == "lsp":
        header = f"Content-Length: {len(encoded)}\r\n\r\n".encode("ascii")
        stream.write(header + encoded)
    else:
        stream.write(encoded + b"\n")
    stream.flush()


def serve_stdio() -> int:
    in_buf = sys.stdin.buffer
    out_buf = sys.stdout.buffer
    while True:
        try:
            msg, mode = read_frame(in_buf)
        except Exception:
            continue
        if msg is None:
            return 0
        resp = handle_message(msg)
        if resp is not None:
            write_frame(out_buf, resp, mode)


def run_selftest() -> int:
    init_resp = handle_message({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {}})
    assert init_resp and init_resp["result"]["serverInfo"]["name"] == "notecaller-codemap"

    assert handle_message({"jsonrpc": "2.0", "method": "notifications/initialized"}) is None

    list_resp = handle_message({"jsonrpc": "2.0", "id": 2, "method": "tools/list", "params": {}})
    tool_names = [t["name"] for t in list_resp["result"]["tools"]]  # type: ignore[index]
    assert set(tool_names) == {
        "search_symbols",
        "get_file_outline",
        "get_symbol_snippet",
        "get_architecture_links",
        "compress_text",
    }

    checks = [
        ("search_symbols", {"query": "HomeNoteWidgetProvider", "limit": 5}),
        ("get_file_outline", {"file_path": "lib/services/deep_link_router.dart"}),
        ("get_symbol_snippet", {"name": "DeepLinkRoute", "max_lines": 40}),
        ("get_architecture_links", {"category": "method_channel"}),
        ("compress_text", {"text": "Please note that in order to verify widgets we test them.", "mode": "ultra"}),
    ]
    for idx, (tname, targs) in enumerate(checks, start=3):
        resp = handle_message(
            {"jsonrpc": "2.0", "id": idx, "method": "tools/call", "params": {"name": tname, "arguments": targs}}
        )
        assert resp and "result" in resp and not resp["result"]["isError"], f"Failed tool {tname}: {resp}"

    # Verify NDJSON frame round-trip
    raw_in = io.BufferedReader(io.BytesIO(b'{"jsonrpc":"2.0","id":9,"method":"ping"}\n'))
    parsed, mode = read_frame(raw_in)
    assert mode == "ndjson" and parsed and parsed["id"] == 9
    print(json.dumps({"selftest": "passed", "tools_verified": tool_names}, indent=2))
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="NoteCaller MCP Stdio Server")
    parser.add_argument("--selftest", action="store_true", help="Run JSON-RPC and tool self-tests")
    args = parser.parse_args()
    if args.selftest:
        return run_selftest()
    return serve_stdio()


if __name__ == "__main__":
    sys.exit(main())

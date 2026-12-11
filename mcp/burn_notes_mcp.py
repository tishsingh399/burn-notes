#!/usr/bin/env python3
"""Burn Notes MCP server: lets Claude list, add and burn your desktop sticky notes.

Reads the app's own files; writes only through burnnotes:// links, so the running app
stays the single writer (and a burn plays its animation). Standard library only.
"""
import json, os, subprocess, sys, uuid
from datetime import datetime, timezone
from urllib.parse import quote, urlencode

DATA = os.path.expanduser("~/Library/Application Support/BurnNotes")
APPLE_EPOCH = 978_307_200  # Swift's JSONEncoder writes dates as seconds since 2001-01-01

TOOLS = [
    {"name": "list_notes",
     "description": "List the sticky notes on the user's Mac desktop (Burn Notes app). Optionally include burned (done) notes.",
     "inputSchema": {"type": "object", "properties": {
         "include_burned": {"type": "boolean", "description": "Also list notes already burned (done), newest first.", "default": False}}}},
    {"name": "add_note",
     "description": "Put a new sticky note on the user's desktop. Keep it short, like a to-do. Returns the note's id.",
     "inputSchema": {"type": "object", "required": ["text"], "properties": {
         "text": {"type": "string", "description": "What the note says (max 500 characters)."},
         "due": {"type": "string", "description": "Optional due time, ISO 8601 with timezone, e.g. 2026-12-12T09:00:00-08:00. A reminder fires then."}}}},
    {"name": "burn_note",
     "description": "Mark a note done: it burns away on the desktop and moves to the Burned gallery, where the user can bring it back.",
     "inputSchema": {"type": "object", "required": ["id"], "properties": {
         "id": {"type": "string", "description": "The note's id, from list_notes or add_note."}}}},
]


def iso(seconds):
    return None if seconds is None else datetime.fromtimestamp(seconds + APPLE_EPOCH, timezone.utc).astimezone().isoformat(timespec="minutes")


def load(name):
    try:
        with open(os.path.join(DATA, name)) as f:
            return json.load(f)
    except FileNotFoundError:
        return []


def open_link(action, **params):
    # -g keeps the user's current app in front; the note still drops onto the desktop.
    subprocess.run(["open", "-g", f"burnnotes://{action}?{urlencode(params, quote_via=quote)}"], check=True, timeout=10)


def list_notes(include_burned=False):
    notes = [{"id": n["id"], "text": n.get("title", ""), "due": iso(n.get("dueAt")),
              **({"from": n["from"]} if n.get("from") else {})} for n in load("notes.json")]
    out = {"on_desktop": notes}
    if include_burned:
        out["burned"] = [{"id": b["note"]["id"], "text": b["note"].get("title", ""), "burned_at": iso(b.get("burnedAt"))}
                         for b in load("burned.json")]
    return out


def add_note(text, due=None):
    text = (text or "").strip()[:500]
    if not text:
        raise ValueError("text is empty")
    params = {"text": text, "from": "claude", "id": str(uuid.uuid4()).upper()}
    if due:
        datetime.fromisoformat(due.replace("Z", "+00:00"))  # reject bad dates here, not silently in the app
        params["due"] = due
    open_link("new", **params)
    return {"id": params["id"], "text": text, "due": due}


def burn_note(id):
    if not any(n["id"] == id for n in load("notes.json")):
        raise ValueError(f"no note with id {id} on the desktop")
    open_link("burn", id=id)
    return {"burned": id}


HANDLERS = {"list_notes": list_notes, "add_note": add_note, "burn_note": burn_note}


def handle(msg):
    method, mid = msg.get("method"), msg.get("id")
    if method == "initialize":
        result = {"protocolVersion": msg.get("params", {}).get("protocolVersion", "2025-06-18"),
                  "capabilities": {"tools": {}}, "serverInfo": {"name": "burn-notes", "version": "1.0"}}
    elif method == "tools/list":
        result = {"tools": TOOLS}
    elif method == "tools/call":
        p = msg.get("params", {})
        fn = HANDLERS.get(p.get("name"))
        if fn is None:
            return {"jsonrpc": "2.0", "id": mid, "error": {"code": -32602, "message": f"unknown tool {p.get('name')}"}}
        try:
            text, err = json.dumps(fn(**(p.get("arguments") or {})), ensure_ascii=False), False
        except (ValueError, TypeError, subprocess.SubprocessError) as e:
            text, err = f"Error: {e}", True
        result = {"content": [{"type": "text", "text": text}], "isError": err}
    elif method == "ping":
        result = {}
    elif mid is None:
        return None  # notifications need no reply
    else:
        return {"jsonrpc": "2.0", "id": mid, "error": {"code": -32601, "message": f"unknown method {method}"}}
    return {"jsonrpc": "2.0", "id": mid, "result": result}


def selftest():
    assert iso(0).startswith("2001-01-01") or iso(0).startswith("2000-12-31"), "Apple epoch dates convert"
    assert handle({"jsonrpc": "2.0", "id": 1, "method": "tools/list"})["result"]["tools"][0]["name"] == "list_notes"
    bad = handle({"jsonrpc": "2.0", "id": 2, "method": "tools/call", "params": {"name": "add_note", "arguments": {"text": "  "}}})
    assert bad["result"]["isError"], "empty notes are refused"
    bad = handle({"jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": {"name": "add_note", "arguments": {"text": "x", "due": "soon"}}})
    assert bad["result"]["isError"], "bad due dates are refused"
    assert handle({"jsonrpc": "2.0", "method": "notifications/initialized"}) is None
    print("mcp selftest passed")


if __name__ == "__main__":
    if sys.argv[1:] == ["--selftest"]:
        selftest()
        sys.exit()
    for line in sys.stdin:
        if line.strip():
            reply = handle(json.loads(line))
            if reply is not None:
                print(json.dumps(reply), flush=True)

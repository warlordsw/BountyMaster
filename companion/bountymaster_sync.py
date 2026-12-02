#!/usr/bin/env python3
"""
Bounty Master - Open-Source Live Sync Companion (MIT License)
=============================================================
100% Blizzard ToS-compliant:
  - NEVER reads WoW process memory or injects DLLs.
  - NEVER automates gameplay or sends inputs to WoW.
  - ONLY watches & updates SavedVariables\\BountyMaster.lua (same model as Raider.IO / TSM)
    and displays a transparent desktop overlay when a bounty is placed on your head.

Usage:
  python bountymaster_sync.py                 # Start silent background sync
  python bountymaster_sync.py --once          # Run one sync cycle and exit
  python bountymaster_sync.py --test-overlay  # Preview the 'WANTED' desktop overlay
"""

import argparse
import ctypes
import json
import os
import re
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request

VERSION = "1.1.0"
# Will be set to your live Cloudflare Workers URL once deployed (e.g. https://bountymaster-api.<subdomain>.workers.dev)
DEFAULT_API_URL = os.environ.get("BM_API_URL", "").strip()
POLL_INTERVAL_SEC = 10


# ---------------------------------------------------------------------------
# Minimal Pure-Python Lua Table Parser (for WoW SavedVariables)
# ---------------------------------------------------------------------------
class LuaParseError(Exception):
    pass


class LuaParser:
    def __init__(self, text: str):
        self.s = text
        self.n = len(text)
        self.i = 0

    def skip_ws(self):
        s, n = self.s, self.n
        while self.i < n:
            c = s[self.i]
            if c in " \t\r\n":
                self.i += 1
            elif s[self.i : self.i + 2] == "--":
                nl = s.find("\n", self.i)
                self.i = n if nl == -1 else nl + 1
            else:
                break

    def parse_string(self):
        q = self.s[self.i]
        self.i += 1
        out = []
        while self.i < self.n:
            c = self.s[self.i]
            if c == q:
                self.i += 1
                return "".join(out)
            if c == "\\" and self.i + 1 < self.n:
                nxt = self.s[self.i + 1]
                esc = {"n": "\n", "r": "\r", "t": "\t", "\\": "\\", '"': '"', "'": "'"}
                out.append(esc.get(nxt, nxt))
                self.i += 2
            else:
                out.append(c)
                self.i += 1
        raise LuaParseError("Unterminated string")

    def parse_number(self):
        start = self.i
        if self.s[self.i] == "-":
            self.i += 1
        while self.i < self.n and self.s[self.i] in "0123456789.eE+-":
            self.i += 1
        raw = self.s[start : self.i]
        return float(raw) if ("." in raw or "e" in raw.lower()) else int(raw)

    def parse_value(self):
        self.skip_ws()
        if self.i >= self.n:
            return None
        c = self.s[self.i]
        if c == "{":
            return self.parse_table()
        if c in ('"', "'"):
            return self.parse_string()
        if c == "-" or c.isdigit():
            return self.parse_number()
        if self.s.startswith("true", self.i):
            self.i += 4
            return True
        if self.s.startswith("false", self.i):
            self.i += 5
            return False
        if self.s.startswith("nil", self.i):
            self.i += 3
            return None
        raise LuaParseError(f"Unexpected char {c!r} at {self.i}")

    def parse_table(self):
        self.i += 1  # skip '{'
        arr = []
        obj = {}
        is_dict = False
        while True:
            self.skip_ws()
            if self.i >= self.n:
                raise LuaParseError("Unterminated table")
            if self.s[self.i] == "}":
                self.i += 1
                break
            if self.s[self.i] == "[":
                self.i += 1
                key = self.parse_value()
                self.skip_ws()
                if self.i < self.n and self.s[self.i] == "]":
                    self.i += 1
                self.skip_ws()
                if self.i < self.n and self.s[self.i] == "=":
                    self.i += 1
                val = self.parse_value()
                obj[key] = val
                is_dict = True
            else:
                # Could be `ident = value` or positional value
                m = re.match(r"([A-Za-z_][A-Za-z0-9_]*)\s*=", self.s[self.i :])
                if m:
                    key = m.group(1)
                    self.i += m.end()
                    val = self.parse_value()
                    obj[key] = val
                    is_dict = True
                else:
                    arr.append(self.parse_value())
            self.skip_ws()
            if self.i < self.n and self.s[self.i] in ",;":
                self.i += 1
        if is_dict and not arr:
            # Convert integer-only 1..k dicts to Python lists for convenience
            if obj and all(isinstance(k, int) for k in obj.keys()):
                keys = sorted(obj.keys())
                if keys == list(range(1, len(keys) + 1)):
                    return [obj[k] for k in keys]
            return obj
        if arr and not is_dict:
            return arr
        if arr and is_dict:
            for idx, v in enumerate(arr, start=1):
                obj[idx] = v
            return obj
        return {}


def parse_saved_vars_db(content: str) -> dict:
    m = re.search(r"BountyMasterDB\s*=\s*\{", content)
    if not m:
        return {}
    try:
        p = LuaParser(content)
        p.i = m.end() - 1
        res = p.parse_table()
        return res if isinstance(res, dict) else {}
    except Exception:
        return {}


# ---------------------------------------------------------------------------
# SavedVariables Discovery & Lua Serializer
# ---------------------------------------------------------------------------
def find_wow_saved_variables():
    candidates = []
    roots = [
        r"C:\Program Files (x86)\World of Warcraft\_forever_\WTF\Account",
        r"C:\Program Files\World of Warcraft\_forever_\WTF\Account",
        r"D:\World of Warcraft\_forever_\WTF\Account",
        r"D:\Games\World of Warcraft\_forever_\WTF\Account",
        r"E:\World of Warcraft\_forever_\WTF\Account",
    ]
    for root in roots:
        if not os.path.isdir(root):
            continue
        for acct in os.listdir(root):
            if acct.upper() == "SAVEDVARIABLES":
                continue
            sv_dir = os.path.join(root, acct, "SavedVariables")
            if os.path.isdir(sv_dir):
                candidates.append(os.path.join(sv_dir, "BountyMaster.lua"))
    seen = set()
    out = []
    for p in candidates:
        norm = os.path.normcase(os.path.abspath(p))
        if norm not in seen:
            seen.add(norm)
            out.append(p)
    return out


def lua_escape(s: str) -> str:
    return (
        str(s or "")
        .replace("\\", "\\\\")
        .replace('"', '\\"')
        .replace("\n", " ")
        .replace("\r", " ")
    )


def to_lua(val, indent=0) -> str:
    pad = "\t" * indent
    if val is None:
        return "nil"
    if isinstance(val, bool):
        return "true" if val else "false"
    if isinstance(val, (int, float)):
        return str(int(val)) if isinstance(val, int) or val.is_integer() else str(val)
    if isinstance(val, str):
        return f'"{lua_escape(val)}"'
    if isinstance(val, list):
        if not val:
            return "{}"
        lines = ["{"]
        for item in val:
            lines.append(f"{pad}\t{to_lua(item, indent + 1)},")
        lines.append(f"{pad}}}")
        return "\n".join(lines)
    if isinstance(val, dict):
        if not val:
            return "{}"
        lines = ["{"]
        for k, v in val.items():
            key_str = f"[{k}]" if isinstance(k, int) else f'["{lua_escape(k)}"]'
            lines.append(f"{pad}\t{key_str} = {to_lua(v, indent + 1)},")
        lines.append(f"{pad}}}")
        return "\n".join(lines)
    return "nil"


def replace_lua_top_table_field(content: str, field_name: str, new_lua_value: str) -> str:
    """Safely replace or inject a top-level field inside BountyMasterDB = { ... }."""
    pattern = re.compile(
        rf'(\n\t\["{re.escape(field_name)}"\]\s*=\s*)(\{{\}}|\{{.*?\n\t\}}),',
        re.DOTALL,
    )
    replacement = f'\n\t["{field_name}"] = {new_lua_value},'
    if pattern.search(content):
        return pattern.sub(lambda _m: replacement, content, count=1)

    marker = "BountyMasterDB = {"
    idx = content.find(marker)
    if idx != -1:
        insert_pos = idx + len(marker)
        return content[:insert_pos] + replacement + content[insert_pos:]
    return content


# ---------------------------------------------------------------------------
# Transparent Desktop "WANTED!" Overlay (Zero WoW Memory Interaction)
# ---------------------------------------------------------------------------
def show_wanted_overlay(poster: str, reward_text: str, note: str = "", duration: float = 9.0):
    try:
        import tkinter as tk
    except Exception:
        print(f"[WANTED ALERT] {poster} placed a {reward_text} bounty on your head! {note}")
        return

    def _run():
        root = tk.Tk()
        root.overrideredirect(True)
        root.attributes("-topmost", True)
        try:
            root.attributes("-alpha", 0.94)
        except Exception:
            pass
        w, h = 520, 118
        sw = root.winfo_screenwidth()
        x = (sw - w) // 2
        y = 70
        root.geometry(f"{w}x{h}+{x}+{y}")
        root.configure(bg="#d4a84b")

        inner = tk.Frame(root, bg="#140d14", bd=0)
        inner.place(x=2, y=2, width=w - 4, height=h - 4)

        strip = tk.Frame(inner, bg="#d94148", width=6)
        strip.pack(side="left", fill="y")

        body = tk.Frame(inner, bg="#140d14", padx=14, pady=10)
        body.pack(side="left", fill="both", expand=True)

        tk.Label(
            body,
            text="WANTED!  BOUNTY PLACED ON YOUR HEAD!",
            fg="#ff5b62",
            bg="#140d14",
            font=("Segoe UI", 10, "bold"),
            anchor="w",
        ).pack(fill="x")

        tk.Label(
            body,
            text=f"Posted by {poster}  •  Reward: {reward_text}",
            fg="#f4d37e",
            bg="#140d14",
            font=("Segoe UI", 13, "bold"),
            anchor="w",
        ).pack(fill="x", pady=(2, 2))

        tk.Label(
            body,
            text=f'"{note}"' if note else "Watch your back — Bounty Master hunters can see you!",
            fg="#cfc6d9",
            bg="#140d14",
            font=("Segoe UI", 9),
            anchor="w",
        ).pack(fill="x")

        close_lbl = tk.Label(
            inner,
            text="×",
            fg="#a69bb0",
            bg="#140d14",
            font=("Segoe UI", 13, "bold"),
            cursor="hand2",
            padx=10,
        )
        close_lbl.pack(side="right", anchor="n", pady=4)
        close_lbl.bind("<Button-1>", lambda _e: root.destroy())
        inner.bind("<Button-1>", lambda _e: root.destroy())

        root.after(int(duration * 1000), root.destroy)
        root.mainloop()

    threading.Thread(target=_run, daemon=True).start()


# ---------------------------------------------------------------------------
# HTTP Sync Client
# ---------------------------------------------------------------------------
def api_request(api_url: str, path: str, payload=None):
    if not api_url:
        return None
    url = api_url.rstrip("/") + path
    data = json.dumps(payload).encode("utf-8") if payload is not None else None
    req = urllib.request.Request(
        url,
        data=data,
        headers={
            "Content-Type": "application/json",
            "User-Agent": f"BountyMaster-Companion/{VERSION}",
        },
        method="POST" if data is not None else "GET",
    )
    try:
        with urllib.request.urlopen(req, timeout=10) as resp:
            return json.loads(resp.read().decode("utf-8"))
    except (urllib.error.URLError, TimeoutError, json.JSONDecodeError) as exc:
        print(f"[Sync] API error ({exc}) — will retry next cycle.")
        return None


def sync_saved_vars_file(sv_path: str, api_url: str, seen_alerts: set, show_overlay: bool = True):
    if not os.path.isfile(sv_path):
        return False
    try:
        with open(sv_path, "r", encoding="utf-8", errors="ignore") as f:
            content = f.read()
    except OSError:
        return False

    if "BountyMasterDB = {" not in content:
        return False

    db = parse_saved_vars_db(content)
    player_info = db.get("companionPlayer") if isinstance(db.get("companionPlayer"), dict) else {}
    player_name = str(player_info.get("name") or "").strip()
    player_faction = str(player_info.get("faction") or "Unknown").strip()

    existing_acks = set(str(x) for x in (db.get("companionAck") or []) if isinstance(x, (str, int)))
    outbound = db.get("companionOut") if isinstance(db.get("companionOut"), list) else []
    pending_events = [
        ev for ev in outbound
        if isinstance(ev, dict) and str(ev.get("eventId") or "") not in existing_acks
    ]

    new_acks = list(existing_acks)
    inbound_contracts = []
    bounties_on_me = []
    inbound_lb = []

    if api_url:
        # 1. Push outbound events (POST / FULFILL / PAID / WITHDRAW)
        if pending_events:
            push_res = api_request(api_url, "/api/events", {"events": pending_events})
            if isinstance(push_res, dict) and push_res.get("ok"):
                for aid in push_res.get("ackIds") or []:
                    s_aid = str(aid)
                    if s_aid and s_aid not in existing_acks:
                        existing_acks.add(s_aid)
                        new_acks.append(s_aid)
                print(f"[Sync] Pushed {len(pending_events)} event(s) to global server.")

        # 2. Pull global & cross-faction bounties + bounties targeting this player + leaderboard
        qs = urllib.parse.urlencode({"faction": player_faction, "player": player_name})
        remote = api_request(api_url, f"/api/bounties?{qs}")
        if isinstance(remote, dict) and remote.get("ok"):
            inbound_contracts = remote.get("contracts") or []
            bounties_on_me = remote.get("bountiesOnMe") or []
            inbound_lb = remote.get("leaderboard") or []

            for b in bounties_on_me:
                key = str(b.get("key") or "")
                if key and key not in seen_alerts:
                    seen_alerts.add(key)
                    copper = int(b.get("reward") or 0)
                    rtxt = f"{copper // 10000}g" if copper >= 10000 else "2x REP"
                    if show_overlay:
                        show_wanted_overlay(
                            poster=str(b.get("poster") or "Rival"),
                            reward_text=rtxt,
                            note=str(b.get("note") or ""),
                        )

    now = int(time.time())
    companion_meta = {
        "connected": True,
        "lastSync": now,
        "version": VERSION,
        "server": api_url or "local-bridge",
    }

    updated = replace_lua_top_table_field(content, "companion", to_lua(companion_meta, 1))
    if new_acks:
        updated = replace_lua_top_table_field(updated, "companionAck", to_lua(new_acks[-200:], 1))
    if api_url:
        updated = replace_lua_top_table_field(updated, "companionIn", to_lua(inbound_contracts, 1))
        updated = replace_lua_top_table_field(updated, "bountiesOnMe", to_lua(bounties_on_me, 1))
        updated = replace_lua_top_table_field(updated, "companionLeaderboard", to_lua(inbound_lb, 1))

    if updated != content:
        tmp_path = sv_path + ".bm.tmp"
        try:
            with open(tmp_path, "w", encoding="utf-8") as f:
                f.write(updated)
            os.replace(tmp_path, sv_path)
            return True
        except OSError:
            if os.path.exists(tmp_path):
                try:
                    os.remove(tmp_path)
                except OSError:
                    pass
    return False


def acquire_single_instance_mutex():
    """Prevent duplicate background Companion processes on Windows."""
    if os.name != "nt":
        return None
    try:
        mutex = ctypes.windll.kernel32.CreateMutexW(None, False, "Global\\BountyMasterLiveSyncCompanion")
        last_err = ctypes.windll.kernel32.GetLastError()
        if last_err == 183:  # ERROR_ALREADY_EXISTS
            return False
        return mutex
    except Exception:
        return None


def main():
    parser = argparse.ArgumentParser(description="Bounty Master Open-Source Live Sync Companion")
    parser.add_argument("--api", default=DEFAULT_API_URL, help="Bounty Master Global Sync API URL")
    parser.add_argument("--sv", default="", help="Optional explicit SavedVariables\\BountyMaster.lua path")
    parser.add_argument("--interval", type=int, default=POLL_INTERVAL_SEC, help="Sync interval in seconds")
    parser.add_argument("--once", action="store_true", help="Run a single sync pass and exit")
    parser.add_argument("--no-overlay", action="store_true", help="Disable desktop overlay (for headless/testing)")
    parser.add_argument("--test-overlay", action="store_true", help="Preview the WANTED desktop alert overlay")
    args = parser.parse_args()

    if args.test_overlay:
        print("Showing preview WANTED overlay for 7 seconds...")
        show_wanted_overlay(
            poster="Vexblade",
            reward_text="25g 00s",
            note="Camped me in Stranglethorn Vale — finish them!",
            duration=7.0,
        )
        time.sleep(7.5)
        return

    if not args.once:
        mutex = acquire_single_instance_mutex()
        if mutex is False:
            print("Bounty Master Live Sync Companion is already running in the background.")
            return

    print(f"Bounty Master Live Sync Companion v{VERSION} (MIT Open Source)")
    print(f"API: {args.api or '(local bridge mode)'}")

    seen_alerts = set()
    try:
        while True:
            sv_files = [args.sv] if args.sv else find_wow_saved_variables()
            for p in sv_files:
                sync_saved_vars_file(p, args.api, seen_alerts, show_overlay=not args.no_overlay)
            if args.once:
                break
            time.sleep(max(4, args.interval))
    except KeyboardInterrupt:
        print("\nStopped Bounty Master Live Sync Companion.")


if __name__ == "__main__":
    main()

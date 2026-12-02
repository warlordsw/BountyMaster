#!/usr/bin/env python3
"""
Bounty Master - Open-Source Live Sync Companion (MIT License)
=============================================================
100% Blizzard ToS-compliant:
  - NEVER reads WoW process memory or injects DLLs.
  - NEVER automates gameplay or sends inputs to WoW.
  - ONLY watches & updates SavedVariables\\BountyMaster.lua (same model as Raider.IO / TSM)
    and displays an optional transparent desktop alert when a bounty is placed on your head.

Usage:
  python bountymaster_sync.py                 # Start silent background sync
  python bountymaster_sync.py --test-overlay  # Preview the 'WANTED' desktop overlay
"""

import argparse
import glob
import json
import os
import re
import sys
import threading
import time
import urllib.error
import urllib.request

VERSION = "1.0.0"
DEFAULT_API_URL = os.environ.get("BM_API_URL", "").strip()
POLL_INTERVAL_SEC = 5


def find_wow_saved_variables():
    """Auto-discover WoW: Forever SavedVariables\\BountyMaster.lua files."""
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
    # Deduplicate preserving order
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
            key_str = f'["{lua_escape(k)}"]'
            lines.append(f"{pad}\t{key_str} = {to_lua(v, indent + 1)},")
        lines.append(f"{pad}}}")
        return "\n".join(lines)
    return "nil"


def replace_lua_top_table_field(content: str, field_name: str, new_lua_value: str) -> str:
    """Safely replace or inject a top-level field inside BountyMasterDB = { ... }."""
    pattern = re.compile(
        rf'(\n\t\["{re.escape(field_name)}"\]\s*=\s*)\{{.*?\n\t\}},',
        re.DOTALL,
    )
    replacement = f'\n\t["{field_name}"] = {new_lua_value},'
    if pattern.search(content):
        return pattern.sub(replacement, content, count=1)

    # Otherwise insert right after `BountyMasterDB = {`
    marker = "BountyMasterDB = {"
    idx = content.find(marker)
    if idx != -1:
        insert_pos = idx + len(marker)
        return content[:insert_pos] + replacement + content[insert_pos:]
    return content


def show_wanted_overlay(poster: str, reward_text: str, note: str = "", duration: float = 9.0):
    """Display a sleek, borderless, topmost 'WANTED' alert on screen (no WoW memory access)."""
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
        w, h = 500, 114
        sw = root.winfo_screenwidth()
        x = (sw - w) // 2
        y = 72
        root.geometry(f"{w}x{h}+{x}+{y}")
        root.configure(bg="#d4a84b")

        inner = tk.Frame(root, bg="#140d14", bd=0)
        inner.place(x=2, y=2, width=w - 4, height=h - 4)

        strip = tk.Frame(inner, bg="#d94148", width=6)
        strip.pack(side="left", fill="y")

        body = tk.Frame(inner, bg="#140d14", padx=14, pady=10)
        body.pack(side="left", fill="both", expand=True)

        kicker = tk.Label(
            body,
            text="WANTED!  BOUNTY PLACED ON YOUR HEAD!",
            fg="#ff5b62",
            bg="#140d14",
            font=("Segoe UI", 10, "bold"),
            anchor="w",
        )
        kicker.pack(fill="x")

        title = tk.Label(
            body,
            text=f"Posted by {poster}  •  Reward: {reward_text}",
            fg="#f4d37e",
            bg="#140d14",
            font=("Segoe UI", 13, "bold"),
            anchor="w",
        )
        title.pack(fill="x", pady=(2, 2))

        sub = tk.Label(
            body,
            text=f'"{note}"' if note else "Watch your back — Bounty Master hunters can see you!",
            fg="#cfc6d9",
            bg="#140d14",
            font=("Segoe UI", 9),
            anchor="w",
        )
        sub.pack(fill="x")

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

    t = threading.Thread(target=_run, daemon=True)
    t.start()


def api_request(api_url: str, path: str, payload=None):
    if not api_url:
        return None
    url = api_url.rstrip("/") + path
    data = json.dumps(payload).encode("utf-8") if payload is not None else None
    req = urllib.request.Request(
        url,
        data=data,
        headers={"Content-Type": "application/json", "User-Agent": f"BountyMaster-Companion/{VERSION}"},
        method="POST" if data is not None else "GET",
    )
    try:
        with urllib.request.urlopen(req, timeout=8) as resp:
            return json.loads(resp.read().decode("utf-8"))
    except (urllib.error.URLError, TimeoutError, json.JSONDecodeError) as exc:
        print(f"[Sync] API unreachable ({exc}) — continuing locally.")
        return None


def sync_saved_vars_file(sv_path: str, api_url: str, seen_alerts: set):
    if not os.path.isfile(sv_path):
        return
    try:
        with open(sv_path, "r", encoding="utf-8", errors="ignore") as f:
            content = f.read()
    except OSError:
        return

    if "BountyMasterDB = {" not in content:
        return

    now = int(time.time())
    companion_meta = {
        "connected": True,
        "lastSync": now,
        "version": VERSION,
        "server": api_url or "local-bridge",
    }

    inbound_contracts = []
    bounties_on_me = []

    if api_url:
        remote = api_request(api_url, "/api/bounties")
        if isinstance(remote, dict):
            inbound_contracts = remote.get("contracts", []) or []
            bounties_on_me = remote.get("bountiesOnMe", []) or []
            for b in bounties_on_me:
                key = str(b.get("key") or "")
                if key and key not in seen_alerts:
                    seen_alerts.add(key)
                    copper = int(b.get("reward") or 0)
                    rtxt = f"{copper // 10000}g" if copper >= 10000 else "2x REP"
                    show_wanted_overlay(
                        poster=str(b.get("poster") or "Rival"),
                        reward_text=rtxt,
                        note=str(b.get("note") or ""),
                    )

    updated = replace_lua_top_table_field(content, "companion", to_lua(companion_meta, 1))
    if inbound_contracts:
        updated = replace_lua_top_table_field(updated, "companionIn", to_lua(inbound_contracts, 1))
    if bounties_on_me:
        updated = replace_lua_top_table_field(updated, "bountiesOnMe", to_lua(bounties_on_me, 1))

    if updated != content:
        tmp_path = sv_path + ".bm.tmp"
        try:
            with open(tmp_path, "w", encoding="utf-8") as f:
                f.write(updated)
            os.replace(tmp_path, sv_path)
        except OSError:
            if os.path.exists(tmp_path):
                try:
                    os.remove(tmp_path)
                except OSError:
                    pass


def main():
    parser = argparse.ArgumentParser(description="Bounty Master Open-Source Live Sync Companion")
    parser.add_argument("--api", default=DEFAULT_API_URL, help="Optional Bounty Master Sync API URL")
    parser.add_argument("--interval", type=int, default=POLL_INTERVAL_SEC, help="Sync interval in seconds")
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

    print(f"Bounty Master Live Sync Companion v{VERSION} (MIT Open Source)")
    print("Zero memory reading • Watches SavedVariables\\BountyMaster.lua only.")
    sv_files = find_wow_saved_variables()
    if sv_files:
        for p in sv_files:
            print(f"  [Found] {p}")
    else:
        print("  [Waiting] No WoW _forever_ SavedVariables found yet — will keep checking...")

    seen_alerts = set()
    try:
        while True:
            sv_files = find_wow_saved_variables()
            for p in sv_files:
                sync_saved_vars_file(p, args.api, seen_alerts)
            time.sleep(max(3, args.interval))
    except KeyboardInterrupt:
        print("\nStopped Bounty Master Live Sync Companion.")


if __name__ == "__main__":
    main()

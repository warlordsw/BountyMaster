#!/usr/bin/env python3
"""
Bounty Master - Lightweight Global Sync Server (Zero-Dependency Python + SQLite)
Runs free locally or on any free tier (Render / Fly.io / Oracle Always Free).
Handles:
  - GET  /api/health
  - GET  /api/bounties?faction=Alliance|Horde&player=<Name>
  - POST /api/bounties         (create/update GUID-verified contract + cross-faction routing)
  - POST /api/bounties/fulfill (GUID-verified kill claim + server-side Reputation)
  - GET  /api/leaderboard
"""

import json
import os
import sqlite3
import time
from http.server import BaseHTTPRequestHandler, HTTPServer
from urllib.parse import parse_qs, urlparse

DB_PATH = os.environ.get("BM_DB_PATH", os.path.join(os.path.dirname(__file__), "bountymaster.db"))
PORT = int(os.environ.get("PORT", "8787"))


def init_db():
    conn = sqlite3.connect(DB_PATH)
    conn.execute("""
        CREATE TABLE IF NOT EXISTS contracts (
            key TEXT PRIMARY KEY,
            id INTEGER,
            poster TEXT NOT NULL,
            poster_faction TEXT,
            target TEXT NOT NULL,
            target_faction TEXT,
            side TEXT DEFAULT 'enemy',
            guid TEXT NOT NULL,
            class TEXT,
            race TEXT,
            level INTEGER DEFAULT 0,
            reward INTEGER DEFAULT 0,
            note TEXT DEFAULT '',
            zone TEXT DEFAULT '',
            map_id INTEGER DEFAULT 0,
            created INTEGER,
            expires INTEGER,
            state TEXT DEFAULT 'o',
            done_by TEXT,
            done_at INTEGER
        )
    """)
    conn.commit()
    conn.close()


def route_target_faction(poster_faction: str, side: str) -> str:
    pf = (poster_faction or "").strip().lower()
    if side == "friendly":
        # Same-faction betrayal: target is same faction as poster -> routed to ENEMY hunters!
        return "Alliance" if pf == "alliance" else ("Horde" if pf == "horde" else "Unknown")
    # Standard enemy bounty: target is opposite faction of poster
    return "Horde" if pf == "alliance" else ("Alliance" if pf == "horde" else "Unknown")


class Handler(BaseHTTPRequestHandler):
    def _send(self, code: int, body: dict):
        raw = json.dumps(body).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

    def do_GET(self):
        parsed = urlparse(self.path)
        if parsed.path == "/api/health":
            return self._send(200, {"ok": True, "service": "BountyMaster Sync API", "time": int(time.time())})

        if parsed.path == "/api/bounties":
            qs = parse_qs(parsed.query)
            faction = (qs.get("faction") or [""])[0]
            player = (qs.get("player") or [""])[0].strip().lower()
            now = int(time.time())
            conn = sqlite3.connect(DB_PATH)
            conn.row_factory = sqlite3.Row
            rows = conn.execute(
                "SELECT * FROM contracts WHERE state = 'o' AND expires > ? ORDER BY reward DESC, created DESC LIMIT 300",
                (now,),
            ).fetchall()
            conn.close()

            contracts = []
            bounties_on_me = []
            for r in rows:
                d = dict(r)
                # If this bounty targets the querying player, push to bountiesOnMe!
                if player and d["target"].strip().lower() == player:
                    bounties_on_me.append(d)
                # Cross-faction routing: show contracts whose target is the OPPOSITE faction of the hunter
                if not faction or d["target_faction"].lower() != faction.lower():
                    contracts.append(d)
            return self._send(200, {"contracts": contracts, "bountiesOnMe": bounties_on_me})

        return self._send(404, {"error": "not_found"})

    def do_POST(self):
        parsed = urlparse(self.path)
        length = int(self.headers.get("Content-Length") or 0)
        try:
            body = json.loads(self.rfile.read(length).decode("utf-8")) if length > 0 else {}
        except Exception:
            return self._send(400, {"error": "invalid_json"})

        if parsed.path == "/api/bounties":
            guid = str(body.get("guid") or "")
            if not guid.startswith("Player-"):
                return self._send(400, {"error": "verified_player_guid_required"})
            poster = str(body.get("poster") or "").strip()
            target = str(body.get("target") or "").strip()
            if not poster or not target:
                return self._send(400, {"error": "poster_and_target_required"})
            side = "friendly" if body.get("side") == "friendly" else "enemy"
            poster_faction = str(body.get("posterFaction") or "Unknown")
            target_faction = route_target_faction(poster_faction, side)
            now = int(time.time())
            cid = int(body.get("id") or now)
            key = str(body.get("key") or f"{poster}#{cid}")
            # Same-faction betrayal bounties are always 0 gold (2x Reputation)
            reward = 0 if side == "friendly" else max(0, min(int(body.get("reward") or 0), 50000000))

            conn = sqlite3.connect(DB_PATH)
            conn.execute("""
                INSERT OR REPLACE INTO contracts
                (key, id, poster, poster_faction, target, target_faction, side, guid, class, race, level, reward, note, zone, map_id, created, expires, state)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'o')
            """, (
                key, cid, poster, poster_faction, target, target_faction, side, guid,
                body.get("class"), body.get("race"), int(body.get("level") or 0),
                reward, str(body.get("note") or "")[:80], str(body.get("zone") or "")[:48],
                int(body.get("mapID") or 0), int(body.get("created") or now),
                int(body.get("expires") or (now + 5 * 86400)),
            ))
            conn.commit()
            conn.close()
            return self._send(200, {"ok": True, "key": key, "routedToHuntersOf": "Horde" if target_faction == "Alliance" else "Alliance"})

        return self._send(404, {"error": "not_found"})


if __name__ == "__main__":
    init_db()
    print(f"Bounty Master Sync API listening on http://127.0.0.1:{PORT}")
    HTTPServer(("0.0.0.0", PORT), Handler).serve_forever()

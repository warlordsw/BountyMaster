# Bounty Master — Global World PvP Bounty Board for WoW: Forever

> **Website & Downloads:** https://warlordsw.github.io/BountyMaster/  
> **Target Client:** World of Warcraft: Forever (`Interface: 16001`)  
> **License:** MIT (100% Free & Open Source)

**Bounty Master** is a guildless, global World PvP bounty board crafted specifically for **World of Warcraft: Forever** with custom forged textures, GUID-verified kills, 1-click Mailbox payouts, 2-strike anti-scam enforcement, a Global Reputation Leaderboard, and optional open-source **Live Sync** for offline global persistence and Cross-Faction (`2× Rep`) betrayal contracts.

---

## Highlights

- **Guildless Global Board (`/bm`)** — Dedicated `#BountyMaster` channel (with its own bottom-left chat tab, never touching `/1 General` or `/2 Trade`) + silent peer-to-peer mesh.
- **Zero-Typing Verified Targets** — Targets require a real `Player-GUID` from live targeting, nearby enemy sighting, or automatic `PLAYER_DEAD` killer capture.
- **1-Click Mailbox Payouts & 2-Strike Law** — Opening any Mailbox pops up a **Payout Due** panel with 1-click auto-fill. Unpaid bounties over 3 days trigger Strike 1 (posting locked + `-50 Rep`); a 2nd offense results in a permanent network ban.
- **Reputation & Global Leaderboard (`/bm lb`)** — Earn `+10 Rep` for gold bounty kills, `+20 Rep (2×)` for Honor/Cross-Faction kills, and `+15 Trust Rep` for verified payouts (`>= 1g`), protected by 24h anti-farming cooldowns and GUID anti-cheat.
- **Cinematic Kill FX (`/bm fx`)** — Animated assassin's dagger & crimson slash overlay with live Hunter vs. Target portraits.
- **Optional Open-Source Live Sync Companion (`companion/`)** — Unlocks 24/7 offline global persistence, instant desktop **"WANTED! BOUNTY ON YOUR HEAD!"** overlay alerts, and **Cross-Faction Betrayal Bounties (`2× Rep`)** using `SavedVariables` only (zero memory reading, 100% Blizzard ToS compliant).

---

## Repository Structure

| Path | Description |
|---|---|
| `BountyMaster/` | Complete WoW: Forever (`16001`) AddOn (Lua + XML + original procedural RGBA TGA textures) |
| `docs/` | Official GitHub Pages showcase & download website (`https://warlordsw.github.io/BountyMaster/`) |
| `companion/` | Open-source Python Live Sync Companion (`SavedVariables` bridge + transparent WANTED overlay) |
| `server/` | Lightweight zero-dependency Python + SQLite Cross-Faction Sync API |
| `scripts/deploy.ps1` | Local Windows deploy script copying `BountyMaster/` to WoW `_forever_\Interface\AddOns\` |
| `.github/workflows/` | Automated GitHub Pages deployment & transparent GitHub Actions Release builder (`.zip` + `.exe` + SHA256) |

---

## Quick Install

1. Download **`BountyMaster-Addon.zip`** from [Releases](https://github.com/warlordsw/BountyMaster/releases) (or clone this repo).
2. Copy `BountyMaster/` into `World of Warcraft\_forever_\Interface\AddOns\BountyMaster\`.
3. In-game, type `/bm` to open the board, `/bm demo` to preview all features, or `/bm companion` to see Live Sync details.

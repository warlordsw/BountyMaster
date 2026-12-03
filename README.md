# Bounty Master — Global World PvP Bounty Board for WoW: Forever

[![VirusTotal Report](https://img.shields.io/badge/VirusTotal-View%20v1.5.4%20Scan%20Report-394EFF?style=for-the-badge&logo=virustotal&logoColor=white)](https://www.virustotal.com/gui/file/149d22aa0185c387fd0f9da12a789e2e7d0ced32064ebf6bff7122dc6ca5f4e9)
[![Latest Release](https://img.shields.io/github/v/release/warlordsw/BountyMaster?style=for-the-badge&color=d4a84b&label=Release)](https://github.com/warlordsw/BountyMaster/releases/latest)
[![License: MIT](https://img.shields.io/badge/License-MIT%20Open%20Source-38b27a?style=for-the-badge)](LICENSE)
[![Blizzard ToS Safe](https://img.shields.io/badge/Memory%20Reading-Zero%20%28ToS%20Safe%29-2ea44f?style=for-the-badge)](#security--virustotal-verification)

> **Website & Downloads:** https://warlordsw.github.io/BountyMaster/  
> **Target Client:** World of Warcraft: Forever (`Interface: 16001`)  
> **License:** MIT (100% Free & Open Source)

---

## Security & VirusTotal Verification

Every release of **`BountyMaster-Companion.exe`** is compiled transparently from public source ([`companion/bountymaster_sync.py`](companion/bountymaster_sync.py)) inside **GitHub Actions** ([`.github/workflows/release.yml`](.github/workflows/release.yml)) — never on a private machine — with public `SHA256SUMS.txt` checksums.

| Artifact (`v1.5.4`) | SHA-256 | VirusTotal Report |
|---|---|---|
| **`BountyMaster-Companion.exe`** | `149d22aa0185c387fd0f9da12a789e2e7d0ced32064ebf6bff7122dc6ca5f4e9` | [View Live VirusTotal Scan](https://www.virustotal.com/gui/file/149d22aa0185c387fd0f9da12a789e2e7d0ced32064ebf6bff7122dc6ca5f4e9) |
| **`BountyMaster-Addon.zip`** | `dfae861620a2334f94f77c2776a7772bb41addea130d8b11e6c65eb157ecf2d3` | [View Live VirusTotal Scan](https://www.virustotal.com/gui/file/dfae861620a2334f94f77c2776a7772bb41addea130d8b11e6c65eb157ecf2d3) |

> **Why might Windows SmartScreen or a minor AV engine warn on first run?**  
> `BountyMaster-Companion.exe` is an unsigned, free open-source Python app packaged with **PyInstaller (`--onefile`)**. Unsigned PyInstaller binaries commonly trigger Windows SmartScreen ("Unknown publisher") or occasional generic heuristic/AI false positives on minor AV engines until code-signing reputation builds.
>
> - **Zero Memory Reading / Zero Injection:** The Companion only reads/writes WoW `SavedVariables` + `Core/CompanionData.lua` (same model as Raider.IO / TSM) and watches your WoW `Screenshots` folder for kill-proof barcodes.
> - **Verify Yourself:** Check the SHA-256 locally in PowerShell (`Get-FileHash BountyMaster-Companion.exe -Algorithm SHA256`), inspect every line of [`companion/bountymaster_sync.py`](companion/bountymaster_sync.py), or run directly from source without any `.exe`:
>   ```powershell
>   pip install pystray pillow
>   python companion/bountymaster_sync.py
>   ```

---

**Bounty Master** is a guildless, global World PvP bounty board crafted specifically for **World of Warcraft: Forever** with custom forged textures, GUID-verified kills, zero-reload optical barcode kill proofs, 1-click Layer Hopping, 1-click Mailbox payouts, 2-strike anti-scam enforcement, a Global Reputation Leaderboard, and an open-source **Live Sync Companion** powered by Cloudflare Workers + D1 + R2.

## Highlights

- **Guildless Global Board (`/bm`)** — Dedicated `#BountyMaster` channel (with its own bottom-left chat tab, never touching `/1 General` or `/2 Trade`) + silent peer-to-peer mesh + live global Cloudflare R2/D1 sync.
- **Zero-Typing Verified Targets & Fair Limits** — Targets require a real `Player-GUID` from live targeting, nearby sighting, or automatic `PLAYER_DEAD` killer capture. Max **2 active bounties** per poster; **24h expiry** for enemy bounties and **3-day expiry** for same-faction marks.
- **Zero-Reload Optical Barcode Kill Proofs** — After slaying a target, Bounty Hunters click the corpse for a verified watermarked proof photo uploaded to R2 CDN. Anyone can click **`VIEW KILL SCREENSHOT`** to open the zoomed proof Always-On-Top over WoW with **zero `/reload`** and **zero memory reading**.
- **Layer Hunter & 1-Click Layer Hop (`+2 Rep`)** — Auto-detects layers, tracks crowd-sourced sightings + World Map pins, and lets Bounty Hunters in the target's zone request a direct 1-click Layer Hop invite from the poster/spotter.
- **1-Click Mailbox Payouts & 2-Strike Law** — Opening any Mailbox pops up a **Payout Due** panel with 1-click auto-fill. Unpaid bounties over 3 days trigger Strike 1 (posting locked + `-50 Rep`); a 2nd offense results in a permanent network ban.
- **Reputation & Global Leaderboard (`/bm lb`)** — Earn `+10 Rep` for gold bounty kills, `+20 Rep (2×)` for Honor / Cross-Faction kills, `+15 Trust Rep` for verified payouts (`>= 1g`), and `+2 Rep` for Layer Hop assists, protected by 24h anti-farming cooldowns.
- **Cinematic Kill FX (`/bm fx`)** — Animated assassin's dagger & crimson slash overlay with live Bounty Hunter vs. Target portraits.
- **Zero-ZIP Live Sync Companion (`companion/`)** — Running `BountyMaster-Companion.exe` automatically installs & updates the WoW AddOn, syncs global contracts & proofs via R2 CDN, and displays transparent **"WANTED! BOUNTY ON YOUR HEAD!"** alerts.

---

## Repository Structure

| Path | Description |
|---|---|
| `BountyMaster/` | Complete WoW: Forever (`16001`) AddOn (Lua + XML + bundled PT Sans font + original procedural RGBA TGA textures) |
| `docs/` | Official GitHub Pages showcase & download website (`https://warlordsw.github.io/BountyMaster/`) |
| `companion/` | Open-source Python Live Sync Companion (Zero-ZIP AddOn auto-installer, SHA256 auto-updater, R2 CDN sync, optical barcode proof viewer, WANTED overlay) |
| `server/cloudflare/` | Production Cloudflare Workers + D1 + R2 Global Sync API & Static CDN backend |
| `scripts/deploy.ps1` | Local Windows deploy script copying `BountyMaster/` to WoW `_forever_\Interface\AddOns\` |
| `.github/workflows/` | Automated GitHub Pages deployment & transparent GitHub Actions Release builder (`.zip` + `.exe` + `SHA256SUMS.txt`) |

---

## Quick Install

### Option A — 1-Click Automatic Setup (Recommended)
1. Download **`BountyMaster-Companion.exe`** from [Latest Release](https://github.com/warlordsw/BountyMaster/releases/latest) (verify via [VirusTotal](https://www.virustotal.com/gui/file/149d22aa0185c387fd0f9da12a789e2e7d0ced32064ebf6bff7122dc6ca5f4e9) & `SHA256SUMS.txt`).
2. Launch it — it automatically detects WoW: Forever and installs/updates the `BountyMaster` AddOn for you.
3. In-game, type `/bm` to open the board or `/bm demo` to preview all features.

### Option B — AddOn Only (Manual ZIP)
1. Download **`BountyMaster-Addon.zip`** from [Releases](https://github.com/warlordsw/BountyMaster/releases/latest).
2. Extract `BountyMaster/` into `World of Warcraft\_forever_\Interface\AddOns\BountyMaster\`.
3. In-game, type `/bm` to open the board, `/bm demo` to preview all features, or `/bm companion` to see Live Sync details.

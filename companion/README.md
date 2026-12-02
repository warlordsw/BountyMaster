# Bounty Master — Live Sync Companion (100% Open Source)

This lightweight Python companion connects the **Bounty Master** WoW: Forever addon to the global sync network without touching WoW's memory or automating gameplay (the exact same `SavedVariables` architecture used by TradeSkillMaster and Raider.IO).

## What It Unlocks
- **24/7 Offline-Persistent Global Board** — contracts stay live even if posters log out.
- **Instant Desktop "WANTED!" Overlay** — know the exact second a bounty is placed on your head.
- **Cross-Faction Betrayal Bounties (`2× Rep`)** — mark a same-faction player so enemy-faction hunters can collect `+20 Rep`.

## Run Directly From Source (Zero `.exe` Required)
Requires Python 3.9+ (uses only Python's standard library — **zero pip packages** needed!):

```bash
python bountymaster_sync.py
```

Preview the transparent **"WANTED! BOUNTY ON YOUR HEAD!"** desktop overlay anytime:

```bash
python bountymaster_sync.py --test-overlay
```

## Security Guarantee
Read `bountymaster_sync.py` top to bottom — it is ~220 lines of plain standard-library Python. It only reads/writes `WTF\Account\<ACCOUNT>\SavedVariables\BountyMaster.lua`.

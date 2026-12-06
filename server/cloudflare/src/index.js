/**
 * Bounty Master — Free-Tier Global Cross-Faction Sync API (Cloudflare Workers + D1)
 * MIT License — 100% Open Source
 *
 * Routes:
 *   GET  /api/health
 *   GET  /api/bounties?faction=Alliance|Horde&player=<Name>
 *   GET  /api/leaderboard
 *   POST /api/events   (batch POST / FULFILL / PAID / WITHDRAW)
 */

const MAX_REWARD_COPPER = 5000 * 10000; // 5000g cap
const MAX_OPEN_PER_POSTER = 2;
const MAX_HUNTERS = 10;
const JOB_DURATION_SEC = 3600;          // 1 hour hunt limit
const JOB_RETRY_CD_SEC = 900;           // 15 minute retry cooldown after timeout
const DAY_SEC = 86400;
const REP_KILL = 10;
const REP_DOUBLE = 20;
const REP_PAID = 15;
const MIN_PAYOUT_FOR_REP = 10000; // 1g

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type",
};

function json(data, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { "Content-Type": "application/json; charset=utf-8", ...CORS },
  });
}

function cleanStr(v, maxLen = 80) {
  return String(v ?? "")
    .replace(/[\x00-\x1f|;]/g, " ")
    .trim()
    .slice(0, maxLen);
}

function normFaction(f) {
  const s = String(f ?? "").trim().toLowerCase();
  if (s === "alliance") return "Alliance";
  if (s === "horde") return "Horde";
  return "Unknown";
}

function oppositeFaction(f) {
  const nf = normFaction(f);
  if (nf === "Alliance") return "Horde";
  if (nf === "Horde") return "Alliance";
  return "Unknown";
}

function computeTargetFaction(posterFaction, side) {
  const pf = normFaction(posterFaction);
  if (side === "friendly") {
    // Same-faction betrayal: target belongs to poster's OWN faction -> routed to enemy-faction hunters!
    return pf;
  }
  return oppositeFaction(pf);
}

function parseHunters(raw, now) {
  let obj = {};
  try {
    obj = raw ? JSON.parse(raw) : {};
  } catch {
    obj = {};
  }
  if (!obj || typeof obj !== "object") obj = {};
  // Lazily expire timed-out active jobs
  for (const h of Object.values(obj)) {
    if (h && h.state === "active" && (h.expiresAt || 0) <= now) {
      h.state = "failed_timeout";
      h.failReason = "timeout";
      h.failedAt = h.expiresAt || now;
    }
  }
  return obj;
}

function safeProofR2Key(contractKey) {
  const clean = String(contractKey ?? "proof")
    .replace(/[^A-Za-z0-9._-]+/g, "_")
    .replace(/^_+|_+$/g, "")
    .slice(0, 80);
  return `proofs/${clean || "proof"}.jpg`;
}

function base64ToBytes(b64) {
  const bin = atob(b64);
  const bytes = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) {
    bytes[i] = bin.charCodeAt(i);
  }
  return bytes;
}

function serializeContract(r, now = Math.floor(Date.now() / 1000)) {
  const proofPath =
    typeof r.proof_image === "string" && r.proof_image.startsWith("r2:")
      ? r.proof_image.slice(3)
      : undefined;
  const seen =
    (r.seen_at || 0) > 0
      ? {
          by: r.seen_by || "Bounty Hunter",
          zone: r.seen_zone || r.zone || "",
          sub: r.seen_sub || "",
          m: r.map_id || 0,
          x: r.seen_x || 0,
          y: r.seen_y || 0,
          layerID: r.layer_id || 0,
          layerNum: r.layer_num || 0,
          t: r.seen_at,
        }
      : undefined;
  return {
    key: r.key,
    id: r.id,
    poster: r.poster,
    posterFaction: r.poster_faction,
    target: r.target,
    targetFaction: r.target_faction,
    side: r.side,
    guid: r.guid,
    class: r.class || undefined,
    race: r.race || undefined,
    level: r.level || 0,
    reward: r.reward || 0,
    note: r.note || "",
    zone: r.zone || "",
    mapID: r.map_id || 0,
    layerId: r.layer_id || 0,
    layerNum: r.layer_num || 0,
    seen,
    created: r.created,
    expires: r.expires,
    state: r.state,
    doneBy: r.done_by || undefined,
    doneAt: r.done_at || undefined,
    paidAt: r.paid_at || undefined,
    proofPhoto: Boolean(r.proof_image),
    proofPath,
    hunters: parseHunters(r.hunters_json, now),
    updated: r.updated,
  };
}

async function upsertLayerScout(db, name, faction, layerId, layerNum, now) {
  const cleanName = cleanStr(name, 40);
  const lid = Math.max(0, Math.floor(Number(layerId) || 0));
  const lnum = Math.max(0, Math.min(500, Math.floor(Number(layerNum) || 0)));
  if (!cleanName || (lid <= 0 && lnum <= 0)) return;
  try {
    await db
      .prepare(
        `INSERT INTO layer_scouts (player_lower, name, faction, layer_id, layer_num, updated)
         VALUES (?, ?, ?, ?, ?, ?)
         ON CONFLICT(player_lower) DO UPDATE SET
           name = excluded.name,
           faction = CASE WHEN excluded.faction != 'Unknown' THEN excluded.faction ELSE layer_scouts.faction END,
           layer_id = CASE WHEN excluded.layer_id > 0 THEN excluded.layer_id ELSE layer_scouts.layer_id END,
           layer_num = CASE WHEN excluded.layer_num > 0 THEN excluded.layer_num ELSE layer_scouts.layer_num END,
           updated = excluded.updated`
      )
      .bind(cleanName.toLowerCase(), cleanName, normFaction(faction), lid, lnum, now)
      .run();
  } catch {
    // Non-fatal
  }
}

async function publishBoardSnapshot(db, bucket, now) {
  if (!bucket) return false;
  const cutoff14d = now - 14 * DAY_SEC;
  const scoutCutoff = now - 1800; // active layer scouts from last 30 minutes

  // Mark any expired open contracts as 'e' before publishing board.json
  await db
    .prepare("UPDATE contracts SET state = 'e', updated = ? WHERE state = 'o' AND expires > 0 AND expires <= ?")
    .bind(now, now)
    .run();

  // Ensure every active/recent poster has at least an Initiate (0 Rep) row in the global leaderboard
  await db
    .prepare(
      `INSERT OR IGNORE INTO leaderboard (player_lower, name, faction, class, level, rep, kills, double_kills, paid, strikes, banned, updated)
       SELECT poster_lower, MAX(poster), MAX(poster_faction), NULL, 0, 0, 0, 0, 0, 0, 0, MAX(updated)
       FROM contracts
       WHERE poster_lower != '' AND state IN ('o', 'd', 'p')
       GROUP BY poster_lower`
    )
    .run()
    .catch(() => {});

  const [openRows, compRows, lbRows, scoutRows] = await Promise.all([
    db
      .prepare(
        `SELECT * FROM contracts
         WHERE state = 'o' AND (expires = 0 OR expires > ?)
         ORDER BY reward DESC, created DESC LIMIT 300`
      )
      .bind(now)
      .all(),
    db
      .prepare(
        `SELECT * FROM contracts
         WHERE state IN ('d', 'p') AND updated >= ?
         ORDER BY updated DESC LIMIT 250`
      )
      .bind(cutoff14d)
      .all(),
    db
      .prepare(
        `SELECT name, faction, class, level, rep, kills, double_kills, paid, strikes, banned, updated
         FROM leaderboard ORDER BY rep DESC, kills DESC LIMIT 100`
      )
      .all(),
    db
      .prepare(
        `SELECT name, faction, layer_id, layer_num, updated
         FROM layer_scouts WHERE updated >= ? ORDER BY updated DESC LIMIT 120`
      )
      .bind(scoutCutoff)
      .all()
      .catch(() => ({ results: [] })),
  ]);

  const snapshot = {
    ok: true,
    version: 2,
    updatedAt: now,
    contracts: (openRows.results || []).map((r) => serializeContract(r, now)),
    completed: (compRows.results || []).map((r) => serializeContract(r, now)),
    leaderboard: (lbRows.results || []).map((r) => ({
      name: r.name,
      faction: r.faction,
      class: r.class || undefined,
      level: r.level || 0,
      rep: r.rep || 0,
      kills: r.kills || 0,
      doubleKills: r.double_kills || 0,
      paid: r.paid || 0,
      strikes: r.strikes || 0,
      updated: r.updated,
    })),
    layerScouts: (scoutRows.results || []).map((r) => ({
      name: r.name,
      faction: r.faction,
      layerId: r.layer_id || 0,
      layerNum: r.layer_num || 0,
      updated: r.updated,
    })),
  };

  await bucket.put("board.json", JSON.stringify(snapshot), {
    httpMetadata: {
      contentType: "application/json; charset=utf-8",
      cacheControl: "public, max-age=5",
    },
  });

  // Opportunistically prune proof images older than 14 days so R2 & D1 stay tiny forever
  try {
    const oldProofs = await db
      .prepare("SELECT key, proof_image FROM contracts WHERE state IN ('d','p','x','e') AND proof_image IS NOT NULL AND updated < ? LIMIT 25")
      .bind(cutoff14d)
      .all();
    for (const row of oldProofs.results || []) {
      if (typeof row.proof_image === "string" && row.proof_image.startsWith("r2:")) {
        await bucket.delete(row.proof_image.slice(3)).catch(() => {});
      }
      await db.prepare("UPDATE contracts SET proof_image = NULL WHERE key = ?").bind(row.key).run();
    }
  } catch {
    // Non-fatal cleanup
  }
  return true;
}

async function checkAndSetCooldown(db, cdKey, now) {
  const row = await db.prepare("SELECT last_ts FROM rep_cooldowns WHERE cd_key = ?").bind(cdKey).first();
  if (row && now - row.last_ts < DAY_SEC) {
    return false;
  }
  await db
    .prepare("INSERT OR REPLACE INTO rep_cooldowns (cd_key, last_ts) VALUES (?, ?)")
    .bind(cdKey, now)
    .run();
  return true;
}

async function awardRep(db, { name, faction, cls, level, deltaRep, incKill, incDouble, incPaid, now }) {
  const cleanName = cleanStr(name, 40);
  if (!cleanName) return;
  const key = cleanName.toLowerCase();
  const existing = await db.prepare("SELECT * FROM leaderboard WHERE player_lower = ?").bind(key).first();
  if (!existing) {
    await db
      .prepare(
        `INSERT INTO leaderboard (player_lower, name, faction, class, level, rep, kills, double_kills, paid, strikes, banned, updated)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 0, 0, ?)`
      )
      .bind(
        key,
        cleanName,
        normFaction(faction),
        cleanStr(cls || "", 20) || null,
        Math.max(0, Math.min(80, Number(level) || 0)),
        Math.max(0, deltaRep),
        incKill ? 1 : 0,
        incDouble ? 1 : 0,
        incPaid ? 1 : 0,
        now
      )
      .run();
  } else {
    await db
      .prepare(
        `UPDATE leaderboard
         SET name = ?,
             faction = CASE WHEN ? != 'Unknown' THEN ? ELSE faction END,
             class = COALESCE(NULLIF(?, ''), class),
             level = CASE WHEN ? > level THEN ? ELSE level END,
             rep = MAX(0, rep + ?),
             kills = kills + ?,
             double_kills = double_kills + ?,
             paid = paid + ?,
             updated = ?
         WHERE player_lower = ?`
      )
      .bind(
        cleanName,
        normFaction(faction),
        normFaction(faction),
        cleanStr(cls || "", 20),
        Math.max(0, Math.min(80, Number(level) || 0)),
        Math.max(0, Math.min(80, Number(level) || 0)),
        deltaRep,
        incKill ? 1 : 0,
        incDouble ? 1 : 0,
        incPaid ? 1 : 0,
        now,
        key
      )
      .run();
  }
}

async function handlePostEvent(db, ev, now) {
  const d = ev.data || {};
  const guid = cleanStr(d.guid, 64);
  if (!guid.startsWith("Player-")) return { ok: false, error: "guid_required" };

  const poster = cleanStr(d.poster || ev.player, 40);
  const target = cleanStr(d.target, 40);
  if (!poster || !target) return { ok: false, error: "missing_names" };
  if (poster.toLowerCase() === target.toLowerCase()) return { ok: false, error: "self_bounty" };

  // Check if poster is permanently banned
  const banRow = await db
    .prepare("SELECT banned FROM leaderboard WHERE player_lower = ?")
    .bind(poster.toLowerCase())
    .first();
  if (banRow && banRow.banned === 1) return { ok: false, error: "poster_banned" };

  const side = d.side === "friendly" ? "friendly" : "enemy";
  const posterFaction = normFaction(ev.faction || d.posterFaction);
  const targetFaction = computeTargetFaction(posterFaction, side);
  const id = Number(d.id) || now;
  const key = cleanStr(d.key || `${poster}#${id}`, 64);

  // Max active open contracts per poster
  const cntRow = await db
    .prepare("SELECT COUNT(*) AS cnt FROM contracts WHERE poster_lower = ? AND state = 'o' AND (expires = 0 OR expires > ?) AND key != ?")
    .bind(poster.toLowerCase(), now, key)
    .first();
  if (cntRow && cntRow.cnt >= MAX_OPEN_PER_POSTER) return { ok: false, error: "poster_cap_reached" };

  // Same-faction betrayal bounties ALWAYS carry 0 gold (cross-faction mail impossible -> 2x Reputation!)
  const reward = side === "friendly" ? 0 : Math.max(0, Math.min(Math.floor(Number(d.reward) || 0), MAX_REWARD_COPPER));
  const created = Math.min(now + 60, Math.max(now - 30 * DAY_SEC, Number(d.created) || now));
  // Fixed durations anchored strictly to original `created` timestamp (never extended on POST replays!):
  // 24h for Enemy World PvP bounties, 3 days (72h) for Same-Faction Marks
  const ttlSec = side === "friendly" ? 3 * DAY_SEC : DAY_SEC;
  const expires = created + ttlSec;
  if (expires <= now) {
    // Already-expired replay from an older Companion — ack cleanly without reviving/extending the contract
    return { ok: true, skipped: "expired" };
  }

  const layerId = Math.max(0, Math.floor(Number(d.layerId || d.layerID) || 0));
  const layerNum = Math.max(0, Math.min(500, Math.floor(Number(d.layerNum) || 0)));
  const seenX = Math.max(0, Math.min(1000, Math.floor(Number(d.seenX) || 0)));
  const seenY = Math.max(0, Math.min(1000, Math.floor(Number(d.seenY) || 0)));
  const seenSub = cleanStr(d.seenSub || "", 48);
  const hasInitPos = seenX > 0 && seenY > 0;

  await db
    .prepare(
      `INSERT INTO contracts
       (key, id, poster, poster_lower, poster_faction, target, target_lower, target_faction, side, guid, class, race, level, reward, note, zone, map_id, layer_id, layer_num, seen_zone, seen_sub, seen_x, seen_y, seen_by, seen_at, realm, created, expires, state, updated)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'o', ?)
       ON CONFLICT(key) DO UPDATE SET
         reward = excluded.reward,
         note = excluded.note,
         zone = excluded.zone,
         map_id = excluded.map_id,
         layer_id = CASE WHEN excluded.layer_id > 0 THEN excluded.layer_id ELSE contracts.layer_id END,
         layer_num = CASE WHEN excluded.layer_num > 0 THEN excluded.layer_num ELSE contracts.layer_num END,
         seen_zone = CASE WHEN excluded.seen_at > contracts.seen_at THEN excluded.seen_zone ELSE contracts.seen_zone END,
         seen_sub = CASE WHEN excluded.seen_at > contracts.seen_at THEN excluded.seen_sub ELSE contracts.seen_sub END,
         seen_x = CASE WHEN excluded.seen_at > contracts.seen_at THEN excluded.seen_x ELSE contracts.seen_x END,
         seen_y = CASE WHEN excluded.seen_at > contracts.seen_at THEN excluded.seen_y ELSE contracts.seen_y END,
         seen_by = CASE WHEN excluded.seen_at > contracts.seen_at THEN excluded.seen_by ELSE contracts.seen_by END,
         seen_at = CASE WHEN excluded.seen_at > contracts.seen_at THEN excluded.seen_at ELSE contracts.seen_at END,
         expires = CASE WHEN contracts.expires > 0 THEN MIN(contracts.expires, excluded.expires) ELSE excluded.expires END,
         updated = excluded.updated
       WHERE contracts.state = 'o'`
    )
    .bind(
      key,
      id,
      poster,
      poster.toLowerCase(),
      posterFaction,
      target,
      target.toLowerCase(),
      targetFaction,
      side,
      guid,
      cleanStr(d.class || "", 20) || null,
      cleanStr(d.race || "", 24) || null,
      Math.max(0, Math.min(80, Number(d.level) || 0)),
      reward,
      cleanStr(d.note || "", 80),
      cleanStr(d.zone || "", 48),
      Math.max(0, Number(d.mapID) || 0),
      layerId,
      layerNum,
      hasInitPos ? cleanStr(d.zone || "", 48) : "",
      hasInitPos ? seenSub : "",
      hasInitPos ? seenX : 0,
      hasInitPos ? seenY : 0,
      hasInitPos ? poster : "",
      hasInitPos ? created : 0,
      cleanStr(ev.realm || "", 40),
      created,
      expires,
      now
    )
    .run();

  if (layerId > 0 || layerNum > 0) {
    await upsertLayerScout(db, poster, posterFaction, layerId, layerNum, now);
  }

  // Register active poster in the global leaderboard (0 Rep Initiate if new, preserves existing Rep/stats)
  await awardRep(db, {
    name: poster,
    faction: posterFaction,
    cls: d.posterClass || "",
    level: Number(d.posterLevel) || 0,
    deltaRep: 0,
    incKill: false,
    incDouble: false,
    incPaid: false,
    now,
  });

  return { ok: true, key, targetFaction, routedToHuntersOf: oppositeFaction(targetFaction) };
}

async function handleSightingEvent(db, ev, now) {
  const d = ev.data || {};
  const key = cleanStr(d.key, 64);
  const by = cleanStr(d.by || ev.player, 40);
  if (!key || !by) return { ok: false, error: "missing_sighting_fields" };

  const c = await db.prepare("SELECT key, state, seen_at FROM contracts WHERE key = ? AND state = 'o'").bind(key).first();
  if (!c) return { ok: false, error: "contract_not_open" };

  const at = Math.min(now + 30, Math.max(now - 600, Math.floor(Number(d.at) || now)));
  if ((c.seen_at || 0) >= at) return { ok: true, skippedStale: true };

  const zone = cleanStr(d.zone || "", 48);
  const sub = cleanStr(d.sub || "", 48);
  const mapId = Math.max(0, Math.floor(Number(d.mapID) || 0));
  const x = Math.max(0, Math.min(1000, Math.floor(Number(d.x) || 0)));
  const y = Math.max(0, Math.min(1000, Math.floor(Number(d.y) || 0)));
  const layerId = Math.max(0, Math.floor(Number(d.layerId || d.layerID) || 0));
  const layerNum = Math.max(0, Math.min(500, Math.floor(Number(d.layerNum) || 0)));

  await db
    .prepare(
      `UPDATE contracts
       SET zone = CASE WHEN ? != '' THEN ? ELSE zone END,
           map_id = CASE WHEN ? > 0 THEN ? ELSE map_id END,
           layer_id = CASE WHEN ? > 0 THEN ? ELSE layer_id END,
           layer_num = CASE WHEN ? > 0 THEN ? ELSE layer_num END,
           seen_zone = ?,
           seen_sub = ?,
           seen_x = ?,
           seen_y = ?,
           seen_by = ?,
           seen_at = ?,
           updated = ?
       WHERE key = ? AND state = 'o'`
    )
    .bind(zone, zone, mapId, mapId, layerId, layerId, layerNum, layerNum, zone, sub, x, y, by, at, now, key)
    .run();

  if (layerId > 0 || layerNum > 0) {
    await upsertLayerScout(db, by, ev.faction, layerId, layerNum, now);
  }
  return { ok: true, key, layerId, layerNum };
}

async function handleTakeJobEvent(db, ev, now) {
  const d = ev.data || {};
  const key = cleanStr(d.key, 64);
  const hunter = cleanStr(d.hunter || ev.player, 40);
  if (!key || !hunter) return { ok: false, error: "missing_fields" };

  const c = await db.prepare("SELECT * FROM contracts WHERE key = ? AND state = 'o' AND (expires = 0 OR expires > ?)").bind(key, now).first();
  if (!c) return { ok: false, error: "contract_not_open" };
  const hk = hunter.toLowerCase();
  if (hk === c.poster_lower || hk === c.target_lower) return { ok: false, error: "cannot_take_own" };

  const hunters = parseHunters(c.hunters_json, now);
  const ex = hunters[hk];

  // Respect the real client takenAt timestamp (clamped to [contract.created-60, now]) so a TAKE_JOB flushed
  // hours later on logout NEVER resurrects an already-timed-out hunt with a fresh 1-hour timer!
  const rawTakenAt = Math.floor(Number(d.takenAt) || 0);
  const minAllowedTaken = Math.max(0, (Number(c.created) || now) - 60);
  const takenAt = rawTakenAt > 0
    ? Math.min(now, Math.max(minAllowedTaken, rawTakenAt))
    : now;
  const expiresAt = takenAt + JOB_DURATION_SEC;

  if (ex && (Number(ex.takenAt) || 0) >= takenAt) {
    return { ok: true, skippedStale: true };
  }
  if (expiresAt <= now) {
    hunters[hk] = {
      name: hunter,
      class: cleanStr(d.class || "", 20) || undefined,
      level: Math.max(0, Math.min(80, Number(d.level) || 0)),
      takenAt,
      expiresAt,
      state: "failed_timeout",
      failReason: "timeout",
      failedAt: expiresAt,
    };
    await db
      .prepare("UPDATE contracts SET hunters_json = ?, updated = ? WHERE key = ?")
      .bind(JSON.stringify(hunters), now, key)
      .run();
    return { ok: true, key, alreadyTimedOut: true };
  }

  if (ex && ex.state === "active" && (ex.expiresAt || 0) > now) {
    return { ok: true, alreadyActive: true };
  }
  if (ex && ex.state === "failed_timeout" && ex.failedAt && takenAt - ex.failedAt < JOB_RETRY_CD_SEC) {
    return { ok: false, error: "retry_cooldown_15m" };
  }
  const activeCount = Object.values(hunters).filter((h) => h && h.state === "active" && (h.expiresAt || 0) > now).length;
  if (activeCount >= MAX_HUNTERS) {
    return { ok: false, error: "job_full_10" };
  }

  hunters[hk] = {
    name: hunter,
    class: cleanStr(d.class || "", 20) || undefined,
    level: Math.max(0, Math.min(80, Number(d.level) || 0)),
    takenAt,
    expiresAt,
    state: "active",
  };
  await db
    .prepare("UPDATE contracts SET hunters_json = ?, updated = ? WHERE key = ?")
    .bind(JSON.stringify(hunters), now, key)
    .run();

  // Register active bounty hunter in the global leaderboard (0 Rep Initiate if new, preserves existing Rep/stats)
  await awardRep(db, {
    name: hunter,
    faction: ev.faction || oppositeFaction(c.target_faction),
    cls: d.class || "",
    level: Number(d.level) || 0,
    deltaRep: 0,
    incKill: false,
    incDouble: false,
    incPaid: false,
    now,
  });

  return { ok: true, key, activeHunters: activeCount + 1 };
}

async function handleFulfillEvent(db, bucket, ev, now) {
  const d = ev.data || {};
  const key = cleanStr(d.key, 64);
  const victimGUID = cleanStr(d.victimGUID || d.guid, 64);
  const hunter = cleanStr(d.doneBy || ev.player, 40);
  const killerLevel = Math.max(0, Math.min(80, Number(d.killerLevel) || 0));

  if (!key || !victimGUID.startsWith("Player-") || !hunter) {
    return { ok: false, error: "invalid_fulfill_payload" };
  }

  const c = await db.prepare("SELECT * FROM contracts WHERE key = ?").bind(key).first();
  if (!c) return { ok: false, error: "contract_not_open" };
  if (c.guid !== victimGUID) return { ok: false, error: "guid_mismatch_spoof_rejected" };
  if (hunter.toLowerCase() === c.target_lower) return { ok: false, error: "self_kill_rejected" };

  let storedProofRef = null;
  if (typeof d.proofImage === "string" && d.proofImage.length > 100 && d.proofImage.length <= 240000) {
    if (bucket) {
      try {
        const r2Key = safeProofR2Key(key);
        const bytes = base64ToBytes(d.proofImage);
        await bucket.put(r2Key, bytes, {
          httpMetadata: {
            contentType: "image/jpeg",
            cacheControl: "public, max-age=1209600",
          },
        });
        storedProofRef = "r2:" + r2Key;
      } catch {
        storedProofRef = d.proofImage;
      }
    } else {
      storedProofRef = d.proofImage;
    }
  }

  // If already fulfilled by the same hunter without an image, allow late proof attachment idempotently
  if (c.state !== "o") {
    if ((c.state === "d" || c.state === "p") && c.done_by && c.done_by.toLowerCase() === hunter.toLowerCase() && !c.proof_image && storedProofRef) {
      await db.prepare("UPDATE contracts SET proof_image = ?, updated = ? WHERE key = ?").bind(storedProofRef, now, key).run();
      return { ok: true, key, state: c.state, proofAttached: true };
    }
    return { ok: false, error: "contract_not_open" };
  }

  if (c.level > 20 && killerLevel > 0 && killerLevel + 25 < c.level) {
    return { ok: false, error: "implausible_level_spoof_rejected" };
  }

  const isDouble = c.reward === 0 || c.side === "friendly";
  const noPhotoPenalty = Boolean(d.noPhotoPenalty) && !storedProofRef;
  const finalReward = noPhotoPenalty ? Math.floor((c.reward || 0) * 0.50) : (c.reward || 0);
  const nextState = finalReward > 0 ? "d" : "p";

  const hunters = parseHunters(c.hunters_json, now);
  for (const [hk, h] of Object.entries(hunters)) {
    if (!h) continue;
    if (hk === hunter.toLowerCase()) {
      h.state = "won";
    } else if (h.state === "active") {
      h.state = "failed_claimed";
      h.failReason = "claimed";
      h.failBy = hunter;
      h.failedAt = now;
    }
  }

  await db
    .prepare("UPDATE contracts SET state = ?, reward = ?, done_by = ?, done_at = ?, proof_image = COALESCE(?, proof_image), hunters_json = ?, updated = ? WHERE key = ? AND state = 'o'")
    .bind(nextState, finalReward, hunter, now, storedProofRef, JSON.stringify(hunters), now, key)
    .run();

  // Award server-authoritative Reputation (anti-farming: max 1 per hunter+target every 24h; 10% if no photo)
  let repAwarded = 0;
  if (hunter.toLowerCase() !== c.poster_lower) {
    const cdKey = `kill:${hunter.toLowerCase()}:${c.target_lower}`;
    const allowed = await checkAndSetCooldown(db, cdKey, now);
    if (allowed) {
      const baseRep = isDouble ? REP_DOUBLE : REP_KILL;
      repAwarded = noPhotoPenalty ? Math.max(1, Math.floor(baseRep * 0.50)) : baseRep;
      await awardRep(db, {
        name: hunter,
        faction: ev.faction || oppositeFaction(c.target_faction),
        cls: d.killerClass || "",
        level: killerLevel,
        deltaRep: repAwarded,
        incKill: true,
        incDouble: isDouble,
        incPaid: false,
        now,
      });
    }
  }

  return { ok: true, key, state: nextState, repAwarded, isDouble };
}

async function handlePaidEvent(db, ev, now) {
  const d = ev.data || {};
  const key = cleanStr(d.key, 64);
  const poster = cleanStr(d.poster || ev.player, 40);
  if (!key || !poster) return { ok: false, error: "missing_fields" };

  const c = await db.prepare("SELECT * FROM contracts WHERE key = ?").bind(key).first();
  if (!c || c.poster_lower !== poster.toLowerCase()) return { ok: false, error: "not_poster" };
  if (c.state !== "d") return { ok: true, alreadyPaid: true };

  await db
    .prepare("UPDATE contracts SET state = 'p', paid_at = ?, updated = ? WHERE key = ?")
    .bind(now, now, key)
    .run();

  let repAwarded = 0;
  if (c.reward >= MIN_PAYOUT_FOR_REP && c.done_by && c.done_by.toLowerCase() !== c.poster_lower) {
    const cdKey = `pay:${c.poster_lower}:${c.done_by.toLowerCase()}`;
    const allowed = await checkAndSetCooldown(db, cdKey, now);
    if (allowed) {
      repAwarded = REP_PAID;
      await awardRep(db, {
        name: poster,
        faction: ev.faction || c.poster_faction,
        cls: d.posterClass || "",
        level: 0,
        deltaRep: repAwarded,
        incKill: false,
        incDouble: false,
        incPaid: true,
        now,
      });
    }
  }
  return { ok: true, key, state: "p", repAwarded };
}

async function handleWithdrawEvent(db, ev, now) {
  const d = ev.data || {};
  const key = cleanStr(d.key, 64);
  const poster = cleanStr(d.poster || ev.player, 40);
  if (!key || !poster) return { ok: false, error: "missing_fields" };

  await db
    .prepare("UPDATE contracts SET state = 'x', updated = ? WHERE key = ? AND poster_lower = ? AND state = 'o'")
    .bind(now, key, poster.toLowerCase())
    .run();
  return { ok: true, key, state: "x" };
}

export default {
  async fetch(request, env) {
    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: CORS });
    }

    const url = new URL(request.url);
    const now = Math.floor(Date.now() / 1000);
    const db = env.DB;
    const bucket = env.PUBLIC_BUCKET || null;

    try {
      if (url.pathname === "/api/health" && request.method === "GET") {
        if (bucket && url.searchParams.get("publish") === "1") {
          await publishBoardSnapshot(db, bucket, now);
        }
        const stats = await db
          .prepare(
            `SELECT
               COUNT(*) AS total,
               SUM(CASE WHEN target_faction = 'Alliance' THEN 1 ELSE 0 END) AS alliance_targets,
               SUM(CASE WHEN target_faction = 'Horde' THEN 1 ELSE 0 END) AS horde_targets
             FROM contracts WHERE state = 'o' AND (expires = 0 OR expires > ?)`
          )
          .bind(now)
          .first();
        const lb = await db.prepare("SELECT COUNT(*) AS cnt FROM leaderboard").first();
        return json({
          ok: true,
          service: "BountyMaster Global Sync API",
          r2Enabled: Boolean(bucket),
          activeContracts: stats?.total || 0,
          allianceTargets: stats?.alliance_targets || 0,
          hordeTargets: stats?.horde_targets || 0,
          playersRanked: lb?.cnt || 0,
          time: now,
        });
      }

      if (url.pathname === "/api/bounties" && request.method === "GET") {
        // Expire only legacy contracts that have an explicit positive expiry
        await db.prepare("UPDATE contracts SET state = 'e', updated = ? WHERE state = 'o' AND expires > 0 AND expires <= ?").bind(now, now).run();

        const faction = normFaction(url.searchParams.get("faction"));
        const player = cleanStr(url.searchParams.get("player"), 40);
        const playerLower = player.toLowerCase();

        // 1. Open contracts: opposite-faction targets (huntable!) + same-faction warning marks (visible to own faction!)
        let openRows;
        if (faction !== "Unknown") {
          openRows = await db
            .prepare(
              `SELECT * FROM contracts
               WHERE state = 'o' AND (expires = 0 OR expires > ?) AND (target_faction != ? OR side = 'friendly')
               ORDER BY reward DESC, created DESC LIMIT 250`
            )
            .bind(now, faction)
            .all();
        } else {
          openRows = await db
            .prepare("SELECT * FROM contracts WHERE state = 'o' AND (expires = 0 OR expires > ?) ORDER BY reward DESC, created DESC LIMIT 250")
            .bind(now)
            .all();
        }

        // 2. Bounties placed ON this player's head + fulfilled proofs for bounties posted by this player
        let onMeRows = { results: [] };
        let myPostedRows = { results: [] };
        let proofRows = { results: [] };
        if (playerLower) {
          onMeRows = await db
            .prepare("SELECT * FROM contracts WHERE state = 'o' AND (expires = 0 OR expires > ?) AND target_lower = ? ORDER BY reward DESC")
            .bind(now, playerLower)
            .all();
          myPostedRows = await db
            .prepare("SELECT * FROM contracts WHERE poster_lower = ? AND state IN ('o','d','p') ORDER BY updated DESC LIMIT 50")
            .bind(playerLower)
            .all();
          proofRows = await db
            .prepare("SELECT key, poster, target, done_by, zone, reward, done_at, proof_image FROM contracts WHERE poster_lower = ? AND state IN ('d','p') AND proof_image IS NOT NULL ORDER BY done_at DESC LIMIT 10")
            .bind(playerLower)
            .all();
        }

        // 3. Global Cross-Faction Leaderboard (Top 100)
        const lbRows = await db
          .prepare("SELECT name, faction, class, level, rep, kills, double_kills, paid, strikes, banned, updated FROM leaderboard ORDER BY rep DESC, kills DESC LIMIT 100")
          .all();

        const contractsMap = new Map();
        for (const r of openRows.results || []) {
          const s = serializeContract(r, now);
          if (faction !== "Unknown" && s.targetFaction !== faction && s.side === "friendly") {
            s.side = "enemy";
          }
          contractsMap.set(r.key, s);
        }
        for (const r of myPostedRows.results || []) contractsMap.set(r.key, serializeContract(r, now));

        return json({
          ok: true,
          time: now,
          contracts: Array.from(contractsMap.values()),
          bountiesOnMe: (onMeRows.results || []).map(serializeContract),
          fulfilledProofs: (proofRows.results || []).map((r) => ({
            key: r.key,
            poster: r.poster,
            target: r.target,
            doneBy: r.done_by,
            zone: r.zone || "",
            reward: r.reward || 0,
            doneAt: r.done_at || 0,
            proofImage: r.proof_image,
          })),
          leaderboard: (lbRows.results || []).map((r) => ({
            name: r.name,
            faction: r.faction,
            class: r.class || undefined,
            level: r.level || 0,
            rep: r.rep || 0,
            kills: r.kills || 0,
            doubleKills: r.double_kills || 0,
            paid: r.paid || 0,
            strikes: r.strikes || 0,
            updated: r.updated,
          })),
        });
      }

      if (url.pathname === "/api/proof" && request.method === "GET") {
        const key = cleanStr(url.searchParams.get("key"), 64);
        if (!key) return json({ ok: false, error: "missing_key" }, 400);
        const row = await db
          .prepare("SELECT key, poster, target, done_by, zone, reward, done_at, proof_image FROM contracts WHERE key = ? AND proof_image IS NOT NULL")
          .bind(key)
          .first();
        if (!row) return json({ ok: false, error: "proof_not_found" }, 404);
        let proofImage = row.proof_image;
        let proofPath;
        if (typeof proofImage === "string" && proofImage.startsWith("r2:")) {
          proofPath = proofImage.slice(3);
          proofImage = undefined;
        }
        return json({
          ok: true,
          key: row.key,
          poster: row.poster,
          target: row.target,
          doneBy: row.done_by,
          zone: row.zone || "",
          reward: row.reward || 0,
          doneAt: row.done_at || 0,
          proofPath,
          proofImage,
        });
      }

      if (url.pathname === "/api/leaderboard" && request.method === "GET") {
        const lbRows = await db
          .prepare("SELECT name, faction, class, level, rep, kills, double_kills, paid, strikes, updated FROM leaderboard ORDER BY rep DESC, kills DESC LIMIT 100")
          .all();
        return json({ ok: true, leaderboard: lbRows.results || [] });
      }

      if (url.pathname === "/api/events" && request.method === "POST") {
        let body;
        try {
          body = await request.json();
        } catch {
          return json({ ok: false, error: "invalid_json" }, 400);
        }
        const events = Array.isArray(body?.events) ? body.events.slice(0, 50) : [];
        const ackIds = [];
        const results = [];
        let mutated = false;
        for (const ev of events) {
          const eid = cleanStr(ev?.eventId || "", 64);
          let res;
          if (ev?.type === "POST") res = await handlePostEvent(db, ev, now);
          else if (ev?.type === "TAKE_JOB") res = await handleTakeJobEvent(db, ev, now);
          else if (ev?.type === "SIGHTING") res = await handleSightingEvent(db, ev, now);
          else if (ev?.type === "FULFILL") res = await handleFulfillEvent(db, bucket, ev, now);
          else if (ev?.type === "PAID") res = await handlePaidEvent(db, ev, now);
          else if (ev?.type === "WITHDRAW") res = await handleWithdrawEvent(db, ev, now);
          else res = { ok: false, error: "unknown_event_type" };
          if (res?.ok && !res?.skipped) mutated = true;
          if (eid) ackIds.push(eid);
          results.push({ eventId: eid, ...res });
        }
        let published = false;
        if (mutated && bucket) {
          published = await publishBoardSnapshot(db, bucket, now);
        }
        return json({ ok: true, ackIds, results, published });
      }

      return json({ ok: false, error: "not_found" }, 404);
    } catch (err) {
      return json({ ok: false, error: "internal_error", detail: String(err?.message || err) }, 500);
    }
  },

  async scheduled(event, env, ctx) {
    const now = Math.floor(Date.now() / 1000);
    const db = env.DB;
    const bucket = env.PUBLIC_BUCKET || null;
    if (!db || !bucket) return;

    const work = (async () => {
      // Mark any newly expired open contracts as 'e'
      const expRes = await db
        .prepare("UPDATE contracts SET state = 'e', updated = ? WHERE state = 'o' AND expires > 0 AND expires <= ?")
        .bind(now, now)
        .run();
      const expiredCount = Number(expRes?.meta?.changes || 0);

      // Republish board.json immediately whenever any contract expired, or once per hour to keep snapshot & scouts fresh
      const isHourlyRefresh = new Date(now * 1000).getUTCMinutes() < 15;
      if (expiredCount > 0 || isHourlyRefresh) {
        await publishBoardSnapshot(db, bucket, now);
      }
    })();

    if (ctx && typeof ctx.waitUntil === "function") {
      ctx.waitUntil(work);
    } else {
      await work;
    }
  },
};

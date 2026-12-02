-- Bounty Master Global Cross-Faction SQLite Schema (Cloudflare D1)

CREATE TABLE IF NOT EXISTS contracts (
    key TEXT PRIMARY KEY,
    id INTEGER NOT NULL,
    poster TEXT NOT NULL,
    poster_lower TEXT NOT NULL,
    poster_faction TEXT NOT NULL DEFAULT 'Unknown',
    target TEXT NOT NULL,
    target_lower TEXT NOT NULL,
    target_faction TEXT NOT NULL DEFAULT 'Unknown',
    side TEXT NOT NULL DEFAULT 'enemy',
    guid TEXT NOT NULL,
    class TEXT,
    race TEXT,
    level INTEGER NOT NULL DEFAULT 0,
    reward INTEGER NOT NULL DEFAULT 0,
    note TEXT NOT NULL DEFAULT '',
    zone TEXT NOT NULL DEFAULT '',
    map_id INTEGER NOT NULL DEFAULT 0,
    layer_id INTEGER NOT NULL DEFAULT 0,
    layer_num INTEGER NOT NULL DEFAULT 0,
    seen_zone TEXT NOT NULL DEFAULT '',
    seen_sub TEXT NOT NULL DEFAULT '',
    seen_x INTEGER NOT NULL DEFAULT 0,
    seen_y INTEGER NOT NULL DEFAULT 0,
    seen_by TEXT NOT NULL DEFAULT '',
    seen_at INTEGER NOT NULL DEFAULT 0,
    realm TEXT NOT NULL DEFAULT '',
    created INTEGER NOT NULL,
    expires INTEGER NOT NULL,
    state TEXT NOT NULL DEFAULT 'o',
    done_by TEXT,
    done_at INTEGER,
    paid_at INTEGER,
    proof_image TEXT,
    hunters_json TEXT NOT NULL DEFAULT '{}',
    updated INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_contracts_state_exp ON contracts(state, expires);
CREATE INDEX IF NOT EXISTS idx_contracts_target_lower ON contracts(target_lower, state);
CREATE INDEX IF NOT EXISTS idx_contracts_poster_lower ON contracts(poster_lower, state);
CREATE INDEX IF NOT EXISTS idx_contracts_target_faction ON contracts(target_faction, state);

CREATE TABLE IF NOT EXISTS leaderboard (
    player_lower TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    faction TEXT NOT NULL DEFAULT 'Unknown',
    class TEXT,
    level INTEGER NOT NULL DEFAULT 0,
    rep INTEGER NOT NULL DEFAULT 0,
    kills INTEGER NOT NULL DEFAULT 0,
    double_kills INTEGER NOT NULL DEFAULT 0,
    paid INTEGER NOT NULL DEFAULT 0,
    strikes INTEGER NOT NULL DEFAULT 0,
    banned INTEGER NOT NULL DEFAULT 0,
    updated INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_leaderboard_rep ON leaderboard(rep DESC, kills DESC);

CREATE TABLE IF NOT EXISTS rep_cooldowns (
    cd_key TEXT PRIMARY KEY,
    last_ts INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS layer_scouts (
    player_lower TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    faction TEXT NOT NULL DEFAULT 'Unknown',
    layer_id INTEGER NOT NULL DEFAULT 0,
    layer_num INTEGER NOT NULL DEFAULT 0,
    updated INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_layer_scouts_updated ON layer_scouts(updated DESC);

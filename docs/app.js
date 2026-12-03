(function () {
  "use strict";

  // =========================================================================
  // 1. Web Audio API In-Game SFX Engine (1:1 cadence & RPG feel per SOUNDKIT)
  // =========================================================================
  let audioCtx = null;
  let soundEnabled = true;

  function getCtx() {
    if (!soundEnabled) return null;
    try {
      const AC = window.AudioContext || window.webkitAudioContext;
      if (!AC) return null;
      if (!audioCtx) audioCtx = new AC();
      if (audioCtx.state === "suspended") audioCtx.resume();
      return audioCtx;
    } catch (_) {
      return null;
    }
  }

  function playTone(ctx, freq, startOffset, duration, type, gainPeak, endFreq) {
    const t0 = ctx.currentTime + startOffset;
    const osc = ctx.createOscillator();
    const g = ctx.createGain();
    osc.type = type || "triangle";
    osc.frequency.setValueAtTime(freq, t0);
    if (endFreq) {
      osc.frequency.exponentialRampToValueAtTime(Math.max(20, endFreq), t0 + duration);
    }
    g.gain.setValueAtTime(0.0001, t0);
    g.gain.linearRampToValueAtTime(gainPeak, t0 + Math.min(0.02, duration * 0.25));
    g.gain.exponentialRampToValueAtTime(0.0001, t0 + duration);
    osc.connect(g);
    g.connect(ctx.destination);
    osc.start(t0);
    osc.stop(t0 + duration + 0.03);
  }

  function playNoiseSweep(ctx, startOffset, duration, startHz, endHz, gainPeak) {
    const t0 = ctx.currentTime + startOffset;
    const sr = ctx.sampleRate;
    const len = Math.max(1, Math.floor(sr * duration));
    const buf = ctx.createBuffer(1, len, sr);
    const data = buf.getChannelData(0);
    for (let i = 0; i < len; i++) data[i] = (Math.random() * 2 - 1);

    const src = ctx.createBufferSource();
    src.buffer = buf;

    const filter = ctx.createBiquadFilter();
    filter.type = "bandpass";
    filter.Q.value = 2.6;
    filter.frequency.setValueAtTime(startHz, t0);
    filter.frequency.exponentialRampToValueAtTime(Math.max(80, endHz), t0 + duration);

    const g = ctx.createGain();
    g.gain.setValueAtTime(0.0001, t0);
    g.gain.linearRampToValueAtTime(gainPeak, t0 + 0.03);
    g.gain.exponentialRampToValueAtTime(0.0001, t0 + duration);

    src.connect(filter);
    filter.connect(g);
    g.connect(ctx.destination);
    src.start(t0);
    src.stop(t0 + duration + 0.02);
  }

  const SFX = {
    click() {
      const ctx = getCtx();
      if (!ctx) return;
      playTone(ctx, 560, 0, 0.045, "triangle", 0.10, 320);
      playTone(ctx, 980, 0.005, 0.03, "sine", 0.05, 620);
    },
    coin() {
      const ctx = getCtx();
      if (!ctx) return;
      playTone(ctx, 1318.5, 0.00, 0.16, "sine", 0.12);
      playTone(ctx, 1760.0, 0.06, 0.24, "sine", 0.14);
      playTone(ctx, 2637.0, 0.11, 0.26, "triangle", 0.08);
    },
    questComplete() {
      // Matches SOUNDKIT.IG_QUEST_LIST_COMPLETE (878): warm RPG brass + harp triad
      const ctx = getCtx();
      if (!ctx) return;
      const notes = [293.66, 369.99, 440.0, 587.33];
      notes.forEach((f, idx) => {
        playTone(ctx, f, idx * 0.055, 0.55, "triangle", 0.10);
        playTone(ctx, f * 2, idx * 0.055 + 0.01, 0.38, "sine", 0.04);
      });
    },
    daggerFly() {
      // Matches SOUNDKIT.UI_LEGENDARY_LOOT_TOAST (63971): blade air-whoosh + metallic glint
      const ctx = getCtx();
      if (!ctx) return;
      playNoiseSweep(ctx, 0, 0.22, 2800, 520, 0.18);
      playTone(ctx, 1174.66, 0.02, 0.24, "sine", 0.09, 1567.98);
      playTone(ctx, 2349.32, 0.04, 0.20, "triangle", 0.05);
    },
    killImpact() {
      // Matches SOUNDKIT.UI_EPICLOOT_TOAST (31578): heavy war-drum thud + epic brass chord
      const ctx = getCtx();
      if (!ctx) return;
      playTone(ctx, 128, 0, 0.34, "sine", 0.30, 36);
      playNoiseSweep(ctx, 0, 0.14, 1400, 220, 0.22);
      const chord = [220.0, 329.63, 440.0, 554.37, 659.25];
      chord.forEach((f, idx) => {
        playTone(ctx, f, 0.02 + idx * 0.022, 0.78, "triangle", 0.085);
      });
    },
    readyCheck() {
      // Matches SOUNDKIT.READY_CHECK (8960): iconic two-tone WoW brass/bell alert
      const ctx = getCtx();
      if (!ctx) return;
      playTone(ctx, 440.0, 0.00, 0.34, "triangle", 0.15);
      playTone(ctx, 880.0, 0.00, 0.24, "sine", 0.07);
      playTone(ctx, 659.25, 0.17, 0.56, "triangle", 0.17);
      playTone(ctx, 1318.5, 0.17, 0.42, "sine", 0.08);
    },
    raidWarning() {
      // Matches RAID_WARNING + READY_CHECK: deep urgent war-horn double pulse
      const ctx = getCtx();
      if (!ctx) return;
      playTone(ctx, 164.81, 0.00, 0.48, "sawtooth", 0.09, 155.56);
      playTone(ctx, 246.94, 0.00, 0.48, "triangle", 0.13);
      playTone(ctx, 493.88, 0.02, 0.36, "sine", 0.09);
      playTone(ctx, 196.00, 0.28, 0.65, "sawtooth", 0.09, 185.00);
      playTone(ctx, 293.66, 0.28, 0.65, "triangle", 0.14);
      playTone(ctx, 587.33, 0.30, 0.55, "sine", 0.10);
    },
    layerHop() {
      // Matches emerald positive toast chime
      const ctx = getCtx();
      if (!ctx) return;
      [523.25, 659.25, 783.99, 1046.5].forEach((f, i) => {
        playTone(ctx, f, i * 0.06, 0.46, "sine", 0.11);
      });
    },
  };

  // =========================================================================
  // 2. Crisp WoW Class Icons (SVG) + Class Colors
  // =========================================================================
  const CLASS_META = {
    WARRIOR: {
      color: "#C79C6E",
      bg: "radial-gradient(circle at 35% 30%, #4b3826, #18110c)",
      svg: `<svg viewBox="0 0 32 32" fill="none"><path d="M7 25L24 8M20 7l5 5M6 21l5 5M14 23l10-10" stroke="#C79C6E" stroke-width="2.4" stroke-linecap="round"/><path d="M22 6l4 1-1 4-3-5z" fill="#f2ce74"/></svg>`,
    },
    ROGUE: {
      color: "#FFF569",
      bg: "radial-gradient(circle at 35% 30%, #4a451c, #17150a)",
      svg: `<svg viewBox="0 0 32 32" fill="none"><path d="M8 24L22 7l2 2-11 15-5 0z" fill="#FFF569" opacity="0.88"/><path d="M24 24L10 7 8 9l11 15 5 0z" fill="#d4a84b" opacity="0.72"/><circle cx="16" cy="22" r="2.2" fill="#18120c"/></svg>`,
    },
    HUNTER: {
      color: "#AAD372",
      bg: "radial-gradient(circle at 35% 30%, #2c431f, #10180d)",
      svg: `<svg viewBox="0 0 32 32" fill="none"><path d="M10 7c7 4 7 14 0 18" stroke="#AAD372" stroke-width="2.5" stroke-linecap="round"/><path d="M10 7l14 9-14 9" stroke="#d4a84b" stroke-width="1.3" opacity="0.85"/><path d="M7 16h18m-4-4l4 4-4 4" stroke="#f5efe2" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/></svg>`,
    },
    MAGE: {
      color: "#69CCF0",
      bg: "radial-gradient(circle at 35% 30%, #1d3c4d, #0c161d)",
      svg: `<svg viewBox="0 0 32 32" fill="none"><path d="M16 5l3 8 8 3-8 3-3 8-3-8-8-3 8-3 3-8z" fill="#69CCF0" opacity="0.9"/><circle cx="16" cy="16" r="3" fill="#fff"/></svg>`,
    },
    PRIEST: {
      color: "#FFFFFF",
      bg: "radial-gradient(circle at 35% 30%, #42424f, #15141a)",
      svg: `<svg viewBox="0 0 32 32" fill="none"><path d="M16 6v20M9 13h14" stroke="#f5efe2" stroke-width="3" stroke-linecap="round"/><circle cx="16" cy="13" r="4" stroke="#f2ce74" stroke-width="1.5"/></svg>`,
    },
  };

  function renderPortraitInto(el, cls, large) {
    const m = CLASS_META[cls] || CLASS_META.WARRIOR;
    el.style.background = m.bg;
    const sz = large ? 62 : 28;
    const lvlNode = el.querySelector(".bm-avatar-lvl");
    el.innerHTML = m.svg.replace("<svg ", `<svg style="width:${sz}px;height:${sz}px;" `);
    if (lvlNode) el.appendChild(lvlNode);
  }

  // Hydrate initial portraits & leaderboard avatars
  renderPortraitInto(document.getElementById("kfxHunterPortrait"), "WARRIOR", true);
  renderPortraitInto(document.getElementById("kfxTargetPortrait"), "ROGUE", true);
  document.querySelectorAll(".bm-avatar[data-cls]").forEach((el) => {
    renderPortraitInto(el, el.dataset.cls, false);
  });

  // =========================================================================
  // 3. Language Dictionary (TR + EN — natural WoW player voice!)
  // =========================================================================
  const TR_TEXT = {};
  document.querySelectorAll("[data-i18n]").forEach((el) => {
    TR_TEXT[el.dataset.i18n] = el.innerHTML;
  });

  const EN_TEXT = {
    nav_sim: "Live Demo",
    nav_ui: "In-Game UI",
    nav_feat: "Features",
    nav_cmp: "Addon vs Sync",
    nav_dl: "Download",
    nav_cta: "Download Free",
    hero_pill: "WoW: Forever 1.60.1 • 100% Free &amp; Open Source",
    hero_vt: "✓ VirusTotal 0/68 Clean (v1.5.7)",
    hero_h1_a: "Got ganked?",
    hero_h1_b: "Put gold on their head. Let the server handle it.",
    hero_lead:
      "A guildless, completely free World PvP bounty board I built for WoW: Forever. Put gold on whoever killed you and let bounty hunters track them down. No fake names, no chat spam — plus 1-click Layer Hop and Mailbox payouts.",
    hero_btn_dl: "Download Now (v1.5.7)",
    hero_btn_sim: "Try In-Game Effects ↓",
    trust_1: "No guild required",
    trust_2: "GUID verified &amp; 2-Strike ban",
    trust_3: "Zero memory reading (ToS safe)",
    hs_title: "What's inside v1.5.7?",
    hs_badge: "R2 + D1 LIVE",
    qs1_t: "1-Click Installer (.msi)",
    qs1_d: "Finds WoW automatically, installs and updates the AddOn for you.",
    qs2_t: "Zero /reload Kill Proof",
    qs2_d: "Click once on any completed bounty to view the proof screenshot over WoW.",
    qs3_t: "1-Click Layer Hop",
    qs3_d: "Hop straight to the target's layer — the host earns +2 Rep for inviting.",
    qs4_t: "2× Rep Cross-Faction",
    qs4_d: "Mark a griefer in your own faction and let enemy hunters collect 2× Rep.",
    hs_foot: "In-game commands: <code>/bm</code> or <code>/bm demo</code>",
    hs_gh: "GitHub Source →",
    sim_kicker: "1:1 IN-GAME PREVIEW",
    sim_title: "See and Hear It Exactly Like In-Game",
    sim_sub:
      "Click any scenario below — real in-game addon artwork, identical animation timing, and matching sound effects.",
    sim_b_kill: "🗡️ Kill FX",
    sim_b_near: "🚨 Wanted Nearby",
    sim_b_group: "⚠️ Wanted In Group",
    sim_b_wanted: "💀 Bounty On You",
    sim_b_hop: "🌀 Layer Hop (+2 Rep)",
    sim_b_revenge: "🔥 Slain in PvP",
    sim_replay: "↻ Replay",
    sim_sfx_on: "Sound On",
    kfx_hunter_role: "BOUNTY HUNTER",
    kfx_target_role: "WANTED TARGET",
    cw_k: "LIVE SYNC COMPANION • DESKTOP OVERLAY",
    cw_t: "WANTED! 25g BOUNTY ON YOUR HEAD!",
    cw_s: 'Posted by Vexblade • "Camped me twice in Stranglethorn — finish them!"',
    sim_chat_init: 'Live stage ready — pick any scenario or click "Replay".',
    ui_kicker: "IN-GAME /bm WINDOW",
    ui_title: "Click Around the Actual AddOn UI",
    ui_sub:
      "Switch tabs on the left rail, click cards to open the accordion drawer, view a kill proof photo, or test the 1-click Mailbox payout panel.",
    tab_global: "Global Board",
    tab_done: "Completed",
    tab_payout: "Mailbox Payout",
    tab_lb: "Leaderboard",
    rail_me: "Caner • 145 Rep",
    rail_sub: "Active cap: 1 / 2<br />0 Strikes • Trusted Payer",
    flt_all: "All (3)",
    flt_enemy: "Enemy (2)",
    flt_friendly: "Same-Faction (1)",
    flt_layer: "My Layer (1)",
    board_click_hint: "Click any card to expand details",
    pay_hdr: "BOUNTY FULFILLED — PAYOUT DUE",
    pay_sub: "Pay within 3 days to earn +15 Trust Rep",
    pay_slain_by: "slain by:",
    pay_rule:
      "Click below to auto-fill Recipient, Subject, Body, and exact Gold in WoW's Mailbox window. All you do is hit Send.",
    pay_btn_fill: "1-Click Fill Mail (25g)",
    pay_btn_send: "Send (Complete Payout)",
    mail_hdr: "WoW Send Mail Window",
    mail_sub: "In-game Mailbox auto-fill preview",
    mail_to: "To:",
    mail_subj: "Subject:",
    mail_gold: "Send Money:",
    mail_state: "Contract Status:",
    mail_owed: "Payout Due",
    feat_kicker: "WHAT IT DOES",
    feat_title: "Features That Actually Matter in World PvP",
    feat_sub:
      "No bloat — every system was built to fix a real headache in open-world PvP.",
    f1_t: "Real Player-GUID Only (No Fake Bounties)",
    f1_d: "Nobody can type random fake names. Targets come from live target, nearby sighting, or auto-captured PvP death. Max 2 active bounties per player; 24h enemy expiry and 3-day same-faction expiry.",
    f2_t: "Zero /reload Kill Proof Photos",
    f2_d: "After a kill, the hunter has 2 minutes to click the corpse and snap a watermarked proof photo. Anyone clicking 'View Kill Screenshot' sees it pop up over WoW instantly — no /reload, no copy-paste.",
    f3_t: "Layer Hunter &amp; 1-Click Layer Hop",
    f3_d: "Target in your zone on another layer? Request a 1-click Layer Hop — the poster or spotter gets an invite button and earns +2 Rep for inviting you. Filter by 'My Layer' anytime.",
    f4_t: "Same-Faction Warnings &amp; 2× Rep Hunts",
    f4_d: "Mark a ninja-looter or griefer on your own faction. Your faction gets a violet alert if they join your party; opposite-faction hunters see them as a +20 Rep (2×) kill contract.",
    f5_t: "1-Click Mailbox Payout &amp; 2-Strike Law",
    f5_d: "Open any Mailbox to see a Payout Due card that fills everything in 1 click (+15 Trust Rep). Leave a hunter unpaid for 3 days and you get Strike 1 (-50 Rep + posting lock); 2nd offense is a network-wide ban.",
    f6_t: "World Map Pins &amp; Nameplate Badges",
    f6_d: "Every open global bounty shows up on your World Map — click a pin to jump straight to that contract. Walk past a wanted target and their nameplate lights up with an instant alert.",
    cmp_kicker: "WHICH MODE?",
    cmp_title: "AddOn-Only vs. Live Sync Companion",
    cmp_sub:
      "The AddOn works on its own right out of the box, but Blizzard blocks cross-faction addon comms and offline storage. Adding the tiny open-source Companion unlocks everything.",
    cmp_left_h: "AddOn-Only",
    cmp_left_tag: "BASIC MODE",
    cmp_left_sub: "No external app — uses only the in-game #BountyMaster channel and nearby peer mesh.",
    cl_1_t: "Board, Mailbox Payout, Layer Hop &amp; Leaderboard",
    cl_1_d: "Works immediately with online players on your own faction.",
    cl_2_t: "Bounties Don't Persist Offline",
    cl_2_d: "When posters log off, players logging in later won't see those contracts.",
    cl_3_t: 'No "Bounty On Your Head!" Alert',
    cl_3_d: "Blizzard blocks Alliance ↔ Horde addon messages, so you won't know when enemies target you.",
    cl_4_t: "No Proof Photo Viewer or 2× Cross-Faction Hunts",
    cl_4_d: "Viewing kill proof screenshots and routing same-faction marks to enemy hunters need Live Sync.",
    cmp_right_h: "With Live Sync Companion",
    cmp_right_tag: "FULL EXPERIENCE",
    cmp_right_sub: "Single .msi installer — auto-installs/updates the AddOn and runs quietly in your system tray.",
    cr_1_t: "24/7 Persistent Global Board (Cloudflare R2 + D1)",
    cr_1_d: "Every active bounty and map pin stays live even when posters log off.",
    cr_2_t: 'Instant "WANTED: Bounty On Your Head!" Alerts',
    cr_2_d: "The moment someone puts gold on you, both an in-game Raid Warning and desktop toast pop up.",
    cr_3_t: "Zero /reload Kill Proof Viewer &amp; 2× Betrayal Hunts",
    cr_3_d: "Open verified kill screenshots in 1 click and let enemy hunters take out same-faction griefers.",
    cr_4_t: "Zero-ZIP Auto-Install &amp; 1-Click Updates",
    cr_4_d: "No manual folder copying — future releases update both the Companion and WoW AddOn automatically.",
    dl_kicker: "DOWNLOADS • v1.5.7",
    dl_title: "Install in 30 Seconds, Start Hunting",
    dl_sub:
      "Every release is compiled directly from public source in GitHub Actions and auto-submitted to VirusTotal.",
    dl1_tag: "RECOMMENDED • ALL-IN-ONE (ADDON + LIVE SYNC)",
    dl1_desc:
      "The easiest way to start. Run the installer and it automatically detects WoW: Forever, installs the BountyMaster AddOn, and sets up Live Sync. No admin UAC needed.",
    dl1_meta: "Windows 10/11 • Native WiX MSI •",
    dl1_note:
      'Note: Because this is a free, unsigned open-source app, Windows SmartScreen may show "Unknown publisher" on first install ("More info → Run anyway"). VirusTotal is 0/68 clean, or you can run the raw .py directly.',
    dl1_btn: "Download Installer (.msi)",
    dl_releases: "All Releases",
    dl2_tag: "MANUAL • ADDON ONLY / PYTHON SOURCE",
    dl2_desc:
      "Prefer installing the AddOn manually or running the Companion straight from Python without an installer? Grab the ZIP or inspect every line on GitHub.",
    dl2_py: "Inspect Python source",
    dl2_btn_zip: "Download AddOn Only (.zip)",
    dl2_btn_gh: "GitHub Repo",
    sec_title: "100% Open Source &amp; Blizzard ToS Safe",
    sec_p1:
      "Downloading an external app for WoW should make you skeptical — I'd feel the exact same way. That's why every single line of the AddOn, Companion, and backend is public on GitHub under the MIT License.",
    sec_p2:
      "It works the exact same way as Raider.IO and TradeSkillMaster: NEVER reads WoW memory, NEVER injects DLLs, NEVER automates gameplay, and uses zero PowerShell. It only watches standard <code>SavedVariables\\BountyMaster.lua</code> and your Screenshots folder.",
    sec_vt: "View VirusTotal Report",
    sec_btn: "Audit Code on GitHub →",
    arch_a1: "↕ Standard SavedVariables &amp; CompanionData.lua only (Zero memory reading)",
    arch_a2: "↕ HTTPS + ETag Cache",
    arch_n3: "24/7 Global Board &amp; Proof CDN",
    ins_kicker: "GETTING STARTED",
    ins_title: "Ready in 3 Steps",
    ins_sub: "No complicated setup — install and log in.",
    s1_t: "Run the Installer",
    s1_d: "Run <code>BountyMaster-Setup.msi</code>. It finds WoW: Forever automatically and installs the AddOn for you.",
    s2_t: "Log In &amp; Type /bm",
    s2_d: "Type <code>/reload</code> once in-game so Companion links your active character, then type <code>/bm</code> to open the board.",
    s3_t: "Hunt or Post a Bounty",
    s3_d: "Right-click any player → <strong>Post Bounty</strong>, or type <code>/bm demo</code> to preview every effect in-game!",
    pm_title: "BOUNTY MASTER • KILL PROOF VIEWER (ALWAYS-ON-TOP)",
    pm_desc: 'Clicking "VIEW KILL SCREENSHOT" in-game pops this zoomed proof window right over WoW with zero /reload.',
    foot_bug: "Report a Bug",
    foot_copy:
      'Bounty Master is a free, open-source community project by <a href="https://github.com/warlordsw" target="_blank" rel="noopener">@warlordsw</a>. Not affiliated with Blizzard Entertainment.',
  };

  let savedLang = null;
  try { savedLang = localStorage.getItem("bm_lang"); } catch (_) {}
  let currentLang = savedLang || ((navigator.language || "").toLowerCase().startsWith("tr") ? "tr" : "en");

  function t(trStr, enStr) {
    return currentLang === "tr" ? trStr : enStr;
  }

  // =========================================================================
  // 4. 1:1 Animated In-Game Simulator (KillFX.lua + Alerts.lua)
  // =========================================================================
  let currentScenario = "kill";
  let simTimers = [];

  function clearSimTimers() {
    simTimers.forEach((id) => clearTimeout(id));
    simTimers = [];
  }

  const killfxStage = document.getElementById("killfxStage");
  const alertStage = document.getElementById("alertStage");
  const kfxHunter = document.getElementById("kfxHunter");
  const kfxTarget = document.getElementById("kfxTarget");
  const kfxFlash = document.getElementById("kfxFlash");
  const kfxSlashX = document.getElementById("kfxSlashX");
  const kfxDagger = document.getElementById("kfxDagger");
  const kfxSlainStamp = document.getElementById("kfxSlainStamp");
  const kfxTitle = document.getElementById("kfxTitle");
  const kfxSub = document.getElementById("kfxSub");
  const kfxFooter = document.getElementById("kfxFooter");

  const wowRaidWarning = document.getElementById("wowRaidWarning");
  const bmAlertBanner = document.getElementById("bmAlertBanner");
  const alertAvatar = document.getElementById("alertAvatar");
  const alertLvl = document.getElementById("alertLvl");
  const alertKicker = document.getElementById("alertKicker");
  const alertTitle = document.getElementById("alertTitle");
  const alertSub = document.getElementById("alertSub");
  const alertGold = document.getElementById("alertGold");
  const alertActionBtn = document.getElementById("alertActionBtn");
  const companionWantedToast = document.getElementById("companionWantedToast");
  const simChatLine = document.getElementById("simChatLine");
  const simSfxLabel = document.getElementById("simSfxLabel");

  function setChat(msg, sfxLabel) {
    simChatLine.innerHTML = `<span class="tag">[Bounty Master]</span> ${msg}`;
    if (sfxLabel) simSfxLabel.textContent = sfxLabel;
  }

  function resetAnimClass(el, ...classes) {
    el.classList.remove(...classes);
    void el.offsetWidth;
  }

  function playKillFX(withAudio) {
    clearSimTimers();
    alertStage.classList.remove("active");
    killfxStage.classList.add("active");

    kfxTitle.textContent = t("KONTRAT TAMAMLANDI", "CONTRACT FULFILLED");
    kfxSub.textContent = t("Ödül: 25g 00s • Stranglethorn Vale", "Bounty Reward: 25g 00s • Stranglethorn Vale");
    kfxFooter.textContent = t(
      "Caner tarafından avlandı • Herhangi bir Mailbox'ta 1 tıkla 25g 00s öde!",
      "Slain by Caner • Open any Mailbox to pay 25g 00s in 1 click!"
    );

    resetAnimClass(killfxStage, "active");
    killfxStage.classList.add("active");
    resetAnimClass(kfxHunter, "anim-in");
    resetAnimClass(kfxTarget, "anim-in", "shaking", "slain");
    resetAnimClass(kfxFlash, "pop");
    resetAnimClass(kfxSlashX, "pop");
    resetAnimClass(kfxDagger, "slam");
    resetAnimClass(kfxSlainStamp, "pop");

    // Stage 1 (0.00s): Portraits slide in + IG_QUEST_LIST_COMPLETE
    kfxHunter.classList.add("anim-in");
    kfxTarget.classList.add("anim-in");
    if (withAudio) SFX.questComplete();
    setChat(
      t(
        'Caner, <strong style="color:#FFF569;">Vexblade</strong> hedefini GUID doğrulamasıyla avladı (25g)!',
        'Caner slew <strong style="color:#FFF569;">Vexblade</strong> with GUID verification (25g)!'
      ),
      "SFX: IG_QUEST_COMPLETE → LEGENDARY → EPIC_TOAST"
    );

    // Stage 2 (0.60s): Forged Dagger flies diagonally into Target portrait + LEGENDARY toast
    simTimers.push(setTimeout(() => {
      kfxDagger.classList.add("slam");
      if (withAudio) SFX.daggerFly();
    }, 600));

    // Stage 3 (0.84s): Flash + Portrait micro-shake + Desaturate + Crimson Brushstroke X + SLAIN seal + EPIC toast
    simTimers.push(setTimeout(() => {
      kfxFlash.classList.add("pop");
      kfxTarget.classList.add("shaking", "slain");
      kfxSlashX.classList.add("pop");
      kfxSlainStamp.classList.add("pop");
      if (withAudio) SFX.killImpact();
    }, 840));
  }

  function showAlertScenario(kind, withAudio) {
    clearSimTimers();
    killfxStage.classList.remove("active");
    alertStage.classList.add("active");
    wowRaidWarning.classList.remove("show");
    companionWantedToast.classList.remove("show");

    bmAlertBanner.className = "bm-alert-banner";
    resetAnimClass(bmAlertBanner, "kind-near", "kind-group", "kind-claim");
    alertActionBtn.style.display = "none";
    alertActionBtn.className = "bm-wow-btn";
    alertActionBtn.onclick = null;

    if (kind === "near") {
      bmAlertBanner.classList.add("kind-near");
      renderPortraitInto(alertAvatar, "ROGUE", false);
      alertLvl.textContent = "60";
      alertKicker.textContent = t("YAKINDA BOUNTY HEDEFİ GÖRÜLDÜ!", "WANTED TARGET NEARBY!");
      alertTitle.innerHTML = `<span style="color:#FFF569;">Vexblade</span>`;
      alertSub.textContent = t(
        "Booty Bay (28, 76) konumunda görüldü • İlan: Kaelen Voss",
        "Spotted at Booty Bay (28, 76) • by Kaelen Voss"
      );
      alertGold.textContent = "25g";
      alertActionBtn.textContent = t("İşi Al (Take Job)", "Take Job");
      alertActionBtn.style.display = "inline-flex";
      alertActionBtn.onclick = () => {
        SFX.click();
        alertActionBtn.textContent = t("✓ İş Alındı (1/10)", "✓ Active (1/10)");
        alertActionBtn.classList.add("emerald");
        setChat(
          t(
            'İş kabul edildi! <strong style="color:#FFF569;">Vexblade</strong> için 60 dakikalık av süren başladı.',
            'Job accepted! You have 60 minutes to hunt down <strong style="color:#FFF569;">Vexblade</strong>.'
          ),
          "SFX: IG_MAINMENU_OPTION_CHECKBOX_ON"
        );
      };
      if (withAudio) SFX.readyCheck();
      setChat(
        t(
          'Yakında aranan düşman: <strong style="color:#FFF569;">Vexblade</strong> (25g) — tek tıkla "İşi Al" deyip peşine düşebilirsin.',
          'Wanted enemy nearby: <strong style="color:#FFF569;">Vexblade</strong> (25g) — click "Take Job" right from the alert.'
        ),
        "SFX: READY_CHECK (8960)"
      );
    } else if (kind === "group") {
      bmAlertBanner.classList.add("kind-group");
      renderPortraitInto(alertAvatar, "WARRIOR", false);
      alertLvl.textContent = "60";
      alertKicker.textContent = t("GRUBUNA BOUNTYLİ OYUNCU GİRDİ!", "BOUNTY TARGET IN YOUR GROUP!");
      alertTitle.innerHTML = `<span style="color:#C79C6E;">Greedfang</span>`;
      alertSub.textContent = t(
        '"BRD\'de Hand of Justice ninja-loot yapıp partiden kaçtı — sakın gruba almayın!"',
        '"Ninja-looted Hand of Justice in BRD and left party — never group!"'
      );
      alertGold.textContent = "2x REP";
      if (withAudio) SFX.readyCheck();
      setChat(
        t(
          'Uyarı: <strong style="color:#C79C6E;">Greedfang</strong> kendi faction\'ından işaretli bir oyuncu! Partine girdiği saniye mor uyarı alırsın.',
          'Warning: <strong style="color:#C79C6E;">Greedfang</strong> is a marked same-faction player! You get an instant violet alert when they join.'
        ),
        "SFX: READY_CHECK (8960)"
      );
    } else if (kind === "wanted") {
      bmAlertBanner.classList.add("kind-near");
      renderPortraitInto(alertAvatar, "WARRIOR", false);
      alertLvl.textContent = "60";
      alertKicker.textContent = t("ARANAN SENSİN! BAŞINA ÖDÜL KONULDU!", "WANTED! BOUNTY ON YOUR HEAD!");
      alertTitle.innerHTML = t(
        '<span style="color:#ff8085;">VEXBLADE</span> BAŞINA ÖDÜL KOYDU',
        '<span style="color:#ff8085;">VEXBLADE</span> PLACED A BOUNTY ON YOU'
      );
      alertSub.textContent = t(
        'Vexblade tarafından — "Stranglethorn\'da iki kez kesti, bitirin şunu!"',
        'Posted by Vexblade — "Camped me twice in Stranglethorn — finish them!"'
      );
      alertGold.textContent = "25g";
      wowRaidWarning.textContent = t(
        "ARANAN SENSİN! Vexblade başına 25g ödül koydu!",
        "WANTED! Vexblade placed a 25g bounty on your head!"
      );
      wowRaidWarning.classList.add("show");
      companionWantedToast.classList.add("show");
      if (withAudio) SFX.raidWarning();
      setChat(
        t(
          "Live Sync sayesinde karşı faction'dan biri başına ödül koyduğu saniye hem oyun içi Raid Warning hem masaüstü bildirimi düşer!",
          "With Live Sync, the second an enemy places a bounty on you, both an in-game Raid Warning and desktop alert fire!"
        ),
        "SFX: RAID_WARNING + READY_CHECK"
      );
    } else if (kind === "hop") {
      bmAlertBanner.classList.add("kind-claim");
      renderPortraitInto(alertAvatar, "HUNTER", false);
      alertLvl.textContent = "60";
      alertKicker.textContent = t("LAYER HOP İSTEĞİ • +2 REP", "LAYER HOP REQUEST • +2 REP");
      alertTitle.innerHTML = `<span style="color:#AAD372;">Lyra Dawn</span> <span style="color:#9a92a6;font-size:0.84rem;">• Stranglethorn Vale</span>`;
      alertSub.innerHTML = t(
        'Lyra Dawn, <span style="color:#f2ce74;">Vexblade</span> avı için senin layer\'ına geçmek istiyor',
        'Lyra Dawn wants to hop to your layer to hunt <span style="color:#f2ce74;">Vexblade</span>'
      );
      alertGold.textContent = "+2 REP";
      alertActionBtn.textContent = t("Davet Et (+2 Rep)", "Invite (+2 Rep)");
      alertActionBtn.classList.add("emerald");
      alertActionBtn.style.display = "inline-flex";
      alertActionBtn.onclick = () => {
        SFX.coin();
        alertActionBtn.textContent = t("✓ +2 Rep Kazanıldı!", "✓ +2 Rep Earned!");
        setChat(
          t(
            '<strong style="color:#38b27a;">+2 Reputation!</strong> Lyra Dawn\'a party daveti yollandı — 1 saniye içinde senin layer\'ına geçip avı bitirecek!',
            '<strong style="color:#38b27a;">+2 Reputation!</strong> Party invite sent to Lyra Dawn — transferring to your layer now!'
          ),
          "SFX: UI_EPICLOOT_TOAST (+2 REP)"
        );
      };
      if (withAudio) SFX.layerHop();
      setChat(
        t(
          'Aynı bölgedeki avcı tek tıkla Layer Hop ister; sen de tek tıkla davet atıp <strong style="color:#38b27a;">+2 Rep</strong> kazanırsın.',
          'A bounty hunter in your zone requests a 1-click Layer Hop; you click Invite and earn <strong style="color:#38b27a;">+2 Rep</strong>.'
        ),
        "SFX: UI_EPICLOOT_TOAST (31578)"
      );
    } else if (kind === "revenge") {
      bmAlertBanner.classList.add("kind-near");
      renderPortraitInto(alertAvatar, "ROGUE", false);
      alertLvl.textContent = "60";
      alertKicker.textContent = t("WORLD PVP'DE ÖLDÜRÜLDÜN!", "SLAIN IN WORLD PVP!");
      alertTitle.innerHTML = `<span style="color:#FFF569;">Vexblade</span>`;
      alertSub.textContent = t(
        "Seni kesen oyuncunun Player-GUID'i otomatik alındı. Tek tıkla başına ödül koy!",
        "Your killer's real Player-GUID was auto-captured. Put a bounty on them in 1 click!"
      );
      alertGold.textContent = "REVENGE";
      alertActionBtn.textContent = t("Ödül Koy", "Post Bounty");
      alertActionBtn.style.display = "inline-flex";
      alertActionBtn.onclick = () => {
        SFX.click();
        alertActionBtn.textContent = t("✓ İlan Penceresi Açıldı", "✓ Post Modal Opened");
        setChat(
          t(
            'İsim yazmana gerek yok — <strong style="color:#FFF569;">Vexblade</strong> hedefi, sınıfı ve son konumu otomatik dolduruldu!',
            'Zero typing — <strong style="color:#FFF569;">Vexblade</strong>, class, and coordinates are pre-filled automatically!'
          ),
          "SFX: IG_QUEST_LOG_OPEN (844)"
        );
      };
      if (withAudio) SFX.readyCheck();
      setChat(
        t(
          "World PvP'de öldüğün anda seni kesen oyuncunun gerçek GUID'i yakalanır ve 1 tıkla intikam ilanı açabilirsin.",
          "The moment you die in World PvP, your killer's real GUID is captured for an instant 1-click revenge bounty."
        ),
        "SFX: READY_CHECK (8960)"
      );
    }
  }

  function runScenario(kind, withAudio) {
    currentScenario = kind;
    document.querySelectorAll(".sim-btn").forEach((b) => {
      b.classList.toggle("active", b.dataset.sim === kind);
    });
    if (kind === "kill") playKillFX(withAudio);
    else showAlertScenario(kind, withAudio);
  }

  document.querySelectorAll(".sim-btn").forEach((btn) => {
    btn.addEventListener("click", () => runScenario(btn.dataset.sim, true));
  });
  document.getElementById("replaySimBtn").addEventListener("click", () => {
    runScenario(currentScenario, true);
  });
  document.getElementById("alertCloseBtn").addEventListener("click", () => {
    SFX.click();
    runScenario("kill", true);
  });

  const soundToggleBtn = document.getElementById("soundToggleBtn");
  soundToggleBtn.addEventListener("click", () => {
    soundEnabled = !soundEnabled;
    soundToggleBtn.classList.toggle("muted", !soundEnabled);
    soundToggleBtn.setAttribute("aria-pressed", String(soundEnabled));
    soundToggleBtn.innerHTML = soundEnabled
      ? `🔊 <span>${t("Ses Açık", "Sound On")}</span>`
      : `🔇 <span>${t("Sessiz", "Muted")}</span>`;
    if (soundEnabled) SFX.click();
  });

  // =========================================================================
  // 5. 1:1 Interactive /bm Board Replica
  // =========================================================================
  const DEMO_CONTRACTS = [
    {
      key: "c1",
      side: "enemy",
      target: "Vexblade",
      cls: "ROGUE",
      level: 60,
      race: "Undead",
      zone: "Stranglethorn Vale",
      subzone: "Booty Bay (28, 76)",
      layer: 2,
      sameLayer: true,
      hunters: 2,
      taken: false,
      reward: "25g 00s",
      expires: "21h",
      poster: "Kaelen Voss",
      noteTr: '"Nesingwary kampında quest yapanları 2 kere gankledi!"',
      noteEn: '"Ganked our questing group twice near Nesingwary\'s Camp!"',
    },
    {
      key: "c2",
      side: "enemy",
      target: "Kenky Kristen",
      cls: "PRIEST",
      level: 34,
      race: "Human",
      zone: "Stonetalon Mountains",
      subzone: "Stonetalon Peak (38, 15)",
      layer: 4,
      sameLayer: false,
      hunters: 1,
      taken: false,
      reward: "2g 00s",
      expires: "18h",
      poster: "Xydarm Xaera",
      noteTr: '"Stonetalon tepesinde düşük seviye kesiyor, layer #4."',
      noteEn: '"Camping lowbies at Stonetalon Peak on Layer #4."',
    },
    {
      key: "c3",
      side: "friendly",
      target: "Greedfang",
      cls: "WARRIOR",
      level: 60,
      race: "Orc",
      zone: "Blackrock Mountain",
      subzone: "BRD Entrance (46, 52)",
      layer: 3,
      sameLayer: false,
      hunters: 3,
      taken: false,
      reward: "2x REP",
      expires: "2d 19h",
      poster: "Lyra Dawn",
      noteTr: '"BRD\'de Hand of Justice ninja-loot yapıp çıktı — karşı faction +20 Rep için avlıyor!"',
      noteEn: '"Ninja-looted HoJ in BRD — enemy hunters are tracking for +20 Rep (2×)!"',
    },
  ];

  let activeFilter = "all";
  let expandedCardKey = "c1";

  function renderBoardCards() {
    const list = document.getElementById("boardCardList");
    const filtered = DEMO_CONTRACTS.filter((c) => {
      if (activeFilter === "enemy") return c.side === "enemy";
      if (activeFilter === "friendly") return c.side === "friendly";
      if (activeFilter === "layer") return c.sameLayer;
      return true;
    });

    list.innerHTML = filtered
      .map((c) => {
        const cm = CLASS_META[c.cls] || CLASS_META.WARRIOR;
        const isExp = expandedCardKey === c.key;
        const sideLbl =
          c.side === "friendly"
            ? t("SAME-FACTION UYARI", "SAME-FACTION MARK")
            : t("DÜŞMAN", "ENEMY");
        const layerBadge = c.sameLayer
          ? `<span class="bm-mini-pill emerald">${t("✓ AYNI LAYER (#2)", "✓ SAME LAYER (#2)")}</span>`
          : `<span class="bm-mini-pill">Layer #${c.layer}</span>`;
        const note = currentLang === "tr" ? c.noteTr : c.noteEn;

        const actionArea =
          c.side === "friendly"
            ? `<button class="bm-wow-btn dark bm-hop-btn" type="button" data-act="warn" data-key="${c.key}">${t("Topluluk Uyarısı", "Community Warning")}</button>`
            : `<div class="bm-c-btn-row">
                 <button class="bm-wow-btn ${c.taken ? "emerald" : ""}" type="button" data-act="take" data-key="${c.key}">${c.taken ? t("✓ Aktif", "✓ Active") : t("İşi Al", "Take Job")}</button>
                 <button class="bm-wow-btn dark" type="button" data-act="pot" data-key="${c.key}">+ Pot</button>
               </div>
               ${
                 c.sameLayer
                   ? `<div class="bm-mini-pill emerald" style="text-align:center;">${t("✓ Senin Layer'ında", "✓ In Your Layer")}</div>`
                   : `<button class="bm-wow-btn dark bm-hop-btn" type="button" data-act="hop" data-key="${c.key}">🌀 ${t("Layer Hop İste", "Hop Layer")}</button>`
               }`;

        return `
          <div class="bm-contract-card ${c.side === "friendly" ? "friendly" : ""} ${isExp ? "expanded" : ""}" data-card="${c.key}">
            <div class="bm-contract-top">
              <div class="bm-strip"></div>
              <div class="bm-avatar" style="width:46px;height:46px;background:${cm.bg};">
                ${cm.svg.replace("<svg ", '<svg style="width:26px;height:26px;" ')}
                <span class="bm-avatar-lvl">${c.level}</span>
              </div>
              <div style="min-width:0;">
                <div class="bm-c-head">
                  <span class="bm-c-name" style="color:${cm.color};">${c.target}</span>
                  <span class="bm-c-meta">Lvl ${c.level} ${c.race} • ${c.zone}</span>
                </div>
                <div class="bm-c-pills">
                  <span class="bm-mini-pill ${c.side}">${sideLbl}</span>
                  <span class="bm-mini-pill gold">${c.hunters}/10 ${t("Avcı", "Hunters")}</span>
                  ${layerBadge}
                  <span class="bm-mini-pill">⏱ ${c.expires}</span>
                </div>
                <div class="bm-c-quote">${note}</div>
                <div class="bm-c-footer">${t("İlan Sahibi", "Posted by")}: ${c.poster} • ${c.subzone} • ${isExp ? t("▲ Gizle", "▲ Collapse") : t("▼ Detaylar", "▼ Expand")}</div>
              </div>
              <div class="bm-c-right">
                <div class="bm-gold-plate">
                  <small>${t("ÖDÜL", "BOUNTY REWARD")}</small>
                  <strong>${c.reward}</strong>
                </div>
                ${actionArea}
              </div>
            </div>
            <div class="bm-drawer">
              <div class="bm-drawer-grid">
                <div>
                  <div class="bm-drawer-hdr">${t("SON GÖRÜLME & KONUM", "LAST SEEN INTEL")}</div>
                  <div>${c.zone} — ${c.subzone} (Layer #${c.layer})</div>
                </div>
                <div>
                  <div class="bm-drawer-hdr">${t("KONTRAT KURALI", "CONTRACT RULES")}</div>
                  <div>${
                    c.side === "friendly"
                      ? t("3 gün süre • Kendi tarafında grup uyarısı, karşı tarafta 2× Rep avı.", "3-day expiry • Party alert for your faction, 2× Rep hunt for enemies.")
                      : t("24 saat süre • GUID doğrulamalı kill + 2 dk içinde kanıt fotoğrafı.", "24h expiry • GUID-verified kill + 2 min proof photo window.")
                  }</div>
                </div>
              </div>
              <div class="bm-drawer-actions">
                <span class="bm-mini-pill gold">Player-GUID: Verified</span>
                <span class="bm-mini-pill">${t("Harita Pini: Aktif", "World Map Pin: Active")}</span>
                <span class="bm-mini-pill">${t("Sıfır Spam (#BountyMaster)", "Zero Spam (#BountyMaster)")}</span>
              </div>
            </div>
          </div>`;
      })
      .join("");
  }

  function renderCompletedTab() {
    const cm = CLASS_META.ROGUE;
    document.getElementById("boardCompletedList").innerHTML = `
      <div class="bm-contract-card claimed expanded">
        <div class="bm-contract-top">
          <div class="bm-strip"></div>
          <div class="bm-avatar" style="width:46px;height:46px;background:${cm.bg};filter:grayscale(0.75);">
            ${cm.svg.replace("<svg ", '<svg style="width:26px;height:26px;" ')}
            <span class="bm-avatar-lvl">60</span>
          </div>
          <div style="min-width:0;">
            <div class="bm-c-head">
              <span class="bm-c-name" style="color:${cm.color};">Vexblade</span>
              <span class="bm-c-meta">• ${t("Caner tarafından avlandı", "Slain by Caner")}</span>
            </div>
            <div class="bm-c-pills">
              <span class="bm-mini-pill emerald">✓ ${t("TAMAMLANDI & ÖDENDİ", "FULFILLED & PAID")}</span>
              <span class="bm-mini-pill gold">✓ ${t("KANIT FOTOĞRAFI DOĞRULANDI", "KILL PROOF VERIFIED")}</span>
            </div>
            <div class="bm-c-quote">${t('"Booty Bay çıkışında yakalandı, ceset kanıtı R2 CDN\'e yüklendi."', '"Caught outside Booty Bay — corpse proof uploaded to R2 CDN."')}</div>
            <div class="bm-c-footer">${t("Ödeyen: Kaelen Voss (+15 Trust Rep) • Sıfır /reload görüntüleme", "Paid by Kaelen Voss (+15 Trust Rep) • Zero /reload viewer")}</div>
          </div>
          <div class="bm-c-right">
            <div class="bm-gold-plate">
              <small>${t("ÖDENEN", "PAID")}</small>
              <strong>25g 00s</strong>
            </div>
            <button id="openProofBtn" class="bm-wow-btn emerald bm-hop-btn" type="button">📷 ${t("VIEW KILL SCREENSHOT", "VIEW KILL SCREENSHOT")}</button>
          </div>
        </div>
      </div>`;
    const pbtn = document.getElementById("openProofBtn");
    if (pbtn) {
      pbtn.addEventListener("click", (e) => {
        e.stopPropagation();
        SFX.click();
        document.getElementById("proofModal").classList.add("open");
      });
    }
  }

  // Board card click delegation
  document.getElementById("boardCardList").addEventListener("click", (e) => {
    const btn = e.target.closest("button[data-act]");
    if (btn) {
      e.stopPropagation();
      const act = btn.dataset.act;
      const c = DEMO_CONTRACTS.find((x) => x.key === btn.dataset.key);
      if (!c) return;
      if (act === "take") {
        c.taken = !c.taken;
        c.hunters += c.taken ? 1 : -1;
        SFX.click();
        renderBoardCards();
      } else if (act === "pot") {
        SFX.coin();
        btn.textContent = "+5g ✓";
      } else if (act === "hop") {
        SFX.layerHop();
        btn.textContent = t("✓ İstek Gönderildi!", "✓ Hop Sent!");
      } else {
        SFX.click();
      }
      return;
    }
    const card = e.target.closest(".bm-contract-card[data-card]");
    if (card) {
      SFX.click();
      const k = card.dataset.card;
      expandedCardKey = expandedCardKey === k ? null : k;
      renderBoardCards();
    }
  });

  // Board Filters
  document.querySelectorAll(".bm-fpill").forEach((pill) => {
    pill.addEventListener("click", () => {
      SFX.click();
      activeFilter = pill.dataset.filter;
      document.querySelectorAll(".bm-fpill").forEach((p) => p.classList.toggle("active", p === pill));
      renderBoardCards();
    });
  });

  // Board Left Rail Tabs
  const panes = {
    global: document.getElementById("boardPaneGlobal"),
    completed: document.getElementById("boardPaneCompleted"),
    payout: document.getElementById("boardPanePayout"),
    leaderboard: document.getElementById("boardPaneLeaderboard"),
  };
  document.querySelectorAll(".bm-rail-btn").forEach((btn) => {
    btn.addEventListener("click", () => {
      SFX.click();
      const tab = btn.dataset.boardTab;
      document.querySelectorAll(".bm-rail-btn").forEach((b) => b.classList.toggle("active", b === btn));
      Object.entries(panes).forEach(([k, el]) => {
        if (el) el.style.display = k === tab ? "block" : "none";
      });
    });
  });

  // Mailbox 1-Click Payout Interactive Demo
  const fillMailBtn = document.getElementById("fillMailBtn");
  const sendMailBtn = document.getElementById("sendMailBtn");
  const mailToVal = document.getElementById("mailToVal");
  const mailSubjVal = document.getElementById("mailSubjVal");
  const mailGoldVal = document.getElementById("mailGoldVal");
  const mailStateVal = document.getElementById("mailStateVal");
  const payoutStatusMsg = document.getElementById("payoutStatusMsg");

  fillMailBtn.addEventListener("click", () => {
    SFX.coin();
    mailToVal.textContent = "Lyra Dawn";
    mailToVal.classList.add("filled");
    mailSubjVal.textContent = "Bounty Master: Vexblade";
    mailSubjVal.classList.add("filled");
    mailGoldVal.textContent = "25g 00s 00c";
    mailGoldVal.classList.add("filled");
    mailStateVal.textContent = t("Gönderime Hazır", "Ready to Send");
    sendMailBtn.style.display = "inline-flex";
    payoutStatusMsg.textContent = t(
      "Alıcı, konu ve 25g otomatik doldu — şimdi Send'e bas!",
      "Recipient, subject & 25g auto-filled — click Send to finish!"
    );
  });

  sendMailBtn.addEventListener("click", () => {
    SFX.layerHop();
    mailStateVal.textContent = t("✓ ÖDENDİ (+15 Trust Rep)", "✓ PAID (+15 Trust Rep)");
    mailStateVal.style.color = "#8bf0bf";
    sendMailBtn.style.display = "none";
    fillMailBtn.textContent = t("✓ Ödeme Doğrulandı", "✓ Payout Verified");
    fillMailBtn.classList.add("emerald");
    payoutStatusMsg.textContent = t(
      "Ödeme ağa doğrulandı! Güvenilir Ödeyici (+15 Trust Rep) kazandın.",
      "Payout verified across the network! Earned +15 Trust Rep."
    );
  });

  // Proof Modal close
  const proofModal = document.getElementById("proofModal");
  document.getElementById("closeProofModal").addEventListener("click", () => {
    SFX.click();
    proofModal.classList.remove("open");
  });
  proofModal.addEventListener("click", (e) => {
    if (e.target === proofModal) proofModal.classList.remove("open");
  });

  // =========================================================================
  // 6. Language Switcher + Initial Boot
  // =========================================================================
  const trBtn = document.getElementById("langTrBtn");
  const enBtn = document.getElementById("langEnBtn");

  function applyLang(lang) {
    currentLang = lang === "en" ? "en" : "tr";
    try { localStorage.setItem("bm_lang", currentLang); } catch (_) {}
    document.documentElement.lang = currentLang;
    document.title =
      currentLang === "tr"
        ? "Bounty Master — WoW: Forever Global World PvP Ödül Tahtası"
        : "Bounty Master — Global World PvP Bounty Board for WoW: Forever";

    const dict = currentLang === "tr" ? TR_TEXT : EN_TEXT;
    document.querySelectorAll("[data-i18n]").forEach((el) => {
      const k = el.dataset.i18n;
      if (dict[k] !== undefined) el.innerHTML = dict[k];
    });
    if (trBtn) trBtn.classList.toggle("active", currentLang === "tr");
    if (enBtn) enBtn.classList.toggle("active", currentLang === "en");
    soundToggleBtn.innerHTML = soundEnabled
      ? `🔊 <span>${t("Ses Açık", "Sound On")}</span>`
      : `🔇 <span>${t("Sessiz", "Muted")}</span>`;

    renderBoardCards();
    renderCompletedTab();
    runScenario(currentScenario, false);
  }

  if (trBtn) trBtn.addEventListener("click", () => { SFX.click(); applyLang("tr"); });
  if (enBtn) enBtn.addEventListener("click", () => { SFX.click(); applyLang("en"); });

  applyLang(currentLang);
})();

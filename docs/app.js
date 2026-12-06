(function () {
  "use strict";

  // =========================================================================
  // 1. Real In-Game Audio Player (reads from docs/assets/sfx/*.ogg|mp3|wav)
  // =========================================================================
  let soundEnabled = true;

  const SFX_FILES = {
    readyCheck: "ready_check",
    raidWarning: "raid_warning",
    questComplete: "quest_complete",
    killImpact: "epic_toast",
    layerHop: "epic_toast",
    daggerFly: "legendary_toast",
    noteChime: "note_chime",
    coin: "coin",
    click: "click",
  };

  const sfxCache = {};

  function playRealSfx(key, volume) {
    if (!soundEnabled) return;
    const base = SFX_FILES[key];
    if (!base) return;
    const vol = typeof volume === "number" ? volume : 0.85;

    if (sfxCache[base] === false) return;

    if (typeof sfxCache[base] === "string") {
      try {
        const a = new Audio(sfxCache[base]);
        a.volume = vol;
        a.play().catch(() => {});
      } catch (_) {}
      return;
    }

    // Try .ogg first (Wowhead default), then .mp3, then .wav
    const exts = ["ogg", "mp3", "wav"];
    let idx = 0;
    function tryNext() {
      if (idx >= exts.length) {
        sfxCache[base] = false;
        return;
      }
      const url = `assets/sfx/${base}.${exts[idx++]}`;
      const a = new Audio();
      a.volume = vol;
      a.preload = "auto";
      a.addEventListener(
        "canplaythrough",
        () => {
          sfxCache[base] = url;
          a.play().catch(() => {});
        },
        { once: true }
      );
      a.addEventListener("error", tryNext, { once: true });
      a.src = url;
      a.load();
    }
    tryNext();
  }

  const SFX = {
    click() { playRealSfx("click", 0.55); },
    coin() { playRealSfx("coin", 0.80); },
    questComplete() { playRealSfx("questComplete", 0.85); },
    daggerFly() { playRealSfx("daggerFly", 0.85); },
    killImpact() { playRealSfx("killImpact", 0.90); },
    readyCheck() { playRealSfx("readyCheck", 0.88); },
    raidWarning() { playRealSfx("raidWarning", 0.90); },
    layerHop() { playRealSfx("layerHop", 0.85); },
    noteChime() { playRealSfx("noteChime", 0.62); },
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
    nav_notes: "Player Notes",
    nav_proof: "Kill Proof",
    nav_ui: "In-Game UI",
    nav_feat: "Features",
    nav_dl: "Download",
    nav_cta: "Download Free",
    hero_pill: "WoW: Forever 1.60.1 • 100% Free &amp; Open Source",
    hero_vt: "✓ VirusTotal Clean (v1.5.22)",
    hero_h1_a: "Got ganked?",
    hero_h1_b: "Put gold on their head. Let the server handle it.",
    hero_lead:
      "An open-source World PvP bounty board and <strong>Personal Player Notebook</strong> for WoW: Forever. Super useful even if you're the only one using it: save permanent long notes on any player, see them on hover tooltips, track online status — and drop a bounty in 1 click when someone ganks you!",
    hero_btn_dl: "Download Now (v1.5.22)",
    hero_btn_cf: "🔥 Install on CurseForge",
    hero_btn_sim: "Try In-Game Effects ↓",
    trust_1: "Useful even solo (Player Notes)",
    trust_2: "GUID verified &amp; 2-Strike ban",
    trust_3: "Zero memory reading (ToS safe)",
    hs_title: "What's inside v1.5.22?",
    hs_badge: "R2 + D1 LIVE",
    qs1_t: "Personal Player Notes",
    qs1_d: "Useful even 100% solo: target anyone, write up to 1,000-char notes, see them in tooltips.",
    qs2_t: "Zero /reload Kill Proof",
    qs2_d: "Click once on any completed bounty to view the proof screenshot over WoW.",
    qs3_t: "1-Click Layer Hop",
    qs3_d: "Hop straight to the target's layer — the host earns +2 Rep for inviting.",
    qs4_t: "1-Click Installer (.msi)",
    qs4_d: "Finds WoW automatically, installs and updates the AddOn for you.",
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
    sim_b_note: "📝 Noted Player",
    sim_b_revenge: "🔥 Slain in PvP",
    sim_replay: "↻ Replay",
    sim_sfx_on: "Sound On",
    kfx_hunter_role: "BOUNTY HUNTER",
    kfx_target_role: "WANTED TARGET",
    cw_k: "LIVE SYNC COMPANION • DESKTOP OVERLAY",
    cw_t: "WANTED! 25g BOUNTY ON YOUR HEAD!",
    cw_s: 'Posted by Vexblade • "Camped me twice in Stranglethorn — finish them!"',
    sim_chat_init: 'Live stage ready — pick any scenario or click "Replay".',
    ns_tag: "USEFUL EVEN 100% SOLO • PERMANENT",
    ns_title: "A Personal Player Notebook That's Worth Installing Even Solo",
    ns_lead:
      "Wondering if enough people on your server use it yet? Bounty Master isn't just a bounty board — it's also your personal, permanent player dossier for every ally and rival you meet.",
    ns_p1:
      "<strong>Click Any Player, Auto-Fill Everything:</strong> Right-click any player → <em>Add / Edit Note</em> (or type <code>/bm note</code>). Name, Class, Race, Level &amp; Faction fill in automatically — with a huge <strong>1,000-character</strong> multi-line editor.",
    ns_p2:
      "<strong>Permanent &amp; Private:</strong> Your notes never expire — only you can delete them. Tag players as <em>Kill on Sight</em>, <em>Avoid</em>, <em>Ally / Good</em>, or <em>Note</em>.",
    ns_p3:
      '<strong>Hover Tooltips + Distinct Soft Alerts:</strong> When a noted player walks by, joins your group, or gets a bounty placed on them, you get a clearly labeled <strong>"YOUR NOTE"</strong> alert with a softer whisper chime — never confused with a bounty.',
    ns_p4:
      "<strong>1-Click Whisper &amp; Silent Online/Zone Check:</strong> Whisper same-faction noted players straight from their card, and silently refresh their live <strong>ONLINE • Orgrimmar</strong> status without ever popping open the Who window.",
    ns_cta_tab: "Try Player Notes Tab ↓",
    ns_cta_sim: "Preview Note Alert",
    ns_tt_lbl: "LIVE IN-GAME HOVER TOOLTIP PREVIEW:",
    ns_tt_cmd: "In-game shortcuts: <code>/bm note</code> • <code>/bm notes</code> • <code>Right-Click → Add Note</code>",
    ns_tt_solo: "✓ 100% Local &amp; Permanent",
    ui_kicker: "IN-GAME /bm WINDOW",
    ui_title: "Click Around the Actual AddOn UI",
    ui_sub:
      "Switch tabs on the left rail, click cards to open the accordion drawer, view a kill proof photo, or test the 1-click Mailbox payout panel.",
    tab_global: "Global Board",
    tab_notes: "Player Notes",
    tab_done: "Completed",
    tab_payout: "Mailbox Payout",
    tab_lb: "Leaderboard",
    nflt_all: "All",
    nflt_kos: "Kill on Sight",
    nflt_avoid: "Avoid",
    nflt_friend: "Ally / Good",
    notes_solo_hint: "Works 100% solo • Shows automatically on hover tooltip",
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
    ps_tag: "SIGNATURE FEATURE • ZERO /RELOAD",
    ps_title: "See Revenge With Your Own Eyes: Sealed Kill Proof Screenshots",
    ps_lead:
      "The best part of putting gold on a ganker's head is actually seeing their corpse on the ground. In Bounty Master, landing the killing blow isn't the end — the hunter has to stand over the corpse and snap a sealed proof photo.",
    ps_s1_t: "Click the Corpse &amp; Snap Proof (2-Minute Rule)",
    ps_s1_d:
      "The moment the target dies, a 2-minute countdown starts. The hunter MUST click the victim's <strong>dead corpse</strong> (verified by exact Player-GUID). If the 2-minute window runs out without a photo, the bounty automatically drops to <strong>50% (half) reward</strong>.",
    ps_s2_t: "Official Seal + Smart Corpse Auto-Crop",
    ps_s2_d:
      "One click stamps the official <strong>Bounty Proof Seal</strong> (Hunter, Target, Zone, Gold) on top of the screen. Companion automatically detects the shot, <strong>crops &amp; zooms tight onto the corpse</strong>, and uploads it to Cloudflare R2 CDN.",
    ps_s3_t: "Zero /reload — Pops Over WoW Instantly (~0.25s)",
    ps_s3_d:
      "When the poster (or any curious player) clicks <em>\"View Kill Screenshot\"</em>, there's no <code>Alt+Tab</code> and no <code>/reload</code> — the zoomed proof pops straight over WoW in an <strong>Always-On-Top</strong> Trophy Viewer. The temporary trigger shot is deleted immediately so your folder stays clean.",
    ps_b1: "🎯 No fake kills (GUID + dead corpse check)",
    ps_b2: "📷 Auto-Crop zooms straight onto the corpse",
    ps_b3: "⚡ Test right now in-game: <code>/bm proof</code>",
    ps_cta_modal: "Open Full Proof Viewer",
    ps_cta_done: "See Completed Tab ↑",
    ps_stage_lbl: "STEP-BY-STEP LIVE FLOW (CLICK TO TRY):",
    ps_p1: "1. Snap",
    ps_p2: "2. Auto-Crop",
    ps_p3: "3. View Live",
    ps_s1_card_h: "CORPSE PROOF REQUIRED",
    ps_s1_card_t: "Time Left: 01:48 • Full Reward (25g)",
    ps_s1_card_ok: "<strong>Vexblade</strong> targeted (Dead) • Player-GUID matched!",
    ps_s1_snap: "📸 Snap Proof Photo",
    ps_s1_hint: "If 2 min expires without a photo, contract completes at 50% (half) reward.",
    ps_s2_crop_tag: "AUTO-CROP ZOOM • CORPSE LOCKED",
    ps_s2_l1: "✓ 0.4s optical coordinate strip decoded",
    ps_s2_l2: "✓ Corpse tightly framed • Uploaded to Cloudflare R2 (42 KB)",
    ps_s2_next: "Step 3: How Does It Open In-Game? →",
    ps_s3_bg: "WoW Stays Open Behind It (No /reload or Alt+Tab)",
    ps_s3_meta: "Hunter: Caner • 25g 00s • Stranglethorn Vale",
    ps_s3_m1: "⚡ ~0.25s instant pop-up",
    ps_s3_m2: "🧹 Temp trigger auto-deleted",
    ps_s3_m3: "🛡️ 100% ToS Safe",
    ps_s3_open: "🔍 Open Full-Size Trophy Viewer",
    ps_foot_l: "Try it in-game: <code>/bm proof</code> (works on any live target!)",
    ps_foot_r: "✓ R2 CDN • Viewable 24/7",
    feat_kicker: "WHAT IT DOES",
    feat_title: "Features That Actually Matter in World PvP",
    feat_sub:
      "No bloat — every system was built to fix a real headache in open-world PvP.",
    f7_t: "Personal Player Notebook (Useful Even Solo!)",
    f7_d: "Useful even 100% solo. Target any player — Name, Class & Level auto-fill; write permanent multi-line notes (up to 1,000 chars), Whisper in 1 click, check Online status, and get clearly labeled 'YOUR NOTE' alerts with a softer chime whenever they're nearby, join your party, or get a bounty posted on them.",
    f1_t: "Real Player-GUID Only (No Fake Bounties)",
    f1_d: "Nobody can type random fake names. Targets come from live target, nearby sighting, or auto-captured PvP death. Max 2 active bounties per player; 24h enemy expiry and 3-day same-faction expiry.",
    f2_t: "Zero /reload Kill Proof Photos",
    f2_d: "After a kill, the hunter has 2 minutes to click the corpse and snap a watermarked proof photo. Anyone clicking 'View Kill Screenshot' sees it pop up over WoW instantly — no /reload, no copy-paste.",
    f3_t: "Map Pins, Nameplates &amp; 1-Click Layer Hop",
    f3_d: "Every open bounty shows on your World Map and lights up nameplates nearby. Target on another layer? Request a 1-click Layer Hop — the host earns +2 Rep for inviting you.",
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
    dl_kicker: "DOWNLOADS • v1.5.22",
    dl_stat_total: "Total Downloads (All Versions)",
    dl_stat_msi: "Setup Installer (.msi)",
    dl_stat_zip: "AddOn Only (.zip)",
    dl_stat_live: "GitHub Releases • Live",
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
    dl2_tag: "CURSEFORGE • ADDON ONLY / MANUAL INSTALL",
    dl2_desc:
      "Install the WoW AddOn in 1 click through the CurseForge app, or grab the plain ZIP manually. You can also run the optional Live Sync Companion straight from Python without any installer.",
    dl2_py: "Inspect Python source",
    dl2_btn_cf: "Install on CurseForge",
    dl2_btn_zip: "Manual ZIP",
    dl2_btn_gh: "GitHub",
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
    } else if (kind === "note") {
      renderPortraitInto(alertAvatar, "ROGUE", false);
      alertLvl.textContent = "60";
      alertKicker.textContent = t("SENİN NOTUN  •  NOT ALDIĞIN OYUNCU YAKINDA!", "YOUR NOTE  •  NOTED PLAYER NEARBY!");
      alertTitle.innerHTML = `<span style="color:#FFF569;">Vexblade</span> <span style="color:#9a92a6;font-size:0.84rem;">• Booty Bay (28, 76)</span>`;
      alertSub.textContent = t(
        '"Akşam 21:00 civarı hep Nesingwary kampında geziyor. Kidney\'de trinket atıp direkt Disarm bas!"',
        '"Always camps Nesingwary around 21:00. Trinket Kidney and disarm right away!"'
      );
      alertGold.textContent = t("GÖRÜNCE KES", "KILL ON SIGHT");
      alertActionBtn.textContent = t("Notu Gör", "View Note");
      alertActionBtn.classList.add("dark");
      alertActionBtn.style.display = "inline-flex";
      alertActionBtn.onclick = () => {
        SFX.click();
        alertActionBtn.textContent = t("✓ Not Açıldı", "✓ Note Opened");
      };
      if (withAudio) SFX.noteChime();
      setChat(
        t(
          'Bounty uyarısından net şekilde ayrılır (<strong style="color:#f2ce74;">SENİN NOTUN</strong>) ve başına bounty konulmasına göre çok daha yumuşak bir fısıltı sesiyle çalar!',
          'Clearly labeled (<strong style="color:#f2ce74;">YOUR NOTE</strong>) so you never confuse it with a bounty, using a softer whisper chime!'
        ),
        "SFX: TELL_MESSAGE (3081 — Soft Chime)"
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
                  ${c.key === "c3" ? `<span class="bm-mini-pill">○ OFFLINE</span>` : `<span class="bm-mini-pill emerald">● ONLINE</span>`}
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

  // Demo Personal Player Notes
  const DEMO_NOTES = [
    {
      key: "n1",
      name: "Vexblade",
      cls: "ROGUE",
      level: 60,
      race: "Undead",
      side: "enemy",
      tag: "kos",
      zone: "Stranglethorn Vale",
      noteTr: "Akşam 21:00 civarı hep Nesingwary kampında geziyor.\nCheap Shot + Kidney ile açıyor; Kidney'de trinket atıp direkt Disarm bas.\nGenelde Nyxshade adında bir Shadow Priest ile ikili takılıyor.",
      noteEn: "Always camps Nesingwary's Expedition around 21:00 server time.\nOpens with Cheap Shot + Kidney; trinket Kidney and disarm right away.\nUsually duos with a Shadow Priest named Nyxshade.",
    },
    {
      key: "n2",
      name: "Lyra Dawn",
      cls: "HUNTER",
      level: 60,
      race: "Night Elf",
      side: "friendly",
      tag: "friend",
      zone: "Blackrock Mountain",
      noteTr: "Zindanda çok sakin ve güvenilir oyuncu. UBRS/BRD'de trap kontrolü harika, iki kez karşılıksız Layer Hop yaptırdı.\nRaid veya World PvP grubu kurarken mutlaka davet et!",
      noteEn: "Super chill & reliable dungeon player. Great trap control in UBRS/BRD and helped me hop layers twice for free.\nAlways invite for raids or World PvP groups!",
    },
    {
      key: "n3",
      name: "Greedfang",
      cls: "WARRIOR",
      level: 60,
      race: "Orc",
      side: "friendly",
      tag: "avoid",
      zone: "Blackrock Depths",
      noteTr: "Caster yüzüğüne ve Hand of Justice'a Need basıp zindan ortasında Hearthstone attı.\nKesinlikle pug veya raid grubuna alma.",
      noteEn: "Rolled Need on caster ring & Hand of Justice then hearthed mid-run.\nDo NOT invite to dungeon or raid pugs.",
    },
  ];
  let activeNoteFilter = "all";

  function renderNotesTab() {
    const list = document.getElementById("boardNotesList");
    if (!list) return;
    const filtered = DEMO_NOTES.filter((n) => activeNoteFilter === "all" || n.tag === activeNoteFilter);
    list.innerHTML = filtered
      .map((n) => {
        const cm = CLASS_META[n.cls] || CLASS_META.WARRIOR;
        const cardCls = n.tag === "avoid" ? "friendly" : n.tag === "friend" ? "claimed" : "";
        const tagPill =
          n.tag === "kos"
            ? `<span class="bm-mini-pill enemy">${t("GÖRÜNCE KES", "KILL ON SIGHT")}</span>`
            : n.tag === "avoid"
            ? `<span class="bm-mini-pill friendly">${t("UZAK DUR", "AVOID")}</span>`
            : `<span class="bm-mini-pill emerald">${t("DOST / İYİ", "ALLY / GOOD")}</span>`;
        const body = (currentLang === "tr" ? n.noteTr : n.noteEn).replace(/\n/g, "<br />");
        const onlinePill =
          n.key === "n3"
            ? `<span class="bm-mini-pill">○ OFFLINE</span>`
            : `<span class="bm-mini-pill emerald">● ONLINE</span>`;
        const whisperBtn =
          n.side !== "enemy"
            ? `<button class="bm-wow-btn dark" style="padding:3px 10px;font-size:0.70rem;" type="button" onclick="this.textContent='✓ /w ${n.name}'">${t("Whisper", "Whisper")}</button>`
            : "";
        return `
          <div class="bm-contract-card ${cardCls}">
            <div class="bm-contract-top" style="grid-template-columns:46px minmax(0,1fr);cursor:default;">
              <div class="bm-strip"></div>
              <div class="bm-avatar" style="width:44px;height:44px;background:${cm.bg};">
                ${cm.svg.replace("<svg ", '<svg style="width:24px;height:24px;" ')}
                <span class="bm-avatar-lvl">${n.level}</span>
              </div>
              <div style="min-width:0;">
                <div class="bm-c-head" style="justify-content:space-between;">
                  <div>
                    <span class="bm-c-name" style="color:${cm.color};">${n.name}</span>
                    <span class="bm-c-meta" style="margin-left:6px;">Lvl ${n.level} ${n.race} • ${n.zone}</span>
                  </div>
                  ${whisperBtn}
                </div>
                <div class="bm-c-pills">
                  ${tagPill}
                  ${onlinePill}
                  <span class="bm-mini-pill gold">∞ ${t("Süresiz", "Permanent")}</span>
                  <span class="bm-mini-pill">${t("Tooltip'te Gösterilir", "Shown in Tooltip")}</span>
                </div>
                <div style="font-size:0.80rem;color:#ede4d3;background:rgba(10,9,14,0.82);border:1px solid rgba(255,255,255,0.08);padding:8px 10px;border-radius:4px;line-height:1.45;">
                  ${body}
                </div>
              </div>
            </div>
          </div>`;
      })
      .join("");
  }

  document.querySelectorAll("button[data-nfilter]").forEach((pill) => {
    pill.addEventListener("click", () => {
      SFX.click();
      activeNoteFilter = pill.dataset.nfilter;
      document.querySelectorAll("button[data-nfilter]").forEach((p) => p.classList.toggle("active", p === pill));
      renderNotesTab();
    });
  });

  // Board Left Rail Tabs
  const panes = {
    global: document.getElementById("boardPaneGlobal"),
    notes: document.getElementById("boardPaneNotes"),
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
  // 5.5. Player Notes Spotlight Interactive Tooltip + Jump Shortcuts
  // =========================================================================
  const TT_SAMPLES = {
    vex: {
      name: "Vexblade",
      color: "#FFF569",
      guild: "<Crimson Fang>",
      info: "Level 60 Undead Rogue (Player)",
      pvp: "PvP • Horde",
      pvpCol: "#ff5555",
      tagTr: "[GÖRÜNCE KES]",
      tagEn: "[KILL ON SIGHT]",
      tagCol: "#e5484d",
      noteTr: "Akşam 21:00 civarı hep Nesingwary kampında geziyor. Cheap Shot + Kidney ile açıyor; Kidney'de trinket atıp direkt Disarm bas!",
      noteEn: "Always camps Nesingwary's Expedition around 21:00. Opens Cheap Shot + Kidney — trinket Kidney and disarm immediately!",
    },
    lyra: {
      name: "Lyra Dawn",
      color: "#AAD372",
      guild: "<Silverwind>",
      info: "Level 60 Night Elf Hunter (Player)",
      pvp: "Alliance • ONLINE (Blackrock Mountain)",
      pvpCol: "#38b27a",
      tagTr: "[DOST / İYİ]",
      tagEn: "[ALLY / GOOD]",
      tagCol: "#38b27a",
      noteTr: "Zindanda çok sakin ve güvenilir oyuncu. UBRS/BRD'de trap kontrolü harika, iki kez karşılıksız Layer Hop yaptırdı. Raid veya PvP'ye mutlaka davet et!",
      noteEn: "Super chill & reliable dungeon player. Great trap control in UBRS/BRD and helped me hop layers twice for free. Always invite!",
    },
    greed: {
      name: "Greedfang",
      color: "#C79C6E",
      guild: "<Iron Reavers>",
      info: "Level 60 Orc Warrior (Player)",
      pvp: "Horde • OFFLINE",
      pvpCol: "#8a8199",
      tagTr: "[UZAK DUR]",
      tagEn: "[AVOID]",
      tagCol: "#b570f0",
      noteTr: "Caster yüzüğüne ve Hand of Justice'a Need basıp zindan ortasında Hearthstone attı. Kesinlikle pug veya raid grubuna alma.",
      noteEn: "Rolled Need on caster ring & Hand of Justice then hearthed mid-run. Do NOT invite to dungeon or raid pugs.",
    },
  };
  let activeTtKey = "vex";

  function renderTooltipPreview() {
    const s = TT_SAMPLES[activeTtKey] || TT_SAMPLES.vex;
    const nm = document.getElementById("ttName");
    if (!nm) return;
    nm.textContent = s.name;
    nm.style.color = s.color;
    document.getElementById("ttGuild").textContent = s.guild;
    document.getElementById("ttInfo").textContent = s.info;
    const pvpEl = document.getElementById("ttPvp");
    pvpEl.textContent = s.pvp;
    pvpEl.style.color = s.pvpCol;
    document.getElementById("ttBmHdr").innerHTML =
      `BOUNTY MASTER • <span style="color:${s.tagCol};">${currentLang === "tr" ? s.tagTr : s.tagEn}</span>`;
    document.getElementById("ttBmNote").textContent = currentLang === "tr" ? s.noteTr : s.noteEn;
  }

  document.querySelectorAll(".tt-chip").forEach((btn) => {
    btn.addEventListener("click", () => {
      SFX.click();
      activeTtKey = btn.dataset.tt;
      document.querySelectorAll(".tt-chip").forEach((b) => b.classList.toggle("active", b === btn));
      renderTooltipPreview();
    });
  });

  const jumpNotesTabBtn = document.getElementById("jumpNotesTabBtn");
  if (jumpNotesTabBtn) {
    jumpNotesTabBtn.addEventListener("click", () => {
      SFX.click();
      const notesTabBtn = document.querySelector('.bm-rail-btn[data-board-tab="notes"]');
      if (notesTabBtn) notesTabBtn.click();
    });
  }
  const jumpNoteSimBtn = document.getElementById("jumpNoteSimBtn");
  if (jumpNoteSimBtn) {
    jumpNoteSimBtn.addEventListener("click", () => {
      runScenario("note", true);
    });
  }

  // =========================================================================
  // 5.6. Kill Proof Screenshot Spotlight Interactive 3-Step Flow
  // =========================================================================
  const proofStepCards = document.querySelectorAll(".proof-step-card");
  const proofStagePills = document.querySelectorAll(".ps-pill");
  const proofStagePanes = document.querySelectorAll(".pstage-pane");
  const proofCamFlash = document.getElementById("proofCamFlash");

  function setProofStep(stepNum) {
    const s = String(stepNum);
    proofStepCards.forEach((c) => c.classList.toggle("active", c.dataset.pstep === s));
    proofStagePills.forEach((p) => p.classList.toggle("active", p.dataset.pstep === s));
    proofStagePanes.forEach((pane) => pane.classList.toggle("active", pane.dataset.pstage === s));
  }

  proofStepCards.forEach((btn) => {
    btn.addEventListener("click", () => {
      SFX.click();
      setProofStep(btn.dataset.pstep);
    });
  });
  proofStagePills.forEach((btn) => {
    btn.addEventListener("click", () => {
      SFX.click();
      setProofStep(btn.dataset.pstep);
    });
  });

  const simSnapProofBtn = document.getElementById("simSnapProofBtn");
  if (simSnapProofBtn) {
    simSnapProofBtn.addEventListener("click", () => {
      SFX.layerHop();
      if (proofCamFlash) {
        proofCamFlash.classList.remove("pop");
        void proofCamFlash.offsetWidth;
        proofCamFlash.classList.add("pop");
      }
      setTimeout(() => setProofStep("2"), 340);
    });
  }

  document.querySelectorAll("[data-pstep-next]").forEach((btn) => {
    btn.addEventListener("click", () => {
      SFX.click();
      setProofStep(btn.dataset.pstepNext);
    });
  });

  const openProofFromSpotBtn = document.getElementById("openProofFromSpotBtn");
  if (openProofFromSpotBtn) {
    openProofFromSpotBtn.addEventListener("click", () => {
      SFX.click();
      proofModal.classList.add("open");
    });
  }
  const simOpenProofViewerBtn = document.getElementById("simOpenProofViewerBtn");
  if (simOpenProofViewerBtn) {
    simOpenProofViewerBtn.addEventListener("click", () => {
      SFX.click();
      proofModal.classList.add("open");
    });
  }
  const simThumbOpenBtn = document.getElementById("simThumbOpenBtn");
  if (simThumbOpenBtn) {
    simThumbOpenBtn.addEventListener("click", () => {
      SFX.click();
      proofModal.classList.add("open");
    });
  }
  const jumpCompletedTabBtn = document.getElementById("jumpCompletedTabBtn");
  if (jumpCompletedTabBtn) {
    jumpCompletedTabBtn.addEventListener("click", () => {
      SFX.click();
      const doneTabBtn = document.querySelector('.bm-rail-btn[data-board-tab="completed"]');
      if (doneTabBtn) doneTabBtn.click();
    });
  }

  // =========================================================================
  // 5.7. Live GitHub Releases Sync (Version, VirusTotal links & Download Stats)
  // =========================================================================
  let dlStatsCache = null;

  function renderDownloadStats() {
    if (!dlStatsCache) return;
    const fmt = (n) => Number(n || 0).toLocaleString(currentLang === "tr" ? "tr-TR" : "en-US");
    const ver = dlStatsCache.latest || "v1.5.22";
    const elTotal = document.getElementById("dlStatTotal");
    const elMsi = document.getElementById("dlStatMsi");
    const elZip = document.getElementById("dlStatZip");
    const elVer = document.getElementById("dlStatVer");
    const heroPill = document.getElementById("heroDlPill");
    const heroPillTxt = document.getElementById("heroDlPillText");

    if (elTotal) elTotal.textContent = fmt(dlStatsCache.total);
    if (elMsi) elMsi.textContent = fmt(dlStatsCache.msi);
    if (elZip) elZip.textContent = fmt(dlStatsCache.zip);
    if (elVer) elVer.textContent = ver;

    // Live-sync every version badge, CTA, heading & VirusTotal link across the page
    document.querySelectorAll(".ver-chip").forEach((el) => { el.textContent = ver; });
    const heroVtEl = document.querySelector('[data-i18n="hero_vt"]');
    if (heroVtEl) {
      heroVtEl.textContent =
        currentLang === "tr"
          ? `✓ VirusTotal Temiz (${ver})`
          : `✓ VirusTotal Clean (${ver})`;
    }
    const heroDlBtn = document.querySelector('[data-i18n="hero_btn_dl"]');
    if (heroDlBtn) {
      heroDlBtn.textContent =
        currentLang === "tr" ? `Hemen İndir (${ver})` : `Download Now (${ver})`;
    }
    const hsTitle = document.querySelector('[data-i18n="hs_title"]');
    if (hsTitle) {
      hsTitle.textContent =
        currentLang === "tr" ? `${ver} Neler Geliyor?` : `What's inside ${ver}?`;
    }
    const dlKicker = document.querySelector('[data-i18n="dl_kicker"]');
    if (dlKicker) {
      dlKicker.textContent =
        currentLang === "tr" ? `İNDİRME MERKEZİ • ${ver}` : `DOWNLOADS • ${ver}`;
    }
    document.querySelectorAll("[data-ver-msi]").forEach((el) => {
      el.textContent = `BountyMaster-Setup.msi (${ver})`;
    });
    document.querySelectorAll("[data-ver-zip]").forEach((el) => {
      el.textContent = `CurseForge / AddOn ZIP (${ver})`;
    });
    document.querySelectorAll("[data-ver-releases]").forEach((el) => {
      el.textContent = `Releases (${ver})`;
    });
    if (dlStatsCache.msiVt) {
      document.querySelectorAll("[data-vt-msi]").forEach((a) => { a.href = dlStatsCache.msiVt; });
    }
    if (dlStatsCache.zipVt) {
      document.querySelectorAll("[data-vt-zip]").forEach((a) => { a.href = dlStatsCache.zipVt; });
    }

    if (heroPill && heroPillTxt && dlStatsCache.total > 0) {
      heroPillTxt.textContent =
        currentLang === "tr"
          ? `↓ ${fmt(dlStatsCache.total)} Toplam İndirme`
          : `↓ ${fmt(dlStatsCache.total)} Total Downloads`;
      heroPill.style.display = "inline-flex";
    }
  }

  async function loadDownloadStats() {
    const CACHE_KEY = "bm_gh_dl_all_v4";
    const CACHE_TTL = 60 * 1000;
    try {
      const raw = localStorage.getItem(CACHE_KEY);
      if (raw) {
        const parsed = JSON.parse(raw);
        if (parsed && parsed.ts && Date.now() - parsed.ts < CACHE_TTL && parsed.data) {
          dlStatsCache = parsed.data;
          renderDownloadStats();
          return;
        }
      }
    } catch (_) {}

    try {
      const allReleases = [];
      for (let page = 1; page <= 5; page++) {
        const res = await fetch(
          `https://api.github.com/repos/warlordsw/BountyMaster/releases?per_page=100&page=${page}`,
          { headers: { Accept: "application/vnd.github+json" } }
        );
        if (!res.ok) break;
        const batch = await res.json();
        if (!Array.isArray(batch) || batch.length === 0) break;
        allReleases.push(...batch);
        if (batch.length < 100) break;
      }
      if (allReleases.length === 0) return;

      let total = 0;
      let msi = 0;
      let zip = 0;
      for (const rel of allReleases) {
        if (!rel || rel.draft || !Array.isArray(rel.assets)) continue;
        for (const a of rel.assets) {
          const name = (a.name || "").toLowerCase();
          const cnt = Number(a.download_count || 0);
          if (name.endsWith(".txt")) continue;
          if (name.endsWith(".msi") || name.endsWith(".exe")) {
            msi += cnt;
            total += cnt;
          } else if (name.endsWith(".zip")) {
            zip += cnt;
            total += cnt;
          }
        }
      }

      const latestRel = allReleases.find((r) => r && !r.draft && !r.prerelease) || allReleases[0];
      const body = String((latestRel && latestRel.body) || "");
      const msiMatch = body.match(/BountyMaster-Setup\.msi[\s\S]*?(https:\/\/www\.virustotal\.com\/gui\/file\/[0-9a-f]{64})/i);
      const zipMatch = body.match(/BountyMaster-Addon\.zip[\s\S]*?(https:\/\/www\.virustotal\.com\/gui\/file\/[0-9a-f]{64})/i);
      dlStatsCache = {
        total,
        msi,
        zip,
        latest: (latestRel && latestRel.tag_name) || "v1.5.22",
        msiVt: msiMatch ? msiMatch[1] : null,
        zipVt: zipMatch ? zipMatch[1] : null,
      };
      try {
        localStorage.setItem(CACHE_KEY, JSON.stringify({ ts: Date.now(), data: dlStatsCache }));
      } catch (_) {}
      renderDownloadStats();
    } catch (_) {}
  }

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
    renderNotesTab();
    renderTooltipPreview();
    renderCompletedTab();
    renderDownloadStats();
    runScenario(currentScenario, false);
  }

  if (trBtn) trBtn.addEventListener("click", () => { SFX.click(); applyLang("tr"); });
  if (enBtn) enBtn.addEventListener("click", () => { SFX.click(); applyLang("en"); });

  applyLang(currentLang);
  loadDownloadStats();
})();

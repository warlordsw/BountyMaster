-- Bounty Master - Bilingual Localization Engine (Default: English, Optional: Turkish)
local ADDON, BM = ...

local LOCALES = {
    en = {
        -- Header & Nav
        BRAND_SUB            = "GLOBAL NETWORK  •  GUILDLESS",
        BTN_POST_BOUNTY      = "+ Post Bounty",
        BTN_BANNED           = "BANNED",
        BTN_SYNC_NOW         = "Sync Now",
        BTN_SYNCING          = "Syncing...",
        BTN_PREVIEW_DEMO     = "Preview Demo",
        BTN_EXIT_DEMO        = "Exit Demo Mode",
        MY_PROFILE_HINT      = "My Profile & Reputation >",
        NAV_GLOBAL           = "Global Board",
        NAV_GLOBAL_SUB       = "All active bounties",
        NAV_LB               = "* Leaderboard",
        NAV_LB_SUB           = "Global Rep rankings",
        NAV_ZONE             = "Current Zone",
        NAV_ZONE_SUB         = "Local filter",
        NAV_MINE             = "My Contracts",
        NAV_MINE_SUB         = "Posted & backed",
        NAV_HISTORY          = "History",
        NAV_HISTORY_SUB      = "Claimed & closed",
        NAV_SETTINGS         = "Settings",
        NAV_SETTINGS_SUB     = "Sync & alerts",

        -- Live Sync Rail Card
        LIVE_OFFLINE         = "|cFFFF7777[OFF] Live Sync|r",
        LIVE_OFFLINE_SUB     = "See limits & 15s setup >",
        LIVE_CONNECTED       = "|cFF38B27A[ON] Live Sync|r",
        LIVE_CONNECTED_SUB   = "Cross-Faction & Alerts ON",

        -- Toolbar & Filters
        SEARCH_PH            = "Search target, poster, zone, note...",
        SORT_GOLD            = "Gold",
        SORT_NEWEST          = "Newest",
        SORT_SPOTTED         = "Spotted",
        SIDE_ALL             = "All",
        SIDE_ENEMY           = "Enemy",
        SIDE_FRIENDLY        = "Same Faction",

        -- Card labels
        BOUNTY_REWARD        = "BOUNTY REWARD",
        TAG_ENEMY            = "ENEMY",
        TAG_SAME_FACTION     = "SAME FACTION",
        BTN_WHISPER          = "Whisper",
        BTN_POT              = "+ Pot",
        BTN_SIM_KILL         = "Sim Kill!",
        BTN_PAY_NOW          = "Pay Now",
        BTN_WITHDRAW         = "Withdraw",

        -- Empty states
        EMPTY_GLOBAL_T       = "Global Bounty Board is Empty",
        EMPTY_GLOBAL_D       = "Post a bounty on any enemy player — no guild needed. Bounties sync silently across #BountyMaster and nearby users.",
        EMPTY_ZONE_T         = "No Active Bounties in %s",
        EMPTY_ZONE_D         = "Switch to Global Board to see contracts across all zones, or post a new bounty right here.",
        EMPTY_MINE_T         = "No Personal Contracts Yet",
        EMPTY_MINE_D         = "Bounties you post, boost with gold, or claim will appear here.",
        EMPTY_HIST_T         = "No Matching Contracts Found",
        EMPTY_HIST_D         = "Try clearing filters, clicking Sync Now, or issuing a new bounty.",
        EMPTY_LB_T           = "Global Reputation Leaderboard",
        EMPTY_LB_D           = "Complete bounties (+10 Rep), 2x Honor/Cross-Faction bounties (+20 Rep), or pay completed bounties (+15 Trust Rep) to climb!",
        BTN_POST_FIRST       = "+ Post First Bounty",

        -- Profile Pane
        TILE_KILLS           = "BOUNTIES COMPLETED",
        TILE_GOLD            = "GOLD EARNED",
        TILE_PAYOUTS         = "VERIFIED PAYOUTS (TRUST)",
        TILE_ISSUED          = "CONTRACTS ISSUED & OWED",
        RULES_HEAD           = "HOW REPUTATION & TRUST SCORE WORKS",
        RULES_BODY           = "|cFF38B27A+10 Rep|r Gold Bounty Kill   •   |cFFF2CE74+20 Rep (2x)|r Honor / Cross-Faction Kill   •   |cFF38B27A+15 Rep|r Verified Bounty Payout\n|cFFE5484D-50 Rep + Lock|r 1st Unpaid Bounty (>3 days)   •   |cFFE5484DPERMANENT BAN|r 2nd Unpaid Offense",
        BTN_OPEN_LB          = "Open Global Leaderboard",
        BTN_BROADCAST_REP    = "Broadcast My Reputation",
        NOTE_KILLS           = "Includes %d Honor (2x Rep) kills",
        NOTE_GOLD            = "Total bounty rewards claimed",
        NOTE_PAYOUTS         = "+%d Trust Rep earned from reliable payouts",
        NOTE_OWED            = "|cFFE5484D%d unpaid payout(s) awaiting at Mailbox!|r",
        NOTE_NO_OWED         = "No unpaid payouts owed",
        STANDING_CLEAN       = "Clean Standing (0/2 Strikes)",
        STANDING_STRIKE1     = "WARNING: STRIKE 1/2",
        STANDING_BANNED      = "PERMANENTLY BANNED (2/2)",

        -- Settings Pane
        SETTINGS_TITLE       = "BOUNTY MASTER SETTINGS",
        SETTINGS_SUB         = "Dedicated #BountyMaster global channel + silent peer mesh — never posts in General (/1) or Trade (/2).",
        LANG_LABEL           = "Language:",
        OPT_AUTOJOIN_L       = "Auto-join global #BountyMaster channel on login",
        OPT_AUTOJOIN_D       = "Joins /join BountyMaster after login (never shifts /1 General or /2 Trade)",
        OPT_ANNOUNCE_L       = "Announce bounties in #BountyMaster channel",
        OPT_ANNOUNCE_D       = "Sends clean bounty updates ONLY to #BountyMaster so everyone in the channel gets them live",
        OPT_SHOWCHAT_L       = "Show #BountyMaster announcements in chat window",
        OPT_SHOWCHAT_D       = "Turn OFF to hide #BountyMaster chat lines while the board still receives every bounty",
        OPT_AUTOSYNC_L       = "Auto-sync global bounties via silent mesh",
        OPT_AUTOSYNC_D       = "Silently syncs backlog via YELL, group, and guild on login/zone change",
        OPT_CHATTAB_L        = "Create dedicated BountyMaster chat tab (bottom-left)",
        OPT_CHATTAB_D        = "Keeps #BountyMaster announcements cleanly separated from your General chat window",
        OPT_ALERTNEW_L       = "Alert banner when a fresh global bounty arrives",
        OPT_ALERTNEW_D       = "Shows a non-intrusive top-screen banner for newly posted bounties",
        OPT_ALERTNEAR_L      = "Proximity alert when a wanted target is nearby",
        OPT_ALERTNEAR_D      = "Fires an alert banner & audio cue when their nameplate or target appears",
        OPT_ALERTGRP_L       = "Warn if a marked same-faction player joins my party/raid",
        OPT_ALERTGRP_D       = "Immediately alerts you when a marked player enters your group",
        OPT_PLATES_L         = "Nameplate badges, Map Pins & Tooltips",
        OPT_PLATES_D         = "Shows bounty badges above wanted enemy nameplates, world map pins, and tooltips",
        OPT_SOUND_L          = "Audio cues on alerts & claims",
        OPT_SOUND_D          = "Plays crisp WoW sound effects for alerts and completed contracts",
        BTN_TEST_ALERT       = "Test Alert Banner",
        BTN_TEST_FX          = "Test Kill Animation!",
        BTN_TEST_WANTED      = "Test 'Wanted' Alert",

        -- Companion Modal
        COMP_TITLE           = "BOUNTY MASTER  •  |cFFEFE8DALIVE SYNC COMPANION|r",
        COMP_SUB             = "100% OPEN SOURCE ON GITHUB  •  FREE FOREVER  •  ZERO MEMORY READING",
        COMP_STATUS_ON       = "|cFF38B27A[ONLINE] LIVE SYNC CONNECTED|r  (v%s)  •  Offline Board, Cross-Faction 2x Rep & Wanted Alerts ACTIVE!",
        COMP_STATUS_OFF      = "|cFFFF6666[OFFLINE] ADDON-ONLY MODE|r  —  Live Sync Companion is not connected yet. See limitations & free 15s setup below.",
        COMP_LEFT_HDR        = "WITHOUT COMPANION (ADDON-ONLY LIMITS)",
        COMP_LIM_1           = "|cFFFF6666×|r  |cFFEFE8DAOnline-Only Sync:|r Bounties only sync while same-faction addon users are online in #BountyMaster or nearby.",
        COMP_LIM_2           = "|cFFFF6666×|r  |cFFEFE8DANo Offline Persistence:|r If everyone logs off, new remote contracts cannot arrive until someone returns.",
        COMP_LIM_3           = "|cFFFF6666×|r  |cFFEFE8DANo 'Bounty On You' Alert:|r Blizzard blocks enemy faction messages, so you won't know when a bounty is placed on your head.",
        COMP_LIM_4           = "|cFFFF6666×|r  |cFFEFE8DANo Cross-Faction Betrayal:|r Placing a bounty on a same-faction player for enemy hunters (2x Rep) stays locked.",
        COMP_RIGHT_HDR       = "WITH LIVE SYNC COMPANION (UNLOCKS ALL)",
        COMP_PERK_1          = "|cFF38B27A+|r  |cFFF2CE7424/7 Global Board:|r Every bounty stays live even if posters are offline or across the world.",
        COMP_PERK_2          = "|cFF38B27A+|r  |cFFF2CE74Instant 'WANTED' Overlay:|r Immediate on-screen alert the moment a bounty is placed on your head — with poster & gold!",
        COMP_PERK_3          = "|cFF38B27A+|r  |cFFF2CE74Cross-Faction 2x Rep Contracts:|r Mark a same-faction player and let enemy-faction hunters collect +20 Rep!",
        COMP_PERK_4          = "|cFF38B27A+|r  |cFFF2CE74Zero Extra Windows:|r Auto-finds WoW, runs silently in system tray, 100% open-source SavedVariables sync.",
        COMP_DL_TITLE        = "OFFICIAL OPEN-SOURCE SITE & DOWNLOAD (15-SECOND SETUP)",
        COMP_DL_HINT         = "WoW addons cannot open browsers directly for security. Click 'Select Link', press Ctrl+C, and open it in your browser — full source code is public on GitHub.",
        COMP_BTN_COPY        = "Select Link (Ctrl+C)",
        COMP_BTN_PRESS       = "Now Press Ctrl+C!",
        COMP_BTN_COPIED      = "Link Copied!",
        COMP_COPIED          = "|cFFF2CE74Link selected! Now press Ctrl+C to copy it.|r",
        COMP_COPIED_DONE     = "|cFF38B27ALink copied! Paste (Ctrl+V) in your browser, start Companion, then click 'Reload UI & Connect' below.|r",
        COMP_SRC_LINE        = "Already running the Companion app? Click |cFF38B27AReload UI & Connect|r below to link instantly!",
        COMP_DONT_SHOW       = "Don't show automatically on login",
        COMP_BTN_RELOAD      = "Reload UI & Connect",
        COMP_BTN_SKIP        = "Continue Addon-Only",
        COMP_BTN_CLOSE       = "Close",

        -- Post Modal
        POST_TITLE           = "ISSUE GLOBAL BOUNTY",
        POST_WAIT_NAME       = "|cFF9A92A6Target an enemy player in-game...|r",
        POST_WAIT_INFO       = "Auto-fills Name, Class, Level & GUID",
        POST_WAIT_GUID       = "|cFF9A92A6No manual typing — verified enemy targets only|r",
        POST_BTN_READ        = "Read Target",
        POST_RECENT_HDR      = "RECENT VERIFIED PLAYERS NEARBY (CLICK TO SELECT)",
        POST_REWARD_HDR      = "BOUNTY REWARD (PAID VIA 1-CLICK MAILBOX OR TRADE)",
        POST_NOTE_HDR        = "REASON / INTEL NOTE",
        POST_SUBMIT          = "POST BOUNTY",
        POST_SUBMIT_MARK     = "POST MARK (2x REP)",

        -- Payout Panel
        PAY_TITLE            = "BOUNTY FULFILLED — PAYOUT DUE!",
        PAY_SUB              = "Your target was slain! Complete payout in 1 click.",
        PAY_CALLOUT          = "Pay promptly to earn a |cFF38B27AVerified Payer|r badge. Unpaid bounties lock new posts after 3 days.",
        PAY_FOOTER           = "Click Fill Mail -> Press Blizzard's Send button -> Marked PAID automatically!",
        PAY_BTN_FILL         = "Fill Mail",
        PAY_BTN_PAID         = "Mark Paid",

        -- Alerts
        ALERT_WANTED_K       = "WANTED! BOUNTY PLACED ON YOUR HEAD!",
        ALERT_WANTED_T       = "|cFFFF4444HUNTED BY %s|r",
        ALERT_WANTED_S       = "Posted by %s%s",
        ALERT_WANTED_RW      = "|cFFFF3333WANTED!|r |cFFF2CE74%s|r placed a |cFFFFD166%s|r bounty on your head!",
        ALERT_SLAIN_K        = "YOU WERE SLAIN IN WORLD PVP!",
        ALERT_SLAIN_S        = "Click Post Bounty to place a GUID-verified contract on your killer",
        ALERT_NEAR_K         = "WANTED TARGET NEARBY!",
        ALERT_CLAIM_MINE_K   = "YOUR BOUNTY WAS FULFILLED — PAY AT MAILBOX!",
        ALERT_CLAIM_YOU_K    = "CONTRACT FULFILLED BY YOU!",
        ALERT_CLAIM_GLOB_K   = "GLOBAL BOUNTY CLAIMED",

        -- Minimap Tooltip
        TIP_ACTIVE           = "Global Active Bounties:",
        TIP_IN_ZONE          = "In %s:",
        TIP_PEERS            = "Silent Mesh Peers:",
        TIP_LEFT             = "|cFFF2CE74Left-Click:|r Open Global Bounty Board",
        TIP_RIGHT            = "|cFFF2CE74Right-Click:|r Post Bounty",
        TIP_DRAG             = "|cFF9A92A6Drag:|r Move icon around minimap",

        -- Mandatory Corpse Proof Photo
        PROOF_TITLE          = "BOUNTY SLAIN — PROOF PHOTO REQUIRED!",
        PROOF_CLICK_CORPSE   = "Click |cFFF2CE74%s|r's corpse so their Name & Target Frame show!",
        PROOF_NEED_DEAD      = "|cFFF2CE74%s|r must be dead & targeted to snap kill proof!",
        PROOF_READY          = "|cFF38B27A[OK] Corpse targeted!|r Click below to auto-snap kill proof.",
        PROOF_BTN_SNAP       = "SNAP PROOF PHOTO",
        PROOF_BTN_LOCKED     = "Target Corpse First",
        PROOF_CAPTURED       = "|cFF38B27AProof photo captured!|r Bounty on %s is now fulfilled and sent to the poster!",
        PROOF_DEMO_DONE      = "|cFF38B27ADemo proof screenshot saved!|r Check _forever_\\Screenshots (or Companion Trophy Viewer).",
        PROOF_EXPIRED        = "|cFFE5484DProof photo window expired|r for %s — bounty was not claimed.",
    },

    tr = {
        -- Header & Nav
        BRAND_SUB            = "GLOBAL AĞ  •  GUILD GEREKMEZ",
        BTN_POST_BOUNTY      = "+ Bounty Koy",
        BTN_BANNED           = "BANLANDI",
        BTN_SYNC_NOW         = "Eşitle",
        BTN_SYNCING          = "Eşitleniyor...",
        BTN_PREVIEW_DEMO     = "Demo Önizleme",
        BTN_EXIT_DEMO        = "Demo'dan Çık",
        MY_PROFILE_HINT      = "Profilim & İtibarım >",
        NAV_GLOBAL           = "Global Tahta",
        NAV_GLOBAL_SUB       = "Tüm aktif bountyler",
        NAV_LB               = "* Sıralama",
        NAV_LB_SUB           = "Global İtibar tablosu",
        NAV_ZONE             = "Bu Bölge",
        NAV_ZONE_SUB         = "Bölgesel filtre",
        NAV_MINE             = "Kontratlarım",
        NAV_MINE_SUB         = "Koyduklarım & destek",
        NAV_HISTORY          = "Geçmiş",
        NAV_HISTORY_SUB      = "Tamamlanan & kapalı",
        NAV_SETTINGS         = "Ayarlar",
        NAV_SETTINGS_SUB     = "Senkron & uyarılar",

        -- Live Sync Rail Card
        LIVE_OFFLINE         = "|cFFFF7777[KAPALI] Canlı Sync|r",
        LIVE_OFFLINE_SUB     = "Kısıtlamalar & 15sn kur >",
        LIVE_CONNECTED       = "|cFF38B27A[AÇIK] Canlı Sync|r",
        LIVE_CONNECTED_SUB   = "Cross-Faction & Uyarı AÇIK",

        -- Toolbar & Filters
        SEARCH_PH            = "Hedef, ilan sahibi, bölge veya not ara...",
        SORT_GOLD            = "Gold",
        SORT_NEWEST          = "En Yeni",
        SORT_SPOTTED         = "Görülen",
        SIDE_ALL             = "Tümü",
        SIDE_ENEMY           = "Düşman",
        SIDE_FRIENDLY        = "Aynı Faction",

        -- Card labels
        BOUNTY_REWARD        = "BOUNTY ÖDÜLÜ",
        TAG_ENEMY            = "DÜŞMAN",
        TAG_SAME_FACTION     = "AYNI FACTION",
        BTN_WHISPER          = "Fısılda",
        BTN_POT              = "+ Ödül",
        BTN_SIM_KILL         = "Avı Dene!",
        BTN_PAY_NOW          = "Şimdi Öde",
        BTN_WITHDRAW         = "Geri Çek",

        -- Empty states
        EMPTY_GLOBAL_T       = "Global Bounty Tahtası Boş",
        EMPTY_GLOBAL_D       = "Herhangi bir düşman oyuncuya bounty koy — guild gerekmez. İlanlar #BountyMaster ve yakındaki kullanıcılarla otomatik paylaşılır.",
        EMPTY_ZONE_T         = "%s Bölgesinde Aktif Bounty Yok",
        EMPTY_ZONE_D         = "Tüm dünyadaki ilanları görmek için Global Tahta'ya geç veya hemen yeni bir bounty koy.",
        EMPTY_MINE_T         = "Henüz Kişisel Kontratın Yok",
        EMPTY_MINE_D         = "Koyduğun, gold eklediğin veya tamamladığın bountyler burada görünür.",
        EMPTY_HIST_T         = "Eşleşen Kontrat Bulunamadı",
        EMPTY_HIST_D         = "Filtreleri temizle, Eşitle'ye bas veya yeni bir bounty oluştur.",
        EMPTY_LB_T           = "Global İtibar Sıralaması",
        EMPTY_LB_D           = "Bounty tamamla (+10 Rep), 2x Honor/Cross-Faction avla (+20 Rep) veya ödemeni zamanında yap (+15 Güven Rep) ve sıralamada yüksel!",
        BTN_POST_FIRST       = "+ İlk Bounty'yi Koy",

        -- Profile Pane
        TILE_KILLS           = "TAMAMLANAN AVLAR",
        TILE_GOLD            = "KAZANILAN GOLD",
        TILE_PAYOUTS         = "ONAYLI ÖDEMELER (GÜVEN)",
        TILE_ISSUED          = "AÇILAN & BEKLEYEN ÖDEME",
        RULES_HEAD           = "İTİBAR (REPUTATION) & GÜVEN PUANI NASIL ÇALIŞIR?",
        RULES_BODY           = "|cFF38B27A+10 Rep|r Gold Bounty Avı   •   |cFFF2CE74+20 Rep (2x)|r Honor / Cross-Faction Avı   •   |cFF38B27A+15 Rep|r Onaylı Ödeme\n|cFFE5484D-50 Rep + Kilit|r 1. Ödenmeyen Bounty (>3 gün)   •   |cFFE5484DKALICI BAN|r 2. Ödeme İhlali",
        BTN_OPEN_LB          = "Global Sıralamayı Aç",
        BTN_BROADCAST_REP    = "İtibarımı Ağa Yayınla",
        NOTE_KILLS           = "%d adet Honor (2x Rep) avı dahil",
        NOTE_GOLD            = "Toplam kazanılan bounty ödülü",
        NOTE_PAYOUTS         = "Güvenilir ödemelerden +%d Güven Rep",
        NOTE_OWED            = "|cFFE5484DMailbox'ta bekleyen %d ödeme var!|r",
        NOTE_NO_OWED         = "Bekleyen borç / ödeme yok",
        STANDING_CLEAN       = "Temiz Sicil (0/2 İhlal)",
        STANDING_STRIKE1     = "UYARI: İHLAL 1/2",
        STANDING_BANNED      = "KALICI BANLI (2/2)",

        -- Settings Pane
        SETTINGS_TITLE       = "BOUNTY MASTER AYARLARI",
        SETTINGS_SUB         = "Özel #BountyMaster global kanalı + sessiz peer ağı — General (/1) veya Trade (/2) kanalına asla yazmaz.",
        LANG_LABEL           = "Dil / Language:",
        OPT_AUTOJOIN_L       = "Girişte global #BountyMaster kanalına otomatik katıl",
        OPT_AUTOJOIN_D       = "Girişten sonra /join BountyMaster yapar (/1 General veya /2 Trade sırasını bozmaz)",
        OPT_ANNOUNCE_L       = "Bountyleri #BountyMaster kanalında duyur",
        OPT_ANNOUNCE_D       = "İlan güncellemelerini YALNIZCA #BountyMaster kanalına gönderir",
        OPT_SHOWCHAT_L       = "#BountyMaster duyurularını sohbet penceresinde göster",
        OPT_SHOWCHAT_D       = "Kapatsan bile tahta tüm bountyleri arka planda almaya devam eder",
        OPT_AUTOSYNC_L       = "Global bountyleri sessiz ağ ile otomatik eşitle",
        OPT_AUTOSYNC_D       = "Giriş ve bölge değişiminde YELL, grup ve guild üzerinden sessizce senkronize olur",
        OPT_CHATTAB_L        = "Sol altta özel BountyMaster sohbet sekmesi oluştur",
        OPT_CHATTAB_D        = "#BountyMaster bildirimlerini General sohbetinden ayrı tutar",
        OPT_ALERTNEW_L       = "Yeni bir global bounty geldiğinde uyarı bandı göster",
        OPT_ALERTNEW_D       = "Ekranın üstünde yeni kontratlar için şık bildirim gösterir",
        OPT_ALERTNEAR_L      = "Aranan hedef yaklaştığında yakınlık uyarısı ver",
        OPT_ALERTNEAR_D      = "Hedefin nameplate'i veya kendisi göründüğünde sesli uyarı verir",
        OPT_ALERTGRP_L       = "İşaretli aynı-faction oyuncu grubuma girerse uyar",
        OPT_ALERTGRP_D       = "İşaretli bir oyuncu parti/raid'e katıldığında anında uyarır",
        OPT_PLATES_L         = "Nameplate rozetleri, Harita Pinleri & İpuçları",
        OPT_PLATES_D         = "Aranan hedeflerin üzerinde rozet, haritada son konum pini ve tooltip bilgisi gösterir",
        OPT_SOUND_L          = "Uyarı ve av tamamlandığında ses efektleri",
        OPT_SOUND_D          = "Bildirim ve tamamlanan kontratlarda WoW ses efektleri çalar",
        BTN_TEST_ALERT       = "Uyarıyı Test Et",
        BTN_TEST_FX          = "Av Animasyonunu Dene!",
        BTN_TEST_WANTED      = "'Wanted' Uyarısı Dene",

        -- Companion Modal
        COMP_TITLE           = "BOUNTY MASTER  •  |cFFEFE8DACANLI SYNC COMPANION|r",
        COMP_SUB             = "GITHUB'DA %100 AÇIK KAYNAK  •  SONSUZA DEK ÜCRETSİZ  •  BELLEK OKUMA YOK",
        COMP_STATUS_ON       = "|cFF38B27A[BAĞLI] CANLI SYNC AKTİF|r  (v%s)  •  Offline Tahta, Cross-Faction 2x Rep ve Wanted Uyarıları AÇIK!",
        COMP_STATUS_OFF      = "|cFFFF6666[KAPALI] SADECE ADDON MODU|r  —  Canlı Sync henüz bağlı değil. Kısıtlamaları ve ücretsiz 15sn kurulumu aşağıda gör.",
        COMP_LEFT_HDR        = "COMPANION OLMADAN (SADECE ADDON KISITLAMALARI)",
        COMP_LIM_1           = "|cFFFF6666×|r  |cFFEFE8DASadece Online Eşleşme:|r Bountyler yalnızca aynı anda oyunda olan kendi faction kullanıcılarıyla paylaşılır.",
        COMP_LIM_2           = "|cFFFF6666×|r  |cFFEFE8DAOffline Kalıcılık Yok:|r Herkes oyundan çıkarsa uzak kontratlar biri dönene kadar güncellenmez.",
        COMP_LIM_3           = "|cFFFF6666×|r  |cFFEFE8DA'Üzerine Bounty Konuldu!' Uyarısı Yok:|r Blizzard karşı faction mesajlarını engellediği için başına ödül konduğunda bilemezsin.",
        COMP_LIM_4           = "|cFFFF6666×|r  |cFFEFE8DAKarşı Faction İhanet Kontratı Kapalı:|r Kendi faction'ından birini karşı faction'a (2x Rep) avlatma özelliği kapalı kalır.",
        COMP_RIGHT_HDR       = "CANLI SYNC COMPANION İLE (TÜM ÖZELLİKLER AÇILIR)",
        COMP_PERK_1          = "|cFF38B27A+|r  |cFFF2CE747/24 Kalıcı Global Tahta:|r İlan sahipleri offline veya başka kıtada olsa bile tüm bountyler anında görünür.",
        COMP_PERK_2          = "|cFF38B27A+|r  |cFFF2CE74Anlık 'WANTED' Ekran Uyarısı:|r Biri başına bounty koyduğu saniye kim koydu ve kaç gold ekranda belirir!",
        COMP_PERK_3          = "|cFF38B27A+|r  |cFFF2CE74Cross-Faction 2x Rep Kontratları:|r Kendi faction'ından birini işaretle, karşı faction avcıları indirip +20 Rep alsın!",
        COMP_PERK_4          = "|cFF38B27A+|r  |cFFF2CE74Ekstra Pencere Yok:|r WoW'u otomatik bulur, saatin yanında sessiz çalışır, %100 açık kaynak SavedVariables.",
        COMP_DL_TITLE        = "RESMİ AÇIK KAYNAK SİTESİ & İNDİRME (15 SANİYELİK KURULUM)",
        COMP_DL_HINT         = "WoW eklentileri güvenlik gereği tarayıcı açamaz. 'Linki Seç'e bas, Ctrl+C ile kopyala ve tarayıcına yapıştır — tüm kaynak kod GitHub'da açık.",
        COMP_BTN_COPY        = "Linki Seç (Ctrl+C)",
        COMP_BTN_PRESS       = "Şimdi Ctrl+C Bas!",
        COMP_BTN_COPIED      = "Link Kopyalandı!",
        COMP_COPIED          = "|cFFF2CE74Link seçildi! Kopyalamak için şimdi Ctrl+C'ye bas.|r",
        COMP_COPIED_DONE     = "|cFF38B27ALink kopyalandı! Tarayıcıya yapıştır, Companion'ı çalıştır, sonra aşağıdan 'Reload UI & Bağlan'a bas.|r",
        COMP_SRC_LINE        = "Companion (.exe) uygulamasını çalıştırdıysan hemen bağlanmak için |cFF38B27AReload UI & Bağlan|r tuşuna bas!",
        COMP_DONT_SHOW       = "Girişte otomatik gösterme",
        COMP_BTN_RELOAD      = "Reload UI & Bağlan",
        COMP_BTN_SKIP        = "Sadece Addon ile Devam",
        COMP_BTN_CLOSE       = "Kapat",

        -- Post Modal
        POST_TITLE           = "GLOBAL BOUNTY OLUŞTUR",
        POST_WAIT_NAME       = "|cFF9A92A6Oyunda bir düşman oyuncuyu seç...|r",
        POST_WAIT_INFO       = "İsim, Sınıf, Seviye ve GUID otomatik dolar",
        POST_WAIT_GUID       = "|cFF9A92A6Manuel yazı yok — sadece doğrulanmış gerçek hedefler|r",
        POST_BTN_READ        = "Hedefi Oku",
        POST_RECENT_HDR      = "YAKINDA GÖRÜLEN DOĞRULANMIŞ OYUNCULAR (SEÇMEK İÇİN TIKLA)",
        POST_REWARD_HDR      = "BOUNTY ÖDÜLÜ (TEK TIKLA MAILBOX VEYA TRADE İLE ÖDENİR)",
        POST_NOTE_HDR        = "SEBEP / İSTİHBARAT NOTU",
        POST_SUBMIT          = "BOUNTY KOY",
        POST_SUBMIT_MARK     = "İŞARET KOY (2x REP)",

        -- Payout Panel
        PAY_TITLE            = "BOUNTY TAMAMLANDI — ÖDEME BEKLİYOR!",
        PAY_SUB              = "Hedefin indirildi! Tek tıkla ödemeyi tamamla.",
        PAY_CALLOUT          = "Zamanında ödeyerek |cFF38B27AOnaylı Ödeyici|r rozeti kazan. 3 günü aşan ödenmemiş bounty ilanları kilitler.",
        PAY_FOOTER           = "Maili Doldur -> Blizzard Gönder tuşuna bas -> Otomatik ÖDENDİ işaretlenir!",
        PAY_BTN_FILL         = "Maili Doldur",
        PAY_BTN_PAID         = "Ödendi İşaretle",

        -- Alerts
        ALERT_WANTED_K       = "ARANANLAR! ÜZERİNE BOUNTY KONULDU!",
        ALERT_WANTED_T       = "|cFFFF4444%s SENİN PEŞİNDE|r",
        ALERT_WANTED_S       = "İlan sahibi: %s%s",
        ALERT_WANTED_RW      = "|cFFFF3333ARANANLAR!|r |cFFF2CE74%s|r senin başına |cFFFFD166%s|r ödül koydu!",
        ALERT_SLAIN_K        = "WORLD PVP'DE ÖLDÜRÜLDÜN!",
        ALERT_SLAIN_S        = "Katiline GUID doğrulamalı intikam bountysi koymak için tıkla",
        ALERT_NEAR_K         = "ARANAN HEDEF YAKININDA!",
        ALERT_CLAIM_MINE_K   = "BOUNTYN TAMAMLANDI — MAILBOX'TAN ÖDE!",
        ALERT_CLAIM_YOU_K    = "KONTRATI SEN TAMAMLADIN!",
        ALERT_CLAIM_GLOB_K   = "GLOBAL BOUNTY TAMAMLANDI",

        -- Minimap Tooltip
        TIP_ACTIVE           = "Global Aktif Bountyler:",
        TIP_IN_ZONE          = "%s Bölgesinde:",
        TIP_PEERS            = "Sessiz Ağ Kullanıcıları:",
        TIP_LEFT             = "|cFFF2CE74Sol Tık:|r Global Bounty Tahtasını Aç",
        TIP_RIGHT            = "|cFFF2CE74Sağ Tık:|r Yeni Bounty Koy",
        TIP_DRAG             = "|cFF9A92A6Sürükle:|r Minimap ikonunu taşı",

        -- Mandatory Corpse Proof Photo
        PROOF_TITLE          = "HEDEF İNDİRİLDİ — KANIT FOTO ZORUNLU!",
        PROOF_CLICK_CORPSE   = "İsmi ve Target görünmesi için |cFFF2CE74%s|r cesedine tıkla!",
        PROOF_NEED_DEAD      = "Kanıt foto için |cFFF2CE74%s|r ölü ve seçili olmalıdır!",
        PROOF_READY          = "|cFF38B27A[HAZIR] Ceset seçildi!|r Aşağıya bas, otomatik kanıt çekilsin.",
        PROOF_BTN_SNAP       = "KANIT FOTO ÇEK",
        PROOF_BTN_LOCKED     = "Önce Cesede Tıkla",
        PROOF_CAPTURED       = "|cFF38B27AKanıt fotoğrafı alındı!|r %s bountysi tamamlandı ve ilan sahibine iletildi!",
        PROOF_DEMO_DONE      = "|cFF38B27ADemo kanıt fotoğrafı kaydedildi!|r Companion penceresi veya Screenshots klasöründen görebilirsin.",
        PROOF_EXPIRED        = "|cFFE5484DKanıt foto süresi doldu|r (%s) — bounty tamamlanmadı.",
    },
}

function BM.GetLang()
    return (BM.db and BM.db.lang == "tr") and "tr" or "en"
end

function BM.SetLang(lang)
    local norm = (tostring(lang or ""):lower() == "tr") and "tr" or "en"
    if BM.db then BM.db.lang = norm end
    BM.Fire("LANG_CHANGED", norm)
    return norm
end

function BM.ToggleLang()
    return BM.SetLang(BM.GetLang() == "tr" and "en" or "tr")
end

function BM.L(key, ...)
    local lang = BM.GetLang()
    local tbl = LOCALES[lang] or LOCALES.en
    local str = tbl[key] or LOCALES.en[key] or key
    if select("#", ...) > 0 then
        local ok, formatted = pcall(string.format, str, ...)
        if ok then return formatted end
    end
    return str
end

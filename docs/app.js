(function () {
  const simBtn = document.getElementById("simKillBtn");
  const card = document.getElementById("demoCard");
  const banner = document.getElementById("fulfilledBanner");

  let slain = false;
  if (simBtn && card && banner) {
    simBtn.addEventListener("click", () => {
      slain = !slain;
      card.classList.toggle("slain", slain);
      banner.classList.toggle("show", slain);
      const isTr = currentLang === "tr";
      simBtn.textContent = slain
        ? (isTr ? "Önizlemeyi Sıfırla" : "Reset Preview")
        : (isTr ? "Öldürmeyi Simüle Et!" : "Simulate Kill!");
    });
  }

  const TR = {
    nav_compare: "Addon vs Canlı Sync",
    nav_download: "İndir",
    nav_features: "Özellikler",
    nav_security: "Açık Kaynak & Güvenlik",
    nav_install: "Kurulum",
    nav_cta: "Ücretsiz İndir",
    hero_pill: "WoW: Forever 1.60.1 • %100 Ücretsiz & Açık Kaynak",
    hero_h1_a: "İstediğini Avla.",
    hero_h1_b: "Ödülü Kap. Efsane Ol.",
    hero_lead:
      "WoW: Forever için guild gerektirmeyen global World PvP ödül tahtası. GUID doğrulamalı kontratlar aç, tek tıkla Mailbox ödemelerini yönet, Global Reputation Leaderboard'da yüksel ve Canlı Sync ile Karşı Faction ihanet kontratlarını aç!",
    hero_btn_dl: "Addon & Canlı Sync İndir",
    hero_btn_gh: "GitHub Kaynak Kodunu İncele",
    trust_1: "Guild Gerektirmez",
    trust_2: "GUID Anti-Cheat & 2-Strike Ban",
    trust_3: "Bellek Okuma Yok (ToS Uyumlu)",
    stage_title: "CANLI KONTRAT ÖNİZLEMESİ",
    stage_badge: "GUID DOĞRULAMALI",
    stage_fulfilled:
      "KONTRAT TAMAMLANDI! Avcı Player-GUID ile doğrulandı • İlan sahibine Mailbox uyarısı gitti (+15 Trust Rep).",
    stage_hint: "Oyun içi öldürme efektini denemek için tıkla:",
    stage_btn: "Öldürmeyi Simüle Et!",
    cmp_title: "Sadece Addon vs. Canlı Sync Companion",
    cmp_sub:
      "Bounty Master tek başına saf bir WoW addon'u olarak hemen çalışır. Blizzard karşı faction iletişimini ve offline addon kanallarını kısıtladığı için, açık kaynaklı minik Companion uygulaması tüm global özellikleri açar.",
    cmp_left_h: "Sadece Addon Modu",
    cmp_left_tag: "KISITLAMALAR",
    cmp_left_sub: "Harici program gerekmez — sadece WoW içi #BountyMaster kanalı ve yakın peer ağıyla çalışır.",
    cl_1_t: "Global #BountyMaster Tahtası, Mailbox Ödeme & Leaderboard",
    cl_1_d: "Kendi faction'ındaki online kullanıcılarla anında çalışır.",
    cl_2_t: "Sadece Online Eşleşme",
    cl_2_d: "İlanlar yalnızca aynı anda oyunda olan kendi faction kullanıcıları arasında paylaşılır.",
    cl_3_t: "\"Üzerine Bounty Konuldu!\" Uyarısı Yok",
    cl_3_d: "Blizzard Alliance ↔ Horde mesajlarını engellediği için karşı faction başına ödül koyduğunda anlık bildirim alamazsın.",
    cl_4_t: "Karşı Faction İhanet Kontratları Kapalı",
    cl_4_d: "Kendi faction'ından birine bounty koyup karşı faction avcılarına 2× Reputation karşılığında avlatamazsın.",
    cmp_right_h: "Canlı Sync Companion ile",
    cmp_right_tag: "TAM DENEYİM",
    cmp_right_sub: "Sistem tepsisinde sessiz çalışan açık kaynak uygulama (Raider.IO / TSM modeli). Tek kurulumdan sonra ekstra pencereyle uğraşmazsın.",
    cr_1_t: "7/24 Offline Kalıcı Global Tahta",
    cr_1_d: "İlan sahipleri oyundan çıksa veya haritanın öbür ucunda olsa bile tüm kontratlar listede kalır.",
    cr_2_t: "Anlık \"WANTED: ÜZERİNE BOUNTY KONULDU!\" Uyarısı",
    cr_2_d: "Biri başına ödül koyduğu saniye ekranına şeffaf uyarı düşer — kim koydu, kaç gold anında görürsün.",
    cr_3_t: "Karşı Faction İhanet Kontratları (2× Reputation)",
    cr_3_d: "Kendi faction'ından bir griefer'ı işaretle; sunucu ilanı karşı faction avcılarına iletsin, öldüren +20 Rep (2×) kazansın!",
    cr_4_t: "%100 Açık Kaynak & Otomatik Kurulum",
    cr_4_d: "WoW _forever_ klasörünü otomatik bulur, saatin yanında sessizce çalışır ve otomatik senkronize olur.",
    dl_title: "Bounty Master'ı İndir",
    dl_sub: "%100 ücretsiz, MIT lisanslı açık kaynak proje. Tüm dosyalar GitHub Actions üzerinden doğrudan açık kaynak koddan derlenir.",
    dl1_tag: "ADIM 1 • GEREKLİ",
    dl1_desc: "Özel tasarım dokular, global #BountyMaster ağı, tek tıkla Mailbox ödeme paneli, 2-strike koruma ve Global Reputation Leaderboard içeren tam WoW: Forever 1.60.1 eklentisi.",
    dl1_btn: "Addon'u İndir (.zip)",
    dl_releases: "Tüm Sürümler",
    dl2_tag: "ADIM 2 • TAM SENKRONİZASYON İÇİN ÖNERİLİR",
    dl2_desc: "7/24 offline global tahtayı, anlık \"Üzerine Bounty Konuldu!\" uyarılarını ve Karşı Faction 2× Rep kontratlarını açar. .exe yerine doğrudan Python kaynak kodunu çalıştırmak istersen o da burada!",
    dl2_meta: "Windows 10/11 • Şeffaf GitHub Actions derlemesi + açık .py kaynak kodu",
    dl2_smartscreen: "Not: Ücretsiz ve imzasız açık kaynak bir proje olduğu için Windows SmartScreen ilk açılışta uyarı verebilir ('Ek bilgi → Yine de çalıştır'). Dilersen kaynak kodunu inceleyip .py dosyasını doğrudan çalıştırabilirsin.",
    dl2_btn_exe: "Companion Kurulumunu İndir (.exe)",
    dl2_btn_src: "Python Kaynak Kodunu Gör / Çalıştır",
    feat_title: "World PvP İçin Dövüldü",
    feat_sub: "World of Warcraft: Forever 1.60.1 için sıfırdan tasarlandı — guild zorunluluğu yok, chat spam yok, sahte kill yok.",
    f1_t: "Manuel Yazısız GUID Hedefleme",
    f1_d: "Her kontrat gerçek bir Player-GUID gerektirir (canlı hedef, yakında görülen düşman veya ölüm sonrası otomatik Death Recap yakalama).",
    f2_t: "Tek Tıkla Mailbox Ödeme",
    f2_d: "Bountyn tamamlandığında herhangi bir Mailbox açtığında özel ödeme paneli çıkar; alıcı, tutar ve konu tek tıkla dolar.",
    f3_t: "2-Strike Dolandırıcılık Koruması",
    f3_d: "3 günü aşan ödenmemiş bounty 1. Strike (ilan kilidi + -50 Rep) verir. 2. ihlalde tüm ağda Kalıcı Ban uygulanır.",
    f4_t: "Reputation & Global Leaderboard",
    f4_d: "Her avda +10 Rep, Honor/Cross-Faction avlarında +20 Rep (2×) ve zamanında ödemelerde +15 Trust Rep kazan (24 saat anti-farm korumalı).",
    f5_t: "Sinematik Kill Animasyonu",
    f5_d: "Kontrat tamamlandığında avcı ve hedef portreleriyle özel hançer & kanlı X animasyonu oynar.",
    f6_t: "Harita Pinleri & Nameplate Rozetleri",
    f6_d: "Aranan hedeflerin son konumlarını dünya haritasında gör ve nameplate üstü rozetlerle anında fark et.",
    sec_title: "%100 Açık Kaynak & Blizzard ToS Uyumlu",
    sec_p1: "WoW için harici bir uygulama indirmenin tedirgin edici olabileceğini biliyoruz. Bu yüzden Bounty Master'ın her satırı — Lua eklentisi, Companion uygulaması ve sunucu API'si — MIT lisansı ile GitHub'da tamamen açıktır.",
    sec_p2: "Aynen TradeSkillMaster ve Raider.IO gibi Companion uygulaması ASLA bellek okumaz, DLL enjekte etmez ve oyun içi otomasyon yapmaz. Yalnızca standart SavedVariables\\BountyMaster.lua dosyasını okur/yazar.",
    sec_btn: "GitHub'da Kodları İncele →",
    ins_title: "3 Adımda Hızlı Kurulum",
    ins_sub: "30 saniyeden kısa sürede ava başla.",
    s1_t: "Addon'u Kur",
    s1_d: "BountyMaster-Addon.zip dosyasını indir ve içindeki BountyMaster klasörünü World of Warcraft\\_forever_\\Interface\\AddOns\\ içine çıkar.",
    s2_t: "Canlı Sync'i Başlat (Opsiyonel)",
    s2_d: "BountyMaster-Setup.exe kurulumunu çalıştır (veya python bountymaster_sync.py ile başlat). WoW'u otomatik bulur, AddOn'u kurar ve sistem tepsisinde sessizce çalışır.",
    s3_t: "Oyunda /bm Yaz",
    s3_d: "/bm ile Global Tahtayı aç, /bm demo ile tüm animasyonları test et veya bir düşmanı seçip sağ tık → Post Bounty de!",
  };

  const EN = {};
  document.querySelectorAll("[data-i18n]").forEach((el) => {
    EN[el.dataset.i18n] = el.textContent;
  });

  // Default to English unless user explicitly switched and saved Turkish
  let savedLang = null;
  try { savedLang = localStorage.getItem("bm_lang"); } catch (_) {}
  let currentLang = savedLang === "tr" ? "tr" : "en";

  const enBtn = document.getElementById("langEnBtn");
  const trBtn = document.getElementById("langTrBtn");

  function applyLang(lang) {
    currentLang = lang === "tr" ? "tr" : "en";
    try { localStorage.setItem("bm_lang", currentLang); } catch (_) {}
    document.documentElement.lang = currentLang;
    const dict = currentLang === "tr" ? TR : EN;
    document.querySelectorAll("[data-i18n]").forEach((el) => {
      const k = el.dataset.i18n;
      if (dict[k]) el.textContent = dict[k];
    });
    if (enBtn) enBtn.classList.toggle("active", currentLang === "en");
    if (trBtn) trBtn.classList.toggle("active", currentLang === "tr");
    if (simBtn) {
      simBtn.textContent = slain
        ? (currentLang === "tr" ? "Önizlemeyi Sıfırla" : "Reset Preview")
        : (currentLang === "tr" ? "Öldürmeyi Simüle Et!" : "Simulate Kill!");
    }
  }

  applyLang(currentLang);
  if (enBtn) enBtn.addEventListener("click", () => applyLang("en"));
  if (trBtn) trBtn.addEventListener("click", () => applyLang("tr"));
})();

-- "Okuma ayarları": Ayarlar'ın ilk satırı, Kobo'nun kendi okuma ayarları gibi tek sayfa. Ekranın kaç sayfada bir yenileneceği,
-- sayfa çevirme, sayfanın üstünde ve altında ne yazacağı. Hiçbiri sayfa düzenini değiştirmez, kitaplar yeniden dizilmez.
-- Kapatmak için bu dosyayı silin ("Okuma" eski listesine döner). Satırları 2-pencere.lua gösterir.
local UIManager = require("ui/uimanager")
local logger = require("logger")
local G = G_reader_settings
local function kitap() local R = package.loaded["apps/reader/readerui"]; return R and R.instance end

-- tek seçimli satır: sağında şimdiki seçim yazar, içinde seçenekler. liste = { { değer, ad, kısa ad }, ... }
local function secim(ad, liste, oku, yaz)
    local t = {}
    for i, x in ipairs(liste) do
        t[i] = { text = x[2], radio = true, checked_func = function() return oku() == x[1] end, callback = function() yaz(x[1]) end }
    end
    return { text = ad, sub_item_table = t, rm_deger = function()
        local s = oku()
        for _, x in ipairs(liste) do if x[1] == s then return x[3] or x[2] end end
        return type(s) == "number" and s .. " sayfada bir" or nil -- KOReader'ın menüsünden verilmiş başka sayı
    end }
end
local function anahtar(ad, oku, cevir) return { text = ad, checked_func = oku, callback = cevir } end
local function yazili(ayar, liste, sonra) -- ayarı metin olarak saklanan seçim; ilk seçenek varsayılan
    return function() return G:readSetting(ayar) or liste[1][1] end, function(v)
        G:saveSetting(ayar, v)
        if sonra then sonra() end
    end
end

local YENILE = { { 1, "Her sayfada" }, { 2, "2 sayfada bir" }, { 3, "3 sayfada bir" }, { 4, "4 sayfada bir" }, { 5, "5 sayfada bir" }, { 6, "6 sayfada bir" },
    { 10, "10 sayfada bir" }, { 20, "20 sayfada bir" }, { -1, "Yalnız bölüm başlarında", "Bölüm başlarında" }, { 0, "Hiç" } }
local function yenileme()
    return secim("Ekran yenileme", YENILE, function() return (UIManager:getRefreshRate()) end, function(v) UIManager:setRefreshRate(v, v) end)
end

local DOKUN = { { "default", "Sağa dokununca ileri, sola dokununca geri", "Sağ ileri, sol geri" }, { "top_bottom", "Alta dokununca ileri, üste dokununca geri", "Alt ileri, üst geri" },
    { "yok", "Dokununca çevrilmesin", "Kapalı" } }
local function dokunma()
    return secim("Dokunarak çevirme", DOKUN, function()
        if G:isTrue("page_turns_disable_tap") then return "yok" end
        return G:readSetting("page_turns_tap_zones") or "default"
    end, function(v)
        if v == "yok" then G:makeTrue("page_turns_disable_tap"); return end
        G:makeFalse("page_turns_disable_tap")
        G:saveSetting("page_turns_tap_zones", v)
        if v == "top_bottom" then -- üst üçte bir geri, kalanı ileri
            G:saveSetting("page_turns_tap_zone_backward_size_ratio", 0.33)
            G:saveSetting("page_turns_tap_zone_forward_size_ratio", 0.67)
        end
        local ui = kitap()
        if ui and ui.view and ui.view.setupTouchZones then ui.view:setupTouchZones() end
    end)
end

-- 2-kitap-adi.lua bu iki ayarı okur
local UST = { { "bolum", "Bölüm adı ve sayfası", "Bölüm ve sayfa" }, { "ad", "Yalnız bölüm adı", "Bölüm adı" }, { "bos", "Boş" } }
local ALT = { { "ad", "Kitabın adı ve yüzde", "Kitap adı ve yüzde" }, { "yuzde", "Yalnız yüzde", "Yüzde" }, { "sayfa", "Sayfa numarası" }, { "bos", "Boş" } }
local function alt_yenile() -- alttaki yazıyı KOReader çiziyorsa o da hemen değişsin
    local ui = kitap()
    local f = ui and ui.view and ui.view.footer
    if f and f.onUpdateFooter then pcall(f.onUpdateFooter, f) end
end

local function liste(kalan) -- kalan: eski "Okuma" listesi
    local t = {
        yenileme(),
        anahtar("Resimli sayfada hemen yenile", function() return G:nilOrTrue("refresh_on_pages_with_images") end, function() G:flipNilOrTrue("refresh_on_pages_with_images") end),
        dokunma(),
        anahtar("Kaydırarak çevirme", function() return G:nilOrFalse("page_turns_disable_swipe") end, function() G:flipNilOrFalse("page_turns_disable_swipe") end),
        secim("Sayfanın üstünde", UST, yazili("rm_ust_yazi", UST)),
        secim("Sayfanın altında", ALT, yazili("rm_alt_yazi", ALT, alt_yenile)),
        anahtar("İlerleme çizgisi", function() return G:nilOrFalse("rm_cizgi_yok") end, function() G:flipNilOrFalse("rm_cizgi_yok") end),
    }
    if kalan and #kalan > 0 then t[#t + 1] = { text = "Diğer okuma ayarları", sub_item_table = kalan } end
    return t
end
package.loaded["rm_okuma_sayfasi"] = { liste = liste, yenileme = yenileme }

-- İlerleme çizgisi kapalıysa yeri boş kalır: çizginin yeri değişse bütün kitaplar baştan dizilirdi
local ReaderFooter = require("apps/reader/modules/readerfooter")
local init = ReaderFooter.init
function ReaderFooter:init(...)
    local r = init(self, ...)
    local c = self.progress_bar
    if c and c.paintTo and not c._rm_gizlenir then
        c._rm_gizlenir = true
        local ciz = c.paintTo
        c.paintTo = function(w, bb, x, y)
            if not G:isTrue("rm_cizgi_yok") then return ciz(w, bb, x, y) end
            local iyi, hata = pcall(function()
                local s = w:getSize()
                w.dimen = require("ui/geometry"):new{ x = x, y = y, w = s.w, h = s.h }
            end)
            if not iyi then logger.warn("okuma sayfası, çizgi:", hata) end
        end
    end
    return r
end

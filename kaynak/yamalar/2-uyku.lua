-- Uyku ekranı: beyaz, sade bir sayfa. Üstte hilal, küçük bir selam, saat ve şarj; ortada yuvarlak köşeli kapak,
-- altında kitabın adı, yazarı ve nerede kaldığın. Kapak kırpılmaz. Açıp kapatma: saate dokun > "Uyku ekranında bilgi".
-- Günün âyeti (2-gunun-ayeti.lua) ya da altını çizdiğin bir cümle (2-notlar.lua) sırası geldiğinde kapağın yerini alır; dönem bitince okuma özeti (2-takvim.lua).
-- Yazılar uykuya geçerken bir kez yazılır; yalnız şarjda kitap hazırlanırken (2-hazirla.lua) selamın yerinde kaçıncı kitapta olduğu yazar. Kapatmak için bu dosyayı silin.
local KENAR, UST, ARA = 24, 22, 16           -- yan boşluk, üst boşluk, kapağın çevresi
local BOY = { ust = 16, ad = { 25, 22, 19 }, yazar = 17, alt = 16 } -- ad sığmazsa bir küçüğü denenir
local CUBUK, NOKTA = 4, 6                    -- ilerleme çizgisinin kalınlığı, ucundaki noktanın yarıçapı
local PAY, KOSE, GOLGE = 7, 12, 3            -- kapağın beyaz çerçevesi, köşe yuvarlağı, gölgesi
local HILAL = 9
local ARAP_YAZI = "kitap/ScheherazadeNew-Medium.ttf"
local SOZ_SIRASI = "rm_uyku_soz_sirada"
local AYET = { arap = { 44, 38, 33, 28, 24 }, anlam = { 26, 24, 22, 20, 18 } } -- sığan ilk boy

local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local ImageWidget = require("ui/widget/imagewidget")
local Screensaver = require("ui/screensaver")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local logger = require("logger")
local Screen = Device.screen
local SIYAH, BEYAZ, KOYU, ACIK = Blitbuffer.COLOR_BLACK, Blitbuffer.COLOR_WHITE, Blitbuffer.COLOR_GRAY_4, Blitbuffer.COLOR_GRAY_B
local TON = package.loaded["rm_ton"] or SIYAH -- 2-a-pil.lua: saat ve pil her yerde aynı ton
local GOLGE_RENK = Blitbuffer.COLOR_LIGHT_GRAY or ACIK
local function px(n) return Screen:scaleBySize(n) end

-- uykuya geçtiği saate göre
local function selam(ss)
    if ss.prefix == "poweroff_" then return "Kapandı" end
    local s = tonumber(os.date("%H"))
    if s >= 21 or s < 5 then return "İyi geceler" end
    return "Kitabın seni bekliyor"
end

local function kitap_bilgisi(ss)
    local b = {}
    pcall(function()
        local yok = require("gettext")("N/A")
        local function al(k)
            local s = ss.ui.bookinfo:expandString(k)
            s = s and tostring(s)
            return s and s ~= k and s ~= yok and s ~= "" and s or nil
        end
        b.ad = al("%T")
        b.yazar = al("%A")
        if b.yazar then b.yazar = b.yazar:gsub("%s*\n%s*", ", ") end
        if b.yazar == "Unknown" or b.yazar == "Bilinmiyor" then b.yazar = nil end
        b.yuzde, b.sayfa, b.hepsi = tonumber(al("%p")), al("%c"), al("%t")
    end)
    return b
end

local Sayfa = WidgetContainer:extend{}
function Sayfa:init()
    local en, boy = self.width, self.height
    self.dimen = Geom:new{ x = 0, y = 0, w = en, h = boy }
    self.yer = {}
    local k = px(KENAR)
    local function yazi(t, b, renk, kalin, sinir)
        return TextWidget:new{ text = t, face = Font:getFace("cfont", b), bold = kalin, fgcolor = renk, padding = 0, max_width = sinir }
    end
    local function koy(w, x, y) table.insert(self, w); table.insert(self.yer, { w, x, y }) end

    -- üst satır
    local pd = Device:getPowerDevice()
    local n = pd:getCapacity()
    local pil = package.loaded["rm_pil"] -- 2-a-pil.lua
    local sarj = pil and pil(BOY.ust) or yazi(pd:getBatterySymbol(pd:isCharged(), pd:isCharging(), n) .. " %" .. n, BOY.ust, TON)
    local sol_x = k + px(2 * HILAL + 10)
    self.selam_en = en - k - sarj:getSize().w - px(16) - sol_x
    local h, ilk = package.loaded["rm_hazirla"], nil -- şarjda uyuyorsa kitap hazırlama durumu
    if h and h.uyku_basi and self.ss.prefix ~= "poweroff_" then
        local iyi, t = pcall(h.uyku_basi)
        if iyi then ilk = t else logger.warn("uyku, hazırlama yazısı:", t) end
    end
    local saat = yazi(ilk or selam(self.ss) .. "  ·  " .. os.date("%H:%M"), BOY.ust, TON, true, self.selam_en)
    koy(saat, sol_x, px(UST))
    self.hilal = { x = k + px(HILAL), y = px(UST) + math.floor(saat:getSize().h / 2) }
    koy(sarj, en - k - sarj:getSize().w, px(UST))
    local kap_ust = px(UST) + math.max(saat:getSize().h, sarj:getSize().h) + px(ARA)

    if self.ayet or self.soz or self.ozet then
        self.resim = self.yeni_resim(ImageWidget, self.resim_ayar) -- çizilmez; kapağın belleği pencereyle birlikte bırakılsın
        table.insert(self, self.resim)
        self.resim:getSize()
        if self.ozet then return self:ozet_koy(k, kap_ust, yazi, koy) end
        if self.soz then return self:soz_koy(k, kap_ust, yazi, koy) end
        return self:ayet_koy(k, kap_ust, yazi, koy)
    end

    -- alt yazılar, aşağıdan yukarıya
    local b = self.kapak and kitap_bilgisi(self.ss) or {}
    local alt = boy - px(UST)
    local sol, sag, cizgi
    if b.yuzde then
        sol = yazi(b.yuzde >= 100 and "Bitti" or "%" .. b.yuzde .. " okundu", BOY.alt, KOYU)
        sag = b.sayfa and b.hepsi and yazi(b.sayfa .. " / " .. b.hepsi, BOY.alt, KOYU)
        alt = alt - sol:getSize().h
        sol.y = alt
        alt = alt - px(8) - px(CUBUK)
        cizgi = alt
        alt = alt - px(14)
    end
    local function ortala(w) alt = alt - w:getSize().h; koy(w, math.floor((en - w:getSize().w) / 2), alt) end
    if b.yazar then ortala(yazi(b.yazar, BOY.yazar, KOYU, false, en - 2 * k)) end
    if b.ad then
        local w
        for i, bo in ipairs(BOY.ad) do
            local son = i == #BOY.ad
            w = yazi(b.ad, bo, SIYAH, true, son and en - 2 * k or nil)
            if son or w:getSize().w <= en - 2 * k then break end
            w:free()
        end
        ortala(w)
    end

    -- kapak: kalan yere sığan en büyük boy
    local p = px(PAY)
    kap_ust = kap_ust + p
    self.kap = Geom:new{ x = k + p, y = kap_ust, w = en - 2 * (k + p), h = alt - px(ARA) - p - px(GOLGE) - kap_ust }
    self.resim_ayar.width, self.resim_ayar.height, self.resim_ayar.scale_factor = self.kap.w, self.kap.h, 0
    self.resim = self.yeni_resim(ImageWidget, self.resim_ayar)
    table.insert(self, self.resim)
    self.resim:getSize()
    local rb = self.resim._bb
    local rw = rb and math.min(rb:getWidth(), self.kap.w) or self.kap.w
    local rh = rb and math.min(rb:getHeight(), self.kap.h) or self.kap.h
    self.cerceve = Geom:new{ x = math.floor((en - rw) / 2), y = kap_ust + math.floor((self.kap.h - rh) / 2), w = rw, h = rh }

    -- ilerleme kapakla aynı hizada
    if sol then
        local w = math.max(self.cerceve.w, math.floor(en / 2))
        local x = math.floor((en - w) / 2)
        self.cubuk = { x = x, y = cizgi, w = w, dolu = math.floor(w * math.min(b.yuzde, 100) / 100) }
        koy(sol, x, sol.y)
        if sag then koy(sag, x + w - sag:getSize().w, sol.y) end
    end
end
function Sayfa:dip_koy(k, yazi, koy) -- altta, ince çizginin altında hangi kitapta kaldığı; dönen: üstünde kalan yerin sonu
    local en, dip = self.width, self.height - px(UST)
    local b = kitap_bilgisi(self.ss)
    if not b.ad then return dip end
    local y = b.yuzde and yazi(b.yuzde >= 100 and "Bitti" or "%" .. b.yuzde, BOY.alt, KOYU)
    local ad = yazi(b.ad, BOY.alt, KOYU, false, en - 3 * k - (y and y:getSize().w or 0))
    dip = dip - ad:getSize().h
    koy(ad, k, dip)
    if y then koy(y, en - k - y:getSize().w, dip) end
    dip = dip - px(12)
    self.ince = { x = k, y = dip, w = en - 2 * k }
    return dip - px(12)
end
function Sayfa:soz_koy(k, ust, yazi, koy) -- altını çizdiğin bir cümle (2-notlar.lua)
    local en, z = self.width, self.soz
    local dip, w = self:dip_koy(k, yazi, koy), en - 2 * px(40)
    local baslik, yer = yazi("Altını çizmiştin", BOY.yazar, KOYU), yazi(z.kitap, BOY.yazar, KOYU, false, w)
    local yazar = z.yazar ~= "" and yazi(z.yazar, BOY.alt, KOYU, false, w)
    local ara, s, h = px(26), nil, nil
    local BOYLAR = z.arap and AYET.arap or { 28, 25, 22, 20, 18, 16 }
    for i = 1, #BOYLAR do
        s = TextBoxWidget:new{ text = z.yazi, face = z.arap and Font:getFace(ARAP_YAZI, BOYLAR[i]) or Font:getFace("cfont", BOYLAR[i]), width = w, alignment = "center",
            bold = not z.arap, line_height = 0.4, para_direction_rtl = z.arap or nil, fgcolor = SIYAH }
        h = baslik:getSize().h + 3 * ara + s:getSize().h + yer:getSize().h + (yazar and yazar:getSize().h or 0)
        if h <= dip - ust - px(20) and s:getSize().h <= (dip - ust) * 0.6 or i == #BOYLAR then break end
        s:free()
    end
    local y = ust + math.max(0, math.floor((dip - ust - h) * 0.42))
    local function ortala(o, bos) koy(o, math.floor((en - o:getSize().w) / 2), y); y = y + o:getSize().h + bos end
    ortala(baslik, ara)
    ortala(s, ara)
    self.dolgu = { { math.floor((en - px(44)) / 2), y - px(4), px(44), math.max(2, px(1.5)), SIYAH } }
    y = y + px(14)
    ortala(yer, 0)
    if yazar then ortala(yazar, 0) end
end
function Sayfa:ozet_koy(k, ust, yazi, koy) -- biten haftanın, ayın, yılın özeti (2-takvim.lua)
    local en, z = self.width, self.ozet
    local dip, w = self:dip_koy(k, yazi, koy), en - 2 * k
    local yan = self.width > self.height
    local L = { { yazi(z.baslik, BOY.yazar, KOYU), 10 }, { yazi(z.sure, 34, SIYAH, true, w), 4 }, { yazi(z.alt, BOY.yazar, KOYU, false, w), yan and 14 or 28 } }
    local A = z.kitap and { { yazi("En çok okuduğun", BOY.yazar, KOYU), 6 }, { yazi(z.kitap, 20, SIYAH, true, w), 0 } } or {}
    local h, bh, eh = 0, math.floor((dip - ust) * (yan and 0.24 or 0.28)), px(24)
    for _, x in ipairs(L) do h = h + x[1]:getSize().h + px(x[2]) end
    for _, x in ipairs(A) do h = h + x[1]:getSize().h + px(x[2]) end
    h = h + bh + eh + px(yan and 10 or 26)
    local y = ust + math.max(0, math.floor((dip - ust - h) * 0.42))
    local function ortala(x) koy(x[1], math.floor((en - x[1]:getSize().w) / 2), y); y = y + x[1]:getSize().h + px(x[2]) end
    for _, x in ipairs(L) do ortala(x) end
    self.dolgu = {}
    local cok, bas, g = 0, nil, w / #z.bar
    for i, x in ipairs(z.bar) do if x.sn > cok then cok, bas = x.sn, i end end
    for i, x in ipairs(z.bar) do
        local e = math.max(2, math.min(px(40), math.floor(g * 0.6)))
        local d = x.sn > 0 and math.max(px(3), math.floor(bh * x.sn / cok)) or math.max(1, px(1))
        self.dolgu[i] = { math.floor(k + (i - 1) * g + (g - e) / 2), y + bh - d, e, d, x.sn == 0 and ACIK or i == bas and SIYAH or Blitbuffer.COLOR_GRAY_7 or KOYU }
        if x.ad then
            local a = yazi(x.ad, 13, i == bas and SIYAH or KOYU, i == bas)
            koy(a, math.floor(k + (i - 0.5) * g - a:getSize().w / 2), y + bh + px(4))
        end
    end
    y = y + bh + eh + px(yan and 10 or 26)
    for _, x in ipairs(A) do ortala(x) end
end
function Sayfa:ayet_koy(k, ust, yazi, koy)
    local en, a = self.width, self.ayet
    local dip = self:dip_koy(k, yazi, koy)
    local w = en - 2 * px(36)
    local baslik, yer = yazi("Günün âyeti", BOY.yazar, KOYU), yazi(a[3], BOY.yazar, KOYU)
    local ara, dar = px(26), px(12)
    local arap, anlam, h
    for i = 1, #AYET.arap do
        arap = TextBoxWidget:new{ text = a[1], face = Font:getFace(ARAP_YAZI, AYET.arap[i]) or Font:getFace("cfont", AYET.arap[i]), width = w,
            alignment = "center", line_height = 0.35, para_direction_rtl = true, fgcolor = SIYAH }
        anlam = TextBoxWidget:new{ text = a[2], face = Font:getFace("cfont", AYET.anlam[i]), width = w, alignment = "center", bold = true, line_height = 0.3, fgcolor = SIYAH }
        h = baslik:getSize().h + ara + arap:getSize().h + ara + anlam:getSize().h + dar + yer:getSize().h
        if h <= dip - ust - px(20) or i == #AYET.arap then break end
        arap:free()
        anlam:free()
    end
    local y = ust + math.max(0, math.floor((dip - ust - h) * 0.45)) -- gözün ortası biraz yukarıdadır
    koy(baslik, math.floor((en - baslik:getSize().w) / 2), y)
    y = y + baslik:getSize().h + ara
    koy(arap, math.floor((en - w) / 2), y)
    y = y + arap:getSize().h + ara
    koy(anlam, math.floor((en - w) / 2), y)
    y = y + anlam:getSize().h + dar
    koy(yer, math.floor((en - yer:getSize().w) / 2), y)
end
function Sayfa:getSize() return self.dimen end
function Sayfa:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, y
    bb:paintRect(x, y, self.dimen.w, self.dimen.h, BEYAZ)
    local h, r = self.hilal, px(HILAL)
    bb:paintCircle(x + h.x, y + h.y, r, KOYU)
    bb:paintCircle(x + h.x + math.floor(r * 0.5), y + h.y - math.floor(r * 0.3), math.floor(r * 0.85), BEYAZ)
    bb:paintCircle(x + h.x + math.floor(r * 0.65), y + h.y - math.floor(r * 0.35), math.max(2, math.floor(r * 0.16)), KOYU)

    if self.ayet or self.soz or self.ozet then
        for _, c in ipairs(self.dolgu or {}) do bb:paintRect(x + c[1], y + c[2], c[3], c[4], c[5]) end
        if self.ince then bb:paintRect(x + self.ince.x, y + self.ince.y, self.ince.w, math.max(1, px(1)), KOYU) end
        for _, w in ipairs(self.yer) do w[1]:paintTo(bb, x + w[2], y + w[3]) end
        return
    end

    local c, p, g, kose = self.cerceve, px(PAY), px(GOLGE), px(KOSE)
    local cx, cy, cw, ch = x + c.x - p, y + c.y - p, c.w + 2 * p, c.h + 2 * p
    bb:paintRoundedRect(cx + g, cy + g, cw, ch, GOLGE_RENK, kose)
    bb:paintRoundedRect(cx, cy, cw, ch, BEYAZ, kose)
    bb:paintBorder(cx, cy, cw, ch, math.max(1, px(1)), KOYU, kose)
    self.resim:paintTo(bb, x + self.kap.x, y + self.kap.y)
    local s = self.cubuk
    if s then
        bb:paintRect(x + s.x, y + s.y, s.w, px(CUBUK), ACIK)
        if s.dolu > 0 then bb:paintRect(x + s.x, y + s.y, s.dolu, px(CUBUK), SIYAH) end
        local n = px(NOKTA)
        bb:paintCircle(x + s.x + math.max(n, math.min(s.w - n, s.dolu)), y + s.y + math.floor(px(CUBUK) / 2), n, SIYAH)
    end
    for _, w in ipairs(self.yer) do w[1]:paintTo(bb, x + w[2], y + w[3]) end
end

local acik_sayfa
-- 2-hazirla.lua: selamın yerine yazı; uyku ekranı bizim sayfamız değilse hiçbir şey yapmaz
local function bildir(t)
    local s = acik_sayfa
    if not s or not Device.screen_saver_mode or not Screensaver.screensaver_widget then return false end
    local yer = s.yer[1]
    local eski = yer[1]
    if eski.text == t then return true end
    local w = TextWidget:new{ text = t, face = Font:getFace("cfont", BOY.ust), bold = true, fgcolor = TON, padding = 0, max_width = s.selam_en }
    for i = 1, #s do if s[i] == eski then s[i] = w end end
    yer[1] = w
    eski:free()
    require("ui/uimanager"):setDirty(Screensaver.screensaver_widget, "ui", Geom:new{ x = s.dimen.x, y = s.dimen.y, w = s.dimen.w, h = px(UST) + w:getSize().h + px(4) })
    return true
end
local show = Screensaver.show
function Screensaver:show(...)
    if self.image_file == "resources/koreader.png" then -- gösterecek kapak yoksa altyapının logosu değil, bizim çizim
        self.image_file = require("datastorage"):getDataDir() .. "/icons/rm.uyku-bos.svg"
    end
    local tur = self.screensaver_type
    acik_sayfa = nil
    if not self.ui or G_reader_settings:isTrue("rm_uyku_bilgi_kapali") or (tur ~= "cover" and tur ~= "random_image") then
        return show(self, ...)
    end
    -- sırayla: günün âyeti, kapak, altını çizdiğin bir cümle; hafta, ay, yıl bitince bir kez özet
    local ayet, soz, ozet
    local function dene(ad, f)
        local iyi, a = pcall(f)
        if iyi then return a end
        logger.warn("uyku,", ad, a)
    end
    if self.prefix ~= "poweroff_" then
        local tk, nt, ga = package.loaded["rm_takvim"], package.loaded["rm_notlar"], package.loaded["rm_gunun_ayeti"] -- 2-takvim.lua, 2-notlar.lua, 2-gunun-ayeti.lua
        if tk and tk.uyku then ozet = dene("özet:", tk.uyku) end
        if not ozet and nt and G_reader_settings:isTrue(SOZ_SIRASI) then
            G_reader_settings:saveSetting(SOZ_SIRASI, false)
            soz = dene("cümle:", nt.soz)
        end
        if not ozet and not soz then
            if ga then ayet = dene("günün âyeti:", ga.sirasi) end
            if not ayet and nt then G_reader_settings:saveSetting(SOZ_SIRASI, true) end -- kapaktan sonraki uykuda cümle
        end
    end
    local eski, yeni = rawget(ImageWidget, "new"), ImageWidget.new
    ImageWidget.new = function(sinif, o)
        ImageWidget.new = eski
        if not (o.width == Screen:getWidth() and o.height == Screen:getHeight()) then return yeni(sinif, o) end
        local en, boy, olcek = o.width, o.height, o.scale_factor
        local ok, sayfa = pcall(Sayfa.new, Sayfa, { ss = self, kapak = tur == "cover", ayet = ayet, soz = soz, ozet = ozet, width = en, height = boy, resim_ayar = o, yeni_resim = yeni })
        if ok then acik_sayfa = sayfa; return sayfa end
        logger.warn("uyku ekranı:", sayfa)
        o.width, o.height, o.scale_factor = en, boy, olcek
        return yeni(sinif, o)
    end
    local ok, hata = pcall(show, self, ...)
    ImageWidget.new = eski
    if not ok then error(hata, 0) end
end
package.loaded["rm_uyku"] = { -- 2-bilgi.lua: açık/kapalı satırı
    bildir = bildir,
    acik = function() return not G_reader_settings:isTrue("rm_uyku_bilgi_kapali") end,
    degistir = function() G_reader_settings:saveSetting("rm_uyku_bilgi_kapali", not G_reader_settings:isTrue("rm_uyku_bilgi_kapali")) end,
}

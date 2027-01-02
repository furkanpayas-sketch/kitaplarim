-- Listelerim: ana ekranda klasörlerin sonunda alışveriş, yapılacaklar, işler ve notlar.
-- Her liste karttaki "Listelerim" klasöründe düz yazı dosyasıdır; Mac'ten de açılıp düzenlenebilir:
--   ## Manav          bölüm
--   - [ ] Domates     madde        - [x] Limon     biten madde
-- Kapatmak için bu dosyayı silin; listeleriniz kartta kalır.
local KLASOR = "/mnt/onboard/Listelerim"
local KOK = "/mnt/onboard/Kitaplar"

local Blitbuffer = require("ffi/blitbuffer")
local ButtonDialog = require("ui/widget/buttondialog")
local ConfirmBox = require("ui/widget/confirmbox")
local Device = require("device")
local FileChooser = require("ui/widget/filechooser")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local IconWidget = require("ui/widget/iconwidget")
local InfoMessage = require("ui/widget/infomessage")
local InputContainer = require("ui/widget/container/inputcontainer")
local InputDialog = require("ui/widget/inputdialog")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local ffiUtil = require("ffi/util")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local Screen = Device.screen
local function px(n) return Screen:scaleBySize(n) end

local SIYAH = Blitbuffer.COLOR_BLACK
local KOYU = Blitbuffer.COLOR_GRAY_4 or SIYAH
local SOLUK = Blitbuffer.COLOR_GRAY_7 or SIYAH
local CIZGI = Blitbuffer.COLOR_GRAY or SIYAH

-- Hazır şablonlar
local SABLON = {
    { ad = "Alışveriş", bolum = { "Manav", "Market", "Temizlik" } },
    { ad = "Yapılacaklar", bolum = { "Bugün", "Bu hafta", "Sonra" } },
    { ad = "İşler", tur = "iş", bolum = {} },
    { ad = "Notlar", tur = "not", bolum = {} },
}

local function bilgi(t) UIManager:show(InfoMessage:new{ text = t }) end
local function kirp(s) return (s or ""):gsub("^%s+", ""):gsub("%s+$", "") .. "" end
local BUYUK = { ["i"] = "İ", ["ı"] = "I", ["ç"] = "Ç", ["ş"] = "Ş", ["ğ"] = "Ğ", ["ü"] = "Ü", ["ö"] = "Ö",
    ["â"] = "Â", ["î"] = "Î", ["û"] = "Û" }
local function buyuk(s)
    return (s:gsub("[%z\1-\127\194-\244][\128-\191]*", function(c) return BUYUK[c] or (#c == 1 and c:upper()) or c end))
end

-- 1) Dosyalar -----------------------------------------------------------------
-- liste = { ad, yol, tur = nil|"iş"|"not", bolumler = { { ad = nil|"Manav", { yazi, bitti }, ... } } }; ilk bölüm adsızdır
local function yol_yap(ad) return KLASOR .. "/" .. ad .. ".md" end
local function damga(yol)
    local a = lfs.attributes(yol)
    return a and (a.modification .. "/" .. a.size)
end

local function cozumle(metin)
    metin = metin:gsub("^\239\187\191", ""):gsub("\r\n?", "\n")
    local l = { bolumler = { {} } }
    local ilk, kalan = metin:match("^([^\n]*)\n?(.*)$")
    local tur = ilk:match("^tür:%s*(.-)%s*$")
    if tur == "iş" or tur == "not" then l.tur, metin = tur, kalan end
    if l.tur == "not" then
        local b, parca = l.bolumler[1], {}
        local function ekle()
            local t = kirp(table.concat(parca, "\n"))
            if t ~= "" then b[#b + 1] = { yazi = t } end
            parca = {}
        end
        for s in (metin .. "\n"):gmatch("(.-)\n") do
            if s:match("^%-%-%-+%s*$") then ekle() else parca[#parca + 1] = s end
        end
        ekle()
        return l
    end
    for s in (metin .. "\n"):gmatch("(.-)\n") do
        s = kirp(s)
        local baslik = s:match("^#+%s+(.+)$")
        if baslik then
            l.bolumler[#l.bolumler + 1] = { ad = baslik }
        elseif s ~= "" then
            local isaret, yazi = s:match("^[%-%*]%s*%[(.?)%]%s*(.*)$")
            if not isaret then yazi = s:match("^[%-%*•]%s+(.+)$") or s:match("^•%s*(.+)$") or s end
            if yazi ~= "" then
                local b = l.bolumler[#l.bolumler]
                b[#b + 1] = { yazi = yazi, bitti = (isaret == "x" or isaret == "X") or nil }
            end
        end
    end
    return l
end
local function yaziya(l)
    local t = {}
    if l.tur then t[1] = "tür: " .. l.tur end
    if l.tur == "not" then
        for i, m in ipairs(l.bolumler[1]) do
            if i > 1 then t[#t + 1] = "---" end
            t[#t + 1] = m.yazi
        end
    else
        for _, b in ipairs(l.bolumler) do
            if b.ad then
                if #t > 0 then t[#t + 1] = "" end
                t[#t + 1] = "## " .. b.ad
            end
            for _, m in ipairs(b) do t[#t + 1] = (m.bitti and "- [x] " or "- [ ] ") .. m.yazi end
        end
    end
    return table.concat(t, "\n") .. "\n"
end

local function oku(ad)
    local yol = yol_yap(ad)
    local d = damga(yol)
    local f = io.open(yol, "rb")
    if not f then return end
    local metin = f:read("*a") or ""
    f:close()
    local l = cozumle(metin)
    l.ad, l.yol, l.damga = ad, yol, d
    return l
end
-- önce yan dosyaya yazılır, sonra yerine konur: yarıda kesilirse eski liste bozulmaz
local function yaz(l)
    if lfs.attributes(KLASOR, "mode") ~= "directory" then lfs.mkdir(KLASOR) end
    local gecici = KLASOR .. "/.yaziliyor"
    local f, hata = io.open(gecici, "wb")
    local ok = false
    if f then
        ok, hata = f:write(yaziya(l))
        f:flush()
        pcall(ffiUtil.fsyncOpenedFile, f)
        if not f:close() then ok = false end
        if ok then ok, hata = os.rename(gecici, l.yol) end
    end
    if not ok then
        logger.warn("listeler, yazılamadı:", hata)
        bilgi("Liste kaydedilemedi. Kobo'nda boş yer olduğuna bakıp yeniden dene.")
        return false
    end
    pcall(ffiUtil.fsyncDirectory, l.yol)
    l.damga = damga(l.yol)
    return true
end

local function adlar()
    local t = {}
    if lfs.attributes(KLASOR, "mode") ~= "directory" then return t end
    for f in lfs.dir(KLASOR) do
        local ad = f:match("^([^%.].*)%.md$")
        if ad then t[#t + 1] = ad end
    end
    local once = {}
    for i, s in ipairs(SABLON) do once[s.ad] = i end
    table.sort(t, function(a, b)
        local x, y = once[a] or 99, once[b] or 99
        if x ~= y then return x < y end
        return ffiUtil.strcoll(a, b)
    end)
    return t
end
local function yeni_liste(ad, s)
    local l = { ad = ad, yol = yol_yap(ad), tur = s.tur, bolumler = { {} } }
    for _, b in ipairs(s.bolum) do l.bolumler[#l.bolumler + 1] = { ad = b } end
    return yaz(l) and l
end
local function hazirla() -- yalnız ilk seferde; sonra silinen şablon geri gelmez
    if lfs.attributes(KLASOR, "mode") == "directory" then return end
    for _, s in ipairs(SABLON) do
        if not yeni_liste(s.ad, s) then return end
    end
end
local function say(l)
    local kalan, biten = 0, 0
    for _, b in ipairs(l.bolumler) do
        for _, m in ipairs(b) do
            if m.bitti then biten = biten + 1 else kalan = kalan + 1 end
        end
    end
    return kalan, biten
end
local function ozet(l)
    local kalan, biten = say(l)
    if l.tur == "not" then return kalan == 0 and "Boş" or kalan .. " not" end
    if kalan + biten == 0 then return "Boş" end
    return kalan == 0 and "Hepsi bitti" or kalan .. " kalan"
end
-- mail için düz yazı (2-mail.lua): notlar olduğu gibi, listeler bölüm bölüm; bitenin başında ✓
local function mail_yazisi(l)
    local t = {}
    for _, b in ipairs(l.bolumler) do
        if b.ad and #b > 0 then t[#t + 1] = (#t > 0 and "\n" or "") .. b.ad end
        for i, m in ipairs(b) do
            if l.tur == "not" then t[#t + 1] = (i > 1 and "\n* * *\n\n" or "") .. m.yazi
            else t[#t + 1] = (m.bitti and "✓ " or "• ") .. m.yazi end
        end
    end
    return table.concat(t, "\n")
end
local function mail_at(konu, govde)
    local M = package.loaded["rm_mail"]
    if M and govde ~= "" then M.at{ konu = konu, govde = govde .. "\n" } end
end
-- karttaki klasör adı kuralları
local function ad_uygun(ad, eski)
    ad = kirp(ad:gsub('[/\\:%*%?"<>|%c]', " "):gsub("%s+", " ")):gsub("^%.+", ""):gsub("%.+$", "")
    ad = kirp(ad)
    if ad == "" then return nil end
    if #ad > 100 then bilgi("Bu ad çok uzun."); return nil end
    if ad ~= eski and lfs.attributes(yol_yap(ad)) then
        bilgi("“" .. ad .. "” adında bir liste zaten var.")
        return nil
    end
    return ad
end

-- 2) Ekran ----------------------------------------------------------------------
local UST_Y, SOL, ALT_Y = 118, 18, 70 -- başlığın altı, yan boşluk, alt düğmeler
local BOY = { baslik = 28, alt = 16, madde = 21, bolum = 15, dugme = 19, kart = 22, kart_madde = 16 }

local Ekran = InputContainer:extend{ covers_fullscreen = true }
function Ekran:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    self.ges_events = {
        Dokun = { GestureRange:new{ ges = "tap", range = self.dimen } },
        BasiliTut = { GestureRange:new{ ges = "hold", range = self.dimen } },
        Kaydir = { GestureRange:new{ ges = "swipe", range = self.dimen } },
    }
    self.sayfa = 1
    self:kur()
    self.dakika = function()
        local ust = UIManager._window_stack[#UIManager._window_stack]
        if ust and ust.widget == self then UIManager:setDirty(self, "ui", self.saat_yeri) end
        UIManager:scheduleIn(61 - tonumber(os.date("%S")), self.dakika)
    end
    UIManager:scheduleIn(61 - tonumber(os.date("%S")), self.dakika)
end
function Ekran:koy(w, x, y) self.parca[#self.parca + 1] = { w = w, x = x, y = y }; return w end
function Ekran:cizgi(x, y, w, renk, h) self.serit[#self.serit + 1] = { x, y, w, h or math.max(1, px(0.5)), renk or CIZGI } end
function Ekran:yer(x, y, w, h, dokun, tut, sessiz) -- sessiz: dokunma işareti çıkmaz (geri oku, saat satırı)
    self.yerler[#self.yerler + 1] = { x = x, y = y, w = w, h = h, dokun = dokun, tut = tut, sessiz = sessiz }
end
function Ekran:yazi(t, x, y, boy, en, renk, kalin)
    return self:koy(TextWidget:new{ text = t, face = Font:getFace("cfont", boy), padding = 0, max_width = en, fgcolor = renk or SIYAH, bold = kalin }, x, y)
end
function Ekran:bosalt()
    for _, p in ipairs(self.parca or {}) do p.w:free() end
    if self.saat then self.saat:free(); self.saat = nil end
    self.parca, self.serit, self.yerler, self.cerceve, self.dolgu = {}, {}, {}, {}, {}
end
function Ekran:geri() -- geri oku, dokunma yeri ve saat birlikte: her ekranda çıkış bulunsun
    local W, k = self.dimen.w, px(52)
    self:koy(IconWidget:new{ icon = "chevron.left", width = px(28), height = px(28) }, px(10), px(12))
    self:yer(0, 0, px(90), k + px(6), function() self:kapat() end, nil, true)
    self.saat = TextWidget:new{ text = "", face = Font:getFace("cfont", 16), bold = true, padding = 0, fgcolor = package.loaded["rm_ton"] or SOLUK }
    self.saat_yeri = Geom:new{ x = math.floor(W / 4), y = 0, w = math.floor(W / 2), h = k }
end
function Ekran:ust(baslik, alt, tut) -- "‹ Başlık", altında bir satır bilgi; Koleksiyon'daki ile aynı yerde
    local W, k = self.dimen.w, px(42)
    self.sade_ust = true
    self:koy(IconWidget:new{ icon = "chevron.left", width = px(26), height = px(26) }, px(10), px(48))
    self.saat_yeri = Geom:new{ x = 0, y = 0, w = W, h = px(36) }
    local x = px(SOL + 24)
    local b = self:yazi(baslik, x, k, 26, W - x - px(SOL), nil, true)
    self:yazi(alt, x, k + b:getSize().h, BOY.alt, W - x - px(SOL), KOYU)
    if tut then self:yer(px(90), px(36), W - px(90), px(UST_Y) - px(36), nil, tut) end
    self:yer(0, 0, px(90), px(UST_Y), function() self:kapat() end, nil, true)
end
function Ekran:alt(dugmeler)
    local W, y = self.dimen.w, self.dimen.h - px(ALT_Y)
    -- pencerelerdeki düğmeler gibi: yuvarlak köşeli; ikisi yan yanaysa sağdaki asıl iş, siyah
    local n, ara, h = #dugmeler, px(9), px(46)
    local en = math.floor((W - 2 * px(SOL) - ara * (n - 1)) / n)
    local dy = y + math.floor((px(ALT_Y) - h) / 2)
    for i, d in ipairs(dugmeler) do
        local x, dolu = px(SOL) + (i - 1) * (en + ara), d.dolu
        local w = self:yazi(d[1], 0, 0, BOY.dugme, en - px(16), dolu and Blitbuffer.COLOR_WHITE or nil)
        local p, s = self.parca[#self.parca], w:getSize()
        p.x, p.y = x + math.floor((en - s.w) / 2), dy + math.floor((h - s.h) / 2)
        if dolu then self.dolgu[#self.dolgu + 1] = { x, dy, en, h, SIYAH, 12 } else self.cerceve[#self.cerceve + 1] = { x, dy, en, h, 12 } end
        self:yer(math.floor(W * (i - 1) / n), y, math.floor(W / n), px(ALT_Y), d[2])
    end
end
function Ekran:sayfa_no(kac, dipte) -- dipte: altta düğme yok
    self.kac = math.max(1, kac)
    if self.kac < 2 then return end
    local W, y = self.dimen.w, self.dimen.h - px(dipte and 0 or ALT_Y) - px(34)
    local w = self:yazi(self.sayfa .. " / " .. self.kac, 0, 0, BOY.alt)
    local p = self.parca[#self.parca]
    p.x, p.y = math.floor((W - w:getSize().w) / 2), y + px(5)
    self:yer(0, y, math.floor(W / 2), px(34), function() self:cevir(-1) end)
    self:yer(math.floor(W / 2), y, math.ceil(W / 2), px(34), function() self:cevir(1) end)
end
local SATIR_H = 62
-- sayfalara böl ve çiz: { h, ciz(y) }
function Ekran:dok(t, y0, y1)
    local S, y = { {} }, y0
    for i, s in ipairs(t) do
        local gerek, j = s.h, i
        while t[j].baslik and t[j + 1] do j = j + 1; gerek = gerek + t[j].h end -- başlık, altındakiyle aynı sayfada kalsın
        if y + gerek > y1 and #S[#S] > 0 then S[#S + 1] = {}; y = y0 end
        s.y = y
        y = y + s.h
        table.insert(S[#S], s)
    end
    self.sayfa = math.max(1, math.min(self.sayfa, #S))
    for _, s in ipairs(S[self.sayfa]) do s.ciz(s.y) end
    return #S
end
function Ekran:ara_baslik(m)
    return { h = px(38), baslik = true, ciz = function(y)
        local w = self:yazi(m, px(SOL), 0, 14, nil, KOYU)
        self.parca[#self.parca].y = y + px(34) - w:getSize().h
    end }
end
-- iki satırlı madde: solda ad ve altı, sağda değer
function Ekran:satir(ad, alt, sag, dokun, soluk, oran)
    return { h = px(SATIR_H), ciz = function(y)
        local W, h, sol = self.dimen.w, px(SATIR_H), px(SOL)
        local r = self:yazi(sag, 0, 0, 19, math.floor(W * 0.45), soluk and SOLUK or SIYAH)
        local rp, rs = self.parca[#self.parca], r:getSize()
        rp.x, rp.y = W - sol - rs.w, y + math.floor((h - rs.h) / 2)
        local en = rp.x - sol - px(14)
        local a = self:yazi(ad, sol, 0, 21, en, soluk and KOYU or SIYAH)
        local ap = self.parca[#self.parca]
        if alt then
            local b = self:yazi(alt, sol, 0, 15, en, KOYU)
            local bp = self.parca[#self.parca]
            ap.y = y + math.floor((h - a:getSize().h - b:getSize().h) / 2)
            bp.y = ap.y + a:getSize().h
        else
            ap.y = y + math.floor((h - a:getSize().h) / 2)
        end
        self:cizgi(sol, y + h - math.max(1, px(0.5)), W - 2 * sol, CIZGI)
        if oran and oran > 0 then self:cizgi(sol, y + h - px(3), math.max(px(6), math.floor((W - 2 * sol) * math.min(1, oran))), SIYAH, px(3)) end
        self:yer(0, y, W, h, dokun)
    end }
end
function Ekran:cevir(n)
    local s = math.max(1, math.min(self.kac or 1, self.sayfa + n))
    if s ~= self.sayfa then self.sayfa = s; self:tazele() end
end
function Ekran:tazele(tur)
    self:kur()
    UIManager:setDirty(self, tur or "ui")
end
function Ekran:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, y
    bb:paintRect(x, y, self.dimen.w, self.dimen.h, Blitbuffer.COLOR_WHITE)
    for _, c in ipairs(self.dolgu) do bb:paintRoundedRect(x + c[1], y + c[2], c[3], c[4], c[5], px(c[6])) end
    for _, c in ipairs(self.cerceve) do bb:paintBorder(x + c[1], y + c[2], c[3], c[4], math.max(1, px(1)), SIYAH, px(c[5] or 6)) end
    for _, p in ipairs(self.parca) do p.w:paintTo(bb, x + p.x, y + p.y) end
    for _, c in ipairs(self.serit) do bb:paintRect(x + c[1], y + c[2], c[3], c[4], c[5]) end
    local ok, t = pcall(package.loaded["rm_durum_yazisi"] or function() return "" end)
    if ok and self.sade_ust then -- saat solda, pil sağda: ana sayfadaki yerlerinde
        local pil, a = package.loaded["rm_pil"], TextWidget:new{ text = t:match("^%d+:%d+") or t, face = Font:getFace("cfont", 16), bold = true,
            padding = 0, fgcolor = package.loaded["rm_ton"] or KOYU }
        a:paintTo(bb, x + px(SOL), y + px(7)); a:free()
        if pil then local p = pil(16); p:paintTo(bb, x + self.dimen.w - px(SOL) - p:getSize().w, y + px(7))
            if package.loaded["rm_wifi"] then package.loaded["rm_wifi"].ciz(bb, x + self.dimen.w - px(SOL) - p:getSize().w, y + px(7), p:getSize().h) end
            p:free() end
    elseif ok and t ~= "" and self.saat then
        local yeni, saat = package.loaded["rm_pil"], t:match("^%d+:%d+")
        local pil = yeni and saat and yeni(16) -- 2-a-pil.lua
        self.saat:setText(pil and saat or t)
        local s = self.saat:getSize()
        local en = s.w + (pil and px(14) + pil:getSize().w or 0)
        local xx, yy = x + math.floor((self.dimen.w - en) / 2), y + math.floor((px(52) - s.h) / 2)
        self.saat:paintTo(bb, xx, yy)
        if pil then pil:paintTo(bb, xx + s.w + px(14), yy); pil:free() end
    end
end
function Ekran:bul(ges, ne)
    for i = #self.yerler, 1, -1 do
        local r = self.yerler[i]
        if r[ne] and ges.pos.x >= r.x and ges.pos.x < r.x + r.w and ges.pos.y >= r.y and ges.pos.y < r.y + r.h then return r[ne], r end
    end
end
local function guvenle(f)
    local ok, hata = pcall(f)
    if not ok then logger.warn("listeler:", hata); bilgi("Listelerim açılamadı. Biraz sonra yeniden dene.") end
end
function Ekran:onDokun(_, ges)
    local f, r = self:bul(ges, "dokun")
    if f then
        local isaret = package.loaded["rm_bas"] -- 2-a-dokunma.lua
        local birak = isaret and not r.sessiz and isaret(r.x, r.y, r.w, r.h)
        guvenle(f)
        if birak then birak() end
    end
    return true
end
function Ekran:onBasiliTut(_, ges)
    local f = self:bul(ges, "tut")
    if f then guvenle(f) end
    return true
end
function Ekran:onKaydir(_, ges)
    if ges.direction == "west" or ges.direction == "north" then guvenle(function() self:cevir(1) end)
    elseif ges.direction == "south" then guvenle(function() if self.sayfa > 1 then self:cevir(-1) end end)
    elseif ges.direction == "east" then -- ilk sayfada sağa kaydırmak da geri götürür
        guvenle(function() if self.sayfa > 1 then self:cevir(-1) else self:kapat() end end)
    end
    return true
end
function Ekran:onClose() self:kapat(); return true end
function Ekran:kapat() UIManager:close(self, "ui") end
function Ekran:onCloseWidget()
    self.kapandi = true
    UIManager:unschedule(self.dakika)
    self:bosalt()
    if self.kapaninca then guvenle(self.kapaninca) end
end

package.loaded["rm_ekran"] = Ekran -- 2-bilgi.lua kullanır

-- 3) Yazı pencereleri --------------------------------------------------------------
local function sor(baslik, ilk, ipucu, dugme, bitince) -- tek satır; bitince true dönerse kapanır
    local d
    d = InputDialog:new{
        title = baslik, input = ilk or "", input_hint = ipucu or "",
        width = math.floor(Screen:getWidth() * 0.94),
        buttons = { {
            { text = "Vazgeç", id = "close", callback = function() UIManager:close(d) end },
            { text = dugme, is_enter_default = true, callback = function()
                local t = kirp(d:getInputText():gsub("%s+", " "))
                if t ~= "" then guvenle(function() if bitince(t) then UIManager:close(d) end end) end
            end },
        } },
    }
    UIManager:show(d)
    d:onShowKeyboard()
end
local function secenekler(baslik, liste) -- { yazı, işlev } satırları
    local d
    local b = {}
    for _, x in ipairs(liste) do
        b[#b + 1] = { { text = x[1], callback = function() UIManager:close(d); guvenle(x[2]) end } }
    end
    d = ButtonDialog:new{ title = baslik, title_align = "center", buttons = b }
    UIManager:show(d)
end
local function eminmi(t, dugme, f)
    UIManager:show(ConfirmBox:new{ text = t, ok_text = dugme, cancel_text = "Vazgeç", ok_callback = function() guvenle(f) end })
end

-- 4) Bir liste ------------------------------------------------------------------------
local Liste = Ekran:extend{}
function Liste:guncel() -- dosya bu arada Mac'te değiştiyse yeniden oku; değişmediyse true
    if self.l.damga == damga(self.l.yol) then return true end
    local l = oku(self.l.ad)
    if not l then self:kapat(); bilgi("Bu liste artık kartta yok."); return false end
    self.l = l
    self:tazele()
    return false
end
function Liste:kaydet()
    if not yaz(self.l) then self.l = oku(self.l.ad) or self.l end
    self:tazele()
end
function Liste:madde_yazisi(m)
    if self.l.tur == "iş" then -- "iş, kime, ne zaman": virgülden sonrası altta küçük
        local is, kalan = m.yazi:match("^([^,]+),%s+(.+)$")
        if is then return is, (kalan:gsub(",%s+", "  ·  ")) end
    end
    return m.yazi
end
function Liste:satirlar()
    local W, notlar = self.dimen.w, self.l.tur == "not"
    local yx = notlar and px(SOL) or px(56)
    local en = W - yx - px(SOL)
    local t, yuz = {}, Font:getFace("cfont", BOY.madde)
    for _, b in ipairs(self.l.bolumler) do
        if b.ad then
            local w = TextWidget:new{ text = buyuk(b.ad), face = Font:getFace("cfont", BOY.bolum), padding = 0, fgcolor = KOYU,
                max_width = W - 2 * px(SOL) }
            t[#t + 1] = { h = px(48), w = { w }, baslik = true, ciz = function(y)
                self:koy(w, px(SOL), y + px(44) - w:getSize().h)
                self:cizgi(px(SOL), y + px(46), W - 2 * px(SOL), SIYAH)
                self:yer(0, y, W, px(48), function() self:ekle(b.ad) end, function() self:bolum_menu(b) end)
            end }
        end
        for _, m in ipairs(b) do
            local yazi, alt = self:madde_yazisi(m)
            local renk = m.bitti and SOLUK or SIYAH
            local w = TextWidget:new{ text = yazi:gsub("\n", " ") .. "", face = yuz, padding = 0, fgcolor = renk }
            local tek = w:getSize().w <= en and not yazi:find("\n")
            if not tek then
                w:free()
                w = TextBoxWidget:new{ text = yazi, face = yuz, width = en, fgcolor = renk, line_height = 0.15,
                    height = px(BOY.madde * 1.3 * 6), height_adjust = true, height_overflow_show_ellipsis = true }
            end
            local a = alt and TextWidget:new{ text = alt, face = Font:getFace("cfont", BOY.alt), padding = 0, max_width = en,
                fgcolor = m.bitti and SOLUK or KOYU }
            local yh = w:getSize().h + (a and a:getSize().h or 0)
            local h = math.max(px(46), yh + px(16))
            t[#t + 1] = { h = h, w = { w, a }, ciz = function(y)
                local ust = y + math.floor((h - yh) / 2)
                self:koy(w, yx, ust)
                if a then self:koy(a, yx, ust + w:getSize().h) end
                if not notlar then
                    local k = px(26)
                    self:koy(IconWidget:new{ icon = m.bitti and "rm.kututik" or "rm.kutu", width = k, height = k },
                        px(SOL), tek and ust + math.floor((w:getSize().h - k) / 2) or ust)
                    if m.bitti and tek then self:cizgi(yx, ust + math.floor(w:getSize().h * 0.56), w:getSize().w, SOLUK, math.max(1, px(1))) end
                end
                self:cizgi(yx, y + h - math.max(1, px(0.5)), en)
                self:yer(0, y, W, h, function() self:dokunuldu(b, m) end, function() self:madde_menu(b, m) end)
            end }
        end
    end
    return t
end
function Liste:kur()
    self:bosalt()
    local l, notlar = self.l, self.l.tur == "not"
    local kalan, biten = say(l)
    local alt = ozet(l)
    if not notlar and biten > 0 and kalan > 0 then alt = alt .. ", " .. biten .. " bitti" end
    self:ust(l.ad, alt, function() self.sahip:liste_menu(l.ad, self) end)
    local y0, y1 = px(UST_Y), self.dimen.h - px(ALT_Y) - px(36)
    local sayfalar, y = { {} }, y0
    local t = self:satirlar()
    for i, s in ipairs(t) do
        -- bölüm başlığı sayfanın dibinde yalnız kalmasın
        local gerek = s.h + (s.baslik and t[i + 1] and not t[i + 1].baslik and t[i + 1].h or 0)
        if y + gerek > y1 and #sayfalar[#sayfalar] > 0 then sayfalar[#sayfalar + 1] = {}; y = y0 end
        s.y = y
        y = y + s.h
        table.insert(sayfalar[#sayfalar], s)
    end
    self.sayfa = math.max(1, math.min(self.sayfa, #sayfalar))
    for i, sy in ipairs(sayfalar) do
        for _, s in ipairs(sy) do
            if i == self.sayfa then s.ciz(s.y)
            else for _, w in pairs(s.w) do w:free() end end
        end
    end
    if kalan + biten == 0 then
        self:yazi(notlar and "İlk notunu yazmak için aşağıya dokun." or "Yazmak için “Ekle”ye ya da bir bölüme dokun.",
            px(SOL), y + px(16), BOY.alt, self.dimen.w - 2 * px(SOL), KOYU)
    end
    self:sayfa_no(#sayfalar)
    if notlar then
        self:alt{ { "＋  Yeni not", function() self:not_yaz() end } }
    else
        self:alt{ { "＋  Ekle", function() self:ekle() end }, { "Bitenleri sil", function() self:bitenleri_sil() end } }
    end
end
function Liste:dokunuldu(b, m)
    if self.l.tur == "not" then return self:not_yaz(b, m) end
    if not self:guncel() then return end
    m.bitti = not m.bitti or nil
    self:kaydet()
end
function Liste:cikar(b, m)
    for i, x in ipairs(b) do if x == m then table.remove(b, i); return i end end
end
function Liste:bitenleri_sil()
    if not self:guncel() then return end
    local _, biten = say(self.l)
    if biten == 0 then return bilgi("İşaretli madde yok.") end
    eminmi(biten .. " biten madde silinsin mi?", "Sil", function()
        if not self:guncel() then return end
        for _, b in ipairs(self.l.bolumler) do
            for i = #b, 1, -1 do if b[i].bitti then table.remove(b, i) end end
        end
        self:kaydet()
    end)
end
function Liste:bolum_bul(ad)
    for _, b in ipairs(self.l.bolumler) do if b.ad == ad then return b end end
    local b = { ad = ad }
    table.insert(self.l.bolumler, b)
    return b
end
function Liste:ekle(bolum)
    if not self:guncel() then return end
    local adl = {}
    for _, b in ipairs(self.l.bolumler) do if b.ad then adl[#adl + 1] = b.ad end end
    local secili = bolum
    if not secili then
        for _, a in ipairs(adl) do if a == self.son_bolum then secili = a end end
        secili = secili or adl[1]
    end
    local d
    local function ekle()
        local t = kirp(d:getInputText():gsub("%s+", " "))
        if t == "" then return end
        self:guncel()
        if not damga(self.l.yol) then return end
        table.insert(self:bolum_bul(secili), { yazi = t })
        self.son_bolum = secili
        d:setInputText("")
        self:kaydet()
    end
    local dugmeler, sira = {}, nil
    local function ad_yaz(a) return (a == secili and "✓ " or "") .. a end
    for i, a in ipairs(adl) do
        if (i - 1) % 3 == 0 then sira = {}; dugmeler[#dugmeler + 1] = sira end
        sira[#sira + 1] = { text = ad_yaz(a), id = "bolum" .. i, font_bold = false, callback = function()
            secili = a
            for j, x in ipairs(adl) do
                local dg = d.button_table:getButtonById("bolum" .. j)
                if dg then dg:setText(ad_yaz(x), dg.width) end
            end
            UIManager:setDirty(d, "ui")
        end }
    end
    dugmeler[#dugmeler + 1] = {
        { text = "Bitti", id = "close", callback = function() guvenle(ekle); UIManager:close(d) end },
        { text = "Ekle, sıradakini yaz", is_enter_default = true, callback = function() guvenle(ekle) end },
    }
    d = InputDialog:new{
        title = self.l.ad,
        input_hint = self.l.tur == "iş" and "İş, kime, ne zaman" or "Ne ekleyelim?",
        width = math.floor(Screen:getWidth() * 0.94),
        buttons = dugmeler,
    }
    UIManager:show(d)
    d:onShowKeyboard()
end
function Liste:madde_menu(b, m)
    if not self:guncel() then return end
    local yazi = m.yazi:gsub("\n", " ")
    if self.l.tur == "not" then
        local function sil() eminmi("Bu not silinsin mi?\n\n" .. (#yazi > 120 and yazi:sub(1, 120):gsub("[\194-\244]?[\128-\191]*$", "") .. "…" or yazi), "Sil", function()
            if self:guncel() then self:cikar(b, m); self:kaydet() end
        end) end
        if not package.loaded["rm_mail"] then return sil() end
        return secenekler(#yazi > 60 and yazi:sub(1, 60):gsub("[\194-\244]?[\128-\191]*$", "") .. "…" or yazi, {
            { "Mail at", function() mail_at(self.l.ad, m.yazi) end }, { "Sil", sil } })
    end
    local t = { { "Düzelt", function()
        sor("Düzelt", m.yazi, nil, "Kaydet", function(y)
            if self:guncel() then m.yazi = y; self:kaydet() end
            return true
        end)
    end } }
    if b[1] ~= m then
        t[#t + 1] = { "En üste al", function()
            if self:guncel() and self:cikar(b, m) then table.insert(b, 1, m); self:kaydet() end
        end }
    end
    for _, x in ipairs(self.l.bolumler) do
        if x.ad and x ~= b then
            t[#t + 1] = { "Taşı: " .. x.ad, function()
                if self:guncel() and self:cikar(b, m) then table.insert(x, m); self:kaydet() end
            end }
        end
    end
    t[#t + 1] = { "Sil", function() if self:guncel() and self:cikar(b, m) then self:kaydet() end end }
    secenekler(yazi, t)
end
local function bolum_adi(t) return (kirp((t:gsub("^#+%s*", "")))) end
function Liste:bolum_menu(b)
    if not self:guncel() then return end
    secenekler(b.ad, {
        { "Bölümün adını değiştir", function()
            sor("Bölümün adı", b.ad, nil, "Kaydet", function(y)
                y = bolum_adi(y)
                if y ~= "" and self:guncel() then b.ad = y; self:kaydet() end
                return true
            end)
        end },
        { "Yeni bölüm ekle", function() self:bolum_ekle() end },
        { "Bölümü sil", function()
            local function sil()
                if not self:guncel() then return end
                for i, x in ipairs(self.l.bolumler) do if x == b then table.remove(self.l.bolumler, i); break end end
                self:kaydet()
            end
            if #b == 0 then return sil() end
            eminmi("“" .. b.ad .. "” bölümü ve içindeki " .. #b .. " madde silinsin mi?", "Sil", sil)
        end },
    })
end
function Liste:bolum_ekle()
    sor("Yeni bölüm", "", "Örnek: Kasap", "Ekle", function(y)
        y = bolum_adi(y)
        if y ~= "" then self:guncel(); self:bolum_bul(y); self:kaydet() end
        return true
    end)
end
function Liste:not_yaz(b, m)
    if not self:guncel() then return end
    local ilk, d, kaydet = m and m.yazi or "", nil, nil
    local posta = package.loaded["rm_mail"] and { text = "Mail at", callback = function() kaydet(function(t) mail_at(self.l.ad, t) end) end } or nil
    d = InputDialog:new{
        title = m and "Not" or "Yeni not", input = ilk, input_hint = "Buraya yaz…",
        fullscreen = true, condensed = true, allow_newline = true,
        buttons = { {
            { text = "Vazgeç", id = "close", callback = function()
                if d:getInputText() == ilk then return UIManager:close(d) end
                eminmi("Yazdıkların kaydedilmesin mi?", "Kaydetme", function() UIManager:close(d) end)
            end },
            posta or { text = "Kaydet", callback = function() kaydet() end },
            posta and { text = "Kaydet", callback = function() kaydet() end } or nil,
        } },
    }
    kaydet = function(sonra)
                guvenle(function()
                    local t = kirp(("\n" .. d:getInputText()):gsub("\n%-%-%-+[ \t]*%f[\n%z]", "\n- - -"))
                    local ayni = self:guncel()
                    b = self.l.bolumler[1]
                    if m and ayni then
                        if t == "" then self:cikar(b, m) else m.yazi = t end
                    elseif t ~= "" then
                        table.insert(b, 1, { yazi = t })
                    end
                    UIManager:close(d)
                    self:kaydet()
                    if sonra then sonra(t) end
                end)
    end
    UIManager:show(d)
    d:onShowKeyboard()
end

-- 5) Listelerim (kartlar) -----------------------------------------------------------------
local Kartlar = Ekran:extend{}
local SIMGE = { ["Alışveriş"] = "rm.kututik", ["Yapılacaklar"] = "rm.kutu", ["İşler"] = "rm.liste", ["Notlar"] = "rm.not",
    ["Arapça öğreniyorum"] = "rm.sozluk", ["İngilizce öğreniyorum"] = "rm.sozluk", ["Kelimelerim"] = "rm.sozluk", ["Tefsir notlarım"] = "rm.not",
    ["Tefsir takibi"] = "rm.devam", ["Okuma takvimi"] = "rm.istatistik", ["Kelime oyunu"] = "rm.oyun", ["Tefsir yarışması"] = "rm.acikkitap" }
-- Öbür yamaların kartı bir satıra sığsın: kart çizilmez, yalnız adı, bilgisi ve dokununca yapacağı iş alınır
function Kartlar:kart_oku(k)
    local yazilar, sil, dokun, asil = {}, {}, nil, {}
    local gecici = { parca = {}, serit = {}, yerler = {}, cerceve = {}, dolgu = {} }
    function gecici.koy(g, w, x, y) sil[#sil + 1] = w; g.parca[#g.parca + 1] = { w = w, x = x, y = y }; return w end
    function gecici.yazi(g, t, ...) yazilar[#yazilar + 1] = t; return Ekran.yazi(g, t, ...) end
    function gecici.cizgi() end
    function gecici.yer(_, _, _, _, _, f) dokun = dokun or f end
    -- kart bu pencerenin kendisini alır (kitap açarken onu kapatır); yalnız çizim işlevleri o an için değişir
    for ad, v in pairs(gecici) do asil[ad] = rawget(self, ad); rawset(self, ad, v) end
    local ok, hata = pcall(k.kart, self, 0, 0, px(270), px(130))
    for ad in pairs(gecici) do rawset(self, ad, asil[ad]) end
    for _, w in ipairs(sil) do w:free() end
    if not ok then logger.warn("listeler, kart:", hata) end
    if yazilar[1] and dokun then return { ad = yazilar[1], alt = yazilar[2], dokun = dokun } end
end
function Kartlar:listeler()
    local t = {}
    for _, ad in ipairs(adlar()) do
        local l, ilk = oku(ad), nil
        if l then
            for _, b in ipairs(l.bolumler) do
                for _, m in ipairs(b) do
                    if not ilk and not m.bitti then ilk = l.tur == "iş" and m.yazi:match("^([^,]+),%s") or m.yazi:match("^[^\n]*") end
                end
            end
            t[#t + 1] = { ad = ad, alt = ozet(l) .. (ilk and "  ·  " .. ilk or ""), dokun = function() self:ac(ad) end, tut = function() self:liste_menu(ad) end }
        end
    end
    return t
end
function Kartlar:calismalar()
    local t, kelimelerim = {}, package.loaded["rm_kelimelerim"] -- 2-kelimelerim.lua
    for _, k in ipairs({ package.loaded["rm_arapca"] or kelimelerim or false, package.loaded["rm_ingilizce"] or false, package.loaded["rm_tefsir_notlari"] or false, package.loaded["rm_sure_takip"] or false, package.loaded["rm_takvim"] or false,
        (package.loaded["rm_yarisma"] or {})[1] or false, (package.loaded["rm_yarisma"] or {})[2] or false }) do
        if k and not (k.yok and k.yok()) then
            if k.kart then t[#t + 1] = self:kart_oku(k)
            elseif k == kelimelerim then
                local n = #k.ayir()
                t[#t + 1] = { ad = "Kelimelerim", alt = n > 0 and n .. " öğreniliyor" or "Boş", dokun = function() k.ac(function() self:tazele() end) end }
            end
        end
    end
    return t
end
function Kartlar:kur()
    self:bosalt()
    local W, H, k = self.dimen.w, self.dimen.h, px(SOL)
    local fm = self.fm
    if not self.cubuk and fm and package.loaded["rm_alt_cubuk"] then -- 2-remarkable.lua: ana sayfadaki sekmeler
        self.cubuk = package.loaded["rm_alt_cubuk"](fm, 3, function(i)
            if i == 3 then if self.sayfa ~= 1 then self.sayfa = 1; self:tazele() end return true end
            self:kapat()
        end)
    end
    self.sade_ust, self.saat_yeri = true, Geom:new{ x = 0, y = 0, w = W, h = px(36) }
    local function durum(pil) -- saat ve ada ışık penceresini, pil kendi penceresini açar (2-koleksiyon.lua gibi)
        return function() UIManager:nextTick(function() guvenle(function()
            local kutu, P = package.loaded["rm_pil_kutusu"], package.loaded["rm_pencere"]
            if pil and kutu and P then kutu(fm, P, px(32)) elseif fm and fm.menu then fm.menu:onShowMenu() end
        end) end) end
    end
    self:yer(0, 0, W - px(110), px(36), durum(), nil, true)
    self:yer(W - px(110), 0, px(110), px(36), durum(true), nil, true)
    local wf = package.loaded["rm_wifi"] -- 2-a-wifi.lua
    local ws, wg = nil, nil
    if wf then ws, wg = wf.yer(W, px(SOL)) end
    if ws then self:yer(ws, 0, wg - ws, px(36), function() wf.ac(fm) end, nil, true) end
    local geri = self.cubuk and 0 or px(24)
    if geri > 0 then -- sekmeler yoksa çıkış geri okuyla
        self:koy(IconWidget:new{ icon = "chevron.left", width = px(26), height = px(26) }, px(10), px(50))
        self:yer(0, 0, px(90), px(92), function() self:kapat() end, nil, true)
    end
    self:yazi("Listelerim", k + geri, px(44), 28, W - 2 * k - px(80) - geri, nil, true)
    local arti = self:yazi("＋", 0, 0, 26)
    local ap = self.parca[#self.parca]
    ap.x, ap.y = W - k - arti:getSize().w, px(63) - math.floor(arti:getSize().h / 2)
    self:yer(W - px(80), px(36), px(80), px(56), function() self:yeni() end)
    local bas, son = px(94), H - (self.cubuk and self.cubuk:getSize().h or 0)
    local yan = W > H
    local gruplar = { { "Listeler", self:listeler() }, { "Çalışmalarım", self:calismalar() } }
    -- satırlar sığıyorsa sayfaya yayılır; sığmıyorsa sayfalara bölünür. Yan tutarken iki sütun
    local bh, n, g = px(34), 0, 0
    for _, x in ipairs(gruplar) do
        if #x[2] > 0 then n = yan and math.max(n, #x[2]) or n + #x[2]; g = yan and 1 or g + 1 end
    end
    local sh = math.min(px(64), math.floor((son - bas - px(6) - g * bh) / math.max(1, n)))
    local dip = son
    if sh < px(50) then sh, dip = px(56), son - px(34) end
    local sutun, kac_sutun, y = 0, yan and 2 or 1, dip
    local en = math.floor((W - 2 * k - (yan and px(30) or 0)) / kac_sutun)
    local isler = {}
    for _, x in ipairs(gruplar) do
        if yan and sutun > 0 then y = dip end
        for i, s in ipairs(x[2]) do
            local ilk = i == 1
            if y + sh + (ilk and bh or 0) > dip then sutun, y = sutun + 1, bas end
            if ilk then isler[#isler + 1] = { sutun, y, baslik = x[1] }; y = y + bh end
            isler[#isler + 1] = { sutun, y, s = s, son = i == #x[2] }
            y = y + sh
        end
    end
    self.kac = math.max(1, math.ceil(sutun / kac_sutun))
    self.sayfa = math.max(1, math.min(self.sayfa, self.kac))
    for _, o in ipairs(isler) do
        if math.ceil(o[1] / kac_sutun) == self.sayfa then
            local x, sy = k + ((o[1] - 1) % kac_sutun) * (en + px(30)), o[2]
            if o.baslik then
                local w = self:yazi(o.baslik, x, 0, 15, en, KOYU)
                self.parca[#self.parca].y = sy + bh - px(4) - w:getSize().h
            else self:satir_ciz(o.s, x, sy, en, sh, o.son) end
        end
    end
    if self.kac > 1 then
        local w = self:yazi(self.sayfa .. " / " .. self.kac, 0, son - px(28), BOY.alt, nil, KOYU)
        self.parca[#self.parca].x = math.floor((W - w:getSize().w) / 2)
        self:yer(0, dip, math.floor(W / 2), son - dip, function() self:cevir(-1) end)
        self:yer(math.floor(W / 2), dip, math.ceil(W / 2), son - dip, function() self:cevir(1) end)
    end
end
function Kartlar:satir_ciz(s, x, y, en, h, son)
    local k = px(26)
    local yx = x + k + px(14)
    self:koy(IconWidget:new{ icon = SIMGE[s.ad] or "rm.liste", width = k, height = k, alpha = true }, x, y + math.floor((h - k) / 2))
    local ok = px(18)
    self:koy(IconWidget:new{ icon = "chevron.right", width = ok, height = ok, alpha = true }, x + en - ok, y + math.floor((h - ok) / 2))
    local yen = en - (yx - x) - ok - px(8)
    local a = self:yazi(s.ad, yx, 0, 20, yen, nil, true)
    local ap = self.parca[#self.parca]
    local b = self:yazi(s.alt or "", yx, 0, 15, yen, KOYU)
    local bp = self.parca[#self.parca]
    ap.y = y + math.floor((h - a:getSize().h - b:getSize().h) / 2)
    bp.y = ap.y + a:getSize().h
    if not son then self:cizgi(yx, y + h - math.max(1, px(0.5)), en - (yx - x)) end
    self:yer(x, y, en, h, s.dokun, s.tut)
end
function Kartlar:paintTo(bb, x, y)
    Ekran.paintTo(self, bb, x, y)
    if package.loaded["rm_ada"] then pcall(package.loaded["rm_ada"], bb, x, y, self.dimen.w) end
    if self.cubuk then self.cubuk:paintTo(bb, x, y + self.dimen.h - self.cubuk:getSize().h) end
end
function Kartlar:handleEvent(e) -- alt sekmeler
    if e.handler == "onGesture" and self.cubuk and self.cubuk:handleEvent(e) then return true end
    return InputContainer.handleEvent(self, e)
end
function Kartlar:onSetRotationMode() self:kapat() end -- ekran dönünce eski ölçüyle kalmasın
function Kartlar:ac(ad)
    local l = oku(ad)
    if not l then return self:tazele() end
    UIManager:show(Liste:new{ l = l, sahip = self, kapaninca = function() self:tazele() end }, "partial")
end
function Kartlar:yeni()
    local t = {}
    for _, s in ipairs(SABLON) do t[#t + 1] = { s.ad .. (#s.bolum > 0 and "  (" .. table.concat(s.bolum, ", ") .. ")" or ""), s } end
    t[#t + 1] = { "Boş liste", { bolum = {} } }
    local sec = {}
    for i, x in ipairs(t) do
        sec[i] = { x[1], function()
            local s = x[2]
            sor("Listenin adı", s.ad and not lfs.attributes(yol_yap(s.ad)) and s.ad or "", "Örnek: Bayram alışverişi", "Oluştur", function(ad)
                ad = ad_uygun(ad)
                if not ad or not yeni_liste(ad, s) then return false end
                self:tazele()
                UIManager:nextTick(function() guvenle(function() self:ac(ad) end) end)
                return true
            end)
        end }
    end
    secenekler("Hangi şablonla?", sec)
end
function Kartlar:liste_menu(ad, ekran) -- karta ya da listenin başlığına basılı tutunca
    local l = oku(ad)
    if not l then return self:tazele() end
    local t = { { "Listenin adını değiştir", function()
        sor("Listenin adı", ad, nil, "Kaydet", function(y)
            y = ad_uygun(y, ad)
            if not y then return false end
            if y == ad then return true end
            local ok, hata = os.rename(yol_yap(ad), yol_yap(y))
            if not ok then logger.warn("listeler, ad:", hata); bilgi("Ad değiştirilemedi. Başka bir ad dene."); return false end
            if ekran then ekran.l = oku(y) or ekran.l; ekran:tazele() else self:tazele() end
            return true
        end)
    end } }
    if ekran and l.tur ~= "not" then
        t[#t + 1] = { "Yeni bölüm ekle", function() ekran:bolum_ekle() end }
        t[#t + 1] = { "Bütün işaretleri kaldır", function()
            if not ekran:guncel() then return end
            for _, b in ipairs(ekran.l.bolumler) do for _, m in ipairs(b) do m.bitti = nil end end
            ekran:kaydet()
        end }
    end
    if package.loaded["rm_mail"] and mail_yazisi(l) ~= "" then
        table.insert(t, 1, { l.tur == "not" and "Bütün notları mail at" or "Mail at", function()
            local y = oku(ad)
            if y then mail_at(ad, mail_yazisi(y)) end
        end })
    end
    t[#t + 1] = { "Listeyi sil", function()
        eminmi("“" .. ad .. "” listesi içindekilerle birlikte silinsin mi?", "Sil", function()
            os.remove(yol_yap(ad))
            if ekran then ekran:kapat() else self:tazele() end
        end)
    end }
    secenekler(ad, t)
end

-- 6) Ana ekrandaki satır --------------------------------------------------------------------
local function goster(fc)
    hazirla()
    local kelimelerim = package.loaded["rm_kelimelerim"]
    if kelimelerim then guvenle(kelimelerim.hazirla) end
    UIManager:show(Kartlar:new{ fm = fc.ui or package.loaded["apps/filemanager/filemanager"] and package.loaded["apps/filemanager/filemanager"].instance, kapaninca = function() if fc.refreshPath then fc:refreshPath() end end }, "partial")
end
local genItemTable = FileChooser.genItemTable
function FileChooser:genItemTable(dirs, files, path, ...)
    local t = genItemTable(self, dirs, files, path, ...)
    if self.name == "filemanager" and path == KOK then
        local ok, hata = pcall(function()
            local n = lfs.attributes(KLASOR, "mode") == "directory" and #adlar() or #SABLON
            t[#t + 1] = { text = "Listelerim", path = KLASOR, attr = { mode = "directory" }, mandatory = n .. " liste",
                rm_listeler = true, rm_simge = "rm.liste", rm_alt = n .. " liste" }
        end)
        if not ok then logger.warn("listeler, ana ekran:", hata) end
    end
    return t
end
package.loaded["rm_listeler_ac"] = function(fc) guvenle(function() goster(fc) end) end -- 2-remarkable.lua, alt çubuk
local onMenuSelect, onMenuHold = FileChooser.onMenuSelect, FileChooser.onMenuHold
function FileChooser:onMenuSelect(oge, ...)
    if oge and oge.rm_listeler then guvenle(function() goster(self) end); return true end
    return onMenuSelect(self, oge, ...)
end
function FileChooser:onMenuHold(oge, ...)
    if oge and oge.rm_listeler then return true end
    return onMenuHold(self, oge, ...)
end

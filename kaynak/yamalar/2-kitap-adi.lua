-- Okurken, Kobo'nun kendi okuma sayfası gibi: üst ortada sûre ya da bölüm ve kaçıncı sayfası, alt ortada kitabın adı ve yüzdesi,
-- en altta ince ilerleme çizgisi. Üst ve alt boşluğu 2-okuma-ayari.lua açar. Boşluğu dar kitapta (çizgi roman) eski küçük yazı kalır:
-- harflerin üstündeki ve altındaki boş pay sayılmaz, harfin kendisi üst boşluğa ve ilk satırın üst payına sığar.
-- Kur'an ve tefsirlerde kitap adı sola, okunan sure sağa yazılır (.adds/arama/ayetler.sqlite, "bolum" tablosu; yükleyici/sure_sinir.py).
-- Ortaya dokununca üstte açılan bilgi (ad, yazar, yüzde, sayfa) da burada; 2-okuma-cubugu.lua gösterir. Kapatmak için bu dosyayı silin.
local KUCUK = { 16, 15, 14, 12, 11, 10, 9 } -- üst boşluğa sığan ilk boy kullanılır; hiçbiri sığmazsa yazılmaz
local TASMA = 1.5 -- satır yüksekliği boşluğun en çok bu kadar katı olabilir (fazlası harfin boş payıdır)
local IRI, IRI_EN = 20, 0.86        -- iri yazının boyu; en fazla genişliği (ekranın oranı)
local EN = 0.7                   -- küçük adın en fazla genişliği (ekranın oranı); uzunu "…" ile kısalır
local BOY = { ad = { 23, 20, 17 }, yazar = 16, yuzde = 19, sayfa = 15 }
local YUKSEK, KENAR = 74, 20     -- üstte açılan bilginin yüksekliği, yan boşluğu

local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local ReaderUI = require("apps/reader/readerui")
local TextWidget = require("ui/widget/textwidget")
local Widget = require("ui/widget/widget")
local logger = require("logger")
local Screen = Device.screen
local SIYAH = Blitbuffer.COLOR_BLACK
local KOYU = Blitbuffer.COLOR_GRAY_4 or SIYAH
local function px(n) return Screen:scaleBySize(n) end
local function yazi(t, boy, renk, en, kalin)
    return TextWidget:new{ text = t, face = Font:getFace("cfont", boy), fgcolor = renk, max_width = en, bold = kalin, padding = 0 }
end
local function kitap_adi(ui)
    local ad = ui.doc_props and ui.doc_props.display_title
    return ad and ad ~= "" and ad or nil
end

-- sayfadaki sure: bu sayfada başlayan ilk sure, yoksa süren sure; sure değilse (önsöz, sözlük) nil
local function sinirlar(ui)
    if ui._rm_sinir ~= nil then return ui._rm_sinir end
    ui._rm_sinir = false
    local a = package.loaded["rm_ayet"] -- 2-tefsir.lua
    if not a or require("libs/libkoreader-lfs").attributes(a.dizin, "mode") ~= "file" then return false end
    local t = {}
    for _, r in ipairs(a.sorgula("SELECT b.yer, b.sure, s.ad FROM bolum_kitap k JOIN bolum b ON b.kitap = k.kitap LEFT JOIN sure s ON s.no = b.sure WHERE k.acilan = ? ORDER BY b.no;", ui.document.file)) do
        local n, yol = tostring(r[1]):match("^(%d+)/?(.*)$")
        t[#t + 1] = { xp = "/body/DocFragment[" .. n .. "]/body" .. (yol ~= "" and "/" .. yol or ""), ad = (tonumber(r[2]) or 0) > 0 and r[3] or nil }
    end
    if #t > 0 then ui._rm_sinir = t end
    return ui._rm_sinir
end
local function sure_bul(ui)
    local t = sinirlar(ui)
    if not t then return end
    local doc, sayfa = ui.document, ui.view.footer.pageno
    local yer = sayfa .. "/" .. (doc.getPageCount and doc:getPageCount() or 0) -- yazı boyu değişince sayfa sayısı da değişir
    if t.yer == yer then return t.ad end
    local a, b = 0, #t -- bu sayfadan önce başlayan son bölüm
    while a < b do
        local o = math.ceil((a + b) / 2)
        if doc:getPageFromXPointer(t[o].xp) < sayfa then a = o else b = o - 1 end
    end
    local ad, i = a > 0 and t[a].ad or nil, a + 1
    while t[i] and doc:getPageFromXPointer(t[i].xp) == sayfa do
        ad = t[i].ad
        if ad then break end
        i = i + 1
    end
    t.yer, t.ad = yer, ad
    -- sûrenin kaçıncı sayfası: aynı sûrenin art arda gelen parçaları birlikte sayılır
    t.kac, t.hepsi = nil, nil
    if ad then
        if not (t[i] and t[i].ad == ad) then i = a end
        local ilk, son = i, i
        while ilk > 1 and t[ilk - 1].ad == ad do ilk = ilk - 1 end
        while t[son + 1] and t[son + 1].ad == ad do son = son + 1 end
        local bas = doc:getPageFromXPointer(t[ilk].xp)
        local bit = t[son + 1] and doc:getPageFromXPointer(t[son + 1].xp) or doc:getPageCount() + 1
        t.hepsi = math.max(1, bit - bas)
        t.kac = math.max(1, math.min(t.hepsi, sayfa - bas + 1))
    end
    return ad
end
local function sure_adi(ui) -- hata olursa yalnız kitap adı yazılır
    if ui._rm_sinir == false then return end
    local ok, ad = pcall(sure_bul, ui)
    if ok then return ad and ad .. " Sûresi" end
    ui._rm_sinir = false
    logger.warn("kitap adı, sure:", ad)
end

-- çizgi roman gibi bütün sayfaları resim olan kitap mı: kitap yüklendikten sonra sorulur
local function resimli(ui)
    if ui._rm_resimli == nil then
        if (ui.document.file or ""):find("izgi Roman", 1, true) then ui._rm_resimli = true; return true end
        if not ui.document._loaded then return end -- daha yüklenmemiş kitabın içini okumak KOReader'ı çökertir (pcall tutamaz)
        local ok, t = pcall(function() return ui.document:getDocumentFileContent("OEBPS/content.opf") end)
        ui._rm_resimli = ok and type(t) == "string" and t:find("pre-paginated", 1, true) ~= nil
    end
    return ui._rm_resimli
end
package.loaded["rm_resimli"] = resimli -- 2-okuma-ayari.lua

-- üst satır: "Necm Sûresi · 4 / 6"; sûresi olmayan kitapta bölüm adı
local function ust_satir(ui)
    local sayfa = ui.view.footer.pageno
    local ad = sure_adi(ui)
    if ad then
        local t = ui._rm_sinir
        return ad, t and t.hepsi and t.kac .. " / " .. t.hepsi
    end
    local toc = ui.toc
    if not toc or not sayfa then return end
    ad = toc:getTocTitleByPage(sayfa)
    if not ad or ad == "" then return end
    local hepsi, once = toc:getChapterPageCount(sayfa), toc:getChapterPagesDone(sayfa)
    return ad, hepsi and once and math.min(once + 1, hepsi) .. " / " .. hepsi
end
package.loaded["rm_bolum_kalan"] = function(ui) -- 2-okuma-cubugu.lua: bölümün (ya da sûrenin) bitmesine kaç sayfa var, bu sayfa da içinde
    local ad, s = ust_satir(ui)
    local kac, hepsi = (s or ""):match("^(%d+) / (%d+)$")
    if ad and kac then return hepsi - kac + 1 end
end
local function yuzde(ui)
    local f = ui.view.footer
    if f.pageno and f.pages and f.pages > 0 then return "%" .. math.floor(f.pageno / f.pages * 100 + 0.5) end
end
local satir_boyu
local function iri_sigar(ayar)
    if not satir_boyu then
        local w = yazi("Ağ", IRI, KOYU)
        satir_boyu = w:getSize().h
        w:free()
    end
    return math.min(px(ayar.t_page_margin or 0), px(ayar.b_page_margin or 0)) >= satir_boyu
end
local function iri_mi(ui) -- üst ve alt boşluk iri yazıya yetiyor mu
    local ayar = ui.document and ui.document.configurable
    return ayar and ui.rolling and ui.view and ui.view.view_mode == "page" and ayar.status_line ~= 0 and kitap_adi(ui) and iri_sigar(ayar) or false
end
-- alttaki KOReader yazısı kalkar (yerini bizimki alır), çizgisi bütün genişliğe uzar ve incelir
local okt, ReaderFooter = pcall(require, "apps/reader/modules/readerfooter")
if okt and type(ReaderFooter) == "table" and ReaderFooter.applyFooterMode then
    local init, uygula = ReaderFooter.init, ReaderFooter.applyFooterMode
    function ReaderFooter:init(...)
        pcall(function()
            if G_reader_settings:isTrue("rm_ince_cizgi") then return end
            local a = G_reader_settings:readSetting("footer")
            if a then a.progress_style_thick_height = 4; G_reader_settings:saveSetting("rm_ince_cizgi", true) end
        end)
        return init(self, ...)
    end
    function ReaderFooter:applyFooterMode(...)
        local r = uygula(self, ...)
        local asil = self.genFooterText
        self.genFooterText = function(f, ...)
            if f.ui and iri_mi(f.ui) or G_reader_settings:readSetting("rm_alt_yazi") == "bos" then return "" end
            return asil and asil(f, ...) or ""
        end
        return r
    end
end

-- 1) okurken
-- ad uzunsa "…" ile kısalır, yanındaki sayı hep görünür
local Iri = Widget:extend{}
function Iri:koy(ad, sayi, en)
    local anahtar = (ad or "") .. "|" .. (sayi or "") .. "|" .. en
    if self.anahtar == anahtar then return end
    self:birak()
    self.anahtar = anahtar
    if sayi then self.s = yazi(ad and ad ~= "" and "  ·  " .. sayi or sayi, IRI, KOYU) end
    if ad and ad ~= "" then self.w = yazi(ad, IRI, KOYU, en - (self.s and self.s:getSize().w or 0)) end
end
function Iri:birak()
    if self.w then self.w:free() end
    if self.s then self.s:free() end
    self.w, self.s, self.anahtar = nil, nil, nil
end
function Iri:ortala(bb, x, y, en, boy)
    local a, b = self.w and self.w:getSize() or { w = 0, h = 0 }, self.s and self.s:getSize() or { w = 0, h = 0 }
    local xx, yy = x + math.floor((en - a.w - b.w) / 2), y + math.floor((boy - math.max(a.h, b.h)) / 2)
    if self.w then self.w:paintTo(bb, xx, yy) end
    if self.s then self.s:paintTo(bb, xx + a.w, yy) end
end
local Kucuk = Widget:extend{}
function Kucuk:iri_ciz(bb, x, y, ayar, ad)
    local ui, en = self.kitap, Screen:getWidth()
    self.ust, self.alt = self.ust or Iri:new{}, self.alt or Iri:new{}
    local genis = math.floor(en * IRI_EN)
    local ok, bolum, kac = pcall(ust_satir, ui)
    if not ok then bolum, kac = nil, nil end
    local ustte, altta = G_reader_settings:readSetting("rm_ust_yazi"), G_reader_settings:readSetting("rm_alt_yazi") -- 2-okuma-sayfasi.lua
    if ustte == "bos" then bolum, kac = nil, nil elseif ustte == "ad" then kac = nil end
    self.ust:koy(bolum and bolum:gsub("%s+", " ") or nil, kac or nil, genis)
    self.ust:ortala(bb, x, y, en, px(ayar.t_page_margin))
    local donus = ui.rm_kaldigim -- 2-kaldigim-yer.lua: "Kaldığın yere dön" düğmesi aynı yerde durur, yazı altına girmesin
    if donus and donus:gorunur() then return end
    local f = ui.view.footer
    if altta == "bos" then return end
    if altta == "sayfa" then self.alt:koy(nil, f.pageno and f.pages and f.pageno .. " / " .. f.pages, genis)
    else self.alt:koy(altta ~= "yuzde" and ad or nil, yuzde(ui), genis) end
    local cizgi = ui.view.footer_visible and f.getHeight and f:getHeight() or 0
    local boy = px(ayar.b_page_margin)
    self.alt:ortala(bb, x, y + Screen:getHeight() - cizgi - boy, en, boy)
end
function Kucuk:hazirla(ad, sure, boy, en)
    local anahtar = ad .. "|" .. (sure or "") .. "|" .. boy .. "|" .. en
    if self.anahtar == anahtar then return end
    self:birak()
    self.anahtar = anahtar
    for _, b in ipairs(KUCUK) do
        local s = sure and yazi(sure, b, KOYU, math.floor(en * 0.5))
        local w = yazi(ad, b, KOYU, s and en - s:getSize().w - px(24) or math.floor(en * EN))
        if w:getSize().h <= boy * TASMA then self.w, self.s = w, s; return end
        w:free()
        if s then s:free() end
    end
end
function Kucuk:birak()
    if self.w then self.w:free() end
    if self.s then self.s:free() end
    self.w, self.s, self.anahtar = nil, nil, nil
    if self.ust then self.ust:birak() end
    if self.alt then self.alt:birak() end
end
function Kucuk:ciz(bb, x, y)
    local ui = self.kitap
    local ayar = ui.document and ui.document.configurable
    if not ui.rolling or not ayar or ui.view.view_mode ~= "page" then return end
    if ayar.status_line == 0 then return end -- KOReader'ın kendi üst çubuğu açıksa üstüne yazma
    if ui.view.footer.pageno == 1 then return end -- kapak sayfası
    local ad = kitap_adi(ui)
    if not ad then return end
    if iri_mi(ui) then return self:iri_ciz(bb, x, y, ayar, ad) end
    if G_reader_settings:readSetting("rm_ust_yazi") == "bos" then return end
    local en, bosluk = Screen:getWidth(), px(ayar.t_page_margin or 0)
    local sure = sure_adi(ui)
    local yan = ayar.h_page_margins or {}
    local sol, sag = px(yan[1] or 10), px(yan[2] or 10)
    self:hazirla(ad, sure, bosluk, sure and en - sol - sag or en)
    if not self.w then return end
    local s = self.w:getSize()
    local yy = y + (s.h <= bosluk and math.floor((bosluk - s.h) / 2) or -math.floor(s.h * 0.08))
    if not self.s then self.w:paintTo(bb, x + math.floor((en - s.w) / 2), yy); return end
    self.w:paintTo(bb, x + sol, yy)
    self.s:paintTo(bb, x + en - sag - self.s:getSize().w, yy)
end
function Kucuk:paintTo(bb, x, y)
    if self.bozuk or package.loaded["rm_kucuk_sayfa"] then return end
    local ok, hata = pcall(self.ciz, self, bb, x, y)
    if not ok then self.bozuk = true; logger.warn("kitap adı:", hata) end
end

-- Kitap arkada düzenlenirken sol üstte çıkan simge adın üstüne biniyordu; gösterilmez
local okf, ReaderFlipping = pcall(require, "apps/reader/modules/readerflipping")
if okf and type(ReaderFlipping) == "table" and ReaderFlipping.getRollingRenderingStateIconWidget then
    function ReaderFlipping:getRollingRenderingStateIconWidget() end
end

local init = ReaderUI.init
function ReaderUI:init(...)
    local sonuc = init(self, ...)
    local ok, hata = pcall(function()
        if self.rolling and self.view then
            self.rm_kucuk_ad = Kucuk:new{ kitap = self }
            self.view:registerViewModule("rm_kitap_adi", self.rm_kucuk_ad)
        end
    end)
    if not ok then logger.warn("kitap adı kurulamadı:", hata) end
    return sonuc
end
local onClose = ReaderUI.onClose
function ReaderUI:onClose(...)
    if self.rm_kucuk_ad then self.rm_kucuk_ad:birak() end
    return onClose(self, ...)
end

-- 2) ortaya dokununca
local Ust = Widget:extend{ name = "rm_kitap_bilgisi" }
function Ust:init()
    local ui, en, k = self.kitap, Screen:getWidth(), px(KENAR)
    self.dimen = Geom:new{ x = 0, y = 0, w = en, h = px(YUKSEK) }
    self.sol, self.sag = {}, {}
    local f = ui.view.footer
    local sayfa, hepsi = f.pageno, f.pages
    if sayfa and hepsi and hepsi > 0 then
        self.sag = { yazi("%" .. math.floor((f.percent_finished or sayfa / hepsi) * 100 + 0.5), BOY.yuzde, SIYAH),
            yazi(sayfa .. " / " .. hepsi, BOY.sayfa, KOYU) }
    end
    local sag_en = 0
    for _, w in ipairs(self.sag) do sag_en = math.max(sag_en, w:getSize().w) end
    local yer = en - 3 * k - sag_en
    for i, b in ipairs(BOY.ad) do
        local w = yazi(kitap_adi(ui) or "", b, SIYAH, i == #BOY.ad and yer or nil, true)
        if i == #BOY.ad or w:getSize().w <= yer then self.sol[1] = w; break end
        w:free()
    end
    local yazar = ui.doc_props and ui.doc_props.authors
    if yazar and yazar ~= "" and yazar ~= "Unknown" then
        self.sol[2] = yazi((yazar:gsub("%s*\n%s*", ", ")), BOY.yazar, KOYU, yer)
    end
end
function Ust:getSize() return self.dimen end
function Ust:paintTo(bb, x, y)
    local d, k, i = self.dimen, px(KENAR), math.max(1, px(0.8))
    d.x, d.y = x, y
    bb:paintRect(x, y, d.w, d.h, Blitbuffer.COLOR_WHITE)
    bb:paintRect(x, y + d.h - i, d.w, i, SIYAH)
    for no, sira in ipairs({ self.sol, self.sag }) do
        local h = 0
        for _, w in ipairs(sira) do h = h + w:getSize().h end
        local yy = y + math.floor((d.h - i - h) / 2)
        for _, w in ipairs(sira) do
            local s = w:getSize()
            w:paintTo(bb, no == 1 and x + k or x + d.w - k - s.w, yy)
            yy = yy + s.h
        end
    end
end
function Ust:onCloseWidget()
    for _, sira in ipairs({ self.sol, self.sag }) do for _, w in ipairs(sira) do w:free() end end
end
package.loaded["rm_kitap_bilgisi"] = function(ui) return Ust:new{ kitap = ui } end
package.loaded["rm_kitap_adi"], package.loaded["rm_sure_adi"] = kitap_adi, sure_adi -- 2-okuma-cubugu.lua

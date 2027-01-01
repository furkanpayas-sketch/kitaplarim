-- Kitaplık ekranı: her zaman büyük kapaklar. Açılışta bütün kitaplar, son okuduğun en başta; başlığa dokununca konu seçilir.
-- Klasör listesi hiç görünmez. Üstte saat, şarj, büyük başlık ve arama; altta Ana sayfa, Koleksiyon, Listelerim, Sözlük.
-- Eski klasörlü görünüm: "tasarım/eski arayüz". Kapatmak için bu dosyayı silin.
-- Emniyet: KOReader üç kez üst üste açılışta çökerse yama kendini kapatır (koreader/rm_yama_sayac dosyası).
local KOK = "/mnt/onboard/Kitaplar"
local KOK_ADI = "Kitaplarım"
-- karttaki klasör adı -> ekranda görünen ad
local GORUNEN = package.loaded["rm_klasor_ad"] or {} -- 2-adlar.lua verir, her Kobo'da kendine göre

local DataStorage = require("datastorage")
local logger = require("logger")
local UIManager = require("ui/uimanager")
local sayac = DataStorage:getDataDir() .. "/rm_yama_sayac"
local function sayac_oku()
    local f = io.open(sayac, "r"); if not f then return 0 end
    local n = tonumber(f:read("*a") or "") or 0; f:close(); return n
end
local function sayac_yaz(n) local f = io.open(sayac, "w"); if f then f:write(tostring(n)); f:close() end end
local cokme = sayac_oku()
if cokme >= 3 then
    logger.warn("reMarkable yaması: açılışta çökme olduğu için kapalı; açmak için rm_yama_sayac dosyasını silin")
    return
end
sayac_yaz(cokme + 1)
UIManager:scheduleIn(10, function() os.remove(sayac) end)
local quit = UIManager.quit
function UIManager:quit(...) -- açılır açılmaz kapatmak (USB) çökme sayılmasın
    os.remove(sayac)
    return quit(self, ...)
end

local Blitbuffer = require("ffi/blitbuffer")
local BookList = require("ui/widget/booklist")
local BottomContainer = require("ui/widget/container/bottomcontainer")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local Event = require("ui/event")
local FileChooser = require("ui/widget/filechooser")
local FileManager = require("apps/filemanager/filemanager")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local IconButton = require("ui/widget/iconbutton")
local IconWidget = require("ui/widget/iconwidget")
local InputContainer = require("ui/widget/container/inputcontainer")
local LeftContainer = require("ui/widget/container/leftcontainer")
local LineWidget = require("ui/widget/linewidget")
local Menu = require("ui/widget/menu")
local TextBoxWidget = require("ui/widget/textboxwidget")
local ImageWidget = require("ui/widget/imagewidget")
local TextWidget = require("ui/widget/textwidget")
local TitleBar = require("ui/widget/titlebar")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local userpatch = require("userpatch")
local Screen = Device.screen
local function px(n) return Screen:scaleBySize(n) end
-- Yazı boyları (hepsi buradan) ve alt yazıların koyuluğu
local BOY = { klasor = 21, sayi = 16, kitap = 18, durum = 16, cubuk = 15, saat = 16, toplam = 20 }
local KOYU = Blitbuffer.COLOR_GRAY_4 or Blitbuffer.COLOR_BLACK

local function klasor_adi(yol)
    if yol == KOK then return KOK_ADI end
    local ad = (yol or ""):gsub("/+$", ""):match("([^/]+)$") or "/"
    ad = ad:gsub("^%d%d%s+", "")
    return GORUNEN[ad] or ad
end
local function kitap_adi(s)
    s = (s or ""):gsub("%.kepub%.epub$", ""):gsub("%.%w%w%w%w?$", ""):gsub("%.kepub$", "")
    return (s:gsub("%s*%- Kapak Tasarim$", ""):gsub("_", " "):gsub("%s+", " "))
end

-- Kitap sayısı: klasörün içindeki bütün kitaplar, alt klasörler (çizgi roman serileri) dahil.
-- Ana ekranda başlığın karşısında toplam, klasörlerin altında kendi sayıları. Ekran her yenilenişte yeniden sayılır.
local KITAP_UZANTI = { epub = true, pdf = true, cbz = true, cbr = true, cb7 = true, cbt = true, fb2 = true, mobi = true, azw3 = true, azw = true, djvu = true, txt = true, zip = true, doc = true, docx = true, rtf = true }
local sayilan = {}
local function say(yol, derin)
    if sayilan[yol] then return sayilan[yol] end
    local lfs, n = require("libs/libkoreader-lfs"), 0
    for ad in lfs.dir(yol) do
        if ad:sub(1, 1) ~= "." and not ad:find("%.sdr$") then
            if KITAP_UZANTI[(ad:match("%.(%w+)$") or ""):lower()] then
                n = n + 1
            elseif (derin or 0) < 5 and lfs.attributes(yol .. "/" .. ad, "mode") == "directory" then
                n = n + say(yol .. "/" .. ad, (derin or 0) + 1)
            end
        end
    end
    sayilan[yol] = n
    return n
end
-- Seri klasörünün kapağı: içindeki ilk kitap (2, 10'dan önce gelir)
local function ilk_kitap(yol)
    local en, anahtar
    for ad in require("libs/libkoreader-lfs").dir(yol) do
        if ad:sub(1, 1) ~= "." and KITAP_UZANTI[(ad:match("%.(%w+)$") or ""):lower()] then
            local k = ad:lower():gsub("%d+", function(n) return ("0"):rep(8 - #n) .. n end)
            if not anahtar or k < anahtar then en, anahtar = ad, k end
        end
    end
    return en and yol:gsub("/+$", "") .. "/" .. en
end
local function kitap_yazisi(yol) -- "663 kitap"; Kitaplar dışında ya da sayılamazsa nil
    yol = (yol or ""):gsub("/+$", "")
    if yol ~= KOK and yol:sub(1, #KOK + 1) ~= KOK .. "/" then return end
    local ok, n = pcall(say, yol)
    if not ok then return end
    local t = tostring(n)
    if n > 999 then t = t:sub(1, -4) .. "." .. t:sub(-3) end
    return t .. " kitap"
end

-- Seri: konunun içindeki klasör (Çizgi Roman ve Mizah / Büyülü Rüzgar)
local function seri_mi(yol)
    yol = (yol or ""):gsub("/+$", "")
    return yol:sub(1, #KOK + 1) == KOK .. "/" and yol:sub(#KOK + 2):find("/", 1, true) ~= nil
end
local function sira(ad) return (ad:lower():gsub("%d+", function(n) return ("0"):rep(8 - #n) .. n end)) end -- 2, 10'dan önce
-- "Büyülü Rüzgar 01 - Hayalet Kalesi - Yazar.kepub.epub" -> "Hayalet Kalesi", 1
local function sayi_adi(yol)
    local klasor, dosya = (yol or ""):match("^(.*)/([^/]+)$")
    if not klasor or not seri_mi(klasor) then return end
    dosya = dosya:gsub("%.%w+$", ""):gsub("%.kepub$", ""):gsub("_", " ")
    local no, ad = dosya:match("^.- (%d+) %- (.+) %- .+$")
    no = tonumber(no)
    if no and no < 1900 then return ad, no end
end
local function okuma(yol) -- hafif kopyası okunuyorsa onun durumu
    local harita = package.loaded["hafif_harita"]
    local hafif, b = type(harita) == "table" and harita[yol]
    if hafif then b = BookList.getBookInfo(hafif) end
    if not (b and b.been_opened) then b = BookList.getBookInfo(yol) end
    return b or {}
end

-- 0) Alt çubuk ---------------------------------------------------------------
local CUBUK_Y = 70 -- alt çubuğun yüksekliği
local function bas(...) -- 2-a-dokunma.lua: dokunulan yer bir an siyaha döner
    local f = package.loaded["rm_bas"]
    return f and f(...) or function() end
end
local Dugme = InputContainer:extend{}
function Dugme:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = self.height }
    self.ges_events = { TapSelect = { GestureRange:new{ ges = "tap", range = self.dimen } } }
    self[1] = CenterContainer:new{ dimen = Geom:new{ w = self.width, h = self.height },
        VerticalGroup:new{ align = "center",
            IconWidget:new{ icon = self.icon, width = px(32), height = px(32) },
            VerticalSpan:new{ width = px(3) },
            TextWidget:new{ text = self.text, face = Font:getFace("cfont", BOY.cubuk), max_width = self.width, padding = 0 },
        } }
end
function Dugme:onTapSelect()
    local d = self.dimen
    local birak = bas(d.x + px(5), d.y + px(3), d.w - px(10), d.h - px(6))
    UIManager:nextTick(function()
        local ok, hata = pcall(self.callback)
        birak()
        if not ok then logger.warn("reMarkable yaması, alt çubuk:", self.text, hata) end
    end)
    return true
end
local function cubuk_yap(dugmeler)
    local cizgi, w = math.max(1, px(0.8)), Screen:getWidth()
    local sira = HorizontalGroup:new{ align = "center" }
    for i, x in ipairs(dugmeler) do
        local en = math.floor(w * i / #dugmeler) - math.floor(w * (i - 1) / #dugmeler)
        table.insert(sira, Dugme:new{ icon = x[1], text = x[2], callback = x[3], width = en, height = px(CUBUK_Y) - cizgi })
    end
    return VerticalGroup:new{ align = "left",
        LineWidget:new{ dimen = Geom:new{ w = w, h = cizgi }, background = Blitbuffer.COLOR_BLACK }, sira }
end
package.loaded["rm_cubuk"] = cubuk_yap -- 2-okuma-cubugu.lua kullanır
-- Alt sekmeler: seçili olan siyah ve kalın, öbürleri gri
local function yan_mi() return Screen:getWidth() > Screen:getHeight() end -- yan tutunca kapaklara yer kalsın
local Sekme = InputContainer:extend{}
function Sekme:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = self.height }
    self.ges_events = { TapSelect = { GestureRange:new{ ges = "tap", range = self.dimen } } }
    local yan = yan_mi()
    self[1] = CenterContainer:new{ dimen = Geom:new{ w = self.width, h = self.height },
        (yan and HorizontalGroup or VerticalGroup):new{ align = "center",
            IconWidget:new{ icon = self.icon, width = px(yan and 24 or 28), height = px(yan and 24 or 28) },
            yan and HorizontalSpan:new{ width = px(8) } or VerticalSpan:new{ width = px(2) },
            TextWidget:new{ text = self.text, face = Font:getFace("cfont", 13), bold = self.secili, max_width = self.width - (yan and px(40) or 0), padding = 0,
                fgcolor = self.secili and Blitbuffer.COLOR_BLACK or KOYU },
        } }
end
Sekme.onTapSelect = Dugme.onTapSelect
local function alt_cubuk(fm, secili, once) -- once(i): başka ekrandaysa dokunmadan önce kapatılır; true dönerse iş bitmiştir
    local l = {
        { "rm.ev", "Ana sayfa", function()
            local fc = fm.file_chooser
            if fc.path ~= KOK then fc:changeToPath(KOK) end
            if fc.page ~= 1 then fc:onGotoPage(1) end
        end },
        { "rm.raf", "Koleksiyon", function() fm.collections:onShowCollList() end },
        { "rm.sozluk", "Sözlük", function() fm.dictionary:onShowDictionaryLookup() end },
    }
    if package.loaded["rm_listeler_ac"] then -- 2-listeler.lua
        table.insert(l, 3, { "rm.liste", "Listelerim", function() package.loaded["rm_listeler_ac"](fm.file_chooser) end })
    end
    local w, cizgi = Screen:getWidth(), math.max(1, px(0.5))
    local sira = HorizontalGroup:new{ align = "center" }
    for i, x in ipairs(l) do
        local en = math.floor(w * i / #l) - math.floor(w * (i - 1) / #l)
        table.insert(sira, Sekme:new{ icon = x[1], text = x[2], callback = once and function() if not once(i) then x[3]() end end or x[3], secili = i == (secili or 1), width = en, height = px(yan_mi() and 42 or 60) })
    end
    return VerticalGroup:new{ align = "left",
        LineWidget:new{ dimen = Geom:new{ w = w, h = cizgi }, background = Blitbuffer.COLOR_LIGHT_GRAY or Blitbuffer.COLOR_GRAY }, sira }
end

package.loaded["rm_alt_cubuk"] = alt_cubuk -- 2-koleksiyon.lua

-- 1) Üst çubuk ---------------------------------------------------------------
local SIMGE, BOSLUK, KENAR = 32, 10, 18

local function durum_yazisi()
    if G_reader_settings:isTrue("rm_saat_gizli") then return "" end
    local pd = Device:getPowerDevice()
    local n = pd:getCapacity()
    return os.date("%H:%M") .. "   " .. pd:getBatterySymbol(pd:isCharged(), pd:isCharging(), n) .. " %" .. n
end
package.loaded["rm_durum_yazisi"] = durum_yazisi -- 2-listeler.lua kullanır

-- Konu penceresi: başlığa dokununca alttan açılır. Konular, Koleksiyon ekranındaki başlıklardır.
local function konular()
    local lfs, t = require("libs/libkoreader-lfs"), {}
    for ad in lfs.dir(KOK) do
        if ad:sub(1, 1) ~= "." and not ad:find("%.sdr$") and lfs.attributes(KOK .. "/" .. ad, "mode") == "directory" then t[#t + 1] = ad end
    end
    table.sort(t)
    return t
end
local sayfa_git, kitap_sayisi -- aşağıda
local function konu_sec(fm)
    local P = package.loaded["rm_pencere"] -- 2-pencere.lua
    local fc = fm.file_chooser
    if not P then fc:changeToPath(KOK); return end
    sayilan = {}
    local yan = yan_mi() -- yan ekranda iki sütun
    local ara = px(36)
    local en, p = yan and math.floor((P.en() - ara) / 2) or P.en(), P.pencere{ ui = fm, name = "rm_konular" }
    local l = { { ad = "Bütün kitaplar", yol = KOK } }
    pcall(function() -- Koleksiyon ekranındaki başlıkların aynısı: aynı ad, aynı sıra
        local R, k = require("readcollection"), {}
        for ad, kitaplar in pairs(R.coll) do
            local n = 0
            for _ in pairs(kitaplar) do n = n + 1 end
            if n > 0 or ad ~= R.default_collection_name then
                k[#k + 1] = { ad = fm.collections:getCollectionTitle(ad), kol = ad, yol = "", n = n, sira = (R.coll_settings[ad] or {}).order or 0 }
            end
        end
        table.sort(k, function(x, y) if x.sira ~= y.sira then return x.sira < y.sira end return x.kol < y.kol end)
        for _, x in ipairs(k) do l[#l + 1] = x end
    end)
    if #l == 1 then -- koleksiyon hiç yoksa karttaki klasörler
        for _, ad in ipairs(konular()) do
            local yol = KOK .. "/" .. ad
            if say(yol) > 0 then l[#l + 1] = { ad = klasor_adi(yol), yol = yol } end
        end
    end
    local yz = package.loaded["rm_yazarlar"] -- 2-yazarlar.lua
    if yz then table.insert(l, 2, { ad = "Yazarlar", yol = "", ozel = function() yz.ac(fm) end }) end
    -- Pencere ilk kapak sırasının altında başlar, kitaplar görünür kalır; sığmayan konular sağdaki çubukla kayar
    local H, sutun = Screen:getHeight(), yan and 2 or 1
    local iyi, sinir = pcall(function() return package.loaded["rm_satirlar"]() end)
    local yer = H - (iyi and sinir and sinir[2] or math.floor(H / 2)) - px(24 + 16)
    if #l > 3 * sutun * math.floor(yer / px(50)) then yer = H - px(92 + 40) end -- başlık çoksa pencere üst bölümün altına kadar uzar, az sayfa çevrilir
    local kac = math.max(4, math.floor(yer / px(50))) -- bir sütunda satır
    kac = math.min(kac, math.ceil(#l / sutun))
    local boy = math.min(px(58), math.max(px(46), math.floor(yer / kac)))
    local bir = kac * sutun -- bir sayfada konu
    p.page, p.page_num = 1, math.ceil(#l / bir)
    local kayar = p.page_num > 1 and package.loaded["rm_kaydirma"]
    if kayar then en = en - math.floor(px(24) / sutun) end -- çubuğa yer
    for i, x in ipairs(l) do
        x.secili = not x.kol and not x.ozel and (fc.path == x.yol or fc.path:sub(1, #x.yol + 1) == x.yol .. "/" and x.yol ~= KOK)
        if x.secili then p.page = math.ceil(i / bir) end -- bulunduğun konu görünsün
    end
    local function doldur()
        local kol = {}
        for s = 1, sutun do
            kol[s] = VerticalGroup:new{ align = "left" }
            for k = 1, kac do
                local i = (p.page - 1) * bir + (s - 1) * kac + k
                local x = l[i]
                table.insert(kol[s], x and P.satir{ text = x.ad, sag = x.ozel and "" or tostring(x.kol and x.n or say(x.yol) + (i == 1 and package.loaded["rm_yeni"] and #package.loaded["rm_yeni"].dis() or 0)), secili = x.secili,
                    width = en, height = boy, son = k == kac or i == #l, callback = function()
                        p:kapat()
                        if x.ozel then return x.ozel() end
                        if x.kol then
                            local C = fm.collections
                            C:onShowColl(x.kol)
                            local m = C.booklist_menu
                            if m then m.onReturn = function() if C.booklist_menu then C.booklist_menu.close_callback() end end end -- geri: ana sayfa
                            return
                        end
                        if fc.path ~= x.yol then fc:changeToPath(x.yol) end
                        if fc.page ~= 1 then fc:onGotoPage(1) end
                    end } or VerticalSpan:new{ width = boy }) -- son sayfada pencere küçülmesin
            end
        end
        p:kur({ yan and HorizontalGroup:new{ align = "top", kol[1], HorizontalSpan:new{ width = ara }, kol[2] } or kol[1] })
        p.inner_dimen = p.dimen
    end
    if kayar then
        local ciz, olay = p.paintTo, p.handleEvent
        function p:rm_cubuk_arasi() return px(20), self.dimen.h - px(12) end
        function p:onGotoPage(n)
            self.page = n
            doldur()
            self:yenile()
        end
        function p:paintTo(bb, ...)
            ciz(self, bb, ...)
            kayar.ciz(self, bb, 0, self.dimen.y)
        end
        function p:handleEvent(e)
            local g = e.handler == "onGesture" and e.args and e.args[1]
            if g then
                if kayar.dokun(self, g) then return true end
                local ic = g.pos and g.pos.y >= self.dimen.y
                if g.ges == "swipe" and ic then
                    if g.direction == "north" then sayfa_git(self, self.page + 1); return true end
                    if g.direction == "south" and self.page > 1 then sayfa_git(self, self.page - 1); return true end -- ilk sayfadaysa kapanır
                end
            end
            return olay(self, e)
        end
    end
    doldur()
    p:ac()
end

-- Üst bölüm: küçük saat ve şarj, altında büyük başlık; sağda büyüteç. KOReader'ın başlık çubuğunun yerine geçer.
local UST_Y, UST_KENAR = 92, 22
local UST_SINIR = 36 -- bunun üstü saat, ada ve pil; altı başlık ve büyüteç (parmak karıştırmasın diye arası boş)
local ADA_EN = 58 -- üst ortadaki siyah ada (2-a-pil.lua çizer): dokununca ya da aşağı çekince ışık penceresi açılır
local Ust = InputContainer:extend{}
function Ust:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = px(UST_Y) }
    self.ges_events = { Dokun = { GestureRange:new{ ges = "tap", range = self.dimen } }, Tut = { GestureRange:new{ ges = "hold", range = self.dimen } } }
    self.left_button = { image = { dimen = Geom:new{ x = px(UST_KENAR), y = px(50), w = px(30), h = px(30) } } } -- KOReader menüyü buraya yaslar
    self.right_button = self.left_button
    self.baslik = ""
end
function Ust:getSize() return self.dimen end
function Ust:getHeight() return self.dimen.h end
function Ust:setTitle(t) self.baslik = t or "" end
function Ust:setSubTitle() end
function Ust:setLeftIcon() end
function Ust:setRightIcon() UIManager:setDirty(self.fm, "ui", self.dimen) end -- seçim kipi: tik çıkar ya da kaybolur
function Ust:generateVerticalLayout() return {} end
function Ust:generateHorizontalLayout() return {} end
function Ust:clear() end
function Ust:alt_klasor() -- konunun içindeki seri klasörü mü
    local yol = self.fm.file_chooser and self.fm.file_chooser.path or KOK
    if yol == KOK then return false end
    return yol:sub(1, #KOK + 1) ~= KOK .. "/" or yol:sub(#KOK + 2):find("/", 1, true) ~= nil
end
local function secim_kumesi(m) -- seçim kipindeyse seçilen kitaplar (ana sayfa, koleksiyon, arama sonucu), değilse nil
    if not m then return end
    if m.name == "filemanager" then return m.ui and m.ui.selected_files end
    return type(m._manager) == "table" and m._manager.selected_files or nil
end
local function secim_yazisi(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n == 0 and "Kitap seç" or n .. " seçili"
end
function Ust:paintTo(bb, x, y)
    local d, k = self.dimen, px(UST_KENAR)
    d.x, d.y = x, y
    bb:paintRect(x, y, d.w, d.h, Blitbuffer.COLOR_WHITE)
    local function yaz(t, boy, renk, en, kalin)
        return TextWidget:new{ text = t, face = Font:getFace("cfont", boy), fgcolor = renk, max_width = en, bold = kalin, padding = 0 }
    end
    local function simge(ad, xx, yy, b)
        local s = IconWidget:new{ icon = ad, width = b, height = b, alpha = true }
        s:paintTo(bb, xx, yy); s:free()
    end
    local ok, durum = pcall(durum_yazisi)
    self.gosterilen = ok and durum or ""
    local bilgi -- serinin içinde: kaç sayı okundu
    local seri = self:alt_klasor() and self.fm.file_chooser and self.fm.file_chooser._rm_seri
    if seri and seri.n > 0 then
        bilgi = seri.okunan > 0 and seri.okunan .. " / " .. seri.n .. " okundu" or seri.n .. " kitap"
        local en, kal = d.w - 2 * k, px(2)
        bb:paintRect(x + k, y + d.h - kal, en, kal, Blitbuffer.COLOR_GRAY_D or Blitbuffer.COLOR_GRAY)
        if seri.okunan > 0 then bb:paintRect(x + k, y + d.h - kal, math.max(kal, math.floor(en * seri.okunan / seri.n)), kal, Blitbuffer.COLOR_BLACK) end
    end
    -- Kobo'nunki gibi: saat solda, şarj sağda
    local saat, sarj = self.gosterilen:match("^(%d+:%d+)%s*(.*)$")
    if package.loaded["rm_ada"] then package.loaded["rm_ada"](bb, x, y, d.w) end -- 2-a-pil.lua
    local soluk = package.loaded["rm_ton"] or Blitbuffer.COLOR_BLACK -- saat ve pil koyu olunca kapaklar soluk görünüyor
    local a = yaz(saat and bilgi and saat .. "   ·   " .. bilgi or saat or bilgi or "", 16, soluk, math.floor((d.w - px(ADA_EN)) / 2) - k - px(10), true)
    a:paintTo(bb, x + k, y + px(7)); a:free()
    if saat and sarj ~= "" then
        local pil = package.loaded["rm_pil"] -- 2-a-pil.lua
        local b = pil and pil(16) or yaz(sarj, 16, soluk, nil, true)
        b:paintTo(bb, x + d.w - k - b:getSize().w, y + px(7))
        if pil and package.loaded["rm_wifi"] then package.loaded["rm_wifi"].ciz(bb, x + d.w - k - b:getSize().w, y + px(7), b:getSize().h) end -- 2-a-wifi.lua
        b:free()
    end
    local sol, by, alt = x + k, y + px(44), self:alt_klasor()
    self.geri = alt
    local sag = x + d.w - k - px(30)
    local secim = self.fm.selected_files
    local w = yaz(self.baslik, 28, Blitbuffer.COLOR_BLACK, sag - sol - px(secim and 200 or yan_mi() and 110 or 44) - (alt and px(30) or 0), true)
    local orta = by + math.floor(w:getSize().h / 2)
    if alt then
        simge("rm.geri", sol - px(4), orta - px(14), px(28))
        sol = sol + px(30)
    end
    self.yer_ad = { x + k - px(8), orta - px(20), sol - x - k + w:getSize().w + px(alt and 18 or 40), px(40) }
    self.yer_sag = { sag - px(6), orta - px(21), px(42), px(42) }
    w:paintTo(bb, sol, by)
    if not alt then simge("rm.asagi", sol + w:getSize().w + px(7), orta - px(9), px(22)) end
    w:free()
    simge("appbar.search", sag, orta - px(15), px(30))
    local fc = self.fm.file_chooser
    local no = yan_mi() and not secim and fc and (fc.page_num or 0) > 1 and fc.page .. " / " .. fc.page_num
    if yan_mi() and not secim and fc and fc.path == KOK then -- toplam kitap sayısı, dik ekrandaki gibi
        local iyi, k = pcall(kitap_sayisi)
        if iyi and k > 0 then no = (no and no .. "   ·   " or "") .. k .. " kitap" end
    end
    if no then -- yan ekranda sayfa numarası burada, altta kapaklara yer kalsın
        local n = yaz(no, 16, KOYU)
        n:paintTo(bb, sag - px(16) - n:getSize().w, orta - math.floor(n:getSize().h / 2)); n:free()
    end
    if secim then
        simge("check", sag - px(44), orta - px(15), px(30))
        local n = yaz(secim_yazisi(secim), 16, KOYU, px(140))
        n:paintTo(bb, sag - px(54) - n:getSize().w, orta - math.floor(n:getSize().h / 2)); n:free()
    end
end
function Ust:isaret(p, secim) -- dokunulan yer: sağdaki simge ya da başlık
    if p.y <= px(UST_SINIR) then return function() end end
    local y = p.x > self.dimen.w - px(66) and self.yer_sag or not (secim and p.x > self.dimen.w - px(110)) and self.yer_ad
    if not y then return function() end end
    return bas(y[1], y[2], y[3], y[4])
end
function Ust:onDokun(_, g)
    local fm, p = self.fm, g.pos
    local wf = p.y <= px(UST_SINIR) and package.loaded["rm_wifi"]
    if wf and not G_reader_settings:isTrue("rm_saat_gizli") then
        local sol, sag = wf.yer(self.dimen.w, px(UST_KENAR))
        if sol and p.x >= sol and p.x < sag then wf.ac(fm); return true end
    end
    local birak = self:isaret(p, fm.selected_files)
    UIManager:nextTick(function()
        local ok, hata = pcall(function()
            if p.x > self.dimen.w - px(66) and p.y > px(UST_SINIR) then
                if fm.onKitapAra then fm:onKitapAra() else fm.filesearcher:onShowFileSearch() end
            elseif fm.selected_files and p.x > self.dimen.w - px(110) and p.y > px(UST_SINIR) then
                fm:onShowPlusMenu()
            elseif p.y <= px(UST_SINIR) and p.x > self.dimen.w - px(110) and package.loaded["rm_pil_kutusu"] and package.loaded["rm_pencere"] and not G_reader_settings:isTrue("rm_saat_gizli") then -- pil
                package.loaded["rm_pil_kutusu"](fm, package.loaded["rm_pencere"], px(32))
            elseif p.y <= px(UST_SINIR) then -- saat ve ada: ışık penceresi
                fm.menu:onShowMenu()
            elseif self.geri then
                local ust = fm.file_chooser.path:gsub("/+$", ""):match("^(.*)/[^/]+$")
                fm.file_chooser:changeToPath(ust and ust:sub(1, #KOK) == KOK and ust or KOK)
            else
                konu_sec(fm)
            end
        end)
        if not ok then logger.warn("kitaplık, üst bölüm:", hata) end
        birak()
    end)
    return true
end
function Ust:onTut(_, g)
    if g.pos.y <= px(UST_SINIR) then -- saati gizle ya da göster
        G_reader_settings:saveSetting("rm_saat_gizli", not G_reader_settings:isTrue("rm_saat_gizli"))
        self:tazele()
    else -- KOReader'ın dosya işleri (seç, yapıştır…) başlığa basılı tutunca
        UIManager:nextTick(function() pcall(function() self.fm:onShowPlusMenu() end) end)
    end
    return true
end
function Ust:tazele() UIManager:setDirty(self.fm, "ui", self.dimen) end
function Ust:onNetworkConnected() UIManager:nextTick(function() self:tazele() end) end -- Wi-Fi işareti hemen değişsin
Ust.onNetworkDisconnected = Ust.onNetworkConnected

-- Bir koleksiyonun içi ve son okunanlar: ana sayfanınkiyle aynı üst bölüm. Solda geri, sağda kitap sayısı ve "…" (KOReader'ın sıralama, süzme menüsü)
local ListeUst = Ust:extend{}
function ListeUst:init()
    Ust.init(self)
    self:setTitle(self.baslik_ilk)
end
function ListeUst:setTitle(t)
    local ad, n = (t or ""):match("^(.-)%s*%((%d+)%)")
    self.baslik, self.adet = ad or t or "", n
end
function ListeUst:setSubTitle(t) self.alt_yazi = t ~= "" and t or nil end
function ListeUst:setLeftIcon(ad) -- seçim kipi: tik ve kapakların köşesindeki daireler çıkar ya da kaybolur
    self.sag_simge = ad == "check" and "check" or nil
    UIManager:setDirty(self.menu, "ui", self.menu.dimen or self.dimen)
end
function ListeUst:paintTo(bb, x, y)
    local d, k = self.dimen, px(UST_KENAR)
    d.x, d.y = x, y
    bb:paintRect(x, y, d.w, d.h, Blitbuffer.COLOR_WHITE)
    local soluk = package.loaded["rm_ton"] or Blitbuffer.COLOR_BLACK
    local function yaz(t, boy, renk, en, kalin)
        return TextWidget:new{ text = t, face = Font:getFace("cfont", boy), fgcolor = renk, max_width = en, bold = kalin, padding = 0 }
    end
    local function simge(ad, xx, yy, b)
        local s = IconWidget:new{ icon = ad, width = b, height = b, alpha = true }
        s:paintTo(bb, xx, yy); s:free()
    end
    if package.loaded["rm_ada"] then package.loaded["rm_ada"](bb, x, y, d.w) end
    local ok, durum = pcall(durum_yazisi)
    local saat = ok and durum:match("^%d+:%d+")
    if saat then
        local a = yaz(saat, 16, soluk, nil, true)
        a:paintTo(bb, x + k, y + px(7)); a:free()
        local pil = package.loaded["rm_pil"]
        if pil then local b = pil(16); b:paintTo(bb, x + d.w - k - b:getSize().w, y + px(7)); b:free() end
    end
    local by, sag = y + px(44), x + d.w - k - px(30)
    local secim = secim_kumesi(self.menu)
    local n = secim and secim_yazisi(secim) or self.alt_yazi or self.adet and self.adet .. " kitap"
    if yan_mi() and (self.menu.page_num or 0) > 1 then n = (n and n .. "   ·   " or "") .. self.menu.page .. " / " .. self.menu.page_num end
    local nw = n and yaz(n, 16, KOYU, math.floor(d.w * 0.4))
    local yer = nw and nw:getSize().w + px(16) or 0
    local w = yaz(self.baslik, 24, Blitbuffer.COLOR_BLACK, sag - yer - (x + k + px(30)) - px(12), true)
    local orta = by + math.floor(w:getSize().h / 2)
    simge("rm.geri", x + k - px(4), orta - px(14), px(28))
    self.yer_ad = { x + k - px(8), orta - px(20), px(30) + w:getSize().w + px(18), px(40) }
    self.yer_sag = { sag - px(6), orta - px(21), px(42), px(42) }
    w:paintTo(bb, x + k + px(30), by); w:free()
    if nw then nw:paintTo(bb, sag - yer, orta - math.floor(nw:getSize().h / 2)); nw:free() end
    simge(self.sag_simge or "rm.daha", sag, orta - px(15), px(30))
end
function ListeUst:geri_git() if self.menu.onReturn then self.menu:onReturn() else self.menu:onClose() end end
function ListeUst:onDokun(_, g)
    local m, p = self.menu, g.pos
    local birak = self:isaret(p)
    UIManager:nextTick(function()
        local ok, hata = pcall(function()
            if p.y <= px(UST_SINIR) then
                local kutu, P = package.loaded["rm_pil_kutusu"], package.loaded["rm_pencere"]
                if p.x > self.dimen.w - px(110) and kutu and P then kutu(m.ui, P, px(32)) else m.ui.menu:onShowMenu() end
            elseif p.x > self.dimen.w - px(66) then m:onLeftButtonTap()
            else self:geri_git() end
        end)
        if not ok then logger.warn("liste, üst bölüm:", hata) end
        birak()
    end)
    return true
end
function ListeUst:onTut(_, g)
    if g.pos.y > px(UST_SINIR) and g.pos.x > self.dimen.w - px(66) then pcall(function() self.menu:onLeftButtonHold() end) end
    return true
end
local function liste_kur(m) -- Menu kurulmadan önce
    m.custom_title_bar = ListeUst:new{ menu = m, baslik_ilk = m.title }
    if m.ui and m.ui.file_chooser then -- alttaki sekmeler burada da dursun
        m._rm_alt = alt_cubuk(m.ui, m.name == "collections" and 2 or 0, function(i)
            if i == 2 and m.name == "collections" then m.custom_title_bar:geri_git(); return true end
            m:onClose()
            local v = m._manager and m._manager._rm_vitrin
            if v then v:kapat() end
        end)
        m.height = Screen:getHeight() - m._rm_alt:getSize().h
    end
end
local dakika
dakika = function() -- yalnız kitaplık ekranı en üstteyken, dakikada bir
    local fm = FileManager.instance
    local d = fm and fm._rm_durum
    if not d then return end -- kitap açıldı; kitaplık yeniden kurulunca başlar
    pcall(function()
        local ust = UIManager._window_stack[#UIManager._window_stack]
        if ust and ust.widget == fm and d.gosterilen and durum_yazisi() ~= d.gosterilen then d:tazele() end
    end)
    UIManager:scheduleIn(61 - tonumber(os.date("%S")), dakika)
end
-- Kapaklar e-mürekkepte soluk kalıyor: orta tonlar bir tık koyulaştırılır, beyaz beyaz kalır. Ekran parlatılmaz.
local KOYULUK = 1.4 -- 1: olduğu gibi; büyüdükçe koyulaşır
local ffi_var, ffi = pcall(require, "ffi")
local ton
local function koyulastir(bb, x, y, w, h)
    if not ffi_var or KOYULUK == 1 then return end
    local tur = bb:getType()
    local bayt = tur == Blitbuffer.TYPE_BB8 and 1 or tur == Blitbuffer.TYPE_BBRGB32 and 4
    if not bayt or bb:getInverse() ~= 0 then return end
    if not ton then
        ton = ffi.new("uint8_t[256]")
        for v = 0, 255 do ton[v] = math.floor(255 * (v / 255) ^ KOYULUK + 0.5) end
    end
    x, y, w, h = bb:getBoundedRect(x, y, w, h)
    if w <= 0 or h <= 0 then return end
    x, y, w, h = bb:getPhysicalRect(x, y, w, h)
    x, w = x * bayt, w * bayt -- 32 bitte saydamlık 255 olduğu için değişmez
    local veri, sira, t = ffi.cast("uint8_t*", bb.data), tonumber(bb.stride), ton
    for yy = y, y + h - 1 do
        local s = veri + yy * sira
        for xx = x, x + w - 1 do s[xx] = t[s[xx]] end
    end
end
local cubuk_var = false -- bizim çubuk kurulabildi mi (KOReader güncellemesi uyuşmazsa hayır)
local setupLayout, eskiBaslik = FileManager.setupLayout, FileManager.updateTitleBarPath
function FileManager:setupLayout(...)
    local fm, eski, yeni = self, rawget(TitleBar, "new"), TitleBar.new
    TitleBar.new = function(sinif, o)
        TitleBar.new = eski -- yalnız ilk çubuk bizim
        local ok, ust = pcall(function() return Ust:new{ fm = fm, baslik = klasor_adi(fm.root_path) } end)
        if not ok then logger.warn("kitaplık, üst bölüm:", ust); return yeni(sinif, o) end
        ust:setTitle(klasor_adi(fm.root_path))
        fm._rm_durum = ust
        UIManager:unschedule(dakika)
        UIManager:scheduleIn(61 - tonumber(os.date("%S")), dakika)
        return ust
    end
    cubuk_var = true
    local alt_ok, alt = pcall(alt_cubuk, self)
    if not alt_ok then logger.warn("reMarkable yaması, alt çubuk kurulamadı:", alt); alt = nil end
    local fc_eski, fc_yeni = rawget(FileChooser, "new"), FileChooser.new
    if alt then
        FileChooser.new = function(sinif, o)
            FileChooser.new = fc_eski
            o.height = Screen:getHeight() - alt:getSize().h
            return fc_yeni(sinif, o)
        end
    end
    local function altini_ekle()
        if alt and self[1] and self[1][1] == self.file_chooser then
            self[1][1] = VerticalGroup:new{ align = "left", self.file_chooser, alt }
            -- KOReader yalnız kitap listesinin bölgesini tazeler; alt çubuk da görünsün diye bütün ekran.
            -- "full" yalnız burada (açılış ve kitaptan dönüş): bağlanma ekranından ya da az önce okunan kitaptan iz kalmasın
            UIManager:setDirty(self, "full")
        end
    end
    local ok, sonuc = pcall(setupLayout, self, ...)
    TitleBar.new, FileChooser.new = eski, fc_eski
    if ok then altini_ekle(); return sonuc end
    logger.warn("reMarkable yaması, üst çubuk bu sürümle uyuşmadı:", sonuc)
    cubuk_var = false
    return setupLayout(self, ...) -- KOReader'ın kendi çubuğu
end

-- Son okunanlar, Raflar, arama sonuçları: başlık solda ve büyük
local menu_init = Menu.init
function Menu:init(...)
    if (self.name == "collections" or self.name == "history") and not self.custom_title_bar then
        local ok, hata = pcall(liste_kur, self)
        if not ok then logger.warn("liste, düzen:", hata); self.custom_title_bar, self._rm_alt, self.height = nil, nil, nil end
    end
    if self.title_bar_fm_style and not self.custom_title_bar and not package.loaded["rm_yazi_pencereleri"] then
        local eski, yeni = rawget(TitleBar, "new"), TitleBar.new
        TitleBar.new = function(sinif, o)
            TitleBar.new = eski
            local ok, cubuk = pcall(function()
                local k = {}
                for a, b in pairs(o) do k[a] = b end
                local oran = SIMGE / G_defaults:readSetting("DGENERIC_ICON_SIZE")
                k.align, k.title_face = "left", Font:getFace("cfont", 24)
                k.title_h_padding, k.title_top_padding = px(KENAR), px(SIMGE + 2 * BOSLUK)
                k.title_subtitle_v_padding, k.button_padding, k.bottom_v_padding = 0, px(BOSLUK), 0
                k.left_icon_size_ratio, k.right_icon_size_ratio = oran, oran
                k.subtitle_fullwidth, k.title_shrink_font_to_fit, k.title_multilines = true, false, false
                local c = yeni(sinif, k)
                c.inner_title_group[1].width = px(KENAR)
                c.inner_title_group:resetLayout()
                c.title_group:resetLayout()
                return c
            end)
            if ok then return cubuk end
            logger.warn("reMarkable yaması, liste başlığı:", cubuk)
            return yeni(sinif, o)
        end
        local ok, hata = pcall(menu_init, self, ...)
        TitleBar.new = eski
        if not ok then error(hata, 0) end
        return
    end
    return menu_init(self, ...)
end
local ceviri = require("gettext").translation
if ceviri then
    ceviri["History (%1)"], ceviri["Collections (%1)"] = "Son okunanlar (%1)", "Koleksiyon"
end

function FileManager:updateTitleBarPath(path)
    if cubuk_var then
        local ok, hata = pcall(function()
            local yol = path or self.file_chooser.path
            self.title_bar:setTitle(klasor_adi(yol), true)
        end)
        if ok then return end
        logger.warn("reMarkable yaması, başlık:", hata)
    end
    if eskiBaslik then return eskiBaslik(self, path) end
end
FileManager.onPathChanged = FileManager.updateTitleBarPath

-- 2) Liste: bütün konulardaki kitaplar bir arada, son açılan en başta; açılmamışlar konu sırasıyla ---------
local depo -- kartın bir kez okunmuş kitap listesi; klasörlerin değişme tarihi aynı kaldıkça yeniden okunmaz
local function hepsini_oku()
    local lfs = require("libs/libkoreader-lfs")
    local imza, kl = {}, konular()
    for i, ad in ipairs(kl) do imza[i] = ad .. ":" .. tostring(lfs.attributes(KOK .. "/" .. ad, "modification")) end
    imza[#imza + 1] = tostring(lfs.attributes(KOK, "modification"))
    imza = table.concat(imza, "|")
    if depo and depo.imza == imza then return depo end
    local t = { imza = imza }
    local function ekle(yol, ad, konu)
        if ad:sub(1, 1) == "." or ad:find("%.sdr$") then return end
        local tam = yol .. "/" .. ad
        local kitap = KITAP_UZANTI[(ad:match("%.(%w+)$") or ""):lower()]
        local a = lfs.attributes(tam)
        if not a then return end
        if a.mode == "directory" then -- seri klasörü: tek kapak olarak görünür
            if konu > 0 and say(tam) > 0 then t[#t + 1] = { ad = ad, yol = tam, attr = a, konu = konu, klasor = true } end
        elseif kitap then
            t[#t + 1] = { ad = ad, yol = tam, attr = a, konu = konu }
        end
    end
    for ad in lfs.dir(KOK) do ekle(KOK, ad, 0) end
    for i, k in ipairs(kl) do
        for ad in lfs.dir(KOK .. "/" .. k) do ekle(KOK .. "/" .. k, ad, i) end
    end
    local y = package.loaded["rm_yeni"] -- 2-yeni-kitap.lua: kartın başka yerlerine atılmış kitaplar
    for _, x in ipairs(y and y.dis(true) or {}) do
        local a = lfs.attributes(x.yol)
        if a then t[#t + 1] = { ad = x.ad, yol = x.yol, attr = a, konu = #kl + 1 } end
    end
    local strcoll = require("ffi/util").strcoll
    table.sort(t, function(a, b)
        if a.konu ~= b.konu then return a.konu < b.konu end
        if a.ad == b.ad then return a.yol < b.yol end
        return strcoll(a.ad, b.ad)
    end)
    depo = t
    return t
end
local function acilislar()
    local t = {}
    for _, x in ipairs(require("readhistory").hist or {}) do t[x.file] = math.max(t[x.file] or 0, x.time or 0) end
    local harita = package.loaded["hafif_harita"]
    if type(harita) == "table" then
        for asil, hafif in pairs(harita) do if t[hafif] then t[asil] = math.max(t[asil] or 0, t[hafif]) end end
    end
    return t
end
local function butun_kitaplar(fc)
    local acilis, okunan, kalan = acilislar(), {}, {}
    local seri = {} -- serinin yeri, içinden son okunan sayıya göre
    for yol, zaman in pairs(acilis) do
        local ust = yol:match("^(.*)/[^/]+$")
        if ust then seri[ust] = math.max(seri[ust] or 0, zaman) end
    end
    local y = package.loaded["rm_yeni"]
    local iyi, gelis = pcall(function() return y and y.gelis() or {} end)
    for yol, zaman in pairs(iyi and gelis or {}) do -- yeni gelen kitap (serideyse serisi) başta dursun
        acilis[yol] = math.max(acilis[yol] or 0, zaman)
        local ust = yol:match("^(.*)/[^/]+$")
        seri[ust] = math.max(seri[ust] or 0, zaman)
    end
    local filtre = FileChooser.show_filter and FileChooser.show_filter.status
    for i, x in ipairs(hepsini_oku()) do
        if not filtre or x.klasor or fc:show_file(x.ad, x.yol) then
            local o = { text = x.klasor and x.ad .. "/" or x.ad, path = x.yol, attr = x.attr, mandatory = "", _sira = i }
            if not x.klasor then
                o.is_file = true
                o.dim = fc.ui and fc.ui.selected_files and fc.ui.selected_files[x.yol] or nil
            end
            o._zaman = x.klasor and seri[x.yol] or acilis[x.yol]
            table.insert(o._zaman and o._zaman > 0 and okunan or kalan, o)
        end
    end
    table.sort(okunan, function(a, b)
        if a._zaman ~= b._zaman then return a._zaman > b._zaman end
        return a._sira < b._sira
    end)
    for _, o in ipairs(kalan) do okunan[#okunan + 1] = o end
    return okunan
end
for _, ad in ipairs({ "deleteFile", "deleteSelectedFiles", "renameFile", "pasteFileFromClipboard", "pasteSelectedFiles", "createFolder" }) do -- KOReader içinden dosya değişince liste yeniden okunsun
    local f = FileManager[ad]
    if type(f) == "function" then
        FileManager[ad] = function(...)
            depo = nil
            local r = table.pack(f(...))
            depo = nil
            return table.unpack(r, 1, r.n)
        end
    end
end
local function kaldigi_sayfa(fc) -- seriye girince en son okunan sayının (bittiyse sıradakinin) olduğu sayfa
    if not seri_mi(fc.path) or not fc.perpage then return end
    local acilis, en, yer = acilislar(), 0, nil
    for i, o in ipairs(fc.item_table) do
        local z = acilis[o.path]
        if z and z > en then en, yer = z, i end
    end
    if not yer then return end
    if yer < #fc.item_table and okuma(fc.item_table[yer].path).status == "complete" then yer = yer + 1 end
    local sayfa = math.ceil(yer / fc.perpage)
    if sayfa ~= fc.page then fc:onGotoPage(sayfa) end
end
local seriye_git = FileChooser.changeToPath
function FileChooser:changeToPath(yol, odak, ...)
    local once = self.path
    local sonuc = seriye_git(self, yol, odak, ...)
    if self.name == "filemanager" and cubuk_var and not odak and self.path ~= once then
        local ok, hata = pcall(kaldigi_sayfa, self)
        if not ok then logger.warn("kitaplık, kaldığı sayfa:", hata) end
    end
    return sonuc
end
local genItemTableFromPath = FileChooser.genItemTableFromPath
function FileChooser:genItemTableFromPath(yol, ...)
    if self.name == "filemanager" and cubuk_var and yol == KOK then
        local ok, t = pcall(butun_kitaplar, self)
        if ok and #t > 0 then sayilan = {}; return t end
        if not ok then logger.warn("kitaplık, bütün kitaplar:", t) end
    end
    return genItemTableFromPath(self, yol, ...)
end
local genItemTable = FileChooser.genItemTable
function FileChooser:genItemTable(...)
    sayilan = {}
    local t = genItemTable(self, ...)
    if self.name == "filemanager" then self._rm_seri = nil end
    if self.name == "filemanager" and cubuk_var then -- geri oku yoksa ".." kalsın
        for i = #t, 1, -1 do if t[i].is_go_up or t[i].rm_listeler then table.remove(t, i) end end
        for i = #t, 1, -1 do -- boş klasör gösterilmez
            local o = t[i]
            if not o.is_file and o.path and o.path:sub(1, #KOK) == KOK then
                local ok, n = pcall(say, o.path:gsub("/+$", ""))
                if ok and n == 0 then table.remove(t, i) end
            end
        end
        local yol = select(3, ...)
        if type(yol) == "string" and seri_mi(yol) then -- serinin içi: numara sırası, okunan sayılar
            local ok, hata = pcall(function()
                local anahtar, okunan, n = {}, 0, 0
                for _, o in ipairs(t) do
                    anahtar[o] = sira(o.path or o.text or "")
                    if o.is_file then
                        n = n + 1
                        if okuma(o.path).status == "complete" then okunan = okunan + 1 end
                    end
                end
                table.sort(t, function(a, b) return anahtar[a] < anahtar[b] end)
                self._rm_seri = { n = n, okunan = okunan }
            end)
            if not ok then logger.warn("kitaplık, seri:", hata) end
        end
    end
    return t
end
local toplam, toplam_depo
kitap_sayisi = function() -- kartta toplam kaç kitap var; liste yeniden okunmadıkça bir kez sayılır
    if not toplam or toplam_depo ~= depo then
        sayilan = {}
        local y = package.loaded["rm_yeni"]
        toplam, toplam_depo = say(KOK) + (y and #y.dis() or 0), depo
    end
    return toplam
end
package.loaded["rm_kitap_sayisi"] = kitap_sayisi -- 2-hazirla.lua
local function sade_alt(self) -- altta yalnız "1 / 7", ana sayfada yanında toplam kitap sayısı; yan ekranda hiç yok, sayfa numarası başlığın yanında
    local b = self.page_info
    if b and not b._rm_yan then
        b._rm_yan = true
        local ciz, olay = b.paintTo, b.handleEvent
        b.paintTo = function(...) if not yan_mi() then return ciz(...) end end
        b.handleEvent = function(...) if yan_mi() then return false end return olay(...) end
    end
    if self.name ~= "filemanager" then pcall(function() self.page_return_arrow:hide() end) end -- geri oku artık başlıkta
    if #self.item_table > 0 then
        pcall(function()
            local no = self.page_num > 1 and self.page .. " / " .. self.page_num or self.name == "filemanager" and "1 / 1" or " "
            if self.name == "filemanager" and self.path == KOK then
                local iyi, n = pcall(kitap_sayisi)
                if iyi and n > 0 then no = no .. "   ·   " .. n .. " kitap" end
            end
            self.page_info_text:setText(no)
            self.page_info_first_chev:hide()
            self.page_info_last_chev:hide()
            self.page_info_left_chev:hide()
            self.page_info_right_chev:hide()
        end)
    end
end
local menu_bilgi = Menu.updatePageInfo
function Menu:updatePageInfo(...)
    local sonuc = menu_bilgi(self, ...)
    if self.name == "collections" or self.name == "history" then sade_alt(self) end
    return sonuc
end
local updatePageInfo = FileChooser.updatePageInfo
function FileChooser:updatePageInfo(...)
    local sonuc = updatePageInfo(self, ...)
    if self.name == "filemanager" then sade_alt(self) end
    return sonuc
end

-- Aşağı yukarı kaydırma (Kobo'nun kendi kitaplığı gibi): yukarı itince sonraki kapaklar, aşağı çekince öncekiler.
-- Sağda ince çubuk: okları birer sayfa götürür, çubuğun bir yerine dokununca oraya gidilir.
local DIKEY = { filemanager = true, history = true, collections = true }
local CUBUK_EN, CUBUK_PAY = 34, 14 -- dokunma genişliği; ortası çizilen çizgi. Üst ve alt boşluk
function sayfa_git(m, n)
    n = math.max(1, math.min(m.page_num or 1, n))
    if n ~= m.page then m:onGotoPage(n) end
end
local function cubuk_yeri(m) -- pencerenin içinde: ok boyu, üst, alt; çubuk gerekmiyorsa nil
    if m.rm_cubuk_arasi then -- Menu olmayan ekran (2-koleksiyon.lua) yerini kendi söyler
        if m.page_num < 2 then return end
        return px(20), m:rm_cubuk_arasi()
    end
    if not DIKEY[m.name] or (m.page_num or 1) < 2 or not m.title_bar or not m.page_info or not m.inner_dimen then return end
    local ust = m.title_bar:getHeight() + px(CUBUK_PAY)
    local alt = m.inner_dimen.h - (yan_mi() and px(4) or m.page_info:getSize().h) - px(4)
    if alt - ust < px(120) then return end
    return px(20), ust, alt
end
local oklar = {}
local function ok_ciz(bb, ad, x, y, boy)
    oklar[ad] = oklar[ad] or IconWidget:new{ icon = ad, width = boy, height = boy }
    oklar[ad]:paintTo(bb, x, y)
end
local function cubuk_ciz(self, bb, x, y)
    local ok, hata = pcall(function()
        local boy, ust, alt = cubuk_yeri(self)
        if not boy then return end
        local orta = x + self.inner_dimen.w - px(14)
        if self.page > 1 then ok_ciz(bb, "rm.yukari", orta - math.floor(boy / 2), y + ust, boy) end
        if self.page < self.page_num then ok_ciz(bb, "rm.asagi", orta - math.floor(boy / 2), y + alt - boy, boy) end
        local bas, yol = ust + boy + px(6), alt - ust - 2 * boy - px(12)
        local ince, kalin = math.max(1, px(1)), px(7)
        bb:paintRect(orta - math.floor(ince / 2), y + bas, ince, yol, Blitbuffer.COLOR_GRAY)
        local topuz = math.max(px(46), math.floor(yol / self.page_num))
        local yer = math.floor((yol - topuz) * (self.page - 1) / (self.page_num - 1) + 0.5)
        bb:paintRoundedRect(orta - math.floor(kalin / 2), y + bas + yer, kalin, topuz, Blitbuffer.COLOR_BLACK, math.floor(kalin / 2))
    end)
    if not ok then logger.warn("kitaplık, kaydırma çubuğu:", hata) end
end
local menu_ciz = Menu.paintTo
function Menu:paintTo(bb, x, y, ...)
    menu_ciz(self, bb, x, y, ...)
    if DIKEY[self.name] then cubuk_ciz(self, bb, x, y) end
    if self._rm_alt then
        local h, H = self._rm_alt:getSize().h, Screen:getHeight()
        bb:paintRect(x, H - h, Screen:getWidth(), h, Blitbuffer.COLOR_WHITE)
        self._rm_alt:paintTo(bb, x, H - h)
        if not self._rm_alt_cizildi then -- KOReader yalnız listenin yerini tazeler
            self._rm_alt_cizildi = true
            UIManager:setDirty(nil, "ui", Geom:new{ x = 0, y = H - h, w = Screen:getWidth(), h = h })
        end
    end
end
package.loaded["rm_kitaplik_ustte"] = function() -- 2-kenar-isik.lua: en üstte kaydırma çubuklu bir ekran mı var
    local u = UIManager._window_stack[#UIManager._window_stack]
    u = u and u.widget
    return u and (u == FileManager.instance or DIKEY[u.name] or u.rm_dikey or u[1] and DIKEY[u[1].name]) and true or false
end
-- 2-pencere.lua: arkadaki kapak sıralarının bittiği yükseklikler
package.loaded["rm_satirlar"] = function()
    local y = UIManager._window_stack
    for i = #y, 1, -1 do
        local w = y[i].widget
        if w.rm_satirlar then return w:rm_satirlar() end
        local m = w == FileManager.instance and w.file_chooser or w.name ~= "filemanager" and DIKEY[w.name] and w
        if m then
            if not m.item_height or not m.item_margin or not m.nb_rows then return end
            local bas = m.title_bar:getHeight()
            local t = { bas }
            for s = 1, m.nb_rows do t[#t + 1] = bas + s * (m.item_margin + m.item_height) + px(2) end
            t[#t + 1] = m.inner_dimen.h
            t[#t + 1] = Screen:getHeight()
            return t
        end
    end
end
local SURUKLE = { pan = true, pan_release = true, swipe = true, hold = true, hold_pan = true, hold_release = true }
local function cubugu_surukle(m, g) -- çubuk parmakla çekilir; bırakınca oraya gidilir (e-mürekkepte her adımda çizmek yorar)
    if g.ges == "touch" then m._rm_cubukta = nil; return end
    if not SURUKLE[g.ges] or not g.pos then m._rm_cubukta = nil; return end
    local boy, ust, alt = cubuk_yeri(m)
    local d = m.dimen
    if not boy or not d then m._rm_cubukta = nil; return end
    if not m._rm_cubukta then
        local b = g.ges == "pan" and g.start_pos or g.pos
        if g.ges == "pan_release" or g.ges == "hold_release" then return end
        if b.x < (d.x or 0) + m.inner_dimen.w - px(CUBUK_EN) or b.y < (d.y or 0) + ust - px(CUBUK_PAY) or b.y > (d.y or 0) + alt + px(4) then return end
        m._rm_cubukta = true
    end
    if g.ges == "swipe" or g.ges == "pan_release" or g.ges == "hold_release" then
        m._rm_cubukta = nil
        local yy = (g.ges == "swipe" and g.end_pos or g.pos).y - (d.y or 0)
        local bas, son = ust + boy + px(6), alt - boy - px(6)
        sayfa_git(m, 1 + math.floor((yy - bas) / (son - bas) * (m.page_num - 1) + 0.5))
    end
    return true
end
local function cubuga_dokun(m, g) -- çubuğa dokunulduysa true
    if cubugu_surukle(m, g) then return true end
    if g.ges ~= "tap" or not g.pos then return end
    local boy, ust, alt = cubuk_yeri(m)
    local d = m.dimen
    if not boy or not d or g.pos.x < (d.x or 0) + m.inner_dimen.w - px(CUBUK_EN) then return end
    local yy = g.pos.y - (d.y or 0)
    if yy < ust - px(CUBUK_PAY) or yy > alt + px(4) then return end
    local pay = boy + px(24) -- okların dokunma yeri çizilenden büyük
    if yy < ust + pay then
        sayfa_git(m, m.page - 1)
    elseif yy > alt - pay then
        sayfa_git(m, m.page + 1)
    else
        sayfa_git(m, 1 + math.floor((yy - ust - pay) / (alt - ust - 2 * pay) * (m.page_num - 1) + 0.5))
    end
    return true
end
package.loaded["rm_kaydirma"] = { ciz = cubuk_ciz, dokun = cubuga_dokun } -- 2-koleksiyon.lua
local menu_olay = Menu.handleEvent
function Menu:handleEvent(olay)
    if self._rm_alt and olay.handler == "onGesture" and self._rm_alt:handleEvent(olay) then return true end
    if DIKEY[self.name] and olay.handler == "onGesture" and olay.args and olay.args[1] then
        local ok, bizim = pcall(cubuga_dokun, self, olay.args[1])
        if not ok then logger.warn("kitaplık, kaydırma çubuğu:", bizim) elseif bizim then return true end
    end
    return menu_olay(self, olay)
end
local menu_kaydir = Menu.onSwipe
function Menu:onSwipe(arg, g) -- Son okunanlar, Raflar: ilk sayfada aşağı çekince yine kapanır
    if DIKEY[self.name] and g then
        if g.direction == "north" then sayfa_git(self, self.page + 1); return true end
        if g.direction == "south" and self.page > 1 then sayfa_git(self, self.page - 1); return true end
    end
    return menu_kaydir(self, arg, g)
end
local onSwipeFM = FileManager.onSwipeFM
function FileManager:onSwipeFM(g)
    local fc = self.file_chooser
    if fc and g.direction == "north" then sayfa_git(fc, fc.page + 1); return true end
    if fc and g.direction == "south" then sayfa_git(fc, fc.page - 1); return true end
    return onSwipeFM(self, g)
end

-- Aşağı çekince üst pencere yalnız başlıktan açılsın; kapakların üstünden çekince önceki sayfaya gidilir
local FileManagerMenu = require("apps/filemanager/filemanagermenu")
local menu_cek = FileManagerMenu.onSwipeShowMenu
if menu_cek then
    function FileManagerMenu:onSwipeShowMenu(g, ...)
        local fm = self.ui
        local fc, baslik = fm and fm.file_chooser, fm and fm.title_bar
        if fc and baslik and (fc.page or 1) > 1 and g.direction == "south" and g.pos and g.pos.y > baslik:getHeight() then return end
        return menu_cek(self, g, ...)
    end
end

-- 3) Kapaklar ve klasörler ------------------------------------------------------
local YAN_SUTUN = 6
local KAPAK_SUTUN, KAPAK_SATIR = 3, 2 -- klasör içinde sayfa başına kapak (dik ekran)
local YAZI_Y = 55 -- kapak altındaki yazıya ayrılan yükseklik: bir satır ad, bir satır durum
local yamalandi = false
local function kapak_yamasi()
    if yamalandi then return end
    yamalandi = true
    local MosaicMenu = require("mosaicmenu")
    local BookInfoManager = require("bookinfomanager")
    local Oge = userpatch.getUpValue(MosaicMenu._updateItemsBuildUI, "MosaicMenuItem")
    if not (Oge and Oge.init and Oge.update and Oge.paintTo and MosaicMenu._recalculateDimen) then logger.warn("reMarkable yaması: MosaicMenuItem bulunamadı"); return end

    -- yalnız klasörlerden oluşan ekran iki sütunlu liste olur
    local hesapla = MosaicMenu._recalculateDimen
    local function yeni_hesapla(self)
        local liste = self.name == "filemanager" and #self.item_table > 0
        liste = false -- klasör listesi yok, hep kapaklar
        self._rm_liste = liste
        if self.name ~= "filemanager" and self.name ~= "history" and self.name ~= "collections" then return hesapla(self) end
        if yan_mi() then -- 6 x 2: bütün boşluk kapaklara
            local a, b = rawget(self, "nb_cols_landscape"), rawget(self, "nb_rows_landscape")
            self.nb_cols_landscape, self.nb_rows_landscape = YAN_SUTUN, KAPAK_SATIR
            hesapla(self)
            self.nb_cols_landscape, self.nb_rows_landscape = a, b
            if self.title_bar then
                local ara = px(6)
                self.item_height = math.floor((self.inner_dimen.h - self.title_bar.dimen.h - self.nb_rows * ara - px(2)) / self.nb_rows)
                self.item_width = math.floor((self.inner_dimen.w - px(30) - (self.nb_cols + 1) * ara) / self.nb_cols)
                self.item_margin = ara
                self.item_dimen = Geom:new{ x = 0, y = 0, w = self.item_width, h = self.item_height }
            end
            return
        end
        local a, b = rawget(self, "nb_cols_portrait"), rawget(self, "nb_rows_portrait")
        self.nb_cols_portrait = liste and 2 or KAPAK_SUTUN
        self.nb_rows_portrait = liste and math.max(6, math.min(8, math.ceil(#self.item_table / 2))) or KAPAK_SATIR
        hesapla(self)
        self.nb_cols_portrait, self.nb_rows_portrait = a, b
        -- sağdaki kaydırma çubuğuna yer: kapakların boyu değişmez, araları biraz daralır
        local en_cok = math.floor((self.inner_dimen.w - px(30) - (self.nb_cols + 1) * px(8)) / self.nb_cols)
        if self.item_width > en_cok then self.item_width = en_cok; self.item_dimen.w = en_cok end -- kapak çubuğun altına girmesin
        self.item_margin = math.max(1, math.floor((self.inner_dimen.w - px(30) - self.nb_cols * self.item_width) / (self.nb_cols + 1)))
    end
    MosaicMenu._recalculateDimen = yeni_hesapla
    if FileChooser._recalculateDimen == hesapla then FileChooser._recalculateDimen = yeni_hesapla end

    local function sayi(m) return m and tostring(m):match("(%d+)%D*$") end

    local function klasor_satiri(self)
        local w, h, cizgi = self.width, self.height, math.max(1, px(0.5))
        local ik = math.min(px(30), math.floor(h * 0.6))
        local en = w - ik - px(8)
        local n = sayi(self.mandatory)
        local ad, yuz = klasor_adi(self.text), Font:getFace("cfont", BOY.klasor)
        local satir = TextWidget:new{ text = ad, face = yuz, padding = 0 }
        if satir:getSize().w > en then -- sığmayan ad: yer varsa iki satır, yoksa sonu "…"
            satir:free()
            if h >= px(BOY.klasor * 2.3 + BOY.sayi * 1.5) then
                satir = TextBoxWidget:new{ text = ad, face = yuz, width = en, height = px(BOY.klasor * 2.3), height_adjust = true,
                    height_overflow_show_ellipsis = true, line_height = 0.1 }
            else
                satir = TextWidget:new{ text = ad, face = yuz, max_width = en, padding = 0 }
            end
        end
        local yazi = VerticalGroup:new{ align = "left", satir }
        if n then
            table.insert(yazi, TextWidget:new{ text = self.entry.rm_alt or kitap_yazisi(self.entry.path) or n .. " öge", face = Font:getFace("cfont", BOY.sayi), max_width = en, padding = 0,
                fgcolor = KOYU })
        end
        return VerticalGroup:new{ align = "left",
            LeftContainer:new{ dimen = Geom:new{ w = w, h = h - cizgi },
                HorizontalGroup:new{ align = "center",
                    IconWidget:new{ icon = self.entry.rm_simge or "rm.folder", width = ik, height = ik },
                    HorizontalSpan:new{ width = px(8) }, yazi } },
            LineWidget:new{ dimen = Geom:new{ w = w, h = cizgi }, background = Blitbuffer.COLOR_GRAY },
        }
    end
    local function klasor_kutusu(self)
        local ik = math.floor(math.min(self.width, self.height) * 0.45)
        return CenterContainer:new{ dimen = Geom:new{ w = self.width, h = self.height },
            IconWidget:new{ icon = "rm.folder", width = ik, height = ik } }
    end

    local function yazilari_sil(self)
        if self._rm_resim then self._rm_resim:free(); self._rm_resim = nil end
        for i = 3, 2, -1 do
            if self[i] then self[i]:free(); self[i] = nil end
        end
    end
    local function yazilar(self)
        if self._rm_klasor then
            local n = sayi(self.mandatory)
            local adet = kitap_yazisi(self.entry.path) or n and n .. " öge"
            return klasor_adi(self.text), adet or "Seri"
        end
        local b = BookInfoManager:getBookInfo(self.filepath, false)
        local ad = b and not b.ignore_meta and b.title or self.text
        local bilgi, durum = okuma(self.filepath), "Yeni"
        if bilgi.status == "complete" then durum = "Bitti"
        elseif bilgi.been_opened then durum = "%" .. math.floor((bilgi.percent_finished or 0) * 100 + 0.5) end
        local ozel, no = sayi_adi(self.filepath)
        if ozel then return ozel, "Sayı " .. no .. "  ·  " .. durum end
        return kitap_adi(ad), durum
    end

    -- Kapağı olmayan kitap: beyaz kapağa yalnız kitabın düzgün adı ve yazarı yazılır; dosya adı, uzantı yazılmaz
    local kapaksiz
    local Sahte = userpatch.getUpValue(Oge.update, "FakeCover")
    if Sahte and Sahte.init then
        local sahte_init = Sahte.init
        function Sahte:init(...)
            local o = kapaksiz
            if o and not self.file_deleted then
                pcall(function()
                    local b = o.filepath and BookInfoManager:getBookInfo(o.filepath, false)
                    local yazar = b and not b.ignore_meta and b.authors or nil
                    local ad = yazilar(o)
                    if not yazar then -- "Yazar - Kitap" ya da "Kitap - Yazar": ikisi ayrı satırda dursun
                        ad = ad:gsub("%s+%-%s+", "\n")
                    end
                    self.title, self.authors, self.filename = ad, yazar, nil
                    self.title_add, self.authors_add, self.filename_add = nil, nil, nil
                end)
            end
            return sahte_init(self, ...)
        end
    end

    local init, update, paintTo = Oge.init, Oge.update, Oge.paintTo
    local sec = Oge.onTapSelect
    function Oge:onTapSelect(...) -- seri klasöründe kalın çerçeve; kitapta yok, "açılıyor" penceresi gelir
        local d = self.dimen
        local kitap = self.entry and (self.entry.is_file or self.entry.file)
        local birak = not kitap and d and d.x and bas(d.x - px(3), d.y - px(3), d.w + px(6), d.h + px(6))
        local r = sec(self, ...)
        if birak then birak() end
        return r
    end
    local function rafa_koy(self) -- KOReader kapağı ortalar; bizde bütün kapakların altı aynı hizada
        local u = self._underline_container
        local c = u and u[1]
        if self._rm_yazi and c and c[1] and c.dimen and not c._rm_raf then
            u[1] = BottomContainer:new{ dimen = c.dimen, _rm_raf = true, c[1] }
        end
    end
    -- Seri: kapaklar arka arkaya durur. Önde ilk sayı, arkasında sıradaki iki sayının kapağı üstten ve sağdan görünür.
    local ARKA, ORAN, EN_ORAN = 2, 0.9, 0.87 -- EN_ORAN: öndekinin en çok kaplayacağı en, kalanı arkadakilerin
    local Yigin = WidgetContainer:extend{}
    function Yigin:getSize() return self.dimen end
    function Yigin:paintTo(bb, x, y)
        local on, c = self[1], math.max(1, px(0.5))
        local o = on:getSize()
        self.dimen.x, self.dimen.y = x, y
        local alt = y + self.dimen.h
        local tam = math.min(self.dimen.w - px(8), math.floor(o.w / ORAN)) -- yığının bütünü tek kitabın kapağı kadar yer tutar
        local adim = math.min(px(11), math.floor((tam - o.w) / self.arka))
        local sol = x + math.floor((self.dimen.w - o.w - self.arka * adim) / 2)
        local boy = math.min(self.dimen.h, math.floor(o.h / ORAN)) -- en arkadakinin boyu
        for i = self.arka, 1, -1 do
            local h = o.h + math.floor((boy - o.h) * i / self.arka)
            local w = math.floor(o.w * h / o.h)
            local xx, yy = sol + o.w + i * adim - w, alt - h
            local bbk = self.kapaklar and self.kapaklar[i]
            if bbk then
                -- yalnız görünen kenarlar küçültülüp çizilir; ortası öndeki kapağın altında kalıyor
                local bw, bh, pay = bbk:getWidth(), bbk:getHeight(), px(8)
                local function kenar(dx, dy, dw, dh)
                    if dw < 1 or dh < 1 then return end
                    local kx, ky = math.floor(dx * bw / w), math.floor(dy * bh / h)
                    local kes = bbk:viewport(kx, ky, math.max(1, math.min(bw - kx, math.ceil(dw * bw / w))), math.max(1, math.min(bh - ky, math.ceil(dh * bh / h)))):copy()
                    local r = ImageWidget:new{ image = kes, image_disposable = true, width = dw, height = dh }
                    r:paintTo(bb, xx + dx, yy + dy); r:free()
                    pcall(koyulastir, bb, xx + dx, yy + dy, dw, dh)
                end
                local th = math.min(h, math.ceil((boy - o.h) / self.arka) + pay)
                local rw = math.min(w, adim + pay)
                local lw = math.min(w - rw, math.max(0, sol - xx) > 0 and sol - xx + pay or 0)
                kenar(0, 0, w, th); kenar(w - rw, th, rw, h - th); kenar(0, th, lw, h - th)
                bb:lightenRect(xx, yy, w, h, 0.12 * i) -- arkadakiler biraz soluk
            else
                bb:paintRect(xx, yy, w, h, i == 1 and (Blitbuffer.COLOR_GRAY_D or Blitbuffer.COLOR_GRAY) or (Blitbuffer.COLOR_GRAY_E or Blitbuffer.COLOR_WHITE))
            end
            for _, k in ipairs({ { xx, yy, w, c }, { xx, yy, c, h }, { xx + w - c, yy, c, h }, { xx, yy + h - c, w, c } }) do bb:paintRect(k[1], k[2], k[3], k[4], KOYU) end
            -- öndekinin gölgesi arkadakine düşer
            local onsag, onust = sol + o.w + (i - 1) * adim, alt - (o.h + math.floor((boy - o.h) * (i - 1) / self.arka))
            for g = 1, 3 do
                local kal = math.min(px(1.5), math.floor(adim / 3))
                bb:darkenRect(onsag + (g - 1) * kal, onust, kal, alt - onust, 0.36 - 0.1 * g)
            end
        end
        on:paintTo(bb, sol, alt - o.h)
    end
    function Yigin:free(...)
        for i, k in pairs(self.kapaklar or {}) do k:free(); self.kapaklar[i] = nil end
        return WidgetContainer.free(self, ...)
    end
    local seri_depo = {} -- seri -> kitapları; klasörün değişme tarihi aynı kaldıkça karttan yeniden okunmaz
    local function serinin_kitaplari(yol) -- numara sırasıyla
        local lfs = require("libs/libkoreader-lfs")
        local z, d = lfs.attributes(yol, "modification"), seri_depo[yol]
        if d and z and d.z == z and d.depo == depo then return d.t end
        local t = {}
        seri_depo[yol] = { z = z, depo = depo, t = t }
        for ad in lfs.dir(yol) do
            if ad:sub(1, 1) ~= "." and KITAP_UZANTI[(ad:match("%.(%w+)$") or ""):lower()] then t[#t + 1] = ad end
        end
        table.sort(t, function(a, b) return sira(a) < sira(b) end)
        for i, ad in ipairs(t) do t[i] = yol:gsub("/+$", "") .. "/" .. ad end
        return t
    end
    local function resmi_birak(self)
        if self._rm_resim then self._rm_resim:free(); self._rm_resim = nil end
    end
    local function arka_kapaklar(self, kap)
        kap.kapaklar = {}
        resmi_birak(self)
        for i = 1, ARKA do
            local yol = self._rm_kitaplar[i + 1]
            if yol then
                local b = BookInfoManager:getBookInfo(yol, true)
                if b and b.cover_bb then
                    if b.has_cover and not b.ignore_cover then kap.kapaklar[i] = b.cover_bb else b.cover_bb:free() end
                elseif not (b and b.cover_fetched) and not self._rm_istendi and self.menu.items_to_update then -- hazır değil: arkada hazırlansın
                    local tuval = { max_cover_w = self.width - 2, max_cover_h = self.height - 2 }
                    table.insert(self.menu.items_to_update, { filepath = yol, cover_specs = tuval, text = yol, _has_cover_image = true, refresh_dimen = self.dimen,
                        update = function(s)
                            local x = BookInfoManager:getBookInfo(yol, false)
                            if x and x.cover_fetched then
                                s.bookinfo_found = true
                                s.refresh_dimen = self.dimen:copy()
                                if self._rm_yigin and self._rm_yigin.kapaklar then
                                    for _, k in pairs(self._rm_yigin.kapaklar) do k:free() end
                                    arka_kapaklar(self, self._rm_yigin)
                                end
                            end
                        end })
                end
            end
        end
        self._rm_istendi = true
    end
    -- Kapak daha hazır değilse KOReader onu arkada hazırlar ve bu işlev yeniden çağrılır;
    -- o zamana kadar (ya da kapak yoksa) klasör simgesi durur.
    local function klasor_kapagi(self)
        if self._rm_kitaplar == nil then self._rm_kitaplar = serinin_kitaplari(self.entry.path) end
        local ilk = self._rm_kitaplar[1] or ilk_kitap(self.entry.path)
        if not ilk or not self.do_cover_image then return false end
        local klasor, w, h = self.entry, self.width, self.height
        self.entry, self.filepath = { is_file = true, path = ilk, text = self.text }, ilk
        self._rm_yigin = nil
        local yigin = #self._rm_kitaplar > 1
        if yigin then self.width, self.height = math.floor(w * EN_ORAN), math.floor(h * ORAN) end
        local ok, hata = pcall(update, self)
        self.entry, self.width, self.height = klasor, w, h -- dokununca klasör açılsın
        if yigin and self.menu.cover_specs then -- kapaklar tam boy hazırlansın, serinin içinde de kullanılıyor
            local f = w - math.floor(w * EN_ORAN)
            local g = h - math.floor(h * ORAN)
            local c = self.menu.cover_specs
            self.menu.cover_specs = { max_cover_w = c.max_cover_w + f, max_cover_h = c.max_cover_h + g }
            if self.cover_specs then self.cover_specs = self.menu.cover_specs end
        end
        self.show_progress_bar, self.has_description, self.been_opened, self.status, self.percent_finished = false, false, false, nil, nil
        if not ok then error(hata, 0) end
        if self._has_cover_image then
            local kap = self._underline_container[1]
            if yigin and kap and kap[1] then
                self._rm_yigin = Yigin:new{ dimen = Geom:new{ w = w, h = h }, arka = math.min(ARKA, #self._rm_kitaplar - 1), kap[1] }
                self._underline_container[1] = self._rm_yigin
                arka_kapaklar(self, self._rm_yigin)
            else
                rafa_koy(self)
            end
            return true
        end
        if self._underline_container[1] then self._underline_container[1]:free() end
        self._underline_container[1] = klasor_kutusu(self)
        return true
    end
    function Oge:init()
        self._rm_klasor = not (self.entry.is_file or self.entry.file)
        self._rm_satir = self._rm_klasor and self.menu._rm_liste
        self.do_hint_opened = false
        if not self._rm_satir and self.height > px(YAZI_Y) * 2.5 then
            self._rm_yazi = true
            self.height = self.height - px(YAZI_Y)
        end
        init(self)
        if self._rm_yazi and self._underline_container then self._underline_container.linesize = 0 end
    end
    function Oge:update()
        if self._rm_klasor and not self._rm_satir then
            local ok, oldu = pcall(klasor_kapagi, self)
            if ok and oldu then yazilari_sil(self); return end
            if not ok then
                logger.warn("reMarkable yaması, klasör kapağı:", oldu)
                self._rm_kitaplar = {}
            end
            self.filepath, self._has_cover_image = self.entry.path, nil
        end
        if self._rm_klasor then
            local ok, w = pcall(self._rm_satir and klasor_satiri or klasor_kutusu, self)
            if ok then
                self.is_directory = true
                if self.menu.cover_specs == nil then self.menu.cover_specs = false end
                if self._underline_container[1] then self._underline_container[1]:free() end
                self._underline_container[1] = w
                yazilari_sil(self)
                return
            end
            logger.warn("reMarkable yaması, klasör:", w)
        end
        kapaksiz = self
        local secik = secim_kumesi(self.menu) and self.entry.dim
        if secik then self.entry.dim = nil end -- KOReader seçilen kitabın kapağını kaldırıp yerine yazı koyuyor; kapak kalsın
        local iyi, hata = pcall(update, self)
        if secik then self.entry.dim = secik end
        kapaksiz = nil
        if not iyi then error(hata, 0) end
        rafa_koy(self)
        self.show_progress_bar, self.has_description = false, false
        yazilari_sil(self)
    end
    -- kapağın köşeleri hafif yuvarlak, çevresinde ince gri çizgi (beyaz kapak sayfada kaybolmasın)
    local function yumusat(bb, d, tek) -- tek: arkasında kapak var, yalnız sol köşeler
        local c, r, g = math.max(1, px(0.5)), px(5), KOYU
        bb:paintRect(d.x, d.y, d.w, c, g); bb:paintRect(d.x, d.y + d.h - c, d.w, c, g)
        bb:paintRect(d.x, d.y, c, d.h, g); bb:paintRect(d.x + d.w - c, d.y, c, d.h, g)
        for i = 0, r - 1 do
            local bos = math.floor(r - math.sqrt(r * r - (r - i - 0.5) ^ 2) + 0.5)
            for _, yy in ipairs({ d.y + i, d.y + d.h - 1 - i }) do
                if bos > 0 then
                    bb:paintRect(d.x, yy, bos, 1, Blitbuffer.COLOR_WHITE)
                    if not tek then bb:paintRect(d.x + d.w - bos, yy, bos, 1, Blitbuffer.COLOR_WHITE) end
                end
                bb:paintRect(d.x + bos, yy, c, 1, g)
                if not tek then bb:paintRect(d.x + d.w - bos - c, yy, c, 1, g) end
            end
        end
    end
    package.loaded["rm_kapak_susle"] = function(bb, d, bos) -- 2-koleksiyon.lua; bos: kapaksız kitap, yalnız çerçeve
        if not bos then koyulastir(bb, d.x, d.y, d.w, d.h) end
        yumusat(bb, d)
        if not bos then bb:darkenRect(d.x + px(3), d.y + 1, math.max(1, px(0.6)), d.h - 1, 0.3) end
    end
    local function izi_sil(m) -- 2-a-temizle.lua: başka kapaklar gelince eskisinin izi silinsin
        local t = package.loaded["rm_temizle"]
        local yer = tostring(m.path or m.title or "") .. "|" .. tostring(m.page) .. "|" .. tostring(m.item_table and #m.item_table)
        if not t or m._rm_iz == yer then return end
        local ilk = m._rm_iz == nil and m.name == "filemanager" -- açılışta ekran zaten baştan sona yenilenir
        m._rm_iz = yer
        if not ilk then t(m.show_parent or m, px(UST_Y), px(60)) end
    end
    -- Çizilen kapak saklanır: üstündeki pencere kapanınca küçültme, koyulaştırma yeniden yapılmaz, hazır resim konur.
    -- Kapak ya da yazı değişince (update) saklanan atılır.
    local birak = Oge.free
    function Oge:free(...)
        resmi_birak(self)
        if birak then return birak(self, ...) end
    end
    -- Seçim kipi: kapağın sağ alt köşesinde boş daire, seçilince siyah daire içinde tik. Saklanan resmin üstüne çizilir.
    local function secim_isareti(self, bb, x, y)
        local secim = self._rm_yazi and not self._rm_klasor and secim_kumesi(self.menu)
        if not secim then return end
        local k = self._rm_kapak or { x = 0, y = 0, w = self.width, h = self.height }
        local b, a, secili = px(30), px(5), self.entry.dim
        if secili then bb:lightenRect(x + k.x, y + k.y, k.w, k.h, 0.35) end
        local s = IconWidget:new{ icon = secili and "rm.secili" or "rm.secilmedi", width = b, height = b, alpha = true }
        s:paintTo(bb, x + k.x + k.w - b - a, y + k.y + k.h - b - a); s:free()
    end
    local dokun = Oge.onTapSelect
    function Oge:onTapSelect(...)
        local secim = self._rm_yazi and not self._rm_klasor and secim_kumesi(self.menu)
        if not secim then return dokun(self, ...) end
        local o, m = self.entry, self.menu -- yalnız bu kapak ve üstteki sayı yenilenir, öteki kapaklar kıpırdamaz
        o.dim = not o.dim and true or nil
        secim[m.name == "collections" and o.file or o.path or o.file] = o.dim
        local ust = m.title_bar or m.custom_title_bar
        local d = self.dimen:copy()
        d.h = math.max(d.h, self.height)
        UIManager:setDirty(m.show_parent or m, "ui", d)
        if ust and ust.dimen then UIManager:setDirty(nil, "ui", ust.dimen) end
        return true
    end
    local function ciz(self, bb, x, y)
        izi_sil(self.menu)
        local ad = self.menu.name
        local en, boy = self.width, self.height + px(YAZI_Y)
        local hal = table.concat({ x, y, en, boy, bb:getType(), bb:getRotation(), bb:getInverse(), Screen.night_mode and 1 or 0 }, " ")
        if self._rm_resim and self._rm_hal == hal then
            bb:blitFrom(self._rm_resim, x, y, 0, 0, en, boy)
            return
        end
        resmi_birak(self)
        self.menu.name = "collections" -- köşedeki koleksiyon yıldızı çizilmesin
        paintTo(self, bb, x, y)
        self.menu.name = ad
        if not self._rm_yazi then return end
        local ok, hata = pcall(function()
            local sol, en = x, self.width
            local kapak = self[1][1] and self[1][1][1]
            if (not self._rm_klasor or self._has_cover_image) and kapak and kapak.dimen and kapak.dimen.w >= self.width * 0.3 then
                sol = kapak.dimen.x
                en = kapak.dimen.w
                local k = kapak.dimen
                self._rm_kapak = { x = k.x - x, y = k.y - y, w = k.w, h = k.h }
                local iyi, h = pcall(koyulastir, bb, k.x, k.y, k.w, k.h)
                if not iyi and ffi_var then ffi_var = false; logger.warn("kitaplık, kapak koyuluğu:", h) end
                yumusat(bb, k, self._rm_yigin)
                bb:darkenRect(k.x + px(3), k.y + 1, math.max(1, px(0.6)), k.h - 1, 0.3) -- kapağın sırta yakın kıvrım çizgisi
                bb:lightenRect(k.x + px(3) + math.max(1, px(0.6)), k.y + 1, math.max(1, px(0.6)), k.h - 1, 0.25)
            end
            if not self[2] then
                local baslik, durum = yazilar(self)
                local yuz = Font:getFace("cfont", BOY.kitap)
                self[2] = TextWidget:new{ text = baslik, face = yuz, max_width = en, padding = 0 }
                self[3] = TextWidget:new{ text = durum, face = Font:getFace("cfont", BOY.durum), max_width = en, padding = 0,
                    fgcolor = KOYU }
            end
            local ust = y + self.height + px(5)
            self[2]:paintTo(bb, sol, ust)
            self[3]:paintTo(bb, sol, ust + self[2]:getSize().h)
            self.refresh_dimen = self.dimen:copy() -- kapak sonradan gelirse yazı da yenilensin
            if x >= 0 and y >= 0 and x + en <= bb:getWidth() and y + boy <= bb:getHeight() then
                pcall(function() -- bellek yetmezse saklanmaz, bir dahaki sefere yeniden çizilir
                    local r = Blitbuffer.new(self.width, boy, bb:getType())
                    r:blitFrom(bb, 0, 0, x, y, self.width, boy)
                    self._rm_resim, self._rm_hal = r, hal
                end)
            end
        end)
        if not ok then
            logger.warn("reMarkable yaması, yazı:", hata)
            self._rm_yazi = false
        end
    end
    function Oge:paintTo(bb, x, y)
        ciz(self, bb, x, y)
        local ok, hata = pcall(secim_isareti, self, bb, x, y)
        if not ok then logger.warn("kitaplık, seçim işareti:", hata) end
    end

    UIManager:nextTick(function()
        local fm = FileManager.instance
        if fm and fm.file_chooser then pcall(function() fm.file_chooser:updateItems(1) end) end
    end)
end
userpatch.registerPatchPluginFunc("coverbrowser", function()
    local ok, hata = pcall(kapak_yamasi)
    if not ok then logger.warn("reMarkable yaması, kapak:", hata) end
end)

-- KOReader güncellenmişse bir kez haber ver
local SURUM = "v2026.07.2" -- arayüzün denendiği sürüm
pcall(function()
    local f = io.open("git-rev", "r"); if not f then return end
    local simdi = (f:read("*l") or ""):gsub("%s+", ""); f:close()
    if simdi == "" or simdi == SURUM or G_reader_settings:readSetting("rm_bildirilen_surum") == simdi then return end
    UIManager:scheduleIn(3, function()
        G_reader_settings:saveSetting("rm_bildirilen_surum", simdi)
        UIManager:show(require("ui/widget/infomessage"):new{
            text = "Altyapı değişti (" .. simdi .. ").\n\nArayüz " .. SURUM ..
                " ile denenmişti. Bir yer eskisi gibi görünüyorsa uyarlanması gerekir.",
        })
    end)
end)

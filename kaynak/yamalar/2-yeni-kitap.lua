-- Yeni kitaplar: karta (nereye olursa olsun) kopyalanan kitap ana sayfada görünür; kablodan sonra bir kez "3 yeni kitap" ekranı çıkar.
-- Kitapların yeri değiştirilmez. "Tamam"a dokununca o kitaplar için bir daha çıkmaz; yalnız kapatılırsa sonraki açılışta yine çıkar.
-- Defter: koreader/settings/rm_yeni_kitap.lua. Kapatmak için bu dosyayı silin.
local KART, KOK = "/mnt/onboard", "/mnt/onboard/Kitaplar"
local BAKMA = { Listelerim = true, fonts = true, koreader = true, ["Exported Annotations"] = true, ["Digital Editions"] = true, screenshots = true } -- kitap olmayan klasörler (yalnız kartın kökünde)
local UZANTI = { epub = true, pdf = true, cbz = true, cbr = true, cb7 = true, cbt = true, fb2 = true, mobi = true, azw3 = true, azw = true, djvu = true, txt = true, zip = true, doc = true, docx = true, rtf = true }
local SATIR, SUTUN = 2, 3
local TAMAM_Y = 78

local Blitbuffer = require("ffi/blitbuffer")
local DataStorage = require("datastorage")
local Device = require("device")
local FileManager = require("apps/filemanager/filemanager")
local Geom = require("ui/geometry")
local LuaSettings = require("luasettings")
local ReadCollection = require("readcollection")
local TextWidget = require("ui/widget/textwidget")
local Font = require("ui/font")
local UIManager = require("ui/uimanager")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local Screen = Device.screen
local function px(n) return Screen:scaleBySize(n) end

-- 1) Kartı okumak ---------------------------------------------------------------
-- Mac bazen iki dosyaya aynı kısa adı verir; Kobo kartı denetlerken bunu bozukluk sayar, sağlam kitabın adını "FSCK0000.000" yapar.
-- Ad geri konur: önce settings/rm_kitaplar.txt'den (boy, yol; Mac'teki yükleyici/kart.py yazar), orada yoksa kitabın içindeki başlıktan.
local kayip = {}
local function icinden(yol) -- kitabın kendi başlığı ve türü
    local f = io.open(yol, "rb")
    if not f then return end
    local bas = f:read(4) or ""; f:close()
    if bas == "%PDF" then return nil, ".pdf" elseif bas:sub(1, 2) ~= "PK" then return end
    local opf, ad, tur
    local a = require("ffi/archiver").Reader:new()
    if not a:open(yol) then return end
    local resim
    for o in a:iterate() do
        if o.mode == "file" then
            local k = o.path:lower()
            if k:find("%.opf$") then opf = o.path elseif k:find("%.jpe?g$") or k:find("%.png$") then resim = true end
            if k:find("kobo[^/]*%.js$") or k:find("kobo[^/]*%.css$") or k:find("/kcc%-") then tur = ".kepub.epub" end
        end
    end
    if opf then
        local m = a:extractToMemory(opf) or ""
        local function al(e) local x = m:match("<dc:" .. e .. "[^>]*>%s*(.-)%s*</dc:" .. e .. ">"); return x and x:gsub("&amp;", "&"):gsub("&quot;", "”"):gsub("&apos;", "’"):gsub("&#39;", "’"):gsub("[/\\:*?\"<>|%c]", " ") end
        ad = al("title")
        local yazar = al("creator")
        if ad and ad ~= "" and yazar and yazar ~= "" then ad = ad .. " - " .. yazar end
        tur = tur or ".epub"
    end
    a:close()
    return ad ~= "" and ad or nil, tur or (resim and ".cbz")
end
local function adini_koy() -- true: en az bir kitabın adı geri kondu
    local l, oldu, liste = kayip, false, {}
    kayip = {}
    if #l == 0 then return false end
    local f = io.open(DataStorage:getSettingsDir() .. "/rm_kitaplar.txt", "r")
    if f then
        for satir in f:lines() do
            local boy, yol = satir:match("^(%d+)\t(.+)$")
            if boy then local k = boy .. (yol:match("^(.*)/") or ""); liste[k] = liste[k] or {}; table.insert(liste[k], yol) end
        end
        f:close()
    end
    for _, yol in ipairs(l) do
        local ok, hata = pcall(function()
            local klasor, boy, asil = yol:match("^(.*)/"), lfs.attributes(yol, "size"), nil
            if not boy or boy == 0 then return end
            for _, y in ipairs(liste[boy .. klasor:sub(#KART + 1)] or {}) do
                if not lfs.attributes(KART .. y, "mode") then asil = KART .. y; break end
            end
            if not asil then
                local ad, tur = icinden(yol)
                if not tur then return end -- kitap değil, dokunulmaz
                ad = ad or "Adı kaybolan kitap"
                local n = 1
                repeat asil = klasor .. "/" .. ad .. (n > 1 and " (" .. n .. ")" or "") .. tur; n = n + 1 until not lfs.attributes(asil, "mode")
            end
            local tamam, neden = os.rename(yol, asil)
            logger.info("yeni kitap: adı geri kondu,", asil, tamam and "tamam" or neden)
            oldu = oldu or tamam
        end)
        if not ok then logger.warn("yeni kitap, adı geri konamadı:", yol, hata) end
    end
    return oldu
end
local function tara(yol, ekle, derin, atla)
    for ad in lfs.dir(yol) do
        if ad:sub(1, 1) ~= "." and not ad:find("%.sdr$") and not (atla and atla[ad]) then
            local tam = yol .. "/" .. ad
            if ad:upper():find("^FSCK%d+%.%d+$") then kayip[#kayip + 1] = tam
            elseif UZANTI[(ad:match("%.(%w+)$") or ""):lower()] then
                if lfs.attributes(tam, "mode") == "file" then ekle(tam, ad) end
            elseif derin < 8 and lfs.attributes(tam, "mode") == "directory" then
                local ok, hata = pcall(tara, tam, ekle, derin + 1)
                if not ok then logger.warn("yeni kitap, klasör okunamadı:", tam, hata) end
            end
        end
    end
end
local function dis_tara() -- "Kitaplar" klasörünün dışındakiler
    local atla, t = { Kitaplar = true }, {}
    for ad in pairs(BAKMA) do atla[ad] = true end
    tara(KART, function(yol, ad) t[#t + 1] = { yol = yol, ad = ad } end, 0, atla)
    table.sort(t, function(a, b) return a.yol < b.yol end)
    return t
end
local dis
local function disaridakiler(yeniden)
    if yeniden or not dis then
        local ok, t = pcall(dis_tara)
        if not ok then logger.warn("yeni kitap, kart:", t); t = {} end
        dis = t
    end
    return dis
end

-- 2) Defter: bilinen = "Tamam" denmiş ya da eskiden beri duran kitaplar; gelis = yol -> { z = ne zaman görüldü, h = yaklaşık harf }
local defter, bekleyen
local function ac()
    defter = defter or LuaSettings:open(DataStorage:getSettingsDir() .. "/rm_yeni_kitap.lua")
    return defter
end
local function harf_say(yol) -- epub açılmadan, içindeki sayfaların boyundan
    if not yol:lower():find("%.epub$") then return 0 end
    local n = 0
    local ok, hata = pcall(function()
        local a = require("ffi/archiver").Reader:new()
        if not a:open(yol) then return end
        for o in a:iterate() do
            if o.mode == "file" and o.path:lower():find("%.x?html?$") then n = n + tonumber(o.size) end
        end
        a:close()
    end)
    if not ok then logger.warn("yeni kitap, boyu ölçülemedi:", yol, hata) end
    return math.floor(n * 0.6)
end
local function bak() -- yeni kitapların listesi
    local simdi, var, sira = os.time(), {}, {}
    local function ekle(yol, ad) var[yol] = ad; sira[#sira + 1] = yol end
    tara(KOK, ekle, 0)
    local d1 = disaridakiler(true)
    if adini_koy() then -- adlar değişti, baştan oku
        for k in pairs(var) do var[k] = nil end
        sira = {}
        tara(KOK, ekle, 0); d1 = disaridakiler(true); kayip = {}
    end
    for _, x in ipairs(d1) do ekle(x.yol, x.ad) end
    table.sort(sira)
    local d = ac()
    local bilinen, gelis = d:readSetting("bilinen"), d:readSetting("gelis") or {}
    local degisti = false
    if not bilinen then -- ilk çalışma: kitaplıktakiler eski sayılır; dışarıda durup hiç açılmamış olan yenidir
        bilinen, degisti = {}, true
        local acilan = {}
        for _, x in ipairs(require("readhistory").hist or {}) do acilan[x.file] = true end
        for yol in pairs(var) do
            if yol:sub(1, #KOK + 1) == KOK .. "/" or acilan[yol] then bilinen[yol] = true end
        end
    end
    -- yeri ya da klasörünün adı değişen kitap yeni değildir
    local tasinan = {}
    for yol in pairs(bilinen) do
        if not var[yol] then
            local ad = yol:match("([^/]+)$")
            tasinan[ad] = tasinan[ad] or {}
            table.insert(tasinan[ad], yol)
        end
    end
    local yeni = {}
    for _, yol in ipairs(sira) do
        if not bilinen[yol] then
            local eski = tasinan[var[yol]] and table.remove(tasinan[var[yol]])
            if eski then
                bilinen[yol], bilinen[eski], degisti = true, nil, true
                gelis[yol], gelis[eski] = gelis[eski], nil
            else
                if not gelis[yol] then gelis[yol], degisti = { z = simdi, h = harf_say(yol) }, true end
                yeni[#yeni + 1] = { yol = yol, ad = var[yol] }
            end
        end
    end
    for yol in pairs(bilinen) do if not var[yol] then bilinen[yol], degisti = nil, true end end -- silinen, yeniden atılırsa yine yeni sayılsın
    for yol in pairs(gelis) do if not var[yol] then gelis[yol], degisti = nil, true end end
    if degisti then
        d:saveSetting("bilinen", bilinen); d:saveSetting("gelis", gelis); d:flush()
    end
    return yeni
end
local function goruldu(l)
    local d = ac()
    local b = d:readSetting("bilinen") or {}
    for _, x in ipairs(l) do b[x.yol] = true end
    d:saveSetting("bilinen", b); d:flush()
end
package.loaded["rm_yeni"] = {
    bak = bak,
    goruldu = goruldu, -- 2-kablosuz.lua: kendi penceresinde gösterdiği kitaplar için "yeni kitap" ekranı bir daha çıkmasın
    kartta = function() -- 2-iki-sistem.lua: karttaki bütün kitapların yolu
        local t = {}
        tara(KOK, function(yol) t[#t + 1] = yol end, 0); kayip = {}
        for _, x in ipairs(disaridakiler(true)) do t[#t + 1] = x.yol end
        return t
    end,
    dis = disaridakiler, -- 2-remarkable.lua: ana sayfadaki listeye eklenir
    gelis = function() -- 2-remarkable.lua: yeni gelen, son okunanlar gibi başta durur; başka kitap okundukça geriye kayar
        local t = {}
        for yol, x in pairs(ac():readSetting("gelis") or {}) do t[yol] = x.z end
        return t
    end,
    hazirlanacak = function() -- 2-hazirla.lua
        local t = {}
        for yol, x in pairs(ac():readSetting("gelis") or {}) do
            if (x.h or 0) > 65000 then t[#t + 1] = { yol = yol, harf = x.h, ad = (yol:match("([^/]+)$"):gsub("%.kepub%.epub$", ""):gsub("%.epub$", ""):gsub("_", " ")) } end
        end
        table.sort(t, function(a, b) return a.yol < b.yol end)
        return t
    end,
}

-- 3) Ekran: Koleksiyon ekranının (2-koleksiyon.lua) kapak ve çubuk parçalarıyla -----------------------
local function kitap_penceresi(e, yol)
    local P = package.loaded["rm_pencere"]
    if not P then return e:ac_kitap(yol) end
    local en, HER = P.en(), 9
    local l = {}
    for ad in pairs(ReadCollection.coll) do
        l[#l + 1] = { ad = ad, baslik = e.coll:getCollectionTitle(ad), sira = (ReadCollection.coll_settings[ad] or {}).order or 0 }
    end
    table.sort(l, function(a, b) if a.sira ~= b.sira then return a.sira < b.sira end return a.ad < b.ad end)
    local p = P.pencere{ ui = e.coll.ui, name = "rm_yeni_koleksiyon" }
    p:kur({ P.baslik(e:ad(yol), "Hangi koleksiyona koyalım?", en), P.bosluk(6),
        P.liste{ width = en, say = #l, bir = HER, boy = 46, satir = function(i, gen, son)
            local x = l[i]
            return P.satir{ text = x.baslik, width = gen, height = px(46), isaretli = true, son = son,
                secili = function() return ReadCollection:isFileInCollection(yol, x.ad) end,
                callback = function()
                    if ReadCollection:isFileInCollection(yol, x.ad) then
                        ReadCollection:removeItem(yol, x.ad)
                    else
                        ReadCollection:addItem(yol, x.ad)
                        ReadCollection:write({ [x.ad] = true })
                    end
                    e:tazele()
                    p:yenile()
                end }
        end },
        P.bosluk(10),
        P.dugmeler({ { text = "Şimdi oku", callback = function() p:kapat(); e:ac_kitap(yol) end }, { text = "Bitti", callback = function() p:kapat() end } }, en) }):ac()
end

local Yeni
local function sinif()
    if Yeni then return Yeni end
    local Vitrin = package.loaded["rm_vitrin"]
    if not Vitrin then return end
    Yeni = Vitrin:extend{ name = "rm_yeni_kitap" }
    function Yeni:alt_kur()
        local e, P = self, package.loaded["rm_pencere"]
        local h, k = px(TAMAM_Y), px(22)
        local dugme = P.dugmeler({ { text = "Tamam", callback = function() e:tamam() end } }, self.dimen.w - 2 * k, { tur = "dolu", height = px(54), boy = 19 })
        return { getSize = function() return Geom:new{ w = e.dimen.w, h = h } end, free = function() dugme:free() end,
            paintTo = function(_, bb, x, y) dugme:paintTo(bb, x + k, y + math.floor((h - px(54)) / 2)) end,
            handleEvent = function(_, olay) return dugme:handleEvent(olay) end }
    end
    function Yeni:olcu() SATIR, SUTUN = self.dimen.w > self.dimen.h and 1 or 2, 3; self.kitap_say = SATIR * SUTUN end
    function Yeni:rm_satirlar() return { px(108), self.dimen.h } end
    function Yeni:oku() self.kac = math.max(1, math.ceil(#self.liste / (SATIR * SUTUN))) end
    function Yeni:ad(yol)
        local ok, o = pcall(function() return require("bookinfomanager"):getBookInfo(yol, false) end)
        local ad = ok and o and o.title
        if ad and ad ~= "" then return ad end
        return (yol:match("([^/]+)$"):gsub("%.kepub%.epub$", ""):gsub("%.%w+$", ""):gsub("_", " "))
    end
    function Yeni:nerede(yol)
        local t = {}
        for ad, c in pairs(ReadCollection.coll) do if c[yol] then t[#t + 1] = self.coll:getCollectionTitle(ad) end end
        table.sort(t)
        return #t > 0 and "✓ " .. table.concat(t, ", ") or "Koleksiyon seç"
    end
    function Yeni:kur()
        self:bosalt()
        self.sayfa = math.max(1, math.min(self.sayfa, self.kac))
        self.page, self.page_num, self.inner_dimen = self.sayfa, self.kac, self.dimen
        local W, k = self.dimen.w, px(22)
        local sag = self.kac > 1 and package.loaded["rm_kaydirma"] and px(38) or k
        local bas, son = px(112), self.dimen.h - self.alt:getSize().h
        self:yazi(#self.liste .. " yeni kitap", k, px(40), 28, W - 2 * k, nil, true)
        self:yazi("Hepsi ana sayfanda.", k, px(80), 16, W - 2 * k, Blitbuffer.COLOR_GRAY_4)
        local h, en = math.floor((son - bas) / SATIR), W - k - sag
        local kh = h - px(58)
        local kw = math.floor(kh * 2 / 3)
        if kw * SUTUN + px(14) * (SUTUN - 1) > en then kw = math.floor((en - px(14) * (SUTUN - 1)) / SUTUN); kh = math.floor(kw * 3 / 2) end
        local ara, eksik = math.floor((en - kw * SUTUN) / (SUTUN - 1)), {}
        for i = 1, SATIR * SUTUN do
            local x = self.liste[(self.sayfa - 1) * SATIR * SUTUN + i]
            if not x then break end
            local sx, sy = k + (i - 1) % SUTUN * (kw + ara), bas + math.floor((i - 1) / SUTUN) * h
            self:kapak({ yol = x.yol, ad = x.ad }, sx, sy, kw, kh, eksik)
            self:yazi(self:ad(x.yol), sx, sy + kh + px(4), 16, kw)
            self:yazi(self:nerede(x.yol), sx, sy + kh + px(27), 14, kw, Blitbuffer.COLOR_GRAY_4)
            self:yer(sx, sy + kh, kw, px(52), function() self:kitap(x.yol) end, true)
        end
        self:hazirlat(eksik)
    end
    function Yeni:kitap(yol) kitap_penceresi(self, yol) end
    function Yeni:ac_kitap(yol)
        goruldu({ { yol = yol } })
        require("apps/filemanager/filemanagerutil").openFile(self.coll.ui, yol, function() self:kapat() end)
    end
    function Yeni:tamam()
        goruldu(self.liste)
        self:kapat()
    end
    function Yeni:onTut() return true end
    function Yeni:onKaydir(_, g)
        if g.direction == "north" or g.direction == "west" then self:git(self.sayfa + 1)
        elseif g.direction == "south" or g.direction == "east" then self:git(self.sayfa - 1) end
        return true
    end
    return Yeni
end

-- 4) Kitaplık ilk açıldığında bir kez (kablo çıkınca KOReader yeniden başlar) -----------------------
local bakildi, bekliyor = false, false
local function dene(kalan)
    bekliyor = false
    local fm = FileManager.instance
    if bakildi or not fm or not fm.file_chooser then return end -- kitap açıksa kitaplığa dönünce
    local ust = UIManager._window_stack[#UIManager._window_stack]
    if not ust or ust.widget ~= fm then -- başka pencere açık, araya girme
        if kalan > 0 then bekliyor = true; UIManager:scheduleIn(5, function() dene(kalan - 1) end) end
        return
    end
    bakildi = true
    local ok, hata = pcall(function()
        local l = bak()
        logger.info("yeni kitap:", #l)
        if #l == 0 then return end
        local E = sinif()
        fm.file_chooser:refreshPath() -- ana sayfada başa gelsinler
        if not E then return end
        UIManager:show(E:new{ coll = fm.collections, liste = l }, "ui")
    end)
    if not ok then logger.warn("yeni kitap:", hata) end
end
package.loaded["rm_yeni"].dene = dene
local init = FileManager.init
function FileManager:init(...)
    local r = init(self, ...)
    if not bakildi and not bekliyor then
        bekliyor = true
        UIManager:scheduleIn(1.5, function() dene(24) end)
    end
    return r
end

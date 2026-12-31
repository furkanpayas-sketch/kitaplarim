-- Yazarlar: ana sayfada başlığa dokununca açılan pencerede "Bütün kitaplar"ın altında. Yazarlar alfabe sırasıyla, sağda kitap sayısı; üstteki harflerle atlanır;
-- yazara dokununca kitapları büyük kapaklarla çıkar. Aynı yazarın farklı yazılmış adları birleşir (aşağıdaki ES listesi). Kapatmak için bu dosyayı silin.
local BELIRSIZ = "Yazarı belli olmayan"
-- harfleri sadeleşmiş ad -> ekranda görünen ad
local ES = {
    ["abdulkerimkuseyri"] = "Abdülkerîm el-Kuşeyrî", ["ebulkasimabdulkerimibnhevazinelkuseyri"] = "Abdülkerîm el-Kuşeyrî", ["abdulkerimelkuseyri"] = "Abdülkerîm el-Kuşeyrî",
    ["dostoyevski"] = "Fyodor Mihayloviç Dostoyevski", ["fyodormihailovicdostoyevski"] = "Fyodor Mihayloviç Dostoyevski", ["fyodordostoyevski"] = "Fyodor Mihayloviç Dostoyevski",
    ["friedrichwilhelmnietzsche"] = "Friedrich Nietzsche", ["nietzsche"] = "Friedrich Nietzsche", ["schopenhauer"] = "Arthur Schopenhauer",
    ["harisbesedelmuhasibi"] = "Hâris el-Muhâsibî", ["hariselmuhasibi"] = "Hâris el-Muhâsibî",
    ["imamgazali"] = "İmam Gazâlî", ["imamigazali"] = "İmam Gazâlî", ["gazali"] = "İmam Gazâlî",
    ["ibnularabi"] = "Muhyiddin İbn Arabî", ["ibnarabi"] = "Muhyiddin İbn Arabî", ["muhyiddinibnarabi"] = "Muhyiddin İbn Arabî",
    ["fahreddinrazi"] = "Fahruddîn er-Râzî", ["fahreddinerrazi"] = "Fahruddîn er-Râzî", ["viktorpelevin"] = "Victor Pelevin",
    ["seyyahifakirevliyacelebi"] = "Evliya Çelebi", ["tolstoy"] = "Lev Tolstoy",
    ["bilinmiyor"] = false, ["unknown"] = false, ["anonim"] = false, ["kolektif"] = false, ["dergi"] = false, ["arapcametin"] = false, ["milliyet"] = false, ["acikkurancom"] = false, ["departmentofbasicenglish"] = false,
}
for k, v in pairs(package.loaded["rm_yazar_ek"] or {}) do ES[k] = v end -- yalnız bu Kobo'ya özel adlar (2-adlar.lua, pakete girmez)
local ONEK = { "^Prof%.%s*Dr%.%s*", "^Doç%.%s*Dr%.%s*", "^Dr%.%s*", "^Yayına Hazırlayan:%s*", "^Şerh:%s*", "^Çev[^ ]*:%s*" }

local DocumentRegistry = require("document/documentregistry")
local Screen = require("device").screen
local UIManager = require("ui/uimanager")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")

local HARF = { ["â"] = "a", ["ā"] = "a", ["á"] = "a", ["à"] = "a", ["ä"] = "a", ["î"] = "i", ["ī"] = "i", ["ı"] = "i", ["í"] = "i", ["û"] = "u", ["ū"] = "u", ["ü"] = "u", ["ú"] = "u",
    ["ö"] = "o", ["ô"] = "o", ["ø"] = "o", ["ó"] = "o", ["ş"] = "s", ["ç"] = "c", ["ğ"] = "g", ["é"] = "e", ["è"] = "e", ["ê"] = "e", ["ë"] = "e", ["ñ"] = "n",
    ["Â"] = "a", ["Á"] = "a", ["Ä"] = "a", ["Î"] = "i", ["İ"] = "i", ["Û"] = "u", ["Ü"] = "u", ["Ö"] = "o", ["Ô"] = "o", ["Ø"] = "o", ["Ş"] = "s", ["Ç"] = "c", ["Ğ"] = "g", ["É"] = "e" }
local SIRA = { ["ç"] = "c~", ["Ç"] = "c~", ["ğ"] = "g~", ["Ğ"] = "g~", ["ı"] = "h~", ["ö"] = "o~", ["Ö"] = "o~", ["ş"] = "s~", ["Ş"] = "s~", ["ü"] = "u~", ["Ü"] = "u~" } -- Türk alfabesi
local COK = "[\194-\244][\128-\191]*"
local function sade(s) return (s:gsub("I", "i"):gsub(COK, function(c) return HARF[c] or "" end):lower():gsub("[^%w]", "")) end
local function sira(s)
    return (s:gsub("I", "h~"):gsub(COK, function(c) return SIRA[c] or HARF[c] or "" end):lower():gsub("[^%w~ ]", ""):gsub("%d+", function(n) return ("0"):rep(8 - #n) .. n end))
end

local function ayir(s) -- "Ali Can, Veli Kan" iki yazardır; "Başo, Buson" ya da "Tolstoy, Lev" bölünmez
    local t = {}
    for parca in (s or ""):gsub(";", "\n"):gmatch("[^\n]+") do
        local l, hepsi = {}, true
        for x in parca:gmatch("[^,]+") do
            x = x:gsub("^%s+", ""):gsub("%s+$", "")
            if x ~= "" then l[#l + 1] = x; hepsi = hepsi and x:find("%S%s+%S") ~= nil end
        end
        if not hepsi then l = { (parca:gsub("^%s+", ""):gsub("%s+$", "")) } end
        for _, x in ipairs(l) do t[#t + 1] = x end
    end
    return t
end
local function duzelt(ad)
    for _, o in ipairs(ONEK) do ad = ad:gsub(o, "") end
    return (ad:gsub("%s*%b()%s*$", ""):gsub("%s+ve diğerleri$", ""):gsub("%s+", " "))
end

-- kitap -> yazar yazısı: ana sayfanın kayıtlarından tek sorguyla; düzgün adları 2-adlar.lua verir
local function kayitlar()
    local t = {}
    local B = require("bookinfomanager")
    B:openDbConnection()
    local r = B.db_conn:exec("SELECT directory, filename, title, authors FROM bookinfo;")
    if not r then return t end
    local bul = package.loaded["rm_duzgun_ad"]
    for i = 1, #r[1] do
        local yol, ad, yazar = r[1][i] .. r[2][i], r[3][i], r[4][i]
        local k = bul and bul(yol)
        if k and (not ad or ad == "" or ad:gsub("%s+", " ") == k[1]:gsub("%s+", " ")) then ad, yazar = k[2], k[3] end
        t[yol] = { ad = ad, yazar = yazar }
    end
    return t
end
local depo
local function topla()
    local n = package.loaded["rm_kitap_sayisi"] and package.loaded["rm_kitap_sayisi"]() or 0
    if depo and depo.n == n and os.time() - depo.zaman < 600 then return depo end
    local K, gruplar, sirali = kayitlar(), {}, {}
    local function ekle(anahtar, ad, b)
        local g = gruplar[anahtar]
        if not g then g = { l = {}, var = {}, adlar = {} }; gruplar[anahtar] = g; sirali[#sirali + 1] = g end
        if ad then g.adlar[ad] = (g.adlar[ad] or 0) + 1 end
        if not g.var[b.yol] then g.var[b.yol] = true; g.l[#g.l + 1] = b end
    end
    local function gez(d, derin)
        local ok, it, o = pcall(lfs.dir, d)
        if not ok then return end
        for f in it, o do
            if f:sub(1, 1) ~= "." and not f:find("%.sdr$") then
                local yol = d .. "/" .. f
                local tur = lfs.attributes(yol, "mode")
                if tur == "directory" then if derin < 8 then gez(yol, derin + 1) end
                elseif tur == "file" and not f:find("%.lua$") and DocumentRegistry:hasProvider(yol) then
                    local k, belli = K[yol] or {}, false
                    local b = { yol = yol, sira = sira(k.ad or f) }
                    for _, ad in ipairs(ayir(k.yazar)) do
                        ad = duzelt(ad)
                        local a = sade(ad)
                        if #a == 0 then a = ad end -- Latin harfi olmayan ad
                        if ES[a] ~= false and a ~= "" then
                            local e = ES[a]
                            ekle(e and sade(e) or a, e or ad, b)
                            belli = true
                        end
                    end
                    if not belli then ekle("", nil, b) end
                end
            end
        end
    end
    gez(((G_reader_settings:readSetting("home_dir") or "/mnt/onboard"):gsub("/+$", "")), 0)
    for _, g in ipairs(sirali) do
        local en
        for ad, kac in pairs(g.adlar) do -- en çok geçen yazım; eşitse Türkçe harfi çok olan
            if not en or kac > g.adlar[en] or kac == g.adlar[en] and (#ad > #en or #ad == #en and ad < en) then en = ad end
        end
        g.ad, g.sira = en or BELIRSIZ, en and sira(en) or "~~~" -- belirsizler en sonda
        g.adlar, g.var = nil, nil
        table.sort(g.l, function(x, y) if x.sira ~= y.sira then return x.sira < y.sira end return x.yol < y.yol end)
    end
    table.sort(sirali, function(x, y) if x.sira ~= y.sira then return x.sira < y.sira end return x.ad < y.ad end)
    sirali.n, sirali.zaman = n, os.time()
    depo = sirali
    return depo
end

local Sayfa -- bir yazarın kitapları: "Okumaya devam et"in içiyle aynı görünüş
local function sinif()
    if Sayfa then return Sayfa end
    Sayfa = package.loaded["rm_devam"].Hepsi:extend{ name = "rm_yazar" }
    function Sayfa:alt_kur()
        return package.loaded["rm_alt_cubuk"](self.coll.ui, 1, function(i)
            self:kapat()
            if self.pencere then self.pencere:kapat() end
            return i == 1
        end)
    end
    function Sayfa:oku() self.liste, self.kac = self.kitaplar, math.max(1, math.ceil(#self.kitaplar / self.kitap_say)) end
    function Sayfa:kitap(yol)
        require("apps/filemanager/filemanagerutil").openFile(self.coll.ui, yol, function()
            self:kapat()
            if self.pencere then self.pencere:kapat() end
        end)
    end
    function Sayfa:onTut() return true end
    return Sayfa
end

-- harf sırası: yalnız listede olan harfler, iki satır; dokununca o harfin ilk yazarına gider
local BUYUK = { ["c~"] = "Ç", ["g~"] = "Ğ", ["h~"] = "I", i = "İ", ["o~"] = "Ö", ["s~"] = "Ş", ["u~"] = "Ü" }
local function harfler(t)
    local l, son = {}, nil
    for i, g in ipairs(t) do
        local h = g.sira:match("^%a~?")
        if h and h ~= son then l[#l + 1] = { ad = BUYUK[h] or h:upper(), ilk = i }; son = h end
    end
    return l
end
local Blitbuffer, Geom, InputContainer = require("ffi/blitbuffer"), require("ui/geometry"), require("ui/widget/container/inputcontainer")
local Harfler = InputContainer:extend{}
function Harfler:init()
    self.kat = math.ceil(#self.l / 2)
    self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = self.height }
    self.ges_events = { Bas = { require("ui/gesturerange"):new{ ges = "tap", range = self.dimen } } }
end
function Harfler:getSize() return self.dimen end
function Harfler:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, y
    local en, boy, sec = self.width / self.kat, self.height / 2, 1
    for i, h in ipairs(self.l) do if h.ilk <= self.simdi() then sec = i end end
    for i, h in ipairs(self.l) do
        local sx, sy = x + ((i - 1) % self.kat) * en, y + math.floor((i - 1) / self.kat) * boy
        local w = require("ui/widget/textwidget"):new{ text = h.ad, face = require("ui/font"):getFace("cfont", 19), bold = i == sec, padding = 0, fgcolor = Blitbuffer.COLOR_BLACK }
        local b = w:getSize()
        if i == sec then
            local k = math.floor(boy * 0.88)
            bb:paintRoundedRect(math.floor(sx + (en - k) / 2), math.floor(sy + (boy - k) / 2), k, k, Blitbuffer.gray(0.12), math.floor(k / 4))
        end
        w:paintTo(bb, math.floor(sx + (en - b.w) / 2), math.floor(sy + (boy - b.h) / 2))
        w:free()
    end
end
function Harfler:onBas(_, g)
    local i = math.floor((g.pos.y - self.dimen.y) / (self.height / 2)) * self.kat + math.floor((g.pos.x - self.dimen.x) / (self.width / self.kat)) + 1
    if self.l[i] then self.git(self.l[i].ilk) end
    return true
end

local yer = 1 -- listede en üstteki satır
local function pencere(ui)
    local P, t = package.loaded["rm_pencere"], topla()
    local en, p, BOY = P.en(), P.pencere{ ui = ui, name = "rm_yazarlar" }, 50
    local bir = math.max(4, math.floor((Screen:getHeight() * 0.94 - P.px(200)) / P.px(BOY)))
    p:kur({ P.baslik("Yazarlar", nil, en), P.bosluk(4),
        Harfler:new{ l = harfler(t), width = en, height = P.px(84), simdi = function() return p.liste:ilk_satir() end,
            git = function(i) p.liste:git(i) end }, P.bosluk(8),
        P.liste{ width = en, say = #t, bir = bir, boy = BOY, ilk = yer, degisti = function() yer = p.liste:ilk_satir(); p:yenile() end, satir = function(i, gen, son)
            local g = t[i]
            return P.satir{ text = g.ad, sag = tostring(#g.l), width = gen, height = P.px(BOY), son = son, callback = function()
                UIManager:show(sinif():new{ coll = ui.collections, kitaplar = g.l, baslik = g.ad, pencere = p }, "ui")
            end }
        end } })
    p:ac()
end
package.loaded["rm_yazarlar"] = { ac = function(ui)
    local ok, hata = pcall(pencere, ui)
    if not ok then logger.warn("yazarlar:", hata) end
end, topla = topla, ayir = ayir, sade = sade }

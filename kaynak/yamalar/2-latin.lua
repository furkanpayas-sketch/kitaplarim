-- Latin harfle yazılmış Arapça kelimeler (Sidretu, takva, Furkan, el-hamdü) Kur'an anlam sözlüğünde açılır.
-- Dizin: koreader/data/latin_arapca.sqlite (latin.py üretir). Kapatmak için bu dosyayı silin.
local DataStorage = require("datastorage")
local ReaderDictionary = require("apps/reader/modules/readerdictionary")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local DIZIN = DataStorage:getDataDir() .. "/data/latin_arapca.sqlite"
local EN_COK = 6 -- seçimde en çok bu kadar Latin kelime varken bakılır

-- latin.py'deki kat() ile aynı: şapka, kesme işareti ve büyük harf fark etmez
local KAT = { ["â"] = "a", ["Â"] = "a", ["ā"] = "a", ["î"] = "i", ["Î"] = "i", ["ī"] = "i", ["ı"] = "i", ["İ"] = "i",
    ["û"] = "u", ["Û"] = "u", ["ū"] = "u", ["ü"] = "u", ["Ü"] = "u", ["ö"] = "o", ["Ö"] = "o", ["ğ"] = "g", ["Ğ"] = "g",
    ["Ç"] = "ç", ["Ş"] = "ş", ["ç"] = "ç", ["ş"] = "ş" }
local function kat(s)
    return (s:gsub("[%z\1-\127\194-\244][\128-\191]*", function(c)
        if #c > 1 then return KAT[c] or "" end
        c = c:lower()
        return c:match("[a-z]") or ""
    end))
end
local function kesmeli(s) -- her türlü kesme işareti ' olsun
    return (s:gsub("\226\128[\152\153\155]", "'"):gsub("\202[\188-\191]", "'"):gsub("\194\180", "'"):gsub("`", "'"))
end

local EKLER = {} -- Türkçe ekler, uzun olan önce
for e in ([[larindan lerinden larinin lerinin larina lerine larini lerini larin lerin lardan lerden larda lerde lara lere lari leri
    lar ler sindan sinden sundan sinin sunun sina sine suna sini sunu ndan nden inda inde unda dan den tan ten nda nde nin nun
    yla yle dir dur tir tur imiz umuz miz muz iniz unuz lik luk yi yu ya ye na ne da de ta te in un im um li lu si su la le
    i u a e m]]):gmatch("%S+") do EKLER[#EKLER + 1] = e end
table.sort(EKLER, function(a, b) if #a ~= #b then return #a > #b end return a < b end)
local HAL = { "tun", "tin", "ten", "tan", "un", "in", "en", "an", "u", "i", "e", "a" } -- Arapça hareke sonları
local ON = { "vel", "bil", "fil", "vessa", "el", "ve", "fe", "bi", "li" }

local function adaylar(w) -- adaylar, Türkçe ekleri soyulmadan önceki aday sayısı
    local t, var = {}, {}
    local function koy(k) if #k >= 3 and not var[k] then var[k] = true; t[#t + 1] = k end end
    local k = kat(w)
    koy(k)
    local l = w:match("^(.+)'[lsrnztdLSRNZTD]$") -- sidretü'l
    if l then k = kat(l); koy(k) end
    local bas = w:match("^(.+)'[^']+$") -- Furkan'ı
    if bas then koy(kat(bas)) end
    for _, h in ipairs(HAL) do
        if #k - #h >= 4 and k:sub(-#h) == h then koy(k:sub(1, -#h - 1)) end
    end
    if k:match("^.+t[uiea]n?$") and #k >= 6 then koy((k:gsub("t[uiea]n?$", ""))) end -- sidretu -> sidre
    local yalin = #t
    local function ekler(x, en_az)
        local s = {}
        for _, e in ipairs(EKLER) do
            if #x - #e >= en_az and x:sub(-#e) == e then s[#s + 1] = x:sub(1, -#e - 1); koy(s[#s]) end
        end
        return s
    end
    for _, x in ipairs(ekler(k, 4)) do ekler(x, 4) end
    for _, o in ipairs(ON) do
        if #k - #o >= 5 and k:sub(1, #o) == o then koy(k:sub(#o + 1)) end
    end
    return t, yalin
end

local function sorgu() -- anahtar -> madde başları ("\n" ile ayrılmış)
    if lfs.attributes(DIZIN, "mode") ~= "file" then return end
    local db = require("lua-ljsqlite3/init").open(DIZIN, "ro")
    local st = db:prepare("SELECT v FROM l WHERE k = ?;")
    return function(k)
        local r = st:reset():bind(k):step()
        return r and r[1]
    end, function() st:close(); db:close() end
end

local BOS = { el = true, er = true, es = true, ["eş"] = true, en = true, et = true, ez = true, ed = true, ul = true, il = true,
    al = true, ve = true, bi = true, fi = true, ["l"] = true, ibn = true, bin = true, de = true, da = true, bir = true, bu = true }
local function bul(metin, sor)
    local s, t, var, n = kesmeli(metin), {}, {}, 0
    for w in s:gmatch("[^%s%-/]+") do
        if not BOS[kat(w)] then
            n = n + 1
            if n > EN_COK then return end
            local A, yalin = adaylar(w)
            local v = A[1] and (sor(A[1]) or sor("=" .. A[1])) -- "" = bilinen Türkçe kelime, Arapça sayma
            for i = 2, #A do v = v or sor(A[i]) end
            for i = 1, yalin do v = v or sor("~" .. A[i]:gsub("e", "a")) end -- e ile a ayrılmaz: sidretu, sidratu
            for m in (v or ""):gmatch("[^\n]+") do
                if not var[m] then var[m] = true; t[#t + 1] = m end
            end
        end
    end
    return #t > 0 and t or nil
end
package.loaded["rm_latin"] = { kat = kat, bul = bul }

local function latin(self, metin, sozlukler, once)
    if metin:find("[%d@]") or #metin > 80 then return end
    local dil = self.ui and self.ui.doc_props and self.ui.doc_props.language
    local turkce = package.loaded["rm_turkce_kitap"] -- 2-dil.lua: dosyası yanlışlıkla İngilizce etiketli Türkçe kitaplar
    if turkce and self.ui and self.ui.document and turkce(self.ui.document.file) then dil = "tr" end
    if type(dil) == "string" and dil:lower():match("^en") and not metin:find("[\196\197]") then return end -- İngilizce kitapta İngilizce sözlük
    local sor, bitir = sorgu()
    if not sor then return end
    local ok, M = pcall(bul, metin, sor)
    bitir()
    if not ok then error(M) end
    if not M then return end
    local R = once(self, table.concat(M, " "), sozlukler, false)
    if type(R) ~= "table" or not R[1] or R[1].no_result then return end
    if R[1].dict == "Kelime kelime" then R[1].word = metin end
    return R
end

local once = ReaderDictionary.startSdcv
function ReaderDictionary:startSdcv(word, dict_names, fuzzy_search)
    local asil = once(self, word, dict_names, fuzzy_search)
    if type(word) ~= "string" or word:find("[\216-\219][\128-\191]") or type(asil) ~= "table" or asil.lookup_cancelled then return asil end
    local ok, R = pcall(latin, self, word, dict_names, once)
    if not ok then logger.warn("latin arama:", R); return asil end
    if not R then return asil end
    if asil[1] and not asil[1].no_result then
        for _, r in ipairs(asil) do R[#R + 1] = r end
    end
    return R
end

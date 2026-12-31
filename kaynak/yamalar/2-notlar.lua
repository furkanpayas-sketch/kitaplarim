-- Bütün kitaplardaki altı çizili yerler, notlar ve biten kitaplar tek yerden: uyku ekranındaki cümle (2-uyku.lua), okuma özeti (2-takvim.lua),
-- telefondaki "Notlarım" sayfası (2-kablosuz.lua) buradan alır. Kitap kayıtları yalnız okunur; değişmeyen kayıt bir daha açılmaz (ara kayıt: cache/rm_notlar.lua).
-- Kapatmak için bu dosyayı silin.
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local EN_AZ, EN_COK = 20, 240 -- uyku ekranına çıkacak cümlenin boyu (harf)
local ANAHTAR, SIRA = "rm_uyku_soz_kapali", "rm_uyku_soz_sira"
local SURUM = 1

local function duz(s) return type(s) == "string" and (s:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")) or "" end
local function cizilenler(L)
    local t = {}
    for _, a in ipairs(L or {}) do
        local y, n = duz(a.text), duz(a.note)
        if a.drawer and (y ~= "" or n ~= "") then t[#t + 1] = { y = y, n = n ~= "" and n or nil, b = duz(a.chapter), z = type(a.datetime) == "string" and a.datetime:sub(1, 10) or "" } end
    end
    return t
end

local ara -- kayıt dosyası -> { m = zaman, b = boy, ad, yazar, bitti = gün, l = çizilenler }
local function ara_yolu() return require("datastorage"):getDataDir() .. "/cache/rm_notlar.lua" end
local function ara_ac()
    if ara then return end
    local ok, t = pcall(dofile, ara_yolu())
    ara = ok and type(t) == "table" and t.surum == SURUM and type(t.k) == "table" and t.k or {}
end
local function kayit(sdr, o) -- değişmediyse ara kayıttan; dönen ikinci: yeniden okundu
    local k = ara[sdr]
    if type(k) == "table" and k.m == o.modification and k.b == o.size and type(k.l) == "table" then return k end
    k = { m = o.modification, b = o.size, l = {} }
    local ok, hata = pcall(function()
        local ds = require("docsettings").openSettingsFile(sdr)
        local p, s = ds:readSetting("doc_props") or {}, ds:readSetting("summary") or {}
        k.ad, k.yazar = duz(p.display_title or p.title), duz(p.authors)
        if s.status == "complete" and type(s.modified) == "string" then k.bitti = s.modified:sub(1, 10) end
        k.l = cizilenler(ds:readSetting("annotations"))
    end)
    if not ok then logger.warn("notlar:", hata) end
    return k, true
end
local kirli = false -- önden okunanlar henüz karta yazılmadı
local function tara(yazma) -- { { ad, yazar, bitti, l }… }, son okunan önde
    local DocSettings = require("docsettings")
    ara_ac()
    local RUI = package.loaded["apps/reader/readerui"]
    local acik = RUI and RUI.instance
    local t, yeni, degisti, yer = {}, {}, kirli, {}
    for _, h in ipairs(require("readhistory").hist or {}) do
        local yol = h.file
        local sdr = yol and DocSettings:findSidecarFile(yol, true)
        local o = sdr and lfs.attributes(sdr)
        local k
        if o then
            local okundu
            k, okundu = kayit(sdr, o)
            degisti = degisti or okundu or false
            yeni[sdr] = k
        end
        local l = k and k.l
        if acik and acik.document and acik.document.file == yol and acik.annotation then l = cizilenler(acik.annotation.annotations) end -- açık kitabın kaydı henüz yazılmamış olabilir
        if k then
            local duzgun = package.loaded["rm_duzgun_ad"]
            local iyi, d = pcall(duzgun or function() end, yol)
            d = iyi and type(d) == "table" and d or {}
            local ad = type(d[2]) == "string" and d[2] or k.ad ~= "" and k.ad or (yol:match("([^/]+)$") or ""):gsub("%.kepub%.epub$", ""):gsub("%.%w+$", "")
            local yazar = type(d[3]) == "string" and d[3] or k.yazar or ""
            local ayni = yer[ad .. "\n" .. yazar] -- büyük kitabın hafif hâli de aynı kitaptır
            if ayni then
                ayni.bitti = ayni.bitti or k.bitti
                local var = {}
                for _, x in ipairs(ayni.l) do var[x.y .. "\n" .. (x.n or "")] = true end
                for _, x in ipairs(l) do if not var[x.y .. "\n" .. (x.n or "")] then ayni.l[#ayni.l + 1] = x end end
            else
                local kopya = {}
                for i, x in ipairs(l) do kopya[i] = x end
                ayni = { ad = ad, yazar = yazar, bitti = k.bitti, l = kopya }
                yer[ad .. "\n" .. yazar] = ayni
                t[#t + 1] = ayni
            end
        end
    end
    for s in pairs(ara) do if not yeni[s] then degisti = true end end
    ara = yeni
    if degisti and not yazma then
        kirli = false
        local ok, hata = pcall(function()
            local gecici = ara_yolu() .. ".yeni"
            local f = assert(io.open(gecici, "w"))
            f:write("return ", require("dump")({ surum = SURUM, k = ara }), "\n")
            f:close()
            assert(os.rename(gecici, ara_yolu()))
        end)
        if not ok then logger.warn("notlar, ara kayıt:", hata) end
    end
    return t
end

local function arapca(s) -- harflerin çoğu Arapça mı
    local a, h = 0, 0
    for c in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        local b = c:byte()
        if b >= 0xD8 and b <= 0xDB then a = a + 1 elseif b > 127 or c:match("%a") then h = h + 1 end
    end
    return a > h
end
local function boy(s) return select(2, s:gsub("[^\128-\191]", "")) end
local function ortak(a, b) while b > 0 do a, b = b, a % b end return a end
local function acik() return not G_reader_settings:isTrue(ANAHTAR) end
local son, son_an
package.loaded["rm_notlar"] = {
    hepsi = function(yazma) -- altı çizili yeri olan kitaplar
        local t = {}
        for _, k in ipairs(tara(yazma)) do if #k.l > 0 then t[#t + 1] = k end end
        return t
    end,
    donem = function(a, b) -- a <= gün < b ("2026-12-25"): biten kitap, altı çizilen cümle
        local biten, cizilen = 0, 0
        if not son or math.abs(os.time() - son_an) > 60 then son, son_an = tara(), os.time() end -- takvimde sekme değiştirirken kart yeniden taranmasın
        for _, k in ipairs(son) do
            if k.bitti and k.bitti >= a and k.bitti < b then biten = biten + 1 end
            for _, x in ipairs(k.l) do if x.z >= a and x.z < b then cizilen = cizilen + 1 end end
        end
        return biten, cizilen
    end,
    soz = function() -- uyku ekranında sıradaki cümle: { yazi, kitap, yazar, arap }
        if not acik() then return end
        local L = {}
        for _, k in ipairs(tara()) do
            for _, x in ipairs(k.l) do
                if #x.y >= EN_AZ and #x.y <= 3 * EN_COK then
                    local n = boy(x.y)
                    if n >= EN_AZ and n <= EN_COK and select(2, x.y:gsub(" ", "")) >= 3 then L[#L + 1] = { x.y, k } end
                end
            end
        end
        if #L == 0 then return end
        local s, adim = (tonumber(G_reader_settings:readSetting(SIRA)) or -1) + 1, 7 -- art arda aynı kitaptan gelmesin, hepsi bir kez çıkmadan başa dönmesin
        while ortak(adim, #L) > 1 do adim = adim + 1 end
        G_reader_settings:saveSetting(SIRA, s)
        local x = L[s * adim % #L + 1]
        return { yazi = x[1], kitap = x[2].ad, yazar = x[2].yazar, arap = arapca(x[1]) }
    end,
    acik = acik,
    degistir = function() G_reader_settings:saveSetting(ANAHTAR, acik()) end,
}

-- Hiç okunmamış kayıtlar kitaplıkta boş dururken birer birer okunur; uykuya geçerken ya da takvim açılırken bekletmesin
local FileManager = require("apps/filemanager/filemanager")
local UIManager = require("ui/uimanager")
local basladi = false
local function onden(i)
    local h = (require("readhistory").hist or {})[i]
    if not h or not FileManager.instance then
        if kirli then pcall(tara) end
        return
    end
    local ok, okundu = pcall(function()
        ara_ac()
        local sdr = h.file and require("docsettings"):findSidecarFile(h.file, true)
        local o = sdr and lfs.attributes(sdr)
        if not o then return end
        local k, yeni = kayit(sdr, o)
        if yeni then ara[sdr] = k; kirli = true end
        return yeni
    end)
    UIManager:scheduleIn(ok and okundu and 0.5 or 0.05, function() onden(i + 1) end)
end
local init = FileManager.init
function FileManager:init(...)
    local r = init(self, ...)
    if not basladi then
        basladi = true
        UIManager:scheduleIn(12, function() basladi = false; onden(1) end)
    end
    return r
end

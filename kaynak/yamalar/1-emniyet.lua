-- Sistem yeniliğinin emniyeti: yeni dosyalar konmadan eskileri rm_onceki'ye alınır. Yarım kalırsa ya da yeni hâliyle
-- KOReader iki kez açılamazsa, bir sonraki açılışta her şey kendiliğinden eski hâline döner (öbür yamalardan önce çalışır).
-- rm_deneniyor: "kuruluyor|deneniyor <kaç açılış> <sürüm>"; 2-yenilik.lua düzgün açılınca siler. Bu dosya internetten YENİLENMEZ.
local ok, hata = pcall(function()
    local lfs = require("libs/libkoreader-lfs")
    local ANA = require("datastorage"):getDataDir()
    local E, ISARET, GERI = ANA .. "/rm_onceki", ANA .. "/rm_deneniyor", ANA .. "/rm_geri_dondu"
    local function oku(yol)
        local f = io.open(yol, "rb")
        if not f then return end
        local s = f:read("*a"); f:close()
        return s
    end
    local function yaz(yol, s)
        local f = io.open(yol .. ".y", "wb")
        if not f then return false end
        local iyi = f:write(s) and f:flush()
        pcall(function() require("ffi/util").fsyncOpenedFile(f) end)
        f:close()
        return iyi and os.rename(yol .. ".y", yol) and lfs.attributes(yol, "size") == #s
    end
    local function izinli(y) -- yalnız kendi dosyalarımız
        return not y:find("..", 1, true) and (y:match("^patches/[^/]+$") or y:match("^icons/[^/]+$") or y:match("^data/[^/]+$")) and true or false
    end
    local function geri()
        local no = tonumber((oku(ISARET) or ""):match("(%d+)%s*$")) or 0
        yaz(ISARET, "kuruluyor 0 " .. no) -- geri dönüş de yarım kalırsa baştan yapılsın
        for tur, y in (oku(E .. "/liste.txt") or ""):gmatch("(%u) ([^\n]+)\n") do
            if izinli(y) then
                if tur == "Y" then os.remove(ANA .. "/" .. y)
                else
                    local s = oku(E .. "/" .. y)
                    if s then yaz(ANA .. "/" .. y, s) end
                end
            end
        end
        yaz(GERI, tostring(no))
        os.remove(ANA .. "/rm_yama_sayac")
        os.remove(ISARET)
        os.execute("sync")
    end
    -- l: { { y = "patches/x.lua", kaynak = inen dosya } }, sil: { "patches/2-x.lua" }. Olmazsa hiçbir şey değişmemiş olur.
    local function kur(l, sil, no)
        if lfs.attributes(E, "mode") == "directory" then require("ffi/util").purgeDir(E) end
        for _, k in ipairs({ "", "/patches", "/icons", "/data" }) do lfs.mkdir(E .. k) end
        local liste, boylar = {}, {}
        local function sakla(y)
            if not izinli(y) then return false end
            local s = oku(ANA .. "/" .. y)
            liste[#liste + 1] = (s and "E " or "Y ") .. y .. "\n"
            return not s or yaz(E .. "/" .. y, s)
        end
        for _, x in ipairs(l) do
            boylar[x.y] = lfs.attributes(x.kaynak, "size")
            if not boylar[x.y] or not sakla(x.y) then return false end
        end
        for _, y in ipairs(sil or {}) do
            if lfs.attributes(ANA .. "/" .. y, "mode") then boylar[y] = 0; if not sakla(y) then return false end end
        end
        local LISTE = "patches/rm_liste.txt" -- 1-onar.lua'nın boy listesi de yeni dosyalara uysun
        local eski = not boylar[LISTE] and oku(ANA .. "/" .. LISTE)
        if eski and not sakla(LISTE) then return false end
        if not yaz(E .. "/liste.txt", table.concat(liste)) or not yaz(ISARET, "kuruluyor 0 " .. (no or 0)) then return false end
        os.execute("sync")
        local iyi = true
        for _, x in ipairs(l) do
            iyi = os.rename(x.kaynak, ANA .. "/" .. x.y) and lfs.attributes(ANA .. "/" .. x.y, "size") == boylar[x.y]
            if not iyi then break end
        end
        if not iyi then geri(); os.remove(GERI); return false end
        for _, y in ipairs(sil or {}) do os.remove(ANA .. "/" .. y) end
        if eski then
            local t = {}
            for boy, y in eski:gmatch("(%d+)\t([^\n]+)") do
                local b = boylar[y] or tonumber(boy)
                if b > 0 then t[#t + 1] = b .. "\t" .. y .. "\n" end
                boylar[y] = nil
            end
            for y, b in pairs(boylar) do if b > 0 and not y:match("^patches/1%-") then t[#t + 1] = b .. "\t" .. y .. "\n" end end
            yaz(ANA .. "/" .. LISTE, table.concat(t))
        end
        yaz(ISARET, "deneniyor 0 " .. (no or 0))
        os.execute("sync")
        return true
    end
    package.loaded["rm_emniyet"] = { kur = kur, geri = geri, isaret = ISARET, geri_dondu = GERI,
        degisen = function() local t = {}; for y in (oku(E .. "/liste.txt") or ""):gmatch("%u ([^\n]+)\n") do t[y] = true end; return t end }

    local durum, n, no = (oku(ISARET) or ""):match("^(%a+) (%d+) (%d+)")
    if not durum then os.remove(ISARET); return end
    if durum == "kuruluyor" or tonumber(n) >= 2 then
        require("logger").warn("emniyet: yenilik açılamadı, eski hâline dönülüyor", durum, n, no)
        geri()
    else
        yaz(ISARET, "deneniyor " .. n + 1 .. " " .. no)
    end
end)
if not ok then require("logger").warn("emniyet:", hata) end

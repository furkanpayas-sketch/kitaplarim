-- Kobo açılırken kartı denetler ve bazen sağlam bir dosyanın adını "FSCK0000.000" yapar; o özellik sessizce kaybolur.
-- Öbür yamalardan önce çalışır: boyu, eksik olan dosyayla aynı olan FSCK dosyasına asıl adını geri verir.
-- Liste: patches/rm_liste.txt (boy, klasör/ad; yükleyici/yukle.sh ve paket.py yazar)
local ok, hata = pcall(function()
    local lfs = require("libs/libkoreader-lfs")
    local kok = require("datastorage"):getDataDir()
    local f = io.open(kok .. "/patches/rm_liste.txt", "r")
    if not f then return end
    local kayip
    for _, k in ipairs({ "patches", "icons", "data", "fonts/kitap" }) do
        if lfs.attributes(kok .. "/" .. k, "mode") == "directory" then
            for ad in lfs.dir(kok .. "/" .. k) do
                if ad:upper():match("^FSCK%d+%.%d+$") then
                    kayip = kayip or {}
                    kayip[#kayip + 1] = { klasor = k, yol = kok .. "/" .. k .. "/" .. ad }
                end
            end
        end
    end
    if kayip then
        for satir in f:lines() do
            local boy, klasor, ad = satir:match("^(%d+)\t(.+)/([^/]+)$")
            local asil = ad and kok .. "/" .. klasor .. "/" .. ad
            if asil and not lfs.attributes(asil, "mode") then
                for _, x in ipairs(kayip) do
                    if not x.oldu and x.klasor == klasor and lfs.attributes(x.yol, "size") == tonumber(boy) then
                        x.oldu = os.rename(x.yol, asil)
                        require("logger").info("onar: geri kondu,", klasor .. "/" .. ad, x.oldu and "tamam" or "olmadı")
                        break
                    end
                end
            end
        end
    end
    f:close()
end)
if not ok then require("logger").warn("onar:", hata) end

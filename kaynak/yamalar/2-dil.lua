-- Türkçe olduğu hâlde dosyasında İngilizce, Arapça… diye etiketlenmiş kitaplar satır sonunda Türkçe kurallarıyla hecelensin.
-- Liste: .adds/arama/dil.txt (yükleyici/dizin.py üretir). Dil elle değiştirilirse ona dokunulmaz. Kapatmak için bu dosyayı silin.
local LISTE = "/mnt/onboard/.adds/arama/dil.txt"
local ReaderTypography = require("apps/reader/modules/readertypography")
local logger = require("logger")

local liste
local function bak(yol) -- nil: listede yok; false: yalnız kitabın etiketi yanlış; true: sayfaların içinde de yanlış
    if not liste then
        liste = {}
        local f = io.open(LISTE, "r")
        if f then
            for l in f:lines() do
                local y, ic = l:match("^(.-)\t(%d)")
                if y then liste[y] = ic == "1" end
            end
            f:close()
        end
    end
    return liste[yol]
end
package.loaded["rm_turkce_kitap"] = function(yol) return yol ~= nil and bak(yol) ~= nil end

local onReadSettings = ReaderTypography.onReadSettings
function ReaderTypography:onReadSettings(config, ...)
    local ok, hata = pcall(function()
        local ic = bak(self.ui.document.file)
        if ic == nil or config:isTrue("rm_dil") then return end
        config:saveSetting("text_lang", "tr")
        if ic then config:makeFalse("text_lang_embedded_langs") end
        config:makeTrue("rm_dil")
    end)
    if not ok then logger.warn("kitap dili:", hata) end
    return onReadSettings(self, config, ...)
end

-- USB kablosu takılınca çıkan soru: "Paylaş" yerine "Bağlan". Kapatmak için bu dosyayı silin.
local ok, MassStorage = pcall(require, "ui/elements/mass_storage")
if not ok or type(MassStorage) ~= "table" or type(MassStorage.start) ~= "function" then return end
local ConfirmBox = require("ui/widget/confirmbox")

local start = MassStorage.start
function MassStorage:start(...)
    local kendi, yeni = rawget(ConfirmBox, "new"), ConfirmBox.new
    ConfirmBox.new = function(sinif, o)
        o.text, o.ok_text, o.cancel_text = "Bilgisayara bağlansın mı?\n\nBağlıyken kitap okunamaz. Kitapların ve notların olduğu gibi durur.", "Bağlan", "Vazgeç"
        o.rm_simge = "rm.baglan" -- 2-pencere.lua
        return yeni(sinif, o)
    end
    local iyi, hata = pcall(start, self, ...)
    ConfirmBox.new = kendi
    if not iyi then error(hata, 0) end
end

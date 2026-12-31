-- Bağlanma ekranı: KOReader güncellenince kendi USB paketini geri koyar; bu yama bunu görür ve bizim ekranı yeniden ekler.
-- Ekleme arkada, açılıştan 20 sn sonra yapılır. Bir yanlışlık olursa KOReader'ın kendi ekranı kalır. Kapatmak için bu dosyayı silin.
local logger = require("logger")
local UIManager = require("ui/uimanager")
local KOR = "."  -- KOReader kendi klasöründe çalışır
local BIZ, PAKET, DENENDI = KOR .. "/baglanti", KOR .. "/data/KoboUSBMS.tar.gz", KOR .. "/baglanti/denendi"

local function imza(yol) -- gzip'in son 8 baytı: içeriğin sağlaması ve boyu
    local f = io.open(yol, "rb"); if not f then return nil end
    local boy = f:seek("end")
    local son = boy > 18 and f:seek("set", boy - 8) and f:read(8) or ""
    f:close()
    return boy .. son:gsub(".", function(c) return string.format("-%02x", c:byte()) end)
end
local function bak()
    local simdi = imza(PAKET)
    if not simdi or simdi == imza(BIZ .. "/kurulu.tar.gz") then return end
    local f = io.open(DENENDI, "r")
    if f then local e = f:read("*a"); f:close(); if e == simdi then return end end -- bu sürümde denendi, olmadı
    if not io.open(BIZ .. "/kur.sh", "r") then return end
    f = io.open(DENENDI, "w"); if f then f:write(simdi); f:close() end
    logger.info("bağlanma ekranı: yeniden ekleniyor")
    os.execute(string.format("sh %s/kur.sh %s %s %s/tar >/dev/null 2>&1 &", BIZ, KOR, PAKET, KOR))
end
UIManager:scheduleIn(20, function()
    local ok, hata = pcall(bak)
    if not ok then logger.warn("bağlanma ekranı:", hata) end
end)

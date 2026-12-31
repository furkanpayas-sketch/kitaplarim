-- Kitap hangi sistem açıkken atılırsa atılsın ikisi de alsın: Kobo'nun ekranına dönülürken, Kobo'nun listesinde olmayan kitap varsa
-- "Kitapları Tara" kendiliğinden yapılır (NickelDBus, /usr/bin/qndb). Yeni kitap yoksa hiçbir şey yapılmaz.
-- Taramadan önce Kobo'nun koleksiyon, not ve okuma yerleri koreader/kobo_yedek/ içine yedeklenir. Kapatmak için bu dosyayı silin.
local KART = os.getenv("RM_KART") or "/mnt/onboard"
local QNDB = os.getenv("RM_QNDB") or "/usr/bin/qndb"
local DENEME = 2 -- Kobo'nun alamadığı (bozuk) kitap için en çok bu kadar tarama
local ALIR = { epub = true, pdf = true, cbz = true, cbr = true, mobi = true, txt = true, rtf = true } -- Kobo'nun okuduğu türler

local DataStorage = require("datastorage")
local LuaSettings = require("luasettings")
local UIManager = require("ui/uimanager")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")

local function nfc(s) -- Kobo adları tek biçimde (NFC) yazar
    local ok, t = pcall(function() return require("ffi/utf8proc").normalize_NFC(s) end)
    return ok and t or s
end
local function guvenli_ayar() -- bizim sistemin dosyaları kitap sanılmasın (27 Aralık'ta listeyi bozmuştu)
    local f = io.open(KART .. "/.kobo/Kobo/Kobo eReader.conf", "r")
    if not f then return false end
    local s = f:read("*a"); f:close()
    return s:find("\nExcludeSyncFolders=", 1, true) ~= nil
end
local function eksikler(db) -- Kobo'nun listesinde olmayan kitaplar
    local t = {}
    local sor = db:prepare("SELECT 1 FROM content WHERE ContentID = ?")
    for _, yol in ipairs(package.loaded["rm_yeni"].kartta()) do
        if ALIR[(yol:match("%.(%w+)$") or ""):lower()] and not sor:reset():bind("file:///mnt/onboard" .. nfc(yol:sub(#KART + 1))):step() then t[#t + 1] = yol end
    end
    sor:close()
    return t
end
local function yedekle(db)
    local yer = DataStorage:getDataDir() .. "/kobo_yedek"
    lfs.mkdir(yer)
    local yeni = yer .. "/yeni.sqlite"
    os.remove(yeni)
    db:exec("ATTACH DATABASE '" .. yeni:gsub("'", "''") .. "' AS y")
    db:exec("BEGIN; CREATE TABLE y.Shelf AS SELECT * FROM main.Shelf; CREATE TABLE y.ShelfContent AS SELECT * FROM main.ShelfContent;"
        .. "CREATE TABLE y.Bookmark AS SELECT * FROM main.Bookmark; CREATE TABLE y.content AS SELECT * FROM main.content WHERE BookID IS NULL AND ContentType = 6; COMMIT;")
    db:exec("DETACH DATABASE y")
    os.remove(yer .. "/onceki.sqlite")
    os.rename(yer .. "/son.sqlite", yer .. "/onceki.sqlite")
    assert(os.rename(yeni, yer .. "/son.sqlite"))
end

-- KOReader kapanınca çalışır; kart çıkarılıp takılabildiği için /tmp'den, karttaki hiçbir dosyayı açık tutmadan
local BETIK = [=[
cd /; unset LC_ALL
export LD_LIBRARY_PATH=/usr/local/Kobo
yaz() { echo "$(date '+%d.%m %H:%M:%S') $1" >> /tmp/rm_iki_sistem.log; }
i=0; while ! pidof nickel >/dev/null; do i=$((i+1)); [ $i -gt 60 ] && exit; sleep 1; done
i=0; until qndb -m ndbVersion >/dev/null 2>&1; do i=$((i+1)); [ $i -gt 45 ] && { yaz "Kobo cevap vermedi"; cp /tmp/rm_iki_sistem.log "$1/"; exit; }; sleep 2; done
sleep 8
pidof nickel >/dev/null && ! pgrep -f reader.lua >/dev/null || exit
yaz "tarama başladı"
i=0; while :; do
  c=$(qndb -t 600000 -s pfmDoneProcessing -m pfmRescanBooksFull 2>&1); k=$?; yaz "sonuç ($k) $c"
  case "$c" in *usbms*) ;; *) break ;; esac
  i=$((i+1)); [ $i -gt 60 ] && break; sleep 15 # kablo takılıyken Kobo taramaz: çıkana kadar bekle
  pidof nickel >/dev/null && ! pgrep -f reader.lua >/dev/null || break
done
[ $k = 0 ] && qndb -m mwcToast 3000 "Yeni kitaplar alındı" >/dev/null 2>&1
i=0; while [ ! -d "$1" ] && [ $i -lt 30 ]; do i=$((i+1)); sleep 1; done
[ -d "$1" ] && cp /tmp/rm_iki_sistem.log "$1/"
]=]

local function hazirla()
    if not lfs.attributes(QNDB, "mode") or not package.loaded["rm_yeni"] then return end
    if not lfs.attributes(KART .. "/.kobo/KoboReader.sqlite", "mode") then return end
    if not guvenli_ayar() then logger.warn("iki sistem: ExcludeSyncFolders yok, tarama yapılmadı"); return end
    local db = require("lua-ljsqlite3/init").open(KART .. "/.kobo/KoboReader.sqlite") -- "rw" ile yedek dosyası açılamıyor
    local ok, sonuc = pcall(function()
        db:exec("PRAGMA busy_timeout = 2000")
        local d = LuaSettings:open(DataStorage:getSettingsDir() .. "/rm_iki_sistem.lua")
        local eski, yeni, var = d:readSetting("denendi") or {}, {}, false
        local l = eksikler(db)
        for _, yol in ipairs(l) do
            local n = eski[yol] or 0
            if n < DENEME then var, n = true, n + 1 end
            yeni[yol] = n
        end
        logger.info("iki sistem: Kobo'da olmayan kitap", #l, var and "taranacak" or "tarama yok")
        if var or next(eski) then d:saveSetting("denendi", yeni); d:flush() end
        if var then yedekle(db) end
        return var
    end)
    db:close()
    if not ok then error(sonuc, 0) end
    if not sonuc then return end
    local f = assert(io.open((os.getenv("RM_TMP") or "/tmp") .. "/rm_iki_sistem.sh", "w"))
    f:write(BETIK); f:close()
    if os.getenv("RM_TMP") then return end
    pcall(function() -- açık dosyalar betiğe geçmesin, yoksa Kobo kartı ayıramaz
        local ffi = require("ffi"); local C = ffi.C
        require("ffi/posix_h")
        for ad in lfs.dir("/proc/self/fd") do
            local n = tonumber(ad)
            if n and n > 2 then C.fcntl(n, 2, ffi.cast("int", 1)) end -- F_SETFD, FD_CLOEXEC
        end
    end)
    os.execute("setsid sh /tmp/rm_iki_sistem.sh '" .. (lfs.currentdir()) .. "' </dev/null >/dev/null 2>&1 &")
end
package.loaded["rm_iki_sistem"] = hazirla

local bir, quit = false, UIManager.quit
function UIManager:quit(kod, ...)
    if (kod or self._exit_code or 0) == 0 and not bir then -- 0: Kobo'nun ekranına; USB, yeniden başlatma, kapatma başka sayı
        bir = true
        local ok, hata = pcall(hazirla)
        if not ok then logger.warn("iki sistem:", hata) end
    end
    return quit(self, kod, ...)
end

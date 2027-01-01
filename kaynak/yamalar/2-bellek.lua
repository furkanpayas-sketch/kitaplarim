-- Bellek koruması: büyük bir kitap (6 Meal gibi) açıkken ya da kapandıktan sonra kapaklar, sözlük ve küçük sayfalar takılmasın.
-- 1) Sistem yeni arka plan işini "bellek az" diye geri çevirmez (kitabın belleği ortak kullanılır, kopyalanmaz).
-- 2) Kitap kapanınca ve yenisi açılmadan önce kalan bellek sisteme geri verilir. Durum crash.log'a yazılır.
-- 3) Kitap motorunun bellekte tutabileceği en çok yer 500 MB'tan 250 MB'a iner (Clara'nın bütün belleği 512 MB); fazlası karta yazılır.
-- 4) Daha yüklenmemiş kitabın içine dokunan istek motoru çökertmeden boş döner.
-- 5) Kitap açılırken çökerse sonraki açılışta hazır düzeni kendiliğinden onarılır; üst üste olursa önce sorulur.
-- Kapatmak için bu dosyayı silin.
local MOTOR = 20 -- KOReader'ın "cre_storage_size_factor" ayarı; kendi değeri 40'tır
local logger = require("logger")
local ffiUtil = require("ffi/util")

local function bos() -- kullanılabilir bellek, MB
    local f = io.open("/proc/meminfo", "r")
    if not f then return end
    local t = f:read("*a") or ""
    f:close()
    local n = tonumber(t:match("MemAvailable:%s*(%d+)"))
    if not n then n = (tonumber(t:match("MemFree:%s*(%d+)")) or 0) + (tonumber(t:match("\nCached:%s*(%d+)")) or 0) end
    return math.floor(n / 1024)
end

local AYAR = "/proc/sys/vm/overcommit_memory"
local function izin_ver()
    local f = io.open(AYAR, "r")
    if not f then return end
    local v = f:read("*l")
    f:close()
    if v == "1" then return true end
    f = io.open(AYAR, "w")
    if not f then return end
    f:write("1\n")
    return f:close() and true
end
logger.info("bellek: boş MB", bos(), "izin", izin_ver() or "verilemedi")

if not G_reader_settings:has("cre_storage_size_factor") then G_reader_settings:saveSetting("cre_storage_size_factor", MOTOR) end

local kirp
local function topla()
    pcall(function() -- çizilmiş sayfaların önbelleği: kitap kapandıktan sonra da boş belleğin %40'ına kadar tutuyordu
        local c, R = package.loaded["document/doccache"], package.loaded["apps/reader/readerui"]
        if c and not (R and R.instance) then c:clear() end
    end)
    collectgarbage()
    collectgarbage()
    if kirp == nil then
        local ok, f = pcall(function()
            local ffi = require("ffi")
            pcall(ffi.cdef, "int malloc_trim(size_t pad);")
            local c = ffi.C.malloc_trim
            return function() c(0) end
        end)
        kirp = ok and f or false
    end
    if kirp then pcall(kirp) end
end
package.loaded["rm_bellek"] = { bos = bos, topla = topla }
-- Yazı tipi eklenir ya da çıkarılırsa kitap motoru bütün hazır düzenleri geçersiz sayar: 2-hazirla.lua ve 2-koru.lua bunu bilsin
local yazi_imza
package.loaded["rm_yazi_imza"] = function()
    if not yazi_imza then
        local ok, r = pcall(function()
            local t = {}
            for i, y in ipairs(require("fontlist"):getFontList()) do t[i] = y end
            table.sort(t)
            return #t .. "-" .. require("ffi/sha2").md5(table.concat(t, "\n")):sub(1, 10)
        end)
        yazi_imza = ok and r or "?"
        if not ok then logger.warn("bellek: yazı tipi listesi okunamadı", r) end
    end
    return yazi_imza
end

-- başlatılamayan arka plan işi: belleği topla, bir kez daha dene
local calistir = ffiUtil.runInSubProcess
function ffiUtil.runInSubProcess(...)
    local pid, a, b = calistir(...)
    if pid then return pid, a, b end
    topla()
    izin_ver()
    logger.warn("bellek: arka plan işi yeniden deneniyor, boş MB", bos())
    return calistir(...)
end

local UIManager = require("ui/uimanager")
local ReaderUI = require("apps/reader/readerui")
local logla = function(...) logger.info("bellek:", ...) end

-- Yazı değişince KOReader bütün kitabı okurken arkada yeniden dizer; bellek azken bu Kobo'yu dondurur. O zaman başlamaz,
-- okunan bölüm yine yeni yazıyla görünür; kalanı şarjdayken tamamlanır (2-hazirla.lua).
local ARKA_BAS, ARKA_DUR = 180, 60 -- MB
pcall(function()
    local RR = require("apps/reader/modules/readerrolling")
    local kur = RR.setupRerenderingAutomation
    if not kur then return end
    function RR:setupRerenderingAutomation(...)
        local onceki = self._stepRerenderingAutomation
        local r = kur(self, ...)
        local asil = self._stepRerenderingAutomation
        if not asil or asil == onceki then return r end
        local H, adim = self.RENDERING_STATE
        adim = function(sonraki)
            local n = package.loaded["rm_bellek"].bos() or 999
            local dur
            if sonraki == H.FULL_RENDERING_IN_BACKGROUND then
                -- yatay okunan büyük kitap da dizilmez: karttaki hazır düzen dikey sayfanındır, bozulursa sonraki açılış bekletir
                local S = require("device").screen
                local yatay = S:getWidth() > S:getHeight() and (require("libs/libkoreader-lfs").attributes(self.ui.document.file, "size") or 0) >= 1000000
                dur = (yatay or n < ARKA_BAS) and not (self.valid_cache_rendering_hash
                    and self.valid_cache_rendering_hash == self.ui.document:getDocumentRenderingHash(false))
            elseif sonraki == nil and self.rendering_state == H.FULL_RENDERING_IN_BACKGROUND and self._current_rerendering_pid and n < ARKA_DUR then
                dur = true
                self:_waitOrKillCurrentRerenderingSubprocess(true, true)
            end
            if not dur then return asil(sonraki) end
            if not self._rm_az_bellek then 
                logger.info("bellek: okurken arkada dizilmiyor, boş MB", n)
                pcall(function() -- KOReader bu durumda okuma süresini saymayı bırakıyor; sayılsın
                    local st = self.ui.statistics
                    local say = st and rawget(st, "onPageUpdate") and getmetatable(st).__index.onPageUpdate
                    if say then
                        st.onPageUpdate = function(this, no) return say(this, no and math.min(no, this.data and this.data.pages or no)) end
                    end
                end)
            end
            self._rm_az_bellek = true
            UIManager:unschedule(adim)
            self.rendering_state = H.PARTIALLY_RERENDERED
            UIManager:scheduleIn(60, adim)
        end
        self._stepRerenderingAutomation = adim
        return r
    end
end)

-- Yüklenmemiş kitabı motora sormak bütün programı çökertir, pcall de tutamaz
local ok, CreDocument = pcall(require, "document/credocument")
if ok and type(CreDocument) == "table" then
    for _, ad in ipairs({ "getDocumentFileContent", "getPageFromXPointer", "getTextFromXPointer", "getTextFromXPointers",
        "getTextFromPositions", "getWordFromPosition", "getImageFromPosition", "getPageXPointer", "isXPointerInDocument",
        "compareXPointers", "findText" }) do
        local asil = CreDocument[ad]
        if asil then
            CreDocument[ad] = function(self, ...)
                if self._loaded == false then
                    logger.warn("bellek: kitap yüklenmeden istendi, atlandı:", ad)
                    return nil
                end
                return asil(self, ...)
            end
        end
    end
end

-- Açılış nöbeti: açılırken bir işaret dosyası durur, kitap ekrana gelince silinir. Başlarken duruyorsa geçen açılış çökmüştür.
local DataStorage = require("datastorage")
local LuaSettings = require("luasettings")
local ISARET = DataStorage:getDataDir() .. "/cache/rm_aciliyor.txt"
local defter
local function D()
    defter = defter or LuaSettings:open(DataStorage:getSettingsDir() .. "/acilis_sorun.lua")
    return defter
end
local function yaz(yol, n)
    if n then D():saveSetting(yol, n) else D():delSetting(yol) end
    D():flush()
end
pcall(function()
    local f = io.open(ISARET, "r")
    if not f then return end
    local yol = f:read("*l")
    f:close()
    os.remove(ISARET)
    if not yol or yol == "" then return end
    local n = (D():readSetting(yol) or 0) + 1
    yaz(yol, n)
    logger.warn("bellek: geçen açılış yarım kaldı,", n, ". kez", yol)
end)
local suren
local function bitti()
    if not suren then return end
    local yol = suren
    suren = nil
    os.remove(ISARET)
    if D():readSetting(yol) then yaz(yol, nil) end
    logla("kitap açıldı, boş MB", bos())
    local h = package.loaded["rm_hazirla"]
    if h and h.acildi then pcall(h.acildi, yol) end
end
local function onar(yol, n) -- 1: düzenin yedeği geri konur; 2 ve sonrası: hazır düzen bırakılır, baştan dizilir
    local koru, hazirla = package.loaded["rm_koru"], package.loaded["rm_hazirla"]
    if koru and koru.onar then koru.onar(yol, n > 1) end
    if n > 1 and hazirla and hazirla.unut then hazirla.unut(yol) end
    logger.info("bellek: açılış onarılıyor", n, yol)
end
local showReaderCoroutine = ReaderUI.showReaderCoroutine
function ReaderUI:showReaderCoroutine(yol, ...)
    local a = table.pack(...)
    local function ac()
        pcall(function()
            local n = D():readSetting(yol)
            if n then onar(yol, n) end
        end)
        topla()
        logla("kitap açılıyor, boş MB", bos())
        local f = io.open(ISARET, "w")
        if f then f:write(yol, "\n"); f:close() end
        suren = yol
        return showReaderCoroutine(self, yol, table.unpack(a, 1, a.n))
    end
    local n = D():readSetting(yol) or 0
    if n >= 3 and not self.reloading then
        local ConfirmBox = require("ui/widget/confirmbox")
        UIManager:show(ConfirmBox:new{
            text = "Bu kitap son " .. n .. " denemede açılamadı.\n\nYine de açılsın mı?",
            ok_text = "Aç", cancel_text = "Vazgeç", ok_callback = ac,
            cancel_callback = function()
                if not ReaderUI.instance and not require("apps/filemanager/filemanager").instance then ReaderUI:showFileManager(yol) end
            end,
        })
        return
    end
    return ac()
end
local doShowReader = ReaderUI.doShowReader
function ReaderUI:doShowReader(...)
    local t = table.pack(doShowReader(self, ...))
    UIManager:unschedule(bitti)
    UIManager:scheduleIn(3, bitti) -- ilk sayfa da çizilmiş olsun
    return table.unpack(t, 1, t.n)
end

local onClose = ReaderUI.onClose
function ReaderUI:onClose(...)
    UIManager:unschedule(bitti)
    pcall(bitti)
    local r = onClose(self, ...)
    UIManager:nextTick(function()
        topla()
        logger.info("bellek: kitap kapandı, boş MB", bos())
    end)
    return r
end

-- Sayfa önbelleği "cache" klasöründeki her dosyayı kendininki sanıyordu: bizim geçici dosyamız aradan silinince kitap kapanırken
-- hata veriyor, kitap kapanmıyor, "Kitaplarım" çalışmıyordu; yer açarken notlarımızın listesini de silebilirdi. Yalnız kendi dosyalarına baksın.
pcall(function()
    local D = require("document/doccache")
    local hepsi, yaz = D._getDiskCache, D.serialize
    function D:_getDiskCache(...)
        local t = hepsi(self, ...)
        for ad in pairs(t) do if #ad ~= 32 or ad:find("%X") then t[ad] = nil end end
        return t
    end
    function D:serialize(...)
        if not self.disk_cache then return end
        local ok, hata = pcall(function(...) self:refreshSnapshot(); yaz(self, ...) end, ...)
        if not ok then logger.warn("sayfa önbelleği:", hata) end -- önbellek yazılamasa da kitap kapansın
    end
end)

-- Donma gözcüsü: ekranı 3 saniyeden çok bekleten iş crash.log'a yazılır (ne, kaç saniye, hangi pencere, boş bellek)
pcall(function()
    local time = require("ui/time")
    local derin = 0
    for ad, ne in pairs({ _repaint = "çizim", _checkTasks = "arka görev", handleInputEvent = "dokunma" }) do
        local asil = UIManager[ad]
        if asil then
            UIManager[ad] = function(...)
                if derin > 0 then return asil(...) end
                derin = 1
                local t0 = time.now()
                local a = table.pack(...)
                local r = table.pack(xpcall(function() return asil(table.unpack(a, 1, a.n)) end, function(h) return debug.traceback(tostring(h), 2) end))
                derin = 0
                local sn = time.to_s(time.now() - t0)
                if sn > 3 then
                    local y = UIManager._window_stack
                    local w = y[#y] and y[#y].widget
                    logger.warn("donma:", ne, string.format("%.1f sn", sn), w and (w.name or w.title) or "?", "boş MB", bos())
                end
                if not r[1] then error(r[2], 0) end
                return table.unpack(r, 2, r.n)
            end
        end
    end
end)

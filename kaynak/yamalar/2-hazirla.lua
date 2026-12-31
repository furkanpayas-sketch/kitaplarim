-- "Kitapları hızlı açılışa hazırla": kitapları sırayla arka planda bir kez sayfalar, sonucu saklar.
-- Hazırlanan kitap sonradan birkaç saniyede açılır. Okuma geçmişine, kaldığın yere ve istatistiklere dokunmaz.
-- Yazı ayarı değiştirilip arkadaki sayfalama bitmeden kapatılan büyük kitap, şarjdayken ana ekranda sessizce tamamlanır.
-- Kendiliğinden: şarjdayken ve ana ekrandayken 20 saniye dokunulmazsa sırayla hazırlar; kitap açılınca ya da kablo çıkınca durur.
-- Şarjdayken uyutulursa uyku ekranı gelir, ışık söner, ama Kobo iş bitince gerçekten uyur. Kitap açıkken uyutulursa da çalışır
-- (açık kitabın kendisi hariç). Başlamıyorsa nedeni uyku ekranının üstünde yazar.
-- Kendiliğinden hazırlamayı kapatmak için: settings.reader.lua içinde rm_oto_hazirla = false
-- Liste: .adds/arama/hazirla.txt (yükleyici/dizin.py üretir). Kapatmak için bu dosyayı silin.
local LISTE = "/mnt/onboard/.adds/arama/hazirla.txt"
local BUYUK = 1000000    -- "büyük kitap": en az bu kadar harf
local EN_COK = 40 * 60   -- bir kitap bundan uzun sürerse (saniye) geç

local BOSTA = 20         -- kendiliğinden başlamak için dokunulmadan geçecek süre (saniye)
local YER_KALSIN = 1.5e9 -- kartta bundan az boş yer varsa kendiliğinden hazırlamaz
local KEZ = 2            -- hazırlanamayan kitap bu kadar kez denenir
local BELLEK_BAS = 200   -- kitap açıkken: boş bellek (MB) bundan azsa başlamaz
local BELLEK_ELDE = 110  -- dokunulduğunda boş bellek bundan azsa iş bekletilmez, bırakılır (yeniden başlar)
local BELLEK_DUR = 90    -- iş sürerken boş bellek bunun altına inerse o kitap bırakılır
local BELLEK_UYKU = 40   -- uyku ekranındayken sınır daha aşağıda: dokunan yok, sığmazsa sistem yalnız bu işi kapatır
local PIL_AZ = 30        -- şarjsız, uyku ekranında: pil bundan azsa başlamaz
local PIL_KEZ = 4        -- şarjsız kaç kez denenir (uyandırılınca iş bırakılır, baştan başlar); sonrası şarja kalır
local PIL_COK = 20 * 60  -- şarjsız en çok bu kadar saniye uyanık kalır
local BOSA = 3           -- bu kadar kitapta işe yaramazsa bir gün ara verilir

local ButtonDialog = require("ui/widget/buttondialog")
local DataStorage = require("datastorage")
local Device = require("device")
local FileSearcher = require("apps/filemanager/filemanagerfilesearcher")
local InfoMessage = require("ui/widget/infomessage")
local LuaSettings = require("luasettings")
local PluginShare = require("pluginshare")
local ReaderUI = require("apps/reader/readerui")
local UIManager = require("ui/uimanager")
local ffiUtil = require("ffi/util")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")

local YARIM = "_yarim" -- defterde: sayfalaması yarım kalan kitap
local YARIM_BOY = 1000000 -- bundan küçük dosyalar zaten çabuk açılır

local SONUC = DataStorage:getDataDir() .. "/cache/hazirla_sonuc.txt"
local defter -- hangi kitap, hangi yazı ayarıyla hazırlandı
local function defteri_ac()
    defter = defter or LuaSettings:open(DataStorage:getSettingsDir() .. "/hazir_kitaplar.lua")
    return defter
end

-- KOReader güncellenince ya da yazı tipi eklenince saklanan düzen geçersiz olur; sürümü yazılmamış eski kayıtlar da yenilenir
local surum
local function surumler()
    if not surum then
        local ok, v = pcall(function() return require("version"):getCurrentRevision() end)
        local y = package.loaded["rm_yazi_imza"] -- 2-bellek.lua
        surum = (ok and v or "?") .. (y and "/" .. y() or "")
    end
    return surum
end
local function bos_bellek()
    local b = package.loaded["rm_bellek"] -- 2-bellek.lua
    local ok, n = pcall(function() return b and b.bos() end)
    return ok and n or 999
end
local function uykuda() return Device.screen_saver_mode and not Device.screen_saver_lock or false end
local function acik_kitap() local u = ReaderUI.instance; return u and u.document and u.document.file end
local function dik_mi() local S = Device.screen; return S:getWidth() <= S:getHeight() end -- düzen dik sayfa içindir

-- yazı ayarları değişirse hazırlık yenilenmeli (koyuluk hariç: sayfa düzenini değiştirmez)
local function ayar_imzasi()
    local t = {}
    for k, v in pairs(G_reader_settings.data) do
        if type(k) == "string" and k ~= "copt_font_gamma" and k ~= "copt_rotation_mode" and (k:find("^copt_") or k == "cre_font" or k == "fallback_font" or k == "style_tweaks" or k == "rm_yazi_tipi" or k == "rm_arapca") then
            if type(v) == "table" then
                local a = {}
                for x, y in pairs(v) do a[#a + 1] = tostring(x) .. ":" .. tostring(y) end
                table.sort(a)
                v = table.concat(a, ",")
            end
            t[#t + 1] = k .. "=" .. tostring(v)
        end
    end
    table.sort(t)
    return table.concat(t, ";")
end

-- "Bütün kitaplarda kullan" denince hazır kitaplar eskimez: her biri hazırlandığı yazıyla hemen açılır, yeni yazıya
-- okuyan açtığında geçer (2-okuma-ayari.lua). Yalnız son okunan SON kitap şarjda yeni yazıyla baştan hazırlanır.
local SON = 5
local function hazir_mi(yol, imza)
    local k = defteri_ac():readSetting(yol)
    if not k or k.yan then return false end -- yan: yan okunup kapatıldı, dik düzeni gitti
    if k.surum ~= surumler() then return false end
    if k.boy ~= lfs.attributes(yol, "size") then return false end
    if k.imza ~= imza and not (k.kucuk or k.onbellek and tostring(k.imza):find("copt_font_size=", 1, true)) then return false end
    return k.olmadi or (k.onbellek and lfs.attributes(k.onbellek, "mode") == "file") or k.kucuk or false
end

local function son_okunanlar(imza) -- son okunanlardan daha yeni yazıya geçmemiş olanlar
    local t, z = {}, G_reader_settings:readSetting("rm_yazi_zaman")
    if not z then return t end
    local DocSettings, hist = require("docsettings"), require("readhistory").hist or {}
    for i = 1, math.min(SON, #hist) do
        local yol = hist[i].file
        local k = yol and defteri_ac():readSetting(yol)
        if k and k.onbellek and k.imza ~= imza and k.zaman ~= z and DocSettings:hasSidecarFile(yol)
            and DocSettings:open(yol):readSetting("rm_yazi_zaman") ~= z then t[yol] = true end
    end
    return t
end

local function listeyi_oku(en_az)
    local f = io.open(LISTE, "r"); if not f then return end
    local imza, t, harf, hazir = ayar_imzasi(), {}, 0, 0
    local gorulen = {}
    local iyi, son = pcall(son_okunanlar, imza)
    if not iyi then logger.warn("hazırla, son okunanlar:", son); son = {} end
    local function ekle(h, yol, ad)
        if h and yol then gorulen[yol] = true end
        if h and h >= en_az and lfs.attributes(yol, "mode") == "file" then
            if not son[yol] and hazir_mi(yol, imza) then
                hazir = hazir + 1
            else
                t[#t + 1] = { harf = h, yol = yol, ad = ad }
                harf = harf + h
            end
        end
    end
    for satir in f:lines() do
        local h, yol, ad = satir:match("^(%d+)\t([^\t]+)\t(.*)$")
        ekle(tonumber(h), yol, ad)
    end
    f:close()
    local y = package.loaded["rm_yeni"] -- 2-yeni-kitap.lua: listeden sonra karta atılanlar
    local ok, yeni = pcall(function() return y and y.hazirlanacak() or {} end)
    for _, x in ipairs(ok and yeni or {}) do if not gorulen[x.yol] then ekle(x.harf, x.yol, x.ad) end end
    return t, harf, hazir, imza
end

-- ÇOCUK SÜREÇTE çalışır: kitabı gerçek okuyucuyla açar, sayfalar, önbelleği saklar. Karta başka bir şey yazmaz.
local AYRI = "cache/cr3yarim" -- yarım kalan kitap burada dizilir; bitmeden kapatılırsa eski hazır düzeni bozulmaz
local function ust_surec() -- bu işi başlatan programın numarası; program ölürse değişir
    local ok, n = pcall(function()
        local ffi = require("ffi")
        pcall(ffi.cdef, "int getppid(void);")
        return tonumber(ffi.C.getppid())
    end)
    return ok and n or 0
end
local function cocuk(yol, ayri)
    local ust = ust_surec()
    pcall(function() -- bellek yetmezse okuyucu değil bu süreç kapatılsın
        local f = io.open("/proc/self/oom_score_adj", "w")
        if f then f:write("1000"); f:close() end
    end)
    pcall(function() require("ffi/posix_h"); local C = require("ffi").C; C.setpriority(C.PRIO_PROCESS, 0, 19) end) -- ekran hep önce gelsin
    ReaderUI.instance = nil -- arkada açık kitap olabilir; yalnız bu süreçte unutulur
    package.loaded["rm_cocuk"] = true -- 2-okuma-ayari.lua: doğrudan yeni yazı ayarıyla dizilsin
    local bos = function() end
    UIManager.show, UIManager.close, UIManager.setDirty, UIManager.forceRePaint = bos, bos, bos, bos
    require("device").screen.setRotationMode = bos
    LuaSettings.flush = bos
    require("docsettings").flush = bos
    local gecmis = require("readhistory")
    gecmis.addItem, gecmis._flush, gecmis.updateLastBookTime = bos, bos, bos
    require("apps/reader/modules/readerrolling").showEngineProgress = bos
    require("pluginloader").loadPlugins = function() return {}, {} end
    local DocumentRegistry = require("document/documentregistry")
    local ana = require("datastorage"):getDataDir() .. "/"
    if ayri then
        local G = G_reader_settings
        if lfs.attributes(ana .. AYRI, "mode") ~= "directory" then lfs.mkdir(ana .. AYRI) end
        for ad in lfs.dir(ana .. AYRI) do if ad ~= "." and ad ~= ".." then os.remove(ana .. AYRI .. "/" .. ad) end end
        local cre = require("document/credocument"):engineInit()
        cre.initCache(ana .. AYRI, (G:readSetting("cre_disk_cache_max_size") or 64) * 1024 * 1024,
            G:nilOrTrue("cre_compress_cached_data"), bos_bellek() < 330 and 5 or G:readSetting("cre_storage_size_factor") or 40)
    end
    local t0 = os.time()
    local belge = DocumentRegistry:openDocument(yol, DocumentRegistry:getProvider(yol))
    local satir = "olmadi"
    if belge then
        local okur = ReaderUI:new{ dimen = require("device").screen:getSize(), covers_fullscreen = true, document = belge }
        local sure = os.time() - t0
        if okur.rolling and belge._document then
            belge:setCallback()
            okur.rolling:onCloseDocument()
            local yer = belge:hasCacheFile() and belge:getCacheFilePath()
            belge._document:close() -- önbellek burada yazılır
            if ayri and ust_surec() ~= ust then -- KOReader bu arada kapandı ya da çöktü: hazır düzene dokunma
                if yer then os.remove(yer) end
                return
            end
            if ayri and yer and lfs.attributes(yer, "mode") == "file" then
                local hedef = ana .. "cache/cr3cache/" .. yer:match("([^/]+)$"):gsub("%.keep$", "") .. ".keep"
                if os.rename(yer, hedef) then os.remove((hedef:gsub("%.keep$", ""))); yer = hedef end
            end
            if yer and yer:find("%.cr3$") and lfs.attributes(yer, "mode") == "file" then
                -- ".keep" ekli dosyayı motor hiç silmez, boyut sınırına da saymaz
                os.remove(yer .. ".keep")
                if os.rename(yer, yer .. ".keep") then yer = yer .. ".keep" end
            end
            satir = yer and lfs.attributes(yer, "mode") == "file" and "tamam\t" .. sure .. "\t" .. yer or "kucuk\t" .. sure
        end
    end
    local f = io.open(SONUC .. ".yeni", "w")
    if f then
        f:write(satir)
        f:close()
        os.rename(SONUC .. ".yeni", SONUC)
    end
end

local is -- süren iş
local pencere
local function pencereyi_kapat()
    if pencere then UIManager:close(pencere); pencere = nil end
end
local function dakika(sn) return math.max(1, math.floor(sn / 60 + 0.5)) end

-- Dokununca çocuk süreç bekletilir ki ekran ağırlaşmasın; 20 saniye dokunulmayınca sürer
local function sinyal(n)
    return pcall(function() require("ffi/posix_h"); require("ffi").C.kill(-is.pid, n) end)
end
local function sur()
    if not is or not is.bekliyor then return end
    if is.pid then sinyal(18) end -- SIGCONT
    is.bas = is.bas + os.time() - is.bekliyor
    is.bekliyor = nil
end
local bitir
local function beklet()
    if not is or not is.sessiz or not is.pid then return end -- kendiliğinden başlayan her iş (yarım kalan kitap dahil)
    if bos_bellek() < BELLEK_ELDE and not uykuda() then return bitir() end
    if not is.bekliyor and sinyal(19) then is.bekliyor, is.durakladi = os.time(), true end -- SIGSTOP
    UIManager:unschedule(sur)
    UIManager:scheduleIn(20, sur)
end

-- Şarjda uyurken uyku ekranının üstünde: kaç kitap hazır, yaklaşık kaç dakika kaldı. En çok dakikada bir yenilenir.
local bildirildi = 0
local function uyku_metni(son)
    local hepsi, n = is.hazir + #is.liste, is.hazir + math.min(is.no, #is.liste + 1) - 1
    if n >= hepsi then return "Bütün kitaplar hazır  ·  " .. hepsi end
    if son then return "Hazır kitap  ·  " .. n .. " / " .. hepsi end
    local t = "Kitaplar hazırlanıyor  ·  " .. n .. " / " .. hepsi
    if is.sn > 60 and is.harf > 0 then
        local h = 0
        for i = is.no, #is.liste do h = h + is.liste[i].harf end
        t = t .. "  ·  " .. dakika(h * is.sn / is.harf) .. " dk kaldı"
    end
    return t
end
local function uyku_yaz(son)
    if not is or not is.oto or not Device.screen_saver_mode or Device.screen_saver_lock then return end
    if not son and os.time() - bildirildi < 60 then return end
    local uyku = package.loaded["rm_uyku"] -- 2-uyku.lua
    if not uyku or not uyku.bildir then return end
    local ok, oldu = pcall(uyku.bildir, uyku_metni(son))
    if not ok then logger.warn("hazırla, uyku yazısı:", oldu)
    elseif not oldu and bildirildi == 0 then logger.info("hazırla: uyku ekranına yazılamadı") end
    bildirildi = os.time()
end

local function yer_var()
    local ok, yer = pcall(function() return require("util").diskUsage(DataStorage:getDataDir()).available end)
    return not (ok and yer and yer < YER_KALSIN)
end

local atlanan = {} -- kitap açıkken belleğe sığmayanlar: ana ekranda yeniden denenir
-- Ana ekranda belleği yetmeyen kitap: başlarken boş olan bellek. Belirgin biçimde daha çok yer açılmadan (KOReader yeniden
-- açılınca) bir daha denenmez; başarısız da sayılmaz, yarım kalan kaydı durur.
local dar_ev = {}
local function dar_yaz(yol) dar_ev[yol] = { bos = is.bos, uyku = uykuda() } end
local function sigmaz(yol)
    local d = dar_ev[yol]
    return d ~= nil and (d.uyku or not uykuda()) and bos_bellek() < d.bos + 80
end
local bak
bitir = function(yazi)
    if not is then return end
    uyku_yaz(true)
    UIManager:unschedule(bak)
    UIManager:unschedule(sur)
    if not is.sessiz then PluginShare.pause_auto_suspend = is.uyku end
    if is.pid then
        ffiUtil.terminateSubProcess(is.pid)
        local pid = is.pid
        local function topla(n) if n > 0 and not ffiUtil.isSubProcessDone(pid) then UIManager:scheduleIn(1, topla, n - 1) end end
        UIManager:scheduleIn(0.5, topla, 20)
    end
    if is.sessiz then yazi = nil end
    is = nil
    pcall(function() defteri_ac():flush() end)
    pencereyi_kapat()
    if yazi then UIManager:show(InfoMessage:new{ text = yazi }) end
end

local function goster()
    pencereyi_kapat()
    local k = is.liste[is.no]
    local kalan = ""
    if is.sn > 60 and is.harf > 0 then
        local h = 0
        for i = is.no, #is.liste do h = h + is.liste[i].harf end
        kalan = "\nKalan: yaklaşık " .. dakika(h * is.sn / is.harf) .. " dakika"
    end
    pencere = ButtonDialog:new{
        title = "Kitaplar hazırlanıyor: " .. is.no .. " / " .. #is.liste .. "\n\n" .. k.ad .. "\n" .. kalan
            .. "\n\nKobo prizde kalsın. Durdurursan hazırlananlar kaybolmaz.",
        title_align = "center",
        dismissable = false,
        buttons = { { { text = "Durdur", callback = function()
            local n = is and is.tamam or 0
            bitir(n .. " kitap hazırlandı. Kalanlar için aynı menüden devam edebilirsin.")
        end } } },
    }
    UIManager:show(pencere)
end

local function sarjda()
    local ok, r = pcall(function() local pd = Device:getPowerDevice(); return pd:isCharging() or pd:isCharged() end)
    return ok and r or false
end

-- ŞARJSIZ: yalnız yarım kalan kitap, yalnız uyku ekranındayken. Kobo iş bitince gerçekten uyur
local pil_kez = 0
local function pil_olur()
    if sarjda() or pil_kez >= PIL_KEZ or not defteri_ac():readSetting(YARIM) then return false end
    local ok, n = pcall(function() return Device:getPowerDevice():getCapacity() end)
    return ok and type(n) == "number" and n >= PIL_AZ
end
local baslat, bak_ic
local function guvenle(f) -- beklenmedik hatada iş askıda kalmasın: bırakılır, dakikalık bakış yeniden başlatır
    local ok, hata = pcall(f)
    if ok then return end
    logger.warn("hazırla, hata:", hata)
    if not pcall(bitir) then is = nil end
end
baslat = function()
    if is.oto and not (dik_mi() and yer_var()) or ReaderUI.instance and bos_bellek() < BELLEK_BAS then return bitir() end
    local k = is.liste[is.no]
    if not k then
        local n, o = is.tamam, is.olmayan
        return bitir(n .. " kitap hızlı açılışa hazır." .. (o > 0 and "\n" .. o .. " kitap hazırlanamadı, onlar eskisi gibi açılır." or ""))
    end
    os.remove(SONUC)
    if not is.deneme and not is.sessiz then goster() end
    is.bas, is.bos = os.time(), bos_bellek()
    uyku_yaz()
    local pid = ffiUtil.runInSubProcess(function() cocuk(k.yol, (is.sessiz and not is.oto or k.yarim) and not is.deneme) end)
    if not pid then return bitir("Hazırlık başlatılamadı.") end
    is.pid = pid
    UIManager:scheduleIn(2, bak)
end

local function kaydet(k, t)
    t.surum, t.zaman = surumler(), G_reader_settings:readSetting("rm_yazi_zaman")
    t.imza, t.boy = is.imza, lfs.attributes(k.yol, "size")
    local eski = defter:readSetting(k.yol)
    if eski and eski.onbellek and eski.onbellek ~= t.onbellek and eski.onbellek:find("%.keep$") then
        if t.onbellek or t.kucuk then os.remove(eski.onbellek)
        else t.onbellek = eski.onbellek end -- hazırlanamadı: karttaki eski düzen durur, kitap onunla açılır (6 Meal'inki silinmişti, 27 Aralık 2026)
    end
    defter:saveSetting(k.yol, t)
    defter:flush()
end

bak = function() guvenle(bak_ic) end
bak_ic = function()
    if not is or not is.pid then return end
    if is.oto and not uykuda() and (not sarjda() or ReaderUI.instance or is.bekliyor and bos_bellek() < BELLEK_ELDE) then return bitir() end
    if is.oto and not sarjda() and not is.pilde then return bitir() end
    local k = is.liste[is.no]
    if not ffiUtil.isSubProcessDone(is.pid) then
        if not is.bekliyor and os.time() - is.bas > (is.pilde and not sarjda() and PIL_COK or EN_COK) then ffiUtil.terminateSubProcess(is.pid) end
        if is.sessiz and not is.oto and bos_bellek() < BELLEK_DUR then -- yarım kalan kitap: şarjda tamamlanır
            logger.info("hazırla: bellek azaldı, sonraki açılışa bırakıldı", k.yol)
            dar_yaz(k.yol)
            return bitir()
        end
        if is.oto and not is.dar and bos_bellek() < (uykuda() and BELLEK_UYKU or BELLEK_DUR) then
            is.dar = true
            logger.info("hazırla: bellek azaldı, bırakıldı", k.yol)
            ffiUtil.terminateSubProcess(is.pid)
        end
        UIManager:scheduleIn(2, bak)
        return
    end
    is.pid = nil
    local f, satir = io.open(SONUC, "r"), ""
    if f then satir = f:read("*a") or ""; f:close(); os.remove(SONUC) end
    local hal, sure, yer = satir:match("^(%a+)\t?(%d*)\t?(.*)$")
    sure = tonumber(sure) or 0
    logger.info("hazırla:", k.yol, hal or "yanıt yok", sure, "toplam", os.time() - is.bas)
    local dar = is.dar
    is.dar = nil
    if dar and ReaderUI.instance then
        atlanan[k.yol] = true
        is.deneme, is.durakladi = nil, nil
        is.no = is.no + 1
        return baslat()
    end
    if dar and is.oto then
        dar_yaz(k.yol)
        is.deneme, is.durakladi = nil, nil
        is.no = is.no + 1
        return baslat()
    end
    if is.deneme then -- aynı kitap ikinci kez hızlı açıldı mı?
        local ilk = is.deneme
        is.deneme = nil
        if is.durakladi then -- bekletildi: süre ölçülemedi, sonraki kitapta yine bakılır
            is.durakladi = nil
            is.no = is.no + 1
            return baslat()
        end
        if hal ~= "tamam" or sure > 20 and sure > ilk / 2 then
            if is.oto then -- tek kitaba bakıp vazgeçme; birkaçında işe yaramazsa bir gün ara ver
                logger.info("hazırla: ikinci açılış yavaş,", k.yol, ilk, sure)
                is.bosa = (is.bosa or 0) + 1
                if is.bosa < BOSA then is.no = is.no + 1; return baslat() end
                defter:saveSetting("_oto_dur", { surumler(), os.time() })
            end
            defter:delSetting(k.yol)
            return bitir("Hazırlık işe yaramadı: aynı kitap ikinci açılışta da " .. sure .. " saniye sürdü (ilki " .. ilk .. "). Boşuna sürmesin diye durdum.")
        end
        is.denendi = true
        defter:saveSetting("_denendi", surumler())
        is.no = is.no + 1
        return baslat()
    end
    is.sn, is.harf = is.sn + os.time() - is.bas, is.harf + k.harf
    if hal == "tamam" then
        kaydet(k, { onbellek = yer, sure = sure })
        is.tamam = is.tamam + 1
        if not is.denendi and sure > 20 and not is.durakladi then is.deneme = sure; return baslat() end
        is.durakladi = nil
    elseif hal == "kucuk" then
        kaydet(k, { kucuk = true, sure = sure })
        is.tamam = is.tamam + 1
    else
        local eski = defter:readSetting(k.yol)
        local kez = eski and eski.surum == surumler() and eski.imza == is.imza and (eski.kez or 0) + 1 or 1
        kaydet(k, { olmadi = kez >= KEZ, kez = kez }) -- geçici bir takılma olabilir: bir daha denenir
        is.olmayan = is.olmayan + 1
    end
    if is.sessiz and (not is.oto or k.yarim) then
        defter:delSetting(YARIM) -- olmadıysa da: her seferinde yeniden denemesin
        local koru = package.loaded["rm_koru"] -- 2-koru.lua
        if koru and hal == "tamam" then pcall(koru.tazele, k.yol, yer) end
    end
    is.no = is.no + 1
    baslat()
end

-- yarım kalan kitabı ana ekrandayken arkada tamamla
local function sessiz_tamamla()
    if is or ReaderUI.instance or not require("apps/filemanager/filemanager").instance or not dik_mi() then return end
    local d = defteri_ac()
    local yol = d:readSetting(YARIM)
    if not yol then return end
    if lfs.attributes(yol, "mode") ~= "file" then d:delSetting(YARIM); return end
    if sigmaz(yol) then return end
    is = { sessiz = true, denendi = true, liste = { { yol = yol, ad = "", harf = 1 } }, imza = ayar_imzasi(),
        no = 1, sn = 0, harf = 0, tamam = 0, olmayan = 0 }
    baslat()
end
local son_dokunma, sonra_bak = os.time(), 0
local sessiz_bekle
local function sessiz_dene() -- kitaplıkta gezilirken başlamaz: her kitap kapanışında 6 Meal baştan diziliyor, Kobo donuyordu (27 Aralık 2026)
    if not sarjda() then return end -- pildeyken hiç; şarja takılınca oto_plan yarım kalanı önce alır
    if os.time() - son_dokunma < BOSTA then
        if not ReaderUI.instance and defteri_ac():readSetting(YARIM) then sessiz_bekle(BOSTA) end
        return
    end
    pcall(sessiz_tamamla)
end
sessiz_bekle = function(sn)
    UIManager:unschedule(sessiz_dene)
    UIManager:scheduleIn(sn, sessiz_dene)
end
sessiz_bekle(30) -- geçen sefer USB ya da kapanma yüzünden yarım kaldıysa

-- KENDİLİĞİNDEN: şarjda, ana ekranda
local neden -- başlamadıysa uyku ekranına yazılacak
local function oto_plan(uyuyor) -- yapılacak iş; yoksa nil (nedeni: neden)
    if os.time() < sonra_bak then return end -- neden: bir önceki bakıştaki
    neden = nil
    local acik = acik_kitap()
    local pilde = uyuyor and pil_olur()
    if G_reader_settings:isFalse("rm_oto_hazirla") or not (sarjda() or pilde) then return end
    if ReaderUI.instance then
        if not uyuyor then return end
        if bos_bellek() < BELLEK_BAS then neden = "Bellek yetmedi  ·  ana sayfadayken uyut"; return end
    elseif not require("apps/filemanager/filemanager").instance then return end
    if not dik_mi() then neden = "Kitaplar dik ekranda hazırlanır"; return end
    local d = defteri_ac()
    local dur = d:readSetting("_oto_dur")
    if type(dur) == "table" and dur[1] == surumler() and math.abs(os.time() - dur[2]) < 86400 then
        neden = "Hazırlamaya bir gün ara verildi"; return
    end
    if not yer_var() then neden = "Kartta yer az  ·  kitaplar hazırlanamıyor"; return end
    local ham, _, hazir, imza = listeyi_oku(0)
    if not ham then neden = "Kitap listesi bulunamadı"; return end
    local yarim, liste = d:readSetting(YARIM), {}
    if yarim and lfs.attributes(yarim, "mode") ~= "file" then d:delSetting(YARIM); yarim = nil end
    for _, k in ipairs(ham) do
        if k.yol == yarim then k.yarim = true end
        if not (pilde and not k.yarim) and k.yol ~= acik and not (acik and atlanan[k.yol]) and not sigmaz(k.yol) then liste[#liste + 1] = k end
    end
    table.sort(liste, function(a, b)
        if (a.yarim or false) ~= (b.yarim or false) then return a.yarim or false end -- yarım kalan önce
        return a.harf > b.harf -- sonra en çok bekleten
    end)
    if yarim and yarim ~= acik and not (liste[1] and liste[1].yarim) and not (acik and atlanan[yarim]) and not sigmaz(yarim) then -- hazır görünüyor ama yeni ayarıyla yarım kaldı
        table.insert(liste, 1, { yol = yarim, ad = "", harf = 1000000, yarim = true })
        hazir = math.max(0, hazir - 1)
    end
    if #liste == 0 then
        if pilde then return end
        neden = "Bütün kitaplar hazır  ·  " .. hazir
        if not acik then sonra_bak = os.time() + 600 end
        return
    end
    return { sessiz = true, oto = true, pilde = pilde, hazir = hazir, denendi = d:readSetting("_denendi") == surumler(), liste = liste, imza = imza,
        no = 1, sn = 0, harf = 0, tamam = 0, olmayan = 0 }
end
local function oto_baslat() -- başladıysa ya da zaten sürüyorsa true
    if is and not is.oto and uykuda() and sarjda() then bitir() end -- elle başlatılmıştı: uykuda kendiliğinden sürsün
    if is then return is.oto or false end
    is = oto_plan(uykuda())
    if not is then return false end
    if is.pilde then pil_kez = pil_kez + 1 end
    logger.info("hazırla: kendiliğinden,", #is.liste, "kitap", is.pilde and "(şarjsız, uykuda)" or "", "boş MB", bos_bellek(), ReaderUI.instance and "(kitap açık)" or "")
    guvenle(baslat)
    return is ~= nil
end
-- 2-uyku.lua: uyku ekranı çizilirken üst satıra yazılacak; şarjda değilse nil. KOReader asıl uykuya 15 saniye sonra geçer, iş daha önce başlasın
local function erken() if uykuda() then local ok, h = pcall(oto_baslat); if not ok then logger.warn("hazırla, erken:", h) end end end
local function uyku_basi()
    if not (sarjda() or pil_olur()) then return end
    if is and not is.oto then bitir() end
    UIManager:unschedule(erken)
    UIManager:scheduleIn(3, erken)
    if is then return uyku_metni() end
    local p = oto_plan(true)
    if p then return "Kitaplar hazırlanıyor  ·  " .. p.hazir .. " / " .. p.hazir + #p.liste end
    return neden
end
local function oto_dene() -- yalnız şarjdayken 20 saniyede bir; kablo çıkınca kendini bırakır
    if not sarjda() then return end
    if os.time() - son_dokunma >= BOSTA then
        local ok, h = pcall(oto_baslat)
        if not ok then logger.warn("hazırla, kendiliğinden:", h) end
    end
    UIManager:scheduleIn(BOSTA, oto_dene)
end
local function oto_kur(sn)
    UIManager:unschedule(oto_dene)
    if sarjda() then UIManager:scheduleIn(sn or BOSTA, oto_dene) end
end
if UIManager.event_hook then
    UIManager.event_hook:register("InputEvent", function()
        son_dokunma = os.time()
        beklet()
    end)
end
local takildi, cikti = Device._beforeCharging, Device._afterNotCharging
function Device:_beforeCharging(...)
    local r = takildi and takildi(self, ...)
    sonra_bak = 0
    UIManager:unschedule(oto_dene)
    UIManager:scheduleIn(BOSTA, oto_dene)
    return r
end
function Device:_afterNotCharging(...)
    if is and is.oto and not is.pilde then pcall(bitir) end
    UIManager:unschedule(oto_dene)
    return cikti and cikti(self, ...)
end
-- Şarjdayken (ya da yarım kalan kitap varken) uyutuldu: ekran uykuda görünür, iş bitince ya da kablo çıkınca gerçekten uyur
local uyut, yazilan = Device.suspend, nil
local function bekci()
    if not Device.screen_saver_mode or Device.screen_saver_lock then return end -- uyandırıldı
    if is and is.oto then return UIManager:scheduleIn(5, bekci) end
    Device:suspend()
end
if uyut then
    function Device:suspend(...)
        UIManager:unschedule(bekci)
        if self.screen_saver_mode and not self.screen_saver_lock then
            local ok, r = pcall(oto_baslat)
            if ok and r then
                sur()
                bildirildi = 0
                uyku_yaz()
                UIManager:scheduleIn(5, bekci)
                logger.info("hazırla: iş bitince uyunacak")
                return
            end
            if not ok then logger.warn("hazırla, uyku:", r) end
            if sarjda() then
                logger.info("hazırla: uykuda başlamadı,", neden or "neden yok")
                local uyku = package.loaded["rm_uyku"]
                if neden and yazilan ~= neden and uyku and uyku.bildir then
                    yazilan = neden
                    local yazdi, oldu = pcall(uyku.bildir, neden)
                    if yazdi and oldu then -- ekran yenilensin, sonra uyu
                        UIManager:scheduleIn(1, bekci)
                        return
                    end
                end
                yazilan = nil
            end
        end
        return uyut(self, ...)
    end
end
oto_kur()

local onClose = ReaderUI.onClose
function ReaderUI:onClose(...)
    pcall(function()
        local r, belge = self.rolling, self.document
        local k = r and belge and not dik_mi() and defteri_ac():readSetting(belge.file)
        if k and not k.kucuk and not k.yan then -- yalnız bu kitap; şarjda yeniden hazırlanır. Yedeği varsa birak() geri alır
            k.yan = true
            defter:saveSetting(belge.file, k)
            defter:flush()
        end
        local hal = r and belge and r.rendering_state
        if hal and r.RENDERING_STATE and hal ~= r.RENDERING_STATE.DO_RELOAD_DOCUMENT
            and (lfs.attributes(belge.file, "size") or 0) >= YARIM_BOY then
            local d = defteri_ac()
            d:saveSetting(YARIM, belge.file)
            sonra_bak, pil_kez = 0, 0
            d:flush()
        end
    end)
    local sonuc = onClose(self, ...)
    sessiz_bekle(5)
    return sonuc
end

local function hazirla(en_az)
    if is and is.sessiz then bitir() end
    if is then return end
    local liste, _, _, imza = listeyi_oku(en_az)
    if not liste or #liste == 0 then return end
    is = { liste = liste, imza = imza, no = 1, sn = 0, harf = 0, tamam = 0, olmayan = 0, uyku = PluginShare.pause_auto_suspend }
    PluginShare.pause_auto_suspend = true
    baslat()
end

local function sor()
    if not dik_mi() then
        UIManager:show(InfoMessage:new{ text = "Kitaplar dik sayfaya göre hazırlanır. Önce Kobo'yu dik çevir." })
        return
    end
    local buyuk, bh, b_hazir = listeyi_oku(BUYUK)
    if not buyuk then
        UIManager:show(InfoMessage:new{ text = "Kitap listesi bulunamadı (.adds/arama/hazirla.txt)." })
        return
    end
    local hepsi, hh, h_hazir = listeyi_oku(0)
    local sayi = package.loaded["rm_kitap_sayisi"] -- 2-remarkable.lua: karttaki bütün kitaplar
    local iyi, toplam = pcall(function() return sayi and sayi() or 0 end)
    local kalan = iyi and toplam - h_hazir - #hepsi or 0 -- listeye girmeyen kısa ve resimli kitaplar
    local HIZ = 200000 -- ölçülen: saniyede yaklaşık bu kadar harf
    local d
    local function dugme(ad, t, h, en_az)
        return { { text = #t > 0 and ad .. ": " .. #t .. " kitap, yaklaşık " .. dakika(h / HIZ + 4 * #t) .. " dakika" or ad .. ": hazır",
            enabled = #t > 0, callback = function() UIManager:close(d); hazirla(en_az) end } }
    end
    d = ButtonDialog:new{
        title = "Kitapları hızlı açılışa hazırla\n\nHer kitap bir kez sayfalanır ve saklanır. Sonra birkaç saniyede açılır.\nŞu an hazır: "
            .. h_hazir .. " kitap" .. (kalan > 0 and "\nKalan " .. kalan .. " kitap kısa ya da resimli, hazırlık istemez." or "") .. "\n\nKobo şarjdayken bunu kendiliğinden de yapar. Beklemeden başlatmak için seç.",
        title_align = "center",
        buttons = {
            dugme("Büyük kitaplar", buyuk, bh, BUYUK),
            dugme("Bütün kitaplar", hepsi, hh, 0),
            { { text = "Vazgeç", id = "close", callback = function() UIManager:close(d) end } },
        },
    }
    UIManager:show(d)
end
local function durum() -- 2-bilgi.lua: hazır olan ve bütün büyük kitaplar
    local kalan, _, hazir = listeyi_oku(BUYUK)
    if kalan then return hazir, hazir + #kalan end
end
local function birak(yol) -- 2-koru.lua: hazır düzenin yedeği var, arkada yeniden dizme
    local d = defteri_ac()
    local k = d:readSetting(yol)
    if k and k.yan then k.yan = nil; d:saveSetting(yol, k); d:flush() end
    if d:readSetting(YARIM) == yol then d:delSetting(YARIM); d:flush() end
end
-- 2-okuma-ayari.lua: hiç açılmamış ama başka yazı ayarıyla hazırlanmış kitabın o günkü ayarı
local function eski(yol)
    local k = defteri_ac():readSetting(yol)
    if not k or not k.imza or not k.onbellek or k.surum ~= surumler() or lfs.attributes(k.onbellek, "mode") ~= "file" or k.boy ~= lfs.attributes(yol, "size") then return end
    local m = ";" .. k.imza .. ";"
    local b, a = tonumber(m:match(";copt_font_size=([%d.]+);")), tonumber(m:match(";copt_line_spacing=([%d.]+);"))
    if not b then return end
    local t = { copt_font_size = b, copt_line_spacing = a }
    local kenar = m:match(";copt_h_page_margins=([^;]*);")
    if kenar then
        local x, y = tonumber(kenar:match("1:([%d.]+)")), tonumber(kenar:match(",2:([%d.]+)"))
        if x and y then t.copt_h_page_margins = { x, y } end
    end
    t.font_face = m:match(";cre_font=([^;]*);")
    if m:find(";rm_yazi_tipi=true;", 1, true) then t.style_tweaks = { font_family_all_inherit = true } end
    local arap = m:match(";rm_arapca=([^;]*);")
    if arap and arap ~= "" then t.style_tweaks = t.style_tweaks or {}; t.style_tweaks[arap] = true end
    t.copt_t_page_margin = tonumber(m:match(";copt_t_page_margin=([%d.]+);")) or 15 -- 15: KOReader'ın kendi boşluğu
    t.copt_b_page_margin = tonumber(m:match(";copt_b_page_margin=([%d.]+);")) or 15
    return t
end
local function yeni_mi(yol) -- 2-okuma-ayari.lua: şimdiki ortak yazıyla hazırlandı, doğrudan onunla açılabilir
    local k = defteri_ac():readSetting(yol)
    local z = G_reader_settings:readSetting("rm_yazi_zaman")
    if not z or not k or not k.onbellek then return false end
    -- zaman 27 Aralık 2026'da eklendi; ondan önceki kayıtlarda yoktur, hepsi o günkü ortak yazıyla hazırlanmıştı
    if k.zaman ~= z and (k.zaman or z > 1798355924) then return false end
    local imza = ayar_imzasi()
    return k.imza == imza and hazir_mi(yol, imza) and true or false
end
-- 2-aciliyor.lua: bu büyük kitabın hazır düzeni yok, açılması dakikalar sürebilir mi
local function uzun(yol)
    if (lfs.attributes(yol, "size") or 0) < 4e6 or yol:find("izgi Roman", 1, true) then return false end
    if hazir_mi(yol, ayar_imzasi()) then return false end
    return (defteri_ac():readSetting("_acilan") or {})[yol] ~= surumler()
end
local function acildi(yol) -- 2-bellek.lua: kitap elle açıldı, bundan sonra çabuk açılır
    if (lfs.attributes(yol, "size") or 0) < 4e6 then return end
    local d = defteri_ac()
    local t = d:readSetting("_acilan") or {}
    if t[yol] == surumler() then return end
    t[yol] = surumler()
    d:saveSetting("_acilan", t)
    d:flush()
end
local function unut(yol) -- 2-bellek.lua: hazır düzeniyle açılamıyor
    local d = defteri_ac()
    local k = d:readSetting(yol)
    if not k then return end
    if k.onbellek then os.remove(k.onbellek) end
    d:delSetting(yol)
    d:flush()
end
package.loaded["rm_hazirla"] = { uyku_basi = uyku_basi, yeni_mi = yeni_mi, unut = unut, uzun = uzun, acildi = acildi, eski = eski, sor = sor, durdur = bitir, durum = durum, birak = birak }

-- kitap açılırken ya da KOReader kapanırken (USB dahil) arka iş kalmasın
local showReaderCoroutine = ReaderUI.showReaderCoroutine
function ReaderUI:showReaderCoroutine(yol, ...)
    pcall(bitir)
    UIManager:unschedule(sessiz_dene)
    pcall(function() -- açılırken zaten baştan sayfalanacak
        if defteri_ac():readSetting(YARIM) == yol then defter:delSetting(YARIM); defter:flush() end
    end)
    return showReaderCoroutine(self, yol, ...)
end
local quit = UIManager.quit
function UIManager:quit(...)
    pcall(bitir)
    return quit(self, ...)
end

local addToMainMenu = FileSearcher.addToMainMenu
function FileSearcher:addToMainMenu(ogeler)
    addToMainMenu(self, ogeler)
    if not self.ui.document then
        ogeler.kitap_hazirla = { text = "Kitapları hızlı açılışa hazırla", sorting_hint = "search", callback = sor }
    end
end

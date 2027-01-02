-- İnternet > "Sistemi güncelle": sistemimizin yeni hâlini internetten getirir. Yalnız görünüm, özellik ve Osmanlıca sözlük dosyaları gelir;
-- kitaplara, notlara, koleksiyonlara, ayarlara dokunmaz. İmzası tutmayan, eksik ya da eski yenilik kurulmaz (1-emniyet.lua geri döndürür).
-- YAYIN: yükleyici/internet/yayin.py; YAPI'yı o artırır. ADRES boşken satır görünmez. Kapatmak için bu dosyayı silin.
local YAPI = 75
local ADRES = os.getenv("RM_YENILIK") or "https://kitaplarim-yenilik.pages.dev/"
local YEDEK = os.getenv("RM_YENILIK2") or "https://raw.githubusercontent.com/furkanpayas-sketch/kitaplarim/main/" -- ikinci adres: ilki cevap vermezse kendiliğinden buna geçilir
local ANAHTAR = "b7caf8144e1579dd1b955a36acb1cb186d8819deb7a6c0dd663ea21703d7c6af"

local DataStorage = require("datastorage")
local Device = require("device")
local Event = require("ui/event")
local JSON = require("json")
local PluginShare = require("pluginshare")
local UIManager = require("ui/uimanager")
local ffi = require("ffi")
local ffiUtil = require("ffi/util")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local ANA = ffiUtil.realpath(DataStorage:getDataDir()) or DataStorage:getDataDir()
local DURUM = (os.getenv("RM_TMP") or "/tmp") .. "/rm_yenilik.json"
local INEN = ANA .. "/cache/rm_yenilik"
local EN_BUYUK = 30 * 1024 * 1024

local function oku(yol)
    local f = io.open(yol, "rb")
    if not f then return end
    local s = f:read("*a"); f:close()
    return s
end
local function yaz(yol, s)
    local f = io.open(yol .. ".y", "wb")
    if not f then return false end
    local ok = f:write(s) and f:flush()
    f:close()
    return ok and os.rename(yol .. ".y", yol)
end

-- 1) Çocuk süreç: indirir, imzaya bakar, kurar. Ekrana dokunmaz -------------------------------------------------------------
local function imza_tamam(imza, metin)
    if #imza ~= 128 or imza:find("%X") then return false end
    pcall(ffi.cdef, "int ED25519_verify(const uint8_t *message, size_t message_len, const uint8_t *signature, const uint8_t *public_key);")
    local ok, r = pcall(function()
        local function bayt(h) return (h:gsub("%x%x", function(x) return string.char(tonumber(x, 16)) end)) end
        return ffi.loadlib("crypto", "57").ED25519_verify(metin, #metin, bayt(imza), bayt(ANAHTAR))
    end)
    if not ok then logger.warn("yenilik, imza:", r) end
    return ok and r == 1
end
local function getir_yer(adres, ad, en_cok)
    local ltn12, util_ = require("ltn12"), require("socketutil")
    local istek = adres:match("^https:") and require("ssl.https") or require("socket.http")
    local t, n = {}, 0
    util_:set_timeout(20, 300)
    local _, kod = istek.request({ url = adres .. ad, sink = function(p)
        if p then
            n = n + #p
            if n > en_cok then return nil, "büyük" end
            t[#t + 1] = p
        end
        return 1
    end })
    util_:reset_timeout()
    if kod ~= 200 then return nil, tostring(kod) end
    return table.concat(t)
end
local calisan -- bu işte cevap veren adres; paket de önce ondan istenir
local function getir(ad, en_cok)
    local yerler, neden = { ADRES }, nil
    if YEDEK ~= "" then table.insert(yerler, calisan == YEDEK and 1 or 2, YEDEK) end
    for _, y in ipairs(yerler) do
        local s, n = getir_yer(y, ad, en_cok)
        if s and (ad ~= "surum.txt" or s:match("^%x+\n{")) then calisan = y; return s end -- engel sayfası da 200 dönebilir: liste değilse ötekine bak
        n = n or "beklenmeyen sayfa"
        if not neden or neden == "404" then neden = n end -- 404 yalnız hepsi 404 derse "yenilik yok" sayılır
    end
    return nil, neden
end
local function izinli(y) return not y:find("..", 1, true) and (y:match("^patches/2%-[^/]+%.lua$") or y:match("^icons/rm%.[^/]+%.svg$")) end
-- Sözlük ayrı pakettir ("veri"): eski sistemler bu alanı tanımaz, atlar. Sürümü SQLite başlığındaki user_version'dır (61-64. bayt); yalnız daha yenisi iner
local VERI = { ["data/osmanlica.sqlite"] = true }
local function veri_surumu(yol)
    local f = io.open(ANA .. "/" .. yol, "rb")
    if not f then return -1 end
    f:seek("set", 60)
    local a, b, c, d = (f:read(4) or ""):byte(1, 4)
    f:close()
    return d and ((a * 256 + b) * 256 + c) * 256 + d or -1
end
local function yeni_veri(l)
    local t = {}
    for _, x in ipairs(l.veri or {}) do if x.surum > veri_surumu(x.yol) then t[#t + 1] = x end end
    return t
end
local function coz(s) -- imzalı liste; dönen: tablo ya da nil, neden
    local imza, metin = (s or ""):match("^(%x+)\n(.+)$")
    if not imza or not imza_tamam(imza, metin) then return nil, "imza" end
    local ok, l = pcall(JSON.decode, metin)
    if not ok or type(l) ~= "table" or type(l.no) ~= "number" or type(l.dosyalar) ~= "table" or type(l.paket) ~= "string" or not l.paket:match("^yenilik%-%d+%.bin$") then return nil, "imza" end
    for _, x in ipairs(l.dosyalar) do if not izinli(x[1]) then return nil, "imza" end end
    for _, y in ipairs(l.sil or {}) do if not y:match("^patches/2%-[^/]+%.lua$") or y:find("..", 1, true) then return nil, "imza" end end
    if l.veri ~= nil and type(l.veri) ~= "table" then return nil, "imza" end
    for _, x in ipairs(l.veri or {}) do
        if type(x) ~= "table" or not VERI[x.yol] or type(x.surum) ~= "number" or type(x.boy) ~= "number" or type(x.sha) ~= "string" or type(x.paket) ~= "string" or not x.paket:match("^sozluk%-%d+%.bin$") then return nil, "imza" end
    end
    return l
end
local function uyar(l) -- bu yenilik altyapının bu sürümüyle denendi mi
    local rev = oku(ANA .. "/git-rev") or ""
    for _, k in ipairs(l.kor or {}) do if #k > 0 and rev:sub(1, #k) == k then return true end end
    return false
end
-- Kafe, otel ağları giriş sayfası ister: düz adres sorulunca bizim siteye değil o sayfaya gönderirler
local function giris_istiyor()
    if not ADRES:match("^https:") then return false end
    local ok, r = pcall(function()
        local util_ = require("socketutil")
        util_:set_timeout(8, 12)
        local _, kod, bas = require("socket.http").request({ url = ADRES:gsub("^https", "http") .. "surum.txt", redirect = false, sink = require("ltn12").sink.null() })
        util_:reset_timeout()
        if type(kod) ~= "number" then return false end
        return not (kod >= 300 and kod < 400 and type(bas) == "table" and (bas.location or ""):sub(1, #ADRES) == ADRES) and kod
    end)
    return ok and r
end
local function bak_cocuk()
    local s, neden
    for i = 1, 3 do -- ağa yeni bağlanıldıysa internet birkaç saniye geç gelebilir
        s, neden = getir("surum.txt", 200000)
        if s or tonumber(neden) then break end
        if i < 3 then ffiUtil.sleep(3) end
    end
    if neden == "404" then return { sonuc = "yok" } end -- daha hiç yenilik yayınlanmadı
    if not s then
        if tonumber(neden) then return { hata = "ulasilamadi", neden = neden } end -- güvenli bağlantı kuruldu, sitenin kendisi geri çevirdi: suç Wi-Fi'nin değil
        local kod = giris_istiyor()
        return { hata = kod and "giris" or "ulasilamadi", neden = neden, kod = kod or nil }
    end
    local l
    l, neden = coz(s)
    if not l then return { hata = neden } end
    local bozuk = tonumber(oku(ANA .. "/rm_geri_dondu") or "") or 0
    local yeni, veri = l.no > YAPI and l.no > bozuk, l.no ~= bozuk and yeni_veri(l) or {}
    if not yeni and #veri == 0 then return { sonuc = "yok" } end
    if not uyar(l) then return { hata = "surum" } end
    local yazi = {}
    for _, y in ipairs(yeni and l.yazi or {}) do yazi[#yazi + 1] = y end
    for _, x in ipairs(veri) do yazi[#yazi + 1] = x.yazi end
    return { sonuc = "var", tarih = l.tarih, yazi = yazi, liste = s }
end
local function kur_cocuk(s)
    local l, neden = coz(s)
    local veri = l and yeni_veri(l) or {}
    if not l or l.no <= YAPI and #veri == 0 then return { hata = neden or "imza" } end
    local yeni = l.no > YAPI
    if not uyar(l) then return { hata = "surum" } end
    local sha = require("ffi/sha2").sha256
    local b
    if yeni then
        b, neden = getir(l.paket, EN_BUYUK)
        if not b then return { hata = "ulasilamadi", neden = neden } end
        if #b ~= l.boy then return { hata = "eksik" } end
    end
    lfs.mkdir(ANA .. "/cache"); lfs.mkdir(INEN)
    ffiUtil.purgeDir(INEN); lfs.mkdir(INEN)
    local yeniler, i, toplam = {}, 1, 0
    for n, x in ipairs(yeni and l.dosyalar or {}) do
        local p = b:sub(i, i + x[2] - 1)
        i = i + x[2]
        local var = lfs.attributes(ANA .. "/" .. x[1], "size") == x[2] and oku(ANA .. "/" .. x[1]) == p
        if not var then
            if #p ~= x[2] or sha(p) ~= x[3] then return { hata = "eksik" } end
            if x[1]:match("%.lua$") and not loadstring(p) then return { hata = "eksik" } end
            local g = INEN .. "/" .. n
            if not yaz(g, p) or lfs.attributes(g, "size") ~= #p then return { hata = "yazilamadi" } end
            yeniler[#yeniler + 1] = { y = x[1], kaynak = g }
            toplam = toplam + #p
        end
    end
    b = nil
    for n, x in ipairs(veri) do
        local p
        p, neden = getir(x.paket, EN_BUYUK)
        if not p then return { hata = "ulasilamadi", neden = neden } end
        if #p ~= x.boy or sha(p) ~= x.sha then return { hata = "eksik" } end
        local g = INEN .. "/v" .. n
        if not yaz(g, p) or lfs.attributes(g, "size") ~= #p then return { hata = "yazilamadi" } end
        yeniler[#yeniler + 1] = { y = x.yol, kaynak = g }
    end
    local E = package.loaded["rm_emniyet"]
    if not E then return { hata = "yazilamadi", neden = "emniyet yok" } end
    yaz(DURUM, JSON.encode({ kuruyor = true }))
    local ok, oldu = pcall(E.kur, yeniler, yeni and l.sil or nil, l.no)
    if not ok then pcall(E.geri); neden = oldu end
    ffiUtil.purgeDir(INEN)
    if not ok or not oldu then return { hata = "yazilamadi", neden = neden } end
    return { sonuc = "kuruldu", say = #yeniler }
end

-- 2) Ekran -----------------------------------------------------------------------------------------------------------------
local HATA = {
    wifi = { "Wi-Fi'ye bağlanamadı", "Ev internetin açık mı, Kobo ona yakın mı, bir bak." },
    ulasilamadi = { "Güncelleme sitesine ulaşılamadı", "Biraz sonra yeniden dene ya da başka ağa geç." },
    giris = { "Bu Wi-Fi izin vermiyor", "Giriş istiyor ya da siteyi engelliyor olabilir." },
    imza = { "Güncelleme doğrulanamadı", "Güvenlik için kurulmadı. Hiçbir şey değişmedi." },
    eksik = { "Güncelleme eksik geldi", "Kurulmadı. Biraz sonra yeniden dene." },
    surum = { "Önce kabloyla güncellenmeli", "Bu güncelleme Kobo'ndaki programa uymuyor." },
    yazilamadi = { "Güncelleme kurulamadı", "Kobo'n eski hâliyle çalışmaya devam eder." },
}
local is -- { ui, pencere, pid, wifi = biz açtık }
local bekle
local function P() return package.loaded["rm_pencere"] end
local function ag() return require("ui/network/manager") end
local function wifi_acik() local ok, a = pcall(function() return ag():isWifiOn() end); return ok and a end
local function pencere(bas, alt, satirlar, dugmeler)
    local p_ = P()
    local en, p = p_.en(), p_.pencere{ name = "rm_yenilik" }
    local l = { p_.baslik(bas, alt, en), p_.bosluk(satirlar and 10 or 14) }
    for i, t in ipairs(satirlar or {}) do l[#l + 1] = p_.satir{ text = t, width = en, height = p_.px(44), son = i == #satirlar, callback = function() end } end
    if satirlar then
        l[#l + 1] = p_.bosluk(10)
        l[#l + 1] = p_.yazi("Kitapların, notların ve koleksiyonların olduğu gibi kalır.", 14, nil, en)
        l[#l + 1] = p_.bosluk(12)
    end
    l[#l + 1] = p_.dugmeler(dugmeler(p), en)
    p:kur(l)
    p:ac()
    return p
end
local function birak()
    local i = is
    is = nil
    if not i then return end
    UIManager:unschedule(bekle)
    if i.pid then
        for _ = 1, 60 do -- dosyalar yerine konurken kesilmez
            local ok, d = pcall(function() return JSON.decode(oku(DURUM)) end)
            if not (ok and type(d) == "table" and d.kuruyor) or ffiUtil.isSubProcessDone(i.pid) then break end
            ffiUtil.usleep(250000)
        end
        ffiUtil.terminateSubProcess(i.pid)
        ffiUtil.isSubProcessDone(i.pid, true)
    end
    PluginShare.pause_auto_suspend = i.uyku
    if i.pencere then i.pencere:kapat() end
    os.remove(DURUM)
    if i.wifi then
        local ok, hata = pcall(function() ag():disableWifi(nil, true) end)
        if not ok then logger.warn("yenilik, Wi-Fi kapanmadı:", hata) end
    end
    return i
end
local al
local function tek(ad, is_) return function(p) return { { text = ad, callback = function() p:kapat(); if is_ then is_() end end } } end end
local function yeniden() UIManager:broadcastEvent(Event:new("Restart")) end
local function bitti(d)
    local i = birak()
    if not i then return end
    if d.neden then logger.warn("yenilik:", d.hata, d.neden, d.kod) end
    local h = HATA[d.hata]
    if d.sonuc == "yok" then pencere("Sistemin güncel", "Kobo'nda en son hâli yüklü." .. (i.wifi and " Wi-Fi kapandı." or ""), nil, tek("Tamam"))
    elseif d.sonuc == "kuruldu" then pencere("Sistem güncellendi", "Ekran bir kez kapanıp açılacak. Kaldığın yer kaybolmaz.", nil, tek("Tamam", yeniden))
    else
        h = h or HATA.ulasilamadi
        local n = d.hata == "ulasilamadi" and tostring(d.neden or ""):lower() or "" -- sebep düz sözle yazılsın: fotoğraftan da anlaşılır
        local alt = n:find("certificate") and "Sitenin güvenlik belgesi doğrulanamadı." or n:find("host") and "Sitenin adresi bulunamadı."
            or (n:find("timeout") or n:find("wantread")) and "Site zamanında cevap vermedi." or n:find("refused") and "Site bağlantıyı kabul etmedi."
            or n:match("^%d+$") and "Site isteği geri çevirdi (" .. n .. ")." or h[2] .. (d.kod and " (" .. tostring(d.kod) .. ")" or "")
        local A = (d.hata == "giris" or d.hata == "ulasilamadi" or d.hata == "wifi") and package.loaded["rm_ag_sec"] -- 2-ag-sec.lua
        if A then
            pencere(h[1], alt, nil, function(p) return { { text = "Yeniden dene", callback = function() p:kapat(); al(i.ui) end },
                { text = "Başka ağa geç", callback = function() p:kapat(); UIManager:scheduleIn(0.1, A.ac) end, tur = "dolu" } } end)
            return
        end
        pencere(h[1], h[2], nil, function(p) return { { text = "Yeniden dene", callback = function() p:kapat(); al(i.ui) end }, { text = "Kapat", callback = function() p:kapat() end } } end)
    end
end
local function basla(f, ...)
    local a = { ... }
    os.remove(DURUM)
    is.pid = ffiUtil.runInSubProcess(function()
        pcall(function() -- ağ değişince eski ağın ad çözücüsü bellekte kalıyor (eski glibc): yeni ağınki okunsun
            local C = require("ffi")
            pcall(C.cdef, "int __res_init(void);")
            C.C.__res_init()
        end)
        local ok, d = pcall(f, unpack(a))
        if not ok then d = { hata = "ulasilamadi", neden = tostring(d) } end
        yaz(DURUM, JSON.encode(d))
    end) or nil
    if not is.pid then return bitti({ hata = "ulasilamadi" }) end
end
local function durdur(p) return { { text = "Vazgeç", callback = function() if is then birak() else p:kapat() end end } } end
local goster
goster = function(bas, alt)
    local once = is.pencere
    is.pencere = pencere(bas, alt, nil, durdur)
    is.pencere.donunce = function() if is and is.pencere.donuyor then goster(bas, alt) end end
    if once then once:kapat() end
end
local var_ekrani
var_ekrani = function(d)
    local ui, once = is.ui, is.pencere
    is.pid = nil
    is.pencere = pencere("Güncelleme var", d.tarih, d.yazi, function() return {
        { text = "Sonra", callback = function() birak() end },
        { text = "Yükle", callback = function()
            if not is or is.pid then return end
            goster("Sistem güncelleniyor", "Birkaç dakika sürebilir. Kobo'yu kapatma.")
            basla(kur_cocuk, d.liste)
            UIManager:scheduleIn(1, bekle)
        end, tur = "dolu" },
    } end)
    is.ui = ui
    local p = is.pencere
    p.kapaninca = function() if is and is.pencere == p and not is.pid then birak() end end -- "Sonra"ya dokunmadan kapatınca da iş bitsin: Kobo uyuyabilsin
    p.donunce = function() if is and is.pencere == p and not is.pid then var_ekrani(d) end end
    if once then once:kapat() end
end
bekle = function()
    if not is then return end
    if is.pencere.kapandi and not is.pencere.donuyor then return birak() end -- pencereyi iterek kapattı
    if not is.pid then
        is.say = (is.say or 0) + 1
        local ok, bagli = pcall(function() return ag():isWifiOn() and ag():isConnected() end)
        is.bagli = ok and bagli and (is.bagli or 0) + 1 or 0
        if is.bagli >= 3 then basla(bak_cocuk) elseif is.say > 75 then return bitti({ hata = "wifi" }) end
        return is and UIManager:scheduleIn(1, bekle)
    end
    if not ffiUtil.isSubProcessDone(is.pid) then return UIManager:scheduleIn(1, bekle) end
    is.pid = nil
    local ok, d = pcall(function() return JSON.decode(oku(DURUM)) end)
    if not ok or type(d) ~= "table" or d.kuruyor then d = { hata = "yazilamadi" } end
    if d.sonuc == "var" then return var_ekrani(d) end
    bitti(d)
end
al = function(ui, biz_actik)
    if is then return end
    local W, biz = package.loaded["rm_ag_sec"], biz_actik or not wifi_acik()
    if W and W.bagla and biz_actik == nil then -- önce bağlantı: tanımadığı evde ağ listesi gelir, seçilince buradan sürer
        return W.bagla(function() al(ui, biz) end, function() if biz then pcall(function() ag():disableWifi(nil, true) end) end end)
    end
    is = { ui = ui, uyku = PluginShare.pause_auto_suspend, wifi = biz }
    PluginShare.pause_auto_suspend = true
    goster("Güncelleme aranıyor", "Birkaç saniye sürer.")
    UIManager:forceRePaint()
    UIManager:scheduleIn(1, bekle)
    if W and W.bagla then return end -- bağlantı hazır; "bekle" üç saniye sonra başlar
    UIManager:nextTick(function()
        if not is then return end
        local ok, r = pcall(function() return ag():turnOnWifiAndWaitForConnection(function() if is and not is.pid then basla(bak_cocuk) end end) end)
        if not ok then logger.warn("yenilik, Wi-Fi:", r) end
        if is and not is.pid and (not ok or r == false) then bitti({ hata = "wifi" }) end
    end)
end
package.loaded["rm_yenilik"] = { al = al, var = ADRES ~= "", yapi = YAPI }

-- 3) Yeni hâl düzgün açıldıysa onayla; dosyalardan biri yüklenemediyse hemen eskiye dön -------------------------------------
local E = package.loaded["rm_emniyet"]
local denenen = E and lfs.attributes(E.isaret, "mode") -- bu açılış yeni hâlin denemesi; az önce kurulan (daha açılmamış) yenilik onaylanmaz
local function onayla()
    if not denenen then return true end
    denenen = false
    local durum, degisen = require("userpatch").execution_status or {}, E.degisen()
    for ad, iyi in pairs(durum) do
        if iyi == false and degisen["patches/" .. ad] then
            logger.warn("yenilik: yüklenemeyen dosya var, eski hâline dönülüyor:", ad)
            E.geri()
            return false
        end
    end
    os.remove(E.isaret)
    return true
end
if denenen then
    UIManager:scheduleIn(20, function() if not onayla() then yeniden() end end)
end
local quit = UIManager.quit
function UIManager:quit(...)
    if is then birak() end
    pcall(onayla)
    return quit(self, ...)
end
local uyu = Device._beforeSuspend
function Device:_beforeSuspend(...)
    if is then birak() end
    return uyu(self, ...)
end

-- İnternet penceresinde "Başka ağa geç": yakındaki Wi-Fi ağları bizim listemizde; dokununca eskisi bırakılır, yenisine bağlanılır.
-- Bağlanamazsa eski ağa kendiliğinden dönülür. Şifreler KOReader'ın kendi ağ kaydında durur; kayda (log) ağ adı ve şifre yazılmaz.
-- Kapatmak için bu dosyayı silin.
local InputDialog = require("ui/widget/inputdialog")
local Screen = require("device").screen
local UIManager = require("ui/uimanager")
local logger = require("logger")
local util = require("util")

local function P() return package.loaded["rm_pencere"] end -- 2-pencere.lua
local function ag() return require("ui/network/manager") end
local function temiz(s) return util.fixUtf8(s or "", "?") end
local function suanki()
    local ok, a = pcall(function() return ag():getCurrentNetwork() end)
    a = ok and type(a) == "table" and a.ssid
    return a and a ~= "" and a or nil
end
local function bagli_ag()
    local ok, a = pcall(function() return ag():getCurrentNetwork() end)
    if ok and type(a) == "table" and a.ssid and a.ssid ~= "" then return { ssid = a.ssid, wpa_supplicant_id = a.id } end
end

local acik -- ekrandaki pencere
local is_ -- { bitince, iptal, arkada }: güncelleme, mail ya da Wi-Fi düğmesi bağlantı bekliyor
local job -- süren bağlanma işi: { co, dur, son, gizli }. Ekran bu sırada çalışmaya devam eder

-- Bağlanma işi parça parça yürür; her beklemede sıra ekrana geçer (KOReader'ınki bitene kadar bütün ekranı kilitliyordu)
local function yurut(j)
    if job ~= j then return end
    if require("device").screen_saver_mode then j.dur = true end -- uykuya geçti: KOReader Wi-Fi'yi kendisi kapatır
    if j.dur and not j.betik then
        job = nil
        ag().pending_connection = false
        if j.son then j.son() end
        return
    end
    local ok, sn = coroutine.resume(j.co)
    if not ok then logger.warn("ağ seçme:", sn) end
    if not ok or coroutine.status(j.co) == "dead" then
        if job == j then job = nil end
        ag().pending_connection = false
        return
    end
    UIManager:scheduleIn(sn or 0.1, function() yurut(j) end)
end
local ise_basla
ise_basla = function(f)
    if job then job.dur = true; job.son = function() ise_basla(f) end; return end -- öncekinin bitmesi beklenir
    job = { co = coroutine.create(f) }
    ag().pending_connection = true
    yurut(job)
end
local function iste() return job and coroutine.running() == job.co end
local function vazgec()
    local i = is_
    if job then job.gizli = true end
    if not i or i.arkada and job then return end -- Wi-Fi düğmesi: pencere kapansa da arkada bağlanır
    is_ = nil
    if job then job.dur = true; job.son = i.iptal elseif i.iptal then i.iptal() end
end
local function goster(bas, alt, icerik, dugmeler)
    local p_, once = P(), acik
    local en, p = p_.en(), p_.pencere{ name = "rm_ag_sec" }
    local l = { p_.baslik(bas, alt, en), p_.bosluk(12) }
    for _, w in ipairs(icerik and icerik(p, en, p_) or {}) do l[#l + 1] = w end
    if dugmeler then l[#l + 1] = p_.dugmeler(dugmeler(p), en) end
    p:kur(l)
    acik = p
    p.kapaninca = function() -- iş bitince bir temiz yenileme: arka arkaya açılan pencerelerin izi alttaki sayfada kalmasın
        if acik == p and not p.sirada then UIManager:setDirty("all", "flashui"); vazgec() end
    end
    p:ac()
    if once and not once.kapandi then once:kapat() end
    UIManager:forceRePaint()
    return p
end
local function kapat() if acik and not acik.kapandi then acik:kapat() end; acik = nil end
local function bosalt() pcall(function() require("device").input:inhibitInputUntil(true) end) end -- beklerken biriken dokunuşlar yeni pencereye gitmesin
local function kapatan(p, is) return function() p.sirada = is and true; p:kapat(); if is then UIManager:scheduleIn(0.1, is) end end end

-- KOReader bağlanırken arka arkaya İngilizce küçük kutular açar; bizim "Bağlanıyor" penceremiz dururken görünmesinler
local function kancala()
    local ffiUtil = require("ffi/util")
    local var, W = pcall(require, "lj-wpaclient/wpaclient")
    W = var and type(W) == "table" and W.__index or nil
    local show, close, uyu, uyku, yap, olay = rawget(UIManager, "show"), rawget(UIManager, "close"), ffiUtil.usleep, ffiUtil.sleep, os.execute, W and W.waitForEvent
    UIManager.show, UIManager.close = function() end, function() end
    if iste() then
        local ver = coroutine.yield
        ffiUtil.usleep = function(us) ver(us / 1e6) end
        ffiUtil.sleep = function(sn) ver(sn) end
        if olay then W.waitForEvent = function(o, ms) -- wpa_supplicant'tan haber beklerken
            while true do
                local r = olay(o, 0)
                if r or ms <= 0 then return r end
                ver(0.1)
                ms = ms - 100
            end
        end end
        os.execute = function(komut) -- Wi-Fi betikleri (adres alma 30 saniye sürebilir) arkada çalışır, bitince haber verir
            local iz = (os.getenv("RM_TMP") or "/tmp") .. "/rm_ag_betik"
            os.remove(iz)
            job.betik = true
            yap("( " .. komut .. " ; echo > '" .. iz .. "' ) >/dev/null 2>&1 &")
            for _ = 1, 225 do
                ver(0.2)
                local f = io.open(iz)
                if f then f:close(); os.remove(iz); break end
            end
            if job then job.betik = nil end
            return 0
        end
    end
    return function()
        UIManager.show, UIManager.close, ffiUtil.usleep, ffiUtil.sleep, os.execute = show, close, uyu, uyku, yap
        if olay then W.waitForEvent = olay end
    end
end
local function sessiz(is, ...)
    local co, t = coroutine.create(is), nil
    local arg = table.pack(...)
    while true do
        local birak = kancala()
        t = table.pack(coroutine.resume(co, table.unpack(arg, 1, arg.n)))
        birak()
        if not t[1] then logger.warn("ağ seçme:", t[2]); return nil end
        if coroutine.status(co) == "dead" then return table.unpack(t, 2, t.n) end
        coroutine.yield(t[2])
        arg = { n = 0 }
    end
end
local function ilerleme(bas, alt, dugme) -- iş sürerken gösterilen pencere; kullanıcı kapattıysa bir daha çıkmaz
    if job and job.gizli then return end
    goster(bas, alt, nil, dugme)
end
local function durdur(p) return { { text = "Vazgeç", callback = function() p:kapat() end } } end

-- Wi-Fi'yi açar, bildiği ağ varsa bağlanır. KOReader'ın kendi yolu tanıdık ağ bulamayınca Wi-Fi'yi geri kapatıyor; burada açık kalır
local function wifi_ac()
    local N = ag()
    N:unscheduleConnectivityCheck()
    sessiz(function() return N:turnOnWifi(function() N:scheduleConnectivityCheck() end, true) end)
end

-- Aynı ağın birden çok vericisi tek satır olur; en güçlüsü (bağlı olan varsa o) kalır
local function ayikla(l)
    local yer, t = {}, {}
    for _, a in ipairs(l or {}) do
        local ad = a.ssid
        if type(ad) == "string" and ad:find("[^%z%s]") then
            local i = yer[ad]
            if not i then t[#t + 1] = a; yer[ad] = #t
            elseif not t[i].connected and (a.connected or (a.signal_quality or 0) > (t[i].signal_quality or 0)) then t[i] = a end
        end
    end
    table.sort(t, function(a, b)
        if (a.connected or false) ~= (b.connected or false) then return a.connected or false end
        return (a.signal_quality or 0) > (b.signal_quality or 0)
    end)
    return t
end
local function sifreli(a) return (a.flags or ""):find("WPA") ~= nil or (a.flags or ""):find("RSN") ~= nil end
local function olmaz(a) -- KOReader'ın bağlanamadığı türler
    local f = a.flags or ""
    return f:find("WEP") or f:find("EAP") and not f:find("PSK")
end

local listele, sifre_sor
local function eskiye_don(eski)
    if not eski then return end
    ilerleme("Bağlanamadı", "Önceki ağına dönülüyor.")
    sessiz(function() ag():disableWifi() end)
    ag().pending_connection = false
    sessiz(function() ag():enableWifi() end)
end
local function olmadi(a, eski, neden)
    eskiye_don(eski)
    goster("Bağlanamadı", eski and suanki() == eski.ssid and "Yeniden “" .. temiz(eski.ssid) .. "” ağındasın." or nil,
        function(_, en, p_) return { p_.yazi(neden == "ip" and "Ağ bulundu ama internet adresi vermedi." or sifreli(a) and "Şifre yanlış olabilir ya da ağ uzakta kalmıştır." or "Ağ uzakta kalmış olabilir.", 18, nil, en), p_.bosluk(14) } end,
        function(p) return {
            { text = "Kapat", callback = kapatan(p) },
            sifreli(a) and { text = "Şifreyi yaz", callback = kapatan(p, function() sifre_sor(a) end), tur = "dolu" } or { text = "Başka ağ seç", callback = kapatan(p, function() listele() end), tur = "dolu" },
        } end)
    bosalt()
end
local function baglan_is(a, sifre) -- sifre: yeni yazıldıysa
    local N, ad = ag(), a.ssid
    local onceki = N:getAllSavedNetworks():readSetting(ad)
    onceki = onceki and { ssid = ad, password = onceki.password, psk = onceki.psk, flags = onceki.flags }
    local eski
    ilerleme("Bağlanıyor", temiz(ad), is_ and durdur)
    if sifre then a.password, a.psk = sifre, nil end
    if not a.password then a.password = "" end
    N:unscheduleConnectivityCheck()
    local oldu
    for _ = 1, 3 do -- eskisi bırakılınca Kobo bildiği başka bir ağa kendiliğinden takılabilir; o da bırakılır
        local b = bagli_ag()
        if b then
            eski = eski or b
            sessiz(function() N:disconnectNetwork(b); N:releaseIP() end)
        end
        a.ssid = ad
        oldu = sessiz(function() return N:authenticateNetwork(a) end)
        local gercek = suanki()
        if not oldu or not gercek or gercek == ad then break end
        oldu = false
    end
    local function geri_al(neden)
        if onceki then N:saveNetwork(onceki) else N:deleteNetwork({ ssid = ad }) end
        a.password, a.psk, a.connected = onceki and onceki.password, onceki and onceki.psk, nil
        a.ssid = ad
        olmadi(a, eski, neden)
    end
    if not oldu then return geri_al("ag") end
    sessiz(function() N:obtainIP() end)
    N.lease_ssid = ad -- yoksa KOReader bu bağlantıyı eski ağın sanıp bir sonraki işte koparıyor
    local tamam
    for _ = 1, 20 do
        local ok, bagli = pcall(function() return N:isWifiOn() and N:isConnected() end)
        tamam = ok and bagli
        if tamam then break end
        coroutine.yield(0.5)
    end
    if not tamam then return geri_al("ip") end
    a.ssid = ad
    N:saveNetwork(a) -- bir dahaki sefere şifre sormadan bağlansın
    N:scheduleConnectivityCheck() -- saat, mail sırası ve Wi-Fi işareti haberdar olur
    if is_ then
        local i = is_
        is_ = nil
        if acik then acik.sirada = true end
        kapat()
        if i.bitince then UIManager:scheduleIn(0.3, i.bitince) end
        if not i.arkada then return end
    end
    if not job.gizli then
        local p = goster("Bağlandı", temiz(ad))
        bosalt()
        UIManager:scheduleIn(3, function() if acik == p then kapat() end end)
    end
end
local function baglan(a, sifre) ise_basla(function() baglan_is(a, sifre) end) end
sifre_sor = function(a)
    local d
    d = InputDialog:new{ title = temiz(a.ssid), input = "", input_hint = "Wi-Fi şifresi", input_type = "text", text_type = "password",
        buttons = { {
            { text = "Vazgeç", id = "close", callback = function() UIManager:close(d); if is_ then UIManager:scheduleIn(0.1, listele) end end },
            { text = "Bağlan", is_enter_default = true, callback = function()
                local s = d:getInputText() or ""
                if #s < 8 then UIManager:show(require("ui/widget/infomessage"):new{ text = "Wi-Fi şifresi en az 8 karakter olur.", timeout = 3 }); return end
                UIManager:close(d)
                UIManager:scheduleIn(0.1, function() baglan(a, s) end)
            end },
        } } }
    UIManager:show(d)
    d:onShowKeyboard()
end
local function sec(a)
    if a.connected then return end
    if olmaz(a) then
        goster("Bu ağa bağlanılamıyor", temiz(a.ssid), function(_, en, p_) return { p_.yazi("Kobo bu ağın güvenlik türünü desteklemiyor.", 18, nil, en), p_.bosluk(14) } end,
            function(p) return { { text = "Başka ağ seç", callback = kapatan(p, function() listele() end) } } end)
    elseif sifreli(a) and not a.password and not a.psk then sifre_sor(a)
    else baglan(a) end
end
local function ag_listesi(t)
    local BOY = 46
    local p = goster(is_ and "Hangi Wi-Fi'ye bağlanalım?" or "Başka ağa geç", #t > 0 and "Bağlanmak istediğin ağa dokun." or "Yakında ağ bulunamadı.", #t > 0 and function(p, en, p_)
        local bir = math.max(2, math.min(#t, 6, math.floor((Screen:getHeight() / p_.px(1) - 190) / BOY)))
        return { p_.liste{ width = en, say = #t, bir = bir, boy = BOY, satir = function(i, gen, son)
            local a = t[i]
            return p_.satir{ text = temiz(a.ssid), sag = a.connected and "Bağlı" or a.password and "Kayıtlı" or not sifreli(a) and not olmaz(a) and "Şifresiz" or nil, width = gen, height = p_.px(BOY), son = son,
                callback = function() if not a.connected then p.sirada = true; p:kapat(); UIManager:scheduleIn(0.1, function() sec(a) end) end end }
        end }, p_.bosluk(10) }
    end or nil, function(p) return { { text = "Kapat", callback = kapatan(p) }, { text = "Yeniden ara", callback = kapatan(p, function() listele() end) } } end)
    p.donunce = function() if acik == p then ag_listesi(t) end end
end
listele = function()
    ise_basla(function()
        local ok, acikmi = pcall(function() return ag():isWifiOn() end)
        if ok and not acikmi then
            ilerleme("Wi-Fi açılıyor", "Biraz sürebilir.", durdur)
            wifi_ac()
        end
        ilerleme("Yakındaki ağlar aranıyor", "Birkaç saniye sürer.", durdur)
        local l = sessiz(function() return ag():getNetworkList() end)
        if l and #l == 0 then l = sessiz(function() return ag():getNetworkList() end) end
        if job.gizli then return end -- bu arada pencereyi kapattı
        ag_listesi(ayikla(l))
        bosalt()
    end)
end
-- İnternet isteyen işler için: bağlıysa hemen, tanıdık ağ varsa bağlanıp, yoksa ağ listesinden seçtirip "bitince"yi çalıştırır
-- arkada: Wi-Fi düğmesi; pencere kapatılsa da sürer, tanıdık ağ yoksa Wi-Fi sessizce kapanır
local function bagla(bitince, iptal, arkada, liste)
    local N = ag()
    local ok, bagli = pcall(function() return N:isWifiOn() and N:isConnected() end)
    if ok and bagli and not arkada then
        local b = bagli_ag()
        if not (b and N.hasLeaseForCurrentNetwork and not N:hasLeaseForCurrentNetwork()) then return bitince() end
    end
    local bu = { bitince = bitince, iptal = iptal, arkada = arkada }
    ise_basla(function()
        is_ = bu
        ilerleme("Wi-Fi'ye bağlanıyor", arkada and "Beklemene gerek yok, arkada sürer." or "Biraz sürebilir.", not arkada and durdur or nil)
        coroutine.yield(0.1)
        local b = ok and bagli and bagli_ag()
        if b then -- Kobo kendiliğinden başka ağa geçmiş: adresi yenile
            sessiz(function() N:releaseIP(); N:obtainIP() end)
            N.lease_ssid = b.ssid
        else wifi_ac() end
        local ad = suanki()
        if ad and not liste then
            is_ = nil
            if acik then acik.sirada = true end
            local gizli = job.gizli
            kapat()
            if arkada and not gizli then
                local p = goster("Bağlandı", temiz(ad))
                UIManager:scheduleIn(3, function() if acik == p then kapat() end end)
            end
            if bitince then UIManager:scheduleIn(0.3, bitince) end
            return
        end
        if job.gizli then -- bağlanacak ağ yok, pencere de kapatılmış: araya girme
            is_ = nil
            if not ad then sessiz(function() N:disableWifi(nil, true) end) end
            return
        end
        is_ = not ad and bu or nil
        if is_ then is_.arkada = nil; is_.iptal = iptal or function() N:disableWifi(nil, true) end end
        job.gizli = nil
        ilerleme("Yakındaki ağlar aranıyor", "Birkaç saniye sürer.", durdur)
        local l = sessiz(function() return N:getNetworkList() end)
        if job.gizli then return end
        ag_listesi(ayikla(l))
        bosalt()
    end)
end
-- Ayarlardaki ve İnternet penceresindeki Wi-Fi düğmesi de aynı yoldan açılır: ekran donmaz, İngilizce kutular çıkmaz
local var, N = pcall(ag)
if var and N and N.toggleWifiOn then
    function N:toggleWifiOn(bitince, uzun) -- luacheck: ignore self
        bagla(function() if bitince then pcall(bitince) end end, nil, true, uzun)
    end
end
-- Pencerelerimizdeki "Açık" düğmesi ToggleWifi olayını yollar; KOReader bu olayda toggleWifiOn'u çağırmadan ekranı 8 saniye bekleterek açıyordu
local lvar, L = pcall(require, "ui/network/networklistener")
if lvar and L and L.onToggleWifi and N and N.toggleWifiOn then
    local eski = L.onToggleWifi
    function L:onToggleWifi(...)
        if N:isWifiOn() then return eski(self, ...) end
        N:toggleWifiOn()
    end
    local eski_ac = L.onInfoWifiOn
    function L:onInfoWifiOn(...)
        if N:isOnline() then return eski_ac(self, ...) end
        N:toggleWifiOn()
    end
end
package.loaded["rm_ag_sec"] = { bagla = bagla, ac = function() is_ = nil; listele() end, suanki = suanki, ayikla = ayikla, baglan = baglan }

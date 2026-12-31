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
local function goster(bas, alt, icerik, dugmeler)
    local p_, once = P(), acik
    local en, p = p_.en(), p_.pencere{ name = "rm_ag_sec" }
    local l = { p_.baslik(bas, alt, en), p_.bosluk(12) }
    for _, w in ipairs(icerik and icerik(p, en, p_) or {}) do l[#l + 1] = w end
    if dugmeler then l[#l + 1] = p_.dugmeler(dugmeler(p), en) end
    p:kur(l)
    acik = p
    p.kapaninca = function() -- iş bitince bir temiz yenileme: arka arkaya açılan pencerelerin izi alttaki sayfada kalmasın
        if acik == p and not p.sirada then UIManager:setDirty("all", "flashui") end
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
local function sessiz(is, ...)
    local show, close = rawget(UIManager, "show"), rawget(UIManager, "close")
    UIManager.show, UIManager.close = function() end, function() end
    local t = table.pack(pcall(is, ...))
    UIManager.show, UIManager.close = show, close
    if not t[1] then logger.warn("ağ seçme:", t[2]); return nil end
    return table.unpack(t, 2, t.n)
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
    goster("Bağlanamadı", "Önceki ağına dönülüyor.")
    sessiz(function() ag():disableWifi() end)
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
local function baglan(a, sifre) -- sifre: yeni yazıldıysa
    local N, ad = ag(), a.ssid
    local onceki = N:getAllSavedNetworks():readSetting(ad)
    onceki = onceki and { ssid = ad, password = onceki.password, psk = onceki.psk, flags = onceki.flags }
    local eski
    goster("Bağlanıyor", temiz(ad))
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
    local say = 0
    local function bekle()
        say = say + 1
        local ok, bagli = pcall(function() return N:isWifiOn() and N:isConnected() end)
        if not (ok and bagli) then
            if say >= 20 then return geri_al("ip") end
            return UIManager:scheduleIn(0.5, bekle)
        end
        a.ssid = ad
        N:saveNetwork(a) -- bir dahaki sefere şifre sormadan bağlansın
        N:scheduleConnectivityCheck() -- saat, mail sırası ve Wi-Fi işareti haberdar olur
        if acik and not acik.kapandi then
            local p = goster("Bağlandı", temiz(ad))
            bosalt()
            UIManager:scheduleIn(3, function() if acik == p then kapat() end end)
        end
    end
    bekle()
end
sifre_sor = function(a)
    local d
    d = InputDialog:new{ title = temiz(a.ssid), input = "", input_hint = "Wi-Fi şifresi", input_type = "text", text_type = "password",
        buttons = { {
            { text = "Vazgeç", id = "close", callback = function() UIManager:close(d) end },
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
    local p = goster("Başka ağa geç", #t > 0 and "Bağlanmak istediğin ağa dokun." or "Yakında ağ bulunamadı.", #t > 0 and function(p, en, p_)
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
    local ok, acikmi = pcall(function() return ag():isWifiOn() end)
    if ok and not acikmi then return ag():toggleWifiOn(nil, true, true) end -- önce açılır, sonra KOReader'ın ağ listesi gelir (2-yazi-pencereleri.lua)
    goster("Yakındaki ağlar aranıyor", "Birkaç saniye sürer.")
    UIManager:nextTick(function()
        local l = sessiz(function() return ag():getNetworkList() end)
        if l and #l == 0 then l = sessiz(function() return ag():getNetworkList() end) end
        ag_listesi(ayikla(l))
        bosalt()
    end)
end
package.loaded["rm_ag_sec"] = { ac = listele, suanki = suanki, ayikla = ayikla, baglan = baglan }

-- "Mail at": nottan (2-cizdiklerim.lua) ve listelerden (2-listeler.lua) mail gönderir. İnternet yoksa mail sırada bekler, bağlanınca gider; Wi-Fi'yi kendiliğinden açmaz.
-- Gönderen, yalnız Kobo için açılmış ayrı bir Gmail'dir. Uygulama şifresi yalnız settings/rm_mail.lua'da durur: günlüğe, yedeğe, pakete girmez.
-- Sunucunun kimliği doğrulanmadan (sertifika ve adı) şifre gönderilmez. Kapatmak için bu dosyayı silin.
local Blitbuffer = require("ffi/blitbuffer")
local DataStorage = require("datastorage")
local Device = require("device")
local InputDialog = require("ui/widget/inputdialog")
local JSON = require("json")
local LuaSettings = require("luasettings")
local PluginShare = require("pluginshare")
local UIManager = require("ui/uimanager")
local ffiUtil = require("ffi/util")
local logger = require("logger")
local SIYAH = Blitbuffer.COLOR_BLACK
local SUNUCU = { ["gmail.com"] = "smtp.gmail.com", ["googlemail.com"] = "smtp.gmail.com" }
local KAPI, EN_UZUN = 465, 200000
local DURUM = (os.getenv("RM_TMP") or "/tmp") .. "/rm_mail.json"
local DENEME = os.getenv("RM_POSTA") -- yalnız Mac denemesi: "ad:kapı:sertifika dosyası"

-- 1) Metin ------------------------------------------------------------------------------------------------------------------
local function duz(s) return ((s or ""):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")) end
local function harfler(s) return s:gmatch("[%z\1-\127\194-\244][\128-\191]*") end
local function kisalt(s, n)
    local t = {}
    for c in harfler(s) do
        if #t == n then t[n] = "…"; break end
        t[#t + 1] = c
    end
    return table.concat(t)
end
local function adres_tamam(a) -- düzgün adres küçük harfle döner; boşluk, satır sonu, < > giremez
    a = (a or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local ad, alan = a:match("^([%w%.!#$%%&'%*%+/=%?%^_`{|}~%-]+)@([%w%-%.]+)$")
    if not ad or #a > 200 or not alan:match("^%w[%w%-%.]*%.%a%a+$") or a:find("..", 1, true) or ad:match("^%.") or ad:match("%.$") then return end
    return ad .. "@" .. alan:lower()
end
local function b64(s) return (require("mime").b64(s)) end
local function baslik(s) -- konu ve ad: Türkçe, Arapça harfler başlıkta bozulmasın (RFC 2047)
    s = duz(s)
    if not s:find("[^\32-\126]") and #s < 70 and not s:find("=?", 1, true) then return s end
    local t, p = {}, ""
    for c in harfler(s) do
        if #p + #c > 42 then t[#t + 1] = p; p = "" end
        p = p .. c
    end
    t[#t + 1] = p
    for i, x in ipairs(t) do t[i] = "=?UTF-8?B?" .. b64(x) .. "?=" end
    return table.concat(t, "\r\n ")
end
local GUN = { "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" }
local AY = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }
local function mektup(h, m)
    local z = os.date("!*t", m.an)
    local kim = h.ad and h.ad ~= "" and baslik(h.ad):gsub('^([^=].*)$', function(a) return '"' .. a:gsub('[\\"]', "") .. '"' end) .. " " or ""
    local t = { "From: " .. kim .. "<" .. h.adres .. ">", "To: <" .. m.kime .. ">" }
    if h.cevap and h.cevap ~= m.kime then t[#t + 1] = "Reply-To: <" .. h.cevap .. ">" end
    t[#t + 1] = "Subject: " .. baslik(m.konu)
    t[#t + 1] = string.format("Date: %s, %02d %s %d %02d:%02d:%02d +0000", GUN[z.wday], z.day, AY[z.month], z.year, z.hour, z.min, z.sec)
    t[#t + 1] = "Message-ID: <" .. m.id .. ".kobo@" .. h.adres:match("@(.+)$") .. ">"
    t[#t + 1] = "MIME-Version: 1.0"
    t[#t + 1] = "Content-Type: text/plain; charset=UTF-8"
    t[#t + 1] = "Content-Transfer-Encoding: base64"
    t[#t + 1] = ""
    t[#t + 1] = b64(m.govde:gsub("\r\n?", "\n"):gsub("\n", "\r\n") .. ""):gsub(("."):rep(76), "%0\r\n") .. ""
    return table.concat(t, "\r\n") .. "\r\n"
end

-- 2) Gönderme (çocuk süreçte; ekrana dokunmaz) -----------------------------------------------------------------------------------
local function ad_uyuyor(sertifika, ad) -- sertifika gerçekten bu sunucunun mu
    local ek = sertifika and sertifika:extensions()
    local l = ek and ek["2.5.29.17"] and ek["2.5.29.17"].dNSName or {}
    for _, x in ipairs(l) do
        x = x:lower()
        if x == ad or x:sub(1, 2) == "*." and ad:match("^[^%.]+(%..+)$") == x:sub(2) then return true end
    end
    return false
end
local function sunucu(h)
    if DENEME then
        local ad, kapi, ca = DENEME:match("^([^:]+):(%d+):(.+)$")
        return ad, tonumber(kapi), ca, "127.0.0.1"
    end
    local ad = SUNUCU[h.adres:match("@(.+)$")]
    return ad, KAPI, "data/ca-bundle.crt", ad
end
local function baglayici(ad, ca, yer) -- https.lua gibi ama sunucuyu doğrular: doğrulanmazsa bağlantı kesilir, şifre çıkmaz
    local socket, ssl = require("socket"), require("ssl")
    return function()
        local c = { sock = socket.tcp() }
        function c:settimeout() return 1 end
        function c:close() return self.sock:close() end
        function c:connect(_, kapi)
            local s = self.sock
            s:settimeout(30)
            local ok, e = s:connect(yer, kapi)
            if not ok then return nil, e end
            local w
            w, e = ssl.wrap(s, { mode = "client", protocol = "any", options = { "all", "no_sslv2", "no_sslv3", "no_tlsv1", "no_tlsv1_1" }, verify = "peer", cafile = ca })
            if not w then return nil, "sertifika: " .. tostring(e) end
            self.sock = w
            w:sni(ad)
            w:settimeout(30)
            ok, e = w:dohandshake()
            if not ok then return nil, (tostring(e):find("certificate") and "sertifika: " or "") .. tostring(e) end
            if not ad_uyuyor(w:getpeercertificate(), ad) then w:close(); return nil, "sertifika: ad" end
            for k, f in pairs(getmetatable(w).__index) do
                if type(f) == "function" and k ~= "settimeout" and k ~= "connect" then self[k] = function(b, ...) return f(b.sock, ...) end end
            end
            return 1
        end
        return c
    end
end
local function postala(h, m) -- "gitti" | "sifre" | "red" | "sonra" | "sertifika" | "ag"
    local smtp, socket, ltn12 = require("socket.smtp"), require("socket"), require("ltn12")
    local ad, kapi, ca, yer = sunucu(h)
    if not ad then return "sifre" end
    local asama, kabul = "ag", false
    local iyi, ok, e = pcall(socket.protect(function()
        local s = smtp.open(ad, kapi, baglayici(ad, ca, yer))
        local ek = s:greet("[127.0.0.1]")
        asama = "giris"
        s:auth(h.adres, h.sifre, ek)
        asama = "alici"
        s:send{ from = "<" .. h.adres .. ">", rcpt = "<" .. m.kime .. ">", source = ltn12.source.string(mektup(h, m)) }
        kabul = true
        s:quit()
        s:close()
        return 1
    end))
    if kabul then return "gitti" end
    e = tostring(iyi and not ok and e or ok or "")
    local kod = e:match("^(%d%d%d)")
    if e:find("^sertifika") then return "sertifika", e:sub(1, 60) end
    if asama == "giris" and kod and kod:match("^5") then return "sifre", kod end
    if asama == "alici" and kod and kod:match("^5") and not e:match("^%d+[ %-]5%.4%.5") then return "red", kod end -- 5.4.5: günlük sınır, adresin suçu değil
    if kod then return "sonra", kod end
    return "ag", asama
end
local function yaz(yol, s)
    local f = io.open(yol .. ".y", "wb")
    if not f then return end
    local ok = f:write(s); f:close()
    return ok and os.rename(yol .. ".y", yol)
end
local function cocuk(h, l)
    local d = { gitti = {}, red = {} }
    for _, m in ipairs(l) do
        local r, neden = postala(h, m)
        if r == "gitti" then d.gitti[#d.gitti + 1] = m.id
        elseif r == "red" then d.red[#d.red + 1] = m.id
        else d.hata, d.neden = r, neden end
        yaz(DURUM, JSON.encode(d)) -- her mailden sonra: yarıda kesilirse giden bir daha gönderilmesin
        if d.hata then return end
    end
    d.bitti = true
    yaz(DURUM, JSON.encode(d))
end

-- 3) Kayıtlar ----------------------------------------------------------------------------------------------------------------
local kayit
local function K()
    if not kayit then
        local yol = DataStorage:getSettingsDir()
        kayit = { hesap = LuaSettings:open(yol .. "/rm_mail.lua"), sira = LuaSettings:open(yol .. "/rm_mail_sira.lua") }
    end
    return kayit
end
local function hesap() return K().hesap:readSetting("hesap") or {} end
local function eskiyi_sil(ad) os.remove(DataStorage:getSettingsDir() .. "/" .. ad .. ".old") end -- KOReader'ın bıraktığı eski kopyada önceki şifre kalmasın
local function hesap_yaz(h) K().hesap:saveSetting("hesap", h):flush(); eskiyi_sil("rm_mail.lua") end
local function kisiler() return K().hesap:readSetting("kisiler") or {} end
local function kisiler_yaz(l) K().hesap:saveSetting("kisiler", l):flush(); eskiyi_sil("rm_mail.lua") end
local function sira() return K().sira:readSetting("sira") or {} end
local function sira_yaz(l) K().sira:saveSetting("sira", l):flush(); eskiyi_sil("rm_mail_sira.lua") end
local function hazir(h) return h.adres and h.sifre and h.cevap and true or false end
local function durumu_isle() -- giden ve geri çevrilenler sıradan çıkar
    local f = io.open(DURUM, "rb")
    if not f then return { red = {}, gitti = {} } end
    local s = f:read("*a"); f:close()
    os.remove(DURUM)
    local ok, d = pcall(JSON.decode, s)
    if not ok or type(d) ~= "table" then return { red = {}, gitti = {} } end
    local cikan, kalan = {}, {}
    for _, i in ipairs(d.gitti or {}) do cikan[i] = "gitti" end
    for _, i in ipairs(d.red or {}) do cikan[i] = "red" end
    d.gitti, d.red = {}, {}
    for _, m in ipairs(sira()) do
        if cikan[m.id] then table.insert(d[cikan[m.id]], m) else kalan[#kalan + 1] = m end
    end
    if next(cikan) then sira_yaz(kalan) end
    return d
end

-- 4) Pencereler --------------------------------------------------------------------------------------------------------------
local HATA = {
    wifi = { "Wi-Fi'ye bağlanamadı", "Mail sırada bekliyor.", "İnternete bağlanınca kendiliğinden gidecek." },
    ag = { "İnternete ulaşılamadı", "Mail sırada bekliyor.", "İnternete bağlanınca kendiliğinden gidecek." },
    sonra = { "Gmail şu an kabul etmedi", "Mail sırada bekliyor.", "Bir sonraki bağlantıda yeniden denenecek." },
    sertifika = { "Güvenli bağlantı kurulamadı", "Şifren gönderilmedi, mail sırada bekliyor.", "Kobo'nun saati ve tarihi doğru mu, bir bak." },
}
local function P() return package.loaded["rm_pencere"] end
local function ag() return require("ui/network/manager") end
local function bagli() local ok, r = pcall(function() return ag():isWifiOn() and ag():isConnected() end); return ok and r end
local function guvenle(f, ...)
    local ok, hata = pcall(f, ...)
    if not ok then logger.warn("mail:", hata) end
end
-- Zarf posta kutusuna gider: mail gerçekten giderken kutunun önünde bekler, gidince içine girer ve bayrak kalkar.
local BEKLE, SON = 5, 8 -- 1..5 yol, 5-6 kutunun önünde kıpırdar, 7 yarısı içeride, 8 içeride ve bayrak kalkmış (çizimler: rm.posta-1..8.svg)
local function yolculuk(en, adim)
    local g = math.min(en, P().px(430)) -- yan ekranda yol çok uzamasın
    local h = math.floor(g * 116 / 430)
    local w = require("ui/widget/widget"):new{ adim = adim or 1 }
    local Icon, simge = require("ui/widget/iconwidget"), {}
    w.dimen = require("ui/geometry"):new{ x = 0, y = 0, w = en, h = h }
    function w:getSize() return self.dimen end
    function w:paintTo(bb, x, y)
        self.dimen.x, self.dimen.y = x, y
        local a = self.adim
        simge[a] = simge[a] or Icon:new{ icon = "rm.posta-" .. a, width = g, height = h, alpha = true }
        simge[a]:paintTo(bb, x + math.floor((en - g) / 2), y)
    end
    function w:free() for a, s in pairs(simge) do s:free(); simge[a] = nil end end
    return w
end
local function kutu(bas, satirlar, dugmeler, resim)
    local p_ = P()
    local en, p = p_.en(), p_.pencere{ name = "rm_mail" }
    local l = { p_.baslik(bas, nil, en), p_.bosluk(8) }
    if resim then
        local ok, w = pcall(yolculuk, en, resim)
        if ok then p.yol = w; l[#l + 1] = p_.bosluk(6); l[#l + 1] = w; l[#l + 1] = p_.bosluk(12) else logger.warn("mail, zarf:", w) end
    end
    for _, t in ipairs(satirlar) do l[#l + 1] = p_.yazi(t, 18, SIYAH, en); l[#l + 1] = p_.bosluk(5) end
    l[#l + 1] = p_.bosluk(8)
    local d = {}
    for i, x in ipairs(dugmeler or { { "Tamam" } }) do
        d[i] = { text = x[1], tur = x.dolu and "dolu" or nil, callback = function() p:kapat(); if x[2] then guvenle(x[2]) end end }
    end
    l[#l + 1] = p_.dugmeler(d, en)
    p:kur(l):ac()
    return p
end
local function sor(bas, ilk, ipucu, dugme, bitince, aciklama, vazgec) -- bitince true dönerse kapanır, yazı dönerse uyarı olur
    local d
    d = InputDialog:new{ title = bas, input = ilk or "", input_hint = ipucu or "", description = aciklama,
        width = math.floor(Device.screen:getWidth() * 0.94),
        buttons = { {
            { text = "Vazgeç", id = "close", callback = function() UIManager:close(d); if vazgec then UIManager:nextTick(function() guvenle(vazgec) end) end end },
            { text = dugme, is_enter_default = true, callback = function()
                local t = d:getInputText()
                guvenle(function()
                    local r = bitince(t)
                    if r == true then UIManager:close(d)
                    elseif r then UIManager:show(require("ui/widget/infomessage"):new{ text = r }) end
                end)
            end },
        } } }
    UIManager:show(d)
    d:onShowKeyboard()
end

-- 5) Sıradakileri gönderme ------------------------------------------------------------------------------------------------------
local is -- { p = pencere, pid, wifi = biz açtık, sessiz }
local bekle, ayarlar
local function kipirda() -- yalnız resmin yeri yenilenir
    local p = is and is.p
    if not p or p.kapandi or not p.yol then return end
    local a = p.yol.adim
    if is.son then p.yol.adim = math.min(SON, math.max(7, a + 1)) else p.yol.adim = a < BEKLE and a + 1 or a == BEKLE and 6 or BEKLE end
    UIManager:setDirty(p, "ui", p.yol.dimen)
    if p.yol.adim < SON then UIManager:scheduleIn(is.son and 0.6 or a < BEKLE and 0.5 or 0.9, kipirda) end
end
local function birak()
    local i = is
    is = nil
    if not i then return end
    UIManager:unschedule(bekle)
    UIManager:unschedule(kipirda)
    if i.pid then
        ffiUtil.terminateSubProcess(i.pid)
        ffiUtil.isSubProcessDone(i.pid, true)
    end
    PluginShare.pause_auto_suspend = i.uyku
    if i.p then i.p:kapat() end
    if i.wifi then
        local ok, hata = pcall(function() ag():disableWifi(nil, true) end)
        if not ok then logger.warn("mail, Wi-Fi kapanmadı:", hata) end
    end
    return i
end
local basla
local function sonuc(hata)
    if not is then return end
    local d = is.son or durumu_isle()
    if not is.son then for _, k in ipairs({ "gitti", "red" }) do -- bu sırada eklenen mail varsa o da gitsin, sonuç hepsi için bir kez çıkar
        is[k] = is[k] or {}
        for _, m in ipairs(d[k]) do table.insert(is[k], m) end
        d[k] = is[k]
    end end
    if not hata and d.bitti and #sira() > 0 and bagli() then
        if is.son then -- zarf kutuya girerken yeni mail geldi: yol baştan
            is.son = nil
            if is.p and is.p.yol then is.p.yol.adim = 1; UIManager:unschedule(kipirda); UIManager:scheduleIn(0.5, kipirda) end
        end
        basla(); return is and is.pid and UIManager:scheduleIn(1, bekle) end
    if not hata and not d.hata and d.bitti and #d.red == 0 and #d.gitti > 0 and is.p and is.p.yol and not is.p.kapandi and not is.son then
        is.son = d -- mail gitti: zarf kutuya girsin, bayrak kalksın, sonra sonuç yazılsın
        UIManager:unschedule(kipirda)
        kipirda()
        return UIManager:scheduleIn(1.3, bekle)
    end
    local i = birak()
    hata = hata or d.hata or not d.bitti and #d.red == 0 and "ag" or nil
    if hata then logger.warn("mail:", hata, d.neden) end
    if hata == "sifre" then
        local h = hesap(); h.bozuk = true; hesap_yaz(h)
        return kutu("Gmail şifreyi kabul etmedi", { "Mail sırada bekliyor.", "Adresi ve uygulama şifresini bir daha kontrol et." },
            { { "Kapat" }, { "Mail ayarları", function() ayarlar() end, dolu = true } })
    end
    if #d.red > 0 then
        local m = d.red[1]
        return kutu("Bu adrese gönderilemedi", { m.kime, "Adreste yazım hatası olabilir." .. (#d.red > 1 and " " .. #d.red .. " mail gitmedi." or "") })
    end
    if i.sessiz or i.p and i.p.elle then return end -- pencereyi kapattıysa ya da kendiliğinden gittiyse araya girme
    if hata then
        local h = HATA[hata] or HATA.ag
        return kutu(h[1], { h[2], h[3] }, { { "Tamam" }, { "Yeniden dene", function() package.loaded["rm_mail"].gonder() end, dolu = true } })
    end
    local n, m = #d.gitti, d.gitti[#d.gitti]
    if not m then return end
    if n > 1 then return kutu(n .. " mail gönderildi", { "Sırada bekleyen kalmadı." }, nil, SON) end
    local kendim = m.kime == hesap().cevap
    kutu("Mail gönderildi", { kendim and "Kendi mail adresine gitti." or kisalt("Alan: " .. m.kim, 44), kendim and "Gelen kutunda yoksa Spam'a da bak." or "Cevap yazarsa kendi mail adresine gelir." }, nil, SON)
end
basla = function()
    os.remove(DURUM)
    local h, l = hesap(), sira()
    is.pid = ffiUtil.runInSubProcess(function()
        pcall(function() -- ağ değişince eski ağın ad çözücüsü bellekte kalıyor (eski glibc): yeni ağınki okunsun
            local C = require("ffi")
            pcall(C.cdef, "int __res_init(void);")
            C.C.__res_init()
        end)
        pcall(cocuk, h, l)
    end) or nil
    if not is.pid then return sonuc("ag") end
end
bekle = function()
    if not is then return end
    if is.p and is.p.kapandi and not is.p.donuyor then is.p.elle = true end -- kapatınca iş sürer, yalnız sonucu göstermez
    if is.son then return sonuc() end
    if not is.pid then
        is.say = (is.say or 0) + 1
        is.tamam = bagli() and (is.tamam or 0) + 1 or 0
        if is.tamam >= 3 then basla() elseif is.say > 75 then return sonuc("wifi") end
        return is and UIManager:scheduleIn(1, bekle)
    end
    if not ffiUtil.isSubProcessDone(is.pid) then return UIManager:scheduleIn(1, bekle) end
    is.pid = nil
    sonuc()
end
local giderken
giderken = function(adim)
    local p = kutu("Mail gönderiliyor", { "Birkaç saniye sürer.", "Bu pencereyi kapatırsan arkada devam eder." }, { { "Kapat" } }, adim)
    is.p = p
    p.donunce = function() if is and is.p == p and not is.son then giderken(p.yol and p.yol.adim or 1) end end -- ekran dönerse yeni yönde sürsün
    UIManager:unschedule(kipirda)
    UIManager:scheduleIn(0.5, kipirda)
end
local function gonder(sessiz, biz_actik)
    if is or #sira() == 0 or not hazir(hesap()) then return end
    durumu_isle() -- yarıda kalmış önceki işten
    if #sira() == 0 then return end
    local acik = bagli()
    if sessiz and not acik then return end
    local W = package.loaded["rm_ag_sec"]
    if not acik and W and W.bagla and biz_actik == nil then -- tanımadığı evde ağ listesi gelir; seçilince mail buradan sürer
        local ok, a = pcall(function() return ag():isWifiOn() end)
        local biz = not (ok and a)
        return W.bagla(function() package.loaded["rm_mail"].gonder(nil, biz) end, function() if biz then pcall(function() ag():disableWifi(nil, true) end) end end)
    end
    is = { sessiz = sessiz, uyku = PluginShare.pause_auto_suspend }
    PluginShare.pause_auto_suspend = true
    if not sessiz then
        giderken(1)
        UIManager:forceRePaint()
    end
    UIManager:scheduleIn(1, bekle)
    if acik then is.wifi = biz_actik or nil; return basla() end
    local ok, a = pcall(function() return ag():isWifiOn() end)
    is.wifi = not (ok and a)
    UIManager:nextTick(function()
        if not is then return end
        local iyi, r = pcall(function() return ag():turnOnWifiAndWaitForConnection(function() if is and not is.pid and not is.son then basla() end end) end)
        if not iyi then logger.warn("mail, Wi-Fi:", r) end
        if is and not is.pid and not is.son and (not iyi or r == false) then sonuc("wifi") end
    end)
end
local function sirala(o, kime, kim)
    local l = sira()
    l[#l + 1] = { id = string.format("%d.%06d", os.time(), math.random(0, 999999)), an = os.time(), kime = kime, kim = kim, konu = o.konu, govde = o.govde }
    sira_yaz(l)
end
local function yolla(o, kime, kim)
    sirala(o, kime, kim)
    if is then return kutu("Mail sıraya kondu", { "Önceki mail gidiyor, bu da ardından gidecek." }) end
    if bagli() then return gonder() end
    kutu("Mail sırada bekliyor", { "Wi-Fi şu an kapalı, mail saklandı.", "İnternete bağlanınca kendiliğinden gidecek." },
        { { "Tamam" }, { "Wi-Fi'yi aç", function() gonder() end, dolu = true } })
end

-- 6) Mail ayarları ve kişiler ------------------------------------------------------------------------------------------------------
local function kisiler_penceresi(geri)
    local p_, l = P(), kisiler()
    if #l == 0 then return geri() end
    local en, p = p_.en(), p_.pencere{ name = "rm_mail" }
    p:kur({ p_.baslik("Kişiler", "Silmek istediğine dokun.", en, function() p:kapat(); geri() end), p_.bosluk(8),
        p_.liste{ width = en, say = #l, bir = 6, boy = 48, satir = function(i, gen, son)
            return p_.satir{ text = kisalt(l[i][1], 20), sag = kisalt(l[i][2], 34), width = gen, height = p_.px(48), son = son, callback = function()
                p:kapat()
                kutu(l[i][1] .. " silinsin mi?", { kisalt(l[i][2], 44) }, { { "Vazgeç", function() kisiler_penceresi(geri) end }, { "Sil", function()
                    table.remove(l, i); kisiler_yaz(l); kisiler_penceresi(geri)
                end, dolu = true } })
            end }
        end } }):ac()
end
local function cik(geri) -- hesaptan çıkma: adres, şifre, ad ve bekleyen mailler silinir; kişiler ayrıca sorulur
    local n = #sira()
    kutu("Hesaptan çıkılsın mı?", { "Adresin ve şifren bu Kobo'dan silinir.", n > 0 and "Sırada bekleyen " .. n .. " mail de silinir, gitmez." or "Notların ve listelerin olduğu gibi kalır." },
        { { "Vazgeç", geri }, { "Hesaptan çık", function()
            birak()
            os.remove(DURUM)
            hesap_yaz({}); sira_yaz({})
            local k = #kisiler()
            if k == 0 then return kutu("Hesaptan çıkıldı", { "Yeniden mail atmak istersen hesabını yazman yeterli." }) end
            kutu("Hesaptan çıkıldı", { "Kayıtlı " .. k .. " kişi de silinsin mi?", "Kalırsa yeni hesabında da çıkar." },
                { { "Kişileri sil", function() kisiler_yaz({}); kutu("Kişiler silindi", { "Bu Kobo'da kayıtlı mail adresi kalmadı." }) end }, { "Kalsın", dolu = true } })
        end, dolu = true } })
end
-- Uygulama şifresi telefondan alınır: kare kod Google'ın sayfasını açar. Koda yalnız sayfanın adresi yazılır, kimsenin adı ya da maili değil
local SAYFA = { sifre = "https://myaccount.google.com/apppasswords", iki = "https://myaccount.google.com/signinoptions/two-step-verification" }
local function kodlu(ne, adres, geri, yaz)
    local Kod = package.loaded["rm_kare_kod"] -- 2-kablosuz.lua
    if not Kod then return yaz() end
    local p_ = P()
    local en, p = p_.en(), p_.pencere{ name = "rm_mail" }
    local boy = math.min(p_.px(190), math.floor(Device.screen:getHeight() * 0.3))
    local iki = ne == "iki"
    local l = { p_.baslik(iki and "İki adımlı doğrulama" or "Uygulama şifresi", iki and "Şifre sayfası ancak bu açıksa açılır." or nil, en, function() p:kapat(); guvenle(iki and function() kodlu("sifre", adres, geri, yaz) end or geri) end), p_.bosluk(12),
        Kod:new{ text = SAYFA[ne], width = en, boy = boy }, p_.bosluk(12) }
    for _, t in ipairs(iki and { "1. Telefonunun kamerasını koda tut.", "2. Açılan sayfada iki adımlı doğrulamayı aç.", "3. Bitince geri dön, şifreni al." }
        or { "1. Telefonunun kamerasını koda tut.", adres and "2. Sağ üstte şu hesap mı, bak: " .. adres or "2. Kobo için açtığın Gmail hesabıyla gir.", "3. Kobo yazıp Oluştur'a dokun, 16 harf çıkar." }) do
        l[#l + 1] = p_.yazi(t, 17, SIYAH, en); l[#l + 1] = p_.bosluk(6)
    end
    if not iki then
        l[#l + 1] = p_.satir{ text = "Sayfa açılmıyor mu?", width = en, height = p_.px(44), son = true, callback = function() p:kapat(); guvenle(function() kodlu("iki", adres, geri, yaz) end) end }
    end
    l[#l + 1] = p_.bosluk(6)
    l[#l + 1] = p_.dugmeler({ { text = iki and "Şifre koduna dön" or "16 harfi yaz", tur = "dolu", callback = function() p:kapat(); guvenle(iki and function() kodlu("sifre", adres, geri, yaz) end or yaz) end } }, en)
    p:kur(l):ac()
end
ayarlar = function(devam) -- devam: ilk kurulum bitince açılacak "Kime gönderelim?"
    local p_, h = P(), hesap()
    local en, p = p_.en(), p_.pencere{ name = "rm_mail" }
    local function yeniden() ayarlar(devam) end
    local function satir(ad, deger, f, son)
        return p_.satir{ text = ad, sag = deger and kisalt(deger, 32) or "Yaz", width = en, height = p_.px(48), son = son, callback = function() p:kapat(); f() end }
    end
    local function alan(bas, ilk, ipucu, aciklama, f)
        return function()
            sor(bas, ilk, ipucu, "Kaydet", function(t)
                local r = f(t)
                if r ~= true then return r end
                h.bozuk = nil
                hesap_yaz(h)
                UIManager:nextTick(function() guvenle(yeniden) end)
                return true
            end, aciklama, yeniden)
        end
    end
    local n, dolu = #kisiler(), h.adres or h.sifre or h.cevap
    local l = { p_.baslik("Mail ayarları", h.bozuk and "Gmail şifreyi kabul etmedi. Adresi ve şifreyi kontrol et." or not hazir(h) and "Bir kez yazman yeterli." or nil, en), p_.bosluk(8),
        satir("Kobo'nun Gmail'i", h.adres, alan("Kobo'nun Gmail'i", h.adres, "ornek" .. "@" .. "gmail.com", "Asıl mailini değil, yalnız Kobo için açtığın Gmail'i yaz.", function(t)
            local a = adres_tamam(t)
            if not a then return "Bu adreste bir eksik var, bir daha bak." end
            if not SUNUCU[a:match("@(.+)$")] then return "Şimdilik yalnız Gmail adresiyle gönderilebiliyor." end
            h.adres = a
            return true
        end)),
        satir("Uygulama şifresi", h.sifre and "Kayıtlı", function() kodlu("sifre", h.adres, yeniden, alan("Uygulama şifresi", "", "16 harf", "Google'ın verdiği 16 harfli uygulama şifresini yaz. Gmail şifreni yazma.", function(t)
            t = t:gsub("%s", ""):lower()
            if not t:match("^%l+$") or #t ~= 16 then return "Uygulama şifresi 16 harftir, içinde rakam yoktur." end
            h.sifre = t
            return true
        end)) end),
        satir("Kendi mail adresin", h.cevap, alan("Kendi mail adresin", h.cevap, "", "Kendine attığın mailler ve cevaplar bu adrese gelir.", function(t)
            local a = adres_tamam(t)
            if not a then return "Bu adreste bir eksik var, bir daha bak." end
            h.cevap = a
            return true
        end)),
        satir("Adın", h.ad, alan("Adın", h.ad, "", "Maili alan bu adı görür. Boş da bırakabilirsin.", function(t)
            t = kisalt(duz(t), 60)
            h.ad = t ~= "" and t or nil
            return true
        end), n == 0 and not dolu) }
    if n > 0 then l[#l + 1] = satir("Kişiler", tostring(n), function() kisiler_penceresi(yeniden) end, not dolu) end
    if dolu then l[#l + 1] = p_.satir{ text = "Hesaptan çık", width = en, height = p_.px(48), son = true, callback = function() p:kapat(); cik(yeniden) end } end
    if hazir(h) then
        l[#l + 1] = p_.bosluk(12)
        local d = { { text = "Kendime dene", callback = function()
            p:kapat()
            sirala({ konu = "Kobo'dan ilk mail", govde = "Merhaba! Bu maili Kobo'n gönderdi. Artık notlarını ve listelerini mail atabilirsin." }, h.cevap, "Kendime")
            gonder()
        end } }
        if devam then d[2] = { text = "Devam", tur = "dolu", callback = function() p:kapat(); devam() end } end
        l[#l + 1] = p_.dugmeler(d, en)
    end
    p:kur(l):ac()
end

-- 7) Kime gönderelim? ---------------------------------------------------------------------------------------------------------------
local function kime(o)
    local p_, h = P(), hesap()
    if not hazir(h) or h.bozuk then return ayarlar(function() kime(o) end) end
    local en, p, l, bekleyen = p_.en(), p_.pencere{ name = "rm_mail" }, kisiler(), #sira()
    local function onayla(ad, adres) -- yanlış kişiye gitmesin: mail geri alınamaz
        kutu("Mail gönderilsin mi?", { "Kime: " .. kisalt(ad, 38), kisalt(adres, 44), "Konu: " .. kisalt(o.konu, 38) }, { { "Vazgeç", function() kime(o) end }, { "Gönder", function() yolla(o, adres, ad) end, dolu = true } })
    end
    local function yeni()
        sor("Yeni adres", "", "", "İleri", function(t)
            local a = adres_tamam(t)
            if not a then return "Bu adreste bir eksik var, bir daha bak." end
            UIManager:nextTick(function() sor("Adı ne olsun?", "", "Örnek: Ayşe", "Kaydet", function(ad)
                ad = kisalt(duz(ad), 40)
                if ad == "" then ad = a:match("^[^@]+") end
                local var
                for _, x in ipairs(l) do if x[2] == a then x[1] = ad; var = true end end
                if not var then l[#l + 1] = { ad, a } end
                kisiler_yaz(l)
                UIManager:nextTick(function() guvenle(onayla, ad, a) end)
                return true
            end, a) end)
            return true
        end)
    end
    local t = { { "Kendime", nil, function() yolla(o, h.cevap, "Kendime") end } }
    for _, x in ipairs(l) do t[#t + 1] = { x[1], x[2], function() onayla(x[1], x[2]) end } end
    t[#t + 1] = { "Yeni adres yaz", nil, yeni }
    if bekleyen > 0 then t[#t + 1] = { "Sırada bekleyen", bekleyen .. " mail", function()
        kutu(bekleyen .. " mail sırada bekliyor", { "İnternete bağlanınca kendiliğinden gider." }, { { "Hepsini sil", function() sira_yaz({}); kime(o) end }, { "Şimdi gönder", function() gonder() end, dolu = true } })
    end } end
    t[#t + 1] = { "Mail ayarları", nil, function() ayarlar(function() kime(o) end) end }
    p:kur({ p_.baslik("Kime gönderelim?", kisalt(o.konu, 50), en), p_.bosluk(8),
        p_.liste{ width = en, say = #t, bir = Device.screen:getWidth() > Device.screen:getHeight() and 5 or 9, boy = 48, satir = function(i, gen, son)
            return p_.satir{ text = kisalt(t[i][1], 22), sag = t[i][2] and kisalt(t[i][2], 34), width = gen, height = p_.px(48), son = son, callback = function() p:kapat(); guvenle(t[i][3]) end }
        end } }):ac()
end
package.loaded["rm_mail"] = {
    at = function(o) -- { konu, govde }
        if #o.govde > EN_UZUN then return kutu("Bu yazı mail için çok uzun", { "Bölüp göndermeyi deneyebilirsin." }) end
        guvenle(kime, o)
    end,
    gonder = gonder, ayarlar = ayarlar, mektup = mektup, adres_tamam = adres_tamam, ad_uyuyor = ad_uyuyor, sira = sira,
}

-- 8) İnternete bağlanınca sıradakiler gitsin -------------------------------------------------------------------------------------------
local duyur = UIManager.broadcastEvent
function UIManager:broadcastEvent(e, ...)
    if e and e.handler == "onNetworkConnected" then
        UIManager:scheduleIn(5, function()
            local h = hesap()
            if not is and hazir(h) and not h.bozuk then guvenle(gonder, true) end
        end)
    end
    return duyur(self, e, ...)
end
local quit = UIManager.quit
function UIManager:quit(...)
    if is then birak(); pcall(durumu_isle) end
    return quit(self, ...)
end
local uyu = Device._beforeSuspend
function Device:_beforeSuspend(...)
    if is then birak(); pcall(durumu_isle) end
    return uyu(self, ...)
end

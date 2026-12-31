-- Okuma takvimi: gün, hafta, ay ve yıl; ne kadar, hangi kitabı okuduğun. Listelerim'de kart; aydaki güne dokununca o gün, yıldaki aya dokununca o ay açılır.
-- Süreler KOReader'ın kendi okuma kaydından okunur, buradan hiçbir şey yazılmaz. Kapatmak için bu dosyayı silin.
local Blitbuffer = require("ffi/blitbuffer")
local UIManager = require("ui/uimanager")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local function px(n) return require("device").screen:scaleBySize(n) end
local SIYAH = Blitbuffer.COLOR_BLACK
local KOYU = Blitbuffer.COLOR_GRAY_4 or SIYAH
local SOLUK = Blitbuffer.COLOR_GRAY_7 or SIYAH
local CIZGI = Blitbuffer.COLOR_GRAY or SIYAH
local ZEMIN, BEYAZ = Blitbuffer.COLOR_GRAY_E or CIZGI, Blitbuffer.COLOR_WHITE
local AY = { "Ocak", "Şubat", "Mart", "Nisan", "Mayıs", "Haziran", "Temmuz", "Ağustos", "Eylül", "Ekim", "Kasım", "Aralık" }
local GUN = { "Pazartesi", "Salı", "Çarşamba", "Perşembe", "Cuma", "Cumartesi", "Pazar" }
local KISA = { "Pzt", "Sal", "Çar", "Per", "Cum", "Cmt", "Paz" }
local AZ = 60 -- bundan kısa bakılan kitap (saniye) adıyla yazılmaz

local function kayit() return require("datastorage"):getSettingsDir() .. "/statistics.sqlite3" end
local function var() return lfs.attributes(kayit(), "mode") == "file" end
local function sorgula(sql, ...)
    local db = require("lua-ljsqlite3/init").open(kayit(), "ro")
    local deger = { ... }
    local ok, t = pcall(function()
        local st, t = db:prepare(sql), {}
        if #deger > 0 then st:bind(unpack(deger)) end
        local sutun, r = st:_ncol(), st:step()
        while r do
            local s = {}
            for i = 1, sutun do s[i] = type(r[i]) == "cdata" and tonumber(r[i]) or r[i] end
            t[#t + 1] = s
            r = st:step()
        end
        st:close()
        return t
    end)
    db:close()
    if not ok then error(t) end
    return t
end

local function an(yil, ay, gun) return os.time{ year = yil, month = ay, day = gun, hour = 0 } end
local function haftanin(yil, ay, gun) return (os.date("*t", os.time{ year = yil, month = ay, day = gun, hour = 12 }).wday + 5) % 7 + 1 end -- 1: pazartesi
local function gunler(a, b) -- "2026-12-25" -> { sn = toplam, { ad, yazar, sn }… }; çok okunan önde
    local t = {}
    for _, r in ipairs(sorgula([[SELECT strftime('%Y-%m-%d', p.start_time, 'unixepoch', 'localtime') g, b.title, max(b.authors), sum(p.duration) s
        FROM page_stat_data p JOIN book b ON b.id = p.id_book WHERE p.start_time >= ? AND p.start_time < ? GROUP BY g, b.title ORDER BY g, s DESC;]], a, b)) do
        local g = t[r[1]] or { sn = 0 }
        t[r[1]] = g
        local sn = tonumber(r[4]) or 0
        g.sn = g.sn + sn
        g[#g + 1] = { ad = r[2] and r[2] ~= "" and r[2] or "Adsız kitap", yazar = r[3], sn = sn }
    end
    return t
end
local function anahtar(yil, ay, gun) return string.format("%04d-%02d-%02d", yil, ay, gun) end
local function sure(sn, uzun)
    if sn <= 0 then return uzun and "okuma yok" or "" end
    local dk = math.max(1, math.floor(sn / 60 + 0.5))
    local s, d = math.floor(dk / 60), dk % 60
    local sa, da = uzun and " saat" or " sa", uzun and " dakika" or " dk"
    return (s > 0 and s .. sa or "") .. (s > 0 and d > 0 and " " or "") .. (d > 0 and d .. da or "")
end

local function kayma(a, n) local t = os.date("*t", a); return an(t.year, t.month, t.day + n) end
local function gun_adi(a) local t = os.date("*t", a); return anahtar(t.year, t.month, t.day) end
-- dönemin başı ve sonu (son gün hariç); y, a, g dönemin içinde bir gün
local function aralik(kip, y, a, g)
    if kip == "gun" then return an(y, a, g), an(y, a, g + 1) end
    if kip == "ay" then return an(y, a, 1), an(y, a + 1, 1) end
    if kip == "yil" then return an(y, 1, 1), an(y + 1, 1, 1) end
    local bas = g - haftanin(y, a, g) + 1
    return an(y, a, bas), an(y, a, bas + 7)
end
local function kitaplar(t) -- günlerin kitapları toplanır; çok okunan önde
    local yer, L = {}, {}
    for _, g in pairs(t) do
        for _, m in ipairs(g) do
            local x = yer[m.ad]
            if not x then x = { ad = m.ad, sn = 0 }; yer[m.ad] = x; L[#L + 1] = x end
            x.sn = x.sn + m.sn
        end
    end
    table.sort(L, function(p, q) if p.sn ~= q.sn then return p.sn > q.sn end return p.ad < q.ad end)
    return L
end
local function biten(a, b) -- biten kitap, altı çizilen cümle (2-notlar.lua)
    local n = package.loaded["rm_notlar"]
    if not n then return 0, 0 end
    local ok, x, y = pcall(n.donem, gun_adi(a), gun_adi(b))
    if ok then return x, y end
    logger.warn("takvim, biten:", x)
    return 0, 0
end
local function ozet(kip, y, m, g) -- { t, sn, okunan, bar = { { sn, ad, gun/ay } }, L, biten, cizilen, a, b }
    local a, b = aralik(kip, y, m, g)
    local o = { a = a, b = b, t = gunler(a, b), sn = 0, okunan = 0, bar = {} }
    for _, x in pairs(o.t) do o.sn = o.sn + x.sn; o.okunan = o.okunan + 1 end
    o.L = kitaplar(o.t)
    o.biten, o.cizilen = biten(a, b)
    if kip == "gun" then
        for i = 0, 23 do o.bar[i + 1] = { sn = 0, ad = i % 3 == 0 and tostring(i) or nil } end
        for _, r in ipairs(sorgula([[SELECT CAST(strftime('%H', start_time, 'unixepoch', 'localtime') AS INTEGER) s, sum(duration) FROM page_stat_data
            WHERE start_time >= ? AND start_time < ? GROUP BY s;]], a, b)) do o.bar[r[1] + 1].sn = tonumber(r[2]) or 0 end
        local r = sorgula("SELECT count(*) FROM (SELECT DISTINCT id_book, page FROM page_stat_data WHERE start_time >= ? AND start_time < ?);", a, b)[1]
        o.okunan_sayfa = r and tonumber(r[1]) or 0
    elseif kip == "yil" then
        for i = 1, 12 do o.bar[i] = { sn = 0, ad = AY[i]:match("^[%z\1-\127\194-\244][\128-\191]*"), ay = i } end
        for k, x in pairs(o.t) do local i = tonumber(k:sub(6, 7)); o.bar[i].sn = o.bar[i].sn + x.sn end
    else
        local i = 0
        while kayma(a, i) < b do
            local n = kayma(a, i)
            local x = o.t[gun_adi(n)]
            local gg = os.date("*t", n)
            i = i + 1
            o.bar[i] = { sn = x and x.sn or 0, ad = kip == "hafta" and KISA[i] or (i == 1 or i % 5 == 0) and tostring(i) or nil, gun = gg }
        end
    end
    return o
end
local function araliksiz(t, a, b) -- ara vermeden en çok kaç gün
    local en, n, i = 0, 0, 0
    while kayma(a, i) < b do
        n = t[gun_adi(kayma(a, i))] and n + 1 or 0
        en, i = math.max(en, n), i + 1
    end
    return en
end
local function hafta_adi(a, b)
    local p, q = os.date("*t", a), os.date("*t", kayma(b, -1))
    return p.day .. (p.month ~= q.month and " " .. AY[p.month] or "") .. " – " .. q.day .. " " .. AY[q.month]
end

local KIP = { { "gun", "Gün" }, { "hafta", "Hafta" }, { "ay", "Ay" }, { "yil", "Yıl" } }
local Takvim
local function sinif()
    if Takvim then return Takvim end
    local Ekran = package.loaded["rm_ekran"] -- 2-listeler.lua
    if not Ekran then return end
    Takvim = Ekran:extend{ name = "rm_takvim", kip = "ay" }
    function Takvim:yukle()
        self.o = ozet(self.kip, self.yil, self.ay, self.gun)
        self.t, self.toplam, self.okunan = self.o.t, self.o.sn, self.o.okunan
    end
    function Takvim:kaydir_gun(n) -- önceki / sonraki dönemin içindeki gün
        local y, a, g = self.yil, self.ay, self.gun
        if self.kip == "gun" or self.kip == "hafta" then
            local t = os.date("*t", an(y, a, g + n * (self.kip == "gun" and 1 or 7)))
            return t.year, t.month, t.day
        end
        if self.kip == "yil" then y = y + n else local i = y * 12 + a - 1 + n; y, a = math.floor(i / 12), i % 12 + 1 end
        return y, a, math.min(g, os.date("*t", an(y, a + 1, 1) - 43200).day)
    end
    function Takvim:olur(n) -- o yanda okuma olabilir mi
        local a, b = aralik(self.kip, self:kaydir_gun(n))
        return b > self.ilk and a <= os.time()
    end
    function Takvim:cevir(n) -- kaydırınca da
        if not self:olur(n) then return end
        self.yil, self.ay, self.gun = self:kaydir_gun(n)
        self:yukle()
        self:tazele()
    end
    function Takvim:gec(kip, y, a, g)
        if kip == self.kip and not y then return end
        self.kip = kip
        if y then self.yil, self.ay, self.gun = y, a, g end
        local b = os.date("*t")
        if an(self.yil, self.ay, self.gun) > os.time() then self.yil, self.ay, self.gun = b.year, b.month, b.day end
        self:yukle()
        self:tazele()
    end
    function Takvim:orta(t, x, y, en, h, boy, renk, kalin) -- kutunun ortasına
        local w = self:yazi(t, 0, 0, boy, en, renk, kalin)
        local p, s = self.parca[#self.parca], w:getSize()
        p.x, p.y = x + math.floor((en - s.w) / 2), y + math.floor((h - s.h) / 2)
    end
    function Takvim:cubuklar(sol, y, W, h) -- sütunlar; en uzunu siyah, dokununca o güne ya da aya gider
        local B, cok, bas = self.o.bar, 0, nil
        for i, x in ipairs(B) do if x.sn > cok then cok, bas = x.sn, i end end
        local en = W / #B
        for i, x in ipairs(B) do
            local e = math.max(2, math.min(px(40), math.floor(en * 0.6)))
            local gx = math.floor(sol + (i - 1) * en + (en - e) / 2)
            local d = x.sn > 0 and math.max(px(3), math.floor(h * x.sn / cok)) or math.max(1, px(1))
            self:cizgi(gx, y + h - d, e, x.sn == 0 and CIZGI or i == bas and SIYAH or SOLUK, d)
            if x.ad then self:orta(x.ad, math.floor(sol + (i - 1) * en - (#B > 12 and en or 0)), y + h + px(3), math.floor(en * (#B > 12 and 3 or 1)), px(20), 13, i == bas and SIYAH or KOYU) end
            local a = x.gun and an(x.gun.year, x.gun.month, x.gun.day) or x.ay and an(self.yil, x.ay, 1)
            if a and a <= os.time() then
                self:yer(math.floor(sol + (i - 1) * en), y, math.floor(en), h + px(24), function()
                    if x.gun then self:gec("gun", x.gun.year, x.gun.month, x.gun.day) else self:gec("ay", self.yil, x.ay, 1) end
                end)
            end
        end
        return y + h + px(26)
    end
    function Takvim:kitap_listesi(sol, y, W, baslik, not_) -- sığdığı kadar kitap, altında bir cümle
        local L, kisa, sh, dip = {}, 0, px(36), self.dimen.h - px(10)
        for _, m in ipairs(self.o.L) do if m.sn >= AZ then L[#L + 1] = m else kisa = kisa + 1 end end
        local n
        if not_ then
            n = require("ui/widget/textboxwidget"):new{ text = not_, face = require("ui/font"):getFace("cfont", 16), width = W, fgcolor = KOYU, line_height = 0.25 }
            dip = dip - n:getSize().h - px(8)
        end
        if #self.o.L > 0 and y + px(30) + sh <= dip then
            self:yazi(baslik, sol, y, 16, W, KOYU)
            y = y + px(28)
            self:cizgi(sol, y, W, SIYAH)
            local sigan, fazla = math.floor((dip - y) / sh), false
            if self.kip ~= "gun" then kisa = 0; for i = #L, math.max(sigan, 0) + 1, -1 do L[i] = nil end
            elseif #L + (kisa > 0 and 1 or 0) > sigan then fazla = true; kisa = kisa + #L - (sigan - 1); for i = #L, math.max(sigan, 1), -1 do L[i] = nil end end
            for _, m in ipairs(L) do
                local r = self:yazi(sure(m.sn), 0, 0, 16, nil, KOYU)
                local rp, rs = self.parca[#self.parca], r:getSize()
                rp.x, rp.y = sol + W - rs.w, y + math.floor((sh - rs.h) / 2)
                local a = self:yazi(m.ad, sol, 0, 18, rp.x - sol - px(14))
                self.parca[#self.parca].y = y + math.floor((sh - a:getSize().h) / 2)
                y = y + sh
                self:cizgi(sol, y, W)
            end
            if kisa > 0 then
                self:yazi(fazla and "ve " .. kisa .. " kitap daha" or (#L > 0 and "ve kısaca bakılan " or "Kısaca bakılan ") .. kisa .. " kitap", sol, y + px(8), 15, W, KOYU)
                y = y + sh
            end
        end
        if n then
            if y + px(8) <= dip + px(8) then self:koy(n, sol, y + px(8)) else n:free() end
        end
    end
    function Takvim:cumle() -- en alttaki cümle
        local o, kip = self.o, self.kip
        if kip == "hafta" or kip == "ay" then
            local y, a, g = self:kaydir_gun(-1)
            local p, q = aralik(kip, y, a, g)
            if q <= self.ilk then return end
            local once = 0
            for _, x in pairs(gunler(p, q)) do once = once + x.sn end
            local t = kip == "hafta" and "Bir önceki hafta " or AY[a] .. " ayında "
            return once > 0 and t .. sure(once, true) .. " okumuştun." or nil
        elseif kip == "yil" and o.sn > 0 then
            local cok = 1
            for i, x in ipairs(o.bar) do if x.sn > o.bar[cok].sn then cok = i end end
            local n = araliksiz(o.t, o.a, o.b)
            return "En çok " .. AY[cok] .. " ayında okudun." .. (n > 1 and " Hiç ara vermeden " .. n .. " gün okudun." or "")
                .. (o.cizilen > 0 and " " .. o.cizilen .. " cümlenin altını çizdin." or "")
        end
    end
    function Takvim:kur()
        local b = os.date("*t")
        if not self.t then
            self.yil, self.ay, self.gun = b.year, b.month, b.day
            local r = sorgula("SELECT min(start_time) FROM page_stat_data WHERE start_time > 1262304000;")[1] -- saati sıfırlanmış cihazın 1970 kayıtları sayılmaz
            self.ilk = math.min(r and tonumber(r[1]) or os.time(), os.time())
            self:yukle()
        end
        self.sayfa = self:olur(-1) and 2 or 1 -- sağa kaydırınca: öncesi varsa ona, yoksa geri (2-listeler.lua, onKaydir)
        self:bosalt()
        self:ust("Okuma takvimi", "")
        local sol, W = px(18), self.dimen.w - 2 * px(18)
        local y, kh = px(88), px(40)
        -- Gün | Hafta | Ay | Yıl
        self.dolgu[#self.dolgu + 1] = { sol, y, W, kh, ZEMIN, 10 }
        for i, k in ipairs(KIP) do
            local x, en, secili = sol + math.floor(W * (i - 1) / 4), math.floor(W / 4), self.kip == k[1]
            if secili then self.dolgu[#self.dolgu + 1] = { x + px(3), y + px(3), en - px(6), kh - px(6), SIYAH, 8 } end
            self:orta(k[2], x, y, en, kh, 17, secili and BEYAZ or SIYAH, secili)
            self:yer(x, y, en, kh, function() self:gec(k[1]) end)
        end
        y = y + kh + px(4)
        -- hangi gün, hafta, ay, yıl
        local h, bugun = px(44), an(b.year, b.month, b.day)
        local ad
        if self.kip == "gun" then
            local a = an(self.yil, self.ay, self.gun)
            ad = (a == bugun and "Bugün, " or a == kayma(bugun, -1) and "Dün, " or "") .. self.gun .. " " .. AY[self.ay] .. " " .. GUN[haftanin(self.yil, self.ay, self.gun)]
        elseif self.kip == "hafta" then ad = hafta_adi(self.o.a, self.o.b)
        elseif self.kip == "ay" then ad = AY[self.ay] .. " " .. self.yil
        else ad = tostring(self.yil) end
        self:orta(ad, sol + px(72), y, W - px(144), h, 20, nil, true)
        for _, o in ipairs({ { -1, "‹", 0 }, { 1, "›", self.dimen.w - px(90) } }) do
            if self:olur(o[1]) then
                self:orta(o[2], o[3], y, px(90), h, 30)
                self:yer(o[3], y, px(90), h, function() self:cevir(o[1]) end)
            end
        end
        y = y + h
        local o = self.o
        if o.sn <= 0 and self.kip ~= "ay" then
            self:orta(({ gun = "Bu günde okuma yok", hafta = "Bu haftada okuma yok", yil = "Bu yılda okuma yok" })[self.kip], sol, y + px(40), W, px(40), 18, KOYU)
            return
        end
        -- üç sayı
        local bitti = { tostring(o.biten), "biten kitap" }
        local S = self.kip == "gun" and { { sure(o.sn), "okuma" }, { tostring(o.okunan_sayfa), "sayfa" }, { tostring(#o.L), "kitap" } }
            or { { o.sn > 0 and sure(o.sn) or "0", "okuma" }, { tostring(o.okunan), "gün" }, bitti }
        for i, x in ipairs(S) do
            local en = math.floor(W / 3)
            local sx = sol + (i - 1) * en
            self:orta(x[1], sx + px(2), y, en - px(4), px(30), 23, nil, true)
            self:orta(x[2], sx, y + px(30), en, px(22), 15, KOYU)
            if i > 1 then self:cizgi(sx, y + px(4), math.max(1, px(0.5)), CIZGI, px(44)) end
        end
        y = y + px(62)
        if self.kip == "ay" then
            local en = math.floor(W / 7)
            for i = 1, 7 do self:orta(KISA[i], sol + (i - 1) * en, y, en, px(24), 14, KOYU) end
            y = y + px(26)
            local kac = os.date("*t", an(self.yil, self.ay + 1, 1) - 43200).day
            local bh = haftanin(self.yil, self.ay, 1)
            local hafta = math.ceil((bh + kac - 1) / 7)
            local gh = math.max(px(30), math.min(px(50), math.floor((self.dimen.h - y - px(12)) / hafta)))
            local cok = 1800 -- çizgi en çok okunan güne göre, en az yarım saat
            for _, g in pairs(self.t) do cok = math.max(cok, g.sn) end
            for g = 1, kac do
                local n = bh + g - 2
                local x, gy, a = sol + (n % 7) * en, y + math.floor(n / 7) * gh, an(self.yil, self.ay, g)
                local k = self.t[anahtar(self.yil, self.ay, g)]
                self:orta(tostring(g), x, gy + px(3), en, px(26), 18, k and SIYAH or SOLUK)
                local ic, cy = en - px(24), gy + math.min(px(33), gh - px(7))
                if a <= bugun or k then self:cizgi(x + px(12), cy, ic, ZEMIN, px(4)) end
                if k then self:cizgi(x + px(12), cy, math.max(px(4), math.floor(ic * k.sn / cok)), SIYAH, px(4)) end
                if a == bugun then self.cerceve[#self.cerceve + 1] = { x + px(2), gy + px(1), en - px(4), gh - px(3) } end
                if a <= bugun or k then self:yer(x, gy, en, gh, function() self:gec("gun", self.yil, self.ay, g) end) end
            end
            y = y + hafta * gh + px(10)
        else
            local yer = self.dimen.h - y
            y = self:cubuklar(sol, y + px(8), W, math.max(px(60), math.min(px(150), math.floor(yer * 0.32)))) + px(16)
        end
        self:kitap_listesi(sol, y, W, self.kip == "gun" and "Okuduğun kitaplar" or "En çok okudukların", self:cumle())
    end
    return Takvim
end

-- Hafta, ay ya da yıl bitince özeti uyku ekranında bir kez çıkar (2-uyku.lua). Son günün akşamı 18'den sonra; o akşam uyumadıysa sonraki ilk uykuda
local BITIS = { { "yil", 14, "rm_ozet_yil" }, { "ay", 5, "rm_ozet_ay" }, { "hafta", 3, "rm_ozet_hafta" } } -- kaç gün geç çıkabilir
local function uyku()
    if not var() then return end
    local simdi, b = os.time(), os.date("*t")
    for _, k in ipairs(BITIS) do
        local a, son = aralik(k[1], b.year, b.month, b.day)
        local gecen
        if simdi < son - 6 * 3600 then
            gecen = simdi < kayma(a, k[2])
            son = a
        end
        if gecen ~= false then
            local g = os.date("*t", kayma(son, -1))
            local ad = gun_adi(son)
            if G_reader_settings:readSetting(k[3]) ~= ad then
                local o = ozet(k[1], g.year, g.month, g.day)
                if o.sn >= 600 then
                    G_reader_settings:saveSetting(k[3], ad)
                    return { baslik = k[1] == "yil" and g.year .. " yılı" or k[1] == "ay" and AY[g.month] .. " ayı" or gecen and "Geçen haftan" or "Bu haftan",
                        sure = sure(o.sn, true), bar = o.bar, kitap = o.L[1] and o.L[1].ad,
                        alt = o.okunan .. " gün okudun" .. (o.biten > 0 and ", " .. o.biten .. " kitap bitirdin" or "") }
                end
            end
        end
    end
end

package.loaded["rm_takvim"] = {
    uyku = uyku,
    yok = function() return not var() end,
    ac = function() -- 2-eski-ekranlar.lua: menüdeki "Okuma takvimi"
        local T = var() and sinif()
        if T then UIManager:show(T:new{}, "partial") end
        return T and true
    end,
    -- 2-listeler.lua: Listelerim'deki kart; son yedi gün
    kart = function(self, x, y, kw, kh)
        self.cerceve[#self.cerceve + 1] = { x, y, kw, kh }
        local ic, en, b = x + px(15), kw - px(30), os.date("*t")
        local ok, t = pcall(gunler, an(b.year, b.month, b.day - 6), an(b.year, b.month, b.day + 1))
        if not ok then logger.warn("takvim, kart:", t); t = {} end
        local bugun = t[anahtar(b.year, b.month, b.day)]
        local yy = y + px(12)
        yy = yy + self:yazi("Okuma takvimi", ic, yy, 22, en):getSize().h
        yy = yy + self:yazi(bugun and "Bugün " .. sure(bugun.sn, true) or "Bugün okuma yok", ic, yy, 16, en, KOYU):getSize().h + px(8)
        self:cizgi(ic, yy, en)
        local dip, cok = y + kh - px(26), 1800
        for _, g in pairs(t) do cok = math.max(cok, g.sn) end
        local g_en, tam = math.floor(en / 7), dip - yy - px(8)
        for i = 1, 7 do
            local g = os.date("*t", os.time{ year = b.year, month = b.month, day = b.day - 7 + i, hour = 12 })
            local k, gx = t[anahtar(g.year, g.month, g.day)], ic + (i - 1) * g_en
            local h = k and math.max(px(3), math.floor(tam * k.sn / cok)) or math.max(1, px(0.5))
            self:cizgi(gx + px(6), dip - h, g_en - px(12), k and SIYAH or CIZGI, h)
            local w = self:yazi(KISA[(g.wday + 5) % 7 + 1], 0, dip + px(3), 11, g_en, i == 7 and SIYAH or SOLUK)
            self.parca[#self.parca].x = gx + math.floor((g_en - w:getSize().w) / 2)
        end
        self:yer(x, y, kw, kh, function()
            local T = var() and sinif()
            if T then UIManager:show(T:new{}, "partial") end
        end)
    end,
}

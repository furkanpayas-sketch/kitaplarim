-- Arapça öğreniyorum: harflerden namaz sûrelerine küçük dersler, her gün kısa tekrar, Kelimelerim'deki kelimelerle birlikte.
-- Yeri: Listelerim'deki kart. Dersler: koreader/data/arapca_dersler.lua (yükleyici/arapca_ders.py üretir).
-- İlerleme: koreader/settings/arapca.lua. Kapatmak için bu dosyayı silin; Kelimelerim kartı eski yerine döner.
local TEKRAR = 20                       -- bir oturumda sorulan en çok kelime
local YENI = 5                          -- Kelimelerim'den her gün tekrara katılan en çok yeni kelime
local ARALIK = { 1, 3, 7, 16, 35, 90 }  -- bildikçe kaç gün sonra yeniden sorulur
local SURE_SORU = 8                     -- sûre dersinin sonundaki soru sayısı

local Blitbuffer = require("ffi/blitbuffer")
local DataStorage = require("datastorage")
local Font = require("ui/font")
local InfoMessage = require("ui/widget/infomessage")
local LuaSettings = require("luasettings")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local function px(n) return require("device").screen:scaleBySize(n) end
local SIYAH, BEYAZ = Blitbuffer.COLOR_BLACK, Blitbuffer.COLOR_WHITE
local KOYU = Blitbuffer.COLOR_GRAY_4 or SIYAH
local SOLUK = Blitbuffer.COLOR_GRAY_7 or SIYAH
local ACIK = Blitbuffer.COLOR_LIGHT_GRAY or Blitbuffer.COLOR_GRAY or SIYAH
local DERS = DataStorage:getDataDir() .. "/data/arapca_dersler.lua"
local function arap(boy) return Font:getFace("kitap/ScheherazadeNew-Medium.ttf", boy) or Font:getFace("cfont", boy) end
local function duz(boy) return Font:getFace("cfont", boy) end
local function K() return package.loaded["rm_kelimelerim"] end -- 2-kelimelerim.lua

-- 1) Kayıt: bitti[ders adı] = an, sayfa[ders adı] = kaldığı sayfa, kel[Arapça] = { k kutu, z ne zaman sorulacak, m, o }, gun["2026-12-24"] = kaç cevap,
--    ozet = { yuz = tanınan %, ders = biten, sirada = sıradaki dersin adı } -- kart, ders dosyasını açmadan çizilsin diye
local defter
local function ac()
    defter = defter or LuaSettings:open(DataStorage:getSettingsDir() .. "/arapca.lua")
    return defter
end
local function al(ad) return ac():readSetting(ad, {}) end
local function yaz()
    for _, ad in ipairs({ "bitti", "sayfa", "kel", "gun", "ozet" }) do ac():saveSetting(ad, al(ad)) end
    defter:flush()
end
local function gun_basi(z, ekle)
    local t = os.date("*t", z)
    return os.time{ year = t.year, month = t.month, day = t.day + (ekle or 0), hour = 0 }
end
local function bugun_say() local g = os.date("%Y-%m-%d"); al("gun")[g] = (al("gun")[g] or 0) + 1 end

local dersler -- { toplam, bolumler, sira = { ders, … }, kelime = { [Arapça] = öge } }
local function dersleri_al()
    if dersler then return dersler end
    local d = dofile(DERS)
    d.sira, d.kelime = {}, {}
    for _, b in ipairs(d.bolumler) do
        for _, x in ipairs(b.dersler) do
            x.bolum = b.ad
            d.sira[#d.sira + 1] = x
            if x.tur == "harf" or x.tur == "kelime" then for _, o in ipairs(x.oge) do d.kelime[o.a] = o end end
        end
    end
    dersler = d
    return d
end
local function siradaki()
    for _, d in ipairs(dersleri_al().sira) do
        if not al("bitti")[d.ad] and not (al("ozet").harf_gec and d.bolum == "Harfler") then return d end
    end
end
local function ozetle()
    local y, n, o = 0, 0, al("ozet")
    for _, d in ipairs(dersleri_al().sira) do
        if al("bitti")[d.ad] then
            n = n + 1
            for _, e in ipairs(d.oge) do y = y + (e.y or 0) end
        end
    end
    o.yuz, o.ders = math.floor(100 * y / dersler.toplam + 0.5), n
    local s = siradaki()
    o.sirada = s and s.ad or nil
end

-- 2) Tekrar: derslerin kelimeleri ve Kelimelerim tek sırada ------------------------------------------------
-- öge: Kart'ın çizdiği alanlar + kayit (cevabın yazılacağı yer)
local function karta(o)
    if not o.t then return { a = o.a, o = o.ba and o.bo and "" or o.o or "", m = o.m, iz = o.ses } end
    local _, n = o.t:gsub("%S+", "")
    return { a = o.a, o = o.o, m = o.m, bt = o.t, by = o.yer, bm = o.bm, b = o.bi, cumle = n <= 14 and o.tm or nil,
        iz = o.n and "Kur'an'da " .. o.n .. " kez" or "Kur'an'da çok sık" }
end
local function kutula(x, bildi) -- x: { k, z }
    x.k = bildi and math.min((x.k or 0) + 1, #ARALIK) or 1
    x.z = gun_basi(os.time(), ARALIK[x.k])
end
-- bugün sorulacaklar: { { a, m, o, kayit = {k, z}, kelimem = Kelimelerim kaydı }, … }; dersler açılmadan sayılabilir
local function bekleyen()
    local t, simdi, kel = {}, os.time(), al("kel")
    for a, x in pairs(kel) do if x.z <= simdi then t[#t + 1] = { a = a, m = x.m, o = x.o, kayit = x, z = x.z } end end
    local H, yeni, bugun = K() and K().hepsi() or {}, {}, gun_basi(simdi)
    local kota = YENI
    for a, e in pairs(H) do
        if not e.og and not kel[a] then
            if e.tekrar then
                if e.tekrar.z <= simdi then t[#t + 1] = { a = a, m = e.m, o = e.o, kayit = e.tekrar, kelimem = e, z = e.tekrar.z } end
                if (e.tekrar.ilk or 0) >= bugun then kota = kota - 1 end
            else yeni[#yeni + 1] = e end
        end
    end
    table.sort(yeni, function(p, q) if p.son ~= q.son then return p.son > q.son end return p.a < q.a end)
    for i = 1, math.min(math.max(0, kota), #yeni) do t[#t + 1] = { a = yeni[i].a, m = yeni[i].m, o = yeni[i].o, kelimem = yeni[i], z = simdi } end
    table.sort(t, function(p, q) if p.z ~= q.z then return p.z < q.z end return p.a < q.a end) -- en çok bekleyen önce
    return t
end
local function yarin_say()
    local n, son = 0, gun_basi(os.time(), 1)
    for _, x in pairs(al("kel")) do if x.z <= son then n = n + 1 end end
    for a, e in pairs(K() and K().hepsi() or {}) do if not e.og and not al("kel")[a] and e.tekrar and e.tekrar.z <= son then n = n + 1 end end
    return n
end
local function tekrar_ac(bitince)
    local Kart = K() and K().kart_sinifi()
    local L = bekleyen()
    if not Kart or #L == 0 then return end
    dersleri_al()
    local sira, cevaplandi = {}, {}
    for i = 1, math.min(TEKRAR, #L) do
        local b = L[i]
        local o = dersler.kelime[b.a]
        local e = b.kelimem and {} or o and karta(o) or { a = b.a, o = b.o or "", m = b.m }
        if b.kelimem then for k, v in pairs(b.kelimem) do e[k] = v end end
        e.sorulan = b
        sira[i] = e
    end
    for i = #sira, 2, -1 do local j = math.random(i); sira[i], sira[j] = sira[j], sira[i] end
    UIManager:show(Kart:new{ sira = sira, no = 1, tekrar = {}, kapaninca = bitince,
        not_yaz = function()
            local n = #bekleyen()
            return n > 0 and n .. " kelime daha bekliyor" or "Bugünlük bu kadar"
        end,
        cevap = function(e, bildi)
            local b = e.sorulan
            if cevaplandi[b] then return end -- aynı oturumda ikinci soruluş sırayı değiştirmez
            cevaplandi[b] = true
            local x = b.kayit
            if not x then x = { k = 0, ilk = os.time() }; b.kelimem.tekrar = x end
            kutula(x, bildi)
            if b.kelimem then
                if bildi and x.k == #ARALIK then b.kelimem.og = os.time(); b.kelimem.tekrar = nil end
                K().yaz()
            end
            bugun_say()
            yaz()
        end,
    }, "partial")
end

-- 3) Ekranlar ----------------------------------------------------------------------------------------------
local Ana, Dersler, Ders
local TUTUNMAZ = { ["ا"] = true, ["د"] = true, ["ذ"] = true, ["ر"] = true, ["ز"] = true, ["و"] = true }
local function parcalar(m) -- "büyük, yüce" -> { büyük, yüce }: iki şık aynı anlama gelmesin
    local t = {}
    for p in m:gmatch("[^,;]+") do t[p:gsub("^%s+", ""):gsub("%s+$", "") .. ""] = true end
    return t
end
local function ayni_anlam(x, y)
    if x == y then return true end
    local a = parcalar(x)
    for p in pairs(parcalar(y)) do if a[p] then return true end end
    return false
end
local function karistir(t)
    for i = #t, 2, -1 do local j = math.random(i); t[i], t[j] = t[j], t[i] end
    return t
end

local function siniflar()
    if Ana then return true end
    local Ekran, Kart = package.loaded["rm_ekran"], K() and K().kart_sinifi()
    if not Ekran or not Kart then return false end
    local SOL = 18
    local function kutu(m, yuz, en, renk, satir, hiza)
        local ara = m:find("[\216-\219]") and not m:find("%a") and 0.6 or 0.25 -- harekeli Arapça satırlar birbirine değmesin
        return TextBoxWidget:new{ text = m, face = yuz, width = en, alignment = hiza or "left", fgcolor = renk or SIYAH, line_height = ara,
            height = math.floor(yuz.size * (ara + 1.05) * satir), height_adjust = true, height_overflow_show_ellipsis = true }
    end

    -- a) Ders: anlatım, ögeler, sorular, sonuç
    Ders = Kart:extend{}
    function Ders:orta(w, y) return self:koy(w, math.floor((self.dimen.w - w:getSize().w) / 2), y) end
    function Ders:sayfalar_yap()
        local d, S = self.d, {}
        if d.kural and #d.kural > 0 then S[1] = { tur = "kural" } end
        if d.tur == "sure" then
            for i in ipairs(d.ayet) do S[#S + 1] = { tur = "ayet", i = i } end
        elseif d.tur == "oku" then
            S[#S + 1] = { tur = "heceler" }
        else
            for i in ipairs(d.oge) do S[#S + 1] = { tur = "oge", i = i } end
        end
        return S
    end
    function Ders:kur()
        self.S = self.S or self:sayfalar_yap()
        self.sayfa = math.max(1, math.min(self.sayfa, #self.S))
        self:bosalt()
        local W, H = self.dimen.w, self.dimen.h
        self:geri()
        local x, en = px(36), W - 2 * px(36)
        local dy, dh, ara = H - px(100), px(60), px(16)
        local yarim = math.floor((en - ara) / 2)
        -- ilerleme: anlatım sayfaları ve sorular tek çizgide
        local soru_say = self.soru and #self.soru or self:kac_soru()
        local top, simdi = #self.S + soru_say, self.soru and #self.S + self.no or self.sayfa
        if self.bitti then simdi = top end
        self:cizgi(x, px(60), en, ACIK, px(4))
        self:cizgi(x, px(60), math.max(px(6), math.floor(en * simdi / top)), SIYAH, px(4))
        if self.bitti then return self:sonuc_ciz(x, en, dy, dh, ara, yarim) end
        if self.soru then return self:soru_ciz(x, en, dy, dh) end
        local s = self.S[self.sayfa]
        self[s.tur .. "_ciz"](self, s, x, px(84), en, dy - px(20))
        if self.sayfa > 1 then
            self:dugme(x, dy, yarim, dh, "Geri", false, function() self:cevir(-1) end)
            self:dugme(x + yarim + ara, dy, yarim, dh, self.sayfa == #self.S and "Kendini dene" or "İleri", true, function() self:ileri() end)
        else
            self:dugme(x, dy, en, dh, self.sayfa == #self.S and "Kendini dene" or "İleri", true, function() self:ileri() end)
        end
    end
    function Ders:ornekler_ciz(L, x, y, en, alt, boy)
        local h = math.min(px(boy or 62), math.floor((alt - y) / math.max(1, #L)))
        for i, o in ipairs(L) do
            local yy = y + (i - 1) * h
            local a = self:koy(TextWidget:new{ text = o.a, face = arap(h >= px(56) and 28 or 23), padding = 0, max_width = math.floor(en * 0.5) }, 0, 0)
            local p, s = self.parca[#self.parca], a:getSize()
            p.x, p.y = x + en - s.w, yy + math.floor((h - s.h) / 2)
            local kalan = p.x - x - px(12)
            local m = self:yazi(o.m, x, 0, 19, kalan)
            local pm = self.parca[#self.parca]
            if o.o then
                if h >= px(50) then
                    local k = self:yazi(o.o, x, 0, 15, kalan, KOYU)
                    local pk = self.parca[#self.parca]
                    pm.y = yy + math.floor((h - m:getSize().h - k:getSize().h) / 2)
                    pk.y = pm.y + m:getSize().h
                else -- dar satır: okunuş ortada
                    pm.y = yy + math.floor((h - m:getSize().h) / 2)
                    local k = self:yazi(o.o, 0, 0, 15, math.max(px(40), kalan - m:getSize().w - px(16)), KOYU)
                    local pk = self.parca[#self.parca]
                    pk.x, pk.y = p.x - px(14) - k:getSize().w, yy + math.floor((h - k:getSize().h) / 2)
                end
            else
                pm.y = yy + math.floor((h - m:getSize().h) / 2)
            end
            self:cizgi(x, yy + h - math.max(1, px(0.5)), en)
        end
        return y + #L * h
    end
    function Ders:kural_ciz(_, x, y, en, alt)
        local d = self.d
        local b = self:koy(kutu(d.ad, duz(27), en, SIYAH, 2), x, y)
        y = y + b:getSize().h + px(16)
        for _, k in ipairs(d.kural) do
            local w = self:koy(kutu(k, duz(20), en, SIYAH, 9), x, y)
            y = y + w:getSize().h + px(14)
        end
        if d.ornek and #d.ornek > 0 then self:ornekler_ciz(d.ornek, x, y + px(8), en, alt, 72) end
    end
    function Ders:heceler_ciz(_, x, y, en, alt) -- iki sütun: büyük hece, altında okunuşu
        local L = self.d.oge
        local sat = math.ceil(#L / 2)
        local h, w = math.min(px(118), math.floor((alt - y) / sat)), math.floor(en / 2)
        for i, o in ipairs(L) do
            local cx, cy = x + ((i - 1) % 2) * w, y + math.floor((i - 1) / 2) * h
            local a = TextWidget:new{ text = o.a, face = arap(38), padding = 0, max_width = w - px(16) }
            local b = TextWidget:new{ text = o.m, face = duz(18), padding = 0, max_width = w - px(16), fgcolor = KOYU }
            local top = a:getSize().h + b:getSize().h
            local yy = cy + math.floor((h - top) / 2)
            self:koy(a, cx + math.floor((w - a:getSize().w) / 2), yy)
            self:koy(b, cx + math.floor((w - b:getSize().w) / 2), yy + a:getSize().h)
            self:cizgi(cx + px(10), cy + h - math.max(1, px(0.5)), w - px(20))
        end
    end
    function Ders:oge_ciz(s, x, y, en, alt)
        local o = self.d.oge[s.i]
        if self.d.tur ~= "harf" then return self:yuz(karta(o), x, y, en, alt - y, true) end
        -- harf: kendisi, adı ve sesi, üç yazılışı, içinde geçtiği kelime
        self.cerceve[#self.cerceve + 1] = { x, y, en, alt - y, 14 }
        local ic = en - px(40)
        local a = self:orta(TextWidget:new{ text = o.a, face = arap(84), padding = 0 }, y + px(6))
        local yy = y + px(6) + a:getSize().h
        local ad = self:orta(TextWidget:new{ text = o.m, face = duz(27), padding = 0, bold = true }, yy)
        yy = yy + ad:getSize().h + px(4)
        local ses = self:orta(kutu(o.ses, duz(18), ic, KOYU, 2, "center"), yy)
        yy = yy + ses:getSize().h + px(18)
        self:cizgi(x + px(20), yy, ic)
        yy = yy + px(10)
        local T, w = "ـ", math.floor(ic / 3)
        local bicim = TUTUNMAZ[o.a] and { { "başta", o.a }, { "ortada", T .. o.a }, { "sonda", T .. o.a } }
            or { { "başta", o.a .. T }, { "ortada", T .. o.a .. T }, { "sonda", T .. o.a } }
        local yuk = 0
        for i, b in ipairs(bicim) do -- Arapça sırası: başta sağda
            local cx = x + px(20) + (3 - i) * w
            local e = TextWidget:new{ text = b[1], face = duz(14), padding = 0, fgcolor = KOYU }
            local f = TextWidget:new{ text = b[2], face = arap(38), padding = 0 }
            self:koy(e, cx + math.floor((w - e:getSize().w) / 2), yy)
            self:koy(f, cx + math.floor((w - f:getSize().w) / 2), yy + e:getSize().h)
            yuk = math.max(yuk, e:getSize().h + f:getSize().h)
        end
        yy = yy + yuk + px(8)
        self:cizgi(x + px(20), yy, ic)
        local k = self:orta(TextWidget:new{ text = o.ba, face = arap(34), padding = 0 }, yy + px(8))
        self:orta(TextWidget:new{ text = o.bo .. "  ·  " .. o.bm, face = duz(18), padding = 0, max_width = ic, fgcolor = KOYU }, yy + px(8) + k:getSize().h)
    end
    function Ders:ayet_ciz(s, x, y, en, alt)
        local a = self.d.ayet[s.i]
        local no = self:yazi(self.d.ad .. "  ·  " .. s.i .. ". âyet", x, y, 15, en, KOYU)
        y = y + no:getSize().h + px(6)
        local t = self:koy(kutu(a.t, arap(30), en, SIYAH, 4, "center"), x, y)
        y = y + t:getSize().h + px(4)
        local o = self:koy(kutu(a.o, duz(17), en, KOYU, 3, "center"), x, y)
        y = y + o:getSize().h + px(6)
        local m = self:koy(kutu(a.m, duz(21), en, SIYAH, 3, "center"), x, y)
        y = y + m:getSize().h + px(12)
        self:cizgi(x, y, en, KOYU)
        self:ornekler_ciz(a.k, x, y + px(2), en, alt, 60)
    end
    -- sorular
    function Ders:kac_soru() return self.d.tur == "sure" and math.min(SURE_SORU, #self.d.oge) or #self.d.oge end
    function Ders:sorulari_yap()
        local havuz, L = {}, {}
        for _, o in ipairs(self.d.oge) do havuz[#havuz + 1] = o; L[#L + 1] = o end
        for _, d in ipairs(dersleri_al().sira) do -- ders kısaysa şıklar aynı bölümden tamamlanır
            if #havuz < 12 and d ~= self.d and d.tur == self.d.tur then for _, o in ipairs(d.oge) do havuz[#havuz + 1] = o end end
        end
        karistir(L)
        local t = {}
        for i = 1, self:kac_soru() do
            local o = L[i]
            local ters = i % 2 == 0 -- bir Arapçadan, bir Türkçeden
            local s = { o = o, ters = ters, sik = { o } }
            for _, h in ipairs(karistir({ unpack(havuz) })) do
                local uygun = #s.sik < 4 and h.a ~= o.a
                for _, v in ipairs(s.sik) do if v.a == h.a or ayni_anlam(v.m, h.m) then uygun = false end end
                if uygun then s.sik[#s.sik + 1] = h end
            end
            karistir(s.sik)
            t[i] = s
        end
        return t
    end
    function Ders:soru_ciz(x, en, dy, dh)
        local s = self.soru[self.no]
        local y = px(100)
        local harf = self.d.tur == "harf"
        local soru = s.ters and (harf and "Bu hangi harf?" or self.d.tur == "oku" and "Bu nasıl yazılır?" or "Arapçası hangisi?")
            or (harf and "Bu harfin adı ne?" or self.d.tur == "oku" and "Bu nasıl okunur?" or "Ne demek?")
        local q = self:orta(TextWidget:new{ text = soru, face = duz(18), padding = 0, fgcolor = KOYU }, y)
        y = y + q:getSize().h + px(8)
        local kh = px(170)
        local b
        if s.ters then b = kutu(s.o.m, duz(32), en, SIYAH, 2, "center")
        else
            for _, boy in ipairs({ 74, 56, 42 }) do
                if b then b:free() end
                b = TextWidget:new{ text = s.o.a, face = arap(boy), padding = 0, max_width = boy == 42 and en or nil }
                if b:getSize().w <= en then break end
            end
        end
        self:orta(b, y + math.max(0, math.floor((kh - b:getSize().h) / 2)))
        y = y + kh + px(10)
        local h = math.min(px(78), math.floor((dy - px(16) - y) / 4))
        for i, v in ipairs(s.sik) do
            local yy = y + (i - 1) * h
            local w = h - px(12)
            local dogru, secilen = self.secilen and v == s.o, self.secilen == v
            if dogru then self.dolgu[#self.dolgu + 1] = { x, yy, en, w, SIYAH, 10 } else self.cerceve[#self.cerceve + 1] = { x, yy, en, w, 10 } end
            local renk = dogru and BEYAZ or (self.secilen and SOLUK or SIYAH)
            local yz = TextWidget:new{ text = s.ters and v.a or v.m, face = s.ters and arap(30) or duz(21), padding = 0, max_width = en - px(24), fgcolor = renk }
            local o = yz:getSize()
            self:koy(yz, x + math.floor((en - o.w) / 2), yy + math.floor((w - o.h) / 2))
            if secilen and not dogru then self:cizgi(x + math.floor((en - o.w) / 2) - px(6), yy + math.floor(w / 2), o.w + px(12), KOYU, px(2)) end
            if not self.secilen then self:yer(x, yy, en, h, function() self:sec(v) end) end
        end
        if self.secilen then
            local iyi = self.secilen == s.o
            self:dugme(x, dy, en, dh, iyi and "Doğru, devam" or "Devam", true, function() self:sonraki_soru() end)
            if not iyi or s.o.o and s.o.o ~= "" and self.d.tur ~= "oku" then
                self:orta(TextWidget:new{ text = (s.o.o and s.o.o ~= "" and s.o.o .. ": " or "") .. s.o.m .. (iyi and "" or "  ·  birazdan yeniden sorulacak"),
                    face = duz(15), padding = 0, max_width = en, fgcolor = KOYU }, dy + dh + px(6))
            end
        end
    end
    function Ders:sec(v)
        self.secilen = v
        local s = self.soru[self.no]
        if v ~= s.o then -- yanlış bilinen sona yeniden eklenir
            self.yanlis = (self.yanlis or 0) + 1
            table.insert(self.soru, { o = s.o, ters = s.ters, sik = karistir({ unpack(s.sik) }) })
        end
        self:tazele()
    end
    function Ders:sonraki_soru()
        self.secilen = nil
        if self.no >= #self.soru then self:bitir() else self.no = self.no + 1 end
        self:tazele("partial")
    end
    function Ders:ileri()
        if self.sayfa < #self.S then return self:cevir(1) end
        self.soru, self.no = self:sorulari_yap(), 1
        self:tazele("partial")
    end
    function Ders:cevir(n)
        if self.soru or self.bitti then return end -- sorularda kaydırma yok
        local s = math.max(1, math.min(#self.S, self.sayfa + n))
        if s == self.sayfa then return end
        self.sayfa = s
        al("sayfa")[self.d.ad] = s
        self:tazele("partial")
    end
    function Ders:bitir()
        self.bitti, self.eklenen = true, 0
        local kel = al("kel")
        if self.d.tur == "harf" or self.d.tur == "kelime" then
            for _, o in ipairs(self.d.oge) do
                if not kel[o.a] then
                    kel[o.a] = { k = 1, z = gun_basi(os.time(), 1), m = o.m, o = o.o }
                    self.eklenen = self.eklenen + 1
                end
            end
        end
        al("bitti")[self.d.ad] = al("bitti")[self.d.ad] or os.time()
        al("sayfa")[self.d.ad] = nil
        bugun_say()
        ozetle()
        yaz()
    end
    function Ders:sonuc_ciz(x, en, dy, dh, ara, yarim)
        local y = math.floor(self.dimen.h * 0.34)
        local function sat(m, boy, renk) local w = self:orta(kutu(m, duz(boy), en, renk, 2, "center"), y); y = y + w:getSize().h + px(12) end
        sat(self.yanlis and "Ders bitti" or "Maşallah, hepsi doğru", 28)
        if self.d.tur == "sure" then sat(self.d.ad .. "'ni kelime kelime okudun", 19, KOYU)
        elseif self.eklenen > 0 then sat(self.eklenen .. (self.d.tur == "harf" and " harf" or " kelime") .. " tekrarına eklendi, yarın sorulacak", 19, KOYU) end
        local yuz = al("ozet").yuz or 0
        if self.d.tur == "kelime" then sat("Artık Kur'an'daki her 100 kelimeden yaklaşık " .. yuz .. " tanesi tanıdık", 19, KOYU) end
        local s = siradaki()
        if not s then return self:dugme(x, dy, en, dh, "Bitti", true, function() self:kapat() end) end
        self:dugme(x, dy, yarim, dh, "Bitti", false, function() self:kapat() end)
        self:dugme(x + yarim + ara, dy, yarim, dh, "Sonraki ders", true, function()
            self.d, self.S, self.soru, self.no, self.bitti, self.yanlis, self.sayfa = s, nil, nil, nil, nil, nil, al("sayfa")[s.ad] or 1
            self:tazele("partial")
        end)
    end
    function Ders.goster(d, sahip)
        UIManager:show(Ders:new{ d = d, baslangic = al("sayfa")[d.ad], kapaninca = function()
            pcall(yaz)
            if sahip and not sahip.kapandi then sahip:tazele() end
        end }, "partial")
    end
    local ders_init = Ders.init
    function Ders:init()
        ders_init(self)
        if self.baslangic and self.baslangic > 1 then self.sayfa = self.baslangic; self:kur() end -- kaldığı sayfadan
    end

    -- b) Bütün dersler
    Dersler = Ekran:extend{}
    function Dersler:kur()
        self:bosalt()
        local D, bitti, sir = dersleri_al(), al("bitti"), siradaki()
        self:ust("Dersler", (al("ozet").ders or 0) .. " / " .. #D.sira .. " bitti")
        local t, hedef, no = {}, nil, 0
        for _, b in ipairs(D.bolumler) do
            t[#t + 1] = self:ara_baslik(({ Harfler = "HARFLER", Kelimeler = "KELİMELER" })[b.ad] or "SÛRELER")
            for _, d in ipairs(b.dersler) do
                no = no + 1
                local o = {}
                for i = 1, math.min(d.tur == "sure" and 0 or 5, #d.oge) do o[i] = d.tur == "kelime" and (d.oge[i].m:match("^[^,;]+")) or d.oge[i].m end
                local alt = d.tur == "sure" and #d.ayet .. " âyet, kelime kelime" or table.concat(o, "  ·  ")
                local sag = bitti[d.ad] and "✓" or d == sir and "Sıradaki" or al("sayfa")[d.ad] and "Yarım" or ""
                t[#t + 1] = self:satir(no .. "  " .. d.ad, alt, sag, function() Ders.goster(d, self) end, bitti[d.ad] ~= nil)
                if d == sir then hedef = #t end
            end
        end
        local gec = sir and sir.bolum == "Harfler" and not al("ozet").harf_gec
        local y1 = self.dimen.h - px(38) - (gec and px(70) or 0)
        if not self.acildi then -- ilk açılışta sıradaki dersin sayfası
            self.acildi = true
            local y, s = px(118), 1
            for i, r in ipairs(t) do
                local gerek = r.h + (r.baslik and t[i + 1] and t[i + 1].h or 0)
                if y + gerek > y1 and y > px(118) then s = s + 1; y = px(118) end
                y = y + r.h
                if i == hedef then self.sayfa = s end
            end
        end
        self:sayfa_no(self:dok(t, px(118), y1), not gec)
        if gec then self:alt{ { "Harfleri biliyorum, kelimelere geç", function() al("ozet").harf_gec = true; ozetle(); yaz(); self.acildi = nil; self:tazele() end } } end
    end

    -- c) Ana ekran: tek büyük iş, altında iki satır, en altta haftan
    Ana = Kart:extend{}
    function Ana:kur()
        self:bosalt()
        if not al("ozet").yuz then ozetle() end
        local W, H, D = self.dimen.w, self.dimen.h, dersleri_al()
        local yuz = al("ozet").yuz or 0
        self:ust("Arapça öğreniyorum", yuz == 0 and "Her gün birkaç dakika yeter" or "Kur'an'daki her 100 kelimeden yaklaşık " .. yuz .. " tanesi tanıdık")
        local x, en, y = px(SOL), W - 2 * px(SOL), px(130)
        if yuz > 0 then
            self:cizgi(x, y - px(6), en, ACIK, px(5))
            self:cizgi(x, y - px(6), math.max(px(5), math.floor(en * yuz / 100)), SIYAH, px(5))
            y = y + px(14)
        end
        local n, sir = #bekleyen(), siradaki()
        local ust, ad, alt, dgm, f
        if n > 0 then
            local k = math.min(n, TEKRAR)
            ust, ad = "BUGÜN", "Tekrar"
            alt = k .. " kelime  ·  yaklaşık " .. math.max(1, math.ceil(k * 8 / 60)) .. " dakika"
            dgm, f = "Başla", function() tekrar_ac(function() self:tazele() end) end
        elseif sir then
            ust, ad = "SIRADAKİ DERS", sir.ad
            alt = sir.bolum .. (al("sayfa")[sir.ad] and "  ·  yarım kaldı" or "")
            dgm, f = al("sayfa")[sir.ad] and "Devam et" or "Derse başla", function() Ders.goster(sir, self) end
        else
            ust, ad, alt = "BUGÜN", "Hepsi tamam", "Bütün dersler bitti; tekrarların günü gelince burada görünür"
        end
        local kh = px(dgm and 232 or 140)
        self.cerceve[#self.cerceve + 1] = { x, y, en, kh, 14 }
        local ic, ie, yy = x + px(22), en - px(44), y + px(18)
        yy = yy + self:yazi(ust, ic, yy, 14, ie, KOYU):getSize().h + px(4)
        yy = yy + self:yazi(ad, ic, yy, 30, ie):getSize().h + px(2)
        self:yazi(alt, ic, yy, 17, ie, KOYU)
        if dgm then
            self:yer(x, y, en, kh, f)
            self:dugme(ic, y + kh - px(22) - px(60), ie, px(60), dgm, true, f)
        end
        y = y + kh + px(18)
        local function satir(a, b, sag, g)
            local r = self:satir(a, b, sag, g)
            self:cizgi(x, y, en)
            r.ciz(y)
            y = y + r.h
        end
        if n > 0 and sir then satir("Sıradaki ders", sir.ad, "›", function() Ders.goster(sir, self) end) end
        satir("Dersler", "Harfler, kelimeler, sûreler", (al("ozet").ders or 0) .. " / " .. #D.sira, function()
            UIManager:show(Dersler:new{ kapaninca = function() if not self.kapandi then self:tazele() end end }, "partial")
        end)
        local a, b = K().ayir()
        satir("Kelimelerim", "Okurken baktığın kelimeler", #a + #b == 0 and "Boş" or #a .. (#b > 0 and " + " .. #b .. " ✓" or ""), function()
            K().ac(function() if not self.kapandi then self:tazele() end end)
        end)
        -- bu hafta: çalışılan günler dolu
        local hy, w = H - px(104), math.floor(en / 7)
        local bugun = (tonumber(os.date("%w")) + 6) % 7 -- pazartesi 0
        for i = 0, y + px(4) < hy and 6 or -1 do -- yan tutarken yer kalmazsa çizilmez
            local r = px(24)
            local cx = x + i * w + math.floor((w - r) / 2)
            local calisti = al("gun")[os.date("%Y-%m-%d", gun_basi(os.time(), i - bugun) + 43200)]
            if calisti then self.dolgu[#self.dolgu + 1] = { cx, hy, r, r, SIYAH, 12 } else self.cerceve[#self.cerceve + 1] = { cx, hy, r, r, 12 } end
            local g = self:yazi(({ "Pzt", "Sal", "Çar", "Per", "Cum", "Cmt", "Paz" })[i + 1], 0, hy + r + px(4), 14, w, i == bugun and SIYAH or SOLUK)
            self.parca[#self.parca].x = x + i * w + math.floor((w - g:getSize().w) / 2)
        end
        if n == 0 then
            local s = yarin_say()
            if s > 0 then self:yazi("Yarın " .. s .. " kelime sorulacak", x, hy - px(34), 15, en, KOYU) end
        end
    end
    function Ana:cevir() end
    return true
end

local function hazir()
    if lfs.attributes(DERS, "mode") ~= "file" or not K() or not siniflar() then return false end
    return true
end
local function dene(f)
    local ok, hata = pcall(f)
    if not ok then logger.warn("arapça:", hata); UIManager:show(InfoMessage:new{ text = "Arapça dersleri açılamadı:\n" .. tostring(hata) }) end
end

if lfs.attributes(DERS, "mode") == "file" then
    package.loaded["rm_arapca"] = {
        -- 2-listeler.lua: Listelerim'deki kart; ders dosyası açılmadan çizilir
        kart = function(self, x, y, kw, kh)
            self.cerceve[#self.cerceve + 1] = { x, y, kw, kh }
            local ic, en = x + px(15), kw - px(30)
            local L = {}
            pcall(function() L = bekleyen() end)
            local yy = y + px(12)
            yy = yy + self:yazi("Arapça öğreniyorum", ic, yy, 22, en):getSize().h
            local o = al("ozet")
            local alt = #L > 0 and "Bugün " .. math.min(#L, TEKRAR) .. " kelime tekrarı" or o.sirada and "Sıradaki: " .. o.sirada or o.yuz and "Bugünlük tamam" or "İlk derse başla"
            yy = yy + self:yazi(alt, ic, yy, 16, en, KOYU):getSize().h + px(8)
            self:cizgi(ic, yy, en)
            yy = yy + px(8)
            for _, e in ipairs(L) do
                if yy + px(34) > y + kh - px(4) then break end
                local a = self:koy(TextWidget:new{ text = e.a, face = arap(18), padding = 0, max_width = math.floor(en * 0.45), fgcolor = KOYU }, 0, 0)
                local p, s = self.parca[#self.parca], a:getSize()
                p.x, p.y = ic + en - s.w, yy + math.floor((px(34) - s.h) / 2)
                local m = self:yazi(e.m or "", ic, 0, 16, en - s.w - px(10), KOYU)
                self.parca[#self.parca].y = yy + math.floor((px(34) - m:getSize().h) / 2)
                yy = yy + px(36)
            end
            self:yer(x, y, kw, kh, function()
                if not hazir() then return end
                dene(function()
                    UIManager:show(Ana:new{ kapaninca = function()
                        dersler = nil -- bellek: dersler yalnız bu ekran açıkken durur
                        if not self.kapandi then self:tazele() end
                    end }, "partial")
                end)
            end)
        end,
    }
end

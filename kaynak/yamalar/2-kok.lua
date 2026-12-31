-- Kök arama: sözlük penceresindeki "Kök" düğmesi, o kökten gelen kelimeleri ve kökün geçtiği bütün âyetleri gösterir.
-- Kelimelerim'de bir kelimenin kartından da açılır. Veri: koreader/data/kuran_kelime.sqlite (yükleyici/kok_dizini.py üretir).
-- Kapatmak için bu dosyayı silin.
local PENCERE = 7 -- uzun âyette kelimenin iki yanında gösterilen kelime sayısı

local Blitbuffer = require("ffi/blitbuffer")
local ButtonDialog = require("ui/widget/buttondialog")
local DataStorage = require("datastorage")
local Font = require("ui/font")
local InfoMessage = require("ui/widget/infomessage")
local ReaderDictionary = require("apps/reader/modules/readerdictionary")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local function px(n) return require("device").screen:scaleBySize(n) end
local SIYAH = Blitbuffer.COLOR_BLACK
local KOYU = Blitbuffer.COLOR_GRAY_4 or SIYAH
local ARAP_YAZI = "kitap/ScheherazadeNew-Medium.ttf"
local DIZIN = DataStorage:getDataDir() .. "/data/kuran_kelime.sqlite"
local PTF, KA, KB = "\239\191\177", "\239\191\178", "\239\191\179" -- KOReader'ın düz yazıda kalın işaretleri
local SOL = 18
local function arap_yuz(boy) return Font:getFace(ARAP_YAZI, boy) or Font:getFace("cfont", boy) end

-- 1) Veri ---------------------------------------------------------------------------------------------
local function sorgula(sql, sutun, ...)
    local db = require("lua-ljsqlite3/init").open(DIZIN, "ro")
    local deger = { ... }
    local ok, t = pcall(function()
        local st, t = db:prepare(sql), {}
        if #deger > 0 then st:bind(unpack(deger)) end
        local r = st:step()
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
local tablo_var -- eski veri dosyasında kök tabloları yoktur
local function hazir()
    if tablo_var == nil then
        tablo_var = false
        if lfs.attributes(DIZIN, "mode") == "file" then
            local ok, r = pcall(sorgula, "SELECT count(*) FROM sqlite_master WHERE name = 'kok_yer';", 1)
            tablo_var = ok and r[1] ~= nil and r[1][1] == 1
        end
    end
    return tablo_var
end
local function kok_al(k) -- { no, k Arapça, o okunuş, n kaç kez, ay kaç âyet, g gizli yüzü }
    local r = sorgula("SELECT no, k, o, n, ay, g FROM kok WHERE k = ?;", 6, k)[1]
    return r and { no = r[1], k = r[2], o = r[3], n = r[4], ay = r[5], g = r[6] }
end
-- sözlük maddesindeki kök: "Kök: ر ح م (r-h-m)" satırı ya da kök maddesinin başlığı
local function tanimdaki(d)
    if type(d) ~= "string" then return end
    d = d:gsub(PTF, ""):gsub(KA, ""):gsub(KB, "")
    return d:match("\nKök: ([^\n%(]-) %(") or d:find("\nKÖK ", 1, true) and d:match("([\216-\219][^\n%(]-) %([^\n]*\nKÖK ") or nil
end

local sureler
local function sure_ad(no)
    if not sureler then
        sureler = {}
        for _, r in ipairs(sorgula("SELECT no, ad FROM sure;", 2)) do sureler[r[1]] = r[2] end
    end
    return sureler[no] or "?"
end

-- 2) Ekranlar -----------------------------------------------------------------------------------------
local sozluk_kapat -- kök sözlük penceresinden açıldıysa onu kapatan işlev
local function hepsini_kapat() -- kitap açılmadan önce: kök ekranları, altlarındaki Listelerim ekranları ve sözlük
    local t = {}
    for _, x in ipairs(UIManager._window_stack) do
        local w = x.widget
        if w and w.saat_yeri and w.kapat and w.yerler then t[#t + 1] = w end -- 2-listeler.lua'nın ekranları
    end
    for i = #t, 1, -1 do
        t[i].kapaninca = nil
        if not t[i].kapandi then t[i]:kapat() end
    end
    local f = sozluk_kapat
    sozluk_kapat = nil
    if f then f() end
end
local function goster(w) UIManager:show(w, "partial") end
local function okuyucu()
    local RU = package.loaded["apps/reader/readerui"]
    local ui = RU and RU.instance
    return ui and ui.document and ui or nil
end

local Kok, Ayetler, Sureler
local function siniflar()
    if Kok then return true end
    local Ekran = package.loaded["rm_ekran"]
    if not Ekran then return false end

    local function kutu(m, yuz, en, renk, satir, hiza)
        return TextBoxWidget:new{ text = m, face = yuz, width = en, alignment = hiza or "left", alignment_strict = hiza and true or nil, para_direction_rtl = hiza == "right" or nil, fgcolor = renk, line_height = hiza == "right" and 0.6 or 0.25,
            height = math.floor(yuz.size * (hiza == "right" and 1.65 or 1.3) * satir), height_adjust = true, height_overflow_show_ellipsis = true }
    end
    local function sagda(self, a, boy, y, h) -- sağa yaslı Arapça; h verilirse o yükseklikte ortalanır
        local w = self:koy(TextWidget:new{ text = a, face = arap_yuz(boy), padding = 0, max_width = math.floor(self.dimen.w * 0.42) }, 0, 0)
        local p, s = self.parca[#self.parca], w:getSize()
        p.x, p.y = self.dimen.w - px(SOL) - s.w, h and y + math.floor((h - s.h) / 2) or y
        return p.x
    end

    -- kökün kelimeleri
    Kok = Ekran:extend{}
    function Kok:kur()
        self:bosalt()
        local k, W, sol = self.kok, self.dimen.w, px(SOL)
        self.kelimeler = self.kelimeler or sorgula("SELECT no, a, o, m, n FROM kok_madde WHERE kok = ? ORDER BY no;", 5, k.no)
        self:ust(k.o .. " kökü", "Kur'an'da " .. k.n .. " kez  ·  " .. #self.kelimeler .. " kelime")
        sagda(self, k.k, 36, px(52), px(62))
        local y0 = px(122)
        if k.g then
            local g = self:koy(kutu("Kökün gizli yüzü: " .. k.g, Font:getFace("cfont", 17), W - 2 * sol, KOYU, 3), sol, y0)
            y0 = y0 + g:getSize().h + px(4)
        end
        local t = { self:satir("Bütün âyetler", nil, tostring(k.ay), function() goster(Ayetler:new{ kok = k }) end), self:ara_baslik("BU KÖKTEN GELEN KELİMELER") }
        for _, r in ipairs(self.kelimeler) do
            local m = { no = r[1], a = r[2], o = r[3], m = r[4], n = r[5] }
            local h = px(66)
            t[#t + 1] = { h = h, ciz = function(y)
                local en = sagda(self, m.a, 30, y, h) - sol - px(12)
                local a = self:yazi(m.m, sol, 0, 21, en)
                local pa = self.parca[#self.parca]
                local b = self:yazi(m.o .. "  ·  " .. m.n .. " kez", sol, 0, 15, en, KOYU)
                local pb = self.parca[#self.parca]
                pa.y = y + math.floor((h - a:getSize().h - b:getSize().h) / 2)
                pb.y = pa.y + a:getSize().h
                self:cizgi(sol, y + h - math.max(1, px(0.5)), W - 2 * sol)
                self:yer(0, y, W, h, function() goster(Ayetler:new{ kok = k, madde = m }) end)
            end }
        end
        self:sayfa_no(self:dok(t, y0, self.dimen.h - px(38)), true)
    end

    -- âyetler: kaç satır tutacakları önceden bilinmez; sayfa, ilk âyetin sırasından ileri ya da sondan geri doldurulur
    Ayetler = Ekran:extend{}
    local function yukle(self)
        local L = {}
        local sql = "SELECT s, a, p, o, m FROM kok_yer WHERE kok = ?" .. (self.madde and " AND md = ?" or "") .. " ORDER BY s, a, p;"
        local R = self.madde and sorgula(sql, 5, self.kok.no, self.madde.no) or sorgula(sql, 5, self.kok.no)
        for _, r in ipairs(R) do
            local e = L[#L]
            if not e or e.s ~= r[1] or e.a ~= r[2] then e = { s = r[1], a = r[2] }; L[#L + 1] = e end
            e[#e + 1] = { p = r[3], o = r[4], m = r[5] }
        end
        self.L, self.kez = L, #R
    end
    local function metin(e) -- âyet ve sade cümlesi
        local r = sorgula("SELECT y.t, m.t FROM ayet y LEFT JOIN meal m ON m.s = y.s AND m.a = y.a WHERE y.s = ? AND y.a = ?;", 2, e.s, e.a)[1]
        return r and r[1] or "", r and r[2] or ""
    end
    local function parcala(t, e) -- kökten kelimeler kalın; uzun âyette yalnız kelimenin çevresi
        local K, kalin = {}, {}
        for s in t:gmatch("%S+") do K[#K + 1] = s end
        for _, x in ipairs(e) do kalin[x.p + 1] = true end
        local a, b = 1, #K
        if #K > 2 * PENCERE + 6 then
            a = math.max(1, e[1].p + 1 - PENCERE)
            b = math.min(#K, a + 2 * PENCERE)
            a = math.max(1, b - 2 * PENCERE)
        end
        local c = {}
        for i = a, b do c[#c + 1] = kalin[i] and KA .. K[i] .. KB or K[i] end
        return PTF .. (a > 1 and "… " or "") .. table.concat(c, " ") .. (b < #K and " …" or "")
    end
    local function harf_dizisi(s) local t = {}; for c in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do t[#t + 1] = c end; return t end
    local function cumle(m, e) -- uzun mealde kelimenin karşılığının geçtiği cümleden başla
        if #harf_dizisi(m) < 170 then return m end
        local C = {}
        for c in (m .. " "):gmatch("(.-[%.%?!:;])%s+") do C[#C + 1] = c end
        for w in e[1].m:gmatch("%S+") do
            local h = harf_dizisi(w)
            local ara = #h >= 4 and table.concat(h, "", 2, math.min(5, #h)) -- baş harf büyük olabilir
            for i = 1, ara and #C or 0 do
                if C[i]:find(ara, 1, true) then return (i > 1 and "… " or "") .. table.concat(C, " ", i) end
            end
        end
        return m
    end
    local function ayet_satiri(self, i)
        local e, en, sol = self.L[i], self.dimen.w - 2 * px(SOL), px(SOL)
        local t, m = metin(e)
        local o = {}
        for _, x in ipairs(e) do
            local y = x.o .. ": " .. x.m
            if #o < 4 and o[#o] ~= y then o[#o + 1] = y end
        end
        local w1 = kutu(PTF .. KA .. sure_ad(e.s) .. " " .. e.a .. KB .. "  ·  " .. table.concat(o, "  ·  "), Font:getFace("cfont", 17), en, SIYAH, 2)
        local w2 = kutu(parcala(t, e), arap_yuz(25), en, SIYAH, 3, "right")
        local w3 = m ~= "" and kutu(cumle(m, e), Font:getFace("cfont", 17), en, KOYU, 3) or nil
        local parca, h = { w1, w2, w3 }, px(8)
        local yerler = {}
        for j, w in ipairs(parca) do yerler[j] = h; h = h + w:getSize().h + px(4) end
        h = h + px(4)
        return { h = h, birak = function() for _, w in ipairs(parca) do w:free() end end, ciz = function(y)
            for j, w in ipairs(parca) do self:koy(w, sol, y + yerler[j]) end
            self:cizgi(sol, y + h - math.max(1, px(0.5)), en)
            self:yer(0, y, self.dimen.w, h, function() self:pencere(e, t, m) end)
        end }
    end
    function Ayetler:kur()
        self:bosalt()
        if not self.L then yukle(self); self.bas = 1 end
        local L, y0 = self.L, px(118)
        local m = self.madde
        self:ust(m and m.o .. ": " .. m.m or self.kok.o .. " kökü", self.kez .. " kez  ·  " .. #L .. " âyet")
        self.parca[#self.parca - 1].w:setMaxWidth(math.floor(self.dimen.w * 0.6))
        sagda(self, m and m.a or self.kok.k, 34, px(52), px(62))
        local cok = L[1].s ~= L[#L].s
        local y1 = self.dimen.h - px(38) - (cok and px(70) or 0)
        local S, dolu = {}, 0
        local function koy(i, basa)
            local s = ayet_satiri(self, i)
            if #S > 0 and dolu + s.h > y1 - y0 then s.birak(); return false end
            dolu = dolu + s.h
            if basa then table.insert(S, 1, s) else S[#S + 1] = s end
            return true
        end
        if self.geriye then -- önceki sayfa: son âyetten yukarı doğru
            local i = self.geriye
            self.geriye = nil
            self.son = i
            while i >= 1 and koy(i, true) do i = i - 1 end
            self.bas = i + 1
        else
            self.son = self.bas - 1
        end
        while self.son < #L and koy(self.son + 1) do self.son = self.son + 1 end
        local y = y0
        for _, s in ipairs(S) do s.ciz(y); y = y + s.h end
        self.sayfa, self.kac = self.bas, #L -- sağa kaydırma ilk sayfada geri götürür (2-listeler.lua)
        if self.bas > 1 or self.son < #L then
            local W, yy = self.dimen.w, self.dimen.h - px(cok and 70 or 0) - px(34)
            local w = self:yazi((self.bas == self.son and self.bas or self.bas .. "-" .. self.son) .. " / " .. #L, 0, 0, 16)
            local p = self.parca[#self.parca]
            p.x, p.y = math.floor((W - w:getSize().w) / 2), yy + px(5)
            self:yer(0, yy, math.floor(W / 2), px(34), function() self:cevir(-1) end)
            self:yer(math.floor(W / 2), yy, math.ceil(W / 2), px(34), function() self:cevir(1) end)
        end
        if cok then self:alt{ { "Sure seç", function() goster(Sureler:new{ ust_ekran = self }) end } } end
    end
    function Ayetler:cevir(n)
        if n > 0 and self.son < #self.L then self.bas = self.son + 1
        elseif n < 0 and self.bas > 1 then self.geriye = self.bas - 1
        else return end
        self:tazele()
    end
    function Ayetler:pencere(e, t, m)
        local oku = { text = "Âyetin tamamını oku", callback = function()
            UIManager:show(require("ui/widget/textviewer"):new{ title = sure_ad(e.s) .. " " .. e.a, text = t .. "\n\n" .. m })
        end }
        local a = package.loaded["rm_ayet"] -- 2-tefsir.lua: tefsirlerde aç, notlarım, not yaz
        if a and a.pencere and lfs.attributes(a.dizin, "mode") == "file" then
            return a.pencere(okuyucu(), e.s, e.a, { ek = oku, once = hepsini_kapat })
        end
        oku.callback()
    end

    Sureler = Ekran:extend{}
    function Sureler:kur()
        self:bosalt()
        local A, G, t = self.ust_ekran, {}, {}
        for i, e in ipairs(A.L) do
            local g = G[#G]
            if not g or g.s ~= e.s then g = { s = e.s, ilk = i, say = 0 }; G[#G + 1] = g end
            g.say = g.say + 1
        end
        for i, g in ipairs(G) do
            t[i] = self:satir(g.s .. "  " .. sure_ad(g.s), nil, g.say .. " âyet", function()
                self:kapat()
                A.bas = g.ilk
                A:tazele()
            end)
        end
        self:ust("Sure seç", #G .. " surede geçiyor")
        self:sayfa_no(self:dok(t, px(118), self.dimen.h - px(38)), true)
    end
    return true
end

-- 3) Açılış -------------------------------------------------------------------------------------------
local function ac(k, alttaki) -- alttaki: kitap açılırken kapatılacak sözlük penceresi
    local ok, hata = pcall(function()
        if not hazir() or not siniflar() then return end
        local r = kok_al(k)
        if not r then return end
        sozluk_kapat = alttaki
        goster(Kok:new{ kok = r })
    end)
    if not ok then
        logger.warn("kök:", hata)
        UIManager:show(InfoMessage:new{ text = "Kök açılamadı:\n" .. tostring(hata) })
    end
end
local function kokler(pencere) -- önce görünen madde; o bir özet ise bütün sonuçların kökleri
    local k = tanimdaki(pencere.definition)
    if k then return { k } end
    local t, var = {}, {}
    for _, r in ipairs(pencere.results or {}) do
        k = tanimdaki(r.definition)
        if k and not var[k] then var[k] = true; t[#t + 1] = k end
    end
    return t
end
local function dugme(pencere)
    local K = kokler(pencere)
    local function alttaki() if pencere.onHoldClose then pencere:onHoldClose() else pencere:onClose() end end
    if #K == 1 then return ac(K[1], alttaki) end
    local d
    local b, satir = {}, {}
    for _, k in ipairs(K) do
        local r = kok_al(k)
        if r then
            satir[#satir + 1] = { text = r.k .. "  (" .. r.o .. ")", callback = function() UIManager:close(d); ac(k, alttaki) end }
            if #satir == 2 then b[#b + 1] = satir; satir = {} end
        end
    end
    if #satir > 0 then b[#b + 1] = satir end
    b[#b + 1] = { { text = "Kapat", id = "close", callback = function() UIManager:close(d) end } }
    d = ButtonDialog:new{ title = "Hangi kök?", title_align = "center", buttons = b }
    UIManager:show(d)
end
local init = ReaderDictionary.init
function ReaderDictionary:init(...)
    local sonuc = init(self, ...)
    local ok, hata = pcall(function()
        self:addToDictButtons({
            id = "rm_kok", text = "Kök", conditional = true, row_group = "rm", -- 2-tefsir.lua'nın düğmesiyle yan yana
            show_func = function(pencere)
                local iyi, var = pcall(function() return not pencere.is_wiki and hazir() and #kokler(pencere) > 0 end)
                return iyi and var or false
            end,
            callback = function(pencere)
                local iyi, h = pcall(dugme, pencere)
                if not iyi then logger.warn("kök:", h) end
            end,
        })
    end)
    if not ok then logger.warn("kök düğmesi kurulamadı:", hata) end
    return sonuc
end

package.loaded["rm_kok"] = { -- 2-kelimelerim.lua: kelimenin kartından
    ac = ac,
    bul = function(a, o) -- sözlük maddesinin kökü; aynı yazılan iki kelimede okunuşu tutan
        local ok, r = pcall(function()
            return hazir() and sorgula("SELECT k.k, k.o FROM kok_madde m JOIN kok k ON k.no = m.kok WHERE m.a = ? ORDER BY k.o = ? DESC, m.n DESC LIMIT 1;", 2, a, o or "")[1]
        end)
        if ok and r then return r[1], r[2] end
    end,
}

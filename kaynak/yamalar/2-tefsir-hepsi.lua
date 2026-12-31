-- Bir âyetin bütün tefsirleri tek ekranda, alt alta: üstte âyet, okunuşu ve anlamı; altında her tefsirin o âyet için dedikleri.
-- Yeri: "Tefsir" penceresinin ilk düğmesi. Metin, arama dizininden okunur (.adds/arama/kitaplar.sqlite); kitap açılmaz, beklenmez.
-- Kapatmak için bu dosyayı silin.
local ILK, EK = 900, 4000 -- önce gösterilen ve "devamı"nda eklenen yaklaşık harf sayısı
local AYET, METIN = "/mnt/onboard/.adds/arama/ayetler.sqlite", "/mnt/onboard/.adds/arama/kitaplar.sqlite"

local Blitbuffer = require("ffi/blitbuffer")
local DataStorage = require("datastorage")
local Font = require("ui/font")
local InfoMessage = require("ui/widget/infomessage")
local TextBoxWidget = require("ui/widget/textboxwidget")
local UIManager = require("ui/uimanager")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local function px(n) return require("device").screen:scaleBySize(n) end
local SIYAH = Blitbuffer.COLOR_BLACK
local KOYU = Blitbuffer.COLOR_GRAY_4 or SIYAH
local KELIME = DataStorage:getDataDir() .. "/data/kuran_kelime.sqlite"
local ARAP_YAZI = "kitap/ScheherazadeNew-Medium.ttf"
local SOL, ALT = 18, 38
local function var(yol) return lfs.attributes(yol, "mode") == "file" end

-- 1) Metin ----------------------------------------------------------------------------------------------
local function satirlar(db, sutun, sql, ...) -- sayılar metnin içine yazılır
    local st, t = db:prepare(string.format(sql, ...)), {}
    local r = st:step()
    while r do
        local s = {}
        for i = 1, sutun do s[i] = type(r[i]) == "cdata" and tonumber(r[i]) or r[i] end
        t[#t + 1] = s
        r = st:step()
    end
    st:close()
    return t
end
local function arapca_mi(s) -- harflerin çoğu Arapça mı
    local _, a = s:gsub("[\216-\219][\128-\191]", "")
    local _, l = s:gsub("[%a]", "")
    return a > l
end
local function okunus_mu(s) return s:find("%(%d+%)%s*$") ~= nil or s:find("^%d+ — ") ~= nil end
-- bir işaretin sonu: sonraki işaret ya da sonraki sure
local function aralik(db, kitap, parca, no)
    local s = satirlar(db, 2, "SELECT parca, no FROM isaret WHERE kitap = %d AND parca >= %d AND no > %d ORDER BY parca, no LIMIT 1;", kitap, parca, no)[1]
    local b = satirlar(db, 1, "SELECT no FROM bolum WHERE kitap = %d AND no > %d ORDER BY no LIMIT 1;", kitap, no)[1]
    return s and s[2] or no + 400, s and s[1], b and b[1]
end
-- işaretten sonraki satırlar: { meal, açıklama satırları, okunuş }
local function ayikla(L, ayet, kessaf)
    local meal, t, okunus = nil, {}, nil
    local basta = true
    for _, s in ipairs(L) do
        local n = tonumber(s:match("^[“\"]?(%d+)%s*[%.,%-–]"))
        if s:find("Cilt · s%.") or s:find("^%(%S+, [%d%-]+%)%.?$") or s:find("^Tefsiri:?$") then -- sayfa ve kaynak satırı
        elseif arapca_mi(s) and (basta or kessaf) then -- âyetin kendisi; Keşşâf'ta her paragrafın Arapça aslı
        elseif basta and okunus_mu(s) and #t == 0 then okunus = okunus or s
        elseif basta and #t == 0 and (n and n <= 286 or s:find("^“") and not meal) and #s < 1500 then -- mealler
            if n == ayet or not n then meal = meal or s end
        elseif basta and #s < 90 and not s:find("[%.:;!%?”]$") then -- ara başlık
        else
            basta = false
            t[#t + 1] = s
        end
    end
    return meal, t, okunus
end
local function uzunluk(t) local n = 0; for _, s in ipairs(t) do n = n + #s end return n end

local function tefsir_al(A, M, k, sure, ayet)
    local no_k = satirlar(M, 1, "SELECT id FROM kitap WHERE acilan = '%s' OR yol = '%s' LIMIT 1;", (k.acilan:gsub("'", "''")), (k.yol:gsub("'", "''")))[1]
    if not no_k then return end
    local taban = no_k[1] * 1048576
    local function oku(a, b)
        local t = {}
        for i, r in ipairs(satirlar(M, 1, "SELECT yazi FROM metin WHERE id > %d AND id <= %d ORDER BY id;", taban + a, taban + b)) do t[i] = r[1] end
        return t
    end
    local kessaf = k.yol:find("Kessaf", 1, true) ~= nil
    local I = satirlar(A, 4, "SELECT parca, no, yer, adet FROM isaret WHERE kitap = %d AND sure = %d AND ayet = %d ORDER BY adet, no;", k.id, sure, ayet)
    if #I == 0 then -- âyet ayrıca yazılmamış: birlikte açıklandığı önceki âyet
        local o = satirlar(A, 5, "SELECT parca, no, yer, adet, ayet FROM isaret WHERE kitap = %d AND sure = %d AND ayet < %d ORDER BY ayet DESC, adet LIMIT 1;", k.id, sure, ayet)[1]
        if not o then return end
        I = { o }
    end
    local en
    for _, i in ipairs(I) do
        if en and i[4] > en.adet and uzunluk(en.t) > 80 then break end -- yalnız bu âyeti anlatan yer önce gelir
        local son, sp, bol = aralik(A, k.id, i[1], i[2])
        if bol then son = math.min(son, bol) end
        local meal, t, okunus = ayikla(oku(i[2], son), ayet, kessaf)
        local e = { meal = meal, t = t, okunus = i[4] == 1 and okunus or nil, adet = i[4], yer = i[3], no = i[2], son = son, sp = sp, bol = bol, ilk = ayet, sonuncu = ayet }
        if not en or uzunluk(t) > uzunluk(en.t) then
            e.meal = e.meal or en and en.meal
            en = e
        end
    end
    if en.adet > 1 then -- tek başlıkta birkaç âyet
        local g = satirlar(A, 2, "SELECT min(ayet), max(ayet) FROM isaret WHERE kitap = %d AND parca = %d AND no = %d AND sure = %d;", k.id, tonumber(en.yer:match("^%d+")), en.no, sure)[1]
        if g then en.ilk, en.sonuncu = g[1], g[2] end
    end
    -- âyetler art arda yazılmış, açıklama sonuncunun ardında
    local no, parca, bol = en.son, en.sp, en.bol
    local adim = 0
    while uzunluk(en.t) < 80 and parca and (not bol or no < bol) and adim < 40 do
        adim = adim + 1
        local y = satirlar(A, 3, "SELECT sure, max(ayet), min(yer) FROM isaret WHERE kitap = %d AND parca = %d AND no = %d GROUP BY sure ORDER BY sure LIMIT 1;", k.id, parca, no)[1]
        if not y or y[1] ~= sure or y[2] < ayet then break end
        local son, sp, b = aralik(A, k.id, parca, no)
        if b then son = math.min(son, b) end
        local _, t = ayikla(oku(no, son), y[2], kessaf)
        en.sonuncu, en.yer2 = math.max(en.sonuncu, y[2]), y[3]
        en.t, no, parca, bol = t, son, sp, b
    end
    if uzunluk(en.t) == 0 and not en.meal then return end
    return en
end

local function hepsini_al(sure, ayet)
    local L, bas = {}, {}
    local SQ = require("lua-ljsqlite3/init")
    local A, M = SQ.open(AYET, "ro"), SQ.open(METIN, "ro")
    local ok, hata = pcall(function()
        bas.ad = satirlar(A, 1, "SELECT ad FROM sure WHERE no = %d;", sure)[1][1]
        for _, r in ipairs(satirlar(A, 5, "SELECT id, kisa, acilan, yol, satir FROM kitap WHERE sira IS NOT NULL AND kisa NOT LIKE '%%meal%%' ORDER BY sira;")) do
            local k = { id = r[1], ad = r[2], acilan = r[3], yol = r[4], satir = r[5] }
            if var(k.acilan) or var(k.yol) then
                local iyi, e = pcall(tefsir_al, A, M, k, sure, ayet)
                if not iyi then logger.warn("tefsirler, " .. k.ad .. ":", e)
                elseif e then
                    e.k, e.sinir = k, ILK
                    bas.okunus = bas.okunus or e.okunus
                    L[#L + 1] = e
                end
            end
        end
    end)
    A:close(); M:close()
    if not ok then error(hata, 0) end
    if var(KELIME) then
        local db = SQ.open(KELIME, "ro")
        pcall(function()
            local r = satirlar(db, 2, "SELECT y.t, m.t FROM ayet y LEFT JOIN meal m ON m.s = y.s AND m.a = y.a WHERE y.s = %d AND y.a = %d;", sure, ayet)[1]
            if r then bas.arap, bas.meal = r[1], r[2] end
        end)
        db:close()
    end
    return L, bas
end

-- 2) Ekran ------------------------------------------------------------------------------------------------
local Sayfa
local function sinif()
    if Sayfa then return Sayfa end
    local Ekran = package.loaded["rm_ekran"] -- 2-listeler.lua
    if not Ekran then return end
    Sayfa = Ekran:extend{ name = "rm_tefsir_hepsi" }
    local function yuz(boy, arap) return arap and Font:getFace(ARAP_YAZI, boy) or Font:getFace("cfont", boy) end
    -- paragrafı satırlarına ayır; sayfa sonunda bölünebilsin
    function Sayfa:yaz(t, boy, o)
        o = o or {}
        local f, en = yuz(boy, o.arap), self.dimen.w - 2 * px(SOL)
        local function kutu(m)
            return TextBoxWidget:new{ text = m, face = f, width = en, fgcolor = o.renk or SIYAH, bold = o.kalin, line_height = o.arap and 0.6 or 0.3,
                alignment = o.arap and "right" or "left", alignment_strict = o.arap and true or nil, para_direction_rtl = o.arap and true or nil }
        end
        local w = kutu(t)
        local h, V, X = w:getLineHeight(), w.vertical_string_list, w._xtext
        local n = #V
        local parca = {}
        for i = 1, n do parca[i] = (X:getText(V[i].offset, V[i].end_offset or V[i].offset):gsub("%s+$", "")) end
        w:free()
        local i = 1
        while i <= n do
            local sigan = math.floor((self.y1 - self.y) / h)
            if sigan < 1 or n - i + 1 > sigan and sigan < 2 and self.y > self.y0 then self:yeni_sayfa()
            else
                local son = math.min(n, i + sigan - 1)
                local metin = table.concat(parca, " ", i, son):gsub("  +", " ")
                self:ekle(h * (son - i + 1), function(y) self:koy(kutu(metin), px(SOL), y) end)
                i = son + 1
                if i <= n then self:yeni_sayfa() end
            end
        end
        self.y = self.y + px(o.ara or 7)
    end
    function Sayfa:yeni_sayfa() self.S[#self.S + 1] = {}; self.y = self.y0 end
    function Sayfa:ekle(h, ciz)
        if self.y + h > self.y1 and self.y > self.y0 then self:yeni_sayfa() end
        local s = self.S[#self.S]
        s[#s + 1] = { y = self.y, ciz = ciz }
        self.y = self.y + h
    end
    function Sayfa:dus(ad) return ad:match("^(.-)%s*%(") or ad end
    function Sayfa:diz() -- bütün sayfaları hazırla
        local W, sol = self.dimen.w, px(SOL)
        self.S, self.y0, self.y1 = { {} }, px(120), self.dimen.h - px(ALT)
        self.y = self.y0
        local b = self.bas
        if b.arap then self:yaz(b.arap, 28, { arap = true, ara = 4 }) end
        if b.okunus then self:yaz((b.okunus:gsub("%s*%(%d+%)%s*$", "")), 16, { renk = KOYU }) end
        if b.meal and b.meal ~= "" then self:yaz(b.meal, 20, { kalin = true, ara = 10 }) end
        for _, e in ipairs(self.L) do
            if self.y + px(150) > self.y1 then self:yeni_sayfa() end
            local kac = e.sonuncu > e.ilk and e.ilk .. "-" .. e.sonuncu .. ". âyetler birlikte" or nil
            e.basta = #self.S
            self:ekle(px(kac and 66 or 52), function(y) -- tefsirin adı; dokununca kitap açılır
                self:cizgi(sol, y + px(2), W - 2 * sol, SIYAH, math.max(1, px(1)))
                local r = self:yazi("Kitapta aç ›", 0, y + px(16), 16, nil, KOYU)
                local p = self.parca[#self.parca]
                p.x = W - sol - r:getSize().w
                self:koy(require("ui/widget/textwidget"):new{ text = e.k.ad, face = Font:getFace("cfont", 21), bold = true, padding = 0, max_width = p.x - sol - px(10) }, sol, y + px(11))
                if kac then self:yazi(kac, sol, y + px(40), 14, W - 2 * sol, KOYU) end
                self:yer(0, y + px(4), W, px(kac and 60 or 46), function() self:ac(e) end)
            end)
            if e.meal then self:yaz(e.meal, 18, { renk = KOYU }) end
            local dolu, kaldi = 0, false
            for _, s in ipairs(e.t) do
                if dolu >= e.sinir then kaldi = true; break end
                local yer = e.sinir - dolu
                if #s > yer + 500 then -- uzun paragraf: cümle sonunda kes
                    local a, son = s:sub(1, yer + 500), nil
                    for c in a:sub(1):gmatch("()[%.!%?][”\"%)]*%s") do if not son or c <= yer + 300 then son = c end end
                    s = son and s:sub(1, son) or (a:match("^(.*)%s") or a)
                    self:yaz(s, 18)
                    kaldi = true
                    break
                end
                self:yaz(s, 18)
                dolu = dolu + #s
            end
            if #e.t == 0 then self:yaz("Bu âyet için ayrıca bir açıklama yok.", 16, { renk = KOYU }) end
            if kaldi then
                self:ekle(px(46), function(y)
                    local w = self:yazi("Devamını göster", 0, 0, 17)
                    local p, s = self.parca[#self.parca], w:getSize()
                    p.x, p.y = math.floor((W - s.w) / 2), y + math.floor((px(40) - s.h) / 2)
                    local en = s.w + px(44)
                    self.dolgu[#self.dolgu + 1] = { math.floor((W - en) / 2), y, en, px(40), Blitbuffer.COLOR_GRAY_E or Blitbuffer.COLOR_LIGHT_GRAY, 20 }
                    self:yer(math.floor((W - en) / 2) - px(20), y, en + px(40), px(40), function()
                        e.sinir = e.sinir + EK
                        self.S = nil
                        self:tazele()
                    end)
                end)
            end
            self.y = self.y + px(8)
        end
        while #self.S > 1 and #self.S[#self.S] == 0 do self.S[#self.S] = nil end
    end
    function Sayfa:kur()
        self:bosalt()
        if not self.S then self:diz() end
        self:ust(self.bas.ad .. " " .. self.ayet, #self.L .. " tefsir, alt alta")
        self.sayfa = math.max(1, math.min(self.sayfa, #self.S))
        for _, s in ipairs(self.S[self.sayfa]) do s.ciz(s.y) end
        self:sayfa_no(#self.S, true)
    end
    function Sayfa:ac(e)
        self:kapat()
        self.git(e.k, e.yer2 or e.yer, e.no)
    end
    return Sayfa
end

-- git(k, yer, no): kitabı o yerde açar (2-tefsir.lua)
package.loaded["rm_tefsir_hepsi"] = {
    var = function() return var(AYET) and var(METIN) and package.loaded["rm_ekran"] ~= nil end,
    al = hepsini_al,
    ac = function(sure, ayet, git)
        local ok, hata = pcall(function()
            local S = sinif()
            local L, bas = hepsini_al(sure, ayet)
            if #L == 0 then return UIManager:show(InfoMessage:new{ text = "Bu âyet için tefsirlerde bir açıklama bulunamadı." }) end
            UIManager:show(S:new{ L = L, bas = bas, ayet = ayet, git = git }, "ui")
        end)
        if not ok then
            logger.warn("tefsirler:", hata)
            UIManager:show(InfoMessage:new{ text = "Tefsirler açılamadı:\n" .. tostring(hata) })
        end
    end,
}

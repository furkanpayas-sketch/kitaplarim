-- Kelime oyunu ve Tefsir yarışması: soru, harf kutuları, "Harf al". Listelerim'de iki satır. Sorular 2-a-yarisma-soru.lua'da.
-- Her harf 100 puan, alınan her harf 100 düşürür. Oyun yarıda bırakılınca kaldığı yerden sürer (settings/rm_yarisma.lua). Kapatmak için iki dosyayı silin.
local Blitbuffer = require("ffi/blitbuffer")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local function px(n) return require("device").screen:scaleBySize(n) end
local SIYAH, BEYAZ = Blitbuffer.COLOR_BLACK, Blitbuffer.COLOR_WHITE
local KOYU = Blitbuffer.COLOR_GRAY_4 or SIYAH
local GRI = Blitbuffer.COLOR_GRAY_D or Blitbuffer.COLOR_GRAY
local OYUN = { { id = "kelime", ad = "Kelime oyunu" }, { id = "tefsir", ad = "Tefsir yarışması" } }
local SIRA = { "ERTYUIOPĞÜ", "ASDFGHJKLŞİ", "ZCVBNMÖÇ" }
local BOYLAR = { 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10 } -- 14 soru, gittikçe uzun
local BUYUK = { ["â"] = "A", ["î"] = "İ", ["û"] = "U", ["Â"] = "A", ["Î"] = "İ", ["Û"] = "U", ["ç"] = "Ç", ["ğ"] = "Ğ", ["ı"] = "I", ["i"] = "İ",
    ["ö"] = "Ö", ["ş"] = "Ş", ["ü"] = "Ü", [" "] = "", ["’"] = "", ["'"] = "", ["-"] = "" }

local function harfler(t) -- "Ebû Leheb" -> { "E", "B", "U", ... }
    local L = {}
    for h in t:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        h = BUYUK[h] or h:upper()
        if h ~= "" then L[#L + 1] = h end
    end
    return L
end
local sorular = {}
local function oku(id) -- { [KELİME] = { ad, soru, yer, L } }, { [boy] = { KELİME… } }
    if sorular[id] then return sorular[id][1], sorular[id][2] end
    local S, B = {}, {}
    for l in ((package.loaded["rm_yarisma_soru"] or {})[id] or ""):gmatch("[^\n]+") do
        local ad, soru, yer = l:match("^([^|]+)|([^|]+)|?(.*)$")
        if ad then
            local L = harfler(ad)
            local k = table.concat(L)
            S[k] = { ad = ad, soru = soru, yer = yer ~= "" and yer or nil, L = L }
            B[#L] = B[#L] or {}
            table.insert(B[#L], k)
        end
    end
    sorular[id] = { S, B }
    return S, B
end
local dosya
local function kayit(id) -- { en, oyun, sorulan, d = süren oyun }
    dosya = dosya or require("luasettings"):open(require("datastorage"):getSettingsDir() .. "/rm_yarisma.lua")
    local k = dosya:readSetting(id)
    if type(k) ~= "table" then k = {}; dosya:saveSetting(id, k) end
    k.sorulan = k.sorulan or {}
    local S = oku(id)
    local d = k.d
    if d then -- sorular yenilenmiş ya da dosya bozulmuşsa o oyun bırakılır
        local ok = type(d.sira) == "table" and type(d.no) == "number" and type(d.acik) == "table" and type(d.yaz) == "table" and d.sira[d.no]
        for _, s in ipairs(ok and d.sira or {}) do if not S[s] then ok = false end end
        if not ok then k.d = nil end
    end
    return k
end
local function sakla() if dosya then dosya:flush() end end
local function bin(n) -- 1900 -> 1.900
    local t = tostring(n)
    return #t > 3 and t:sub(1, -4) .. "." .. t:sub(-3) or t
end
local function yeni(id)
    local k, _, B = kayit(id), oku(id)
    math.randomseed(os.time())
    local sira, bu = {}, {}
    for _, boy in ipairs(BOYLAR) do
        local L = {}
        local function topla() for _, s in ipairs(B[boy] or {}) do if not k.sorulan[s] and not bu[s] then L[#L + 1] = s end end end
        topla()
        if #L == 0 then -- bu boyda hepsi soruldu: baştan
            for _, s in ipairs(B[boy] or {}) do k.sorulan[s] = nil end
            topla()
        end
        if #L > 0 then
            local s = L[math.random(#L)]
            sira[#sira + 1], bu[s] = s, true
        end
    end
    k.d = { sira = sira, no = 1, toplam = 0, bildi = 0, acik = {}, yaz = {} }
    sakla()
    return k
end

local Yarisma
local function sinif()
    if Yarisma then return Yarisma end
    local Ekran = package.loaded["rm_ekran"] -- 2-listeler.lua
    if not Ekran then return end
    local TextBoxWidget = require("ui/widget/textboxwidget")
    Yarisma = Ekran:extend{ name = "rm_yarisma" }
    function Yarisma:orta(t, x, y, en, h, boy, renk, kalin)
        local w = self:yazi(t, 0, 0, boy, en, renk, kalin)
        local p, s = self.parca[#self.parca], w:getSize()
        p.x, p.y = x + math.floor((en - s.w) / 2), y + math.floor((h - s.h) / 2)
    end
    function Yarisma:metin(t, y, h, boy, renk) -- satırlara bölünen ortalı yazı; sığmazsa küçülür
        local sol = px(30)
        local w
        repeat
            if w then w:free() end
            w = TextBoxWidget:new{ text = t, face = Font:getFace("cfont", boy), width = self.dimen.w - 2 * sol, alignment = "center", fgcolor = renk or SIYAH, line_height = 0.2 }
            boy = boy - 2
        until w:getSize().h <= h or boy < 14
        self:koy(w, sol, y + math.max(0, math.floor((h - w:getSize().h) / 2)))
    end
    function Yarisma:soru() local d = self.k.d; return oku(self.oyun.id)[d.sira[d.no]] end
    function Yarisma:puan(s) -- bu sorunun şimdiki değeri
        local n = 0
        for _ in pairs(self.k.d.acik) do n = n + 1 end
        return (#s.L - n) * 100
    end
    function Yarisma:kur()
        self:bosalt()
        self:ust(self.oyun.ad, "")
        if self.son then return self:kur_son() end
        local d, s = self.k.d, self:soru()
        local W, H, sol = self.dimen.w, self.dimen.h, px(18)
        local yan, n = W > H, #s.L
        local function sag(t, y, boy, renk, kalin, x)
            local w = self:yazi(t, 0, y, boy, nil, renk, kalin)
            self.parca[#self.parca].x = (x or W - sol) - w:getSize().w
            return self.parca[#self.parca].x
        end
        sag("Soru " .. d.no .. " / " .. #d.sira, px(50), 16, KOYU)
        local y = px(yan and 80 or 92)
        local a = self:yazi("Toplam puan: ", sol, y, 16, nil, KOYU)
        self:yazi(bin(d.toplam), sol + a:getSize().w, y, 16, nil, nil, true)
        local deger = d.durum and (d.durum == "bildi" and d.kazanc or 0) or self:puan(s)
        sag("Bu soru: ", y, 16, KOYU, nil, sag(bin(deger), y, 16, nil, true))
        y = y + a:getSize().h + px(7)
        self:cizgi(sol, y, W - 2 * sol)
        -- alttan yukarı: düğmeler, harfler, bilgi satırı, kutular; kalan yer sorunun
        local dip = H - px(70)
        local kh = px(yan and 62 or 66)
        local tus = dip - px(8) - 3 * kh
        local ara = px(8)
        local k = math.min(px(yan and 58 or 71), math.floor((W - 2 * sol + ara) / n) - ara)
        local ky = tus - px(38) - k
        self:metin(s.soru, y + px(6), ky - y - px(14), 25)
        local x0 = math.floor((W - n * (k + ara) + ara) / 2)
        for i = 1, n do
            local x, acik = x0 + (i - 1) * (k + ara), d.acik[i]
            local h = d.durum and s.L[i] or acik and s.L[i] or d.yaz[i]
            local dolu = d.durum == "bildi"
            if dolu or acik then self.dolgu[#self.dolgu + 1] = { x, ky, k, k, dolu and SIYAH or GRI, 10 } end
            if not dolu then self.cerceve[#self.cerceve + 1] = { x, ky, k, k, 10 } end
            if h then self:orta(h, x, ky, k, k, math.floor(k / px(1) * 0.5), dolu and BEYAZ or nil, true) end
        end
        self.kutu_yeri = Geom:new{ x = 0, y = ky, w = W, h = tus - ky }
        if d.durum then
            self:orta(d.durum == "bildi" and "Doğru, " .. bin(d.kazanc) .. " puan!" or "Bu soru puansız geçti.", 0, tus - px(20), W, px(40), 25, nil, true)
            local t = {}
            if s.ad:find("[âîûÂÎÛ%- ]") then t[1] = "Yazılışı: " .. s.ad end
            if s.yer then t[#t + 1] = "İlgili âyet: " .. s.yer end
            if t[1] then self:metin(table.concat(t, "\n"), tus + px(26), px(70), 18, KOYU) end
            local bitti = d.no >= #d.sira
            self:alt{ { bitti and "Sonucu gör" or "Sıradaki soru", function() self:sonraki() end, dolu = true } }
            return
        end
        self:orta(self.uyari or n .. " harfli" .. (next(d.acik) and ". Gri harfleri sen aldın." or ""), 0, tus - px(34), W, px(28), 16, self.uyari and SIYAH or KOYU, self.uyari and true)
        local kw = math.min(px(51), math.floor((W - px(16)) / 11))
        for r, satir in ipairs(SIRA) do
            local L = harfler(satir)
            if r == 3 then L[#L + 1] = "⌫" end
            local tx, ty = math.floor((W - #L * kw) / 2), tus + (r - 1) * kh
            for i, h in ipairs(L) do
                local x, sil = tx + (i - 1) * kw, h == "⌫"
                if sil then self.dolgu[#self.dolgu + 1] = { x + px(2), ty + px(3), kw - px(4), kh - px(6), GRI, 8 } end
                self.cerceve[#self.cerceve + 1] = { x + px(2), ty + px(3), kw - px(4), kh - px(6), 8 }
                self:orta(h, x, ty, kw, kh, 21, nil, true)
                self:yer(x, ty, kw, kh, function() if sil then self:sil() else self:yaz(h) end end)
            end
        end
        self:alt{ { "Harf al", function() self:harf_al() end }, { "Cevapla", function() self:cevapla() end, dolu = true } }
    end
    function Yarisma:kutular() -- yalnız kutuların olduğu şerit yenilenir, harfler çabuk çıksın
        self:kur()
        UIManager:setDirty(self, "ui", self.kutu_yeri)
    end
    function Yarisma:yaz(h)
        local d, s = self.k.d, self:soru()
        for i = 1, #s.L do
            if not d.acik[i] and not d.yaz[i] then
                d.yaz[i], self.uyari = h, nil
                return self:kutular()
            end
        end
    end
    function Yarisma:sil()
        local d, s = self.k.d, self:soru()
        for i = #s.L, 1, -1 do
            if d.yaz[i] then
                d.yaz[i], self.uyari = nil, nil
                return self:kutular()
            end
        end
    end
    function Yarisma:bitir(durum, kazanc)
        local d = self.k.d
        d.durum, d.kazanc, self.uyari = durum, kazanc, nil
        d.toplam = d.toplam + kazanc
        if durum == "bildi" then d.bildi = d.bildi + 1 end
        self.k.sorulan[d.sira[d.no]] = true
        sakla()
        self:tazele()
    end
    function Yarisma:harf_al()
        local d, s, L = self.k.d, self:soru(), {}
        for i = 1, #s.L do if not d.acik[i] then L[#L + 1] = i end end
        if #L == 0 then return end
        local i = L[math.random(#L)]
        d.acik[i], d.yaz[i], self.uyari = true, nil, nil
        if #L == 1 then return self:bitir("gecti", 0) end
        sakla()
        self:tazele()
    end
    function Yarisma:cevapla()
        local d, s = self.k.d, self:soru()
        local dogru, eksik = true, false
        for i, h in ipairs(s.L) do
            if not d.acik[i] then
                if not d.yaz[i] then eksik = true elseif d.yaz[i] ~= h then dogru = false end
            end
        end
        if eksik then self.uyari = "Önce bütün kutuları doldur."; return self:kutular() end
        if dogru then return self:bitir("bildi", self:puan(s)) end
        d.yaz, self.uyari = {}, "Bu değil. Yeniden dene ya da harf al."
        self:kutular()
    end
    function Yarisma:sonraki()
        local k, d = self.k, self.k.d
        if d.no >= #d.sira then
            self.son = { toplam = d.toplam, bildi = d.bildi, kac = #d.sira, rekor = d.toplam > (k.en or 0) and (k.oyun or 0) > 0 }
            k.en, k.oyun, k.d = math.max(k.en or 0, d.toplam), (k.oyun or 0) + 1, nil
        else
            d.no, d.acik, d.yaz, d.durum, d.kazanc = d.no + 1, {}, {}, nil, nil
        end
        sakla()
        self:tazele()
    end
    function Yarisma:kur_son()
        local o, W, H = self.son, self.dimen.w, self.dimen.h
        local y = math.floor(H * (W > H and 0.24 or 0.28))
        self:orta("Oyun bitti", 0, y, W, px(36), 22, KOYU)
        self:orta(bin(o.toplam) .. " puan", 0, y + px(44), W, px(70), 46, nil, true)
        self:orta("Bildiğin soru: " .. o.bildi .. " / " .. o.kac, 0, y + px(126), W, px(34), 21)
        self:orta(o.rekor and "Bu senin en yüksek puanın!" or "En yüksek puanın: " .. bin(self.k.en), 0, y + px(164), W, px(34), 18, KOYU)
        self:alt{ { "Bitti", function() self:kapat() end }, { "Yeni oyun", function()
            self.son = nil
            self.k = yeni(self.oyun.id)
            self:tazele()
        end, dolu = true } }
    end
    function Yarisma:onCloseWidget()
        sakla() -- yarım yazılan cevap da dursun
        return Ekran.onCloseWidget(self)
    end
    return Yarisma
end

local M = {}
for i, o in ipairs(OYUN) do
    local function durum()
        local k = kayit(o.id)
        if k.d then return "Kaldığın yer: " .. k.d.no .. ". soru" end
        return k.en and "En yüksek puanın: " .. bin(k.en) or "14 soru, harf harf bul"
    end
    M[i] = {
        yok = function() return not next((oku(o.id))) end,
        ac = function(kapaninca)
            local Y = sinif()
            if not Y then return end
            local k = kayit(o.id)
            if not k.d then k = yeni(o.id) end
            UIManager:show(Y:new{ oyun = o, k = k, kapaninca = kapaninca }, "partial")
            return true
        end,
        kart = function(self, x, y, kw, kh) -- 2-listeler.lua: Listelerim'deki satır
            self:yazi(o.ad, x, y, 22, kw)
            local ok, t = pcall(durum)
            if not ok then logger.warn("yarışma:", t) end
            self:yazi(ok and t or "", x, y, 16, kw)
            self:yer(x, y, kw, kh, function() M[i].ac(function() if not self.kapandi then self:tazele() end end) end)
        end,
    }
end
package.loaded["rm_yarisma"] = M

-- Tefsir takibi: hangi surede, hangi kitapta, kaçıncı âyette kaldığın. Yeri: Listelerim'deki kart ve okurken "Tefsir" penceresi.
-- Bir sayfada biraz durunca yer kendiliğinden yazılır (koreader/settings/sure_takip.lua). Dizin: .adds/arama/ayetler.sqlite
-- Kapatmak için bu dosyayı silin; kayıtlar kartta kalır.
local DURMA = 6 -- saniye: sayfada bu kadar durulursa okunmuş sayılır; hızlı çevirme yazılmaz

local Blitbuffer = require("ffi/blitbuffer")
local DataStorage = require("datastorage")
local DocSettings = require("docsettings")
local LuaSettings = require("luasettings")
local ReaderUI = require("apps/reader/readerui")
local UIManager = require("ui/uimanager")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local px = function(n) return require("device").screen:scaleBySize(n) end
local SIYAH = Blitbuffer.COLOR_BLACK
local KOYU = Blitbuffer.COLOR_GRAY_4 or SIYAH
local SOLUK = Blitbuffer.COLOR_GRAY_7 or SIYAH

local function A() return package.loaded["rm_ayet"] end -- 2-tefsir.lua
local function var(yol) return yol and lfs.attributes(yol, "mode") == "file" end

-- 1) Kitaplar: aynı tefsirin mushaf ve nüzul sırası tek satırda toplanır --------------------------
local ORTAK = { { "Ibn_Kesir", "İbn Kesîr" }, { "Kessaf", "Keşşâf (Zemahşerî)" }, { "6 Meal", "6 Meal" } }
local kitaplar
local function kitaplari_al()
    if kitaplar then return kitaplar end
    local t, ad_no = {}, {}
    for _, r in ipairs(A().sorgula("SELECT id, ad, coalesce(kisa, ''), acilan, yol, satir FROM kitap ORDER BY sira IS NULL, sira, id;")) do
        local ad, hep = r[3], r[3] ~= nil and r[3] ~= ""
        for _, o in ipairs(ORTAK) do if r[4]:find(o[1], 1, true) then ad, hep = o[2], true end end
        ad = hep and ad or r[2]
        local g = ad_no[ad]
        if not g then g = { ad = ad, hep = hep }; ad_no[ad] = g; t[#t + 1] = g end
        g[#g + 1] = { id = r[1], acilan = r[4], yol = r[5], satir = r[6] }
    end
    kitaplar = t
    return t
end
local sureler
local function sure_ad(no)
    if not sureler then
        sureler = {}
        for _, r in ipairs(A().sorgula("SELECT no, ad FROM sure ORDER BY no;")) do sureler[r[1]] = { ad = r[2], n = 0 } end
        for _, r in ipairs(A().sorgula("SELECT sure, max(ayet) FROM isaret WHERE kitap = (SELECT id FROM kitap WHERE sira = 1) GROUP BY sure;")) do
            if sureler[r[1]] then sureler[r[1]].n = r[2] end
        end
    end
    return sureler[no] or { ad = "?", n = 0 }
end

-- 2) Kayıt: yer[acilan][sure] = { ayet, zaman, yer } ------------------------------------------------
local defter
local function ac()
    defter = defter or LuaSettings:open(DataStorage:getSettingsDir() .. "/sure_takip.lua")
    return defter
end
local function yerler() return ac():readSetting("yer", {}) end
local function yaz() ac():saveSetting("yer", yerler()); defter:flush() end
local function kisa_yer(xp)
    local n, yol = xp:match("^/body/DocFragment%[(%d+)%]/body/?(.*)$")
    if n then return n .. (yol ~= "" and "/" .. yol or "") end
    return xp:match("DocFragment%[(%d+)%]")
end
local function simdi_yaz(ui)
    local a = A()
    if not a or not ui.document or not ui.rolling then return end
    local k = a.kitap(ui)
    if not k then return end
    local xp = ui.document:getXPointer()
    if type(xp) ~= "string" then return end
    local s, y = a.bul(ui, k, xp)
    if not s then return end
    local yol = ui.document.file
    local Y = yerler()
    Y[yol] = Y[yol] or {}
    local e = Y[yol][s]
    if e and e.ayet == y and e.yer == kisa_yer(xp) then e.zaman = os.time(); return end
    Y[yol][s] = { ayet = y, zaman = os.time(), yer = kisa_yer(xp) }
    ui._rm_takip_degisti = true
end
local function guvenli_yaz(ui)
    local ok, hata = pcall(simdi_yaz, ui)
    if not ok then logger.warn("sure takibi, kayıt:", hata) end
end

local onPageUpdate = ReaderUI.onPageUpdate
function ReaderUI:onPageUpdate(...)
    if self._rm_takip then UIManager:unschedule(self._rm_takip) end
    self._rm_takip = function()
        self._rm_takip = nil
        if ReaderUI.instance == self then guvenli_yaz(self) end
    end
    UIManager:scheduleIn(DURMA, self._rm_takip)
    if onPageUpdate then return onPageUpdate(self, ...) end
end
local saveSettings = ReaderUI.saveSettings
function ReaderUI:saveSettings(...) -- kitap kapanırken ve uykuda
    if self._rm_takip_degisti then
        self._rm_takip_degisti = nil
        pcall(yaz)
    end
    return saveSettings(self, ...)
end
local onClose = ReaderUI.onClose
function ReaderUI:onClose(...)
    if self._rm_takip then UIManager:unschedule(self._rm_takip); self._rm_takip = nil end
    return onClose(self, ...)
end

-- bu özellikten önce okunanlar: kitabın kendi "kaldığın yer" kaydından, bir kez
local function parcala(y)
    local t = {}
    for ad, i in y:gmatch("([%a%d]+)%[?(%d*)%]?") do t[#t + 1] = { ad, tonumber(i) or 1 } end
    return t
end
local function once_mi(a, b) -- a, b'den önce ya da onunla aynı yerde mi; anlaşılamazsa nil
    local x, y = parcala(a), parcala(b)
    for i = 1, #x do
        if not y[i] then return nil end
        if x[i][1] ~= y[i][1] then return nil end
        if x[i][2] ~= y[i][2] then return x[i][2] < y[i][2] end
    end
    return true
end
local function eskileri_al()
    if ac():isTrue("eskiler_alindi") then return end
    local Y = yerler()
    for _, g in ipairs(kitaplari_al()) do
        for _, k in ipairs(g) do
            for _, yol in ipairs({ k.acilan, k.yol }) do
                if not Y[k.acilan] and var(yol) and DocSettings:hasSidecarFile(yol) then
                    local d = DocSettings:open(yol)
                    local xp = d:readSetting("last_xpointer")
                    local yer = type(xp) == "string" and kisa_yer(xp)
                    if yer and (yol == k.acilan or not var(k.acilan)) then
                        local parca, alt = yer:match("^(%d+)/?(.*)$")
                        local L = A().sorgula("SELECT yer, sure, ayet FROM isaret WHERE kitap = ? AND parca = ? ORDER BY no, sure, ayet;", k.id, tonumber(parca))
                        local r = L[1]
                        for _, x in ipairs(L) do
                            if once_mi(x[1]:match("/(.*)$") or "", (alt:gsub("%.%d+$", ""):gsub("/text%(%)", ""))) then r = x end
                        end
                        if r then
                            Y[k.acilan] = { [r[2]] = { ayet = r[3], zaman = lfs.attributes(DocSettings:findSidecarFile(yol) or yol, "modification") or 0, yer = yer } }
                        end
                    end
                end
            end
        end
    end
    ac():saveSetting("eskiler_alindi", true)
    yaz()
end

-- 3) Özet -------------------------------------------------------------------------------------------
-- her kitap için (sure verilirse o surede) en son kalınan yer: { g, k, sure, e }
local function son_yer(g, sure)
    local Y, en = yerler(), nil
    for _, k in ipairs(g) do
        for s, e in pairs(Y[k.acilan] or Y[k.yol] or {}) do
            if (not sure or s == sure) and (not en or e.zaman > en.e.zaman) then en = { g = g, k = k, sure = s, e = e } end
        end
    end
    return en
end
local function kalinanlar()
    local t = {}
    for _, g in ipairs(kitaplari_al()) do t[#t + 1] = son_yer(g) end
    table.sort(t, function(a, b) return a.e.zaman > b.e.zaman end)
    return t
end
local function okunan_sureler()
    local z = {}
    for _, g in ipairs(kitaplari_al()) do
        for _, k in ipairs(g) do
            for s, e in pairs(yerler()[k.acilan] or yerler()[k.yol] or {}) do z[s] = math.max(z[s] or 0, e.zaman) end
        end
    end
    local t = {}
    for s, x in pairs(z) do t[#t + 1] = { s, x } end
    table.sort(t, function(a, b) if a[2] ~= b[2] then return a[2] > b[2] end return a[1] < b[1] end)
    return t
end

local acik = {} -- bizim ekranlarımız; kitap açılırken hepsi kapanır
local function hepsini_kapat()
    for i = #acik, 1, -1 do
        local w = acik[i]
        w.kapaninca = nil
        if not w.kapandi then w:kapat() end
    end
    acik = {}
end
local function git(k, yer, ust)
    local yere_ac = package.loaded["rm_yere_ac"]
    if not yere_ac then return end
    hepsini_kapat()
    if ust and not ust.kapandi then ust.kapaninca = nil; ust:kapat() end
    local no = tonumber(yer:match("^(%d+)")) or 1
    local r = A().sorgula("SELECT no FROM isaret WHERE kitap = ? AND parca = ? LIMIT 1;", k.id, no)[1]
    yere_ac({ yol = k.yol, acilan = k.acilan, yer = yer, oran = math.min(1, (r and r[1] or 0) / math.max(1, k.satir)) })
end

-- 4) Ekranlar ---------------------------------------------------------------------------------------
local Takip, Sure, Secim
local function siniflar()
    if Takip then return true end
    local Ekran = package.loaded["rm_ekran"]
    if not Ekran or not A() then return false end
    local SOL = 18

    local dok, baslik, satir = Ekran.dok, Ekran.ara_baslik, Ekran.satir -- 2-listeler.lua

    Takip = Ekran:extend{}
    function Takip:kur()
        self:bosalt()
        self:ust("Tefsir takibi", "Hangi surede, nerede kaldın")
        local t, K = {}, kalinanlar()
        if #K > 0 then
            t[1] = baslik(self, "KALDIĞIN YER")
            for i = 1, math.min(4, #K) do
                local x = K[i]
                t[#t + 1] = satir(self, x.g.ad, nil, sure_ad(x.sure).ad .. "  " .. x.e.ayet, function() git(x.k, x.e.yer, self.ustteki) end)
            end
            t[#t + 1] = baslik(self, "OKUDUĞUN SURELER")
            for _, s in ipairs(okunan_sureler()) do
                local b = {}
                for _, g in ipairs(kitaplari_al()) do
                    local x = son_yer(g, s[1])
                    if x then b[#b + 1] = { (g.ad:gsub(" %(.*$", ""):gsub(" %- .*$", "")) .. " " .. x.e.ayet, x.e.zaman } end
                end
                table.sort(b, function(m, n) return m[2] > n[2] end)
                local fazla = #b - 3
                for i = 1, #b do b[i] = i <= 3 and b[i][1] or nil end
                if fazla > 0 then b[#b + 1] = "+" .. fazla end
                local S = sure_ad(s[1])
                t[#t + 1] = satir(self, S.ad, table.concat(b, "  ·  "), S.n .. " âyet", function() Sure.goster(s[1], self) end)
            end
        end
        local kac = dok(self, t, px(118), self.dimen.h - px(70) - px(36))
        if #t == 0 then
            self:yazi("Tefsir ya da meal okudukça kaldığın yer buraya yazılır.", px(SOL), px(134), 16, self.dimen.w - 2 * px(SOL), KOYU)
        end
        self:sayfa_no(kac)
        self:alt{ { "Sure seç", function()
            local w = Secim:new{ ustteki = self.ustteki }
            acik[#acik + 1] = w
            UIManager:show(w, "partial")
        end } }
    end

    Sure = Ekran:extend{}
    function Sure.goster(no, sahip)
        local w = Sure:new{ no = no, ustteki = sahip and sahip.ustteki, kapaninca = sahip and function() if not sahip.kapandi then sahip:tazele() end end }
        acik[#acik + 1] = w
        UIManager:show(w, "partial")
    end
    function Sure:kur()
        self:bosalt()
        local S = sure_ad(self.no)
        self:ust(S.ad .. " Sûresi", S.n .. " âyet")
        local t = {}
        for _, g in ipairs(kitaplari_al()) do
            local x, k = son_yer(g, self.no), nil
            for _, y in ipairs(g) do if var(y.acilan) or var(y.yol) then k = k or y end end
            local s = son_yer(g)
            if s and (var(s.k.acilan) or var(s.k.yol)) then k = s.k end -- en son hangi sırayla okunuyorsa
            if x then
                t[#t + 1] = satir(self, g.ad, nil, x.e.ayet .. ". âyet", function() git(x.k, x.e.yer, self.ustteki) end, false, S.n > 0 and x.e.ayet / S.n)
            elseif g.hep and k then
                t[#t + 1] = satir(self, g.ad, nil, "Baştan aç", function()
                    local r = A().sorgula("SELECT yer FROM isaret WHERE kitap = ? AND sure = ? ORDER BY ayet, no LIMIT 1;", k.id, self.no)[1]
                    if r then git(k, r[1], self.ustteki) end
                end, true)
            end
        end
        self:sayfa_no(dok(self, t, px(118), self.dimen.h - px(38)), true)
    end

    Secim = Ekran:extend{}
    function Secim:kur()
        self:bosalt()
        self:ust("Sure seç", "Koyu olanları okumaya başladın")
        local okunan = {}
        for _, s in ipairs(okunan_sureler()) do okunan[s[1]] = true end
        local W, y0, h = self.dimen.w, px(118), px(46)
        local en = math.floor((W - 2 * px(SOL)) / 3)
        local sat = math.floor((self.dimen.h - px(38) - y0) / h)
        local kac = math.ceil(114 / (3 * sat))
        self.sayfa = math.max(1, math.min(self.sayfa, kac))
        for i = 1, 3 * sat do
            local no = (self.sayfa - 1) * 3 * sat + i
            if no > 114 then break end
            local x, y = px(SOL) + math.floor((i - 1) / sat) * en, y0 + ((i - 1) % sat) * h
            local w = self:yazi(no .. "  " .. sure_ad(no).ad, x, 0, 18, en - px(10), okunan[no] and SIYAH or SOLUK)
            self.parca[#self.parca].y = y + math.floor((h - w:getSize().h) / 2)
            self:yer(x, y, en, h, function() Sure.goster(no, self) end)
        end
        self:sayfa_no(kac, true)
    end
    return true
end

local function hazir() return A() and lfs.attributes(A().dizin, "mode") == "file" and siniflar() end
local function dene(f)
    local ok, hata = pcall(f)
    if not ok then logger.warn("sure takibi:", hata) end
    return ok
end

package.loaded["rm_sure_takip"] = {
    yok = function() return not (A() and var(A().dizin)) end, -- karttaki tefsir dizini yoksa kart da görünmez
    -- 2-listeler.lua: Listelerim'deki kart
    kart = function(self, x, y, kw, kh)
        self.cerceve[#self.cerceve + 1] = { x, y, kw, kh }
        local ic, en, K = x + px(15), kw - px(30), {}
        local var_mi = hazir()
        if var_mi then dene(function() eskileri_al(); K = kalinanlar() end) end
        local yy = y + px(12)
        yy = yy + self:yazi("Tefsir takibi", ic, yy, 22, en):getSize().h
        yy = yy + self:yazi(#K == 0 and "Boş" or #K .. " kitap", ic, yy, 16, en, KOYU):getSize().h + px(8)
        self:cizgi(ic, yy, en)
        yy = yy + px(8)
        for _, k in ipairs(K) do
            if yy + px(28) > y + kh - px(4) then break end
            local s = self:yazi(sure_ad(k.sure).ad .. " " .. k.e.ayet, 0, yy, 16, math.floor(en * 0.55), KOYU)
            self.parca[#self.parca].x = ic + en - s:getSize().w
            self:yazi(k.g.ad:gsub(" %(.*$", "") .. "", ic, yy, 16, en - s:getSize().w - px(8), KOYU)
            yy = yy + px(30)
        end
        self:yer(x, y, kw, kh, function()
            if not hazir() then return end
            acik = {}
            local w = Takip:new{ ustteki = self, kapaninca = function() if not self.kapandi then self:tazele() end end }
            acik[1] = w
            UIManager:show(w, "partial")
        end)
    end,
    -- 2-tefsir.lua: okurken
    sure_ac = function(no)
        if not hazir() then return end
        dene(function()
            local ui = ReaderUI.instance
            if ui then guvenli_yaz(ui) end
            eskileri_al()
            acik = {}
            Sure.goster(no)
        end)
    end,
}

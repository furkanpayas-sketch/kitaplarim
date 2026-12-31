-- Seri takibi: bir sayı ya da cilt bitince sıradakinin kapağı çıkar, tek dokunuşla açılır.
-- Sıradaki, aynı klasörde adı aynı olup yalnız numarası büyüyen dosyadır (… #01 → … #02, … Cilt 2 → … Cilt 3).
-- Sayıların ayrı başlığı olabilir (… 01 - Hayalet Kalesi - Yazar → … 02 - Pençeler - Yazar).
-- Sıradaki yoksa KOReader'ın kendi kitap sonu penceresi çıkar. Kapatmak için bu dosyayı silin.
local ATLA = 3 -- eksik sayı varsa en çok bu kadar ileri bakılır

local Blitbuffer = require("ffi/blitbuffer")
local Font = require("ui/font")
local ImageWidget = require("ui/widget/imagewidget")
local ReaderStatus = require("apps/reader/modules/readerstatus")
local ReaderUI = require("apps/reader/readerui")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local function px(n) return require("device").screen:scaleBySize(n) end
local SIYAH, BEYAZ = Blitbuffer.COLOR_BLACK, Blitbuffer.COLOR_WHITE
local KOYU = Blitbuffer.COLOR_GRAY_4 or SIYAH

-- adı yazı ve sayı parçalarına böler: { "king kong #", 1, " (", 2023, ")" }
local function parcala(dosya)
    local ad, tur = dosya:match("^(.*)%.(%w+)$")
    if not ad then return end
    ad = ad:gsub("%.kepub$", ""):lower():gsub("[_%s]+", " ")
    local t, i = {}, 1
    while true do
        local a, b = ad:find("%d+", i)
        t[#t + 1] = ad:sub(i, (a or 0) - 1)
        if not a then break end
        t[#t + 1] = tonumber(ad:sub(a, b))
        i = b + 1
    end
    return t, tur:lower()
end
local function yil(n) return n >= 1900 and n < 2100 end
-- b, a'nın devamıysa aradaki numara farkı
local function fark(a, b)
    if #a ~= #b then return end
    local f
    for i = 1, #a do
        if a[i] ~= b[i] then
            if type(a[i]) ~= "number" then return end
            if not (yil(a[i]) and yil(b[i])) then
                if f then return end
                f = b[i] - a[i]
                if (a[i + 1] or ""):find("^ ?meal") then return end -- "5 Meal", "6 Meal" cilt değil
            end
        end
    end
    return f and f > 0 and f <= ATLA and f or nil
end
-- her sayının kendi başlığı varsa ("Büyülü Rüzgar 01 - Hayalet Kalesi - Yazar"): numaradan önceki ad ve yazar aynı olmalı
local function baslikli(dosya)
    local ad = dosya:gsub("%.%w+$", ""):gsub("%.kepub$", ""):lower():gsub("[_%s]+", " ")
    local on, no, _, yazar = ad:match("^(.-)(%d+) %- (.+) %- (.+)$")
    if on and on:find("%S") and not yil(tonumber(no)) then return on, tonumber(no), yazar end
end
local function siradaki(yol)
    local harita = package.loaded["hafif_harita"] -- 2-hafif.lua: hafif kopya açıksa asıl kitabın klasörüne bak
    if type(harita) == "table" then
        for asil, hafif in pairs(harita) do if hafif == yol then yol = asil; break end end
    end
    local klasor, dosya = yol:match("^(.*)/([^/]+)$")
    local a = dosya and parcala(dosya)
    if not a or #a < 2 or lfs.attributes(klasor, "mode") ~= "directory" then return end
    local on, no, yazar = baslikli(dosya)
    local en, bulunan
    for f in lfs.dir(klasor) do
        if f:sub(1, 1) ~= "." and f ~= dosya then
            local b, tur = parcala(f)
            if b and tur ~= "sdr" and tur ~= "jpg" and tur ~= "png" and tur ~= "lua" and tur ~= "txt" then
                local n = fark(a, b)
                if not n and on then
                    local on2, no2, yazar2 = baslikli(f)
                    if on2 == on and yazar2 == yazar and no2 > no and no2 - no <= ATLA then n = no2 - no end
                end
                if n and (not en or n < en) then en, bulunan = n, klasor .. "/" .. f end
            end
        end
    end
    return bulunan
end

local function kitap(yol, net) -- ad ve kapak: ana sayfanın kayıtlarından; net istenirse (kayıttaki küçük) dosyanın kendisinden
    local ad, kapak
    pcall(function()
        local b = require("bookinfomanager"):getBookInfo(yol, true)
        if b then ad, kapak = b.title, b.cover_bb end
    end)
    if net or not kapak then
        local ok, bb = pcall(function()
            local B = require("apps/filemanager/filemanagerbookinfo")
            return (B:getCoverImage(nil, yol))
        end)
        if ok and bb then
            if kapak then kapak:free() end
            kapak = bb
        end
    end
    if not ad or ad == "" then ad = yol:match("([^/]+)$"):gsub("%.%w+$", ""):gsub("%.kepub$", ""):gsub("_", " ") end
    return ad, kapak
end

local miras -- { yol, buyuk, manga }: çizgi romanda okuma biçimi sıradaki sayıda da sürsün
local Seri
local function sinif()
    if Seri then return Seri end
    local Ekran = package.loaded["rm_ekran"] -- 2-listeler.lua
    if not Ekran then return end
    Seri = Ekran:extend{ name = "rm_seri" }
    function Seri:orta(t, y, boy, renk, kalin, en)
        local W = self.dimen.w
        local w = self:koy(TextWidget:new{ text = t, face = Font:getFace("cfont", boy), padding = 0, bold = kalin,
            max_width = en or W - 2 * px(24), fgcolor = renk or SIYAH }, 0, y)
        self.parca[#self.parca].x = math.floor((W - w:getSize().w) / 2)
        return w
    end
    function Seri:kapak(yol, x, y, w, h, net)
        local ad, bb = kitap(yol, net)
        if bb then
            local b, c = bb:getWidth(), bb:getHeight()
            if b > 0 and c > 0 then h = math.min(h, math.floor(w * c / b)) end -- kapağın altında boşluk kalmasın
            self:koy(ImageWidget:new{ image = bb, image_disposable = true, width = w, height = h, scale_factor = 0 }, x, y)
        else
            self.cerceve[#self.cerceve + 1] = { x, y, w, h }
        end
        return ad, h
    end
    function Seri:kur()
        self:bosalt()
        self:geri()
        local W, H = self.dimen.w, self.dimen.h
        self:orta(self.resimli and "Bu sayı bitti" or "Bu kitap bitti", px(66), 28, SIYAH, true)
        local sol = px(40)
        local kw, bw = math.floor((W - 2 * sol) * 0.36), math.floor((W - 2 * sol) * 0.56)
        local y, bh = px(126), math.min(math.floor(bw * 1.54), H - px(126) - px(250))
        local _, kh = self:kapak(self.biten, sol, y, kw, math.floor(kw * 1.54))
        local o = self:yazi("okundu", sol, y + kh + px(8), 16, kw, KOYU)
        self.parca[#self.parca].x = sol + math.floor((kw - o:getSize().w) / 2)
        local ad, yh = self:kapak(self.yeni, W - sol - bw, y, bw, bh, true)
        bh = yh
        self:yer(W - sol - bw, y, bw, bh, function() self:ac() end)
        y = y + bh + px(18)
        y = y + self:orta("Sırada", y, 16, KOYU):getSize().h
        y = y + self:orta(ad, y, 21, SIYAH, true):getSize().h + px(16)
        local dw, dh = px(300), px(60)
        self.dolgu[#self.dolgu + 1] = { math.floor((W - dw) / 2), y, dw, dh, SIYAH, 30 }
        local d = self:orta("Sıradakini aç", y, 22, BEYAZ, true)
        self.parca[#self.parca].y = y + math.floor((dh - d:getSize().h) / 2)
        self:yer(0, y, W, dh, function() self:ac() end)
        y = y + dh + px(8)
        local e = self:orta("Ana sayfa", y, 19)
        self.parca[#self.parca].y = y + math.floor((px(48) - e:getSize().h) / 2)
        self:yer(math.floor(W / 4), y, math.floor(W / 2), px(48), function()
            local eve = package.loaded["rm_ana_sayfa"]
            self:kapat()
            if eve then eve(self.ui) end
        end)
    end
    function Seri:cevir() end
    function Seri:ac()
        local ui, yeni = self.ui, self.yeni
        self:kapat()
        if ReaderUI.instance ~= ui then return end
        pcall(function() ui.status:markBook(true) end)
        miras = { yol = yeni, buyuk = ui.doc_settings:readSetting("rm_buyuk"), manga = ui.doc_settings:readSetting("rm_manga") }
        UIManager:nextTick(function()
            if ReaderUI.instance == ui then ui:switchDocument(yeni) end
        end)
    end
    return Seri
end

local onEndOfBook = ReaderStatus.onEndOfBook
function ReaderStatus:onEndOfBook(...)
    local is = G_reader_settings:readSetting("end_document_action") or "pop-up"
    if is == "pop-up" then
        local ok, acildi = pcall(function()
            local ust = UIManager:getTopmostVisibleWidget()
            if ust and ust.name == "rm_seri" then return true end
            local S = sinif()
            local yeni = S and siradaki(self.document.file)
            if not yeni then return false end
            local b = package.loaded["rm_buyut"]
            UIManager:show(S:new{ ui = self.ui, biten = self.document.file, yeni = yeni,
                resimli = self.ui.paging ~= nil or (b and b.olur(self.ui)) or false }, "partial")
            return true
        end)
        if ok and acildi then return end
        if not ok then logger.warn("seri:", acildi) end
    end
    return onEndOfBook(self, ...)
end

local init = ReaderUI.init
function ReaderUI:init(...)
    local sonuc = init(self, ...)
    local m = miras
    miras = nil
    if m and self.document and self.document.file == m.yol and self.doc_settings then
        for ad, d in pairs({ rm_buyuk = m.buyuk, rm_manga = m.manga }) do
            if self.doc_settings:readSetting(ad) == nil then self.doc_settings:saveSetting(ad, d) end
        end
    end
    return sonuc
end
package.loaded["rm_seri"] = { siradaki = siradaki, fark = function(a, b) return fark(parcala(a), parcala(b)) end }

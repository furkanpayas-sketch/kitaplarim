-- Nerede kalmıştık: uzun süre açılmamış, yarım bir kitap açılınca bir kez son altı çizilenleri ve kalınan yeri gösterir.
-- Altı çizili yer yoksa kalınan yerin hemen öncesindeki yazı gelir. Aramadan ya da tefsirden açılan kitapta çıkmaz.
-- Kapatmak için bu dosyayı silin.
local GUN = 14        -- en az bu kadar gün açılmamış olsun
local EN_COK = 3      -- gösterilecek altı çizili yer

local Blitbuffer = require("ffi/blitbuffer")
local DocSettings = require("docsettings")
local Event = require("ui/event")
local Font = require("ui/font")
local ReaderUI = require("apps/reader/readerui")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local function px(n) return require("device").screen:scaleBySize(n) end
local SIYAH, BEYAZ = Blitbuffer.COLOR_BLACK, Blitbuffer.COLOR_WHITE
local KOYU = Blitbuffer.COLOR_GRAY_4 or SIYAH

local function duz(t) return (t:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")) end
local function gecen(gun)
    if gun >= 60 then return math.floor(gun / 30) .. " aydır" end
    return gun .. " gündür"
end

local function son_cizilenler(ui)
    local t = {}
    for _, a in ipairs(ui.annotation and ui.annotation.annotations or {}) do
        if a.drawer and type(a.text) == "string" and duz(a.text) ~= "" then t[#t + 1] = a end
    end
    table.sort(t, function(a, b) return (a.datetime or "") > (b.datetime or "") end)
    local s = {}
    for i = 1, math.min(EN_COK, #t) do s[i] = t[i] end
    return s
end
local function onceki_yazi(ui) -- bir önceki sayfanın sonu, cümle başından
    if not ui.rolling then return end
    local doc = ui.document
    local no = doc:getCurrentPage()
    if no < 2 then return end
    local t = doc:getTextFromXPointers(doc:getPageXPointer(no - 1), doc:getPageXPointer(no))
    t = t and duz(t) or ""
    if #t < 40 then return end
    if #t > 700 then
        local k = t:sub(-700)
        local b = k:find("[%.!%?…] ")
        k = b and b < 400 and k:sub(b):gsub("^%S+ ", "") or k:gsub("^%S* ", "")
        t = k
    end
    return t
end

local Nerede
local function sinif()
    if Nerede then return Nerede end
    local Ekran = package.loaded["rm_ekran"] -- 2-listeler.lua
    if not Ekran then return end
    Nerede = Ekran:extend{ name = "rm_nerede" }
    function Nerede:kutu(t, x, y, boy, en, satir, renk)
        local w = TextBoxWidget:new{ text = t, face = Font:getFace("cfont", boy), width = en, fgcolor = renk or SIYAH, line_height = 0.25 }
        local lh = math.floor(px(boy) * 1.25)
        if w:getSize().h > lh * satir + px(6) then
            w:free()
            w = TextBoxWidget:new{ text = t, face = Font:getFace("cfont", boy), width = en, fgcolor = renk or SIYAH, line_height = 0.25,
                height = lh * satir + px(2), height_adjust = true, height_overflow_show_ellipsis = true }
        end
        return self:koy(w, x, y)
    end
    function Nerede:kur()
        self:bosalt()
        local W, H, sol = self.dimen.w, self.dimen.h, px(24)
        local en = W - 2 * sol
        self:geri()
        local y = px(60)
        y = y + self:yazi("Nerede kalmıştık?", sol, y, 30, en):getSize().h + px(2)
        if self.ad then y = y + self:yazi(self.ad, sol, y, 20, en):getSize().h end
        y = y + self:yazi("Bu kitabı " .. gecen(self.gun) .. " açmadın", sol, y, 16, en, KOYU):getSize().h + px(10)
        self:cizgi(sol, y, en, SIYAH, math.max(1, px(1)))
        y = y + px(14)
        local dip = H - px(190)
        if #self.cizilen > 0 then
            y = y + self:yazi(#self.cizilen > 1 and "Son altını çizdiklerin" or "Son altını çizdiğin", sol, y, 17, en, KOYU):getSize().h + px(10)
            for _, a in ipairs(self.cizilen) do
                local w = self:kutu(duz(a.text), sol + px(16), y, 20, en - px(16), #self.cizilen > 2 and 4 or 6)
                local h = w:getSize().h
                if y + h > dip then table.remove(self.parca).w:free(); break end
                self.serit[#self.serit + 1] = { sol, y, px(4), h, SIYAH }
                self:yer(0, y - px(6), W, h + px(12), function() self:git(a) end)
                y = y + h + px(18)
            end
        elseif self.once then
            y = y + self:yazi("Kaldığın yerden hemen önce", sol, y, 17, en, KOYU):getSize().h + px(10)
            self:kutu("… " .. self.once, sol, y, 20, en, math.max(3, math.floor((dip - y) / (px(20) * 1.25)) - 1))
        end
        y = H - px(170)
        self:yazi((self.bolum and self.bolum .. "  ·  " or "") .. "%" .. self.yuzde, sol, y, 18, en)
        y = y + px(34)
        self:cizgi(sol, y, en, Blitbuffer.COLOR_GRAY_B or KOYU, px(5))
        self:cizgi(sol, y, math.max(px(5), math.floor(en * self.yuzde / 100)), SIYAH, px(5))
        y = y + px(30)
        self.dolgu[#self.dolgu + 1] = { sol, y, en, px(62), SIYAH, 31 }
        local d = self:koy(TextWidget:new{ text = "Okumaya devam et", face = Font:getFace("cfont", 22), bold = true, padding = 0, fgcolor = BEYAZ }, 0, 0)
        local p, s = self.parca[#self.parca], d:getSize()
        p.x, p.y = math.floor((W - s.w) / 2), y + math.floor((px(62) - s.h) / 2)
        self:yer(0, y - px(8), W, px(78), function() self:kapat() end)
    end
    function Nerede:cevir() end
    function Nerede:git(a)
        local ui = self.ui
        self:kapat()
        if ReaderUI.instance ~= ui then return end
        if ui.link then ui.link:addCurrentLocationToStack() end -- geri dönülebilsin
        if ui.rolling then ui:handleEvent(Event:new("GotoXPointer", a.page, a.pos0))
        else ui:handleEvent(Event:new("GotoPage", a.page)) end
    end
    return Nerede
end

local function goster(ui, son)
    local gun = math.floor((os.time() - son) / 86400)
    if gun < GUN then return end
    if ui.link and ui.link.location_stack and #ui.link.location_stack > 0 then return end -- belli bir yere gitmek için açılmış
    local sayfa, hepsi = ui:getCurrentPage(), ui.document:getPageCount()
    if not sayfa or not hepsi or hepsi < 1 then return end
    local yuzde = math.floor(sayfa / hepsi * 100 + 0.5)
    if sayfa < 3 or yuzde >= 99 then return end
    local c = son_cizilenler(ui)
    local ok, once = pcall(onceki_yazi, ui)
    once = ok and #c == 0 and once or nil
    if #c == 0 and not once then return end -- çizgi roman gibi: gösterecek bir şey yok
    local S = sinif()
    if not S then return end
    local bolum = ui.toc and ui.toc:getTocTitleOfCurrentPage()
    bolum = type(bolum) == "string" and duz(bolum) ~= "" and duz(bolum) or nil
    local p = ui.doc_props or {}
    UIManager:show(S:new{ ui = ui, gun = gun, cizilen = c, once = once, yuzde = yuzde, bolum = bolum, ad = p.display_title or p.title }, "partial")
end

local init = ReaderUI.init
function ReaderUI:init(...)
    -- KOReader'ın kaydı bu açılışta yenilenmeden önceki tarihi
    pcall(function()
        local k = DocSettings:findSidecarFile(self.document.file)
        self._rm_dosya_tarihi = k and lfs.attributes(k, "modification")
    end)
    return init(self, ...) -- after_open_callback bunun içinde çalışır
end
local saveSettings = ReaderUI.saveSettings
function ReaderUI:saveSettings(...)
    if self.doc_settings and self._rm_acildi then self.doc_settings:saveSetting("rm_son_okuma", os.time()) end
    return saveSettings(self, ...)
end
local showReaderCoroutine = ReaderUI.showReaderCoroutine
function ReaderUI:showReaderCoroutine(...) -- arka planda hazırlanan kitaplar buradan geçmez
    local once = self.after_open_callback
    self.after_open_callback = function(ui)
        if once then once(ui) end
        ui._rm_acildi = true
        local son = ui.doc_settings:readSetting("rm_son_okuma") or ui._rm_dosya_tarihi
        if type(son) ~= "number" then return end
        UIManager:scheduleIn(0.6, function()
            if ReaderUI.instance ~= ui then return end
            local ok, hata = pcall(goster, ui, son)
            if not ok then logger.warn("nerede kalmıştık:", hata) end
        end)
    end
    return showReaderCoroutine(self, ...)
end

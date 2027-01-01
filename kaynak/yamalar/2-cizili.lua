-- Okurken altını çizdiğin yere dokununca: KOReader'ın küçük düğmeleri (çöp kutusu, Biçem, Renk, ◁▒▒ …) yerine bizim penceremiz.
-- Bütün işleri durur: görünüş, renk, başını ve sonunu uzatıp kısaltma, not, silme; ayrıntılar ve ötekiler "Daha fazla"da.
-- Pencere yazıyı örtmesin diye çizilen yer ekranın altındaysa üstte açılır. Kapatmak için bu dosyayı silin.
local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Event = require("ui/event")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local InputContainer = require("ui/widget/container/inputcontainer")
local LeftContainer = require("ui/widget/container/leftcontainer")
local ReaderHighlight = require("apps/reader/modules/readerhighlight")
local TextBoxWidget = require("ui/widget/textboxwidget")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local util = require("util")
local Screen = Device.screen
local KOYU = Blitbuffer.COLOR_GRAY_4 or Blitbuffer.COLOR_BLACK
local GORUNUS = { { "Fosforlu", "lighten" }, { "Alt çizgi", "underscore" }, { "Üstü çizili", "strikeout" }, { "Siyah", "invert" } }
-- "Daha fazla"daki sıra ve adlar; burada olmayan (eklentilerin düğmesi) sona gelir. false: gösterilmez
local ISLER = { ["00_rm_tefsir"] = 1, ["06_dictionary"] = 2, ["12_search"] = 3, ["11_kitap_ara"] = 4, ["03_copy"] = 5, ["07_translate"] = 6, ["05_wikipedia"] = 7, ["01_select"] = 9,
    ["02_highlight"] = false, ["04_add_note"] = false, ["09_view_html"] = false, ["12_generate_qr_code"] = false }
local AD = { ["01_select"] = "Sonraki sayfaya uzat", ["12_search"] = "Bu kitapta ara" }

local function kutulari(h, index) -- çizilen yerin ekrandaki üstü ve altı
    local l = h:getHighlightVisibleBoxes(index)
    local ust, alt
    for _, b in ipairs(l or {}) do
        if h.ui.paging then b = h.view:pageToScreenTransform(h.ui.annotation.annotations[index].pos0.page, b) end
        if b then ust, alt = math.min(ust or b.y, b.y), math.max(alt or 0, b.y + b.h) end
    end
    return ust, alt
end
local function yeri(h, index)
    local ust, alt = kutulari(h, index)
    return ust and (ust + alt) / 2 > Screen:getHeight() / 2 and "ust" or "alt"
end
local function degisti(h, a, is) -- KOReader'ın editHighlightStyle / editHighlightColor işi
    h:writePdfAnnotation("delete", a)
    is()
    if h.ui.paging then
        h:writePdfAnnotation("save", a)
        if a.note then h:writePdfAnnotation("content", a, a.note) end
    end
    UIManager:setDirty(h.dialog, "ui")
    h.ui:handleEvent(Event:new("AnnotationsModified", { a }))
end

-- Rengin örneği: Clara'da gri tonuyla, renkli ekranda kendi rengiyle. Kutucuğa dokunmak yanındaki satıra dokunmakla birdir
local Ornek = InputContainer:extend{}
function Ornek:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = self.height }
    self.ges_events = { Bas = { GestureRange:new{ ges = "tap", range = self.dimen } } }
end
function Ornek:getSize() return self.dimen end
function Ornek:onBas() return self.satir:onBas() end
function Ornek:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, y
    local P = package.loaded["rm_pencere"]
    local w, h, r, c = P.px(34), P.px(24), P.px(7), math.max(1, P.px(1))
    x, y = x + (self.sagda and self.width - w or 0), y + math.floor((self.height - h) / 2)
    bb:paintRoundedRect(x, y, w, h, Blitbuffer.COLOR_BLACK, r)
    local boya = Blitbuffer.isColor8(self.renk) and bb.paintRoundedRect or bb.paintRoundedRectRGB32
    boya(bb, x + c, y + c, w - 2 * c, h - 2 * c, self.renk, r - c)
end
local ac
local function liste_ac(h, index, baslik, t, yer) -- t: { { ad, sag, işi, isaretli } }
    local P = package.loaded["rm_pencere"]
    local en, BOY = P.en(), 46
    local p = P.pencere{ name = "rm_cizili", ui = h.ui, yer = yer }
    local bir = math.max(3, math.min(#t, math.floor((Screen:getHeight() - P.px(110)) / P.px(BOY))))
    p:kur({ P.baslik(baslik, nil, en, function() p:kapat(); ac(h, index) end), P.bosluk(6),
        P.liste{ width = en, say = #t, bir = bir, boy = BOY, satir = function(i, gen, son)
            local x = t[i]
            local orn = x[5] and P.px(48) or 0
            local w = P.satir{ text = x[1], sag = x[2], width = gen - orn, height = P.px(BOY), son = son, isaretli = true, secili = x[4], callback = function() p:kapat(); x[3]() end }
            return x[5] and HorizontalGroup:new{ align = "center", Ornek:new{ width = orn, height = P.px(BOY), renk = x[5], satir = w }, w } or w
        end } })
    p:ac()
end
local function renkler(h, index, yer)
    local a, t = h.ui.annotation.annotations[index], {}
    for _, r in ipairs(h.highlight_colors or {}) do
        t[#t + 1] = { r[1], nil, function() degisti(h, a, function() a.color = r[2] end); ac(h, index) end, a.color == r[2], h:getHighlightColor(r[2]) }
    end
    liste_ac(h, index, "Renk", t, yer)
end
local function daha_fazla(h, index, yer)
    local a, t = h.ui.annotation.annotations[index], {}
    local M, mektup = package.loaded["rm_mail"], package.loaded["rm_not_mail"]
    if M and mektup then t[1] = { "Mail at", nil, function() M.at(mektup(h.ui.document.file, a)) end } end
    if a.note then
        t[#t + 1] = { "Yalnız notu sil", nil, function()
            h:writePdfAnnotation("content", a, "")
            a.note = nil
            h.ui:handleEvent(Event:new("AnnotationsModified", { a, nb_highlights_added = 1, nb_notes_added = -1 }))
            UIManager:setDirty(h.dialog, "ui")
        end }
    end
    local eski, isler = h.selected_text, {}
    h.selected_text = util.tableDeepCopy(a) -- düğmeler kendilerini buna göre kurar
    for ad, f in pairs(h._highlight_buttons) do
        if ISLER[ad] ~= false then
            local ok, b = pcall(f, h, index)
            local goster = ok and b
            if goster and b.show_in_highlight_dialog_func then
                local ok2, g = pcall(b.show_in_highlight_dialog_func)
                goster = ok2 and g
            end
            if goster and b.enabled ~= false and (b.text or b.text_func) and b.callback then isler[#isler + 1] = { ad = ad, b = b, sira = ISLER[ad] or 8 } end
        end
    end
    h.selected_text = eski
    table.sort(isler, function(x, y) if x.sira ~= y.sira then return x.sira < y.sira end return x.ad < y.ad end)
    for _, x in ipairs(isler) do
        t[#t + 1] = { AD[x.ad] or x.b.text or x.b.text_func(), nil, function()
            h.selected_text = util.tableDeepCopy(a)
            x.b.callback()
            if x.ad == "01_select" then UIManager:show(require("ui/widget/notification"):new{ text = "Sayfayı çevir, bittiği yere basılı tut", timeout = 4 }) end
        end }
    end
    t[#t + 1] = { "Ayrıntılar", nil, function() h.ui.bookmark:showBookmarkDetails(index) end }
    liste_ac(h, index, "Daha fazla", t, yer)
end

ac = function(h, index)
    local P = package.loaded["rm_pencere"]
    local a = h.ui.annotation.annotations[index]
    local en, p = P.en(), P.pencere{ name = "rm_cizili", ui = h.ui, yer = yeri(h, index) }
    local harf, kur, sik = false, nil, false -- sik: çizdiğin satır pencerenin altında kalıyorsa pencere kısalır
    local function kaydir(uc, yon)
        h:updateHighlight(index, uc, yon, harf)
        UIManager:scheduleIn(0.1, function() -- öbür sayfaya geçip pencerenin altında kaldıysa pencere karşıya geçer
            if p.kapandi or not h.ui.document then return end
            local ust, alt = kutulari(h, index)
            local y = yeri(h, index)
            if not ust or y == p.yer or alt <= p.dimen.y or ust >= p.dimen.y + p.dimen.h then return end
            p.yer = y
            kur()
            UIManager:setDirty(h.dialog, "ui")
            p:yenile()
        end)
    end
    local function uc_satiri(ad, uc, gen)
        local function dugme(yazi, yon)
            return { text = yazi, callback = function() kaydir(uc, yon) end,
                tut = h.ui.rolling and function() harf = not harf; kur(); kaydir(uc, yon); p:yenile() end or nil }
        end
        local sol = math.floor(gen * 0.3)
        local sag = tostring(a.text):match("^[^\216-\219A-Za-z\195-\197]*[\216-\219]") and -1 or 1 -- Arapça sağdan sola: ok ekranda baktığı yöne götürsün
        return HorizontalGroup:new{ align = "center",
            LeftContainer:new{ dimen = Geom:new{ w = sol, h = P.px(42) }, P.yazi(ad, 17, nil, sol - P.px(8)) },
            P.dugmeler({ dugme("←", -sag), dugme("→", sag) }, gen - sol, { height = P.px(42), boy = 22 }) }
    end
    local function sil()
        p:kapat()
        if not a.note then return h:deleteHighlight(index) end
        UIManager:show(require("ui/widget/confirmbox"):new{ text = "Bu yerde bir notun var.\nNotunla birlikte silinsin mi?", ok_text = "Sil", cancel_text = "Vazgeç",
            ok_callback = function() h:deleteHighlight(index) end })
    end
    local function diz()
        local l = { P.baslik(a.note and "Notun" or "Altını çizdiğin", nil, en), P.bosluk(8) }
        if a.note then
            local yuz, ust = Font:getFace("cfont", 18), P.px(sik and 54 or 108)
            local w = TextBoxWidget:new{ text = a.note, face = yuz, width = en, line_height = 0.25 }
            local uzun = w:getSize().h > ust
            if uzun then
                w:free()
                w = TextBoxWidget:new{ text = a.note, face = yuz, width = en, line_height = 0.25, height = ust, height_adjust = true, height_overflow_show_ellipsis = true }
            end
            l[#l + 1] = w
            if uzun then
                l[#l + 1] = P.satir{ text = "Tamamını oku", width = en, height = P.px(42), son = true, callback = function()
                    p:kapat()
                    UIManager:show(require("ui/widget/textviewer"):new{ title = "Notun", text = a.note, text_format = a.note_format })
                end }
            end
            l[#l + 1] = P.bosluk(10)
        end
        local g = {}
        for _, x in ipairs(GORUNUS) do
            g[#g + 1] = { text = x[1], secili = function() return a.drawer == x[2] end, callback = function()
                if a.drawer ~= x[2] then degisti(h, a, function() a.drawer = x[2] end) end
                kur()
                UIManager:setDirty(h.dialog, "ui")
                p:yenile()
            end }
        end
        l[#l + 1] = P.zemin(P.dugmeler(g, en, { ara = 0, tur = "secenek", height = P.px(42), boy = 16 }))
        if a.drawer ~= "invert" and #(h.highlight_colors or {}) > 0 then
            local orn = P.px(44)
            l[#l + 1] = P.bosluk(4)
            local satir = P.satir{ text = "Renk", sag = a.color and h:getHighlightColorString(a.color), width = en - orn, height = P.px(44), son = true, callback = function() p:kapat(); renkler(h, index, p.yer) end }
            l[#l + 1] = HorizontalGroup:new{ align = "center", satir,
                Ornek:new{ width = orn, height = P.px(44), renk = h:getHighlightColor(a.color), sagda = true, satir = satir } }
            l[#l + 1] = P.bosluk(4)
        else
            l[#l + 1] = P.bosluk(10)
        end
        if not a.text_edited then
            if Screen:getWidth() > Screen:getHeight() then -- yan ekranda ikisi yan yana: yazıya yer kalsın
                local ara = P.px(24)
                local y = math.floor((en - ara) / 2)
                l[#l + 1] = HorizontalGroup:new{ align = "center", uc_satiri("Cümle başı", 0, y), HorizontalSpan:new{ width = ara }, uc_satiri("Cümle sonu", 1, y) }
            else
                l[#l + 1] = uc_satiri("Cümle başı", 0, en)
                l[#l + 1] = P.bosluk(8)
                l[#l + 1] = uc_satiri("Cümle sonu", 1, en)
            end
            if h.ui.rolling and not sik then
                l[#l + 1] = P.bosluk(8)
                l[#l + 1] = P.yazi(harf and "Oklar harf harf kaydırır. Basılı tutarsan kelime kelime." or "Oklar kelime kelime kaydırır. Basılı tutarsan harf harf.", 18, KOYU, en)
            end
            l[#l + 1] = P.bosluk(10)
        end
        l[#l + 1] = P.dugmeler({ { text = "Sil", callback = sil },
            { text = "Daha fazla", callback = function() p:kapat(); daha_fazla(h, index, p.yer) end },
            { text = a.note and "Notu düzenle" or "Not yaz", tur = "dolu", callback = function() p:kapat(); h:editNote(index) end } }, en, { boy = 16 })
        p:kur(l)
    end
    local function ortuyor()
        local ust, alt = kutulari(h, index)
        return ust and alt > p.dimen.y and ust < p.dimen.y + p.dimen.h
    end
    kur = function()
        sik = false
        diz()
        if not ortuyor() then return end
        sik = true
        diz()
        if ortuyor() then sik = false; diz() end -- kısalmak da yetmiyorsa boşuna kısalmasın
    end
    kur()
    p:ac()
end

-- Ekran dönünce ya da yazı değişince sayfa yeniden dizilir; KOReader çizgilerin eski yerini unutmuyor, çizgi başka satırda görünüyordu
local ReaderRolling = require("apps/reader/modules/readerrolling")
local dizildi = ReaderRolling.handlePartialRerendering
if dizildi then
    function ReaderRolling:handlePartialRerendering()
        local once = self.nb_partial_rerenderings
        local r = dizildi(self)
        if self.nb_partial_rerenderings ~= once and self.view and self.view.highlight then self.view.highlight.page_boxes = {} end
        return r
    end
end

local asil, notlu = ReaderHighlight.showHighlightDialog, ReaderHighlight.showHighlightNoteOrDialog
if not asil or not notlu then logger.warn("çizilen yer penceresi: işlev bulunamadı"); return end
function ReaderHighlight:showHighlightDialog(index)
    local ok, hata = pcall(function() ac(self, index) end)
    if ok then return end
    logger.warn("çizilen yer penceresi:", hata)
    return asil(self, index)
end
function ReaderHighlight:showHighlightNoteOrDialog(index)
    local ok, hata = pcall(function() ac(self, index) end)
    if ok then return end
    logger.warn("çizilen yer penceresi:", hata)
    return notlu(self, index)
end

-- Dipnota dokununca kitap yerinden oynamaz: dipnot altta bizim pencerede açılır. "Dipnotun yerine git" oraya götürür.
-- Hangi bağlantının dipnot olduğuna KOReader karar verir; dipnot olmayan bağlantı eskisi gibi doğrudan açılır.
-- Kapatmak için bu dosyayı silin ve Bağlantılar ayarından dipnot penceresini kapatın.
local FootnoteWidget = require("ui/widget/footnotewidget")
local Device = require("device")
local Geom = require("ui/geometry")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local logger = require("logger")
local Screen = Device.screen

for ad, deger in pairs({ footnote_link_in_popup = true, footnote_popup_use_book_font = true, footnote_popup_justify = false }) do
    if G_reader_settings:hasNot(ad) then G_reader_settings:saveSetting(ad, deger) end
end

local Metin = WidgetContainer:extend{} -- kısa dipnotta metnin altındaki boşluk yer tutmasın
function Metin:getSize() return Geom:new{ w = self.en, h = self.boy } end
function Metin:paintTo(bb, _, y) self[1]:paintTo(bb, 0, y) end -- kenar boşluğu metnin içindedir, kaydırma çubuğu sağ boşlukta durur

local function kur(self, P)
    local px, W, H = P.px, Screen:getWidth(), Screen:getHeight()
    local h = self.htmlwidget
    local boy = h:getSinglePageHeight() or h:getSize().h
    local g = VerticalGroup:new{ align = "left", P.baslik("Dipnot", nil, P.en()), P.bosluk(10), Metin:new{ en = P.en(), boy = boy, h }, P.bosluk(14) }
    if self.follow_callback then
        g[#g + 1] = P.dugmeler({ { text = "Dipnotun yerine git", callback = function() self:onFollow() end } }, P.en(), { tur = "zemin", height = px(46), boy = 16 })
    end
    self.height = g:getSize().h + px(24 + 18)
    self.container = P.govde{ yer = Geom:new{ x = 0, y = H - self.height, w = W, h = self.height }, g }
    self[1] = self.container
    self.dimen = Geom:new{ x = 0, y = 0, w = W, h = H }
end

local init = FootnoteWidget.init
function FootnoteWidget:init(...)
    local P = package.loaded["rm_pencere"]
    if P and P.govde then self.doc_margins = { left = P.px(22), right = P.px(22), top = 0, bottom = 0 } end -- 2-pencere.lua, KENAR
    self.css = (self.css or "") .. "\na { color: black !important; text-decoration: none !important; }"
    init(self, ...)
    if not P or not P.govde then return end
    local eski, boy = self[1], self.height
    local ok, hata = pcall(kur, self, P)
    if not ok then
        logger.warn("dipnot penceresi:", hata)
        self[1], self.height, self.container = eski, boy, eski[1]
    end
end
local onSwipeFollow = FootnoteWidget.onSwipeFollow
function FootnoteWidget:onSwipeFollow(arg, ges)
    if ges.direction == "west" then return true end -- yana kayan parmak sayfadan koparmasın; bunun için düğme var
    return onSwipeFollow(self, arg, ges)
end
function FootnoteWidget:onSetRotationMode() self:onClose() end -- ekran dönünce eski ölçüyle kalmasın

-- Kitabın içinden tek hareketle ana sayfaya (Kitaplarım): alttan yukarı kaydır ya da sol üst köşeye dokun.
-- Alt ayar menüsü ekranın altına dokununca yine açılır. Kapatmak için bu dosyayı silin.
local ALT = 1 / 10   -- hareketin başlayacağı alt şerit
local YOL = 0.12     -- en az bu kadar yukarı kaydırılmalı (ekran boyuna göre)
local KOSE = 1 / 8   -- sol üst köşenin eni
local KOSE_BOY = 1 / 18 -- ve boyu (ekranın uzun kenarına göre): yalnız üstteki başlık satırı; büyükken yanlışlıkla dokunuluyordu

local Device = require("device")
local ReaderUI = require("apps/reader/readerui")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local Screen = Device.screen

-- Dokunulduğu hemen belli olsun: "‹ Kitaplarım" siyah zeminde beyaz görünür (düz yazı denendi, kullanıcı siyahı küçük boyda istedi), ana sayfa gelene kadar öyle kalır.
-- yer: düğmenin ekrandaki yeri; yoksa (köşe, kaydırma) aynı yere yakın sol üst köşe
local function basildi(yer)
    local Font, Blitbuffer = require("ui/font"), require("ffi/blitbuffer")
    local function px(n) return Screen:scaleBySize(n) end
    local s = require("ui/widget/iconwidget"):new{ icon = "rm.geri", width = px(26), height = px(26), alpha = true }
    local w = require("ui/widget/textwidget"):new{ text = "Kitaplarım", face = Font:getFace("cfont", 21), bold = true, padding = 0 }
    local ws, ic, h = w:getSize(), px(8), px(34)
    local en = px(32) + ws.w + 2 * ic
    local x = math.max(px(4), (yer and yer.x or px(12)) - ic)
    local y = yer and yer.y + math.floor((yer.h - h) / 2) or px(3)
    local b = Blitbuffer.new(en - 2 * ic, h, Screen.bb:getType())
    b:fill(Blitbuffer.COLOR_WHITE)
    s:paintTo(b, 0, math.floor((h - px(26)) / 2))
    w:paintTo(b, px(32), math.floor((h - ws.h) / 2))
    b:invertRect(0, 0, en - 2 * ic, h)
    Screen.bb:paintRoundedRect(x, y, en, h, Blitbuffer.COLOR_BLACK, px(10))
    Screen.bb:blitFrom(b, x + ic, y, 0, 0, en - 2 * ic, h)
    b:free(); s:free(); w:free()
    Screen:refreshFast(x, y, en, h)
end

local function ana_sayfa(okur, yer)
    okur = ReaderUI.instance or okur -- pencere açıkken kitap yenilenmiş olabilir
    if okur._ana_sayfaya then return end
    okur._ana_sayfaya = true
    local ok, hata = pcall(basildi, yer)
    if not ok then logger.warn("ana sayfa, dokunma işareti:", hata) end
    UIManager:nextTick(function()
        okur._ana_sayfaya = nil -- bir terslik olursa yeniden dokunulabilsin
        if ReaderUI.instance ~= okur then return end
        local ev = G_reader_settings:readSetting("home_dir") or "/mnt/onboard/Kitaplar"
        local FileManager = require("apps/filemanager/filemanager")
        okur:onClose()
        if FileManager.instance then
            FileManager.instance.file_chooser:changeToPath(ev)
        else
            FileManager:showFiles(ev)
        end
    end)
end

package.loaded["rm_ana_sayfa"] = ana_sayfa -- 2-okuma-cubugu.lua, ev düğmesi

local yukari -- alttan başlayan hareketin aldığı yol
local function alttan(yer)
    local w, h = Screen:getWidth(), Screen:getHeight()
    return yer and yer.y >= h * (1 - ALT) and yer.x > w * 0.12 and yer.x < w * 0.88
end
-- hareket bizimse true
local function isle(okur, g)
    local w, h = Screen:getWidth(), Screen:getHeight()
    if g.ges == "tap" then
        yukari = nil
        if g.pos and g.pos.x < w * KOSE and g.pos.y < math.max(w, h) * KOSE_BOY then
            ana_sayfa(okur)
            return true
        end
    elseif g.ges == "pan" and not g.mousewheel_direction and g.relative then
        if yukari or (alttan(g.start_pos) and -g.relative.y > math.abs(g.relative.x)) then
            yukari = -g.relative.y
            return true
        end
    elseif g.ges == "swipe" and (yukari or (g.direction == "north" and alttan(g.pos))) then
        local yol = g.end_pos and g.pos and g.pos.y - g.end_pos.y or yukari or 0
        yukari = nil
        if yol >= h * YOL then ana_sayfa(okur) end
        return true
    elseif yukari and (g.ges == "pan_release" or g.ges == "multiswipe") then
        local yol = yukari
        yukari = nil
        if g.ges == "pan_release" and yol >= h * YOL then ana_sayfa(okur) end
        return true
    elseif g.ges ~= "touch" then
        yukari = nil
    end
    return false
end

local eski = ReaderUI.handleEvent
function ReaderUI:handleEvent(olay)
    if olay.handler == "onGesture" and olay.args and olay.args[1] then
        local ok, bizim = pcall(isle, self, olay.args[1])
        if not ok then
            logger.warn("ana sayfa kısa yolu:", bizim)
            yukari = nil
        elseif bizim then
            return true
        end
    end
    return eski(self, olay)
end

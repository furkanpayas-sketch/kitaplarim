-- "Kaldığın yere dön": nota, içindekilere, aramaya ya da bağlantıya atlayınca sayfanın altında küçük bir düğme çıkar.
-- Art arda birkaç nota baksan da ilk okuduğun yere döndürür. Aramadan ya da tefsirden başka kitaba geçtiysen önce o kitaba döndürür.
-- Arama sonuçlarından girilen kitapta düğme "Aramaya dön" olur: sonuçları kitabın üstünde yeniden açar.
-- Dönmeden kapatılan kitap, kaldığın yeri sonraki açılışta da hatırlar. × ile kapanır. Kapatmak için bu dosyayı silin.
local GIZLE = 5   -- atladıktan sonra bu kadar sayfa çevrilince düğme çekilir (ortaya dokununca açılan çubukta kalır)
local YENI = 10   -- bu kadar sayfa okunduysa sonraki atlayışta yeni yer hatırlanır

local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Event = require("ui/event")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local InputContainer = require("ui/widget/container/inputcontainer")
local ReaderUI = require("apps/reader/readerui")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local Widget = require("ui/widget/widget")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local Screen = Device.screen
local function px(n) return Screen:scaleBySize(n) end

-- k: bu kitapta kaldığın yer { yer = konum, sayfa, sira = yığındaki sırası, bekle = atlayış sürüyor, acik, nottan }
-- ara: arama sonuçlarından gelindi (2-kitap-ara.lua). g: gelinen kitap { yol, ad }; cev = son atlayıştan beri çevrilen sayfa, son = son görülen sayfa
local ARA_METNI = "‹ Aramaya dön"
local gelen -- kitap değişirken yeni kitaba taşınan g ve hedef yollar
local Dugme = Widget:extend{ cev = 0 }
function Dugme:sayfasi()
    local k, ui = self.k, self.kitap
    if ui.rolling and k.yer.xpointer then -- yazı boyu değişince sayfa numarası da değişir
        local ok, s = pcall(function() return ui.document:getPageFromXPointer(k.yer.xpointer) end)
        if ok and s and s > 0 then return s end
    end
    return k.sayfa
end
function Dugme:yer_metni() return "‹ Kaldığın yere dön  ·  " .. self:sayfasi() .. ". sayfa" end
function Dugme:kitap_metni() return "‹ Geri dön  ·  " .. self.g.ad end
function Dugme:birak()
    for _, w in ipairs({ self.w or false, self.x or false }) do if w then w:free() end end
    self.w, self.x, self.yazili = nil, nil, nil
end
function Dugme:tazele(alan) UIManager:setDirty(self.kitap.dialog, "ui", alan or self.alan) end
function Dugme:bitir() self.k, self.g, self.ara, self.alan = nil, nil, nil, nil; self:birak() end
function Dugme:atla(yer) -- atlamadan hemen önce
    local ui, k = self.kitap, self.k
    if k and k.acik and self.cev < YENI then
        k.bekle, k.nottan = true, nil
    else
        k = { yer = yer, sayfa = ui:getCurrentPage(), sira = #ui.link.location_stack, bekle = true }
        if self.aciliyor and k.sayfa < 3 then k.bos = true end -- hiç okunmamış kitap: dönülecek yer yok
        self.k = k
    end
    k.no = (k.no or 0) + 1
    local no = k.no
    UIManager:nextTick(function()
        if self.k ~= k or k.no ~= no or not k.bekle or not ui.document then return end
        self:bak()
        if self.k ~= k then return end
        k.bekle = nil
        if not k.acik or k.bos then self.k = nil -- yer saklandı ama atlanmadı, ya da dönülecek yer yok
        elseif not self.alan then self:tazele() end
    end)
end
function Dugme:bak()
    local k, s = self.k, self.kitap:getCurrentPage()
    if k and k.bekle and s ~= k.sayfa then
        k.acik, self.gizli, self.cev, self.son = true, nil, 0, s
    elseif s ~= self.son then
        if self.son then self.cev = self.cev + 1 end
        self.son = s
        if self.cev >= GIZLE then self.gizli = true end
    end
    if k and k.acik and s == self:sayfasi() then self.k = nil end -- geri dönülmüş
end
function Dugme:don()
    local ui, k = self.kitap, self.k
    if not k then return end
    self.k, self.alan = nil, nil
    local y = ui.link.location_stack
    for i = #y, math.max(1, k.sira or #y + 1), -1 do table.remove(y, i) end
    if ui.rolling then ui:handleEvent(Event:new("RestoreBookLocation", k.yer))
    elseif k.kayitli then ui:handleEvent(Event:new("GotoPage", k.sayfa))
    else ui:handleEvent(Event:new("RestoreBookLocation", k.yer)) end
end
function Dugme:kitaba_don()
    local ui, g = self.kitap, self.g
    if not g then return end
    if lfs.attributes(g.yol, "mode") ~= "file" then self.g = nil; self:tazele(); return end
    UIManager:nextTick(function()
        if ReaderUI.instance == ui and ui.document then ui:switchDocument(g.yol) end
    end)
end
function Dugme:aramaya_don()
    local f = package.loaded["rm_aramaya_don"]
    if f then f(self.kitap) end
end
function Dugme:aramadan() -- arama sonucundan bu kitaba gelindi
    self.ara, self.gizli, self.cev, self.son = true, nil, 0, nil
    self:tazele()
end
function Dugme:gorunur()
    if self.bozuk or not self.k and not self.g and not self.ara then return false end
    self:bak()
    local k = self.k
    return not self.gizli and (self.ara or self.g or k and k.acik and not k.bos) and true or false
end
function Dugme:ciz(bb, x, y)
    self.alan = nil
    if not self:gorunur() then return end
    local t = self.ara and ARA_METNI or self.g and self:kitap_metni() or self:yer_metni()
    if self.yazili ~= t then
        self:birak()
        self.yazili = t
        self.w = TextWidget:new{ text = t, face = Font:getFace("cfont", 18), padding = 0, max_width = Screen:getWidth() - px(130) }
        self.x = TextWidget:new{ text = "×", face = Font:getFace("cfont", 24), padding = 0 }
    end
    local s, c, h, ic = self.w:getSize(), self.x:getSize(), px(46), px(18)
    local kare = px(50) -- × için ayrılan yer
    local en = ic + s.w + ic + kare
    local f = self.kitap.view.footer
    local alt = self.kitap.view.footer_visible and f and f:getHeight() or 0
    local X, Y = x + math.floor((Screen:getWidth() - en) / 2), y + Screen:getHeight() - alt - h - px(8)
    local r, i = math.floor(h / 2), math.max(2, px(1.2))
    bb:paintRoundedRect(X, Y, en, h, Blitbuffer.COLOR_WHITE, r)
    bb:paintBorder(X, Y, en, h, i, Blitbuffer.COLOR_BLACK, r)
    bb:paintRect(X + en - kare, Y + px(11), math.max(1, px(0.8)), h - 2 * px(11), Blitbuffer.COLOR_BLACK)
    self.w:paintTo(bb, X + ic, Y + math.floor((h - s.h) / 2))
    self.x:paintTo(bb, X + en - kare + math.floor((kare - c.w) / 2) - px(2), Y + math.floor((h - c.h) / 2))
    self.alan, self.carpi = Geom:new{ x = X, y = Y, w = en, h = h }, X + en - kare
end
function Dugme:paintTo(bb, x, y)
    if self.bozuk or package.loaded["rm_kucuk_sayfa"] then return end
    local ok, hata = pcall(self.ciz, self, bb, x, y)
    if not ok then self.bozuk, self.alan = true, nil; logger.warn("kaldığın yer:", hata) end
end
function Dugme:resetLayout() end
function Dugme:dokun(p) -- düğmenin üstüyse true
    local a = self.alan
    if not a or not (self.ara or self.g or self.k) or not p then return false end
    local pay = px(6)
    if p.x < a.x - pay or p.x > a.x + a.w + pay or p.y < a.y - pay or p.y > a.y + a.h + pay then return false end
    if p.x < self.carpi then
        if self.ara then self:aramaya_don() elseif self.g then self:kitaba_don() else self:don() end
    else
        if self.ara then self.ara, self.gizli = nil, true elseif self.g then self.g, self.gizli = nil, true else self.k = nil end -- kitapta kaldığın yer çubukta durur
        self.alan = nil
        self:tazele(Geom:new{ x = 0, y = a.y, w = Screen:getWidth(), h = Screen:getHeight() - a.y }) -- altındaki kitap adı geri gelsin
    end
    return true
end

-- okuma çubuğu için (2-okuma-cubugu.lua): dönüş satırları, her satır { yazı, iş, açık mı } düğmelerinden oluşur
package.loaded["rm_kaldigim_yer"] = function(ui)
    local d, L = ui.rm_kaldigim, {}
    if not d or d.bozuk then return L end
    if d.ara then L[#L + 1] = { { ARA_METNI, function() d:aramaya_don() end, true } } end
    if d.g then L[#L + 1] = { { d:kitap_metni(), function() d:kitaba_don() end, true } } end
    local k = d.k
    if k and k.acik and not k.bos then
        if k.nottan then
            local b = ui.bookmark
            local s = b:getCurrentPageNumber()
            L[#L + 1] = {
                { "‹ Önceki not", function() b:onGotoPreviousBookmarkFromPage() end, b:getPreviousBookmarkedPage(s) ~= nil },
                { "Sonraki not ›", function() b:onGotoNextBookmarkFromPage() end, b:getNextBookmarkedPage(s) ~= nil },
            }
        end
        L[#L + 1] = { { d:yer_metni(), function() d:don() end, true } }
    end
    return L
end

-- başka kitaptaki bir yere bakmaya giderken (2-kitap-ara.lua, 2-cizdiklerim.lua): hedefler = açılacak kitabın yolları
package.loaded["rm_kitaptan_git"] = function(ui, hedefler)
    gelen = nil
    if not (ui and ui.document) then return end
    local d, g = ui.rm_kaldigim, nil
    if d and d.g and d.cev < YENI then g = d.g -- üst üste birkaç kitaba bakınca ilkine dönülsün
    else
        local ad = ui.doc_props and ui.doc_props.display_title
        g = { yol = ui.document.file, ad = ad and ad ~= "" and ad or "önceki kitap" }
    end
    for _, y in ipairs(hedefler) do if y == g.yol then return end end
    gelen = { g = g, hedef = hedefler }
end

local function kur(ui)
    if ui.rm_kaldigim then return end
    local link = ui.link
    if not (link and link.addCurrentLocationToStack and ui.view and ui.document) then return end
    local d = Dugme:new{ kitap = ui }
    ui.rm_kaldigim = d
    if gelen then
        for _, y in ipairs(gelen.hedef) do if y == ui.document.file then d.g = gelen.g end end
        gelen = nil
    end
    local e = ui.doc_settings and ui.doc_settings:readSetting("rm_kaldigim") -- dönmeden kapatılmış
    if type(e) == "table" and type(e.sayfa) == "number" and (ui.paging or type(e.xp) == "string") then
        d.k, d.cev = { yer = { xpointer = e.xp }, sayfa = e.sayfa, acik = true, kayitli = true }, e.cev or 0
        if d.cev >= GIZLE then d.gizli = true end
    end
    ui.view:registerViewModule("rm_kaldigim_yer", d)
    local ekle = link.addCurrentLocationToStack
    function link:addCurrentLocationToStack(...)
        local r = ekle(self, ...)
        local iyi, h = pcall(d.atla, d, self.location_stack[#self.location_stack])
        if not iyi then logger.warn("kaldığın yer:", h) end
        return r
    end
    local isaret = ui.bookmark
    if isaret and isaret.gotoBookmark then
        local git = isaret.gotoBookmark
        function isaret:gotoBookmark(...)
            if d.k and d.k.bekle then d.k.nottan = true end
            return git(self, ...)
        end
    end
    -- düğme yazının üstünde durur: ona dokunmak bağlantıdan, sayfa çevirmeden önce gelsin
    local kendi = rawget(ui, "onGesture")
    function ui:onGesture(g, ...)
        local hareket = kendi or InputContainer.onGesture -- KOReader dokunmayı kapatırken bunu değiştirir
        if g and g.ges == "tap" and InputContainer.onGesture ~= InputContainer._onGestureFiltered then
            local iyi, bizim = pcall(d.dokun, d, g.pos)
            if iyi and bizim then return true end
            if not iyi then logger.warn("kaldığın yer:", bizim) end
        end
        return hareket(self, g, ...)
    end
end
local function guvenli_kur(ui)
    local ok, hata = pcall(kur, ui)
    if not ok then logger.warn("kaldığın yer kurulamadı:", hata) end
end

local init = ReaderUI.init
function ReaderUI:init(...)
    local once = self.after_open_callback
    if once then -- kitap belli bir yere gitmek için açılıyor; bu iş init'in içinde yapılır, düğme ondan önce hazır olsun
        self.after_open_callback = function(ui, ...)
            guvenli_kur(ui)
            local d = ui.rm_kaldigim
            if d then d.aciliyor = true end
            local r = once(ui, ...)
            if d then d.aciliyor = nil end
            return r
        end
    end
    local sonuc = init(self, ...)
    guvenli_kur(self)
    return sonuc
end
local saveSettings = ReaderUI.saveSettings
function ReaderUI:saveSettings(...)
    pcall(function() -- belge kapanmış olabilir: yalnız saklanan değerler kullanılır
        local d = self.rm_kaldigim
        local k = d and not d.bozuk and d.k
        if k and k.acik and not k.bos and d.cev < YENI and (self.paging or k.yer.xpointer) then
            self.doc_settings:saveSetting("rm_kaldigim", { xp = k.yer.xpointer, sayfa = k.sayfa, cev = d.cev })
        elseif d then self.doc_settings:delSetting("rm_kaldigim") end
    end)
    return saveSettings(self, ...)
end
local onClose = ReaderUI.onClose
function ReaderUI:onClose(...)
    local d = self.rm_kaldigim
    local r = onClose(self, ...) -- ayarlar bunun içinde yazılır
    if d then d:bitir() end
    return r
end

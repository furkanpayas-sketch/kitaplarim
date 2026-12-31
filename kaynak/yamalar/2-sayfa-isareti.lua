-- Sayfa işareti: okurken sağ üst köşeye dokununca sayfanın köşesi kıvrılır; yeniden dokununca açılır. İşaretler "Notlarım" listesinde durur.
-- Dokunma ve kayıt KOReader'ındır (hareketler: sağ üst köşe); burada yalnız minicik üçgen yerine, tam köşede duran belirgin bir kıvrım çizilir.
-- Kapatmak için bu dosyayı silin.
local ORAN = 1 / 15 -- kıvrımın eni, ekranın kısa kenarına göre

local Device = require("device")
local Geom = require("ui/geometry")
local IconWidget = require("ui/widget/iconwidget")
local ReaderDogear = require("apps/reader/modules/readerdogear")
local RightContainer = require("ui/widget/container/rightcontainer")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local Screen = Device.screen

function ReaderDogear:setupDogear() -- boy kenar boşluğuna göre küçülmez
    local boy = math.ceil(math.min(Screen:getWidth(), Screen:getHeight()) * ORAN)
    if self[1] and self.dogear_size == boy then return end
    if self[1] then self[1]:free() end
    self.dogear_size = boy
    self.icon = IconWidget:new{ icon = "rm.kivrik", width = boy, height = boy, alpha = true }
    self.top_pad = VerticalSpan:new{ width = 0 }
    self.vgroup = VerticalGroup:new{ self.top_pad, self.icon }
    self[1] = RightContainer:new{ dimen = Geom:new{ w = Screen:getWidth(), h = boy }, self.vgroup }
end
function ReaderDogear:updateDogearOffset() self.dogear_y_offset = 0 end -- üst bilgi satırının altına inmez, sayfanın köşesinde kalır

-- işaretlenen sayfanın ilk sözleri de saklanır; "Notlarım"da hangi sayfa olduğu okununca anlaşılır
local ReaderBookmark = require("apps/reader/modules/readerbookmark")
local isaretle = ReaderBookmark.toggleBookmark
local function ilk_sozler(ui)
    if not ui.rolling or ui.view.view_mode ~= "page" then return end
    local t = ui.document:getTextFromPositions({ x = 0, y = 0 }, { x = Screen:getWidth(), y = math.floor(Screen:getHeight() / 3) }, true)
    local s = t and type(t.text) == "string" and t.text:gsub("%s+", " "):gsub("^ ", "") or ""
    if #s > 160 then s = s:sub(1, 160):gsub(" [^ ]*$", "") .. "…" end
    return s ~= "" and s or nil
end
function ReaderBookmark:toggleBookmark(sayfa, ...)
    local r = isaretle(self, sayfa, ...)
    if not sayfa then
        local ok, hata = pcall(function()
            local i = self:getDogearBookmarkIndex(self:getCurrentPageNumber())
            if i then self.ui.annotation.annotations[i].rm_yazi = ilk_sozler(self.ui) end
        end)
        if not ok then require("logger").warn("sayfa işareti:", hata) end
    end
    return r
end

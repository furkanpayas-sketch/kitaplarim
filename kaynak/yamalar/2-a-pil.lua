-- Pil: yan durur, ucu sağda, içi doluluk kadar dolu; yüzdesi solunda. Şarj olurken yanında şimşek.
-- Adındaki "a": öbür yamalardan önce yüklensin. rm_pil(boy) -> getSize / paintTo / free olan parça
local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local IconWidget = require("ui/widget/iconwidget")
local TextWidget = require("ui/widget/textwidget")
local Widget = require("ui/widget/widget")
local Screen = Device.screen
local function px(n) return Screen:scaleBySize(n) end
-- Saat ve pilin tonu: ana sayfa, listeler, kitap içi, ışık penceresi ve uyku ekranı hep bunu kullanır; değişecekse yalnız burada değişir.
-- (icons/rm.simsek.svg de bu tondadır.) Tam siyah olunca kapaklar soluk görünüyor.
local TON = Blitbuffer.COLOR_GRAY_4 or Blitbuffer.COLOR_BLACK
package.loaded["rm_ton"] = TON

local Pil = Widget:extend{ boy = 16 }
function Pil:init()
    local pd = Device:getPowerDevice()
    self.dolu = math.max(0, math.min(100, pd:getCapacity() or 0))
    local sarjda = pd:isCharging() or pd:isCharged()
    self.w = TextWidget:new{ text = "%" .. self.dolu, face = Font:getFace("cfont", self.boy), fgcolor = TON, bold = true, padding = 0 }
    self.b, self.e = px(self.boy * 0.8), px(self.boy * 1.6) -- gövdenin boyu ve eni
    self.uc = px(2.5)
    local s = self.w:getSize()
    if sarjda then self.simge = IconWidget:new{ icon = "rm.simsek", width = s.h, height = s.h, alpha = true } end
    self.ara = px(6)
    self.dimen = Geom:new{ x = 0, y = 0, w = s.w + self.ara + (sarjda and s.h or 0) + self.e + self.uc, h = s.h }
end
function Pil:getSize() return self.dimen end
function Pil:paintTo(bb, x, y)
    local d, renk = self.dimen, TON
    d.x, d.y = x, y
    self.w:paintTo(bb, x, y)
    x = x + self.w:getSize().w + self.ara
    if self.simge then self.simge:paintTo(bb, x, y); x = x + d.h end
    local e, b, k, r = self.e, self.b, math.max(2, px(1)), px(4)
    y = y + math.floor((d.h - b) / 2)
    bb:paintRoundedRect(x, y, e, b, renk, r)
    bb:paintRoundedRect(x + k, y + k, e - 2 * k, b - 2 * k, Blitbuffer.COLOR_WHITE, r - k)
    local pay = 2 * k
    local en = math.floor((e - 2 * pay) * self.dolu / 100 + 0.5)
    if self.dolu > 0 then bb:paintRoundedRect(x + pay, y + pay, math.max(en, k), b - 2 * pay, renk, math.max(1, r - pay)) end
    local ub = math.floor(b * 0.4)
    bb:paintRect(x + e + 1, y + math.floor((b - ub) / 2), self.uc - 1, ub, renk) -- ucu
end
function Pil:free()
    if self.w then self.w:free() end
    if self.simge then self.simge:free() end
end
package.loaded["rm_pil"] = function(boy) return Pil:new{ boy = boy } end

-- Üst ortadaki siyah ada: burada bir pencere var demek. Kitaplıkta hep, okurken yalnız ortaya dokununca görünür.
package.loaded["rm_ada"] = function(bb, x, y, en)
    local w, h, kol = px(46), px(15), px(5)
    x, y = x + math.floor((en - w) / 2), y + px(7)
    bb:paintRoundedRect(x, y, w, h, Blitbuffer.COLOR_BLACK, math.floor(h / 2))
    local ox, oy = x + math.floor(w / 2), y + math.floor(h / 2) + px(2) -- içinde beyaz aşağı oku
    for i = 0, kol do
        local yy = oy - math.floor(i * 0.6)
        bb:paintRect(ox - i, yy, px(1.2), px(1.6), Blitbuffer.COLOR_WHITE)
        bb:paintRect(ox + i, yy, px(1.2), px(1.6), Blitbuffer.COLOR_WHITE)
    end
end

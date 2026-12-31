-- Dokunma işareti: bizim çizdiğimiz düğme, satır ve sekmelere dokununca o yer bir an siyaha döner; koleksiyon, seri gibi büyük yerlerde kalın çerçeve çıkar.
-- Kitap kapağında işaret yoktur: zaten "açılıyor" penceresi gelir.
-- İş uzun sürerse işaret iş bitene kadar durur. Bütün ekran yenilenmez, yalnız dokunulan yer. Kapatmak için bu dosyayı silin.
local logger = require("logger")
local Blitbuffer = require("ffi/blitbuffer")
local Geom = require("ui/geometry")
local UIManager = require("ui/uimanager")
local Screen = require("device").screen
local function px(n) return Screen:scaleBySize(n) end
local function bos() end

local function kopya(x, y, w, h)
    local b = Blitbuffer.new(w, h, Screen.bb:getType())
    b:blitFrom(Screen.bb, 0, 0, x, y, w, h)
    return b
end
local function ayni(a, b)
    local ffi = require("ffi")
    local n = tonumber(a.stride) * a.h
    return ffi.string(a.data, n) == ffi.string(b.data, n)
end
local function goster(x, y, w, h)
    local W, H = Screen:getWidth(), Screen:getHeight()
    if w >= W - px(8) then x, w = x + px(6), w - px(12) end
    local x2, y2 = math.min(W, math.floor(x + w)), math.min(H, math.floor(y + h))
    x, y = math.max(0, math.floor(x)), math.max(0, math.floor(y))
    w, h = x2 - x, y2 - y
    if w < px(10) or h < px(10) or w * h > W * H * 0.4 then return bos end
    local once = kopya(x, y, w, h)
    if h > px(110) then -- kapak, kart: resim ters dönmesin, çerçeve yeter
        Screen.bb:paintBorder(x, y, w, h, px(4), Blitbuffer.COLOR_BLACK, px(8))
    else -- köşeleri yuvarlak
        local r = math.min(px(10), math.floor(h / 2))
        for i = 0, r - 1 do
            local ic = math.floor(r - math.sqrt(r * r - (r - i - 0.5) ^ 2) + 0.5)
            Screen.bb:invertRect(x + ic, y + i, w - 2 * ic, 1)
            Screen.bb:invertRect(x + ic, y + h - 1 - i, w - 2 * ic, 1)
        end
        if h > 2 * r then Screen.bb:invertRect(x, y + r, w, h - 2 * r) end
    end
    local sonra = kopya(x, y, w, h)
    if h > px(110) then -- yalnız çerçeve yenilenir; hızlı yenileme kapağı bir an siyah beyaz yapıp koyulaştırıyordu
        local k = px(8)
        Screen:refreshFast(x, y, w, k); Screen:refreshFast(x, y + h - k, w, k)
        Screen:refreshFast(x, y + k, k, h - 2 * k); Screen:refreshFast(x + w - k, y + k, k, h - 2 * k)
    else
        Screen:refreshFast(x, y, w, h)
    end
    return function() -- iş bitti: yerine başka bir şey çizilmediyse eski hâli geri konur
        local simdi = kopya(x, y, w, h)
        if ayni(simdi, sonra) then
            Screen.bb:blitFrom(once, x, y, 0, 0, w, h)
            UIManager:setDirty(nil, "ui", Geom:new{ x = x, y = y, w = w, h = h })
        end
        once:free(); sonra:free(); simdi:free()
    end
end

-- işareti gösterir; dönen işlev iş bitince çağrılır
local suren -- aynı anda tek işaret: hızlı çift dokunmada ikincisi birincinin üstüne binmesin
package.loaded["rm_bas"] = function(x, y, w, h)
    if not (x and y and w and h) or suren and os.time() - suren < 5 then return bos end
    local ok, birak = pcall(goster, x, y, w, h)
    if not ok then logger.warn("pencere, dokunma işareti:", birak); return bos end
    suren = os.time()
    return function()
        suren = nil
        local iyi, hata = pcall(birak)
        if not iyi then logger.warn("pencere, dokunma işareti:", hata) end
    end
end

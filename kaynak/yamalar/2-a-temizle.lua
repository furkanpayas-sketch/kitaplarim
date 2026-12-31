-- Kapaklarda önceki sayfanın izi kalmasın: sayfa değişince ekran yalnız değişen noktaları yeniler, eski kapağın gölgesi kalır.
-- KACTA sayfa değişince bir, parmak durunca, yalnız kapakların yeri bir kez tazelenir (kitaptaki gibi). Arada hiç yanıp sönmez:
-- her duruşta tazelemek kullanıcıyı rahatsız etti ("selektör gibi", 27 Aralık 2026).
-- Sayfa değişiminin kendisi de çakmaz: "ui" yenilemesi resimlerde siyah-beyaz çakan türü (AUTO -> GC16) seçiyor; onun yerine kitap
-- sayfalarının kullandığı yumuşak tür (REAGL) kullanılır.
-- Resimler bununla da çevirişte bir kez çakar; hiç çakmayan hızlı tür (DU, noktalı) denendi, kapaklar soluk ve bozuk çıktı, geri alındı.
-- Kapatmak için bu dosyayı silin.
local BEKLE = 1       -- saniye: son sayfa çevirmeden sonra
local KACTA = 10      -- bu kadar sayfa değişince bir
local logger = require("logger")
local time = require("ui/time")
local UIManager = require("ui/uimanager")
local Screen = require("device").screen
local ekran, ust, alt, sayi = nil, 0, 0, 0

local yumusak -- bu ana kadar gelen ilk büyük "ui" yenilemesi yumuşak yapılır
local asil = Screen.refreshUIImp
if asil and Screen.refreshPartialImp then
    function Screen:refreshUIImp(x, y, w, h, ...)
        if yumusak and (h or 0) * 2 > self:getHeight() then
            local olur = UIManager:getTime() < yumusak
            yumusak = nil
            if olur then return self:refreshPartialImp(x, y, w, h, ...) end
        end
        return asil(self, x, y, w, h, ...)
    end
end

local temizle
temizle = function()
    local y = UIManager._window_stack
    local w = y[#y] and y[#y].widget
    if ekran and w ~= ekran then
        for _, p in ipairs(y) do
            if p.widget == ekran then return UIManager:scheduleIn(1.5, temizle) end -- üstünde pencere var: kapanınca
        end
        ekran = nil -- kitap açıldı
    end
    if not ekran then return end
    ekran, sayi = nil, 0
    local h = Screen:getHeight() - ust - alt
    if h <= 0 then return end
    local ok, hata = pcall(function()
        Screen:refreshFlashPartial(0, ust, Screen:getWidth(), h)
    end)
    if not ok then logger.warn("kitaplık, kapak temizliği:", hata) end
end
-- w: ekranı kaplayan pencere; u, a: üstte ve altta dokunulmayacak yer
package.loaded["rm_temizle"] = function(w, u, a)
    ekran, ust, alt = w, u or 0, a or 0
    yumusak = UIManager:getTime() + time.s(2)
    UIManager:unschedule(temizle)
    sayi = sayi + 1
    if sayi < KACTA then ekran = nil; return end
    UIManager:scheduleIn(BEKLE, temizle)
end

-- Kobo'daki gibi: sol kenarda parmağı yukarı/aşağı kaydırınca parlaklık, sağ kenarda ışığın sıcaklığı parmakla birlikte değişir.
-- Kitaplık ve koleksiyonlarda sağ kenar kaydırma çubuğunundur (2-remarkable.lua), sıcaklık orada ada penceresinden ayarlanır.
-- Ekrana "sıcaklık: %40" gibi bir yazı çıkmaz. Kapatmak için bu dosyayı silin; KOReader'ın kendi kenar hareketi geri gelir.
local KENAR = 1 / 10 -- kenar şeridinin genişliği (ekranın onda biri)
local TAM_YOL = 0.7  -- ekran boyunun bu kadarı 0'dan 100'e götürür
local BASLA = 0.02   -- bu kadar kaymadan önce ışığa dokunma

local Device = require("device")
local logger = require("logger")
local UIManager = require("ui/uimanager")
local Screen = Device.screen
if not Device:hasFrontlight() then return end

local etkin -- { sicak = bool, ilk = düzey, son = düzey }

local function duzey(sicak)
    local p = Device:getPowerDevice()
    if sicak then return p:frontlightWarmth() end
    return (p:frontlightIntensity() - p.fl_min) * 100 / (p.fl_max - p.fl_min)
end
local function ayarla(sicak, v, bitti)
    local p = Device:getPowerDevice()
    if sicak then return p:setWarmth(v) end
    local n = math.floor(p.fl_min + v * (p.fl_max - p.fl_min) / 100 + 0.5)
    -- parmak kalkmadan söndürme: ışık ağır ağır söner, geri çekince takılırdı
    if n > p.fl_min then p:setIntensity(n) elseif bitti then p:turnOffFrontlight() else p:setIntensity(p.fl_min + 1) end
end
local function hangi_kenar(yer)
    if not yer then return end
    for _, p in ipairs(UIManager._window_stack or {}) do
        local ad = p.widget and p.widget.name
        if ad == "ScreenSaver" or ad == "ScreenSaverLock" then return end
        -- klavyenin üstünde kaydırma harf seçer, ışığa dokunma
        if ad == "VirtualKeyboard" and p.widget.dimen and yer.y >= Screen:getHeight() - p.widget.dimen.h then return end
    end
    local w = Screen:getWidth()
    if yer.x < w * KENAR then return "sol" end
    if yer.x >= w * (1 - KENAR) and Device:hasNaturalLight() then
        local kitaplik = package.loaded["rm_kitaplik_ustte"]
        if kitaplik and kitaplik() then return end
        return "sag"
    end
end
local function surukle(yukari)
    local v = math.floor(math.max(0, math.min(100, etkin.ilk + yukari / (Screen:getHeight() * TAM_YOL) * 100)) + 0.5)
    if math.abs(v - etkin.son) >= 2 or ((v == 0 or v == 100) and v ~= etkin.son) then
        ayarla(etkin.sicak, v)
        etkin.son = v
    end
end
local function basla(kenar)
    local v = duzey(kenar == "sag")
    etkin = { sicak = kenar == "sag", ilk = v, son = v }
end
local function bitir()
    if etkin and not etkin.sicak and etkin.son == 0 and etkin.ilk ~= 0 then ayarla(false, 0, true) end
    if etkin and etkin.sicak and etkin.son ~= etkin.ilk and package.loaded["rm_aksam"] then package.loaded["rm_aksam"].ogren(etkin.son) end -- 2-aksam-isigi.lua
    etkin = nil
    Device:getPowerDevice():updateResumeFrontlightState()
end

-- hareket bizimse true
local function isle(g)
    if g.ges == "pan" then
        if g.mousewheel_direction or not g.relative then return false end
        local dx, dy = g.relative.x, g.relative.y
        if not etkin then
            local kenar = hangi_kenar(g.start_pos)
            if not kenar or math.abs(dy) < Screen:getHeight() * BASLA or math.abs(dy) < 2 * math.abs(dx) then return false end
            basla(kenar)
        end
        surukle(-dy)
        return true
    elseif g.ges == "swipe" then -- hızlı kaydırma: arada pan gelmemiş olabilir
        local dy = g.end_pos and g.pos and g.end_pos.y - g.pos.y
        if not etkin then
            local kenar = (g.direction == "north" or g.direction == "south") and hangi_kenar(g.pos)
            if not kenar or not dy then return false end
            basla(kenar)
        end
        if dy then surukle(-dy) end
        bitir()
        return true
    elseif etkin and (g.ges == "pan_release" or g.ges == "multiswipe") then
        bitir()
        return true
    end
    if etkin and g.ges ~= "touch" then etkin = nil end
    return false
end

-- KOReader'ın kendi hareketleri de yazı göstermesin
pcall(function()
    local DL = require("device/devicelistener")
    for _, ad in ipairs({ "onShowIntensity", "onShowWarmth" }) do
        if DL[ad] then DL[ad] = function() return true end end
    end
end)

-- Bütün ekranlarda çalışsın: hareketi pencerelere dağılmadan önce yakala.
local sendEvent = UIManager.sendEvent
function UIManager:sendEvent(olay)
    if olay and olay.handler == "onGesture" and olay.args and olay.args[1] then
        local ok, bizim = pcall(isle, olay.args[1])
        if not ok then
            logger.warn("kenar ışığı:", bizim)
            etkin = nil
        elseif bizim then
            return true
        end
    end
    return sendEvent(self, olay)
end

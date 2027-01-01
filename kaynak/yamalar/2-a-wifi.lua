-- Pilin solundaki Wi-Fi işareti: kaç çizgisi doluysa sinyal o kadar güçlü, kapalıyken üstü çizili. Dokununca İnternet penceresi açılır.
-- Ana sayfa, koleksiyonlar, Listelerim ve kitabın üst çubuğu aynı yerde gösterir. Wi-Fi'yi kendisi açmaz. Kapatmak için bu dosyayı silin.
local Device = require("device")
local Geom = require("ui/geometry")
local IconWidget = require("ui/widget/iconwidget")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local Screen = Device.screen
local function px(n) return Screen:scaleBySize(n) end
local BOY, ARA = 20, 12 -- işaretin boyu, pille arası
local olculen, olcum_ani, yazildi = nil, 0, false

-- Wi-Fi çipi gücü üç türlü söyleyebilir: dBm (-60), 256 eklenmiş dBm (196), yüzde (72; programdan -184 diye de gelir). Hepsi dBm olur.
local function dbm(d)
    if not d then return end
    if d < -110 then d = d + 256 end
    if d > 100 then d = d - 256 end
    if d > 0 then d = d / 2 - 95 end
    return d < 0 and d or nil
end
local function not_dus(nereden, ham) -- ham değer bir kez kayda geçer: yanlış görünürse cihazda ne geldiği bilinsin
    if yazildi then return end
    yazildi = true
    logger.info("wifi işareti,", nereden, tostring(ham))
end
local function arayuz() return require("ui/network/manager"):getNetworkInterfaceName() or "eth0" end
local function listeden() -- dBm, çekirdeğin listesinden
    local ad = arayuz()
    local f = io.open("/proc/net/wireless", "r")
    if f then
        local s = f:read("*a") or ""; f:close()
        for l in s:gmatch("[^\n]+") do
            local a, k, d = l:match("^%s*([%w_%-]+):%s*%S+%s+(%S+)%s+(%-?%d+)")
            if a == ad then
                not_dus("listeden:", k .. " " .. d)
                return dbm(tonumber(d))
            end
        end
    end
end
local function programdan() -- listede yoksa Wi-Fi programına sorulur; çizim beklemesin diye arkadan
    local c = require("lj-wpaclient/wpaclient").new("/var/run/wpa_supplicant/" .. arayuz())
    if not c then return end
    local ok, r = pcall(function() return c:sendCmd("SIGNAL_POLL", true) end)
    pcall(function() c:close() end)
    r = ok and type(r) == "string" and r:match("RSSI=(%-?%d+)") or nil
    not_dus("programdan:", r or "ölçülemedi")
    return dbm(tonumber(r))
end
local function dis(d) return d >= -60 and 4 or d >= -68 and 3 or d >= -76 and 2 or 1 end
local cizilen, bolge, bakilan -- son çizilen işaret, yeri, bağlanmayı kaç kez bekledik
local durum
local function tazele() -- işaret değiştiyse yalnız onun yeri yenilenir; kitap sayfasına dokunulmaz, üst çubuk açıksa yenilenir
    local rui = package.loaded["apps/reader/readerui"]
    if not bolge then return end
    if rui and rui.instance then
        local w = UIManager.getTopmostVisibleWidget and UIManager:getTopmostVisibleWidget()
        if not w or w.name ~= "okuma_cubugu" and w.name ~= "okuma_ust" then return end
    end
    if durum() ~= cizilen then UIManager:setDirty("all", "ui", bolge) end
end
local function bak() -- "bağlanıyor" diye tek çizgi çizildi: bağlanınca bir dakika beklemeden düzelsin
    bakilan = bakilan + 1
    local nm = require("ui/network/manager")
    if nm:isWifiOn() and not nm:isConnected() and bakilan < 15 then return UIManager:scheduleIn(2, bak) end
    bakilan = nil
    tazele()
end
durum = function() -- "kapali" ya da dolu çizgi sayısı (1-4)
    local nm = require("ui/network/manager")
    if not nm:isWifiOn() then olculen = nil; olcum_ani = 0; return "kapali" end
    if not nm:isConnected() then olculen = nil; olcum_ani = 0; return 1 end -- bağlanıyor
    if os.time() - olcum_ani >= 20 then
        olcum_ani = os.time()
        local ok, d = pcall(listeden)
        if ok and d then olculen = d
        else UIManager:scheduleIn(0.5, function()
            local iyi, r = pcall(function() return nm:isConnected() and programdan() end)
            olculen = iyi and r or nil
            if not iyi then logger.warn("wifi işareti:", r) end
            tazele()
        end) end
    end
    return olculen and dis(olculen) or 4 -- sinyali söylemeyen cihazda bağlıysa dolu
end
local function var() return not Device.hasWifiToggle or Device:hasWifiToggle() end
local function pil_en()
    local pil = package.loaded["rm_pil"]
    if not pil then return 0 end
    local p = pil(16); local w = p:getSize().w; p:free()
    return w
end
-- sag: pilin sol kenarı, y: satırın üstü, h: pilin boyu
local function ciz(bb, sag, y, h)
    if not var() then return end
    local ok, hata = pcall(function()
        local b = px(BOY)
        cizilen = durum()
        bolge = Geom:new{ x = sag - px(ARA) - b, y = y + math.floor((h - b) / 2), w = b, h = b }
        if cizilen == 1 and not bakilan and not require("ui/network/manager"):isConnected() then bakilan = 0; UIManager:scheduleIn(2, bak) end
        local s = IconWidget:new{ icon = "rm.wifi-" .. cizilen, width = b, height = b, alpha = true }
        s:paintTo(bb, sag - px(ARA) - b, y + math.floor((h - b) / 2)); s:free()
    end)
    if not ok then logger.warn("wifi işareti:", hata) end
end
-- Dokunma yeri: işaretin solu ve sağı (sağından sonrası pilin). en: ekranın eni, k: kenar boşluğu
local function yer(en, k)
    if not var() or not package.loaded["rm_kablosuz"] then return end
    local sag = en - k - pil_en() - math.floor(px(ARA) / 2)
    return sag - px(BOY) - px(20), sag
end
local function ac(ui)
    UIManager:nextTick(function()
        local ok, hata = pcall(function() package.loaded["rm_kablosuz"].pencere(ui) end)
        if not ok then logger.warn("wifi işareti:", hata) end
    end)
end
package.loaded["rm_wifi"] = { ciz = ciz, yer = yer, ac = ac, var = var, dis = dis, durum = durum }

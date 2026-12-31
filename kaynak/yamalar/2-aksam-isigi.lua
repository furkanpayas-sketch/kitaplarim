-- Akşam ışığı: yatma saatine iki saat kala ışık yavaş yavaş sararır, gece öyle kalır, sabah 5-7 arasında eski hâline döner.
-- Yeri: üstten açılan ışık penceresindeki "Akşam kendiliğinden sararsın" satırı (2-pencere.lua). Işığı değiştiren KOReader'ın "autowarmth" eklentisidir;
-- burada yalnız saatleri sade bir pencereden verilir. Gece görünümüne (siyah sayfa) karışmaz. Kapatmak için pencerede "Kapalı" seçin, sonra bu dosyayı silin.
local SABAH, GUN = 5, 7 -- saat 5'te açılmaya başlar, 7'de gündüz hâli
local SAATLER = { 21, 22, 23, 24 }

local Device = require("device")
local UIManager = require("ui/uimanager")
local logger = require("logger")
if not Device:hasNaturalLight() then return end
local G = G_reader_settings

local function oku()
    local a = G:readSetting("rm_aksam")
    return type(a) == "table" and a or { acik = false, saat = 22, gece = 80, gunduz = 0 }
end
local function simdi() local t = os.date("*t"); return t.hour + t.min / 60 end
local function gunduz_mu(a, s) return s >= GUN and s < a.saat - 2 end
local function gece_mi(a, s) return s >= a.saat or s < SABAH end
local function eklenti()
    for _, ad in ipairs({ "apps/reader/readerui", "apps/filemanager/filemanager" }) do
        local ui = package.loaded[ad] and package.loaded[ad].instance
        if ui and ui.autowarmth then return ui.autowarmth end
    end
end
local function uygula(a)
    G:saveSetting("rm_aksam", a)
    local d, g, s = a.gunduz, a.gece, a.saat
    local saat = { 0, 4, 4.5, SABAH, GUN, 13, s - 2, s, 24, 24, 24 } -- eklentinin on bir durağı
    local isi = { g, g, g, g, d, d, d, g, g, g, g }
    G:saveSetting("autowarmth_scheduler_times", saat)
    G:saveSetting("autowarmth_warmth", isi)
    G:saveSetting("autowarmth_activate", a.acik and 2 or 0)
    G:saveSetting("autowarmth_easy_mode", true)
    G:saveSetting("autowarmth_control_warmth", true)
    G:saveSetting("autowarmth_control_nightmode", false)
    G:saveSetting("autowarmth_fl_off_during_day", false)
    local e = eklenti()
    if not e then return end
    e.scheduler_times, e.warmth, e.activate, e.easy_mode = saat, isi, a.acik and 2 or 0, true
    e.control_warmth, e.control_nightmode, e.fl_off_during_day = true, false, false
    e.onToggleNightMode, e.onSetNightMode = nil, nil
    UIManager:unschedule(e.scheduleNextWarmthChange)
    e:scheduleMidnightUpdate(true) -- o saatin ışığını hemen verir, sonrakini kurar
end
local function kur(acik, saat)
    local a = oku()
    if acik and not a.acik and gunduz_mu({ saat = 22 }, simdi()) then a.gunduz = Device:getPowerDevice():frontlightWarmth() or 0 end
    local once = a.acik
    a.acik, a.saat = acik, saat or a.saat
    uygula(a)
    if once and not acik then Device:getPowerDevice():setWarmth(a.gunduz) end
end
local function durum()
    local a = oku()
    return a.acik and a.saat .. ":00" or "Kapalı"
end
local function ogren(v) -- sıcaklık elle değiştirildi: o saatlerin (gündüz ya da gece) yeni ayarı olsun, uykudan uyanınca eskisine dönmesin
    local a, s = oku(), simdi()
    if not a.acik then return end
    v = math.floor(v + 0.5)
    if gunduz_mu(a, s) then a.gunduz = v elseif gece_mi(a, s) then a.gece = v else return end
    uygula(a)
end
local function guvenli(ad, f)
    return function(...)
        local ok, r = pcall(f, ...)
        if ok then return r end
        logger.warn("akşam ışığı,", ad, r)
    end
end

local function pencere(ui, geri)
    local P = package.loaded["rm_pencere"]
    local en, p = P.en(), P.pencere{ yer = "ust", ui = ui, name = "rm_aksam" }
    local l = { { text = "Kapalı", secili = function() return not oku().acik end, callback = function() kur(false); p:yenile() end } }
    for _, s in ipairs(SAATLER) do
        l[#l + 1] = { text = s .. ":00", secili = function() local a = oku(); return a.acik and a.saat == s end, callback = function() kur(true, s); p:yenile() end }
    end
    local don
    don = function() uygula(oku()) end
    local isi = P.kaydirac{ icon = "rm.isi", text = "Gece ne kadar sarı olsun", width = en, oran = oku().gece / 100,
        sag = function(o) return "%" .. math.floor(o * 100 + 0.5) end,
        degisti = function(o, bitti) -- çekerken gösterir, bırakınca o saatin ışığına döner
            local v = math.floor(o * 100 + 0.5)
            Device:getPowerDevice():setWarmth(v)
            if not bitti then return end
            local a, once = oku(), nil
            a.gece = v
            G:saveSetting("rm_aksam", a)
            UIManager:unschedule(don)
            if a.acik then UIManager:scheduleIn(1.5, don)
            else UIManager:scheduleIn(1.5, function() Device:getPowerDevice():setWarmth(p.rm_ilk) end) end
        end }
    p.rm_ilk = Device:getPowerDevice():frontlightWarmth() or 0
    p:kur({ P.baslik("Akşam ışığı", nil, en, function() p:kapat(); geri() end), P.bosluk(8),
        require("ui/widget/textboxwidget"):new{ text = "Yatma saatine iki saat kala ışık yavaş yavaş sararır, sabah kendiliğinden eski hâline döner.",
            face = require("ui/font"):getFace("cfont", 17), width = en, line_height = 0.25 },
        P.bosluk(14), P.yazi("Yatma saatin", 17, nil, en), P.bosluk(6),
        P.dugmeler(l, en, { tur = "zemin" }), P.bosluk(14), isi })
    p:ac()
end

package.loaded["rm_aksam"] = { durum = guvenli("durum", durum) , ac = guvenli("pencere", pencere), ogren = guvenli("öğrenme", ogren), kur = kur }

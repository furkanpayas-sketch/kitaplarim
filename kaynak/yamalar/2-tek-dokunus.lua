-- Okurken Arapça, Osmanlıca ya da (İngilizce kitapta) İngilizce bir kelimeye, tanıtım kartı olan bir kişinin adına bir kez dokununca sözlük açılır (basılı tutmak gerekmez).
-- Kelimenin dışına, günlük Türkçe kelimelere ya da ekranın sağ/sol kenarına dokunmak eskisi gibidir (üstte ve altta menü açılır). Kapatmak için bu dosyayı silin.
local BOLGE = { ratio_x = 0.15, ratio_y = 0, ratio_w = 0.7, ratio_h = 1 }
local UST_ALT = 0.1 -- Latin harfli kelimede sayfanın üst ve alt onda biri menüye kalır

local ReaderUI = require("apps/reader/readerui")
local logger = require("logger")

local function ingilizce_kitap(ui)
    local dil = ui.doc_props and ui.doc_props.language
    local turkce = package.loaded["rm_turkce_kitap"] -- 2-dil.lua
    return type(dil) == "string" and dil:lower():match("^en") ~= nil and not (turkce and turkce(ui.document.file))
end
local function acilir(ui, w, ges, k) -- bu kelime tek dokunuşta açılsın mı
    if w:find("[\216-\219][\128-\191]") then return true end
    local boy = require("device").screen:getHeight()
    if ges.pos.y < boy * UST_ALT or ges.pos.y > boy * (1 - UST_ALT) then return false end
    if ingilizce_kitap(ui) then return w:find("%a%a") ~= nil and not w:find("%d") end
    local kisi = package.loaded["rm_kisi"] -- 2-tanit.lua
    if kisi then
        local ok, r = pcall(kisi, ui, k)
        if not ok then logger.warn("tek dokunuş, kişi:", r) elseif r then return true end
    end
    local o = package.loaded["rm_osmanlica"]
    return o ~= nil and o.bilir ~= nil and o.bilir(w)
end

local function dokun(ui, ges)
    local h = ui.highlight
    if not ui.rolling or not h or h.hold_pos or h.select_mode or ui.view.view_mode ~= "page" then return false end
    local yer = ui.view:screenToPageTransform(ges.pos)
    local k = yer and ui.document:getWordFromPosition(yer, true)
    if not k or not k.word or not k.sbox then return false end
    local b = k.sbox
    if yer.x < b.x or yer.x > b.x + b.w or yer.y < b.y or yer.y > b.y + b.h then return false end
    if not acilir(ui, k.word, ges, k) then return false end
    -- KOReader'ın kendi "kelimeye basılı tut" yolu: seçim, sözlük ve işaretleme düğmeleri aynı kalır
    h:onHold(nil, ges)
    if not h.hold_pos then return false end
    h:onHoldRelease()
    return true
end

local init = ReaderUI.init
function ReaderUI:init(...)
    local sonuc = init(self, ...)
    local ok, hata = pcall(function()
        self:registerTouchZones({ {
            id = "rm_kelime", ges = "tap", screen_zone = BOLGE,
            overrides = { "tap_forward", "tap_backward", -- üstte ve altta da önce kelime, kelime yoksa menü
                "readermenu_tap", "readermenu_ext_tap", "readerconfigmenu_tap", "readerconfigmenu_ext_tap" },
            handler = function(ges)
                local iyi, oldu = pcall(dokun, self, ges)
                if not iyi then logger.warn("tek dokunuş:", oldu) end
                return iyi and oldu
            end,
        } })
        local dg = self.touch_zone_dg
        for _, ad in ipairs({ "tap_link", "readerhighlight_tap", "readerhighlight_tap_select_mode" }) do
            if dg:checkNode(ad) then dg:addNodeDep("rm_kelime", ad) end
        end
        if dg:checkNode("rm_orta") then dg:addNodeDep("rm_orta", "rm_kelime") end
        self:registerTouchZones({})
    end)
    if not ok then logger.warn("tek dokunuş kurulamadı:", hata) end
    return sonuc
end

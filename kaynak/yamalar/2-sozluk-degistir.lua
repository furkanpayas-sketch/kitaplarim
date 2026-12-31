-- Sözlük penceresinde tek düğme: Osmanlıca açıldıysa "İngilizce sözlük", başka sözlük açıldıysa "Osmanlıca sözlük".
-- Aynı kelimeyi öteki sözlükte açar; orada yoksa söyler, açık pencere kalır. Kapatmak için bu dosyayı silin.
local OSM, ING = "Osmanlıca sözlük", "İngilizce - Türkçe Sözlük"

local InfoMessage = require("ui/widget/infomessage")
local ReaderDictionary = require("apps/reader/modules/readerdictionary")
local UIManager = require("ui/uimanager")
local logger = require("logger")

local function kelime(p) return type(p.word) == "string" and p.word or "" end
local function osmanlicada(p) return p.results and p.results[1] and p.results[1].dict == OSM end
local function uygun(p) -- kısa, Latin harfli seçim
    local w = kelime(p)
    return not p.is_wiki and #w > 1 and #w <= 80 and w:find("%a") ~= nil and not w:find("[\216-\219][\128-\191]")
end

local function ingilizcede(D, w)
    package.loaded["rm_yalniz_ingilizce"] = true
    local ok, R = pcall(function()
        local r = D:startSdcv(w, { ING }, false)
        if type(r) == "table" and r[1] and r[1].no_result and w:find("'") then r = D:startSdcv((w:gsub("'.*$", "")), { ING }, false) end
        return r
    end)
    package.loaded["rm_yalniz_ingilizce"] = nil
    if not ok then error(R) end
    local t = {}
    for _, r in ipairs(type(R) == "table" and R or {}) do if r.dict == ING then t[#t + 1] = r end end
    return t
end
local function degistir(D, p)
    local w, ing = kelime(p), osmanlicada(p)
    local R
    if ing then R = ingilizcede(D, w)
    else
        local o = package.loaded["rm_osmanlica"]
        R = { o and o.elle(D, w) }
    end
    if not R[1] then
        UIManager:show(InfoMessage:new{ text = "“" .. w .. "” " .. (ing and "İngilizce" or "Osmanlıca") .. " sözlükte yok.", timeout = 3 })
        return
    end
    local kutu, bag, bitince = p.word_boxes, p.selected_link, p.dict_close_callback
    D.highlight, D._lookup_start_time = p.highlight, UIManager:getTime()
    p.dict_close_callback = nil -- yeni pencere kapanınca çalışacak
    p:onClose(true) -- seçim yerinde kalır
    D:showDict(w, R, kutu, bag, bitince)
end

local init = ReaderDictionary.init
function ReaderDictionary:init(...)
    local sonuc = init(self, ...)
    local ok, hata = pcall(function()
        self:addToDictButtons({
            id = "rm_sozluk", conditional = true, row_group = "rm",
            text = OSM,
            show_func = function(p) return uygun(p) and not osmanlicada(p) end,
            callback = function(p)
                local iyi, h = pcall(degistir, self, p)
                if not iyi then logger.warn("sözlük değiştir:", h) end
            end,
        })
        self:addToDictButtons({
            id = "rm_sozluk_ing", text = "İngilizce sözlük", conditional = true, row_group = "rm",
            show_func = function(p) return uygun(p) and osmanlicada(p) end,
            callback = function(p)
                require("ui/trapper"):wrap(function()
                    local iyi, h = pcall(degistir, self, p)
                    if not iyi then logger.warn("sözlük değiştir:", h) end
                end)
            end,
        })
    end)
    if not ok then logger.warn("sözlük düğmesi kurulamadı:", hata) end
    return sonuc
end

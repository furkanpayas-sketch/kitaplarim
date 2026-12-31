-- Sözlükte bulunamayan kelimeler kendiliğinden bir listeye yazılır (koreader/settings/bulunamayan.lua). Kobo Mac'e bağlanınca
-- yükleyici/bulunamayan.py listeyi alır, kelimeler sözlüğe eklenir. "Bulunamadı" penceresi de sade olur. Kapatmak için bu dosyayı silin.
local ButtonDialog = require("ui/widget/buttondialog")
local DataStorage = require("datastorage")
local LuaSettings = require("luasettings")
local ReaderDictionary = require("apps/reader/modules/readerdictionary")
local UIManager = require("ui/uimanager")
local logger = require("logger")

local function yaz(D, kelime)
    local k = kelime:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
    local _, bosluk = k:gsub(" ", "")
    if #k < 2 or #k > 80 or bosluk > 2 or not k:find("[%a\128-\255]") then return false end -- cümle ya da sayı
    local ui = D.ui or {}
    local L = LuaSettings:open(DataStorage:getSettingsDir() .. "/bulunamayan.lua")
    local t = L:readSetting("kelime", {})
    local e = t[k] or { n = 0 }
    e.n, e.z = e.n + 1, os.date("%Y-%m-%d %H:%M")
    e.kitap = ui.document and ui.document.file or e.kitap
    pcall(function() -- kelimenin geçtiği cümle: anlamı ona göre yazılır
        local h = ui.highlight
        if h and h.selected_text and h.getSelectedWordContext then
            local a, b = h:getSelectedWordContext(12)
            if a or b then e.cumle = ((a or "") .. " [" .. k .. "] " .. (b or "")):gsub("%s+", " ") end
        end
    end)
    t[k] = e
    L:saveSetting("kelime", t)
    L:flush()
    return true
end

local eski = ReaderDictionary.showNoResultsDialog
function ReaderDictionary:showNoResultsDialog(word, dict_names, fuzzy, boxes, link, bitince, iptal)
    local ok, yazildi = pcall(yaz, self, word)
    if not ok then logger.warn("bulunamayan:", yazildi) end
    if fuzzy then return eski(self, word, dict_names, fuzzy, boxes, link, bitince, iptal) end
    self:dismissLookupInfo()
    local d
    local devam
    d = ButtonDialog:new{
        title = "“" .. word .. "” sözlükte yok." .. (ok and yazildi and "\n\nEklenecek kelimeler listesine yazıldı." or ""),
        title_align = "center",
        buttons = {
            { { text = "Benzer kelimelere bak", callback = function()
                devam = true
                UIManager:close(d)
                require("ui/trapper"):wrap(function() self:stardictLookup(word, dict_names, true, boxes, link, bitince) end)
            end } },
            { { text = "Tamam", id = "close", callback = function() UIManager:close(d) end } },
        },
    }
    local kapaninca = d.onCloseWidget
    d.onCloseWidget = function(...)
        if not devam and iptal then devam = true; pcall(iptal) end -- seçim kalksın
        if kapaninca then return kapaninca(...) end
    end
    UIManager:show(d)
    return true
end

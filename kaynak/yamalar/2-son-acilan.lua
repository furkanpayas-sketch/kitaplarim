-- Kütüphanede son açılan kitap en başta: "son okunan" sıralaması dosya tarihine değil okuma geçmişine bakar.
-- (Kart, dosya tarihini yalnız gün olarak tutar; hafif kopyası açılan kitapta ise tarih hiç değişmez.)
-- Hiç açılmamış kitaplar ve klasörler ada göre dizilir. Kapatmak için bu dosyayı silin.
local BookList = require("ui/widget/booklist")
local ffiUtil = require("ffi/util")
local logger = require("logger")

local sira = BookList.collates and BookList.collates.access
if not sira then logger.warn("son açılan: sıralama bulunamadı"); return end

if not G_reader_settings:readSetting("rm_son_acilan") then -- bir kez; sonradan menüden değiştirilebilir
    G_reader_settings:saveSetting("collate", "access")
    G_reader_settings:saveSetting("rm_son_acilan", true)
end

sira.init_sort_func = function()
    local acilis = {} -- dosya -> son açılış
    local ok, hata = pcall(function()
        for _, x in ipairs(require("readhistory").hist) do
            acilis[x.file] = math.max(acilis[x.file] or 0, x.time or 0)
        end
        local harita = package.loaded["hafif_harita"] -- 2-hafif.lua: asıl kitap -> hafif kopyası
        if type(harita) == "table" then
            for asil, hafif in pairs(harita) do
                if acilis[hafif] then acilis[asil] = math.max(acilis[asil] or 0, acilis[hafif]) end
            end
        end
    end)
    if not ok then logger.warn("son açılan:", hata) end
    return function(a, b)
        local x, y = acilis[a.path or a.file] or 0, acilis[b.path or b.file] or 0
        if x ~= y then return x > y end
        return ffiUtil.strcoll(a.text, b.text)
    end
end

-- Kitaba ya da klasöre basılı tutunca açılan menü: önde yalnız sık kullanılanlar, gerisi "Diğer…" altında.
-- KOReader'ın kendi düğmeleri kullanılır, yalnız yerleri ve adları değişir; tanınmayan yeni düğme "Diğer…" içinde görünür.
-- Kapatmak için bu dosyayı silin.
local BookList = require("ui/widget/booklist")
local ButtonDialog = require("ui/widget/buttondialog")
local TextBoxWidget = require("ui/widget/textboxwidget")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local _ = require("gettext")

local AD = { -- KOReader'daki yazı -> bizdeki yazı
    ["Collections…"] = "Koleksiyona ekle",
    ["Bookmarks"] = "Altını çizdiklerim",
    ["Book information"] = "Kitap bilgisi",
    ["Book description"] = "Kitap hakkında",
    ["Book cover"] = "Kapağı göster",
    ["Remove from collection"] = "Koleksiyondan çıkar",
    ["Remove from history"] = "Listeden çıkar",
    ["Show folder"] = "Klasörünü aç",
    ["Reset"] = "Okuma kaydını sıfırla",
    ["Open with…"] = "Başka yolla aç",
    ["Export highlights"] = "Çizdiklerimi dışa aktar",
    ["Set as HOME folder"] = "Ana klasör yap",
    ["Select"] = "Seç",
    ["Ignore cover"] = "Kapağı kullanma",
    ["Unignore cover"] = "Kapağı kullan",
    ["Ignore metadata"] = "Dosya adını göster",
    ["Unignore metadata"] = "Kitap adını göster",
    ["Refresh cached book information"] = "Kapağı ve adı yenile",
}
local ON_KITAP = { "Collections…", "Bookmarks", "Book information", "Book description", "Remove from collection", "Remove from history", "Delete" }
local ON_KLASOR = { "Rename", "Select", "Show folder" }

local function ikili(t) -- düğmeleri ikişer ikişer sıralara böler
    local s = {}
    for i = 1, #t, 2 do s[#s + 1] = { t[i], t[i + 1] } end
    return s
end
local function duzenle(o, oge)
    local yol = oge.path or oge.file
    local kitap = oge.is_file or oge.file ~= nil
    local durum, bilinen, kalan = nil, {}, {}
    local okunuyor = BookList.getBookStatusString and BookList.getBookStatusString("reading", false, true)
    local anahtar = {}
    for _i, l in ipairs({ ON_KITAP, ON_KLASOR }) do for _j, k in ipairs(l) do anahtar[_(k)] = k end end
    for k in pairs(AD) do anahtar[_(k)] = k end
    for _i, sira in ipairs(o.buttons) do
        if not durum and okunuyor and sira[1] and sira[1].text and sira[1].text:sub(1, #okunuyor) == okunuyor then
            durum = sira
        else
            for _j, d in ipairs(sira) do
                if d.enabled ~= false then -- basılamayan düğme yer kaplamasın
                    local k = anahtar[d.text]
                    if k and not bilinen[k] then bilinen[k] = d end
                    if k and AD[k] then d.text = AD[k] end
                    kalan[#kalan + 1] = d
                end
            end
        end
    end
    local on, onde = {}, {}
    for _i, k in ipairs(kitap and ON_KITAP or ON_KLASOR) do
        local d = bilinen[k]
        if d then on[#on + 1] = d; onde[d] = true end
    end
    local diger = {}
    for _i, d in ipairs(kalan) do if not onde[d] then diger[#diger + 1] = d end end

    local pencere
    local function goster(b)
        pencere.buttons, pencere.layout, pencere.cropping_widget = b, nil, nil
        pencere:reinit()
        UIManager:setDirty("all", "ui")
    end
    local ilk = ikili(on)
    if durum then table.insert(ilk, 1, durum) end
    if #diger > 0 then
        if #ilk == 0 then
            ilk = ikili(diger)
        else
            local ikinci = ikili(diger)
            ikinci[#ikinci + 1] = { { text = "‹ Geri", callback = function() goster(ilk) end } }
            ilk[#ilk + 1] = { { text = "Diğer…", callback = function() goster(ikinci) end } }
        end
    end
    if #ilk == 0 then return end

    local baslik, alt
    if kitap then
        local A = package.loaded["rm_aciliyor"] -- 2-aciliyor.lua
        if A and yol then baslik, alt = A.ad_yazar(yol) end
    elseif yol then
        baslik = (yol:gsub("/+$", ""):match("([^/]+)$") or ""):gsub("^%d%d ", "")
    end
    if baslik and baslik ~= "" then
        local B = TextBoxWidget
        if B.PTF_HEADER then baslik = B.PTF_HEADER .. B.PTF_BOLD_START .. baslik .. B.PTF_BOLD_END end
        o.title = baslik .. ((alt and alt ~= "") and "\n" .. alt or "")
    end
    o.buttons = ilk
    return function(w) pencere = w end
end

local function sar(sinif, ad)
    local asil = sinif and sinif[ad]
    if not asil then logger.warn("tut menüsü: yer bulunamadı"); return end
    sinif[ad] = function(self, oge, ...)
        if type(oge) ~= "table" then return asil(self, oge, ...) end
        local eski, yeni = rawget(ButtonDialog, "new"), ButtonDialog.new
        ButtonDialog.new = function(s, o)
            ButtonDialog.new = eski -- yalnız ilk pencere
            local ok, kur
            if type(o) == "table" and type(o.buttons) == "table" then
                local asil_dugme, asil_baslik = o.buttons, o.title
                ok, kur = pcall(duzenle, o, oge)
                if not ok then
                    logger.warn("tut menüsü:", kur)
                    o.buttons, o.title, kur = asil_dugme, asil_baslik, nil
                end
            end
            local w = yeni(s, o)
            if kur then kur(w) end
            return w
        end
        local t = table.pack(pcall(asil, self, oge, ...))
        ButtonDialog.new = eski
        if not t[1] then error(t[2], 0) end
        return table.unpack(t, 2, t.n)
    end
end
sar(require("ui/widget/filechooser"), "onMenuHold")
sar(require("apps/filemanager/filemanagerhistory"), "onMenuHold")
sar(require("apps/filemanager/filemanagercollection"), "onMenuHold")
sar(require("apps/filemanager/filemanagerfilesearcher"), "onMenuHold")

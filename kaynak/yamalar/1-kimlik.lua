-- Altyapının adı ekranda görünmez, kendi güncellemesi yapılamaz (bizim eklediklerimizi bozar). Altyapı yalnız bizim kurulum paketimizle yenilenir.
-- "Hakkında"daki tek satır ve lisans kalır: başkasına verilen kopyada açık kaynak lisansının (AGPL v3) şartı.
-- MENU: sistemin adı; Kobo'nun kendi menüsünde bizi açan düğmede de yazar (2-menu-adi.lua'daki SISTEM ile aynı olsun). SOZ: cümle içinde altyapının adı yerine geçen söz.
local MENU, SOZ = "Kobo Duo", "Sistem"
local ANA = require("datastorage"):getDataDir()
local NM = os.getenv("RM_NM") or "/mnt/onboard/.adds/nm"

-- 1) Güncelleme kapalı -------------------------------------------------------------
package.preload["ui/otamanager"] = function() -- bütün işlevleri boş
    return setmetatable({}, { __index = function() return function() end end })
end
pcall(os.remove, ANA .. "/ota/koreader.updated.tar") -- yarım kalmış indirme varsa kurulmasın

-- 2) Ad ----------------------------------------------------------------------------
local EK = { ["ın"] = "in", ["ı"] = "i", ["a"] = "e", ["ya"] = "e", ["da"] = "de", ["dan"] = "den", ["la"] = "le" }
local function sade(s)
    if type(s) ~= "string" or not s:find("[Kk][Oo][Rr][Ee]?[Aa]?[Dd][Ee][Rr]") then return s end
    s = s:gsub("https?://[%w%./]*koreader[%w%./]*", "") -- altyapının sayfasına yönlendirme yok
    s = s:gsub("KO[Rr][Ee]?ader(['’])([a-zı]+)", function(_, ek) return SOZ .. (EK[ek] or ek) end)
    for _, e in ipairs({ { "uygulamasından", "uygulamadan" }, { "uygulamasını", "uygulamayı" }, { "uygulamasının", "uygulamanın" }, { "uygulaması", "uygulama" }, { "uygulama", "uygulama" } }) do
        s = s:gsub("^KO[Rr][Ee]?ader " .. e[1] .. "%f[^%a\128-\255]", "U" .. e[2]:sub(2)):gsub("([%.!?]%s+)KO[Rr][Ee]?ader " .. e[1] .. "%f[^%a\128-\255]", "%1U" .. e[2]:sub(2))
            :gsub("KO[Rr][Ee]?ader " .. e[1] .. "%f[^%a\128-\255]", e[2])
    end
    s = s:gsub("KO[Rr][Ee]?ader uygulama", "uygulama")
    return (s:gsub("KO[Rr][Ee]?ader", SOZ))
end
package.loaded["rm_kimlik"] = { sade = sade, menu = MENU, soz = SOZ }
local ok, hata = pcall(function()
    local mt = getmetatable(require("gettext"))
    local cagri = mt.__call
    mt.__call = function(...) return sade(cagri(...)) end
    for _, ad in ipairs({ "ngettext", "pgettext", "npgettext" }) do
        local f = mt.__index[ad]
        mt.__index[ad] = function(...) return sade(f(...)) end
    end
end)

-- 3) Eski menüdeki altyapı sayfaları: güncelleme, tanıtım, hata bildirme yok; Hakkında bizim ----------------
local asil = dofile
rawset(_G, "dofile", function(yol, ...)
    if type(yol) ~= "string" or not yol:find("common_info_menu_table%.lua$") then return asil(yol, ...) end
    local t = asil(yol, ...)
    if type(t) ~= "table" then return t end
    t.ota_update, t.quickstart_guide, t.report_bug = nil, nil, nil
    if t.about then
        t.about.callback = function()
            require("ui/uimanager"):show(require("ui/widget/infomessage"):new{
                text = MENU .. "\n\nKOReader üzerine kurulmuştur (" .. tostring(require("version"):getCurrentRevision()) .. ").\nAffero GPL v3 lisansıyla dağıtılır.",
            })
        end
    end
    return t
end)
package.preload["ui/quickstart"] = function(ad) -- ilk açılıştaki İngilizce tanıtım hiç çıkmasın; bizimki 2-nasil.lua
    local q = loadfile(package.searchpath(ad, package.path))(ad)
    q.isShown = function() return true end
    return q
end

-- 4) Kobo'nun kendi menüsündeki düğme ----------------------------------------------
local ok2, hata2 = pcall(function()
    local yol = NM .. "/koreader"
    local f = io.open(yol, "rb"); if not f then return end
    local s = f:read("*a"); f:close()
    local y, n = s:gsub("(menu_item%s*:%s*main%s*:%s*)KOReader(%s*:)", "%1" .. MENU .. "%2")
    if n == 0 then return end
    local g = io.open(yol .. ".y", "wb"); if not g then return end
    local iyi = g:write(y) and g:flush(); g:close()
    f = iyi and io.open(yol .. ".y", "rb")
    if f then iyi = f:read("*a") == y; f:close() end
    if iyi then os.rename(yol .. ".y", yol) else os.remove(yol .. ".y") end
end)
if not ok or not ok2 then require("logger").warn("kimlik yaması:", hata, hata2) end

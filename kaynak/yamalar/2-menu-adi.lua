-- Sistemin adı (SISTEM): Kobo'nun menüsünde bizi açan düğmede ve "hakkında" penceresinde. 1-kimlik.lua internetten gelmez, adı bu dosya taşır.
-- Ana sayfanın başlığı "Kitaplarım" ayrıdır, o değişmez.
-- AD: Kobo'nun alt çubuğunda "NickelMenu" yazan düğmenin adı. Kobo'nun kendi ekranı yeniden açılınca görünür.
-- Eski ada dönmek için bu dosyayı ve .adds/nm/rm_ad dosyasını silin.
local AD, SISTEM = "Kısayollar", "Kobo Duo"
local NM = os.getenv("RM_NM") or "/mnt/onboard/.adds/nm"
local ok, hata = pcall(function()
    local lfs = require("libs/libkoreader-lfs")
    if lfs.attributes(NM, "mode") ~= "directory" then return end
    local yol, satir = NM .. "/rm_ad", "experimental:menu_main_15505_label:" .. AD .. "\n"
    local eski
    for ad in lfs.dir(NM) do -- başka bir dosyada ad seçilmişse ona dokunulmaz
        if ad:sub(1, 1) ~= "." and ad ~= "doc" and not ad:find("%.y$") and lfs.attributes(NM .. "/" .. ad, "mode") == "file" then
            local f = io.open(NM .. "/" .. ad, "rb")
            local s = f and f:read("*a") or ""
            if f then f:close() end
            if ad == "rm_ad" then eski = s
            elseif ("\n" .. s):find("\n%s*experimental%s*:%s*menu_main_15505_label%s*:") then return end
        end
    end
    if eski == satir then return end
    local g = io.open(yol .. ".y", "wb"); if not g then return end
    local iyi = g:write(satir) and g:flush(); g:close()
    if not (iyi and os.rename(yol .. ".y", yol)) then os.remove(yol .. ".y") end
end)
if not ok then require("logger").warn("menü adı yaması:", hata) end

-- Kobo'nun menüsündeki düğme: yalnız bizim eski adlarımız değişir
local ok2, hata2 = pcall(function()
    local yol = NM .. "/koreader"
    local f = io.open(yol, "rb"); if not f then return end
    local s = f:read("*a"); f:close()
    local y = s
    for _, eski in ipairs({ "KOReader", "Kitaplarım" }) do y = y:gsub("(menu_item%s*:%s*main%s*:%s*)" .. eski .. "(%s*:)", "%1" .. SISTEM .. "%2") end
    if y == s then return end
    local g = io.open(yol .. ".y", "wb"); if not g then return end
    local iyi = g:write(y) and g:flush(); g:close()
    f = iyi and io.open(yol .. ".y", "rb")
    if f then iyi = f:read("*a") == y; f:close() end
    if iyi then os.rename(yol .. ".y", yol) else os.remove(yol .. ".y") end
end)
if not ok2 then require("logger").warn("menü adı yaması, düğme:", hata2) end

-- Hakkında penceresi. "KOReader üzerine kurulmuştur" ve lisans satırı AGPL şartıdır, silinmez.
local function hakkinda()
    local P, Y = package.loaded["rm_pencere"], package.loaded["rm_yenilik"]
    local en, p = P.en(), P.pencere{ name = "rm_hakkinda" }
    p:kur({
        P.baslik(SISTEM .. " hakkında", Y and "Sürüm " .. Y.yapi or nil, en), P.bosluk(14),
        P.yazi("Kobo'n için sade, Türkçe okuma ekranı.", 19, nil, en), P.bosluk(12),
        P.yazi("KOReader üzerine kurulmuştur (" .. tostring(require("version"):getCurrentRevision()) .. ").", 15, nil, en), P.bosluk(4),
        P.yazi("Affero GPL v3 lisansıyla dağıtılır.", 15, nil, en), P.bosluk(4),
        P.yazi("Rakuten Kobo ile resmî bir bağı yoktur.", 15, nil, en), P.bosluk(16),
        P.dugmeler({ { text = "Tamam", callback = function() p:kapat() end } }, en),
    })
    p.donunce = hakkinda
    p:ac()
    return p
end
package.loaded["rm_sistem"] = { ad = SISTEM, hakkinda = hakkinda }
local asil = dofile
rawset(_G, "dofile", function(yol, ...)
    if type(yol) ~= "string" or not yol:find("common_info_menu_table%.lua$") then return asil(yol, ...) end
    local t = asil(yol, ...)
    if type(t) == "table" and t.about then t.about.text, t.about.callback = SISTEM .. " hakkında", hakkinda end
    return t
end)

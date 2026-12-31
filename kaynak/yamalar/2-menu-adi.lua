-- Kobo'nun alt çubuğunda "NickelMenu" yazan düğmenin adı. Kobo'nun kendi ekranı yeniden açılınca görünür.
-- Eski ada dönmek için bu dosyayı ve .adds/nm/rm_ad dosyasını silin.
local AD = "Kısayollar"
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

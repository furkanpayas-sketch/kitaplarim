-- "Ön aydınlatma" yazısının yeni adı. Değiştirmek için tırnak içini düzenleyin; eski haline dönmek için bu dosyayı silin.
local AD, ADIN = "Işık", "Işığ" -- ikincisi ek alırken: Işığ-ı, Işığ-ın

local ceviri = require("gettext").translation
local DEGIS = { -- uzun olan önce
    { "aydınlatmanızı", ADIN .. "ı" },
    { "aydınlatmanın", ADIN .. "ın" },
    { "aydınlatmayı", ADIN .. "ı" },
    { "aydınlatma", AD },
}
for k, v in pairs(ceviri) do
    if type(v) == "string" and #v < 2000 and v:find("n aydınlatma", 1, true) then
        for _, d in ipairs(DEGIS) do
            v = v:gsub("Ön " .. d[1], d[2]):gsub("ön " .. d[1], d[2])
        end
        ceviri[k] = v -- var olan anahtar: gezinirken değiştirmek güvenli
    end
end

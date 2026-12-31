-- KOReader'ın az açılan sayfaları da bizimkiler gibi: solda geri oku, büyük başlık, sade satırlar.
-- Sayfalar: okuma istatistikleri, pil kullanımı, bakılan kelimeler, kitap bilgisi, kelime çalışması. Takvim bizim takvimimizdir
-- (2-takvim.lua). İçeriği ve düğmelerin işini KOReader yapar. Kapatmak için bu dosyayı silin.
local Font = require("ui/font")
local KeyValuePage = require("ui/widget/keyvaluepage")
local TitleBar = require("ui/widget/titlebar")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local userpatch = require("userpatch")
local _ = require("gettext")

local AD = { [_("Current statistics")] = "Bu kitap", [_("Vocabulary builder")] = "Kelime çalışması", [_("Time range statistics")] = "Ne kadar okudum" }

-- is() çalışırken kurulan ilk başlık çubuğu bizimki gibi olur
local degistir
local tb_init = TitleBar.init
function TitleBar:init(...)
    local f = degistir
    if f then
        degistir = nil
        local ok, hata = pcall(f, self)
        if not ok then logger.warn("eski ekranlar, başlık:", hata) end
    end
    return tb_init(self, ...)
end
local function baslikla(f, is, ...)
    degistir = f
    local t = table.pack(pcall(is, ...))
    degistir = nil
    if not t[1] then error(t[2], 0) end
    return table.unpack(t, 2, t.n)
end
local function sade(tb, geri)
    tb.title = AD[tb.title] or tb.title
    if type(tb.title) == "string" then -- "…zaman: 00:03:45"
        tb.title = tb.title:gsub("%d+:%d%d:%d%d$", function(v)
            local s, d = v:match("^(%d+):(%d%d)")
            return (tonumber(s) > 0 and tonumber(s) .. " sa " or "") .. tonumber(d) .. " dk"
        end)
    end
    tb.align, tb.with_bottom_line = "left", false
    tb.title_face = Font:getFace("tfont", 25)
    tb.title_shrink_font_to_fit = true
    if tb.left_icon and not tb.right_icon and not tb.rm_takas then -- sayfanın kendi simgesi sağa geçer
        tb.right_icon, tb.right_icon_tap_callback, tb.right_icon_hold_callback = tb.left_icon, tb.left_icon_tap_callback, tb.left_icon_hold_callback
    end
    tb.close_callback, tb.close_hold_callback = nil, nil
    tb.left_icon, tb.left_icon_tap_callback, tb.left_icon_hold_callback = "chevron.left", geri, nil
end

-- "00:03:45" yerine "3 dk"
local function sure(v)
    local s, d, sn = v:match("^(%d+):(%d%d):(%d%d)$")
    if not s then return v end
    s, d, sn = tonumber(s), tonumber(d), tonumber(sn)
    if s > 0 then return s .. " sa " .. d .. " dk" end
    if d > 0 then return d .. " dk" end
    return sn > 0 and sn .. " sn" or "0"
end
local kv_init = KeyValuePage.init
function KeyValuePage:init(...)
    for _, x in ipairs(self.kv_pairs or {}) do
        if type(x) == "table" then
            if x.key_bold == nil then x.key_bold = false end
            if type(x[2]) == "string" then x[2] = sure(x[2]) end
        end
    end
    if self.width or self.height or self.title_bar_left_icon then return kv_init(self, ...) end
    self.rm_sade = true
    return baslikla(function(tb)
        sade(tb, function() if self.callback_return then self:onReturn() else self:onClose() end end)
    end, kv_init, self, ...)
end

local kapandi = KeyValuePage.onCloseWidget
function KeyValuePage:onCloseWidget(...) -- satırların izi dönülen ekrana karışmasın: bir temiz yenileme
    local s = kapandi and kapandi(self, ...)
    if self.rm_sade then UIManager:setDirty("all", "flashui") end
    return s
end
local doldur = KeyValuePage._populateItems
function KeyValuePage:_populateItems(...)
    local sonuc = doldur(self, ...)
    if self.rm_sade then -- geri oku yukarıda; tek sayfada sayfa okları da gerekmez
        self.page_return_arrow:hide()
        if self.pages == 1 then
            self.page_info_text:setText("")
            for _, ad in ipairs({ "left_chev", "right_chev", "first_chev", "last_chev" }) do self["page_info_" .. ad]:hide() end
        end
    end
    return sonuc
end

userpatch.registerPatchPluginFunc("statistics", function(S)
    local function takvim(asil)
        return function(self, sessiz, ...)
            local T = package.loaded["rm_takvim"]
            if sessiz or not (T and T.ac) then return asil(self, sessiz, ...) end -- uyku ekranı kendi hâlini ister
            if self.insertDB then pcall(self.insertDB, self) end -- az önce okunan da görünsün
            return T.ac() or asil(self, sessiz, ...)
        end
    end
    for _, ad in ipairs({ "onShowCalendarView", "onShowCalendarDayView", "onShowReaderProgress" }) do
        if S[ad] then S[ad] = takvim(S[ad]) end
    end
    local menu = S.addToMainMenu
    function S:addToMainMenu(m, ...)
        menu(self, m, ...)
        local l = m.statistics and m.statistics.sub_item_table
        if not l or not package.loaded["rm_takvim"] then return end
        local YENI = { [_("Current book")] = "Bu kitap", [_("Time range")] = "Ne kadar okudum", [_("Calendar view")] = "Okuma takvimi" }
        for i = #l, 1, -1 do -- üçü de aynı takvimi açardı, biri yeter
            local t = l[i].text
            if t == _("Reading progress") or t == _("Today's timeline") then table.remove(l, i) elseif YENI[t] then l[i].text = YENI[t] end
        end
    end
end)

userpatch.registerPatchPluginFunc("vocabbuilder", function(V)
    local ac = V.onShowVocabBuilder
    if not ac then return end
    function V:onShowVocabBuilder(...)
        return baslikla(function(tb) sade(tb, tb.close_callback) end, ac, self, ...)
    end
end)

-- İçindekiler: noktalı satırlar yerine Listelerim'deki gibi ince çizgiler
local ReaderToc = require("apps/reader/modules/readertoc")
local Menu = require("ui/widget/menu")
local toc_ac, menu_kur = ReaderToc.onShowToc, Menu.init
local toc_kuruluyor
function ReaderToc:onShowToc(...)
    toc_kuruluyor = true
    local t = table.pack(pcall(toc_ac, self, ...))
    toc_kuruluyor = false
    if not t[1] then error(t[2], 0) end
    return table.unpack(t, 2, t.n)
end
function Menu:init(...)
    if toc_kuruluyor then
        toc_kuruluyor = false
        self.with_dots = false
        self.line_color, self.linesize = require("ffi/blitbuffer").COLOR_GRAY, math.max(1, require("device").screen:scaleBySize(0.5))
    end
    return menu_kur(self, ...)
end

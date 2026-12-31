-- Sözlük penceresi bizim öbür pencerelerimiz gibi: üstte kelime, altında sözlüğün adı, anlamı ve birkaç düğme.
-- Kelimenin üstünü örtmez: kelime aşağıdaysa pencere yukarıda açılır. Aramayı ve düğmelerin işini KOReader yapar.
-- Vikipedi de aynı pencerede açılır; tam makale neredeyse bütün ekranı kaplar. Kapatmak için bu dosyayı silin.
local DictQuickLookup = require("ui/widget/dictquicklookup")
local Device = require("device")
local Geom = require("ui/geometry")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local TextBoxWidget = require("ui/widget/textboxwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local logger = require("logger")
local Screen = Device.screen

local PTF, KA, KB = "\239\191\177", "\239\191\178", "\239\191\179" -- KOReader'ın düz yazıda kalın işaretleri
if G_reader_settings:hasNot("dict_justify") then G_reader_settings:makeFalse("dict_justify") end -- kelimelerin arası açılmasın
local EN_AZ = 3 -- anlam için en az satır

-- Maddenin ilk satırı kelimenin kendisiyse başlığa çıkar, aşağıda ikinci kez yazılmaz
local function ayir(kelime, d, html)
    kelime, d = kelime or "", d or ""
    if html then return kelime, d end
    local bas = d:sub(1, #PTF) == PTF and PTF or ""
    local govde = d:sub(#bas + 1)
    local ilk, kalan = govde:match("^%s*([^\n]+)\n(.+)$")
    if ilk then
        local _, a = ilk:gsub(KA, "")
        local _, b = ilk:gsub(KB, "")
        local yalin = ilk:gsub(KA, ""):gsub(KB, ""):gsub("^%s+", ""):gsub("%s+$", "")
        if a == b and kelime ~= "" and #yalin <= 90 and (yalin == kelime or yalin:sub(1, #kelime + 1) == kelime .. " ") then
            return yalin, bas .. kalan:gsub("^%s+", "")
        end
    end
    return kelime, bas .. govde:gsub("^%s+", "")
end
local function sonuc_ayir(r) return ayir(r.word, r.definition, r.is_html) end

local AD = { highlight = "Vurgula", search = "Kitapta ara", wikipedia = "Vikipedi", vocabulary = "Çalışmaya ekle" }
local SIMGE = { highlight = "rm.not", search = "rm.ara", wikipedia = "rm.internet", vocabulary = "rm.yildiz-bos" }
local SIRA = { "highlight", "search", "vocabulary", "wikipedia" }
local ATLA = { close = true, prev_dict = true, next_dict = true, text_selection = true }
local KISA = { ["Osmanlıca sözlük"] = "Osmanlıca", ["İngilizce sözlük"] = "İngilizce" }

local buildButtonLayout = DictQuickLookup.buildButtonLayout
function DictQuickLookup:buildButtonLayout(...)
    local l = buildButtonLayout(self, ...)
    self.rm_dugmeler = l
    return l
end

local function bas_kur(self) -- kelime, sözlüğün adı, sağda "‹ 1 / 2 ›"
    local P, en, u = self.rm_P, self.content_width, self.rm_ust
    local cok, sag = #self.results > 1, nil
    if cok then
        sag = P.zemin(P.dugmeler({ { text = "‹", boy = 26, callback = function() self:onChangeToPrevDict() end },
            { text = "", boy = 15, al = function() return self.dict_index .. " / " .. #self.results end, callback = function() self:onChangeToNextDict() end },
            { text = "›", boy = 26, callback = function() self:onChangeToNextDict() end } }, P.px(156), { ara = 0, tur = "bos", height = P.px(42) }))
    end
    local kelime = ayir(self.lookupword, self.rm_anlamda and self.rm_tam or self.definition, self.is_html)
    local s = self.results[self.dict_index]
    local alt = s and s.rm_ad or self.dictionary or "" -- rm_ad: 2-osmanlica.lua
    local aranan = type(self.word) == "string" and self.word or ""
    if aranan ~= "" and #aranan <= 40 and aranan:lower() ~= (self.lookupword or ""):lower() then alt = alt .. "  ·  " .. aranan end
    if u[1] then u[1]:free() end
    u[1] = HorizontalGroup:new{ align = "center", P.baslik(kelime, alt, en - (cok and P.px(156 + 10) or 0)), sag }
    if cok then table.insert(u[1], 2, HorizontalSpan:new{ width = P.px(10) }) end
    u[1]:resetLayout()
    u.dimen = nil
end

local function dugmeleri_kur(self, yatik) -- KOReader'ın ve öbür yamaların düğmeleri, sade dizilişle
    local P, en, ust, alt, adla = self.rm_P, self.content_width, {}, {}, {}
    local function golge(id, d) -- düğmesini adıyla arayıp yazısını değiştiren KOReader kodu için
        local g = { id = id, width = 0, dimen = d and d.dimen }
        function g.setText() self.rm_eklendi = id == "vocabulary" and self._vocabbuilder_action_state == false or nil end
        function g.refresh() UIManager:setDirty(self, "ui", d and d.dimen) end
        function g.enableDisable() end
        return g
    end
    for _, satir in ipairs(self.rm_dugmeler or {}) do
        for _, b in ipairs(satir) do if b.enabled ~= false and not ATLA[b.id] then adla[b.id] = b end end
    end
    local function spec(b)
        local ad = not self.is_wiki and AD[b.id] or b.id == "highlight" and AD.highlight
        local t = { id = b.id, text = ad or b.text or b.text_func and b.text_func() or "", icon = not yatik and (not self.is_wiki or b.id == "highlight") and SIMGE[b.id] or nil, callback = b.callback }
        if yatik then t.text = KISA[t.text] or t.text end
        if b.id == "highlight" then
            t.al = function() return self.save_highlight and "Vurgulandı" or AD.highlight end
            t.secili = function() return self.save_highlight end
        elseif b.id == "vocabulary" then
            t.al = function() return self.rm_eklendi and "Eklendi" or AD.vocabulary end
            t.secili = function() return self.rm_eklendi end
        end
        return t
    end
    for _, id in ipairs(SIRA) do if adla[id] then ust[#ust + 1] = spec(adla[id]); adla[id].rm_ustte = true end end
    for _, satir in ipairs(self.rm_dugmeler or {}) do
        for _, b in ipairs(satir) do if adla[b.id] == b and not b.rm_ustte then alt[#alt + 1] = spec(b) end end
    end
    local l, golgeler = {}, {}
    local function diz(t, o)
        if #t == 0 then return end
        local g, n = P.dugmeler(t, en, o), 0
        for _, w in ipairs(g) do
            if w.ges_events then n = n + 1; golgeler[t[n].id] = golge(t[n].id, w) end
        end
        if #l > 0 then l[#l + 1] = P.bosluk(9) end
        l[#l + 1] = g
    end
    if yatik then -- yan tutarken yer dar: hepsi tek sırada
        for _, b in ipairs(alt) do ust[#ust + 1] = b end
        diz(ust, { tur = "zemin", height = P.px(44), boy = #ust > 5 and 13 or 15, ara = P.px(7) })
    else
        diz(ust)
        for i = 1, #alt, 3 do diz({ alt[i], alt[i + 1], alt[i + 2] }, { tur = "zemin", height = P.px(46), boy = 16 }) end
    end
    self.button_table = { button_by_id = golgeler, getButtonById = function(_, id) return golgeler[id] end }
    return l
end

local function anlam_kur(self) -- anlamın ilk satırı başlıkta olduğundan burada gösterilmez
    local tam = self.definition
    local _, d = ayir(self.lookupword, tam, self.is_html)
    if not self.is_html then d = d:gsub("\n_______\n[^\n]*$", "") end -- KOReader'ın "(aranan: …)" satırı: başlıkta zaten yazıyor, boşuna kaydırma çubuğu çıkarıyordu
    self.definition = d
    return tam
end

local function satir_say(self, r)
    if r.is_html or r.images and #r.images > 0 then return 99 end
    local _, d = sonuc_ayir(r)
    if #d > 1500 then return 99 end
    local w = TextBoxWidget:new{ text = d, face = self.content_face, width = self.content_width - self.rm_P.px(16), for_measurement_only = true, auto_para_direction = true }
    local n = #w.vertical_string_list
    w:free(true)
    return n
end

local function bosalt(w) if w and w.free then pcall(w.free, w, true) end end
local function kur(self)
    local P = self.rm_P
    local px, W, H = P.px, Screen:getWidth(), Screen:getHeight()
    local yatik = W > H
    bosalt(self.dict_title); bosalt(self.button_table); bosalt(self.text_widget)
    bosalt(self.lookup_word_text); bosalt(self.displaynb_text)
    self.stw_widget, self.shw_widget = nil, nil
    self.content_width = P.en()
    local bos = Geom:new{ x = -10, y = -10, w = 1, h = 1 }
    local function yok() end
    self.dict_title = { dimen = bos, setTitle = function() bas_kur(self) end, left_icon_tap_callback = yok }
    self.displaynb_text, self.lookup_word_text = { setText = yok }, { setText = yok }
    self.rm_ust = WidgetContainer:new{}
    bas_kur(self)
    local dugmeler = dugmeleri_kur(self, yatik)
    local g = VerticalGroup:new{ align = "left", self.rm_ust, P.bosluk(12), WidgetContainer:new{}, P.bosluk(14) }
    for _, w in ipairs(dugmeler) do g[#g + 1] = w end
    local diger = g:getSize().h + px(24 + 18)
    -- anlam sığdığı kadar yer tutar; pencere aranan kelimeyi örtmez
    local satir, n = self.definition_line_height, EN_AZ
    for i = 1, math.min(#self.results, 8) do n = math.max(n, satir_say(self, self.results[i])) end
    local tam = self.is_wiki_fullpage
    n = math.min(n, math.floor((tam and H * 0.86 - diger or H * (yatik and 0.45 or 0.4)) / satir))
    local altta, ust_y, alt_y = true, nil, nil
    for _, k in ipairs(not tam and self.word_boxes or {}) do
        if k.y and k.h then
            ust_y = math.min(ust_y or k.y, k.y)
            alt_y = math.max(alt_y or 0, k.y + k.h)
        end
    end
    if ust_y then
        local asagi, yukari = H - alt_y - px(6), ust_y - px(6)
        if diger + n * satir > asagi and yukari > asagi then altta = false end
        local yer = altta and asagi or yukari
        n = math.max(EN_AZ, math.min(n, math.floor((yer - diger) / satir)))
    end
    n = math.max(1, math.min(n, math.floor((H - diger) / satir)))
    self.definition_height = n * satir
    self:_instantiateScrollWidget()
    self.definition_widget = g[3]
    self.definition_widget[1] = self.text_widget
    g:resetLayout()
    self.height = diger + self.definition_height
    self.width = W
    local yer = Geom:new{ x = 0, y = altta and H - self.height or 0, w = W, h = self.height }
    self.region, self.align = yer, "top"
    self.dict_frame = P.govde{ altta = altta, yer = yer, g }
    self.movable = { -- taşınmaz; aşağı (üstteyse yukarı) itince kapanır
        onMovableTouch = yok, onMovablePan = yok, onMovableHoldPan = yok, onMovablePanRelease = yok, onMovableHold = yok, onMovableHoldRelease = yok,
        onMovableSwipe = function(_, _, ges)
            if ges.direction == (altta and "south" or "north") then self:onClose() end
            return true
        end }
    self.ges_events.SetTemporaryLargeWindowMode = nil
    self.dimen = Geom:new{ x = 0, y = 0, w = W, h = H }
    self[1] = self.dict_frame
end

local init = DictQuickLookup.init
function DictQuickLookup:init(...)
    local sonuc = init(self, ...)
    self.rm_P = package.loaded["rm_pencere"]
    if not self.rm_P or not self.rm_P.govde then return sonuc end
    self.rm_sade = true
    local ok, hata = pcall(kur, self)
    if not ok then -- olmadıysa KOReader'ın kendi penceresi açılsın
        logger.warn("sözlük penceresi:", hata)
        self.rm_sade = nil
        for i = #DictQuickLookup.window_list, 1, -1 do
            if DictQuickLookup.window_list[i] == self then table.remove(DictQuickLookup.window_list, i) end
        end
        self.width, self.stw_widget, self.shw_widget = nil, nil, nil
        return init(self, ...)
    end
    return sonuc
end
local add = DictQuickLookup.addQueryWordToResult
function DictQuickLookup:addQueryWordToResult(...) -- "(sorgu : …)" yazmasın; aranan kelime başlığın altında
    if not self.rm_P then return add(self, ...) end
end
for _, ad in ipairs({ "_instantiateScrollWidget", "update" }) do
    local asil = DictQuickLookup[ad]
    DictQuickLookup[ad] = function(self, ...)
        if not self.rm_sade or self.rm_anlamda then return asil(self, ...) end
        local tam = anlam_kur(self)
        self.rm_anlamda = true
        self.rm_tam = tam
        local ok, hata = pcall(asil, self, ...)
        self.definition, self.rm_anlamda = tam, nil
        if not ok then error(hata) end
    end
end
local onSwipe = DictQuickLookup.onSwipe
function DictQuickLookup:onSwipe(arg, ges)
    if not self.rm_sade then return onSwipe(self, arg, ges) end
    if ges.direction == "west" then self:onChangeToNextDict() elseif ges.direction == "east" then self:onChangeToPrevDict()
    elseif not self.definition_widget.dimen or not ges.pos:intersectWith(self.definition_widget.dimen) then
        self.movable:onMovableSwipe(arg, ges)
    end
    return true
end
local onTap = DictQuickLookup.onTap
function DictQuickLookup:onTap(arg, ges)
    if self.rm_sade and ges.pos:intersectWith(self.dict_frame.dimen) and not self.in_definition_search then return true end -- yanlış dokunma sonucu değiştirmesin
    return onTap(self, arg, ges)
end
local onShow = DictQuickLookup.onShow
function DictQuickLookup:onShow(...)
    if not self.rm_sade then return onShow(self, ...) end
    UIManager:setDirty(self, function() return "ui", self.dict_frame.dimen end) -- bütün ekran kararmasın
    return true
end
function DictQuickLookup:onSetRotationMode() -- ekran dönünce eski ölçüyle kalmasın
    if self.rm_sade then self:onClose() end
end

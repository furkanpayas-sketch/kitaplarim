-- Güvenlik: bir pencerede ya da arka işte hata olursa KOReader kapanmaz (bomba ekranı çıkmaz); o iş atlanır, crash.log'a yazılır.
-- Aynı anda çok hata olursa karışmaz, KOReader eskisi gibi yeniden başlar. En son yüklenmesi için adı "zz". Kapatmak için bu dosyayı silin.
local EN_COK, SURE = 5, 10 -- 10 saniyede en çok 5 hata atlanır

local Button = require("ui/widget/button")
local UIManager = require("ui/uimanager")
local logger = require("logger")

-- Kitap yüklenirken yapılan dokunuş sonradan gelir; daha ekrana çizilmemiş düğmeye basılmış sayılmasın
for _, ad in ipairs({ "onTapSelectButton", "onHoldSelectButton" }) do
    local asil = Button[ad]
    if asil then
        Button[ad] = function(self, ...)
            if self[1] and not self[1].dimen then return true end
            return asil(self, ...)
        end
    end
end

local anlar = {}
local function atla(nerede, hata) -- hata atlanabiliyorsa true
    logger.warn("yakalandı,", nerede .. ":", (tostring(hata):gsub("stack traceback:", "iz:")))
    local simdi = os.time()
    for i = #anlar, 1, -1 do if simdi - anlar[i] > SURE then table.remove(anlar, i) end end
    anlar[#anlar + 1] = simdi
    return #anlar <= EN_COK
end
local function dene(is, ...)
    local a = table.pack(...)
    return table.pack(xpcall(function() return is(table.unpack(a, 1, a.n)) end, function(h) return debug.traceback(tostring(h), 2) end))
end

for _, ad in ipairs({ "sendEvent", "broadcastEvent" }) do
    local asil = UIManager[ad]
    UIManager[ad] = function(...)
        local t = dene(asil, ...)
        if t[1] then return table.unpack(t, 2, t.n) end
        if not atla(ad, t[2]) then error(t[2], 0) end
        return true
    end
end
-- Kitap kapanırken bir iş hata verirse kapanış yarıda kalmasın: yoksa kitaptan hiçbir yolla çıkılamaz
local ReaderUI = require("apps/reader/readerui")
local onClose = ReaderUI.onClose
function ReaderUI:onClose(...)
    for i = 1, 2 do
        local t = dene(onClose, self, ...)
        if t[1] then return table.unpack(t, 2, t.n) end
        logger.warn("yakalandı, kitap kapanırken:", (tostring(t[2]):gsub("stack traceback:", "iz:")))
    end
    if self.document then pcall(self.closeDocument, self); self.document = nil end
    pcall(UIManager.close, UIManager, self.dialog, "full")
    if ReaderUI.instance == self then ReaderUI.instance = nil end
end

local _checkTasks = UIManager._checkTasks
function UIManager:_checkTasks(...) -- hatalı iş kuyruktan zaten çıkmıştır; kalanlarla sürer
    while true do
        local t = dene(_checkTasks, self, ...)
        if t[1] then return table.unpack(t, 2, t.n) end
        if not atla("iş", t[2]) then error(t[2], 0) end
    end
end
local _repaint = UIManager._repaint
function UIManager:_repaint(...) -- çizilemeyen pencere kapatılır, altındaki ekran yeniden çizilir
    local t = dene(_repaint, self, ...)
    if t[1] then return table.unpack(t, 2, t.n) end
    local y = self._window_stack
    local ust = #y > 1 and y[#y].widget
    if not atla("çizim", t[2]) or not ust then error(t[2], 0) end
    pcall(self.close, self, ust)
    for i = #y, 1, -1 do if y[i].widget == ust then table.remove(y, i) end end
    self:setDirty("all", "ui")
    return _repaint(self, ...)
end

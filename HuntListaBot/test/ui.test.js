const { test } = require('node:test');
const fs = require('node:fs');
const path = require('node:path');
const { runLua } = require('./lua');
const { luaString } = require('../data');
const files = ['Core.lua', 'UI.lua'];
const sources = files.map(file => luaString(fs.readFileSync(path.join(__dirname, '../../HuntLista', file), 'utf8')));

const setup = `
frames, logs = {}, {}
SlashCmdList = {}
strlower = string.lower
strtrim = function(s) return (s:gsub('^%s+', ''):gsub('%s+$', '')) end
wipe = function(t) for k in pairs(t) do t[k] = nil end end
GetTime = function() return 100 end
time = function(t)
    if not t then return 1735171200 end
    local y, m, d = t.year or 1970, t.month or 1, t.day or 1
    local hh, mm = t.hour or 0, t.min or 0
    return ((y - 1970) * 365 + m * 30 + d) * 86400 + hh * 3600 + mm * 60
end
print = function(msg) logs[#logs+1] = msg end
function widget(parent)
    local w = { parent = parent, scripts = {}, events = {}, shown = true, points = {}, text = '' }
    function w:RegisterEvent(e) self.events[e] = true end
    function w:SetScript(e, fn) self.scripts[e] = fn end
    function w:SetParent(p) self.parent = p end
    function w:Show() self.shown = true end
    function w:Hide() self.shown = false end
    function w:IsShown() return self.shown end
    function w:SetText(text) self.text = text end
    function w:GetText() return self.text or '' end
    function w:ClearFocus() self.focused = false end
    function w:SetWordWrap(wrap) self.wrap = wrap end
    function w:AddLine(text) self.lines = self.lines or {}; self.lines[#self.lines+1] = text end
    function w:SetPoint(...) self.points[#self.points+1] = { ... } end
    function w:ClearAllPoints() self.points = {} end
    function w:GetPoint(i) return table.unpack(self.points[i or 1]) end
    function w:StopMovingOrSizing() self.points = { { 'CENTER', UIParent, 'BOTTOMLEFT', 100, 200 } } end
    function w:CreateTexture() return widget(self) end
    function w:CreateFontString() return widget(self) end
    return setmetatable(w, { __index = function(_, key)
        if key:match('^[A-Z]') then return function() end end
    end })
end
CreateFrame = function(_, name, parent)
    local f = widget(parent); frames[#frames+1] = f; if name then _G[name] = f end; return f
end
UIParent, Minimap, GameTooltip = widget(), widget(), widget()
HuntListaDB = nil
HuntLista_Lookup = {}
HuntLista_Data = { version = '2026-12-25.1', lastUpdate = '2026-12-25 12:00', players = {
    ['Alpha One'] = { reason = 'first', addedBy = 'tester', kills = '3' },
    ['Beta Two'] = { reason = 'second' },
    ['Gamma Three'] = { note = 'third' },
} }
ns = {}
${sources.map((source, i) => `assert(load(${source}, '${files[i]}'))('HuntLista', ns)`).join('\n')}
function event(e, ...)
    for _, f in ipairs(frames) do if f.events[e] then f.scripts.OnEvent(f, e, ...) end end
end
event('ADDON_LOADED', 'HuntLista')
event('PLAYER_LOGIN')
function visibleRows()
    local rows = {}
    for _, f in ipairs(frames) do
        if f.parent == HuntListaFrame.content and f.shown then rows[#rows+1] = f end
    end
    return rows
end
`;

function scenario(code) { runLua(setup + '\n' + code); }

test('list rows are created once and reused on every refresh', () => {
    scenario(`
        HuntLista:ToggleList()
        assert(#visibleRows() == 3)
        local count = #frames
        for i = 1, 5 do HuntLista:RefreshList() end
        assert(#frames == count, 'refresh created new frames')
        local first = visibleRows()[1]
        assert(first.nameText.text == 'Alpha One' and first.killText.text == 'x3' and first.byText.text == 'tester')

        HuntLista_Data.players['Alpha One'] = nil
        ns.RebuildLookup()
        HuntLista:RefreshList()
        local rows = visibleRows()
        assert(#rows == 2 and #frames == count)
        assert(rows[1].nameText.text == 'Beta Two' and rows[1].killText.text == '' and rows[1].byText.text == '')
        assert(rows[2].reasonText.text == 'third')
    `);
});

test('minimap button position is saved on drag and restored after reload', () => {
    scenario(`
        local button = HuntListaMinimapButton
        assert(button.points[1][2] == Minimap)
        button.scripts.OnDragStop(button)
        local pos = HuntListaDB.minimapPos
        assert(pos.point == 'CENTER' and pos.relativePoint == 'BOTTOMLEFT' and pos.x == 100 and pos.y == 200)

        event('PLAYER_LOGIN')
        local restored = HuntListaMinimapButton
        local point, relativeTo, relativePoint, x, y = restored:GetPoint(1)
        assert(point == 'CENTER' and relativeTo == UIParent and relativePoint == 'BOTTOMLEFT' and x == 100 and y == 200)

        HuntListaDB.minimapPos = { point = 'CENTER' }
        event('PLAYER_LOGIN')
        assert(HuntListaMinimapButton.points[1][2] == Minimap, 'invalid saved position must fall back')
    `);
});

test('a long reason stays inside its row and is readable in full in the tooltip', () => {
    scenario(`
        local long = string.rep('powod ', 60)
        HuntLista_Data.players = { ['Alpha One'] = { reason = long, note = 'a|b', kills = '1' }, ['Beta Two'] = {} }
        ns.RebuildLookup()
        HuntLista:ToggleList()
        local rows = visibleRows()
        local reason = rows[1].reasonText
        assert(reason.wrap == false and #reason.points == 2)
        assert(reason.points[2][1] == 'RIGHT' and reason.points[2][2] == rows[1])
        rows[1].scripts.OnEnter(rows[1])
        assert(GameTooltip.lines[1] == 'Alpha One' and GameTooltip.lines[2] == long .. ' - a||b')
        rows[2].scripts.OnEnter(rows[2])
        assert(#GameTooltip.lines == 2, 'no tooltip without a reason')
    `);
});

test('filter narrows the list by name reason note or author', () => {
    scenario(`
        HuntLista:ToggleList()
        assert(#visibleRows() == 3)
        local box = HuntListaSearchBox
        assert(box)
        box:SetText('beta')
        HuntLista:RefreshList()
        local rows = visibleRows()
        assert(#rows == 1 and rows[1].nameText.text == 'Beta Two')

        box:SetText('tester')
        HuntLista:RefreshList()
        rows = visibleRows()
        assert(#rows == 1 and rows[1].nameText.text == 'Alpha One')

        box:SetText('third')
        HuntLista:RefreshList()
        rows = visibleRows()
        assert(#rows == 1 and rows[1].nameText.text == 'Gamma Three')

        box:SetText('zzz-none')
        HuntLista:RefreshList()
        assert(#visibleRows() == 0)
        assert(HuntListaFrame.versionText.text:find('pokazano 0/3', 1, true))

        box:SetText('')
        HuntLista:RefreshList()
        assert(#visibleRows() == 3)
    `);
});

test('filter matches Latin diacritics and Cyrillic regardless of letter case', () => {
    scenario(`
        HuntLista_Data.players = {
            ['Árpád Vezír'] = { reason = 'powód', addedBy = 'Łowca' },
            ['Банальный Мудрец'] = { reason = 'note' },
            ['Beta Two'] = { reason = 'second' },
        }
        ns.RebuildLookup()
        HuntLista:ToggleList()
        local box = HuntListaSearchBox
        assert(#visibleRows() == 3)

        box:SetText('árpád')
        HuntLista:RefreshList()
        local rows = visibleRows()
        assert(#rows == 1 and rows[1].nameText.text == 'Árpád Vezír')

        box:SetText('ŁOWCA')
        HuntLista:RefreshList()
        rows = visibleRows()
        assert(#rows == 1 and rows[1].nameText.text == 'Árpád Vezír')

        box:SetText('банальный')
        HuntLista:RefreshList()
        rows = visibleRows()
        assert(#rows == 1 and rows[1].nameText.text == 'Банальный Мудрец')

        box:SetText('powód')
        HuntLista:RefreshList()
        rows = visibleRows()
        assert(#rows == 1 and rows[1].nameText.text == 'Árpád Vezír')
    `);
});

test('status line shows data version and player count', () => {
    scenario(`
        HuntLista:ToggleList()
        local status = HuntListaFrame.versionText.text
        assert(status:find('2026%-12%-25%.1', 1))
        assert(status:find('dane:', 1, true))
        assert(status:find('graczy: 3', 1, true) or status:find('pokazano', 1, true))
    `);
});

test('list window toggles alert, icon, minimap and test mode settings', () => {
    scenario(`
        HuntLista:ToggleList()
        local buttons = HuntListaFrame.settingButtons
        assert(buttons.enabled and buttons.alertOnNameplate and buttons.alertOnTarget)
        assert(buttons.alertOnMouseover and buttons.showIcon and buttons.minimapButton and buttons.testMode)
        assert(buttons.enabled.label.text:find('Alerty: ON', 1, true))
        assert(buttons.testMode.label.text:find('Tryb test: OFF', 1, true))

        buttons.enabled.scripts.OnClick(buttons.enabled)
        assert(HuntListaDB.enabled == false)
        assert(buttons.enabled.label.text:find('Alerty: OFF', 1, true))

        buttons.alertOnTarget.scripts.OnClick(buttons.alertOnTarget)
        assert(HuntListaDB.alertOnTarget == false)
        buttons.showIcon.scripts.OnClick(buttons.showIcon)
        assert(HuntListaDB.showIcon == false)
        buttons.testMode.scripts.OnClick(buttons.testMode)
        assert(HuntListaDB.testMode == true)
        assert(buttons.testMode.label.text:find('Tryb test: ON', 1, true))

        assert(HuntListaMinimapButton.shown)
        buttons.minimapButton.scripts.OnClick(buttons.minimapButton)
        assert(HuntListaDB.minimapButton == false)
        assert(HuntListaMinimapButton.shown == false)
        buttons.minimapButton.scripts.OnClick(buttons.minimapButton)
        assert(HuntListaDB.minimapButton == true)
        assert(HuntListaMinimapButton.shown == true)
    `);
});

test('slash status prints test mode, alert toggles and data age', () => {
    scenario(`
        HuntListaDB.testMode = true
        HuntListaDB.alertOnMouseover = false
        HuntListaDB.minimapButton = false
        SlashCmdList.HUNTLISTA('status')
        local text = table.concat(logs, '\\n')
        assert(text:find('Tryb testowy: ON', 1, true))
        assert(text:find('Alerty: ON', 1, true))
        assert(text:find('mouseover OFF', 1, true))
        assert(text:find('Przycisk minimapy: OFF', 1, true))
        assert(text:find('Wiek danych:', 1, true))
        assert(not text:find('Wiek danych: brak', 1, true))
    `);
});

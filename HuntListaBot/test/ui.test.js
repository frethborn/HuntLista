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
print = function(msg) logs[#logs+1] = msg end
function widget(parent)
    local w = { parent = parent, scripts = {}, events = {}, shown = true, points = {} }
    function w:RegisterEvent(e) self.events[e] = true end
    function w:SetScript(e, fn) self.scripts[e] = fn end
    function w:SetParent(p) self.parent = p end
    function w:Show() self.shown = true end
    function w:Hide() self.shown = false end
    function w:IsShown() return self.shown end
    function w:SetText(text) self.text = text end
    function w:GetText() return self.text end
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
HuntLista_Data = { version = 'test', players = {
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
        assert(restored ~= button)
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

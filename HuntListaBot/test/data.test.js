const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { Octokit } = require('octokit');
const { parseDataLua, generateLua, validateNick, validateReason, createDataStore } = require('../data');
const { runLua, lua, to_luastring, to_jsstring } = require('./lua');
const original = fs.readFileSync(path.join(__dirname, '../../HuntLista/Data.lua'), 'utf8');
const plain = value => JSON.parse(JSON.stringify(value));
const player = { reason: 'Powód', addedBy: 'tester', addedAt: '2026-11-12', note: '' };
const withKillDefaults = entry => ({ kills: '0', lastKillBy: '', lastKillAt: '', ...entry });

function github(content = original) {
    const fake = { content, sha: '1', writes: [], reads: [], readError: null, writeError: null };
    fake.client = { rest: { repos: {
        async getContent(request) {
            fake.reads.push(request);
            if (fake.readError) throw fake.readError;
            return { data: { type: 'file', encoding: 'base64', sha: fake.sha,
                content: Buffer.from(fake.content).toString('base64') } };
        },
        async createOrUpdateFileContents(request) {
            if (fake.writeError) throw fake.writeError;
            assert.equal(request.sha, fake.sha, 'write must use the SHA of its source data');
            fake.writes.push(request);
            fake.content = Buffer.from(request.content, 'base64').toString('utf8');
            fake.sha = String(Number(fake.sha) + 1);
        },
    } } };
    fake.store = createDataStore(fake.client, { owner: 'test', repo: 'test', path: 'Data.lua' });
    return fake;
}

test('existing Data.lua round-trips all players and Unicode without executing it', () => {
    const data = parseDataLua(original);
    assert.deepEqual(plain(parseDataLua('\uFEFF' + original.replace(/\n/g, '\r\n'))), plain(data));
    const expected = plain(data);
    for (const [name, entry] of Object.entries(expected.players)) expected.players[name] = withKillDefaults(entry);
    assert.deepEqual(plain(parseDataLua(generateLua(data))), expected);
});

test('every Lua string field preserves payloads, control characters, Unicode and trailing backslashes', () => {
    const payloads = [
        '" .. (function() HUNTLISTA_AUDIT_MARKER = true; return "Audit" end)() .. "',
        '\\", exploit = (function() HUNTLISTA_AUDIT_MARKER = true end)(), --',
        'Zażółć gęślą jaźń — Tollwütige Fledermaus 🏹',
        Array.from({ length: 32 }, (_, i) => String.fromCharCode(i) + '123').join('') + '\x7f9',
        'trailing\\', '\\123', '"quoted"\r\nnew line', '__proto__', 'constructor',
    ];
    for (const text of payloads) {
        const data = { version: text, lastUpdate: text, updatedBy: text, players: Object.create(null) };
        data.players[text] = { reason: text, addedBy: text, addedAt: text, note: text,
            kills: '7', lastKillBy: text, lastKillAt: text };
        const generated = generateLua(data);
        assert.deepEqual(plain(parseDataLua(generated)), plain(data));
        // The updater's existing counter must still recognize exactly one player.
        assert.equal((generated.match(/\["[^"]+"\]\s*=/g) || []).length, 1);
        runLua(generated + '\nassert(HUNTLISTA_AUDIT_MARKER == nil)', state => {
            lua.lua_getglobal(state, to_luastring('HuntLista_Data'));
            for (const key of ['version', 'lastUpdate', 'updatedBy']) {
                lua.lua_getfield(state, -1, to_luastring(key));
                assert.equal(to_jsstring(lua.lua_tostring(state, -1)), text);
                lua.lua_pop(state, 1);
            }
            lua.lua_getfield(state, -1, to_luastring('players'));
            lua.lua_getfield(state, -1, to_luastring(text));
            for (const key of ['reason', 'addedBy', 'addedAt', 'note', 'lastKillBy', 'lastKillAt']) {
                lua.lua_getfield(state, -1, to_luastring(key));
                assert.equal(to_jsstring(lua.lua_tostring(state, -1)), text);
                lua.lua_pop(state, 1);
            }
        });
    }
});

test('parser rejects executable code, duplicate keys and unsupported schemas', () => {
    for (const content of [
        original + '\nHUNTLISTA_AUDIT_MARKER = true',
        original.replace('players = {', 'players = (function() return {} end)(), ignored = {'),
        original.replace('players = {', 'players = {}, players = {'),
        original.replace('reason = "",', 'reason = "", reason = "duplicate",'),
        original.replace('reason = "",', 'unexpected = "",'),
        original.replace('reason = "",', 'reason = 42,'),
        original.replace('players = {', 'players = { "anonymous",'),
        original.replace('HuntLista_Lookup = {}', 'HuntLista_Lookup = ""'),
        original.replace('HuntLista_Lookup = {}', ''),
        original.replace('reason = "",', 'reason = "\\255",'),
        original.slice(0, -20),
    ]) assert.throws(() => parseDataLua(content));
});

test('new nick validation preserves spaces and Unicode, rejects empty/control/oversized input', () => {
    assert.equal(validateNick('  Mega Chad  '), 'Mega Chad');
    assert.equal(validateNick('Tollwütige Fledermaus'), 'Tollwütige Fledermaus');
    assert.equal(validateNick('Mega   Chad'), 'Mega Chad');
    for (const nick of ['', '  ', 'nick\nname', 'a'.repeat(65), null, 'Mega|Chad', '|cffff0000Red']) {
        assert.throws(() => validateNick(nick));
    }
});

test('long Lua strings normalize line endings like Lua, while escaped CRLF stays literal', () => {
    const chunk = reason => `HuntLista_Data = { version = "v", lastUpdate = "now", updatedBy = "test", players = {
        ["Audit"] = { reason = ${reason} }
    }}\nHuntLista_Lookup = {}`;
    for (const ending of ['\r\n', '\n\r', '\r', '\n']) {
        const content = chunk(`[=[first${ending}second]=]`);
        runLua(content + '\nassert(HuntLista_Data.players.Audit.reason == "first" .. string.char(10) .. "second")');
        assert.equal(parseDataLua(content).players.Audit.reason, 'first\nsecond');
    }
    assert.equal(parseDataLua(chunk('"first\\013\\010second"')).players.Audit.reason, 'first\r\nsecond');
    const duplicateKeys = chunk('"ok"').replace('["Audit"] = { reason = "ok" }',
        '[ [[first\r\nsecond]] ] = {}, [ [=[first\nsecond]=] ] = {}');
    assert.throws(() => parseDataLua(duplicateKeys), /Powtórzony klucz/);
});

test('fresh store preserves the remote list when adding and removing without local state', async () => {
    const fake = github();
    const before = plain(await fake.store.read());
    const result = await fake.store.update(data => { data.players['New Player'] = player; });
    assert.equal(Object.keys(result.data.players).length, Object.keys(before.players).length + 1);
    for (const [name, entry] of Object.entries(before.players)) {
        before.players[name] = withKillDefaults(entry);
        assert.deepEqual(plain(result.data.players[name]), before.players[name]);
    }
    const restarted = createDataStore(fake.client, { owner: 'test', repo: 'test', path: 'Data.lua' });
    await restarted.update(data => { delete data.players['New Player']; });
    assert.deepEqual(plain((await restarted.read()).players), before.players);
});

test('every change reads current remote data and concurrent local commands are serialized', async () => {
    const fake = github();
    await fake.store.read();
    const external = parseDataLua(fake.content);
    external.players['External Edit'] = player;
    fake.content = generateLua(external);
    fake.sha = '2';
    await Promise.all(['First Player', 'Second Player'].map(name =>
        fake.store.update(data => { data.players[name] = player; })));
    assert.equal(Object.keys((await fake.store.read()).players).length, Object.keys(parseDataLua(original).players).length + 3);
    assert.deepEqual(fake.writes.map(write => write.sha), ['2', '3']);
});

test('failed reads and invalid remote data cannot publish an empty list', async () => {
    for (const status of [403, 404, 500]) {
        const fake = github();
        fake.readError = Object.assign(new Error('Read failed'), { status });
        await assert.rejects(fake.store.update(data => { data.players.New = player; }));
        assert.equal(fake.writes.length, 0);
    }
    const fake = github('invalid Lua');
    await assert.rejects(fake.store.update(data => { data.players.New = player; }));
    assert.equal(fake.writes.length, 0);
});
test('conflict/write failure does not retain a pending mutation; next command reads again', async () => {
    const fake = github();
    fake.writeError = Object.assign(new Error('Conflict'), { status: 409 });
    await assert.rejects(fake.store.update(data => { data.players.Failed = player; }));
    assert.equal(fake.reads.length, 3, 'a persistent conflict is retried a bounded number of times');
    fake.writeError = null;
    await fake.store.update(data => { data.players.Success = player; });
    assert.equal(fake.reads.length, 4);
    assert.equal(Object.hasOwn(parseDataLua(fake.content).players, 'Failed'), false);
    assert.ok(parseDataLua(fake.content).players.Success);
});

test('a SHA conflict re-reads the newer file and re-applies the change on top of it', async () => {
    const fake = github();
    const write = fake.client.rest.repos.createOrUpdateFileContents;
    let conflicts = 0;
    fake.client.rest.repos.createOrUpdateFileContents = async request => {
        if (conflicts++ === 0) {
            // Someone else commits between our read and our write.
            const external = parseDataLua(fake.content);
            external.players['External Edit'] = player;
            fake.content = generateLua(external);
            fake.sha = '2';
            throw Object.assign(new Error('Conflict'), { status: 409 });
        }
        return write(request);
    };
    const result = await fake.store.update(data => { data.players.Mine = player; });
    assert.equal(result.changed, true);
    assert.equal(fake.reads.length, 2);
    assert.deepEqual(fake.writes.map(request => request.sha), ['2']);
    const players = parseDataLua(fake.content).players;
    assert.ok(players['External Edit'] && players.Mine);
});

test('non-conflict write errors are not retried', async () => {
    const fake = github();
    fake.writeError = Object.assign(new Error('Server error'), { status: 500 });
    await assert.rejects(fake.store.update(data => { data.players.Failed = player; }));
    assert.equal(fake.reads.length, 1);
});

test('no-op removal does not publish or bump the version', async () => {
    const fake = github();
    const result = await fake.store.update(() => false);
    assert.equal(result.changed, false);
    assert.equal(result.data.version, parseDataLua(original).version);
    assert.equal(fake.writes.length, 0);
});

// The real client with its default plugins; only the network is replaced.
function realOctokit(onPut) {
    const remote = { content: generateLua({ version: 'v', lastUpdate: '', updatedBy: '',
        players: { 'Mega Enemy': { kills: '3' } } }), sha: 1, puts: [] };
    const json = (status, body) => new Response(JSON.stringify(body),
        { status, headers: { 'content-type': 'application/json' } });
    const fetch = async (url, options) => {
        if (options.method !== 'PUT') {
            return json(200, { type: 'file', encoding: 'base64', sha: String(remote.sha),
                content: Buffer.from(remote.content).toString('base64') });
        }
        const request = JSON.parse(options.body);
        const status = onPut(remote, request, () => {
            if (request.sha !== String(remote.sha)) return 409;
            remote.content = Buffer.from(request.content, 'base64').toString('utf8');
            remote.sha++;
            return 200;
        });
        remote.puts.push(status);
        return json(status, {});
    };
    const log = { debug() {}, info() {}, warn() {}, error() {} };
    remote.store = createDataStore(new Octokit({ auth: 'test', request: { fetch }, log }),
        { owner: 'test', repo: 'test', path: 'Data.lua' });
    remote.addKill = () => remote.store.update(data => {
        const entry = data.players['Mega Enemy'];
        entry.kills = String(Number(entry.kills) + 1);
    });
    remote.kills = () => parseDataLua(remote.content).players['Mega Enemy'].kills;
    return remote;
}

test('a write saved by GitHub whose response is lost is reported as uncertain and never applied twice', async () => {
    const remote = realOctokit((_, request, save) => { save(); return 502; });
    await assert.rejects(remote.addKill(), { status: 502 });
    assert.equal(remote.kills(), '4');
    assert.deepEqual(remote.puts, [502]);
});

test('a real client conflict re-reads the file at once instead of repeating the stale write', async () => {
    let first = true;
    const remote = realOctokit((state, request, save) => {
        if (first) { first = false; state.sha++; }
        return save();
    });
    await remote.addKill();
    assert.equal(remote.kills(), '4');
    assert.deepEqual(remote.puts, [409, 200]);
});

test('author IDs round-trip in a comment, so installed updaters and the addon see unchanged fields', () => {
    const names = ['Łukasz ]] "Kowal"', '__proto__', 'Without Id'];
    const data = { version: 'v', lastUpdate: '', updatedBy: '', players: Object.create(null) };
    for (const name of names) data.players[name] = { ...player };
    data.players[names[0]].addedById = '123456789012345678';
    data.players[names[1]].addedById = '2';
    const lua = generateLua(data);
    assert.equal(generateLua(parseDataLua(lua)), lua);
    const parsed = parseDataLua(lua);
    assert.deepEqual(names.map(name => parsed.players[name].addedById), ['123456789012345678', '2', undefined]);
    runLua(lua + '\nfor _, p in pairs(HuntLista_Data.players) do assert(p.addedById == nil) end');
    // Removing an entry by hand leaves a stale ID, which is dropped.
    assert.doesNotMatch(generateLua(parseDataLua(lua.replace(/ {8}\["__proto__"\] = \{[^}]*\},\n/, ''))), /__proto__/);
});

test('invalid author ID comments and ID fields outside the comment are rejected', () => {
    const base = generateLua({ version: 'v', lastUpdate: '', updatedBy: '', players: { Test: { ...player } } });
    const ids = text => base + '-- HuntLista-AuthorIds: ' + text + '\n';
    assert.equal(parseDataLua(ids('[["Test","1"]]')).players.Test.addedById, '1');
    for (const content of [ids('{'), ids('{}'), ids('["Test"]'), ids('[["Test",1]]'), ids('[["Test","x"]]'),
        ids('[]') + '-- HuntLista-AuthorIds: []\n', base.replace('note = "",', 'note = "", addedById = "1",')]) {
        assert.throws(() => parseDataLua(content));
    }
});

test('list reads and writes use the data branch instead of the default branch', async () => {
    const fake = github();
    await fake.store.read();
    await fake.store.update(data => { data.players.Branch = player; });
    assert.equal(fake.reads[0].ref, 'data');
    assert.equal(fake.writes[0].branch, 'data');
    assert.equal(fake.writes[0].path, 'Data.lua');

    const custom = github();
    custom.store = createDataStore(custom.client, {
        owner: 'test', repo: 'test', path: 'HuntLista/Data.lua', branch: 'lista',
    });
    await custom.store.read();
    assert.equal(custom.reads[0].ref, 'lista');
});

test('reasons with WoW escape sequences are rejected, other text is kept', () => {
    assert.equal(validateReason('Zażółć "x" \\ 🏹'), 'Zażółć "x" \\ 🏹');
    for (const reason of ['|TInterface\\Icons\\X:400|t', 'a|b', 'x'.repeat(1025)]) {
        assert.throws(() => validateReason(reason));
    }
});

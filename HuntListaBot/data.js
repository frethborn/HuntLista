const luaparse = require('luaparse');
const { TextDecoder } = require('node:util');

const utf8 = new TextDecoder('utf-8', { fatal: true, ignoreBOM: true });
const metadata = ['version', 'lastUpdate', 'updatedBy'];
const playerFields = ['reason', 'addedBy', 'addedAt', 'note', 'kills', 'lastKillBy', 'lastKillAt'];
// Discord IDs of entry authors live in a trailing Lua comment, not in a player field:
// updaters already installed by players reject files with unknown fields but skip comments.
const authorIdsPrefix = '-- HuntLista-AuthorIds: ';

function luaString(value) {
    if (typeof value !== 'string') throw new Error('Oczekiwano tekstu w danych listy.');
    return '"' + value.replace(/["\\\x00-\x1f\x7f]/g,
        char => '\\' + char.charCodeAt(0).toString().padStart(3, '0')) + '"';
}

function validateNick(nick) {
    // The addon never matches names containing '|' (WoW escape sequences), so reject them here.
    if (typeof nick !== 'string' || !nick.trim() || nick.length > 64 || /[\x00-\x1f\x7f|]/.test(nick)) {
        throw new Error('Nick musi mieć od 1 do 64 znaków, bez znaków sterujących i znaku |.');
    }
    // Game names never contain repeated spaces; collapse them so the entry can match in game.
    return nick.trim().replace(/\s+/g, ' ');
}

function checkFields(value, allowed, required = allowed) {
    if (!value || typeof value !== 'object' || Array.isArray(value)
        || Object.keys(value).some(key => !allowed.includes(key))
        || required.some(key => !Object.hasOwn(value, key))) {
        throw new Error('Niepoprawna struktura Data.lua.');
    }
}

function validateReason(reason) {
    if (reason.length > 1024) throw new Error('Powód może mieć najwyżej 1024 znaki.');
    // '|' starts WoW escape sequences (textures, links, colors) in every member's client.
    if (reason.includes('|')) throw new Error('Powód nie może zawierać znaku |.');
    return reason;
}

function validateAuthorId(id) {
    if (typeof id !== 'string' || !/^\d{1,20}$/.test(id)) throw new Error('Niepoprawne ID autora wpisu.');
    return id;
}

function validateData(data) {
    checkFields(data, [...metadata, 'players']);
    for (const key of metadata) luaString(data[key]);
    if (!data.players || typeof data.players !== 'object' || Array.isArray(data.players)) {
        throw new Error('Brak tabeli graczy w Data.lua.');
    }
    for (const [name, player] of Object.entries(data.players)) {
        if (!name.trim()) throw new Error('Pusty nick w Data.lua.');
        const { addedById, ...fields } = player;
        if (addedById !== undefined) validateAuthorId(addedById);
        checkFields(fields, playerFields, []);
        for (const value of Object.values(fields)) luaString(value);
    }
    return data;
}

function readAuthorIds(comments, players) {
    const lines = comments.filter(comment => comment.raw.startsWith(authorIdsPrefix));
    if (!lines.length) return;
    if (lines.length > 1) throw new Error('Powtórzona lista ID autorów w Data.lua.');
    const pairs = JSON.parse(utf8.decode(Buffer.from(lines[0].raw.slice(authorIdsPrefix.length), 'latin1')));
    if (!Array.isArray(pairs)) throw new Error('Niepoprawna lista ID autorów w Data.lua.');
    for (const pair of pairs) {
        if (!Array.isArray(pair) || pair.length !== 2 || typeof pair[0] !== 'string') {
            throw new Error('Niepoprawna lista ID autorów w Data.lua.');
        }
        const [name, id] = pair;
        validateAuthorId(id);
        // An entry deleted by hand may leave its ID behind.
        if (Object.hasOwn(players, name)) players[name].addedById = id;
    }
}

function parseDataLua(content) {
    if (typeof content !== 'string' || Buffer.byteLength(content, 'utf8') > 1024 * 1024) {
        throw new Error('Niepoprawny lub zbyt duży Data.lua.');
    }
    const ast = luaparse.parse(Buffer.from(content.replace(/^\uFEFF/, ''), 'utf8').toString('latin1'), {
        luaVersion: '5.1', encodingMode: 'pseudo-latin1', comments: true,
    });
    function literal(node, depth = 0) {
        if (node.type === 'StringLiteral') {
            const bytes = node.raw.startsWith('[') ? node.value.replace(/\r\n|\n\r|\r/g, '\n') : node.value;
            return utf8.decode(Buffer.from(bytes, 'latin1'));
        }
        if (node.type !== 'TableConstructorExpression' || depth > 2) {
            throw new Error('Data.lua może zawierać wyłącznie tabele i tekst.');
        }
        const value = Object.create(null);
        for (const field of node.fields) {
            let key;
            if (field.type === 'TableKeyString') key = field.key.name;
            else if (field.type === 'TableKey' && field.key.type === 'StringLiteral') key = literal(field.key);
            else throw new Error('Niepoprawny klucz w Data.lua.');
            if (Object.hasOwn(value, key)) throw new Error('Powtórzony klucz w Data.lua.');
            value[key] = literal(field.value, depth + 1);
        }
        return value;
    }
    if (ast.body.length !== 2) throw new Error('Nieoczekiwane instrukcje w Data.lua.');
    const values = ast.body.map((statement, index) => {
        const name = index === 0 ? 'HuntLista_Data' : 'HuntLista_Lookup';
        if (statement.type !== 'AssignmentStatement' || statement.variables.length !== 1
            || statement.variables[0].type !== 'Identifier' || statement.variables[0].name !== name
            || statement.init.length !== 1) throw new Error('Niepoprawne przypisanie w Data.lua.');
        return literal(statement.init[0]);
    });
    checkFields(values[1], []);
    for (const player of Object.values(values[0].players ?? {})) {
        if (Object.hasOwn(player, 'addedById')) throw new Error('Niepoprawna struktura Data.lua.');
    }
    validateData(values[0]);
    readAuthorIds(ast.comments, values[0].players);
    return values[0];
}

function generateLua(data) {
    validateData(data);
    let lua = `-- ============================================================
-- Hunt Lista - Dane (aktualizowane przez bota z Discorda / GitHub)
-- Nie edytuj ręcznie tego pliku jeśli używasz automatycznej aktualizacji.
-- ============================================================

HuntLista_Data = {
`;
    for (const key of metadata) lua += `    ${key} = ${luaString(data[key])},\n`;
    lua += '\n    players = {\n';
    const authorIds = [];
    for (const name of Object.keys(data.players).sort((a, b) => a.localeCompare(b))) {
        const p = data.players[name];
        // domyslne pola kill
        if (p.kills === undefined) p.kills = '0';
        if (p.lastKillBy === undefined) p.lastKillBy = '';
        if (p.lastKillAt === undefined) p.lastKillAt = '';
        lua += `        [${luaString(name)}] = {\n`;
        for (const key of playerFields) lua += `            ${key} = ${luaString(p[key] ?? '')},\n`;
        lua += '        },\n';
        if (p.addedById) authorIds.push([name, p.addedById]);
    }
    lua += '    }\n}\n\nHuntLista_Lookup = {}\n';
    if (authorIds.length) lua += authorIdsPrefix + JSON.stringify(authorIds) + '\n';
    parseDataLua(lua);
    return lua;
}

function bumpVersion(data) {
    const now = new Date();
    const date = now.toISOString().slice(0, 10);
    const previous = data.version.split('.');
    const number = previous[0] === date ? (parseInt(previous[1], 10) || 0) + 1 : 1;
    data.version = `${date}.${number}`;
    data.lastUpdate = now.toISOString().slice(0, 16).replace('T', ' ');
    data.updatedBy = 'DiscordBot';
}

// GitHub answers 409 when the file changed after it was read; nothing was written then.
const maxWriteAttempts = 3;

function createDataStore(octokit, repository) {
    // List updates stay off main so that branch can require pull requests.
    const branch = repository.branch || 'data';
    let pending = Promise.resolve();
    async function readSnapshot() {
        const { data: file } = await octokit.rest.repos.getContent({
            owner: repository.owner, repo: repository.repo, path: repository.path, ref: branch,
        });
        if (file.type !== 'file' || file.encoding !== 'base64' || !file.sha || typeof file.content !== 'string') {
            throw new Error('Nie udało się odczytać pliku Data.lua z GitHuba.');
        }
        const encoded = file.content.replace(/\s/g, '');
        const bytes = Buffer.from(encoded, 'base64');
        if (bytes.toString('base64') !== encoded) throw new Error('Niepoprawna zawartość pliku z GitHuba.');
        return { data: parseDataLua(utf8.decode(bytes)), sha: file.sha };
    }
    return {
        async read() { return (await readSnapshot()).data; },
        update(change) {
            const result = pending.then(async () => {
                for (let attempt = 1; ; attempt++) {
                    const { data, sha } = await readSnapshot();
                    if (change(data) === false) return { changed: false, data };
                    bumpVersion(data);
                    const content = Buffer.from(generateLua(data), 'utf8').toString('base64');
                    try {
                        await octokit.rest.repos.createOrUpdateFileContents({
                            owner: repository.owner, repo: repository.repo, path: repository.path,
                            branch, sha, content,
                            message: `Hunt Lista update ${data.version} (${Object.keys(data.players).length} graczy)`,
                            // Octokit would repeat this PUT after a lost response. If the first one was
                            // saved, the repeat gets 409 and the change would be applied twice below.
                            request: { retries: 0 },
                        });
                        return { changed: true, data };
                    } catch (error) {
                        // Re-read and re-apply the change on top of the newer file.
                        if (error?.status !== 409 || attempt >= maxWriteAttempts) throw error;
                    }
                }
            });
            pending = result.catch(() => {});
            return result;
        },
    };
}

module.exports = { luaString, validateNick, validateReason, parseDataLua, generateLua, createDataStore };

/**
 * Składnia plików addona HuntLista (patrz README, punkt CI).
 *
 * luaparse parsuje każdy plik .lua z folderu addona bez uruchamiania go,
 * więc złamana składnia łapie się tutaj, a nie w żywym kliencie Forever.
 * encodingMode 'pseudo-latin1' przepuszcza bajty UTF-8 jak w parserze bota;
 * continuation bytes (0x80-0xBF) nie mogą stworzyć cudzysłowów ani ukośników,
 * więc polskie znaki w stringach nie psują parsowania.
 */

const assert = require('node:assert/strict');
const { test } = require('node:test');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const luaparse = require('luaparse');

const addonDir = path.resolve(__dirname, '..', '..', 'HuntLista');
const botDir = path.resolve(__dirname, '..');

function readText(file) {
    return fs.readFileSync(file, 'utf8');
}

function addonLuaFiles() {
    return fs.readdirSync(addonDir).filter(name => name.endsWith('.lua')).sort();
}

test('Kazdy plik .lua addona parse sie luaparse', () => {
    const files = addonLuaFiles();
    assert.ok(files.length > 0, 'Brak plikow .lua w folderze addona.');
    for (const file of files) {
        const source = readText(path.join(addonDir, file));
        let ast;
        try {
            ast = luaparse.parse(Buffer.from(source, 'utf8').toString('latin1'), {
                luaVersion: '5.1',
                encodingMode: 'pseudo-latin1',
            });
        } catch (error) {
            assert.fail(`${file}: blad skladni Lua — ${error.message}`);
        }
        assert.equal(ast.type, 'Chunk', `${file}: oczekiwano bloku Lua.`);
    }
});

test('HuntLista.toc wczytuje dokladnie pliki z folderu addona', () => {
    const tocPath = path.join(addonDir, 'HuntLista.toc');
    assert.ok(fs.existsSync(tocPath), 'Brak HuntLista.toc w folderze addona.');

    const listed = readText(tocPath)
        .split(/\r?\n/)
        .map(line => line.trim())
        .filter(line => line !== '' && !line.startsWith('#'))
        .map(line => line.replace(/\s*;(?:[^;]|\r(?!\n))*$/, '').trim())
        .filter(line => line !== '');

    assert.ok(listed.length > 0, '.toc nie wymienia zadnych plikow.');
    assert.equal(new Set(listed).size, listed.length, '.toc wymienia ten sam plik wiecej niz raz.');

    const onDisk = new Set(addonLuaFiles());
    const inToc = new Set(listed);

    const missing = [...onDisk].filter(file => !inToc.has(file)).sort();
    const ghost = [...inToc].filter(file => !onDisk.has(file)).sort();

    assert.deepEqual(missing, [], `Pliki .lua nie wpisane do .toc: ${missing.join(', ')}`);
    assert.deepEqual(ghost, [], `Pliki w .toc spoza folderu addona: ${ghost.join(', ')}`);
});

test('Kod zrodlowy bota kompiluje sie bez bledu skladni', () => {
    const files = ['bot.js', 'data.js'];
    for (const file of files) {
        const source = readText(path.join(botDir, file));
        try {
            // Kompilacja bez uruchamiania: łapie ucięte nawiasy i błędy składni.
            new vm.Script(source, { filename: file });
        } catch (error) {
            assert.fail(`${file}: blad skladni JS — ${error.message}`);
        }
    }
});
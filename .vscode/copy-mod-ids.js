const fs = require('node:fs');
const path = require('node:path');
const { execFileSync } = require('node:child_process');

// Находит каталоги модов версии 42, исключая пример разработчиков.
function getModDirectories(root) {
    return fs.readdirSync(root, { withFileTypes: true })
        .filter((entry) => entry.isDirectory() && entry.name.toLowerCase() !== 'examplemod')
        .filter((entry) => {
            const info = path.join(root, entry.name, '42', 'mod.info');
            return fs.existsSync(info) && fs.statSync(info).isFile();
        })
        .map((entry) => entry.name)
        .sort();
}

// Читает идентификаторы модов и проверяет, что их можно объединить разделителем.
function getModIds(root) {
    const directories = getModDirectories(root);
    if (directories.length === 0) {
        throw new Error('В репозитории не найдено модов с 42\\mod.info.');
    }

    const ids = directories.map((name) => {
        const info = path.join(root, name, '42', 'mod.info');
        const content = fs.readFileSync(info, 'utf8').replace(/^\uFEFF/, '');
        const matches = [...content.matchAll(/^[\t ]*id[\t ]*=[\t ]*([^\r\n]*?)[\t ]*$/gm)];
        if (matches.length !== 1 || !matches[0][1] || matches[0][1].includes(';')) {
            throw new Error(`В ${info} должен быть один непустой id без точки с запятой.`);
        }
        return matches[0][1];
    });
    if (new Set(ids.map((id) => id.toLowerCase())).size !== ids.length) {
        throw new Error('Обнаружены повторяющиеся идентификаторы модов.');
    }
    return ids;
}

if (require.main === module) {
    const ids = getModIds(path.resolve(__dirname, '..')).join(';');
    execFileSync('powershell.exe', [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        '[Console]::InputEncoding = [System.Text.Encoding]::UTF8; Set-Clipboard -Value ([Console]::In.ReadToEnd())',
    ], { input: ids, stdio: ['pipe', 'inherit', 'inherit'] });
    console.log(`Скопировано в буфер обмена: ${ids}`);
}

module.exports = { getModDirectories, getModIds };

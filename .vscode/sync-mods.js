const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { getModDirectories } = require('./copy-mod-ids');

// Проверяет, что каталоги не совпадают и не вложены друг в друга.
function pathsOverlap(first, second) {
    const relative = path.relative(first, second);
    return relative === '' || (!relative.startsWith(`..${path.sep}`) && relative !== '..' && !path.isAbsolute(relative));
}

// Подготавливает копии и заменяет только одноимённые каталоги установленных модов.
function syncMods(root, destination) {
    root = fs.realpathSync(root);
    destination = fs.realpathSync(destination);
    if (pathsOverlap(root, destination) || pathsOverlap(destination, root)) {
        throw new Error('Каталог модов не должен совпадать с репозиторием или содержать его.');
    }
    const mods = getModDirectories(root);
    if (mods.length === 0) {
        throw new Error('В репозитории не найдено модов с 42\\mod.info.');
    }
    for (const name of mods) {
        const target = path.join(destination, name);
        const stat = fs.lstatSync(target, { throwIfNoEntry: false });
        if (stat && (!stat.isDirectory() || stat.isSymbolicLink())) {
            throw new Error(`Установленный мод не является обычным каталогом: ${target}`);
        }
    }

    const staging = fs.mkdtempSync(path.join(destination, '.pz-mod-sync-'));
    try {
        const copies = path.join(staging, 'copies');
        const backups = path.join(staging, 'backups');
        fs.mkdirSync(copies);
        fs.mkdirSync(backups);
        for (const name of mods) {
            fs.cpSync(path.join(root, name), path.join(copies, name), {
                recursive: true,
                errorOnExist: true,
                force: false,
            });
        }
        for (const name of mods) {
            const target = path.join(destination, name);
            const backup = path.join(backups, name);
            const stat = fs.lstatSync(target, { throwIfNoEntry: false });
            if (stat && (!stat.isDirectory() || stat.isSymbolicLink())) {
                throw new Error(`Установленный мод не является обычным каталогом: ${target}`);
            }
            const hadTarget = !!stat;
            if (hadTarget) {
                fs.renameSync(target, backup);
            }
            try {
                fs.renameSync(path.join(copies, name), target);
            } catch (error) {
                if (hadTarget) {
                    try {
                        fs.renameSync(backup, target);
                    } catch (restoreError) {
                        throw new Error(`Не удалось восстановить ${target}: ${restoreError.message}`, { cause: error });
                    }
                }
                throw error;
            }
            if (hadTarget) {
                fs.rmSync(backup, { recursive: true });
            }
            console.log(`Обновлён мод: ${name}`);
        }
        fs.rmdirSync(copies);
        fs.rmdirSync(backups);
        fs.rmdirSync(staging);
    } catch (error) {
        throw new Error(`Синхронизация не завершена. Временные файлы сохранены в ${staging}: ${error.message}`, { cause: error });
    }
}

if (require.main === module) {
    const root = path.resolve(__dirname, '..');
    const destination = process.argv[2] || path.join(os.homedir(), 'Zomboid', 'mods');
    syncMods(root, destination);
}

module.exports = { syncMods };

param(
    [string]$ModsDirectory = 'D:\Clouds\Yandex.Disk\Игры\Project Zomboid\mods'
)

$ErrorActionPreference = 'Stop'

$sourceRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$modsDirectory = (Resolve-Path -LiteralPath $ModsDirectory).Path
$projectDirectory = Split-Path -Parent $modsDirectory
$archivePath = Join-Path $projectDirectory 'ProjectZomboidMods.7z'

# Проверяет, совпадают ли пути или один из них находится внутри другого.
function Test-PathOverlap {
    param(
        [string]$First,
        [string]$Second
    )

    if ([string]::Equals($First, $Second, [System.StringComparison]::OrdinalIgnoreCase)) {
        return $true
    }

    $prefix = $First.TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar) + [System.IO.Path]::DirectorySeparatorChar
    return $Second.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)
}

# Проверяет, что точка повторной обработки принадлежит Windows Cloud Files.
function Test-CloudPlaceholder {
    param([string]$Path)

    $fsutil = Join-Path $env:SystemRoot 'System32\fsutil.exe'
    $output = & $fsutil reparsepoint query $Path 2>$null
    if ($LASTEXITCODE -ne 0) {
        throw "Не удалось проверить точку повторной обработки: $Path"
    }

    $tagMatch = [regex]::Match([string]($output | Select-Object -First 1), '0x[0-9A-Fa-f]{8}')
    if (-not $tagMatch.Success) {
        throw "Не удалось определить тип точки повторной обработки: $Path"
    }

    return $tagMatch.Value -match '^0x9000[0-9A-Fa-f]01A$'
}

if ((Test-PathOverlap $sourceRoot $modsDirectory) -or (Test-PathOverlap $modsDirectory $sourceRoot)) {
    throw 'Каталог назначения не должен совпадать с репозиторием или содержать его.'
}

$sevenZip = Get-Command '7z.exe' -ErrorAction SilentlyContinue |
    Select-Object -First 1 -ExpandProperty Source
if (-not $sevenZip) {
    $sevenZip = @(
        'C:\Program Files\7-Zip\7z.exe',
        'C:\Program Files (x86)\7-Zip\7z.exe'
    ) | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } |
        Select-Object -First 1
}
if (-not $sevenZip) {
    throw 'Не найден 7z.exe. Установите 7-Zip или добавьте его в PATH.'
}

$robocopy = Join-Path $env:SystemRoot 'System32\robocopy.exe'
if (-not (Test-Path -LiteralPath $robocopy -PathType Leaf)) {
    throw "Не найден robocopy.exe: $robocopy"
}

if (Test-Path -LiteralPath $archivePath) {
    $existingArchive = Get-Item -LiteralPath $archivePath -Force
    if ($existingArchive.PSIsContainer -or
        (($existingArchive.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -and
            -not (Test-CloudPlaceholder $archivePath))) {
        throw "Путь итогового архива занят не обычным файлом: $archivePath"
    }
}

$mods = @(
    Get-ChildItem -LiteralPath $sourceRoot -Directory |
        Where-Object {
            $_.Name -ine 'examplemod' -and
            (Test-Path -LiteralPath (Join-Path $_.FullName '42\mod.info') -PathType Leaf)
        } |
        Sort-Object -Property Name
)
if ($mods.Count -eq 0) {
    throw 'В репозитории не найдено модов с 42\mod.info.'
}

foreach ($mod in $mods) {
    $target = Join-Path $modsDirectory $mod.Name
    if (Test-Path -LiteralPath $target) {
        $targetItem = Get-Item -LiteralPath $target -Force
        if (-not $targetItem.PSIsContainer) {
            throw "В каталоге назначения найден не каталог: $target"
        }
        if (($targetItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -and
            -not (Test-CloudPlaceholder $target)) {
            throw "Отказ от изменения неизвестной точки повторной обработки: $target"
        }
    }
}

$archiveId = [guid]::NewGuid().ToString('N')
$staging = Join-Path ([System.IO.Path]::GetTempPath()) ('.pz-yandex-mod-publish-' + $archiveId)
$copies = Join-Path $staging 'copies'
$temporaryArchive = Join-Path $staging 'ProjectZomboidMods.7z'
$publishArchive = Join-Path $projectDirectory (".ProjectZomboidMods-$archiveId.tmp")
$backupDirectory = Join-Path $projectDirectory (".pz-yandex-mod-backup-$archiveId")
$backupArchive = Join-Path $backupDirectory 'ProjectZomboidMods.7z'
$backupMoved = $false
$newPublished = $false

try {
    if (Test-Path -LiteralPath $archivePath) {
        New-Item -ItemType Directory -Path $backupDirectory | Out-Null
        Move-Item -LiteralPath $archivePath -Destination $backupArchive
        $backupMoved = $true
    }

    New-Item -ItemType Directory -Path $copies -Force | Out-Null
    foreach ($mod in $mods) {
        Copy-Item -LiteralPath $mod.FullName -Destination (Join-Path $copies $mod.Name) -Recurse
    }

    foreach ($mod in $mods) {
        $source = Join-Path $copies $mod.Name
        $target = Join-Path $modsDirectory $mod.Name
        if (-not (Test-Path -LiteralPath $target)) {
            New-Item -ItemType Directory -Path $target | Out-Null
        }

        & $robocopy $source $target /MIR /COPY:DAT /DCOPY:DAT /R:2 /W:2 /NP
        if ($LASTEXITCODE -ge 8) {
            throw "Не удалось обновить мод $($mod.Name): robocopy завершился с кодом $LASTEXITCODE."
        }
        Write-Host "Обновлён мод: $($mod.Name)"
    }

    Push-Location -LiteralPath $projectDirectory
    try {
        & $sevenZip a -t7z $temporaryArchive 'mods' -mx=9 -y
        if ($LASTEXITCODE -ne 0) {
            throw "7-Zip завершился с кодом $LASTEXITCODE."
        }
    }
    finally {
        Pop-Location
    }

    if (-not (Test-Path -LiteralPath $temporaryArchive -PathType Leaf) -or (Get-Item -LiteralPath $temporaryArchive).Length -eq 0) {
        throw '7-Zip не создал непустой архив.'
    }

    Copy-Item -LiteralPath $temporaryArchive -Destination $publishArchive
    if ((Get-Item -LiteralPath $publishArchive).Length -ne (Get-Item -LiteralPath $temporaryArchive).Length) {
        throw 'Размер скопированного архива не совпадает с исходным.'
    }

    Move-Item -LiteralPath $publishArchive -Destination $archivePath
    $newPublished = $true
    Remove-Item -LiteralPath $staging -Recurse -Force
    if ($backupMoved) {
        Remove-Item -LiteralPath $backupArchive -Force
        $backupMoved = $false
    }
    Write-Host "Архив создан: $archivePath"
}
catch {
    $originalError = $_
    if ($backupMoved) {
        try {
            if ($newPublished) {
                Remove-Item -LiteralPath $archivePath -Force
            }
            Move-Item -LiteralPath $backupArchive -Destination $archivePath
            $backupMoved = $false
        }
        catch {
            throw "Ошибка публикации: $($originalError.Exception.Message). Не удалось восстановить прежний архив; он сохранён в $backupArchive`: $($_.Exception.Message)"
        }
    }
    throw $originalError
}
finally {
    if (Test-Path -LiteralPath $staging) {
        Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction Continue
    }
    if (Test-Path -LiteralPath $publishArchive) {
        Remove-Item -LiteralPath $publishArchive -Force -ErrorAction Continue
    }
    if ((Test-Path -LiteralPath $backupDirectory) -and -not $backupMoved) {
        Remove-Item -LiteralPath $backupDirectory -Force -ErrorAction Continue
    }
}


param(
    [string]$Destination = (Join-Path $HOME 'Zomboid\mods')
)

$ErrorActionPreference = 'Stop'

function Get-NormalizedPath {
    param([string]$Path)

    $resolved = [System.IO.Path]::GetFullPath($Path)
    $root = [System.IO.Path]::GetPathRoot($resolved)
    if ($resolved.Length -gt $root.Length) {
        return $resolved.TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar)
    }

    return $resolved
}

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

function Assert-RegularDirectory {
    param([string]$Path)

    if (Test-Path -LiteralPath $Path) {
        $item = Get-Item -LiteralPath $Path -Force
        if (-not $item.PSIsContainer -or ($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) {
            throw "Установленный мод не является обычным каталогом: $Path"
        }
    }
}

$root = Get-NormalizedPath (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$destination = Get-NormalizedPath (Resolve-Path -LiteralPath $Destination).Path
if (-not (Test-Path -LiteralPath $root -PathType Container)) {
    throw "Не найден каталог репозитория: $root"
}
if (-not (Test-Path -LiteralPath $destination -PathType Container)) {
    throw "Не найден каталог установленных модов: $destination"
}
if ((Test-PathOverlap $root $destination) -or (Test-PathOverlap $destination $root)) {
    throw 'Каталог модов не должен совпадать с репозиторием или содержать его.'
}

$mods = @(
    Get-ChildItem -LiteralPath $root -Directory |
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
    Assert-RegularDirectory (Join-Path $destination $mod.Name)
}

$staging = Join-Path $destination ('.pz-mod-sync-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $staging | Out-Null
$copies = Join-Path $staging 'copies'
$backups = Join-Path $staging 'backups'

try {
    New-Item -ItemType Directory -Path $copies, $backups | Out-Null

    foreach ($mod in $mods) {
        Copy-Item -LiteralPath $mod.FullName -Destination (Join-Path $copies $mod.Name) -Recurse
    }

    foreach ($mod in $mods) {
        $target = Join-Path $destination $mod.Name
        $backup = Join-Path $backups $mod.Name
        Assert-RegularDirectory $target

        $hadTarget = Test-Path -LiteralPath $target
        if ($hadTarget) {
            Move-Item -LiteralPath $target -Destination $backup
        }

        try {
            Move-Item -LiteralPath (Join-Path $copies $mod.Name) -Destination $target
        }
        catch {
            if ($hadTarget) {
                try {
                    Move-Item -LiteralPath $backup -Destination $target
                }
                catch {
                    throw "Не удалось восстановить $target после ошибки обновления: $($_.Exception.Message)"
                }
            }

            throw
        }

        if ($hadTarget) {
            Remove-Item -LiteralPath $backup -Recurse -Force
        }
        Write-Host "Обновлён мод: $($mod.Name)"
    }

    Remove-Item -LiteralPath $staging -Recurse -Force
}
catch {
    throw "Синхронизация не завершена. Временные файлы сохранены в $staging`: $($_.Exception.Message)"
}


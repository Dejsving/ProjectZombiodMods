$ErrorActionPreference = 'Stop'

$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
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

$ids = @()
foreach ($mod in $mods) {
    $info = Join-Path $mod.FullName '42\mod.info'
    $content = Get-Content -LiteralPath $info -Raw -Encoding UTF8
    $matches = [regex]::Matches($content, '(?m)^[\t ]*id[\t ]*=[\t ]*([^\r\n]*?)[\t ]*\r?$')
    if ($matches.Count -ne 1) {
        throw "В $info должен быть один непустой id без точки с запятой."
    }

    $id = $matches[0].Groups[1].Value
    if ([string]::IsNullOrEmpty($id) -or $id.Contains(';')) {
        throw "В $info должен быть один непустой id без точки с запятой."
    }
    $ids += $id
}

$seen = @{}
foreach ($id in $ids) {
    if ($seen.ContainsKey($id)) {
        throw 'Обнаружены повторяющиеся идентификаторы модов.'
    }
    $seen[$id] = $true
}

$joinedIds = $ids -join ';'
Set-Clipboard -Value $joinedIds
Write-Host "Скопировано в буфер обмена: $joinedIds"


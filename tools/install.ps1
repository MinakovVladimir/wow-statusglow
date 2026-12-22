<#
.SYNOPSIS
  Проверяет Lua (luacheck) и ставит StatusGlow в папку игры. С -Package — ещё собирает
  dist\StatusGlow-<версия>.zip (внутри папка StatusGlow — распаковать в Interface\AddOns).
.PARAMETER GameDir
  Папка клиента WoW Forever (где лежит Wow.exe). Пусто — только сборка архива (с -Package).
#>
param(
  [string]$GameDir = 'D:\GAMES\Battle.net\World of Warcraft\_forever_',
  [switch]$Package
)
$ErrorActionPreference = 'Stop'
$repo  = Split-Path -Parent $PSScriptRoot
# файлы аддона — из .toc (строки без ## и не пустые): новый файл в .toc сам попадает в проверку, установку и архив
$toc   = Join-Path $repo 'StatusGlow.toc'
$lua   = @(Get-Content -Encoding UTF8 $toc | ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith('#') })
foreach ($f in $lua) { if (-not (Test-Path (Join-Path $repo $f))) { throw "В StatusGlow.toc указан $f, а файла нет." } }
$files = @('StatusGlow.toc') + $lua

$exe = Join-Path $PSScriptRoot 'bin\luacheck.exe'
if (-not (Test-Path $exe)) { & (Join-Path $PSScriptRoot 'setup.ps1') }
& $exe ($lua | Where-Object { $_ -like '*.lua' } | ForEach-Object { Join-Path $repo $_ }) --config (Join-Path $repo '.luacheckrc') --no-cache
if ($LASTEXITCODE -ne 0) { throw 'luacheck нашёл проблемы — установка отменена.' }

if ($GameDir -and (Test-Path (Join-Path $GameDir 'Wow.exe'))) {
  $target = Join-Path $GameDir 'Interface\AddOns\StatusGlow'
  New-Item -ItemType Directory -Force $target | Out-Null
  foreach ($f in $files) { Copy-Item (Join-Path $repo $f) $target -Force }
  Write-Host "StatusGlow установлен: $target"
}

if ($Package) {
  $version = (Select-String -Path (Join-Path $repo 'StatusGlow.toc') -Pattern '^## Version:\s*(\S+)').Matches[0].Groups[1].Value
  $stage = Join-Path $repo 'dist\stage\StatusGlow'
  if (Test-Path (Join-Path $repo 'dist')) { Remove-Item -Recurse -Force (Join-Path $repo 'dist') }
  New-Item -ItemType Directory -Force $stage | Out-Null
  foreach ($f in $files) { Copy-Item (Join-Path $repo $f) $stage -Force }
  $zip = Join-Path $repo "dist\StatusGlow-$version.zip"
  Compress-Archive -Path $stage -DestinationPath $zip
  Remove-Item -Recurse -Force (Join-Path $repo 'dist\stage')
  Write-Host "Архив: $zip"
}

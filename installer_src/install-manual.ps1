<#
Am I Nima - Ручная установка русификатора v1.3 без запуска .exe
Открытый текстовый скрипт: копирует файлы перевода из папки payload\ в Am I Nima_Data\,
создаёт резервную копию в ru_backup_orig\ и подключает NeoLoc.AmINima.dll в JSON-списках Unity.
Никаких сетевых обращений или скрытых действий нет - код полностью читается в Блокноте.

Использование:
  install-manual.bat                         Интерактивный режим (установка или откат)
  install-manual.bat --install "Путь\к\игре" Установка без вопросов
  install-manual.bat --uninstall "Путь"      Откат и возврат оригинальных файлов
#>
param(
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$CliArgs = @()
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$mode = "interactive"
$GameDir = ""
for ($i = 0; $i -lt $CliArgs.Count; $i++) {
    $a = [string]$CliArgs[$i]
    if ($a -ieq "--install" -or $a -ieq "-install") { $mode = "install" }
    elseif ($a -ieq "--uninstall" -or $a -ieq "-uninstall" -or $a -ieq "--restore") { $mode = "uninstall" }
    elseif (($a -ieq "--game-dir" -or $a -ieq "-gamedir") -and ($i + 1) -lt $CliArgs.Count) { $GameDir = [string]$CliArgs[++$i] }
    elseif ($a -match "^--game-dir=(.+)$") { $GameDir = $Matches[1] }
    elseif ([string]::IsNullOrWhiteSpace($GameDir) -and -not $a.StartsWith("-")) { $GameDir = $a }
}

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$payloadDir = Join-Path $scriptDir "payload"
$dataDirName = "Am I Nima_Data"
$gameExeName = "Am I Nima.exe"
$dllName = "NeoLoc.AmINima.dll"
$hookAsm = "NeoLoc.AmINima"
$hookNs = "NeoLoc.AmINima"
$hookClass = "RussianLocBootstrap"
$hookMethod = "Init"
$backupDirName = "ru_backup_orig"
$siteUrl = "https://neoru-droid.github.io/games/am-i-nima/"
$telegramUrl = "https://t.me/neoru_droid"
$boostyUrl = "https://boosty.to/cd_tixo/posts/25f39e62-086d-4c31-813b-a7b02dbb4323"
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Test-ValidGameDir([string]$dir) {
    if ([string]::IsNullOrWhiteSpace($dir)) { return $false }
    $clean = $dir.Trim().Trim('"').TrimEnd('\', '/')
    try {
        $exePath = [System.IO.Path]::Combine($clean, $gameExeName)
        $saFile = [System.IO.Path]::Combine([System.IO.Path]::Combine($clean, $dataDirName), "ScriptingAssemblies.json")
        return [System.IO.File]::Exists($exePath) -and [System.IO.File]::Exists($saFile)
    } catch {
        return $false
    }
}

function Find-SteamGameDir([string]$explicitDir) {
    if (Test-ValidGameDir $explicitDir) { return $explicitDir.Trim().Trim('"').TrimEnd('\', '/') }
    $roots = New-Object System.Collections.Generic.List[string]
    foreach ($regPath in @("HKCU:\Software\Valve\Steam", "HKLM:\SOFTWARE\WOW6432Node\Valve\Steam")) {
        if (Test-Path $regPath) {
            $props = Get-ItemProperty -Path $regPath -ErrorAction SilentlyContinue
            if ($null -ne $props) {
                foreach ($propName in @("SteamPath", "InstallPath")) {
                    $propObj = $props.PSObject.Properties[$propName]
                    if ($null -ne $propObj -and -not [string]::IsNullOrWhiteSpace([string]$propObj.Value)) {
                        $norm = ([string]$propObj.Value -replace '/', '\').TrimEnd('\')
                        if (-not $roots.Contains($norm)) { $roots.Add($norm) }
                    }
                }
            }
        }
    }
    $pf86Root = ${env:ProgramFiles(x86)}
    if (-not [string]::IsNullOrWhiteSpace($pf86Root)) {
        $pf86 = [System.IO.Path]::Combine($pf86Root, "Steam")
        if ([System.IO.Directory]::Exists($pf86) -and -not $roots.Contains($pf86)) { $roots.Add($pf86) }
    }

    $libs = New-Object System.Collections.Generic.List[string]
    foreach ($r in $roots) {
        if (-not $libs.Contains($r)) { $libs.Add($r) }
        $vdf = [System.IO.Path]::Combine($r, "steamapps\libraryfolders.vdf")
        if ([System.IO.File]::Exists($vdf)) {
            $txt = [System.IO.File]::ReadAllText($vdf, [System.Text.Encoding]::UTF8)
            foreach ($m in [regex]::Matches($txt, '"path"\s+"([^"]+)"')) {
                $p = ($m.Groups[1].Value -replace '\\\\', '\').TrimEnd('\')
                if (-not $libs.Contains($p)) { $libs.Add($p) }
            }
        }
    }
    foreach ($lib in $libs) {
        $cand = [System.IO.Path]::Combine($lib, "steamapps\common\Am I Nima")
        if (Test-ValidGameDir $cand) { return $cand }
    }
    return ""
}

function Get-FileSha256([string]$path) {
    return (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Update-ScriptingAssemblies([string]$jsonPath, [bool]$add) {
    $raw = [System.IO.File]::ReadAllText($jsonPath, $utf8NoBom)
    $doc = $raw | ConvertFrom-Json
    $origNames = @($doc.names)
    $origTypes = @($doc.types)
    $names = @()
    $types = @()
    for ($i = 0; $i -lt $origNames.Count; $i++) {
        $n = [string]$origNames[$i]
        if ($n -ne $dllName) {
            $names += $n
            $types += [int]$origTypes[$i]
        }
    }
    if ($add) {
        $names += $dllName
        $types += 16
    }
    $doc.names = $names
    $doc.types = $types
    $outJson = [string]($doc | ConvertTo-Json -Depth 16 -Compress)
    [System.IO.File]::WriteAllText($jsonPath, $outJson, $utf8NoBom)
}

function Update-RuntimeInit([string]$jsonPath, [bool]$add) {
    $raw = [System.IO.File]::ReadAllText($jsonPath, $utf8NoBom)
    $doc = $raw | ConvertFrom-Json
    $roots = @()
    foreach ($item in @($doc.root)) {
        if ($null -eq $item) { continue }
        if ($item.assemblyName -eq $hookAsm -and $item.nameSpace -eq $hookNs -and $item.className -eq $hookClass -and $item.methodName -eq $hookMethod) {
            continue
        }
        $roots += $item
    }
    if ($add) {
        $entry = [PSCustomObject]@{
            assemblyName = $hookAsm
            nameSpace = $hookNs
            className = $hookClass
            methodName = $hookMethod
            loadTypes = 0
            isUnityClass = $false
        }
        $roots += $entry
    }
    $doc.root = $roots
    $outJson = [string]($doc | ConvertTo-Json -Depth 16 -Compress)
    [System.IO.File]::WriteAllText($jsonPath, $outJson, $utf8NoBom)
}

$interactive = ($mode -eq "interactive")
try {
    $resolvedDir = Find-SteamGameDir $GameDir
    if (-not (Test-ValidGameDir $resolvedDir)) {
        if (-not $interactive) {
            throw "Папка игры Am I Nima не найдена. Передайте путь аргументом: install-manual.bat --install `"C:\...\Am I Nima`""
        }
        Write-Host "============================================================"
        Write-Host "Am I Nima - Ручная установка русификатора v1.3 (без .exe)"
        Write-Host "============================================================"
        $entered = Read-Host "Укажите путь к папке игры Am I Nima (можно перетащить папку сюда)"
        $resolvedDir = $entered.Trim().Trim('"').TrimEnd('\', '/')
        if (-not (Test-ValidGameDir $resolvedDir)) {
            throw "В указанной папке нет Am I Nima.exe и Am I Nima_Data\ScriptingAssemblies.json: $resolvedDir"
        }
    }

    if ($interactive) {
        Write-Host "Папка игры: $resolvedDir"
        Write-Host "  1 - Установить русификатор"
        Write-Host "  2 - Удалить русификатор (вернуть оригинал)"
        $choice = (Read-Host "Выберите действие [1/2, Enter = 1]").Trim()
        $mode = if ($choice -eq "2") { "uninstall" } else { "install" }
    }

    $dataDir = Join-Path $resolvedDir $dataDirName
    $backupDir = Join-Path $resolvedDir $backupDirName
    $saPath = Join-Path $dataDir "ScriptingAssemblies.json"
    $riPath = Join-Path $dataDir "RuntimeInitializeOnLoads.json"
    $dstDll = Join-Path (Join-Path $dataDir "Managed") $dllName
    $dstLoc = Join-Path (Join-Path $dataDir "StreamingAssets") "NeoLocRU"

    if ($mode -eq "install") {
        $srcDll = Join-Path (Join-Path $payloadDir "Managed") $dllName
        $srcLoc = Join-Path (Join-Path $payloadDir "StreamingAssets") "NeoLocRU"
        if (-not (Test-Path -LiteralPath $srcDll) -or -not (Test-Path -LiteralPath $srcLoc)) {
            throw "Рядом со скриптом не найдена папка payload\. Распакуйте весь архив целиком."
        }
        if (-not (Test-Path -LiteralPath $backupDir)) {
            New-Item -ItemType Directory -Force -Path $backupDir | Out-Null
        }
        $saBak = Join-Path $backupDir "ScriptingAssemblies.json"
        $riBak = Join-Path $backupDir "RuntimeInitializeOnLoads.json"
        if (-not (Test-Path -LiteralPath $saBak)) { Copy-Item -LiteralPath $saPath -Destination $saBak -Force }
        if (-not (Test-Path -LiteralPath $riBak)) { Copy-Item -LiteralPath $riPath -Destination $riBak -Force }

        # Патчим от чистых оригиналов из резервной копии (идемпотентно при переустановке)
        Copy-Item -LiteralPath $saBak -Destination $saPath -Force
        Copy-Item -LiteralPath $riBak -Destination $riPath -Force
        Update-ScriptingAssemblies $saPath $true
        Update-RuntimeInit $riPath $true

        Copy-Item -LiteralPath $srcDll -Destination $dstDll -Force
        if (-not (Test-Path -LiteralPath $dstLoc)) {
            New-Item -ItemType Directory -Force -Path $dstLoc | Out-Null
        }
        Copy-Item -Path (Join-Path $srcLoc "*") -Destination $dstLoc -Recurse -Force

        $manifest = [PSCustomObject]@{
            app_id = 3224600
            version = "1.3"
            data_dir_name = $dataDirName
            dll_file = $dllName
            sa_patched_sha256 = Get-FileSha256 $saPath
            ri_patched_sha256 = Get-FileSha256 $riPath
        }
        $manifestJson = [string]($manifest | ConvertTo-Json -Depth 8)
        [System.IO.File]::WriteAllText((Join-Path $backupDir "manual_manifest.json"), $manifestJson, $utf8NoBom)
        Write-Host ""
        Write-Host "Готово: русификатор Am I Nima v1.3 установлен (без запуска .exe)."
        Write-Host "Резервная копия оригиналов сохранена в: $backupDir"
        Write-Host "Для возврата оригинала запустите: install-manual.bat --uninstall `"$resolvedDir`""
        Write-Host ""
        Write-Host "Другие переводы и обновления: $siteUrl"
        Write-Host "Фиксы под патчи Steam:        $telegramUrl"
        Write-Host "Поддержать перевод (Boosty):  $boostyUrl"
    }
    else {
        $saBak = Join-Path $backupDir "ScriptingAssemblies.json"
        $riBak = Join-Path $backupDir "RuntimeInitializeOnLoads.json"
        if (Test-Path -LiteralPath $saBak) {
            Copy-Item -LiteralPath $saBak -Destination $saPath -Force
        } else {
            Update-ScriptingAssemblies $saPath $false
        }
        if (Test-Path -LiteralPath $riBak) {
            Copy-Item -LiteralPath $riBak -Destination $riPath -Force
        } else {
            Update-RuntimeInit $riPath $false
        }
        if (Test-Path -LiteralPath $dstDll) { Remove-Item -LiteralPath $dstDll -Force }
        if (Test-Path -LiteralPath $dstLoc) { Remove-Item -LiteralPath $dstLoc -Recurse -Force }
        if (Test-Path -LiteralPath $backupDir) { Remove-Item -LiteralPath $backupDir -Recurse -Force }
        Write-Host ""
        Write-Host "Готово: русификатор удалён, оригинальные файлы Am I Nima восстановлены."
    }

    if ($interactive) {
        if ($mode -eq "install") {
            Write-Host ""
            $exitChoice = (Read-Host "Enter - закрыть окно, 1 - открыть каталог переводов в браузере").Trim()
            if ($exitChoice -eq "1") { Start-Process $siteUrl }
        } else {
            Read-Host "Нажмите Enter для выхода" | Out-Null
        }
    }
    exit 0
}
catch {
    Write-Error ("ОШИБКА: " + $_.Exception.Message + " | " + $_.ScriptStackTrace)
    if ($interactive) { Read-Host "Нажмите Enter для выхода" | Out-Null }
    exit 1
}

<#
Am I Nima - Ручная установка русификатора v1.8 без запуска .exe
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
$elevated = $false
$pauseOnExit = $false
for ($i = 0; $i -lt $CliArgs.Count; $i++) {
    $a = [string]$CliArgs[$i]
    if ($a -ieq "--install" -or $a -ieq "-install") { $mode = "install" }
    elseif ($a -ieq "--uninstall" -or $a -ieq "-uninstall" -or $a -ieq "--restore") { $mode = "uninstall" }
    elseif ($a -ieq "--elevated" -or $a -ieq "-elevated") { $elevated = $true }
    elseif ($a -ieq "--pause" -or $a -ieq "-pause") { $pauseOnExit = $true }
    elseif (($a -ieq "--game-dir" -or $a -ieq "-gamedir") -and ($i + 1) -lt $CliArgs.Count) { $GameDir = [string]$CliArgs[++$i] }
    elseif ($a -match "^--game-dir=(.+)$") { $GameDir = $Matches[1] }
    elseif ([string]::IsNullOrWhiteSpace($GameDir) -and -not $a.StartsWith("-")) { $GameDir = $a }
}

$scriptFile = $MyInvocation.MyCommand.Path
$scriptDir = Split-Path -Parent $scriptFile
$payloadDir = Join-Path $scriptDir "payload"
$dataDirName = "Am I Nima_Data"
$gameExeName = "Am I Nima.exe"
$dllName = "NeoLoc.AmINima.dll"
$hookAsm = "NeoLoc.AmINima"
$hookNs = "NeoLoc.AmINima"
$hookClass = "RussianLocBootstrap"
$hookMethod = "Init"
$backupDirName = "ru_backup_orig"
$siteUrl = "https://neoru-droid.com/games/am-i-nima/"
$telegramUrl = "https://t.me/neoru_droid"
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
            try {
                $txt = [System.IO.File]::ReadAllText($vdf, [System.Text.Encoding]::UTF8)
                foreach ($m in [regex]::Matches($txt, '"path"\s+"([^"]+)"')) {
                    $p = ($m.Groups[1].Value -replace '\\\\', '\').TrimEnd('\')
                    if (-not $libs.Contains($p)) { $libs.Add($p) }
                }
            } catch { }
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

function Clear-RestrictiveAttributes([string]$path) {
    if ([string]::IsNullOrWhiteSpace($path) -or -not [System.IO.File]::Exists($path)) { return }
    $attrs = [System.IO.File]::GetAttributes($path)
    $mask = [System.IO.FileAttributes]::ReadOnly -bor [System.IO.FileAttributes]::Hidden
    $stripped = $attrs -band (-bnot $mask)
    if ($stripped -ne $attrs) {
        [System.IO.File]::SetAttributes($path, $stripped)
    }
}

function Clear-TreeRestrictiveAttributes([string]$dirPath) {
    if ([string]::IsNullOrWhiteSpace($dirPath) -or -not [System.IO.Directory]::Exists($dirPath)) { return }
    foreach ($f in [System.IO.Directory]::GetFiles($dirPath, "*", [System.IO.SearchOption]::AllDirectories)) {
        Clear-RestrictiveAttributes $f
    }
    $mask = [System.IO.FileAttributes]::ReadOnly -bor [System.IO.FileAttributes]::Hidden
    foreach ($d in [System.IO.Directory]::GetDirectories($dirPath, "*", [System.IO.SearchOption]::AllDirectories)) {
        $da = [System.IO.File]::GetAttributes($d)
        $ds = $da -band (-bnot $mask)
        if ($ds -ne $da) { [System.IO.File]::SetAttributes($d, $ds) }
    }
    $ra = [System.IO.File]::GetAttributes($dirPath)
    $rs = $ra -band (-bnot $mask)
    if ($rs -ne $ra) { [System.IO.File]::SetAttributes($dirPath, $rs) }
}

function Test-IsElevated {
    try {
        $id = [System.Security.Principal.WindowsIdentity]::GetCurrent()
        if ($null -eq $id) { return $false }
        $principal = New-Object System.Security.Principal.WindowsPrincipal($id)
        return $principal.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch {
        return $false
    }
}

function Test-CanWriteDir([string]$dirPath) {
    if ([string]::IsNullOrWhiteSpace($dirPath) -or -not [System.IO.Directory]::Exists($dirPath)) { return $true }
    $probe = [System.IO.Path]::Combine($dirPath, ".ru_uac_probe_" + [Guid]::NewGuid().ToString("N") + ".tmp")
    try {
        $fs = [System.IO.File]::Open($probe, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
        $fs.Close()
        return $true
    } catch [System.UnauthorizedAccessException] {
        return $false
    } catch {
        return $true
    } finally {
        try {
            if ([System.IO.File]::Exists($probe)) { [System.IO.File]::Delete($probe) }
        } catch { }
    }
}

function Invoke-ElevatedRelaunch([string]$targetMode, [string]$targetGameDir, [bool]$keepOpen) {
    $cleanDir = $targetGameDir.Trim().Trim('"')
    if (-not ($cleanDir.Length -le 3 -and $cleanDir.EndsWith(":\"))) {
        $cleanDir = $cleanDir.TrimEnd('\', '/')
    }
    if ($cleanDir.EndsWith("\")) { $cleanDir += "\" }
    $argList = @(
        "-NoProfile",
        "-ExecutionPolicy", "Bypass",
        "-File", "`"$scriptFile`"",
        "--elevated",
        "--$targetMode",
        "--game-dir", "`"$cleanDir`""
    )
    if ($keepOpen) { $argList += "--pause" }
    Write-Host "Для записи в папку игры требуются права администратора Windows (UAC)..."
    try {
        $proc = Start-Process -FilePath "powershell.exe" -ArgumentList $argList -Verb RunAs -Wait -PassThru
        if ($null -eq $proc) { return 1 }
        return [int]$proc.ExitCode
    } catch {
        Write-Host "Запрос прав администратора отменён или не выполнен: $($_.Exception.Message)" -ForegroundColor Yellow
        return 1
    }
}

function Test-IsAccessDeniedError($ex) {
    $cur = $ex
    while ($null -ne $cur) {
        if ($cur -is [System.UnauthorizedAccessException]) { return $true }
        $cur = $cur.InnerException
    }
    return $false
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
    Clear-RestrictiveAttributes $jsonPath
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
    Clear-RestrictiveAttributes $jsonPath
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
        Write-Host "Am I Nima - Ручная установка русификатора v1.8 (без .exe)"
        Write-Host "============================================================"
        $entered = [string](Read-Host "Укажите путь к папке игры Am I Nima (можно перетащить папку сюда)")
        $resolvedDir = $entered.Trim().Trim('"').TrimEnd('\', '/')
        if (-not (Test-ValidGameDir $resolvedDir)) {
            throw "В указанной папке нет Am I Nima.exe и Am I Nima_Data\ScriptingAssemblies.json: $resolvedDir"
        }
    }

    if ($interactive) {
        Write-Host "Папка игры: $resolvedDir"
        Write-Host "  1 - Установить русификатор"
        Write-Host "  2 - Удалить русификатор (вернуть оригинал)"
        $choice = ([string](Read-Host "Выберите действие [1/2, Enter = 1]")).Trim()
        $mode = if ($choice -eq "2") { "uninstall" } else { "install" }
    }

    $dataDir = Join-Path $resolvedDir $dataDirName
    $managedDir = Join-Path $dataDir "Managed"
    $backupDir = Join-Path $resolvedDir $backupDirName
    $saPath = Join-Path $dataDir "ScriptingAssemblies.json"
    $riPath = Join-Path $dataDir "RuntimeInitializeOnLoads.json"
    $dstDll = Join-Path $managedDir $dllName
    $dstLoc = Join-Path (Join-Path $dataDir "StreamingAssets") "NeoLocRU"

    if (-not $elevated -and -not (Test-IsElevated)) {
        if (-not (Test-CanWriteDir $resolvedDir) -or -not (Test-CanWriteDir $dataDir) -or -not (Test-CanWriteDir $managedDir)) {
            $uacExit = Invoke-ElevatedRelaunch $mode $resolvedDir $interactive
            if ($interactive -and $uacExit -ne 0) {
                Read-Host "Нажмите Enter для выхода" | Out-Null
            }
            exit $uacExit
        }
    }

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

        # Патчим живые JSON-файлы хирургически (идемпотентно, сохраняя сторонние моды и патчи Steam)
        Update-ScriptingAssemblies $saPath $true
        Update-RuntimeInit $riPath $true

        Clear-RestrictiveAttributes $dstDll
        Copy-Item -LiteralPath $srcDll -Destination $dstDll -Force
        if (-not (Test-Path -LiteralPath $dstLoc)) {
            New-Item -ItemType Directory -Force -Path $dstLoc | Out-Null
        } else {
            Clear-TreeRestrictiveAttributes $dstLoc
        }
        Copy-Item -Path (Join-Path $srcLoc "*") -Destination $dstLoc -Recurse -Force

        $locHashes = [ordered]@{}
        foreach ($f in [System.IO.Directory]::GetFiles($dstLoc, "*", [System.IO.SearchOption]::AllDirectories)) {
            $rel = $f.Substring($dstLoc.Length).TrimStart('\', '/').Replace('\', '/')
            $locHashes[$rel] = Get-FileSha256 $f
        }
        $manifest = [PSCustomObject]@{
            app_id = 3224600
            version = "1.8"
            data_dir_name = $dataDirName
            dll_file = $dllName
            dll_sha256 = Get-FileSha256 $dstDll
            loc_files = $locHashes
            sa_patched_sha256 = Get-FileSha256 $saPath
            ri_patched_sha256 = Get-FileSha256 $riPath
        }
        $manifestJson = [string]($manifest | ConvertTo-Json -Depth 8)
        $manualMfPath = Join-Path $backupDir "manual_manifest.json"
        Clear-RestrictiveAttributes $manualMfPath
        [System.IO.File]::WriteAllText($manualMfPath, $manifestJson, $utf8NoBom)
        Write-Host ""
        Write-Host "Готово: русификатор Am I Nima v1.8 установлен (без запуска .exe)."
        Write-Host "Резервная копия оригиналов сохранена в: $backupDir"
        Write-Host "Для возврата оригинала запустите: install-manual.bat --uninstall `"$resolvedDir`""
        Write-Host ""
        Write-Host "Страница игры, видео-демо и обновления: $siteUrl"
        Write-Host "Фиксы под патчи Steam:                  $telegramUrl"
    }
    else {
        # Хирургически снимаем только NeoLoc.AmINima.dll, не затирая патчи Steam и другие моды
        if (Test-Path -LiteralPath $saPath) { Update-ScriptingAssemblies $saPath $false }
        if (Test-Path -LiteralPath $riPath) { Update-RuntimeInit $riPath $false }
        $manualMfPath = Join-Path $backupDir "manual_manifest.json"
        $manualMf = $null
        if ([System.IO.File]::Exists($manualMfPath)) {
            try { $manualMf = ([System.IO.File]::ReadAllText($manualMfPath, $utf8NoBom) | ConvertFrom-Json) } catch { $manualMf = $null }
        }
        if ($null -ne $manualMf -and $manualMf.PSObject.Properties["dll_sha256"] -and [System.IO.File]::Exists($dstDll)) {
            if ([string]::Equals((Get-FileSha256 $dstDll), [string]$manualMf.dll_sha256, [System.StringComparison]::OrdinalIgnoreCase)) {
                Clear-RestrictiveAttributes $dstDll
                [System.IO.File]::Delete($dstDll)
            }
        }
        if ($null -ne $manualMf -and $manualMf.PSObject.Properties["loc_files"] -and [System.IO.Directory]::Exists($dstLoc)) {
            foreach ($prop in $manualMf.loc_files.PSObject.Properties) {
                $relLoc = ([string]$prop.Name).Replace('/', [System.IO.Path]::DirectorySeparatorChar)
                if ([string]::IsNullOrWhiteSpace($relLoc) -or $relLoc.Contains("..") -or [System.IO.Path]::IsPathRooted($relLoc)) { continue }
                $fp = [System.IO.Path]::Combine($dstLoc, $relLoc)
                if ([System.IO.File]::Exists($fp) -and [string]::Equals((Get-FileSha256 $fp), [string]$prop.Value, [System.StringComparison]::OrdinalIgnoreCase)) {
                    Clear-RestrictiveAttributes $fp
                    [System.IO.File]::Delete($fp)
                }
            }
            $locDirs = @([System.IO.Directory]::GetDirectories($dstLoc, "*", [System.IO.SearchOption]::AllDirectories) | Sort-Object { $_.Length } -Descending)
            foreach ($ld in $locDirs) {
                if (([System.IO.Directory]::GetFileSystemEntries($ld)).Length -eq 0) {
                    [System.IO.Directory]::Delete($ld, $false)
                }
            }
            if (([System.IO.Directory]::GetFileSystemEntries($dstLoc)).Length -eq 0) {
                [System.IO.Directory]::Delete($dstLoc, $false)
            }
        }
        if ([System.IO.Directory]::Exists($backupDir)) {
            foreach ($bakName in @("ScriptingAssemblies.json", "RuntimeInitializeOnLoads.json", "manual_manifest.json")) {
                $bf = Join-Path $backupDir $bakName
                if ([System.IO.File]::Exists($bf)) {
                    Clear-RestrictiveAttributes $bf
                    [System.IO.File]::Delete($bf)
                }
            }
            if (([System.IO.Directory]::GetFileSystemEntries($backupDir)).Length -eq 0) {
                [System.IO.Directory]::Delete($backupDir, $false)
            }
        }
        Write-Host ""
        Write-Host "Готово: русификатор удалён, оригинальные файлы Am I Nima восстановлены."
    }

    if ($interactive -or $pauseOnExit) {
        if ($mode -eq "install") {
            Write-Host ""
            $exitChoice = ([string](Read-Host "Enter - закрыть окно, 1 - открыть страницу игры и видео-демо в браузере")).Trim()
            if ($exitChoice -eq "1") { Start-Process $siteUrl }
        } else {
            Read-Host "Нажмите Enter для выхода" | Out-Null
        }
    }
    exit 0
}
catch {
    if (Test-IsAccessDeniedError $_.Exception) {
        if (-not $elevated -and -not (Test-IsElevated) -and (Test-ValidGameDir $resolvedDir) -and ($mode -eq "install" -or $mode -eq "uninstall")) {
            $uacExit = Invoke-ElevatedRelaunch $mode $resolvedDir $interactive
            if ($interactive -and $uacExit -ne 0) { Read-Host "Нажмите Enter для выхода" | Out-Null }
            exit $uacExit
        }
        Write-Host ""
        Write-Host ("ОШИБКА: Отказано в доступе к файлам игры: " + $_.Exception.Message) -ForegroundColor Red
        Write-Host "Что проверить:"
        Write-Host "  1. Запустите install-manual.bat правой кнопкой мыши -> Запуск от имени администратора."
        Write-Host "  2. Закройте игру Am I Nima и убедитесь, что файлы не заняты."
        Write-Host "  3. В Безопасности Windows проверьте раздел Защита от программ-шантажистов -> Контролируемый доступ к папкам."
    } else {
        Write-Error ("ОШИБКА: " + $_.Exception.Message + " | " + $_.ScriptStackTrace)
    }
    if ($interactive -or $pauseOnExit) { Read-Host "Нажмите Enter для выхода" | Out-Null }
    exit 1
}

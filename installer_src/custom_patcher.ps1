<#
Am I Nima - Патчер Unity JSON-манифестов для WPF-установщика v1.16 (0 .exe, PowerShell 5.1+)
Хирургически подключает и отключает NeoLoc.AmINima.dll в ScriptingAssemblies.json
и RuntimeInitializeOnLoads.json с резервной копией в ru_backup_orig\ru_manifest.json
и защитой от отката патчей Steam / сторонних модов.
#>
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('install', 'uninstall', 'status')]
    [string]$Action,
    [Parameter(Mandatory = $true)]
    [string]$GameDir,
    [string]$PayloadDir = '',
    [string]$BackupDir = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:AppId = 3224600
$script:Version = '1.16'
$script:DataDirName = 'Am I Nima_Data'
$script:DllName = 'NeoLoc.AmINima.dll'
$script:HookAsm = 'NeoLoc.AmINima'
$script:HookNs = 'NeoLoc.AmINima'
$script:HookClass = 'RussianLocBootstrap'
$script:HookMethod = 'Init'
$script:LocSubdir = 'NeoLocRU'
$script:Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Get-Sha256Hex {
    param([byte[]]$Bytes)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $hash = $sha.ComputeHash($Bytes)
        return ([BitConverter]::ToString($hash)).Replace('-', '').ToLowerInvariant()
    } finally {
        $sha.Dispose()
    }
}

function Clear-RestrictiveAttributes {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path) -or -not [System.IO.File]::Exists($Path)) { return }
    try {
        $attrs = [System.IO.File]::GetAttributes($Path)
        $mask = [System.IO.FileAttributes]::ReadOnly -bor [System.IO.FileAttributes]::Hidden
        $stripped = $attrs -band (-bnot $mask)
        if ($stripped -ne $attrs) {
            [System.IO.File]::SetAttributes($Path, $stripped)
        }
    } catch { }
}

function Clear-TreeRestrictiveAttributes {
    param([string]$DirPath)
    if ([string]::IsNullOrWhiteSpace($DirPath) -or -not [System.IO.Directory]::Exists($DirPath)) { return }
    try {
        foreach ($f in [System.IO.Directory]::GetFiles($DirPath, '*', [System.IO.SearchOption]::AllDirectories)) {
            Clear-RestrictiveAttributes -Path $f
        }
    } catch { }
}

function Write-BytesAtomic {
    param([string]$TargetPath, [byte[]]$Bytes)
    $dir = Split-Path -Parent $TargetPath
    if (-not [string]::IsNullOrWhiteSpace($dir) -and -not [System.IO.Directory]::Exists($dir)) {
        [void][System.IO.Directory]::CreateDirectory($dir)
    }
    $tmp = $TargetPath + '.neoru_tmp_' + ([Guid]::NewGuid().ToString('N').Substring(0, 8))
    [System.IO.File]::WriteAllBytes($tmp, $Bytes)
    try {
        Clear-RestrictiveAttributes -Path $TargetPath
        if ([System.IO.File]::Exists($TargetPath)) {
            [System.IO.File]::Delete($TargetPath)
        }
        [System.IO.File]::Move($tmp, $TargetPath)
    } finally {
        if ([System.IO.File]::Exists($tmp)) {
            try { [System.IO.File]::Delete($tmp) } catch { }
        }
    }
}

function Get-PropValue {
    param([object]$Obj, [string]$Name, [object]$Default = $null)
    if ($null -eq $Obj) { return $Default }
    if ($Obj -is [System.Collections.IDictionary]) {
        if ($Obj.Contains($Name) -and $null -ne $Obj[$Name]) { return $Obj[$Name] }
        return $Default
    }
    $prop = $Obj.PSObject.Properties[$Name]
    if ($null -ne $prop -and $null -ne $prop.Value) { return $prop.Value }
    return $Default
}

function Read-JsonObjectSafe {
    param([string]$Path)
    if (-not [System.IO.File]::Exists($Path)) { return $null }
    try {
        $text = [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
        if ([string]::IsNullOrWhiteSpace($text)) { return $null }
        return ($text | ConvertFrom-Json)
    } catch {
        return $null
    }
}

function Test-HasScriptingAssemblyEntry {
    param([string]$JsonPath)
    $doc = Read-JsonObjectSafe -Path $JsonPath
    if ($null -eq $doc) { return $false }
    $names = Get-PropValue -Obj $doc -Name 'names' -Default @()
    foreach ($n in @($names)) {
        if ([string]$n -eq $script:DllName) { return $true }
    }
    return $false
}

function Test-HasRuntimeInitEntry {
    param([string]$JsonPath)
    $doc = Read-JsonObjectSafe -Path $JsonPath
    if ($null -eq $doc) { return $false }
    $roots = Get-PropValue -Obj $doc -Name 'root' -Default @()
    foreach ($item in @($roots)) {
        if ($null -eq $item) { continue }
        $asm = [string](Get-PropValue -Obj $item -Name 'assemblyName' -Default '')
        $ns = [string](Get-PropValue -Obj $item -Name 'nameSpace' -Default '')
        $cls = [string](Get-PropValue -Obj $item -Name 'className' -Default '')
        $mtd = [string](Get-PropValue -Obj $item -Name 'methodName' -Default '')
        if ($asm -eq $script:HookAsm -and $ns -eq $script:HookNs -and $cls -eq $script:HookClass -and $mtd -eq $script:HookMethod) {
            return $true
        }
    }
    return $false
}

function Transform-ScriptingAssembliesText {
    param([string]$RawText, [bool]$Add)
    $doc = $RawText | ConvertFrom-Json
    $origNames = @(Get-PropValue -Obj $doc -Name 'names' -Default @())
    $origTypes = @(Get-PropValue -Obj $doc -Name 'types' -Default @())
    $names = New-Object System.Collections.ArrayList
    $types = New-Object System.Collections.ArrayList
    $count = [Math]::Min($origNames.Count, $origTypes.Count)
    for ($i = 0; $i -lt $count; $i++) {
        $n = [string]$origNames[$i]
        if ($n -ne $script:DllName) {
            [void]$names.Add($n)
            [void]$types.Add([int]$origTypes[$i])
        }
    }
    if ($Add) {
        [void]$names.Add($script:DllName)
        [void]$types.Add(16)
    }
    $doc.names = [object[]]$names.ToArray()
    $doc.types = [object[]]$types.ToArray()
    return [string]($doc | ConvertTo-Json -Depth 16 -Compress)
}

function Transform-RuntimeInitText {
    param([string]$RawText, [bool]$Add)
    $doc = $RawText | ConvertFrom-Json
    $roots = New-Object System.Collections.ArrayList
    foreach ($item in @(Get-PropValue -Obj $doc -Name 'root' -Default @())) {
        if ($null -eq $item) { continue }
        $asm = [string](Get-PropValue -Obj $item -Name 'assemblyName' -Default '')
        $ns = [string](Get-PropValue -Obj $item -Name 'nameSpace' -Default '')
        $cls = [string](Get-PropValue -Obj $item -Name 'className' -Default '')
        $mtd = [string](Get-PropValue -Obj $item -Name 'methodName' -Default '')
        if ($asm -eq $script:HookAsm -and $ns -eq $script:HookNs -and $cls -eq $script:HookClass -and $mtd -eq $script:HookMethod) {
            continue
        }
        [void]$roots.Add($item)
    }
    if ($Add) {
        $entry = [PSCustomObject]@{
            assemblyName = $script:HookAsm
            nameSpace    = $script:HookNs
            className    = $script:HookClass
            methodName   = $script:HookMethod
            loadTypes    = 0
            isUnityClass = $false
        }
        [void]$roots.Add($entry)
    }
    $doc.root = [object[]]$roots.ToArray()
    return [string]($doc | ConvertTo-Json -Depth 16 -Compress)
}

function Invoke-PatchTarget {
    param(
        [string]$Kind,
        [string]$RelPosix,
        [string]$LivePath,
        [string]$BakPath,
        [string]$LegacyBakPath,
        [object]$PrevEntry
    )
    $liveBytes = [System.IO.File]::ReadAllBytes($LivePath)
    $liveSha = Get-Sha256Hex -Bytes $liveBytes
    $liveText = [System.Text.Encoding]::UTF8.GetString($liveBytes)
    if ($liveText.Length -gt 0 -and [int]$liveText[0] -eq 0xFEFF) {
        $liveText = $liveText.Substring(1)
    }

    $reuseBackup = $false
    if ($null -ne $PrevEntry -and [System.IO.File]::Exists($BakPath)) {
        $prevPatched = ([string](Get-PropValue -Obj $PrevEntry -Name 'patched_sha256' -Default '')).ToLowerInvariant()
        $prevOrig = ([string](Get-PropValue -Obj $PrevEntry -Name 'orig_sha256' -Default '')).ToLowerInvariant()
        $bakActualSha = Get-Sha256Hex -Bytes ([System.IO.File]::ReadAllBytes($BakPath))
        if ($bakActualSha -eq $prevOrig -and ($liveSha -eq $prevPatched -or $liveSha -eq $prevOrig)) {
            $reuseBackup = $true
        }
    }

    if (-not $reuseBackup) {
        $cleanBackupBytes = $liveBytes
        $alreadyHooked = if ($Kind -eq 'sa') {
            Test-HasScriptingAssemblyEntry -JsonPath $LivePath
        } else {
            Test-HasRuntimeInitEntry -JsonPath $LivePath
        }
        if ($alreadyHooked) {
            if ([System.IO.File]::Exists($LegacyBakPath)) {
                $cleanBackupBytes = [System.IO.File]::ReadAllBytes($LegacyBakPath)
            } else {
                $stripped = if ($Kind -eq 'sa') {
                    Transform-ScriptingAssembliesText -RawText $liveText -Add $false
                } else {
                    Transform-RuntimeInitText -RawText $liveText -Add $false
                }
                $cleanBackupBytes = $script:Utf8NoBom.GetBytes($stripped)
            }
        }
        Write-BytesAtomic -TargetPath $BakPath -Bytes $cleanBackupBytes
    }

    $patchedText = if ($Kind -eq 'sa') {
        Transform-ScriptingAssembliesText -RawText $liveText -Add $true
    } else {
        Transform-RuntimeInitText -RawText $liveText -Add $true
    }
    $patchedBytes = $script:Utf8NoBom.GetBytes($patchedText)
    Write-BytesAtomic -TargetPath $LivePath -Bytes $patchedBytes

    return [PSCustomObject]@{
        RelPosix      = $RelPosix
        OrigSha256    = Get-Sha256Hex -Bytes ([System.IO.File]::ReadAllBytes($BakPath))
        PatchedSha256 = Get-Sha256Hex -Bytes $patchedBytes
    }
}

function Test-IsReparsePoint {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return $false }
    try {
        if (-not [System.IO.File]::Exists($Path) -and -not [System.IO.Directory]::Exists($Path)) { return $false }
        $attrs = [System.IO.File]::GetAttributes($Path)
        return (($attrs -band [System.IO.FileAttributes]::ReparsePoint) -ne 0)
    } catch {
        return $false
    }
}

function Assert-BackupIntegrity {
    param(
        [string]$RelPosix,
        [string]$BakPath,
        [object]$PrevEntry
    )
    if ($null -eq $PrevEntry -or -not [System.IO.File]::Exists($BakPath)) { return }
    $expectedOrig = ([string](Get-PropValue -Obj $PrevEntry -Name 'orig_sha256' -Default '')).ToLowerInvariant()
    if (-not $expectedOrig) { return }
    $actualSha = Get-Sha256Hex -Bytes ([System.IO.File]::ReadAllBytes($BakPath))
    if ($actualSha -ne $expectedOrig) {
        throw "Повреждена контрольная сумма резервной копии: $RelPosix. Удаление отменено, файлы не изменены."
    }
}

function Invoke-RestoreTarget {
    param(
        [string]$Kind,
        [string]$LivePath,
        [string]$BakPath,
        [object]$PrevEntry
    )
    if (-not [System.IO.File]::Exists($LivePath)) { return }
    $liveBytes = [System.IO.File]::ReadAllBytes($LivePath)
    $liveSha = Get-Sha256Hex -Bytes $liveBytes

    if ($null -ne $PrevEntry) {
        $expectedPatched = ([string](Get-PropValue -Obj $PrevEntry -Name 'patched_sha256' -Default '')).ToLowerInvariant()
        $expectedOrig = ([string](Get-PropValue -Obj $PrevEntry -Name 'orig_sha256' -Default '')).ToLowerInvariant()
        if ($expectedOrig -and $liveSha -eq $expectedOrig) {
            return
        }
        if ($liveSha -eq $expectedPatched -and [System.IO.File]::Exists($BakPath)) {
            $bakBytes = [System.IO.File]::ReadAllBytes($BakPath)
            if ((Get-Sha256Hex -Bytes $bakBytes) -eq $expectedOrig) {
                Write-BytesAtomic -TargetPath $LivePath -Bytes $bakBytes
                return
            }
        }
    }

    $stillHooked = if ($Kind -eq 'sa') {
        Test-HasScriptingAssemblyEntry -JsonPath $LivePath
    } else {
        Test-HasRuntimeInitEntry -JsonPath $LivePath
    }
    if (-not $stillHooked) {
        return
    }

    $liveText = [System.Text.Encoding]::UTF8.GetString($liveBytes)
    if ($liveText.Length -gt 0 -and [int]$liveText[0] -eq 0xFEFF) {
        $liveText = $liveText.Substring(1)
    }
    $cleanedText = if ($Kind -eq 'sa') {
        Transform-ScriptingAssembliesText -RawText $liveText -Add $false
    } else {
        Transform-RuntimeInitText -RawText $liveText -Add $false
    }
    Write-BytesAtomic -TargetPath $LivePath -Bytes ($script:Utf8NoBom.GetBytes($cleanedText))
}

$resolvedGameDir = $GameDir.Trim().Trim('"').TrimEnd('\', '/')
$resolvedBackupDir = if ([string]::IsNullOrWhiteSpace($BackupDir)) {
    [System.IO.Path]::Combine($resolvedGameDir, 'ru_backup_orig')
} else {
    $BackupDir.Trim().Trim('"').TrimEnd('\', '/')
}
$dataDir = [System.IO.Path]::Combine($resolvedGameDir, $script:DataDirName)
$managedDir = [System.IO.Path]::Combine($dataDir, 'Managed')
$saPath = [System.IO.Path]::Combine($dataDir, 'ScriptingAssemblies.json')
$riPath = [System.IO.Path]::Combine($dataDir, 'RuntimeInitializeOnLoads.json')
$dllPath = [System.IO.Path]::Combine($managedDir, $script:DllName)
$ruManifestPath = [System.IO.Path]::Combine($resolvedBackupDir, 'ru_manifest.json')
$backupManifestPath = [System.IO.Path]::Combine($resolvedBackupDir, 'backup_manifest.json')

$saRelPosix = "$($script:DataDirName)/ScriptingAssemblies.json"
$riRelPosix = "$($script:DataDirName)/RuntimeInitializeOnLoads.json"
$saBakPath = [System.IO.Path]::Combine([System.IO.Path]::Combine($resolvedBackupDir, $script:DataDirName), 'ScriptingAssemblies.json')
$riBakPath = [System.IO.Path]::Combine([System.IO.Path]::Combine($resolvedBackupDir, $script:DataDirName), 'RuntimeInitializeOnLoads.json')

if ($Action -eq 'status') {
    $installed = [System.IO.File]::Exists($dllPath) `
        -and (Test-HasScriptingAssemblyEntry -JsonPath $saPath) `
        -and (Test-HasRuntimeInitEntry -JsonPath $riPath)
    $hasBackup = [System.IO.File]::Exists($ruManifestPath) -or [System.IO.File]::Exists($backupManifestPath)
    Write-Output "INSTALLED=$installed"
    Write-Output "HAS_BACKUP=$hasBackup"
    exit 0
}

if ($Action -eq 'install') {
    if (-not [System.IO.File]::Exists($saPath) -or -not [System.IO.File]::Exists($riPath)) {
        throw "Не найдены ScriptingAssemblies.json и RuntimeInitializeOnLoads.json в $dataDir."
    }
    if (-not [System.IO.Directory]::Exists($resolvedBackupDir)) {
        [void][System.IO.Directory]::CreateDirectory($resolvedBackupDir)
    }

    $prevRu = Read-JsonObjectSafe -Path $ruManifestPath
    $prevEntries = Get-PropValue -Obj $prevRu -Name 'entries' -Default $null

    $saRes = Invoke-PatchTarget -Kind 'sa' -RelPosix $saRelPosix -LivePath $saPath `
        -BakPath $saBakPath -LegacyBakPath ([System.IO.Path]::Combine($resolvedBackupDir, 'ScriptingAssemblies.json')) `
        -PrevEntry (Get-PropValue -Obj $prevEntries -Name $saRelPosix -Default $null)

    $riRes = Invoke-PatchTarget -Kind 'ri' -RelPosix $riRelPosix -LivePath $riPath `
        -BakPath $riBakPath -LegacyBakPath ([System.IO.Path]::Combine($resolvedBackupDir, 'RuntimeInitializeOnLoads.json')) `
        -PrevEntry (Get-PropValue -Obj $prevEntries -Name $riRelPosix -Default $null)

    $entriesMap = [ordered]@{}
    $entriesMap[$saRelPosix] = [ordered]@{
        orig_sha256    = $saRes.OrigSha256
        patched_sha256 = $saRes.PatchedSha256
    }
    $entriesMap[$riRelPosix] = [ordered]@{
        orig_sha256    = $riRes.OrigSha256
        patched_sha256 = $riRes.PatchedSha256
    }
    $ruDoc = [ordered]@{
        version       = $script:Version
        app_id        = $script:AppId
        data_dir_name = $script:DataDirName
        dll           = "$($script:DataDirName)/Managed/$($script:DllName)"
        loc_dir       = "$($script:DataDirName)/StreamingAssets/$($script:LocSubdir)"
        entries       = $entriesMap
    }
    $ruJson = ($ruDoc | ConvertTo-Json -Depth 12) + "`n"
    Write-BytesAtomic -TargetPath $ruManifestPath -Bytes ($script:Utf8NoBom.GetBytes($ruJson))

    if (-not [System.IO.File]::Exists($backupManifestPath)) {
        $nowIso = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
        $backupFiles = @(
            [ordered]@{
                rel_path           = "$($script:DataDirName)\ScriptingAssemblies.json"
                backup_rel_path    = "$($script:DataDirName)\ScriptingAssemblies.json"
                orig_sha256        = $saRes.OrigSha256
                patched_sha256     = $saRes.PatchedSha256
                existed_originally = $true
            },
            [ordered]@{
                rel_path           = "$($script:DataDirName)\RuntimeInitializeOnLoads.json"
                backup_rel_path    = "$($script:DataDirName)\RuntimeInitializeOnLoads.json"
                orig_sha256        = $riRes.OrigSha256
                patched_sha256     = $riRes.PatchedSha256
                existed_originally = $true
            }
        )
        $bmDoc = [ordered]@{
            manifest_version  = 1
            installer_version = $script:Version
            app_id            = $script:AppId
            created_utc       = $nowIso
            updated_utc       = $nowIso
            files             = $backupFiles
        }
        $bmJson = ($bmDoc | ConvertTo-Json -Depth 12) + "`n"
        Write-BytesAtomic -TargetPath $backupManifestPath -Bytes ($script:Utf8NoBom.GetBytes($bmJson))
    } else {
        # Reinstall: refresh only our SA/RI records so the WPF installer never restores from stale hashes
        $bmExisting = Read-JsonObjectSafe -Path $backupManifestPath
        $bmRecs = @(Get-PropValue -Obj $bmExisting -Name 'files' -Default @())
        $bmChanged = $false
        foreach ($rec in $bmRecs) {
            if ($null -eq $rec) { continue }
            $rp = ([string](Get-PropValue -Obj $rec -Name 'rel_path' -Default '')).Replace('\', '/')
            $res = if ($rp -eq $saRelPosix) { $saRes } elseif ($rp -eq $riRelPosix) { $riRes } else { $null }
            if ($null -eq $res) { continue }
            if ([string](Get-PropValue -Obj $rec -Name 'orig_sha256' -Default '') -ne $res.OrigSha256 -or
                [string](Get-PropValue -Obj $rec -Name 'patched_sha256' -Default '') -ne $res.PatchedSha256) {
                $rec.orig_sha256 = $res.OrigSha256
                $rec.patched_sha256 = $res.PatchedSha256
                $bmChanged = $true
            }
        }
        if ($bmChanged) {
            $bmExisting.updated_utc = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
            $bmJson = ($bmExisting | ConvertTo-Json -Depth 12) + "`n"
            Write-BytesAtomic -TargetPath $backupManifestPath -Bytes ($script:Utf8NoBom.GetBytes($bmJson))
        }
    }

    Write-Output 'Подключён NeoLoc.AmINima.dll в ScriptingAssemblies.json и RuntimeInitializeOnLoads.json.'
    exit 0
}

if ($Action -eq 'uninstall') {
    foreach ($checkPath in @($resolvedBackupDir, $saBakPath, $riBakPath, $saPath, $riPath)) {
        if (Test-IsReparsePoint -Path $checkPath) {
            throw "Отказ: обнаружена ссылка на пути $checkPath. Удаление отменено, файлы не изменены."
        }
    }
    $prevRu = $null
    if ([System.IO.File]::Exists($ruManifestPath)) {
        $prevRu = Read-JsonObjectSafe -Path $ruManifestPath
        if ($null -eq $prevRu) {
            throw 'Повреждён манифест ru_manifest.json. Удаление отменено, файлы не изменены.'
        }
    }
    $prevEntries = Get-PropValue -Obj $prevRu -Name 'entries' -Default $null
    $saPrev = Get-PropValue -Obj $prevEntries -Name $saRelPosix -Default $null
    $riPrev = Get-PropValue -Obj $prevEntries -Name $riRelPosix -Default $null

    Assert-BackupIntegrity -RelPosix $saRelPosix -BakPath $saBakPath -PrevEntry $saPrev
    Assert-BackupIntegrity -RelPosix $riRelPosix -BakPath $riBakPath -PrevEntry $riPrev

    Invoke-RestoreTarget -Kind 'sa' -LivePath $saPath -BakPath $saBakPath -PrevEntry $saPrev
    Invoke-RestoreTarget -Kind 'ri' -LivePath $riPath -BakPath $riBakPath -PrevEntry $riPrev

    foreach ($f in @($ruManifestPath, $saBakPath, $riBakPath)) {
        Clear-RestrictiveAttributes -Path $f
    }
    foreach ($f in @($ruManifestPath, $saBakPath, $riBakPath)) {
        if ([System.IO.File]::Exists($f)) {
            try { [System.IO.File]::Delete($f) } catch { }
        }
    }

    $bm = Read-JsonObjectSafe -Path $backupManifestPath
    if ($null -ne $bm) {
        $bmFiles = @(Get-PropValue -Obj $bm -Name 'files' -Default @())
        $onlyUnityJson = ($bmFiles.Count -gt 0)
        foreach ($rec in $bmFiles) {
            $rp = ([string](Get-PropValue -Obj $rec -Name 'rel_path' -Default '')).Replace('\', '/')
            if ($rp -ne $saRelPosix -and $rp -ne $riRelPosix) {
                $onlyUnityJson = $false
                break
            }
        }
        if ($onlyUnityJson -and [System.IO.File]::Exists($backupManifestPath)) {
            Clear-RestrictiveAttributes -Path $backupManifestPath
            try { [System.IO.File]::Delete($backupManifestPath) } catch { }
        }
    }
    if ([System.IO.Directory]::Exists($resolvedBackupDir)) {
        $bakDataDir = [System.IO.Path]::Combine($resolvedBackupDir, $script:DataDirName)
        if ([System.IO.Directory]::Exists($bakDataDir) -and ([System.IO.Directory]::GetFileSystemEntries($bakDataDir)).Length -eq 0) {
            try { [System.IO.Directory]::Delete($bakDataDir, $false) } catch { }
        }
        if (([System.IO.Directory]::GetFileSystemEntries($resolvedBackupDir)).Length -eq 0) {
            try { [System.IO.Directory]::Delete($resolvedBackupDir, $false) } catch { }
        }
    }

    Write-Output 'Отключён NeoLoc.AmINima.dll из ScriptingAssemblies.json и RuntimeInitializeOnLoads.json.'
    exit 0
}

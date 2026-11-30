param(
    [Parameter(Mandatory = $true)][string]$SetupCsPath,
    [Parameter(Mandatory = $true)][string]$SkinCsPath,
    [Parameter(Mandatory = $true)][string]$SkinDir,
    [Parameter(Mandatory = $true)][string]$OutputExePath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$cscPath = "C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
if (-not (Test-Path -LiteralPath $cscPath)) { throw "Missing csc.exe: $cscPath" }

$outDir = Split-Path -Parent $OutputExePath
if (-not [string]::IsNullOrWhiteSpace($outDir) -and -not (Test-Path -LiteralPath $outDir)) {
    New-Item -ItemType Directory -Force -Path $outDir | Out-Null
}

$icoPath = Join-Path $SkinDir "app.ico"
$bannerPath = Join-Path $SkinDir "setup_banner.jpg"
$logoPath = Join-Path $SkinDir "setup_logo.png"
$fontPath = Join-Path $SkinDir "setup_title_font.ttf"

$tempManifestPath = Join-Path ([System.IO.Path]::GetTempPath()) ("nima_ru_manifest_" + [Guid]::NewGuid().ToString("N") + ".manifest")
$manifestXml = @"
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<assembly xmlns="urn:schemas-microsoft-com:asm.v1" manifestVersion="1.0">
  <assemblyIdentity version="1.7.0.0" name="neoru.aminima.ru.setup" type="win32"/>
  <trustInfo xmlns="urn:schemas-microsoft-com:asm.v3">
    <security>
      <requestedPrivileges>
        <requestedExecutionLevel level="asInvoker" uiAccess="false"/>
      </requestedPrivileges>
    </security>
  </trustInfo>
</assembly>
"@
[System.IO.File]::WriteAllText($tempManifestPath, $manifestXml, (New-Object System.Text.UTF8Encoding($false)))

try {
    $cscArgs = @(
        "/nologo",
        "/optimize+",
        "/warnaserror+",
        "/debug-",
        "/codepage:65001",
        "/platform:anycpu",
        "/target:winexe",
        "/win32icon:$icoPath",
        "/win32manifest:$tempManifestPath",
        "/out:$OutputExePath",
        "/r:System.dll",
        "/r:System.Core.dll",
        "/r:System.Drawing.dll",
        "/r:System.Windows.Forms.dll",
        "/r:System.Web.Extensions.dll",
        "/resource:$bannerPath,setup_banner.jpg",
        "/resource:$logoPath,setup_logo.png",
        "/resource:$fontPath,setup_title_font.ttf",
        $SetupCsPath,
        $SkinCsPath
    )

    & $cscPath @cscArgs
    if ($LASTEXITCODE -ne 0) {
        throw "csc.exe failed with exit code $LASTEXITCODE"
    }

    $hash = (Get-FileHash -LiteralPath $OutputExePath -Algorithm SHA256).Hash.ToLowerInvariant()
    $sizeBytes = (Get-Item -LiteralPath $OutputExePath).Length
    Write-Host "Built thin $OutputExePath ($sizeBytes bytes, sha256=$hash)"
}
finally {
    if (Test-Path -LiteralPath $tempManifestPath) {
        Remove-Item -LiteralPath $tempManifestPath -Force -ErrorAction SilentlyContinue
    }
}

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$bt = 'C:\Users\admin\AppData\Local\Android\Sdk\build-tools\36.0.0'
$plat = 'C:\Users\admin\AppData\Local\Android\Sdk\platforms\android-35\android.jar'
$ovlSrc = Join-Path $root 'overlay-src'
$commonDir = Join-Path $root 'common'
$distDir = Join-Path $root 'dist'
$ks = Join-Path $root 'tools\release-debug.keystore'
$tmp = Join-Path $env:TEMP ("duywifi5gfull_build_" + $PID)

function Invoke-Checked {
    param([string]$Exe, [string[]]$ToolArgs)
    & $Exe @ToolArgs
    if ($LASTEXITCODE -ne 0) {
        throw "Tool failed ($LASTEXITCODE): $Exe $($ToolArgs -join ' ')"
    }
}

function Build-OverlayApk {
    param([string]$ManifestPath, [string]$OutName, [string]$FlatZip)
    $unaligned = Join-Path $tmp ("unaligned_" + $OutName)
    $aligned = Join-Path $tmp ("aligned_" + $OutName)
    $tmpOut = Join-Path $tmp $OutName
    $finalOut = Join-Path $commonDir $OutName

    Invoke-Checked "$bt\aapt2.exe" @('link', '-o', $unaligned, '-I', $plat, '--manifest', $ManifestPath, '--min-sdk-version', '31', '--target-sdk-version', '35', $FlatZip)
    Invoke-Checked "$bt\zipalign.exe" @('-f', '-p', '4', $unaligned, $aligned)
    Invoke-Checked "$bt\apksigner.bat" @('sign', '--ks', $ks, '--ks-pass', 'pass:android', '--key-pass', 'pass:android', '--out', $tmpOut, $aligned)
    Invoke-Checked "$bt\apksigner.bat" @('verify', $tmpOut)
    Move-Item -Force $tmpOut $finalOut
    Remove-Item "$finalOut.idsig", "$tmpOut.idsig" -Force -ErrorAction SilentlyContinue
    Write-Host "Built: $finalOut ($((Get-Item $finalOut).Length) bytes)"
}

New-Item -ItemType Directory -Force -Path $commonDir, $distDir, $tmp | Out-Null
try {
    if (-not (Test-Path $ks)) {
        $ErrorActionPreference = 'Continue'
        & keytool -genkey -keystore $ks -storepass android -alias androiddebugkey -keypass android -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=DuyWiFi5GFull,O=Doanduy09,C=VN" 2>$null
        $rc = $LASTEXITCODE
        $ErrorActionPreference = 'Stop'
        if ($rc -ne 0 -or -not (Test-Path $ks)) { throw "Failed to generate $ks" }
    }

    # 1. Build both SoftapOverlay.apk (b5q verified bind-mount) and DuySoftapOverlay.apk (additive priority=999 RRO)
    $flatZip = Join-Path $tmp 'res.zip'
    Invoke-Checked "$bt\aapt2.exe" @('compile', '--dir', (Join-Path $ovlSrc 'res'), '-o', $flatZip)
    Build-OverlayApk -ManifestPath (Join-Path $ovlSrc 'AndroidManifest.xml') -OutName 'SoftapOverlay.apk' -FlatZip $flatZip
    Build-OverlayApk -ManifestPath (Join-Path $ovlSrc 'AndroidManifest-additive.xml') -OutName 'DuySoftapOverlay.apk' -FlatZip $flatZip

    # 2. Enforce LF line endings on all module text files
    $lfFiles = @(
        'module.prop',
        'sepolicy.rule',
        'config.conf',
        'customize.sh',
        'post-fs-data.sh',
        'service.sh',
        'action.sh',
        'uninstall.sh',
        'update.json',
        'overlay-src\AndroidManifest.xml',
        'overlay-src\AndroidManifest-additive.xml',
        'overlay-src\res\values\bools.xml',
        'overlay-src\res\values\integers.xml',
        'tools\build_module.sh',
        'tools\offline_smoke_test.sh',
        'tools\on_device_verify.sh',
        'META-INF\com\google\android\update-binary',
        'META-INF\com\google\android\updater-script'
    )
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    foreach ($rel in $lfFiles) {
        $fp = Join-Path $root $rel
        if (Test-Path $fp) {
            $txt = ([IO.File]::ReadAllText($fp)) -replace "`r`n?", "`n"
            [IO.File]::WriteAllText($fp, $txt, $utf8NoBom)
        }
    }

    # 3. Package KernelSU/Magisk flashable zip (forward-slash entries!)
    $outZip = Join-Path $distDir 'duywifi5gfull.zip'
    Remove-Item $outZip -Force -ErrorAction SilentlyContinue
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $fs = [IO.File]::Open($outZip, [IO.FileMode]::Create)
    $zip = New-Object System.IO.Compression.ZipArchive($fs, [System.IO.Compression.ZipArchiveMode]::Create)
    try {
        $includeItems = @('module.prop','sepolicy.rule','config.conf','customize.sh','post-fs-data.sh','service.sh','action.sh','uninstall.sh','META-INF','common','devices')
        foreach ($item in $includeItems) {
            $full = Join-Path $root $item
            if (-not (Test-Path $full)) { continue }
            $files = if ((Get-Item $full) -is [IO.DirectoryInfo]) {
                Get-ChildItem $full -Recurse -File | Where-Object { $_.Extension -ne '.idsig' }
            } else {
                @(Get-Item $full)
            }
            foreach ($f in $files) {
                $rel = $f.FullName.Substring($root.Length + 1).Replace('\', '/')
                $entry = $zip.CreateEntry($rel, [System.IO.Compression.CompressionLevel]::Optimal)
                $es = $entry.Open()
                try {
                    $bytes = [IO.File]::ReadAllBytes($f.FullName)
                    $es.Write($bytes, 0, $bytes.Length)
                } finally {
                    $es.Dispose()
                }
            }
        }
    } finally {
        $zip.Dispose()
        $fs.Dispose()
    }

    Write-Host "Built: $outZip ($((Get-Item $outZip).Length) bytes)"
} finally {
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
}

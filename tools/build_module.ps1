$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$bt = 'C:\Users\admin\AppData\Local\Android\Sdk\build-tools\36.0.0'
$plat = 'C:\Users\admin\AppData\Local\Android\Sdk\platforms\android-35\android.jar'
$ovlSrc = Join-Path $root 'overlay-src'
$commonDir = Join-Path $root 'common'
$distDir = Join-Path $root 'dist'
$tmp = Join-Path $env:TEMP 'duywifi5gfull_build'

New-Item -ItemType Directory -Force -Path $commonDir, $distDir, $tmp | Out-Null
Remove-Item "$tmp\*" -Recurse -Force -ErrorAction SilentlyContinue

# 1. Build SoftapOverlay.apk from overlay-src/
$flatZip = Join-Path $tmp 'res.zip'
$unalignedApk = Join-Path $tmp 'unaligned.apk'
$alignedApk = Join-Path $tmp 'aligned.apk'
$outApk = Join-Path $commonDir 'SoftapOverlay.apk'
$ks = Join-Path $tmp 'debug.keystore'

& "$bt\aapt2.exe" compile --dir (Join-Path $ovlSrc 'res') -o $flatZip
& "$bt\aapt2.exe" link -o $unalignedApk -I $plat --manifest (Join-Path $ovlSrc 'AndroidManifest.xml') $flatZip
& "$bt\zipalign.exe" -f -p 4 $unalignedApk $alignedApk

if (-not (Test-Path $ks)) {
    $ErrorActionPreference = 'Continue'
    & keytool -genkey -keystore $ks -storepass android -alias androiddebugkey -keypass android -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=DuyWiFi5GFull,O=Doanduy09,C=VN" 2>$null
    $ErrorActionPreference = 'Stop'
    if (-not (Test-Path $ks)) { throw "Failed to generate debug.keystore" }
}
& "$bt\apksigner.bat" sign --ks $ks --ks-pass pass:android --key-pass pass:android --out $outApk $alignedApk
Remove-Item "$outApk.idsig" -Force -ErrorAction SilentlyContinue

# 2. Enforce LF line endings on all shell / module text scripts
$lfFiles = @(
    'module.prop',
    'sepolicy.rule',
    'config.conf',
    'customize.sh',
    'post-fs-data.sh',
    'service.sh',
    'META-INF\com\google\android\update-binary',
    'META-INF\com\google\android\updater-script'
)
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
foreach ($rel in $lfFiles) {
    $fp = Join-Path $root $rel
    if (Test-Path $fp) {
        $txt = [IO.File]::ReadAllText($fp) -replace "`r`n", "`n"
        [IO.File]::WriteAllText($fp, $txt, $utf8NoBom)
    }
}

# 3. Package KernelSU/Magisk flashable zip (forward-slash entries!)
$outZip = Join-Path $distDir 'duywifi5gfull.zip'
Remove-Item $outZip -Force -ErrorAction SilentlyContinue
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$fs = [IO.File]::Open($outZip, [IO.FileMode]::Create)
$zip = New-Object System.IO.Compression.ZipArchive($fs, [IO.Compression.ZipArchiveMode]::Create)
try {
    $includeItems = @('module.prop','sepolicy.rule','config.conf','customize.sh','post-fs-data.sh','service.sh','META-INF','common','devices')
    foreach ($item in $includeItems) {
        $full = Join-Path $root $item
        if (-not (Test-Path $full)) { continue }
        $files = if ((Get-Item $full) -is [IO.DirectoryInfo]) { Get-ChildItem $full -Recurse -File } else { @(Get-Item $full) }
        foreach ($f in $files) {
            $rel = $f.FullName.Substring($root.Length + 1).Replace('\', '/')
            $entry = $zip.CreateEntry($rel, [IO.Compression.CompressionLevel]::Optimal)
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

Write-Host "Built: $outApk ($((Get-Item $outApk).Length) bytes)"
Write-Host "Built: $outZip ($((Get-Item $outZip).Length) bytes)"

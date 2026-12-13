$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$dist = Join-Path $root 'dist'
New-Item -ItemType Directory -Force -Path $dist | Out-Null
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
# This profile uses stock Samsung services. Do not bundle older binary overrides.
$members = @(
    'module.prop', 'customize.sh', 'post-fs-data.sh', 'service.sh', 'monitor.sh', 'action.sh',
    'META-INF/com/google/android/update-binary', 'META-INF/com/google/android/updater-script'
)
$out = Join-Path $dist 'duywifi5gfull.zip'
$tmp = Join-Path $dist ([IO.Path]::GetRandomFileName())
$archive = [IO.Compression.ZipFile]::Open($tmp, [IO.Compression.ZipArchiveMode]::Create)
try {
    foreach ($rel in $members) {
        $source = Join-Path $root $rel
        $bytes = [IO.File]::ReadAllBytes($source)
        if (!$bytes.Length -or $bytes -contains 13 -or $bytes[0] -eq 239) {
            throw "Expected nonempty UTF-8 without BOM, LF only: $rel"
        }
        $entry = $archive.CreateEntry($rel)
        $entry.LastWriteTime = [DateTimeOffset]::new(2026,1,1,0,0,0,[TimeSpan]::Zero)
        $stream = $entry.Open()
        try {
            $stream.Write($bytes, 0, $bytes.Length)
        } finally {
            $stream.Dispose()
        }
    }
} finally {
    $archive.Dispose()
}
Move-Item -LiteralPath $tmp -Destination $out -Force
Get-FileHash -LiteralPath $out -Algorithm SHA256

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$axonRoot = Join-Path $PSScriptRoot '../../axon'
$output = Join-Path $PSScriptRoot '.dart_tool/axon-android'

Push-Location $axonRoot
try {
    $metadata = cargo metadata --format-version 1 --locked --filter-platform aarch64-linux-android |
        ConvertFrom-Json
    $btleplug = $metadata.packages | Where-Object name -eq 'btleplug'
    $java = Join-Path (Split-Path $btleplug.manifest_path) 'src/droidplug/java/src/main/java'

    cargo ndk -t arm64-v8a -t x86_64 --platform 24 -o "$output/jniLibs" build --release --locked -p axon-ffi
    New-Item -ItemType Directory -Force "$output/java", "$output/assets/licenses/btleplug" | Out-Null
    Copy-Item "$java/*" "$output/java" -Recurse -Force
    Copy-Item (Join-Path (Split-Path $btleplug.manifest_path) 'LICENSE*') "$output/assets/licenses/btleplug" -Force
} finally {
    Pop-Location
}

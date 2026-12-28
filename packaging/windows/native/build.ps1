# Run from an x64 or ARM64 Visual Studio Developer PowerShell with the
# corresponding MSVC Rust target installed. No .NET SDK or NuGet CLI needed.
param([switch] $Smoke)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path "$PSScriptRoot/../../..").Path
$arch = $env:VSCMD_ARG_TGT_ARCH
$target = switch ($arch) {
    'x64'   { 'x86_64-pc-windows-msvc' }
    'arm64' { 'aarch64-pc-windows-msvc' }
    default { throw 'Run in an x64 or ARM64 Visual Studio Developer PowerShell.' }
}
$work = "$root/.build/native-windows"
$out = "$root/dist/native-windows"
$core = "$root/packaging/native"
New-Item -ItemType Directory -Force -Path $work | Out-Null

# Same WebView2 SDK as the WinForms host. Only its native loader ships.
$version = '1.0.4370.26'
$loaders = @{
    x64   = '37996d81f0f3a13e93549f74f722fce25d70b00e93e4a470c34b75d7231bfd1d'
    arm64 = '048df2f5366a771b8b358be6d0180b7f663f0c5fcc5ab61b5c78888e97408d13'
}
$zip = "$work/webview2-$version.zip"
$sdk = "$work/webview2-$version"
if (!(Test-Path -LiteralPath $zip)) {
    Invoke-WebRequest -UseBasicParsing -Uri "https://api.nuget.org/v3-flatcontainer/microsoft.web.webview2/$version/microsoft.web.webview2.$version.nupkg" -OutFile $zip
}
Expand-Archive -Force -LiteralPath $zip -DestinationPath $sdk
$native = "$sdk/build/native"
$loader = "$sdk/runtimes/win-$arch/native/WebView2Loader.dll"
if ((Get-FileHash -Algorithm SHA256 -LiteralPath $loader).Hash -ne $loaders[$arch]) {
    throw "Unexpected WebView2 loader checksum. Check the SDK download at $zip."
}

cargo build --manifest-path "$core/Cargo.toml" --locked --release --target $target --target-dir "$work/target"
if ($LASTEXITCODE) { throw 'Rust core build failed.' }
$rust = "$work/target/$target/release"
python "$core/stage.py" $out
if ($LASTEXITCODE) { throw 'Could not stage the editor.' }

Push-Location $PSScriptRoot
try {
    rc.exe /nologo "/fo$work/inkrail.res" inkrail.rc
    if ($LASTEXITCODE) { throw 'Resource build failed.' }
    $compile = @(
        '/nologo', '/std:c++17', '/utf-8', '/O2', '/W4', '/MT', '/EHsc', '/DUNICODE', '/D_UNICODE',
        "/I$native/include", "/Fo$work/inkrail.obj", "/Fe$out/Inkrail.exe", 'inkrail.cpp', "$work/inkrail.res",
        "$rust/inkrail_core.dll.lib", "$native/$arch/WebView2Loader.dll.lib",
        'user32.lib', 'ole32.lib', 'shell32.lib', 'uuid.lib', '/link', '/SUBSYSTEM:WINDOWS'
    )
    cl.exe @compile
    if ($LASTEXITCODE) { throw 'Win32 host build failed.' }
} finally {
    Pop-Location
}
Copy-Item "$rust/inkrail_core.dll", $loader -Destination $out
New-Item -ItemType Directory -Force -Path "$out/notices/WebView2" | Out-Null
Copy-Item "$sdk/LICENSE.txt", "$sdk/NOTICE.txt" -Destination "$out/notices/WebView2"

if ($Smoke) {
    # Always use a new directory. Never copy or modify the live preview profile.
    $test = Join-Path $work ("smoke-" + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $test | Out-Null
    try {
        Copy-Item "$out/Inkrail.exe", "$out/inkrail_core.dll", "$out/WebView2Loader.dll", "$out/ui" -Destination $test -Recurse
        Set-Content -LiteralPath "$test/windows-native-smoke.md" -Value 'Imported on Windows.' -Encoding UTF8
        $app = Start-Process "$test/Inkrail.exe" -ArgumentList '--smoke' -PassThru
        if (!$app.WaitForExit(90000)) {
            $app.Kill()
            $app.WaitForExit()
            throw 'The preview did not confirm a final save within 90 seconds.'
        }
        if ($app.ExitCode -ne 0) { throw "The preview exited with code $($app.ExitCode)." }
        $preview = "$test/preview-profile"
        foreach ($ext in 'txt', 'md', 'rtf') {
            $text = Get-Content -Raw -LiteralPath "$preview/export.$ext" -Encoding UTF8
            if ($text -notlike '*Imported on Windows.*') { throw "Missing imported text in $ext." }
        }
        foreach ($file in 'export.pdf', 'export-text.pdf') {
            $bytes = [IO.File]::ReadAllBytes("$preview/$file")
            if ([Text.Encoding]::ASCII.GetString($bytes, 0, 5) -ne '%PDF-') { throw "Invalid $file." }
        }
        $settings = Get-Content -Raw -LiteralPath "$preview/preferences.json" -Encoding UTF8 | ConvertFrom-Json
        $id = [guid]::Parse($settings.selectedID)
        $letter = Get-Content -Raw -LiteralPath "$preview/Library/Letters/$id.json" -Encoding UTF8 | ConvertFrom-Json
        if ($letter.text -notlike '*native close smoke*' -or $letter.id -ne $settings.selectedID) {
            throw 'The final save did not preserve the text typed into the editor.'
        }
        Write-Host 'Native WebView2 boot, imports, exports, typing and save-on-close checks passed.'
    } finally {
        # The WebView2 subprocess can briefly hold its browser cache open.
        Remove-Item -Recurse -Force -LiteralPath $test -ErrorAction SilentlyContinue
    }
}
Write-Host "Run $out/Inkrail.exe to use the isolated preview at $out/preview-profile."

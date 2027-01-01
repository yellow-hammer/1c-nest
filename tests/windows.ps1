# Wrapper test, no Docker daemon or credentials required.
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$stub = Join-Path $root ('test-win-' + [guid]::NewGuid().ToString('N'))
$previousPath = $env:PATH
$previousChanged = $env:CHANGED
New-Item -ItemType Directory -Path $stub | Out-Null
try {
    $docker = Join-Path $stub 'docker'
    [IO.File]::WriteAllText($docker, "#!/bin/sh`nexit 0`n", [Text.Encoding]::ASCII)
    $env:PATH = "$stub;$env:PATH"
    $env:CHANGED = 'server'
    $output = & (Join-Path $root 'build.cmd') platform 8.3.27.2490 -Distribution "$stub" -Prefix test
    if ($LASTEXITCODE -ne 0 -or $output -notcontains 'test/web:8.3.27.2490') { throw 'CMD wrapper failed' }
    $output = & (Join-Path $root 'scripts\build.ps1') server32 8.3.27.2490 -Distribution "$stub" -Prefix test
    if ($LASTEXITCODE -ne 0 -or $output -notcontains 'test/server32:8.3.27.2490') { throw 'PowerShell wrapper failed' }
    Write-Output 'CMD and PowerShell OK'
} finally {
    $env:PATH = $previousPath
    $env:CHANGED = $previousChanged
    Remove-Item -LiteralPath $docker
    Remove-Item -LiteralPath $stub
}

# Run the same BuildKit graph as Linux with Git for Windows and Docker Desktop.
[CmdletBinding()]
param(
    [Parameter(Mandatory, Position=0)]
    [ValidateSet('tools','platform','server32','edt','executor','elementscript')]
    [string] $Target,
    [Parameter(Position=1)]
    [string] $Version,
    [string] $Distribution = $env:DISTR,
    [string] $Prefix = $env:IMAGE_PREFIX,
    [string] $Languages = $env:ONEC_LANGUAGES,
    [string] $ExtraPackages = $env:TEST_UTILS_EXTRA_PACKAGES
)

$ErrorActionPreference = 'Stop'
if ($Target -in 'platform','server32','edt' -and !$Version) { throw 'Specify a full version.' }
if ($Target -eq 'tools' -and $Version) { throw 'tools takes no version.' }
if ($Version -and $Version -notmatch '^[0-9]+(\.[0-9]+){1,3}$') { throw 'Invalid version.' }
$git = (Get-Command git.exe -CommandType Application | Select-Object -First 1).Source
$bash = Join-Path (Split-Path (Split-Path $git)) 'bin\bash.exe'
if (!(Test-Path -LiteralPath $bash)) { throw 'Git for Windows with Bash is required.' }
$settings = @{MSYS_NO_PATHCONV='1'; MSYS2_ARG_CONV_EXCL='*'; IMAGE_PREFIX=$Prefix; ONEC_LANGUAGES=$Languages; TEST_UTILS_EXTRA_PACKAGES=$ExtraPackages}
if ($Distribution) {
    $directory = (Resolve-Path -LiteralPath $Distribution).Path.Replace('\','/')
    if ($Target -in 'executor','elementscript') { $settings.EXECUTOR_DISTR = $directory }
    else { $settings.DISTR = $directory }
}
$previous = @{}
Push-Location (Split-Path $PSScriptRoot)
try {
    foreach ($key in $settings.Keys) {
        $previous[$key] = [Environment]::GetEnvironmentVariable($key)
        [Environment]::SetEnvironmentVariable($key, $settings[$key])
    }
    $arguments = @('scripts/build.sh', $Target.ToLowerInvariant())
    if ($Version) { $arguments += $Version }
    & $bash @arguments
    $code = $LASTEXITCODE
} finally {
    foreach ($key in $previous.Keys) {
        [Environment]::SetEnvironmentVariable($key, $previous[$key])
    }
    Pop-Location
}
exit $code

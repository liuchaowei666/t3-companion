# Windows PowerShell 5.1 / PowerShell 7. Never pass credential values.
[CmdletBinding()]
param(
    [Alias('jwt-file','-jwt-file')]
    [string]$JwtFile = $env:HUAWEI_JWT_FILE,
    [string]$StateFile = (Join-Path $HOME '.t3\relay-send.json'),
    [string]$Python = 'python.exe',
    [Alias('-category')]
    [string]$Category,
    [Alias('test-push','-test-push')]
    [switch]$TestPush,
    [Alias('-send')]
    [switch]$Send,
    [Alias('-check')]
    [switch]$Check,
    [Alias('-status')]
    [switch]$Status
)
$ErrorActionPreference = 'Stop'
$relay = Join-Path $PSScriptRoot 'relay.py'
if ([string]::IsNullOrWhiteSpace($Python) -or
    -not (Get-Command -Name $Python -CommandType Application -ErrorAction SilentlyContinue)) {
    throw 'Python not found. Install Python 3.8+ and add it to PATH, or specify -Python with the full path to python.exe.'
}
if (-not $TestPush -and [string]::IsNullOrWhiteSpace($StateFile)) {
    throw 'Specify -StateFile with a dedicated checkpoint path for this relay.'
}
$arguments = @('-u', $relay)
if ($Check -or $Status) {
    if (($Check -and $Status) -or $TestPush -or $Send) {
        throw 'Choose one read-only mode (-Check or -Status) without -Send or -TestPush.'
    }
    if ($Status) { $arguments += '--status' } else { $arguments += '--check' }
    $arguments += @('--state-file', $StateFile)
    if (-not [string]::IsNullOrWhiteSpace($JwtFile)) {
        $arguments += @('--jwt-file', $JwtFile)
    }
    & $Python @arguments
    exit $LASTEXITCODE
}
if ($PSBoundParameters.ContainsKey('Category')) {
    if ($Category -notmatch '^[a-zA-Z0-9_]+$') { throw 'Invalid Push Kit category.' }
    $arguments += @('--category', $Category)
}
if ($TestPush) {
    $arguments += '--test-push'
    if (-not $Send) {
        & $Python @arguments
        exit $LASTEXITCODE
    }
}
if ($env:HUAWEI_PROJECT_ID -notmatch '^[0-9]+$' -or
    [string]::IsNullOrWhiteSpace($env:HUAWEI_DEVICE_TOKEN)) {
    throw 'Set HUAWEI_PROJECT_ID and HUAWEI_DEVICE_TOKEN for the task account.'
}
$arguments += '--send'
if (-not $TestPush) {
    $arguments += @('--state-file', $StateFile)
}
if (-not [string]::IsNullOrWhiteSpace($JwtFile)) {
    if (-not (Test-Path -LiteralPath $JwtFile -PathType Leaf)) {
        throw 'The JWT file is unavailable. Check path and permissions.'
    }
    $arguments += @('--jwt-file', $JwtFile)
} elseif ([string]::IsNullOrWhiteSpace($env:HUAWEI_JWT)) {
    throw 'Set -JwtFile, HUAWEI_JWT_FILE or HUAWEI_JWT. HarmonyOS Push Kit v3 requires JWT and does not accept OAuth credentials.'
}
if (-not $TestPush) {
    Write-Output 'Starting T3 notification relay with a persistent checkpoint.'
}
& $Python @arguments
exit $LASTEXITCODE

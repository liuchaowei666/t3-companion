[CmdletBinding()]
param(
    [switch] $Build,
    [switch] $Sign,
    [switch] $Install,
    [string] $Target
)

$ErrorActionPreference = 'Stop'
if (-not ($Build -or $Sign -or $Install)) { throw 'Select -Build, -Sign and/or -Install.' }
if ($Target -and -not $Install) { throw '-Target requires -Install.' }
if ($Build -and $Install -and -not $Sign) { throw 'Add -Sign to install a fresh build.' }

$root = Split-Path -Parent $PSScriptRoot
$outputDir = Join-Path $root 'entry/build/default/outputs/default'
$unsigned = Join-Path $outputDir 'entry-default-unsigned.hap'
$signed = Join-Path $outputDir 'entry-default-signed.hap'
$sdk = $env:DEVECO_SDK_HOME
if (-not $sdk) { $sdk = $env:HOS_SDK_HOME }

function Invoke-HapBuild {
    $previous = $env:JAVA_HOME
    try {
        if ($sdk -and (Test-Path -LiteralPath "$sdk/../tool/jre/bin/java.exe")) {
            $env:JAVA_HOME = (Resolve-Path -LiteralPath "$sdk/../tool/jre").Path
        }
        foreach ($task in 'clean', 'assembleHap') {
            & hvigorw $task --no-daemon
            if ($LASTEXITCODE -ne 0) { throw "Hvigor $task failed ($LASTEXITCODE)." }
        }
        if (-not (Test-Path -LiteralPath $unsigned -PathType Leaf)) { throw 'Missing unsigned HAP.' }
    } finally {
        $env:JAVA_HOME = $previous
    }
}

function Invoke-HapSigning {
    if (-not $sdk) { throw 'Set DEVECO_SDK_HOME to the HarmonyOS SDK directory.' }
    $jar = Join-Path $sdk 'default/openharmony/toolchains/lib/hap-sign-tool.jar'
    foreach ($file in $unsigned, $jar, 'signing/keystore.pwd', 'signing/t3debug.p12',
        'signing/t3-debug.cer', 'signing/t3-debug-profile.p7b') {
        if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { throw "Missing file $file" }
    }
    $java = (Get-Command java -CommandType Application | Select-Object -First 1).Source
    $candidate = Join-Path $outputDir ("signed-" + [guid]::NewGuid() + ".hap")
    try {
        & $java -cp $jar "$PSScriptRoot/SignHap.java" $unsigned $candidate *> $null
        if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $candidate)) {
            throw "Signing failed ($LASTEXITCODE). Check the JDK and local debug signing materials."
        }
        & $java -jar $jar verify-app -inFile $candidate -outCertChain "$outputDir/verified.cer" -outProfile "$outputDir/verified.p7b" *> $null
        if ($LASTEXITCODE -ne 0) { throw 'HAP signature verification failed.' }
        Move-Item -LiteralPath $candidate -Destination $signed -Force
        Write-Host "Signed and verified $signed"
    } finally {
        if (Test-Path -LiteralPath $candidate) { Remove-Item -LiteralPath $candidate -Force }
    }
}

function Install-DebugHap {
    if (-not (Test-Path -LiteralPath $signed -PathType Leaf)) { throw 'Run -Sign first.' }
    $targets = @(& hdc list targets | ForEach-Object { $_.Trim() })
    if ($LASTEXITCODE -ne 0) { throw 'HDC discovery failed.' }
    $device = if ($Target) { $Target } else { '192.168.0.100:32811' }
    if ($device -notmatch '^[a-zA-Z0-9][a-zA-Z0-9.:_-]*$' -or $targets -cnotcontains $device) {
        throw 'Target not connected. Check hdc list targets and specify -Target.'
    }
    $result = & hdc -t $device install -r $signed
    if ($LASTEXITCODE -ne 0 -or ($result -join ' ') -notmatch 'install (bundle )?success') {
        throw "HDC installation failed on $device. Check the device and signature."
    }
    # HDC can report success before the OS finishes terminating the old
    # package's scene. On the emulator that cleanup also killed an immediate launch.
    Start-Sleep -Seconds 3
    Write-Host "Installed $signed on $device"
}

Push-Location -LiteralPath $root
try {
    if ($Build) { Invoke-HapBuild }
    if ($Sign) { Invoke-HapSigning }
    if ($Install) { Install-DebugHap }
} finally {
    Pop-Location
}

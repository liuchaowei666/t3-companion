# Windows PowerShell 5.1 / PowerShell 7. The launcher reads credentials at logon.
[CmdletBinding(SupportsShouldProcess)]
param(
    [switch] $Unregister
)

$ErrorActionPreference = 'Stop'
$identity = [System.Security.Principal.WindowsIdentity]::GetCurrent()
$taskName = 'T3 Companion Relay - ' + $identity.User.Value
$taskPath = '\'

if ($Unregister) {
    if ($PSCmdlet.ShouldProcess($taskName, 'Unregister scheduled task')) {
        Unregister-ScheduledTask -TaskPath $taskPath -TaskName $taskName -Confirm:$false
    }
    return
}

$root = Split-Path -Parent $PSScriptRoot
$launcher = Join-Path $root 'start-relay.ps1'
$shell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
foreach ($file in $shell, $launcher, (Join-Path $root 'relay.py')) {
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { throw "Missing file $file" }
}
$python = (Get-Command python.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1).Source
if (-not $python) {
    throw 'Python not found. Install Python 3.8+, add python.exe to PATH and reopen PowerShell before registering the task.'
}
$arguments = '-NoProfile -NonInteractive -WindowStyle Hidden -File "{0}" -Python "{1}"' -f $launcher, $python
$action = New-ScheduledTaskAction -Execute $shell -Argument $arguments -WorkingDirectory $root
$trigger = New-ScheduledTaskTrigger -AtLogOn -User $identity.Name
$principal = New-ScheduledTaskPrincipal -UserId $identity.Name -LogonType Interactive -RunLevel Limited
$settings = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -ExecutionTimeLimit ([TimeSpan]::Zero) `
    -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries

if ($PSCmdlet.ShouldProcess($taskName, 'Register or update current-user logon task')) {
    Register-ScheduledTask -TaskPath $taskPath -TaskName $taskName -Action $action -Trigger $trigger `
        -Principal $principal -Settings $settings -Description 'Run the T3 Companion notification relay at logon.' `
        -Force | Out-Null
}

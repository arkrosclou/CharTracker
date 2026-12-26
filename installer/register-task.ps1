# Starts CharTracker at logon of the current user, no administrator rights needed.
param([Parameter(Mandatory)][string]$Exe)

$run = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
try {
    $user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    $action = New-ScheduledTaskAction -Execute $Exe -WorkingDirectory (Split-Path $Exe)
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User $user
    $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
    # the default time limit would kill the app after 3 days
    $settings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::Zero) `
        -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -MultipleInstances IgnoreNew `
        -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1)
    Register-ScheduledTask -TaskName 'CharTracker' -Action $action -Trigger $trigger `
        -Principal $principal -Settings $settings -Force -ErrorAction Stop | Out-Null
    Remove-ItemProperty $run -Name CharTracker -ErrorAction SilentlyContinue
    Start-ScheduledTask -TaskName 'CharTracker'
} catch {
    # some systems forbid creating tasks: use the registry autostart instead
    Set-ItemProperty $run -Name CharTracker -Value "`"$Exe`""
    Start-Process $Exe
}

#Requires -RunAsAdministrator
<#
  WifiWatchdog.ps1 - checks Wi-Fi every 2 seconds and repairs it.
    .\WifiWatchdog.ps1              run in this window (for testing)
    .\WifiWatchdog.ps1 -Install     run hidden at every logon
    .\WifiWatchdog.ps1 -Uninstall   remove it
  Use Windows PowerShell 5.1 (powershell.exe), not pwsh 7.
#>
param([switch]$Install, [switch]$Uninstall)

$TaskName  = 'WifiWatchdog'
$Dir       = Join-Path $env:ProgramFiles 'WifiWatchdog'
$LogFile   = Join-Path $Dir 'watchdog.log'
$StateFile = Join-Path $Dir 'state.json'

if ($Uninstall) {
    Stop-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
    Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
    Write-Host 'Removed.'; return
}

New-Item -ItemType Directory -Path $Dir -Force | Out-Null

if ($Install) {
    $target = Join-Path $Dir 'WifiWatchdog.ps1'
    if ($PSCommandPath -ne $target) { Copy-Item $PSCommandPath $target -Force }
    $user      = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    $action    = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$target`""
    $trigger   = New-ScheduledTaskTrigger -AtLogOn -User $user
    $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Highest
    $settings  = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
                 -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1)
    Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
    Start-ScheduledTask -TaskName $TaskName
    Write-Host "Installed and running. Log: $LogFile"; return
}

# Only one copy at a time
$mutex = New-Object Threading.Mutex($false, 'Global\WifiWatchdog')
if (-not $mutex.WaitOne(0)) { Write-Host 'Already running.'; return }

function Log($msg) {
    $line = '{0:yyyy-MM-dd HH:mm:ss}  {1}' -f (Get-Date), $msg
    Write-Host $line
    if ((Test-Path $LogFile) -and (Get-Item $LogFile).Length -gt 1MB) { Move-Item $LogFile "$LogFile.old" -Force }
    Add-Content $LogFile $line
}

# Remember adapter ID and last network across reboots
$state = @{ DeviceId = $null; Profile = $null }
if (Test-Path $StateFile) {
    try {
        $s = Get-Content $StateFile -Raw | ConvertFrom-Json
        $state.DeviceId = $s.DeviceId; $state.Profile = $s.Profile
    } catch {}
}
function Save-State { $state | ConvertTo-Json | Set-Content $StateFile }

function Get-WifiAdapter {
    Get-NetAdapter -Physical -ErrorAction SilentlyContinue |
        Where-Object { $_.PhysicalMediaType -match '802\.11' } | Select-Object -First 1
}

# Software radio switch (the Wi-Fi toggle in quick settings)
function Enable-WifiRadio {
    try {
        Add-Type -AssemblyName System.Runtime.WindowsRuntime
        [void][Windows.Devices.Radios.Radio, Windows.System.Devices, ContentType = WindowsRuntime]
        $asTask = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
            $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and
            $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' } | Select-Object -First 1
        function Await($op, $type) {
            $t = $asTask.MakeGenericMethod($type).Invoke($null, @($op))
            [void]$t.Wait(5000); $t.Result
        }
        [void](Await ([Windows.Devices.Radios.Radio]::RequestAccessAsync()) ([Windows.Devices.Radios.RadioAccessStatus]))
        $radios = Await ([Windows.Devices.Radios.Radio]::GetRadiosAsync()) ([System.Collections.Generic.IReadOnlyList[Windows.Devices.Radios.Radio]])
        foreach ($r in $radios) {
            if ($r.Kind -eq 'WiFi' -and $r.State -ne 'On') {
                Log 'Wi-Fi radio is off, turning on'
                [void](Await ($r.SetStateAsync('On')) ([Windows.Devices.Radios.RadioAccessStatus]))
            }
        }
    } catch { Log "Radio check failed: $($_.Exception.Message)" }
}

# Hardware level repair: enable, restart, or re-detect the device
function Repair-Device([switch]$Hard) {
    $dev = $null
    if ($state.DeviceId) { $dev = Get-PnpDevice -InstanceId $state.DeviceId -ErrorAction SilentlyContinue }

    if (-not $dev -or -not $dev.Present) {
        Log 'Adapter missing, rescanning hardware'
        pnputil /scan-devices | Out-Null
        return
    }
    if ($dev.Problem -eq 'CM_PROB_DISABLED') {
        Log 'Device disabled, enabling'
        Enable-PnpDevice -InstanceId $dev.InstanceId -Confirm:$false
    }
    elseif ($Hard) {
        Log 'Reinstalling device (remove + rescan, driver files are kept)'
        pnputil /remove-device "$($dev.InstanceId)" | Out-Null
        Start-Sleep 3
        pnputil /scan-devices | Out-Null
    }
    else {
        Log 'Restarting device'
        Disable-PnpDevice -InstanceId $dev.InstanceId -Confirm:$false -ErrorAction SilentlyContinue
        Start-Sleep 3
        Enable-PnpDevice -InstanceId $dev.InstanceId -Confirm:$false
    }
}

Log 'Watchdog started'
$fails = 0       # repair attempts since last good state
$downCount = 0   # consecutive bad checks

while ($true) {
    $wait = 2
    try {
        if ((Get-Service WlanSvc).Status -ne 'Running') {
            Log 'WLAN service stopped, starting'
            Set-Service WlanSvc -StartupType Automatic
            Start-Service WlanSvc
        }

        $nic = Get-WifiAdapter

        if ($nic -and $nic.Status -eq 'Up') {
            if ($fails -gt 0) { Log 'Wi-Fi is back' }
            $fails = 0; $downCount = 0
            $net = (Get-NetConnectionProfile -InterfaceIndex $nic.ifIndex -ErrorAction SilentlyContinue).Name
            if ($nic.PnPDeviceID -ne $state.DeviceId -or ($net -and $net -ne $state.Profile)) {
                $state.DeviceId = $nic.PnPDeviceID
                if ($net) { $state.Profile = $net }
                Save-State
            }
        }
        else {
            $downCount++
            if ($nic -and -not $state.DeviceId) { $state.DeviceId = $nic.PnPDeviceID; Save-State }

            # 2 bad checks in a row, so a short blip is ignored
            if ($downCount -ge 2) {
                $fails++
                Log "Down (status: $(if ($nic) { $nic.Status } else { 'no adapter' })), attempt $fails"

                if ($nic -and $nic.Status -eq 'Disabled') {
                    Enable-NetAdapter -Name $nic.Name -Confirm:$false
                }
                elseif (-not $nic -or $nic.Status -eq 'Not Present') {
                    Repair-Device -Hard:($fails % 6 -eq 0)
                }
                else {
                    Enable-WifiRadio
                    if ($state.Profile) {
                        $out = netsh wlan connect name="$($state.Profile)" interface="$($nic.Name)" 2>&1
                        Log "Connect: $out"
                    }
                    if ($fails % 4 -eq 0) { Repair-Device }
                }

                # Give the driver time; back off if it keeps failing (e.g. router is off)
                $wait = [Math]::Min(5 * $fails, 60)
                $downCount = 1
            }
        }
    }
    catch { Log "Error: $($_.Exception.Message)"; $wait = 10 }

    Start-Sleep -Seconds $wait
}

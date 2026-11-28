# SPDX-License-Identifier: MIT
# Wyndis - Hardening Engine v5.0 (Test / Action / Rollback)

$Script:WyndisHardeningResults = [System.Collections.Generic.List[object]]::new()

function Invoke-WyndisHardening {
    param(
        [switch]$AutoConfirm,
        [switch]$DryRun,
        [string[]]$OnlyCategories
    )

    if (-not (Test-WyndisAdmin)) {
        Write-WyndisWarning 'El Hardening Engine requiere privilegios de Administrador.' 'HRD-000'
        Write-WyndisSuggest 'Ejecuta Wyndis como Administrador y vuelve a intentarlo.'
        return
    }

    $fixes = @(
        @{
            Category = 'Firewall'; Name = 'Habilitar firewall en todos los perfiles'; Risk = 'Low'
            Test = { $p = Get-NetFirewallProfile; ($p | Where-Object { -not $_.Enabled }).Count -eq 0 }
            Action = { Get-NetFirewallProfile | Set-NetFirewallProfile -Enabled True }
            Rollback = { Get-NetFirewallProfile | Set-NetFirewallProfile -Enabled False }
        },
        @{
            Category = 'Firewall'; Name = 'Entrada predeterminada = Block (Domain)'; Risk = 'Medium'
            Test = { (Get-NetFirewallProfile -Profile Domain).DefaultInboundAction -eq 'Block' }
            Action = { Set-NetFirewallProfile -Profile Domain -DefaultInboundAction Block }
            Rollback = { Set-NetFirewallProfile -Profile Domain -DefaultInboundAction Allow }
        },
        @{
            Category = 'Defender'; Name = 'Protección en tiempo real activada'; Risk = 'Low'
            Test = { (Get-MpPreference).DisableRealtimeMonitoring -ne $true }
            Action = { Set-MpPreference -DisableRealtimeMonitoring $false }
            Rollback = { Set-MpPreference -DisableRealtimeMonitoring $true }
        },
        @{
            Category = 'Defender'; Name = 'Protección PUA activada'; Risk = 'Low'
            Test = { (Get-MpPreference).PUAProtection -eq 1 }
            Action = { Set-MpPreference -PUAProtection Enabled }
            Rollback = { Set-MpPreference -PUAProtection Disabled }
        },
        @{
            Category = 'Defender'; Name = 'Protección en la nube activada'; Risk = 'Low'
            Test = { (Get-MpPreference).MAPSReporting -ne 0 }
            Action = { Set-MpPreference -MAPSReporting Advanced }
            Rollback = { Set-MpPreference -MAPSReporting Disabled }
        },
        @{
            Category = 'UAC'; Name = 'EnableLUA = 1'; Risk = 'Medium'
            Test = { (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System').EnableLUA -eq 1 }
            Action = { Set-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -Name EnableLUA -Value 1 -Type DWord }
            Rollback = { Set-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -Name EnableLUA -Value 0 -Type DWord }
        },
        @{
            Category = 'UAC'; Name = 'ConsentPromptBehaviorAdmin = 5 (consentimiento en escritorio seguro)'; Risk = 'Low'
            Test = { (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System').ConsentPromptBehaviorAdmin -eq 5 }
            Action = { Set-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -Name ConsentPromptBehaviorAdmin -Value 5 -Type DWord }
            Rollback = { Set-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -Name ConsentPromptBehaviorAdmin -Value 0 -Type DWord }
        },
        @{
            Category = 'RDP'; Name = 'Escritorio remoto deshabilitado'; Risk = 'Medium'
            Test = { (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server').fDenyTSConnections -eq 1 }
            Action = { Set-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server' -Name fDenyTSConnections -Value 1 -Type DWord }
            Rollback = { Set-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server' -Name fDenyTSConnections -Value 0 -Type DWord }
        },
        @{
            Category = 'RDP'; Name = 'NLA obligatorio para RDP'; Risk = 'Low'
            Test = { (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp').UserAuthentication -eq 1 }
            Action = { Set-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp' -Name UserAuthentication -Value 1 -Type DWord }
            Rollback = { Set-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp' -Name UserAuthentication -Value 0 -Type DWord }
        },
        @{
            Category = 'Services'; Name = 'Servicio RemoteRegistry deshabilitado'; Risk = 'Low'
            Test = { (Get-Service RemoteRegistry -ErrorAction SilentlyContinue).StartType -eq 'Disabled' }
            Action = { Set-Service RemoteRegistry -StartupType Disabled; Stop-Service RemoteRegistry -Force -ErrorAction SilentlyContinue }
            Rollback = { Set-Service RemoteRegistry -StartupType Manual }
        },
        @{
            Category = 'Services'; Name = 'Servicio Spooler deshabilitado (PrintNightmare)'; Risk = 'Medium'
            Test = { (Get-Service Spooler -ErrorAction SilentlyContinue).StartType -eq 'Disabled' }
            Action = { Stop-Service Spooler -Force -ErrorAction SilentlyContinue; Set-Service Spooler -StartupType Disabled }
            Rollback = { Set-Service Spooler -StartupType Automatic; Start-Service Spooler -ErrorAction SilentlyContinue }
        },
        @{
            Category = 'Network'; Name = 'SMBv1 deshabilitado'; Risk = 'Medium'
            Test = { (Get-SmbServerConfiguration).EnableSMB1Protocol -eq $false }
            Action = { Set-SmbServerConfiguration -EnableSMB1Protocol $false -Force }
            Rollback = { Set-SmbServerConfiguration -EnableSMB1Protocol $true -Force }
        },
        @{
            Category = 'Network'; Name = 'LLMNR deshabilitado'; Risk = 'Low'
            Test = { (Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient' -ErrorAction SilentlyContinue).EnableMulticast -eq 0 }
            Action = { New-Item 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient' -Force | Out-Null; Set-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient' -Name EnableMulticast -Value 0 -Type DWord }
            Rollback = { Remove-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient' -Name EnableMulticast -ErrorAction SilentlyContinue }
        },
        @{
            Category = 'PowerShell'; Name = 'Script Block Logging activado'; Risk = 'Low'
            Test = { (Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\PowerShell\ScriptBlockLogging' -ErrorAction SilentlyContinue).EnableScriptBlockLogging -eq 1 }
            Action = { New-Item 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\PowerShell\ScriptBlockLogging' -Force | Out-Null; Set-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\PowerShell\ScriptBlockLogging' -Name EnableScriptBlockLogging -Value 1 -Type DWord }
            Rollback = { Remove-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\PowerShell\ScriptBlockLogging' -Name EnableScriptBlockLogging -ErrorAction SilentlyContinue }
        },
        @{
            Category = 'Privacy'; Name = 'Telemetría en nivel básico o inferior'; Risk = 'Low'
            Test = { $v = (Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' -ErrorAction SilentlyContinue).AllowTelemetry; ($null -ne $v) -and ($v -le 1) }
            Action = { New-Item 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' -Force | Out-Null; Set-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' -Name AllowTelemetry -Value 1 -Type DWord }
            Rollback = { Remove-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' -Name AllowTelemetry -ErrorAction SilentlyContinue }
        }
    )

    if ($OnlyCategories) {
        $fixes = @($fixes | Where-Object { $OnlyCategories -contains $_.Category })
        if ($fixes.Count -eq 0) {
            Write-WyndisWarning "Ninguna categoría coincide con: $($OnlyCategories -join ', ')" 'HRD-000'
            return
        }
    }

    if ($DryRun) { Write-WyndisInfo 'MODO DRY-RUN: no se aplicará ningún cambio.' }

    $appliedCount = 0
    $skippedCount = 0
    $rolledBackCount = 0

    foreach ($fix in $fixes) {
        $alreadyApplied = $false
        try { $alreadyApplied = & $fix.Test } catch { $alreadyApplied = $false }

        if ($alreadyApplied) {
            Write-WyndisOk "[Ya aplicado] $($fix.Category): $($fix.Name)"
            $Script:WyndisHardeningResults.Add([PSCustomObject]@{ Category = $fix.Category; Fix = $fix.Name; Result = 'AlreadyApplied'; Risk = $fix.Risk })
            continue
        }

        if ($DryRun) {
            Write-WyndisInfo "[DRY-RUN] Aplicaría: $($fix.Category): $($fix.Name) (Riesgo: $($fix.Risk))"
            $Script:WyndisHardeningResults.Add([PSCustomObject]@{ Category = $fix.Category; Fix = $fix.Name; Result = 'DryRun'; Risk = $fix.Risk })
            continue
        }

        if (-not $AutoConfirm) {
            $answer = Read-Host "  ¿Aplicar '$($fix.Name)'? (Riesgo: $($fix.Risk)) [S/n]"
            if ($answer -and $answer -notmatch '^[sS]') {
                $skippedCount++
                $Script:WyndisHardeningResults.Add([PSCustomObject]@{ Category = $fix.Category; Fix = $fix.Name; Result = 'Skipped'; Risk = $fix.Risk })
                continue
            }
        }

        try {
            & $fix.Action
            $verified = $false
            try { $verified = & $fix.Test } catch { }
            if ($verified) {
                $appliedCount++
                Write-WyndisOk "[Aplicado] $($fix.Category): $($fix.Name)"
                $Script:WyndisHardeningResults.Add([PSCustomObject]@{ Category = $fix.Category; Fix = $fix.Name; Result = 'Applied'; Risk = $fix.Risk })
            } else {
                & $fix.Rollback
                $rolledBackCount++
                Write-WyndisCrit "[Rollback] Verificación falló, se revirtió: $($fix.Name)"
                $Script:WyndisHardeningResults.Add([PSCustomObject]@{ Category = $fix.Category; Fix = $fix.Name; Result = 'RolledBack'; Risk = $fix.Risk })
            }
        } catch {
            try { & $fix.Rollback } catch { }
            $rolledBackCount++
            Write-WyndisCrit "[Rollback] Error aplicando: $($fix.Name) - $_"
            $Script:WyndisHardeningResults.Add([PSCustomObject]@{ Category = $fix.Category; Fix = $fix.Name; Result = 'Error'; Risk = $fix.Risk; Error = "$_" })
        }
    }

    Write-Host ''
    Write-WyndisInfo "Hardening: $appliedCount aplicados | $skippedCount omitidos | $rolledBackCount revertidos | Dry-run: $DryRun"

    $logDir = "$env:ProgramData\Wyndis"
    if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
    $logPath = Join-Path $logDir "hardening-log-$(Get-Date -Format 'yyyyMMdd-HHmmss').json"
    $log = @{
        Timestamp = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
        DryRun = [bool]$DryRun
        AutoConfirm = [bool]$AutoConfirm
        Results = $Script:WyndisHardeningResults
    }
    $log | ConvertTo-Json -Depth 5 | Out-File -FilePath $logPath -Encoding UTF8
    Write-WyndisInfo "Log JSON: $logPath"
}

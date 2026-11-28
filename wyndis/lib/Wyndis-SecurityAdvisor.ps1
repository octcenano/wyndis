# SPDX-License-Identifier: MIT
# Wyndis - Security Advisor v4.0 (Simulación de ataque MITRE ATT&CK + Roadmap)

$global:WyndisAttackSimulation = @()
$global:WyndisRoadmap = @()

function Invoke-WyndisSecurityAdvisor {
    param(
        [switch]$SimulateAttack,
        [switch]$GenerateRoadmap,
        [int]$ConfidenceThreshold = 70
    )

    Write-WyndisInfo 'Ejecutando auditoría completa como base del Security Advisor...'
    Invoke-WyndisSystemInfo
    Invoke-WyndisFirewallAudit
    Invoke-WyndisPermissionsAudit
    Invoke-WyndisUpdateAudit
    Invoke-WyndisDefenderAudit
    Invoke-WyndisRdpAudit
    Invoke-WyndisServicesAudit
    Invoke-WyndisStartupAudit
    Invoke-WyndisNetworkAudit
    Invoke-WyndisEncryptionAudit
    Invoke-WyndisCISBaseline
    Invoke-WyndisCredentialsAudit
    Invoke-WyndisWinRMAudit
    Invoke-WyndisPowerShellAudit
    Invoke-WyndisAuditPolicyAudit
    Invoke-WyndisAttackPathAudit
    Invoke-WyndisADCS
    Invoke-WyndisLOLBinsAudit
    Invoke-WyndisKerberosAudit
    Invoke-WyndisPersistenceAudit

    $score = Get-WyndisScore
    $Script:Score = $score
    Show-WyndisScore $score

    if ($SimulateAttack) {
        Write-WyndisSection 'SIMULACIÓN DE ATAQUE (MITRE ATT&CK)'
        $phases = @(
            @{ Phase = 'Initial Access';        Categories = @('Firewall','RDP','Network');   Tech = 'T1190' },
            @{ Phase = 'Persistence';           Categories = @('Persistence','Startup');      Tech = 'T1546' },
            @{ Phase = 'Privilege Escalation';  Categories = @('AttackPath','ADCS');          Tech = 'T1649' },
            @{ Phase = 'Lateral Movement';      Categories = @('WinRM','AttackPath');         Tech = 'T1021' },
            @{ Phase = 'Credential Access';     Categories = @('Credentials','Kerberos');     Tech = 'T1003' },
            @{ Phase = 'Defense Evasion';       Categories = @('LOLBins','Defender','AuditPolicy'); Tech = 'T1218' }
        )

        $global:WyndisAttackSimulation = @()
        foreach ($phase in $phases) {
            $hits = @($Script:Findings | Where-Object { $phase.Categories -contains $_.Category })
            if ($hits.Count -eq 0) {
                Write-WyndisOk "$($phase.Phase): sin rutas de ataque evidentes"
                continue
            }
            $maxRisk = ($hits | ForEach-Object { if ($_.Severity -eq 'Critical') { 5 } else { 2 } } | Measure-Object -Maximum).Maximum
            $likelihood = if ($maxRisk -ge 5) { 'Alta' } else { 'Media' }
            foreach ($h in $hits) {
                $verify = ''
                if ($h.Confidence -lt $ConfidenceThreshold) { $verify = ' [!] VERIFICAR MANUALMENTE' }
                Write-WyndisCrit "$($phase.Phase) [$($phase.Tech)]: $($h.Name) (Likelihood: $likelihood, Conf: $($h.Confidence)%)$verify"
            }
            $global:WyndisAttackSimulation += [PSCustomObject]@{
                Phase      = $phase.Phase
                MITRE      = $phase.Tech
                Techniques = @($hits | ForEach-Object { $_.MITRE }) | Where-Object { $_ }
                Findings   = @($hits | ForEach-Object { $_.Id })
                Likelihood = $likelihood
                Confidence = [int](($hits | Measure-Object -Property Confidence -Average).Average)
            }
        }
    }

    if ($GenerateRoadmap) {
        Write-WyndisSection 'ROADMAP DE REMEDIACIÓN PRIORIZADO'
        $critical = @($Script:Findings | Where-Object { $_.Severity -eq 'Critical' })
        $warning  = @($Script:Findings | Where-Object { $_.Severity -eq 'Warning' })

        $global:WyndisRoadmap = @(
            [PSCustomObject]@{ Phase = '0-30 dias';  Items = $critical.Count; Hours = ($critical | Measure-Object -Property EstimatedHours -Sum).Sum; Reason = 'Riesgo critico inmediato' },
            [PSCustomObject]@{ Phase = '30-90 dias'; Items = $warning.Count;  Hours = ($warning | Measure-Object -Property EstimatedHours -Sum).Sum;  Reason = 'Reduccion de superficie' },
            [PSCustomObject]@{ Phase = '90+ dias';   Items = 0;               Hours = 0; Reason = 'Mejora continua / verificación' }
        )

        Write-WyndisCrit "FASE 0-30 dias: $($critical.Count) hallazgos criticos (~$(($critical | Measure-Object -Property EstimatedHours -Sum).Sum) h estimadas)"
        foreach ($f in ($critical | Select-Object -First 5)) {
            Write-Host "    - $($f.Id): $($f.Name) (MITRE: $($f.MITRE), ~$($f.EstimatedHours) h)"
        }
        Write-WyndisWarn "FASE 30-90 dias: $($warning.Count) advertencias (~$(($warning | Measure-Object -Property EstimatedHours -Sum).Sum) h estimadas)"
        foreach ($f in ($warning | Select-Object -First 5)) {
            Write-Host "    - $($f.Id): $($f.Name) (MITRE: $($f.MITRE), ~$($f.EstimatedHours) h)"
        }
        Write-WyndisInfo 'FASE 90+ dias: verificación continua, programa de auditorías periódicas, formación.'
    }

    $elapsed = (Get-Date) - $Script:WyndisStartTime
    $Script:AuditDuration = $elapsed.TotalSeconds.ToString('F1')
    Save-WyndisAuditSnapshot -Score $score
}

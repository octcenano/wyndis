# SPDX-License-Identifier: MIT
# Wyndis - Enterprise Report v5.0 (Dual-Mode PDF, History JSON export, Text report)

function Export-WyndisEnterpriseReport {
    param(
        [hashtable]$Score,
        [switch]$ExecutiveOnly,
        [switch]$TechnicalOnly,
        [switch]$IncludeTimeline,
        [switch]$IncludeConfidence,
        [switch]$ExportJson
    )

    $outputDir = Join-Path $env:USERPROFILE 'Desktop'
    if (-not (Test-Path $outputDir)) { $outputDir = $env:TEMP }
    $timestamp = Get-Date -Format 'yyyy-MM-dd-HHmm'
    $htmlPath = Join-Path $outputDir "Wyndis-Enterprise-$timestamp.html"

    $execRows = ''
    $c = 0
    foreach ($f in (@($Script:Findings | Where-Object { $_.Severity -eq 'Critical' }) | Select-Object -First 5)) {
        $c++
        $execRows += "<tr><td>$c</td><td>$($f.Category)</td><td>$($f.Name)</td><td style='color:#ef4444'><b>Critico</b></td><td>~$($f.EstimatedHours) h</td></tr>"
    }
    if (-not $execRows) { $execRows = "<tr><td colspan='5' style='color:#10b981'>Sin hallazgos criticos.</td></tr>" }

    $techRows = ''
    foreach ($f in $Script:Findings) {
        $sevColor = if ($f.Severity -eq 'Critical') { '#ef4444' } else { '#f59e0b' }
        $confBadge = ''
        if ($IncludeConfidence) {
            if ($f.Confidence -lt 70) { $confBadge = " <span style='color:#ef4444'><b>[VERIFICAR MANUALMENTE: $($f.Confidence)%]</b></span>" }
            else { $confBadge = " <span style='color:#64748b'>[Conf $($f.Confidence)%]</span>" }
        }
        $techRows += "<tr><td>$($f.Id)</td><td>$($f.Category)</td><td>$($f.Name)</td><td style='color:$sevColor'>$($f.Severity)</td><td>$($f.MITRE)</td><td>$($f.CVE)</td><td>~$($f.EstimatedHours) h</td><td>$($f.Remediation)$confBadge</td></tr>"
    }
    if (-not $techRows) { $techRows = "<tr><td colspan='8' style='color:#10b981'>Sin hallazgos.</td></tr>" }

    $timelineHtml = ''
    if ($IncludeTimeline) {
        $history = Load-WyndisHistory -Limit 20
        $tlRows = ''
        foreach ($h in $history) {
            $tlRows += "<tr><td>$($h.Date)</td><td>$($h.Score)/100</td><td>$($h.Total)</td><td>$($h.Critical)</td><td>$($h.Warning)</td></tr>"
        }
        if (-not $tlRows) { $tlRows = "<tr><td colspan='5'>Sin historial previo.</td></tr>" }
        $timelineHtml = "<div class='section'><h2>Timeline de auditorias</h2><table><tr><th>Fecha</th><th>Score</th><th>Total</th><th>Criticos</th><th>Advertencias</th></tr>$tlRows</table></div>"
    }

    $execSection = ''
    if (-not $TechnicalOnly) {
        $execSection = "<div class='section'><h2>Modo Ejecutivo</h2><table><tr><th>#</th><th>Categoria</th><th>Top 5 riesgos criticos</th><th>Severidad</th><th>Esfuerzo est.</th></tr>$execRows</table></div>"
    }
    $techSection = ''
    if (-not $ExecutiveOnly) {
        $techSection = "<div class='section'><h2>Modo Tecnico - Hallazgos completos</h2><table><tr><th>ID</th><th>Categoria</th><th>Hallazgo</th><th>Severidad</th><th>MITRE</th><th>CVE</th><th>Tiempo est.</th><th>Remediacion</th></tr>$techRows</table></div>"
    }

    $attackRows = ''
    foreach ($a in $global:WyndisAttackSimulation) {
        $attackRows += "<tr><td>$($a.Phase)</td><td>$($a.MITRE)</td><td>$($a.Likelihood)</td><td>$($a.Confidence)%</td></tr>"
    }
    if ($attackRows) {
        $attackRows = "<div class='section'><h2>Simulacion de ataque (MITRE ATT&CK)</h2><table><tr><th>Fase</th><th>Tecnica</th><th>Likelihood</th><th>Confidence</th></tr>$attackRows</table></div>"
    }

    $html = @"
<!DOCTYPE html>
<html><head><meta charset='UTF-8'><title>Wyndis Enterprise Report</title>
<style>
body{font-family:'Segoe UI',system-ui;background:#0f172a;color:#e2e8f0;padding:40px}
h1{font-size:26px}.section{margin-bottom:30px}.section h2{font-size:18px;color:#93c5fd}
table{width:100%;border-collapse:collapse}th{text-align:left;padding:10px;color:#94a3b8;border-bottom:1px solid #334155;font-size:12px;text-transform:uppercase}
td{padding:10px;border-bottom:1px solid #1e293b;font-size:13px}
.score{font-size:56px;font-weight:800}
.footer{color:#475569;font-size:12px;margin-top:30px;border-top:1px solid #1e293b;padding-top:15px}
</style></head><body>
<h1>Wyndis v$Script:WyndisVersion - Informe Enterprise</h1>
<p>Equipo: $($Script:SystemInfo.ComputerName) | Generado: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')</p>
<p class='score'>$($Score.Grade)/100 <span style='font-size:18px'>($($Score.Label)) - Criticos: $($Score.Critical) | Advertencias: $($Score.Warning)</span></p>
$execSection
$techSection
$attackRows
$timelineHtml
<div class='footer'>Wyndis v$Script:WyndisVersion | MIT License | https://github.com/octcenano/wyndis</div>
</body></html>
"@

    $html | Out-File -FilePath $htmlPath -Encoding UTF8 -Force
    Write-WyndisOk "Informe Enterprise HTML: $htmlPath"

    if ($ExportJson) {
        $jsonPath = [System.IO.Path]::ChangeExtension($htmlPath, '.json')
        $export = @{
            Version   = $Script:WyndisVersion
            Timestamp = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
            Host      = $Script:SystemInfo.ComputerName
            Score     = $Score
            Findings  = $Script:Findings
            AttackSimulation = $global:WyndisAttackSimulation
            Roadmap   = $global:WyndisRoadmap
            History   = Load-WyndisHistory -Limit 50
        }
        $export | ConvertTo-Json -Depth 8 | Out-File -FilePath $jsonPath -Encoding UTF8
        Write-WyndisOk "Export JSON (SIEM/SOAR): $jsonPath"
    }
}

function Export-WyndisHistoryJson {
    param(
        [string]$OutputPath,
        [int]$Days = 365
    )

    $files = Get-ChildItem $Script:HistoryPath -Filter 'audit-*.json' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending
    $cutoff = (Get-Date).AddDays(-$Days)
    $entries = @()

    foreach ($f in $files) {
        if ($f.LastWriteTime -lt $cutoff) { continue }
        try {
            $data = Get-Content $f.FullName -Raw | ConvertFrom-Json
            $entries += $data
        } catch { }
    }

    $export = @{
        Version   = $Script:WyndisVersion
        ExportedAt = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
        Days      = $Days
        Entries   = $entries
    }
    $export | ConvertTo-Json -Depth 8 | Out-File -FilePath $OutputPath -Encoding UTF8
    Write-WyndisOk "Historial exportado ($($entries.Count) auditorias): $OutputPath"
}

function Export-WyndisReport {
    param(
        [string]$Path,
        [hashtable]$Score
    )

    $report = [System.Collections.Generic.List[string]]::new()
    $report.Add("Wyndis v$Script:WyndisVersion - Informe de auditoria")
    $report.Add("Generado: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')")
    $report.Add("Score: $($Score.Grade)/100 ($($Score.Label)) | Criticos: $($Score.Critical) | Advertencias: $($Score.Warning)")
    $report.Add('=' * 70)
    foreach ($f in $Script:Findings) {
        $report.Add("")
        $report.Add("[$($f.Severity)] $($f.Id) - $($f.Category)")
        $report.Add("  Hallazgo: $($f.Name)")
        if ($f.Details) { $report.Add("  Detalles: $($f.Details)") }
        if ($f.Remediation) { $report.Add("  Remediacion: $($f.Remediation)") }
        if ($f.MITRE) { $report.Add("  MITRE: $($f.MITRE)") }
        if ($f.CVE) { $report.Add("  CVE: $($f.CVE)") }
        $report.Add("  Confidence: $($f.Confidence)% | Tiempo est.: $($f.EstimatedHours) h")
    }
    $report | Out-File -FilePath $Path -Encoding UTF8
    Write-WyndisOk "Informe guardado: $Path"
}

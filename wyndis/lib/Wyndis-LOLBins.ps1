# SPDX-License-Identifier: MIT
# Wyndis - LOLBin Detection (Living Off The Land) v4.0

function Invoke-WyndisLOLBinsAudit {
    $lolBins = @(
        'at.exe','bitsadmin.exe','certreq.exe','certutil.exe','cmdkey.exe','cmstp.exe',
        'cscript.exe','curl.exe','diskshadow.exe','esentutl.exe','forfiles.exe','ftp.exe',
        'hh.exe','ie4uinit.exe','installutil.exe','jsc.exe','makecab.exe','mftrace.exe',
        'msbuild.exe','msconfig.exe','msdt.exe','mshta.exe','msiexec.exe','odbcconf.exe',
        'pcwrun.exe','presentationhost.exe','rcsi.exe','regasm.exe','regedit.exe',
        'regsvcs.exe','regsvr32.exe','replace.exe','rundll32.exe','runonce.exe',
        'runscripthelper.exe','sc.exe','schtasks.exe','scriptrunner.exe','shrpubw.exe',
        'squirrel.exe','syncappvpublishingserver.exe','tar.exe','tttracer.exe','utilman.exe',
        'vbc.exe','verclsid.exe','vsjitdebugger.exe','wab.exe','winget.exe','wlrmdr.exe',
        'wscript.exe','wsreset.exe','wusa.exe','xwizard.exe'
    )

    $found = @()
    $unsigned = @()
    $anomalous = @()

    foreach ($bin in $lolBins) {
        $cmd = Get-Command $bin -ErrorAction SilentlyContinue
        if (-not $cmd -or -not $cmd.Source) { continue }
        $path = $cmd.Source
        $found += $bin

        if ($path -notmatch '^C:\\Windows\\' -and $path -notmatch '^C:\\Program Files') {
            $anomalous += "$bin -> $path"
        }

        $sig = Get-AuthenticodeSignature -FilePath $path -ErrorAction SilentlyContinue
        if ($sig -and $sig.Status -ne 'Valid') {
            $unsigned += "$bin ($($sig.Status)): $path"
        }
    }

    Write-WyndisInfo "LOLBins presentes en PATH: $($found.Count)/$($lolBins.Count)"

    if ($anomalous.Count -gt 0) {
        Add-WyndisFinding -Id 'LOL-001' -Category 'LOLBins' `
            -Name "$($anomalous.Count) LOLBin(s) en ubicaciones anómalas" `
            -Severity 'Critical' `
            -Details ($anomalous -join '; ') `
            -Remediation 'Investiga el binario: puede ser un binario malicioso renombrado. Verifica hash en VirusTotal.' `
            -Reference 'LOLBAS' -Confidence 90 -EstimatedHours 2 -MITRE 'T1218'
    } else {
        Write-WyndisOk 'Ningún LOLBin en ubicaciones anómalas.'
    }

    if ($unsigned.Count -gt 0) {
        Add-WyndisFinding -Id 'LOL-002' -Category 'LOLBins' `
            -Name "$($unsigned.Count) binario(s) en PATH sin firma válida" `
            -Severity 'Critical' `
            -Details ($unsigned -join '; ') `
            -Remediation 'Elimina o sustituye los binarios no firmados; habilita WDAC/AppLocker.' `
            -Reference 'LOLBAS' -Confidence 85 -EstimatedHours 4 -MITRE 'T1218'
    } else {
        Write-WyndisOk 'Binarios LOLBin con firma válida.'
    }

    $suspiciousBins = @('mshta.exe','certutil.exe','bitsadmin.exe','rundll32.exe','regsvr32.exe','msbuild.exe','cscript.exe','wscript.exe')
    $persistenceHits = @()

    try {
        $tasks = Get-ScheduledTask -ErrorAction Stop
        foreach ($t in $tasks) {
            foreach ($a in $t.Actions) {
                $exec = "$($a.Execute) $($a.Arguments)"
                foreach ($b in $suspiciousBins) {
                    if ($exec -match [regex]::Escape($b)) {
                        $persistenceHits += "Tarea '$($t.TaskName)': $exec"
                    }
                }
            }
        }
    } catch { }

    if ($persistenceHits.Count -gt 0) {
        Add-WyndisFinding -Id 'LOL-003' -Category 'LOLBins' `
            -Name "$($persistenceHits.Count) tarea(s) programada(s) usan LOLBins sensibles" `
            -Severity 'Warning' `
            -Details (($persistenceHits | Select-Object -First 5) -join '; ') `
            -Remediation 'Verifica cada tarea: ¿es tuya o de un atacante? Exporta y revisa su creador.' `
            -Reference 'LOLBAS' -Confidence 70 -EstimatedHours 4 -MITRE 'T1053.005'
    } else {
        Write-WyndisOk 'Ninguna tarea programada usa LOLBins sensibles.'
    }
}

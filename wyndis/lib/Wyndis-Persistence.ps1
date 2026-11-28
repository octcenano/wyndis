# SPDX-License-Identifier: MIT
# Wyndis - Persistence Advanced (WMI, COM, IFEO, Shim, AppInit) v5.0

function Invoke-WyndisPersistenceAudit {
    try {
        $binding = Get-CimInstance -Namespace root\subscription -ClassName __FilterToConsumerBinding -ErrorAction Stop
        $filters = Get-CimInstance -Namespace root\subscription -ClassName __EventFilter -ErrorAction SilentlyContinue
        if ($binding) {
            $names = ($binding | ForEach-Object { "$($_.Filter) -> $($_.Consumer)" }) -join '; '
            Add-WyndisFinding -Id 'PER-001' -Category 'Persistence' `
                -Name "$(@($binding).Count) suscripciones WMI de eventos (persistencia)" `
                -Severity 'Critical' `
                -Details $names `
                -Remediation 'Verifica cada suscripcion: Get-CimInstance -Namespace root\subscription __EventFilter; elimina las desconocidas con Remove-CimInstance.' `
                -Reference 'MITRE ATT&CK' -Confidence 90 -EstimatedHours 4 -MITRE 'T1546.003'
        } else {
            Write-WyndisOk "Sin suscripciones WMI de eventos ($(@($filters).Count) filtros)."
        }
    } catch {
        Write-WyndisInfo 'No se pudo consultar WMI subscriptions (requiere permisos).'
    }

    $ifeoHits = @()
    try {
        $ifeoKeys = Get-ChildItem 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options' -ErrorAction Stop
        foreach ($k in $ifeoKeys) {
            $dbg = (Get-ItemProperty $k.PSPath -ErrorAction SilentlyContinue).Debugger
            if ($dbg) { $ifeoHits += "$($k.PSChildName) -> $dbg" }
        }
    } catch { }
    if ($ifeoHits.Count -gt 0) {
        Add-WyndisFinding -Id 'PER-002' -Category 'Persistence' `
            -Name "$($ifeoHits.Count) hijack(s) IFEO Debugger" `
            -Severity 'Critical' `
            -Details ($ifeoHits -join '; ') `
            -Remediation 'Elimina el valor Debugger de las claves IFEO desconocidas en HKLM\...\Image File Execution Options.' `
            -Reference 'MITRE ATT&CK' -Confidence 90 -EstimatedHours 2 -MITRE 'T1546.012'
    } else {
        Write-WyndisOk 'Sin IFEO Debugger keys.'
    }

    try {
        foreach ($view in @('HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Windows', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows NT\CurrentVersion\Windows')) {
            $props = Get-ItemProperty $view -ErrorAction SilentlyContinue
            if ($props -and $props.AppInit_DLLs) {
                Add-WyndisFinding -Id 'PER-003' -Category 'Persistence' `
                    -Name "AppInit_DLLs configurado en $view" `
                    -Severity 'Critical' `
                    -Details "DLL: $($props.AppInit_DLLs) | LoadAppInit_DLLs: $($props.LoadAppInit_DLLs)" `
                    -Remediation 'Pon LoadAppInit_DLLs=0 y borra AppInit_DLLs si no es necesario.' `
                    -Reference 'MITRE ATT&CK' -Confidence 85 -EstimatedHours 1 -MITRE 'T1546.010'
            } else {
                Write-WyndisOk "AppInit_DLLs limpio ($view)."
            }
        }
    } catch { }

    try {
        $comHits = @()
        $userClsid = 'HKCU:\SOFTWARE\Classes\CLSID'
        if (Test-Path $userClsid) {
            foreach ($k in (Get-ChildItem $userClsid -ErrorAction SilentlyContinue)) {
                foreach ($sub in @('InprocServer32', 'LocalServer32')) {
                    $p = Get-ItemProperty (Join-Path $k.PSPath $sub) -ErrorAction SilentlyContinue
                    $def = $p.'(default)'
                    if ($def -and $def -match '^[A-Za-z]:\\Users\\') {
                        $comHits += "$($k.PSChildName)\$sub -> $def"
                    }
                }
            }
        }
        if ($comHits.Count -gt 0) {
            Add-WyndisFinding -Id 'PER-004' -Category 'Persistence' `
                -Name "$($comHits.Count) posible(s) COM Hijacking en HKCU" `
                -Severity 'Critical' `
                -Details (($comHits | Select-Object -First 5) -join '; ') `
                -Remediation 'Verifica cada CLSID HKCU: si apunta a una DLL/EXE de usuario inesperada, eliminala.' `
                -Reference 'MITRE ATT&CK' -Confidence 75 -EstimatedHours 4 -MITRE 'T1546.015'
        } else {
            Write-WyndisOk 'Sin COM Hijacking evidente en HKCU.'
        }
    } catch { }

    try {
        $wl = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon' -ErrorAction Stop
        if ($wl.Userinit -notmatch '(?i)userinit\.exe' -or $wl.Shell -notmatch '(?i)explorer\.exe') {
            Add-WyndisFinding -Id 'PER-005' -Category 'Persistence' `
                -Name 'Winlogon Userinit/Shell modificado' `
                -Severity 'Critical' `
                -Details "Userinit: $($wl.Userinit) | Shell: $($wl.Shell)" `
                -Remediation 'Restaura Userinit=C:\Windows\system32\userinit.exe, y Shell=explorer.exe.' `
                -Reference 'MITRE ATT&CK' -Confidence 95 -EstimatedHours 1 -MITRE 'T1547.004'
        } else {
            Write-WyndisOk 'Winlogon Userinit/Shell por defecto.'
        }
    } catch { }

    try {
        $sdbDirs = @("$env:SystemRoot\AppPatch\Custom", "$env:SystemRoot\AppPatch\Custom64", "$env:SystemRoot\AppPatch")
        $sdb = @()
        foreach ($d in $sdbDirs) {
            if (Test-Path $d) {
                $sdb += @(Get-ChildItem $d -Filter '*.sdb' -ErrorAction SilentlyContinue)
            }
        }
        if ($sdb.Count -gt 0) {
            Add-WyndisFinding -Id 'PER-006' -Category 'Persistence' `
                -Name "$($sdb.Count) Shim Database(s) (.sdb) instaladas" `
                -Severity 'Warning' `
                -Details ($sdb.FullName -join '; ') `
                -Remediation 'Revisa cada .sdb personalizada con sdb2xml; elimina las desconocidas.' `
                -Reference 'MITRE ATT&CK' -Confidence 70 -EstimatedHours 2 -MITRE 'T1546.011'
        } else {
            Write-WyndisOk 'Sin Shim Databases personalizadas.'
        }
    } catch { }
}

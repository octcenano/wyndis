# SPDX-License-Identifier: MIT
# Wyndis - Kerberos Deep Audit v5.0

function Invoke-WyndisKerberosAudit {
    $nc = $null
    try {
        $rootDse = [adsi]'LDAP://RootDSE'
        $nc = $rootDse.defaultNamingContext.Value
    } catch { }

    if (-not $nc) {
        Write-WyndisInfo 'Sin dominio AD: los checks Kerberos requieren equipo unido a dominio.'
        return
    }

    try {
        $searcher = [adsisearcher]"(&(samAccountType=805306368)(servicePrincipalName=*))"
        $searcher.SearchRoot = [adsi]"LDAP://$nc"
        $searcher.PageSize = 500
        $kerberoastable = @($searcher.FindAll())
        if ($kerberoastable.Count -gt 0) {
            $names = ($kerberoastable | ForEach-Object { $_.Properties['samaccountname'][0] } | Select-Object -First 10) -join ', '
            Add-WyndisFinding -Id 'KER-001' -Category 'Kerberos' `
                -Name "$($kerberoastable.Count) cuenta(s) con SPN (Kerberoastable)" `
                -Severity 'Critical' `
                -Details "Cuentas: $names. Cualquier usuario autenticado puede pedir su TGS y crackearlo offline." `
                -Remediation 'Usa gMSA o contraseñas de 25+ caracteres para cuentas de servicio; elimina SPNs innecesarios.' `
                -Reference 'Kerberoasting' -Confidence 95 -EstimatedHours 8 -MITRE 'T1558.003'
        } else {
            Write-WyndisOk 'Sin cuentas de usuario Kerberoastables.'
        }
    } catch {
        Write-WyndisWarning 'No se pudo consultar SPNs en AD.' 'KER-001'
    }

    try {
        $searcher = [adsisearcher]'(&(samAccountType=805306368)(userAccountControl:1.2.840.113556.1.4.803:=4194304))'
        $searcher.SearchRoot = [adsi]"LDAP://$nc"
        $searcher.PageSize = 500
        $asrep = @($searcher.FindAll())
        if ($asrep.Count -gt 0) {
            $names = ($asrep | ForEach-Object { $_.Properties['samaccountname'][0] } | Select-Object -First 10) -join ', '
            Add-WyndisFinding -Id 'KER-002' -Category 'Kerberos' `
                -Name "$($asrep.Count) cuenta(s) sin preauth (AS-REP Roastable)" `
                -Severity 'Critical' `
                -Details "Cuentas: $names. Se puede pedir su AS-REP sin credenciales y crackearlo offline." `
                -Remediation 'Exige Kerberos preauth en todas las cuentas (Set-ADUser -DoesNotRequirePreAuth $false).' `
                -Reference 'AS-REP Roasting' -Confidence 95 -EstimatedHours 2 -MITRE 'T1558.004'
        } else {
            Write-WyndisOk 'Sin cuentas AS-REP Roastables.'
        }
    } catch { }

    try {
        $searcher = [adsisearcher]'(samAccountType=805306368)'
        $searcher.SearchRoot = [adsi]"LDAP://$nc"
        $searcher.PageSize = 500
        $rc4Only = @()
        foreach ($r in $searcher.FindAll()) {
            $enc = $r.Properties['mssupportedencryptiontypes']
            if ($enc.Count -eq 0 -or [int]$enc[0] -eq 0) { $rc4Only += $r.Properties['samaccountname'][0] }
            if ($rc4Only.Count -ge 10) { break }
        }
        if ($rc4Only.Count -gt 0) {
            Add-WyndisFinding -Id 'KER-003' -Category 'Kerberos' `
                -Name "$($rc4Only.Count)+ cuentas sin soporte AES (RC4 legacy)" `
                -Severity 'Warning' `
                -Details "Cuentas: $($rc4Only -join ', '). RC4 es vulnerable a cracking offline." `
                -Remediation 'Configura msDS-SupportedEncryptionTypes a AES128/AES256 (24) en cuentas y equipos.' `
                -Reference 'Kerberos crypto' -Confidence 80 -EstimatedHours 8 -MITRE 'T1558'
        } else {
            Write-WyndisOk 'Cuentas con soporte AES configurado.'
        }
    } catch { }

    try {
        $policySearcher = [adsisearcher]'(objectClass=domainDNS)'
        $policySearcher.SearchRoot = [adsi]"LDAP://$nc"
        $policy = $policySearcher.FindOne()
        if ($policy) {
            $maxAge = $policy.Properties['maxticketage']
            if ($maxAge) {
                $hours = [int]$maxAge[0] / 60
                if ($hours -gt 10) {
                    Add-WyndisFinding -Id 'KER-004' -Category 'Kerberos' `
                        -Name "Ticket TGT de $hours horas (recomendado: <= 10)" `
                        -Severity 'Warning' `
                        -Details 'TGTs de larga vida aumentan la ventana de Pass-the-Ticket.' `
                        -Remediation 'Reduce maxTicketAge a 10 horas o menos en la Default Domain Policy.' `
                        -Reference 'CIS' -Confidence 90 -EstimatedHours 1 -MITRE 'T1550.003'
                } else {
                    Write-WyndisOk "Ticket lifetime: $hours horas."
                }
            }
        }
    } catch { }

    try {
        $searcher = [adsisearcher]'(objectClass=msDS-GroupManagedServiceAccount)'
        $searcher.SearchRoot = [adsi]"LDAP://$nc"
        $gmsa = @($searcher.FindAll())
        if ($gmsa.Count -gt 0) {
            Write-WyndisOk "$($gmsa.Count) gMSA en uso."
        } else {
            Write-WyndisInfo 'Sin gMSA: considera migrar cuentas de servicio a gMSA (ver KER-001).'
        }
    } catch { }
}

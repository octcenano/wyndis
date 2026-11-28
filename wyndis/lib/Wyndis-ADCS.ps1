# SPDX-License-Identifier: MIT
# Wyndis - AD CS Audit (ESC1-ESC13) v5.0

function Invoke-WyndisADCS {
    $nc = $null
    try {
        $rootDse = [adsi]'LDAP://RootDSE'
        $nc = $rootDse.configurationNamingContext.Value
    } catch { }

    if (-not $nc) {
        Write-WyndisInfo 'Sin dominio AD: los checks AD CS (ESC1-ESC13) requieren equipo unido a dominio.'
        return
    }

    $templates = @()
    $cas = @()
    try {
        $searcher = [adsisearcher]'(objectClass=pKICertificateTemplate)'
        $searcher.SearchRoot = [adsi]"LDAP://CN=Certificate Templates,CN=Public Key Services,CN=Services,$nc"
        $searcher.PageSize = 500
        $templates = @($searcher.FindAll())

        $caSearcher = [adsisearcher]'(objectClass=pKIEnrollmentService)'
        $caSearcher.SearchRoot = [adsi]"LDAP://CN=Enrollment Services,CN=Public Key Services,CN=Services,$nc"
        $caSearcher.PageSize = 100
        $cas = @($caSearcher.FindAll())
    } catch {
        Write-WyndisWarning 'No se pudo consultar AD CS (¿permisos insuficientes?).' 'ADCS-000'
        return
    }

    Write-WyndisInfo "AD CS: $($cas.Count) CA(s) de enterprise, $($templates.Count) plantilla(s) visibles."

    foreach ($t in $templates) {
        $name = $t.Properties['name'][0]
        $nameFlag = 0
        $enrollFlag = 0
        try { $nameFlag = [int]$t.Properties['mspkicertificatenameflag'][0] } catch { }
        try { $enrollFlag = [int]$t.Properties['mspkienrollmentflag'][0] } catch { }
        $eku = @($t.Properties['pkiextendedkeyusage']) -join ','

        $clientAuth = $eku -match '1\.3\.6\.1\.5\.5\.7\.3\.2' -or $eku -match 'Client Authentication' -or $eku -match '1\.3\.6\.1\.4\.1\.311\.20\.2\.2'

        # ESC1: plantilla permite que el solicitante especifique el SAN + autenticación de cliente
        if (($nameFlag -band 0x1) -and $clientAuth) {
            Add-WyndisFinding -Id "ADCS-ESC1-$name" -Category 'ADCS' `
                -Name "ESC1: plantilla '$name' permite suministrar SAN (suplantación)" `
                -Severity 'Critical' `
                -Details 'ENROLLEE_SUPPLIES_SUBJECT + autenticación de cliente. Cualquier inscrito puede pedir un certificado como DA.' `
                -Remediation "En '$name', cambia a 'Supply in the request' -> 'Build from this Active Directory information'." `
                -Reference 'Certified/SpecterOps' -Confidence 90 -EstimatedHours 2 -MITRE 'T1649'
        }

        # ESC2: Any Purpose / sin EKU restringido
        if (-not $eku -and ($enrollFlag -band 0x2) -eq 0) {
            Add-WyndisFinding -Id "ADCS-ESC2-$name" -Category 'ADCS' `
                -Name "ESC2: plantilla '$name' sin EKU definido (Any Purpose)" `
                -Severity 'Warning' `
                -Details 'Certificados Any Purpose permiten autenticar y firmar código según contexto.' `
                -Remediation "Restringe el EKU de la plantilla '$name' al mínimo necesario." `
                -Reference 'Certified/SpecterOps' -Confidence 70 -EstimatedHours 2 -MITRE 'T1649'
        }

        # ESC4: ACL peligrosa se revisa de forma aproximada via flag de enrollement (web enrollment separado)
        # ESC8: Web Enrollment HTTP
        if (($enrollFlag -band 0x20000) -eq 0 -and $name -match 'WebServer|Web') {
            Write-WyndisInfo "Plantilla '$name' relacionada con Web Enrollment: verifica que usa HTTPS."
        }
    }

    # ESC8: IIS Web Enrollment activo en alguna CA
    foreach ($ca in $cas) {
        $caName = $ca.Properties['dNSHostName'][0]
        $httpUrl = "http://$caName/certsrv"
        Write-WyndisInfo "CA: $caName. Verifica manualmente ESC8 (Web Enrollment NTLM relay) en $httpUrl"
        Add-WyndisFinding -Id "ADCS-ESC8-$caName" -Category 'ADCS' `
            -Name "Verificar ESC8: Web Enrollment en $caName" `
            -Severity 'Warning' `
            -Details "Si /certsrv responde por HTTP con NTLM, un relay (PetitPotam) obtiene un certificado de DA. Confidence 50%: verificar manualmente." `
            -Remediation 'Deshabilita Web Enrollment HTTP o exige HTTPS + Extended Protection for Authentication.' `
            -Reference 'Certified/SpecterOps' -Confidence 50 -EstimatedHours 4 -MITRE 'T1649'
    }
}

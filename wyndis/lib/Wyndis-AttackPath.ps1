# SPDX-License-Identifier: MIT
# Wyndis - Attack Path Analysis (Purple Team v4.0)

function Invoke-WyndisAttackPathAudit {
    $isDomain = $false
    try {
        $rootDse = [adsi]'LDAP://RootDSE'
        $nc = $rootDse.defaultNamingContext.Value
        if ($nc) { $isDomain = $true }
    } catch { }

    if (-not $isDomain) {
        Write-WyndisInfo 'Equipo sin dominio AD. Se limitan los checks locales de Attack Path.'
    } else {
        # Unconstrained delegation (ruta a DA)
        try {
            $searcher = [adsisearcher]"(&(samAccountType=805306368)(userAccountControl:1.2.840.113556.1.4.803:=524288))"
            $searcher.SearchRoot = [adsi]"LDAP://$nc"
            $searcher.PageSize = 500
            $unconstrained = @($searcher.FindAll())
            if ($unconstrained.Count -gt 0) {
                Add-WyndisFinding -Id 'ATK-001' -Category 'AttackPath' `
                    -Name "Unconstrained Delegation en $($unconstrained.Count) cuenta(s)" `
                    -Severity 'Critical' `
                    -Details 'Cuentas con TRUSTED_FOR_DELEGATION. Si un admin inicia sesion, se roba su TGT y se mueve lateral a DA.' `
                    -Remediation 'Elimina la delegacion: Set-ADAccountControl -TrustedForDelegation $false' `
                    -Reference 'CIS' -Confidence 95 -EstimatedHours 4 -MITRE 'T1550.003'
            } else {
                Write-WyndisOk 'Sin unconstrained delegation en cuentas de usuario.'
            }
        } catch {
            Write-WyndisWarning 'No se pudo consultar delegaciones en AD (¿permisos insuficientes?).' 'ATK-001'
        }

        # RBCD (Resource-Based Constrained Delegation)
        try {
            $searcher = [adsisearcher]'(msDS-AllowedToActOnBehalfOfOtherIdentity=*)'
            $searcher.SearchRoot = [adsi]"LDAP://$nc"
            $searcher.PageSize = 500
            $rbcd = @($searcher.FindAll())
            if ($rbcd.Count -gt 0) {
                Add-WyndisFinding -Id 'ATK-002' -Category 'AttackPath' `
                    -Name "RBCD configurado en $($rbcd.Count) objeto(s)" `
                    -Severity 'Warning' `
                    -Details 'Objetos con msDS-AllowedToActOnBehalfOfOtherIdentity. Verifica que solo equipos legítimos tienen delegación.' `
                    -Remediation 'Revisa y limpia msDS-AllowedToActOnBehalfOfOtherIdentity en los objetos listados.' `
                    -Reference 'CIS' -Confidence 80 -EstimatedHours 4 -MITRE 'T1550.003'
            } else {
                Write-WyndisOk 'Sin RBCD configurado.'
            }
        } catch { }

        # LAPS ausente = ruta Lateral
        try {
            $searcher = [adsisearcher]'(objectCategory=computer)'
            $searcher.SearchRoot = [adsi]"LDAP://$nc"
            $searcher.PageSize = 1
            $testComputer = $searcher.FindOne()
            if ($testComputer) {
                $lapsAttr = $testComputer.Properties.PropertyNames -contains 'ms-Mcs-AdmPwd'
                if (-not $lapsAttr) {
                    Add-WyndisFinding -Id 'ATK-003' -Category 'AttackPath' `
                        -Name 'Windows LAPS no detectado en AD' `
                        -Severity 'Warning' `
                        -Details 'Sin LAPS, la contraseña local de admin suele ser idéntica en varios equipos: 1 compromiso = todo el parque.' `
                        -Remediation 'Despliega Windows LAPS y rota contraseñas locales.' `
                        -Reference 'CIS' -Confidence 75 -EstimatedHours 16 -MITRE 'T1078.003'
                } else {
                    Write-WyndisOk 'Windows LAPS detectado en AD.'
                }
            }
        } catch { }

        # Trusts de dominio
        try {
            $searcher = [adsisearcher]'(objectClass=trustedDomain)'
            $searcher.SearchRoot = [adsi]"LDAP://$nc"
            $trusts = @($searcher.FindAll())
            if ($trusts.Count -gt 0) {
                Write-WyndisInfo "Confianzas de dominio detectadas: $($trusts.Count). Revisa tipo, direccionalidad y SID filtering."
            }
        } catch { }
    }

    # Local: administradores locales con más miembros de lo esperado
    try {
        $admins = Get-LocalGroupMember -Group 'Administradores' -ErrorAction Stop
        $extra = @($admins | Where-Object { $_.PrincipalSource -eq 'Local' -and $_.Name -notmatch 'Administrator|Administrador' })
        if ($extra.Count -gt 2) {
            Add-WyndisFinding -Id 'ATK-004' -Category 'AttackPath' `
                -Name "Grupo Administradores local con $($extra.Count) cuentas locales extra" `
                -Severity 'Warning' `
                -Details "Miembros: $($extra.Name -join ', ')" `
                -Remediation 'Reduce los miembros del grupo Administradores local al mínimo necesario.' `
                -Reference 'CIS' -Confidence 85 -EstimatedHours 2 -MITRE 'T1078.003'
        } else {
            Write-WyndisOk 'Grupo Administradores local sin cuentas locales sospechosas.'
        }
    } catch { }
}

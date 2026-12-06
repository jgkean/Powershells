#Requires -Version 5.1
<#
.SYNOPSIS
    Rename Windows devices to ORGX-<user>-<model> after Entra join (Intune platform script).

.DESCRIPTION
    Runs as SYSTEM. Reads the enrolled user from CloudDomainJoin JoinInfo, derives a
    NetBIOS-safe name (max 15 chars), renames if needed, and records completion in registry.

    Interactive dry-run:  .\deviceRename.ps1 -WhatIf

.NOTES
    Registry: HKLM:\SOFTWARE\YourOrg\Configurations\DeviceRename
      PendingReboot | Done
    Log: C:\ProgramData\YourOrg\Logs\DeviceRename.log
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param()

$OrgName = 'YourOrg'

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

######### Script Settings #########
$namePrefix = 'ORGX'
$maximumModelNameLength = 5
$includeGenforX1 = $false
$regLocation = "HKLM:\SOFTWARE\$OrgName\Configurations"
$regValueName = 'DeviceRename'
$logFolder = "C:\ProgramData\$OrgName\Logs"
$logFile = Join-Path $logFolder 'DeviceRename.log'
$maxNetBiosLength = 15
###################################

function Write-RenameLog {
    param([string]$Message, [ValidateSet('INFO', 'WARN', 'ERROR')] [string]$Level = 'INFO')
    $line = '{0:yyyy-MM-dd HH:mm:ss} [{1}] {2}' -f (Get-Date), $Level, $Message
    Write-Output $line
    try {
        Add-Content -LiteralPath $logFile -Value $line -Encoding UTF8 -ErrorAction SilentlyContinue
    } catch { }
}

function Set-DeviceRenameMarker {
    param([ValidateSet('PendingReboot', 'Done')] [string]$State)
    if (-not (Test-Path -LiteralPath $regLocation)) {
        New-Item -Path $regLocation -Force | Out-Null
    }
    New-ItemProperty -Path $regLocation -Name $regValueName -Value $State -PropertyType String -Force | Out-Null
    Write-RenameLog "Registry marker set: $regValueName=$State"
}

function Get-DeviceRenameMarker {
    try {
        $props = Get-ItemProperty -LiteralPath $regLocation -ErrorAction Stop
        if ($props.PSObject.Properties.Name -contains $regValueName) {
            return [string]$props.$regValueName
        }
    } catch { }
    return $null
}

function Get-SanitizedNameToken {
    param(
        [Parameter(Mandatory)] [AllowEmptyString()] [string]$Value,
        [int]$MaxLength = 15
    )
    # Valid NetBIOS computer name chars: A-Z 0-9 hyphen. Collapse invalid to empty.
    $clean = ($Value.ToUpperInvariant() -replace '[^A-Z0-9-]', '')
    $clean = $clean -replace '-{2,}', '-'
    $clean = $clean.Trim('-')
    if ($MaxLength -gt 0 -and $clean.Length -gt $MaxLength) {
        $clean = $clean.Substring(0, $MaxLength).TrimEnd('-')
    }
    return $clean
}

function Get-EntraJoinUserEmail {
    $joinRoot = 'HKLM:\SYSTEM\CurrentControlSet\Control\CloudDomainJoin\JoinInfo'
    if (-not (Test-Path -LiteralPath $joinRoot)) { return $null }

    foreach ($sub in Get-ChildItem -LiteralPath $joinRoot -ErrorAction SilentlyContinue) {
        $props = Get-ItemProperty -LiteralPath $sub.PSPath -ErrorAction SilentlyContinue
        if ($props -and $props.UserEmail) {
            return [string]$props.UserEmail
        }
    }
    return $null
}

function Get-DeviceModelToken {
    param(
        [int]$MaxLength,
        [bool]$IncludeGenForX1
    )

    $model = ''
    try {
        $bios = Get-CimInstance -ClassName Win32_BIOS -ErrorAction Stop
        $manufacturer = [string]$bios.Manufacturer

        if ($manufacturer -match 'LENOVO') {
            $product = Get-CimInstance -ClassName Win32_ComputerSystemProduct -ErrorAction Stop
            $version = [string]$product.Version
            $parts = @($version -split '\s+' | Where-Object { $_ })
            if ($IncludeGenForX1 -and $parts.Count -ge 2 -and $parts[1] -eq 'X1') {
                $genChar = ''
                if ($parts[-1].Length -ge 1) { $genChar = $parts[-1].Substring(0, 1) }
                $model = "$($parts[1])$genChar"
            } elseif ($parts.Count -ge 2) {
                $model = $parts[1]
            } elseif ($parts.Count -eq 1) {
                $model = $parts[0]
            }
        } else {
            $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
            $parts = @(([string]$cs.Model) -split '\s+' | Where-Object { $_ })
            if ($parts.Count -ge 2) {
                $model = "$($parts[0])$($parts[1])"
            } elseif ($parts.Count -eq 1) {
                $model = $parts[0]
            }
        }
    } catch {
        Write-RenameLog "Model lookup failed: $($_.Exception.Message)" -Level WARN
        $model = ''
    }

    return (Get-SanitizedNameToken -Value $model -MaxLength $MaxLength)
}

function Get-TargetDeviceName {
    param(
        [Parameter(Mandatory)] [string]$UserEmail,
        [string]$Prefix,
        [string]$ModelToken
    )

    $userPart = ($UserEmail -split '@')[0]
    $userToken = Get-SanitizedNameToken -Value $userPart -MaxLength $maxNetBiosLength
    if (-not $userToken) {
        throw "Username '$userPart' sanitized to empty; cannot build device name."
    }

    $prefixToken = Get-SanitizedNameToken -Value $Prefix -MaxLength $maxNetBiosLength
    $modelToken = Get-SanitizedNameToken -Value $ModelToken -MaxLength $maximumModelNameLength

    # Reserve hyphens between parts that are present.
    if ($prefixToken -and $modelToken) {
        $fixedLen = $prefixToken.Length + $modelToken.Length + 2  # two hyphens
        $userMax = $maxNetBiosLength - $fixedLen
        if ($userMax -lt 1) {
            # Prefer dropping model before making an invalid name
            $modelToken = ''
            $fixedLen = $prefixToken.Length + 1
            $userMax = $maxNetBiosLength - $fixedLen
        }
        if ($userToken.Length -gt $userMax) {
            $userToken = $userToken.Substring(0, [Math]::Max(1, $userMax)).TrimEnd('-')
        }
        if ($modelToken) {
            return ('{0}-{1}-{2}' -f $prefixToken, $userToken, $modelToken)
        }
        return ('{0}-{1}' -f $prefixToken, $userToken)
    }

    if ($prefixToken) {
        $userMax = $maxNetBiosLength - $prefixToken.Length - 1
        if ($userToken.Length -gt $userMax) {
            $userToken = $userToken.Substring(0, [Math]::Max(1, $userMax)).TrimEnd('-')
        }
        return ('{0}-{1}' -f $prefixToken, $userToken)
    }

    if ($modelToken) {
        $userMax = $maxNetBiosLength - $modelToken.Length - 1
        if ($userToken.Length -gt $userMax) {
            $userToken = $userToken.Substring(0, [Math]::Max(1, $userMax)).TrimEnd('-')
        }
        return ('{0}-{1}' -f $userToken, $modelToken)
    }

    return (Get-SanitizedNameToken -Value $userToken -MaxLength $maxNetBiosLength)
}

# --- Main ---
try {
    if (-not (Test-Path -LiteralPath $logFolder)) {
        New-Item -ItemType Directory -Path $logFolder -Force | Out-Null
    }

    Write-RenameLog 'Device Rename script starting'
    Write-RenameLog ("ComputerName={0} WhatIf={1}" -f $env:COMPUTERNAME, [bool]$WhatIfPreference)

    $marker = Get-DeviceRenameMarker
    if ($marker) {
        if ($marker -eq 'PendingReboot') {
            Write-RenameLog 'Marker is PendingReboot; verifying current name against target.'
        } elseif ($marker -eq 'Done') {
            Write-RenameLog 'Marker is Done; exiting.'
            exit 0
        } else {
            # Legacy / unknown value (e.g. INSTALLED) — treat as complete.
            Write-RenameLog "Marker is '$marker'; treating as Done."
            exit 0
        }
    }

    $userEmail = Get-EntraJoinUserEmail
    if (-not $userEmail) {
        Write-RenameLog 'No Entra JoinInfo UserEmail yet; will retry on next run.' -Level WARN
        exit 1
    }
    Write-RenameLog "Join user email: $userEmail"

    $modelToken = Get-DeviceModelToken -MaxLength $maximumModelNameLength -IncludeGenForX1 $includeGenforX1
    Write-RenameLog "Model token: '$modelToken'"

    $targetName = Get-TargetDeviceName -UserEmail $userEmail -Prefix $namePrefix -ModelToken $modelToken
    if ($targetName.Length -gt $maxNetBiosLength) {
        throw "Computed name '$targetName' exceeds $maxNetBiosLength characters."
    }
    if ($targetName -notmatch '^[A-Z0-9]([A-Z0-9-]{0,13}[A-Z0-9])?$') {
        throw "Computed name '$targetName' failed NetBIOS validation."
    }
    Write-RenameLog "Target device name: $targetName (len=$($targetName.Length))"

    $currentName = $env:COMPUTERNAME
    if ($currentName -ieq $targetName) {
        Write-RenameLog 'Device already has the target name.'
        if ($WhatIfPreference) {
            Write-RenameLog 'WhatIf: would set marker Done'
            exit 0
        }
        Set-DeviceRenameMarker -State 'Done'
        exit 0
    }

    if ($WhatIfPreference) {
        Write-RenameLog "WhatIf: would rename '$currentName' -> '$targetName' and set PendingReboot"
        exit 0
    }

    Write-RenameLog "Renaming '$currentName' -> '$targetName'"
    Rename-Computer -NewName $targetName -Force -ErrorAction Stop
    Set-DeviceRenameMarker -State 'PendingReboot'
    Write-RenameLog 'Rename scheduled. Reboot required to finalize. No reboot forced by this script.'
    exit 0
}
catch {
    Write-RenameLog $_.Exception.Message -Level ERROR
    exit 1
}

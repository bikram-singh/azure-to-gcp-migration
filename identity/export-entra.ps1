# Exports two Entra ID groups and their members, ready for Google Cloud Identity.
# It uses your own "az login". No app registration and no stored key.
# Only members of the named groups are exported, so your own account is left out.
param(
    [string[]]$Groups = @('shop-admins', 'shop-viewers'),
    [string]$Domain = 'gcpcloudhub.in',
    [string]$OrgUnit = '/azure-migration',
    [string]$OutDir = (Join-Path $PSScriptRoot 'out')
)
$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

function New-TempPassword {
    $bytes = New-Object byte[] 18
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    $rng.GetBytes($bytes)
    [Convert]::ToBase64String($bytes).Replace('+', 'x').Replace('/', 'y') + '!7'
}

$users = [ordered]@{}
$members = foreach ($group in $Groups) {
    $json = az ad group member list --group $group --output json
    if ($LASTEXITCODE -ne 0) { throw "Could not read the group '$group'. Run 'az login' first." }
    foreach ($m in ($json | Out-String | ConvertFrom-Json)) {
        $alias = ($m.userPrincipalName -split '@')[0].ToLower()
        if ($alias -match '#ext#') { Write-Warning "Skipped guest account $alias"; continue }
        $email = "$alias@$Domain"
        if (-not $users.Contains($email)) {
            $users[$email] = [pscustomobject][ordered]@{
                'First Name [Required]'           = $(if ($m.givenName) { $m.givenName } else { $alias })
                'Last Name [Required]'            = $(if ($m.surname) { $m.surname } else { 'User' })
                'Email Address [Required]'        = $email
                'Password [Required]'             = New-TempPassword
                'Org Unit Path [Required]'        = $OrgUnit
                'Change Password at Next Sign-In' = 'TRUE'
            }
        }
        [pscustomobject]@{ Group = $group; Email = $email }
    }
}
if (-not $users.Count) { throw 'The groups have no members to export.' }

$users.Values | Export-Csv -Path (Join-Path $OutDir 'google-users.csv') -NoTypeInformation -Encoding UTF8
$members | Export-Csv -Path (Join-Path $OutDir 'memberships.csv') -NoTypeInformation -Encoding UTF8
Write-Host "Exported $($users.Count) users and $(@($members).Count) memberships to $OutDir"
Write-Host 'google-users.csv holds temporary passwords. Delete it after the upload.'

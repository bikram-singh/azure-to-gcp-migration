# Runs on the Azure app server (vm-app) through Azure Run Command, during the rollback rehearsal.
# Gives the app the Cloud SQL password and tests it. The database name db.shopdemo.internal does not change.
param([Parameter(Mandatory)][string]$Password)
$ErrorActionPreference = 'Stop'
$dir = 'C:\inetpub\orders'
$regiis = "$env:windir\Microsoft.NET\Framework64\v4.0.30319\aspnet_regiis.exe"
$decrypted = $false
try {
  & $regiis -pdf connectionStrings $dir | Out-Null
  if ($LASTEXITCODE -ne 0) { throw 'could not decrypt the connection string' }
  $decrypted = $true
  $xml = [xml](Get-Content -Raw "$dir\web.config")
  $node = $xml.configuration.connectionStrings.add
  if ($node.connectionString -notmatch 'Pwd=[^;]+') { throw 'no password found in the connection string' }
  $node.connectionString = $node.connectionString -replace 'Pwd=[^;]+', "Pwd=$Password"
  $xml.Save("$dir\web.config")
  & $regiis -pef connectionStrings $dir -prov DataProtectionConfigurationProvider | Out-Null
  if ($LASTEXITCODE -ne 0) { throw 'could not encrypt the connection string' }
  $decrypted = $false

  Clear-DnsClientCache
  Import-Module WebAdministration
  Restart-WebAppPool Orders
  for ($i = 1; $i -le 20; $i++) {
    try {
      $r = Invoke-RestMethod -UseBasicParsing 'http://localhost/api.ashx?op=status'
      if ($r.db_cloud -notlike 'Google*') { throw "still on the old database: $($r.db_cloud)" }
      Write-Output "DBSWITCH: OK app=$($r.app_cloud) db=$($r.db_cloud) orders=$($r.orders)"
      break
    } catch { if ($i -eq 20) { throw }; Start-Sleep 10 }
  }
} catch {
  Write-Output "DBSWITCH: FAILED $($_.Exception.Message)"
} finally {
  if ($decrypted) { & $regiis -pef connectionStrings $dir -prov DataProtectionConfigurationProvider | Out-Null }
}

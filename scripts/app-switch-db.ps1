# Runs once on vm-app as a Google Cloud startup script during the database cut-over.
# Puts the new database password into the encrypted connection string and tests the API.
# The password comes from Secret Manager. Progress is written to the serial port as DBSWITCH lines.
$ErrorActionPreference = 'Stop'
function Say($m) { Write-Output "DBSWITCH: $m" }
$dir = 'C:\inetpub\orders'
$regiis = "$env:windir\Microsoft.NET\Framework64\v4.0.30319\aspnet_regiis.exe"
$decrypted = $false
try {
  Say 'reading the password from Secret Manager'
  $token = (Invoke-RestMethod -UseBasicParsing -Headers @{ 'Metadata-Flavor' = 'Google' } `
      'http://metadata.google.internal/computeMetadata/v1/instance/service-accounts/default/token').access_token
  $secret = Invoke-RestMethod -UseBasicParsing -Headers @{ Authorization = "Bearer $token" } `
      'https://secretmanager.googleapis.com/v1/projects/azure-to-gcp-mig/secrets/shop-db-app-password/versions/latest:access'
  $pw = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($secret.payload.data)).Trim()

  New-Item -ItemType Directory -Force C:\setup | Out-Null
  if (-not (Test-Path C:\setup\web.config.before-cutover)) {
    Copy-Item "$dir\web.config" C:\setup\web.config.before-cutover
  }
  & $regiis -pdf connectionStrings $dir | Out-Null
  if ($LASTEXITCODE -ne 0) { throw 'could not decrypt the connection string' }
  $decrypted = $true
  $xml = [xml](Get-Content -Raw "$dir\web.config")
  $node = $xml.configuration.connectionStrings.add
  if ($node.connectionString -notmatch 'Pwd=[^;]+') { throw 'no password found in the connection string' }
  $node.connectionString = $node.connectionString -replace 'Pwd=[^;]+', "Pwd=$pw"
  $xml.Save("$dir\web.config")
  & $regiis -pef connectionStrings $dir -prov DataProtectionConfigurationProvider | Out-Null
  if ($LASTEXITCODE -ne 0) { throw 'could not encrypt the connection string' }
  $decrypted = $false
  Say 'connection string updated and encrypted'

  Import-Module WebAdministration
  Start-Service W3SVC
  Restart-WebAppPool Orders
  for ($i = 1; $i -le 20; $i++) {
    try {
      $r = Invoke-RestMethod -UseBasicParsing 'http://localhost/api.ashx?op=status'
      if ($r.db_cloud -notlike 'Google*') { throw "still on the old database: $($r.db_cloud)" }
      Say "OK app=$($r.app_cloud) db=$($r.db_cloud) orders=$($r.orders)"
      break
    } catch { if ($i -eq 20) { throw }; Start-Sleep 10 }
  }
} catch {
  Say "FAILED $($_.Exception.Message)"
} finally {
  # Never leave the password readable on disk.
  if ($decrypted) { & $regiis -pef connectionStrings $dir -prov DataProtectionConfigurationProvider | Out-Null }
}

# Rollback rehearsal: web and app go back to Azure, the database stays on Cloud SQL (over the VPN).
# Run on your PC in PowerShell, from the repository folder, after "az login".
#   rollback-azure.ps1 prepare   start the Azure servers and point them at Cloud SQL
#   rollback-azure.ps1 finish    after visitors are back on Google Cloud
# Traffic itself is moved with terraform/gcp-lb/traffic.tf.
# (Run on the PC because Azure security defaults block the device-code sign-in that Cloud Shell needs.)
param([Parameter(Mandatory)][ValidateSet('prepare', 'finish')][string]$Mode)

$P = 'azure-to-gcp-mig'
$DB = 'mig-pg-86e84d'
$RG = 'rg-shop-azure'
$Zone = 'shopdemo.internal'
$Secret = 'shop-db-app-password'

function Stop-Here($m) { Write-Host "STOP: $m" -ForegroundColor Red; exit 1 }
function Check($what) { if ($LASTEXITCODE -ne 0) { Stop-Here "$what failed. Send this output." } }
function Exists($type) {
  az network private-dns record-set $type show -g $RG -z $Zone -n db -o none 2>$null
  return ($LASTEXITCODE -eq 0)
}

foreach ($tool in 'az', 'gcloud') {
  if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) { Stop-Here "$tool is not installed or not on PATH." }
}
az account show --query name -o tsv
if ($LASTEXITCODE -ne 0) { Stop-Here 'not signed in to Azure. Run: az login' }

if ($Mode -eq 'finish') {
  Write-Host '1/2 stopping the Azure servers (deallocated, so no compute charge)'
  foreach ($vm in 'vm-web', 'vm-app') { az vm deallocate -g $RG -n $vm; Check "stopping $vm" }
  Write-Host '2/2 restoring the Azure db record, as Terraform expects it'
  $fqdn = az postgres flexible-server list -g $RG --query '[0].fullyQualifiedDomainName' -o tsv
  Check 'reading the Azure database name'
  if (Exists 'a') { az network private-dns record-set a delete -g $RG -z $Zone -n db --yes; Check 'deleting the A record' }
  if (-not (Exists 'cname')) {
    az network private-dns record-set cname create -g $RG -z $Zone -n db --ttl 60 -o none; Check 'creating the CNAME'
    az network private-dns record-set cname set-record -g $RG -z $Zone -n db -c $fqdn -o none; Check 'setting the CNAME'
  }
  Write-Host 'REHEARSAL CLEANUP COMPLETE' -ForegroundColor Green
  exit 0
}

$ip = gcloud sql instances describe $DB --project=$P --format='value(ipAddresses[0].ipAddress)'
Check 'reading the Cloud SQL address (if the sign-in expired, run: gcloud auth login)'
$pw = gcloud secrets versions access latest --secret=$Secret --project=$P
Check 'reading the password from Secret Manager'

Write-Host '1/4 starting the Azure servers'
foreach ($vm in 'vm-web', 'vm-app') { az vm start -g $RG -n $vm; Check "starting $vm" }

Write-Host "2/4 Azure name db.$Zone now points to Cloud SQL ($ip)"
if (Exists 'cname') { az network private-dns record-set cname delete -g $RG -z $Zone -n db --yes; Check 'deleting the CNAME' }
if (-not (Exists 'a')) {
  az network private-dns record-set a create -g $RG -z $Zone -n db --ttl 60 -o none; Check 'creating the A record'
  az network private-dns record-set a add-record -g $RG -z $Zone -n db -a $ip -o none; Check 'setting the A record'
}

Write-Host '3/4 giving the Azure app server the Cloud SQL password (a few minutes)'
az vm run-command create -g $RG --vm-name vm-app --name switch-db --location centralindia `
  --script "@$PSScriptRoot\azure-app-use-cloudsql.ps1" --protected-parameters "Password=$pw" -o none
$created = $LASTEXITCODE
$pw = $null
if ($created -ne 0) { Stop-Here 'Run Command failed. Send this output.' }
$result = (az vm run-command show -g $RG --vm-name vm-app --name switch-db --instance-view `
  --query 'instanceView.[executionState, output, error]' -o tsv) -join "`n"
az vm run-command delete -g $RG --vm-name vm-app --name switch-db --yes -o none
Write-Host $result
if ($result -notmatch 'DBSWITCH: OK') { Stop-Here 'Azure app is not ready. Do not move traffic.' }

Write-Host '4/4 health of the Azure web server as the load balancer sees it'
Start-Sleep 30
$health = (gcloud compute backend-services get-health mig-azure-web --global --project=$P) -join "`n"
Write-Host $health
if ($health -notmatch 'healthState: HEALTHY') { Stop-Here 'the Azure web server is not healthy yet. Do not move traffic.' }
Write-Host 'AZURE IS READY' -ForegroundColor Green

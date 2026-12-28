# Creates the groups in Cloud Identity and adds the members from memberships.csv.
# Run it after the users are uploaded in the Google Admin console.
param(
    [string]$Domain = 'gcpcloudhub.in',
    [string]$Csv = (Join-Path $PSScriptRoot 'out/memberships.csv')
)
$rows = Import-Csv -Path $Csv
$failed = 0
foreach ($group in ($rows.Group | Sort-Object -Unique)) {
    gcloud identity groups create "$group@$Domain" --organization="$Domain" --display-name="$group"
    if ($LASTEXITCODE -ne 0) { $failed++ }
}
foreach ($row in $rows) {
    gcloud identity groups memberships add --group-email="$($row.Group)@$Domain" --member-email="$($row.Email)"
    if ($LASTEXITCODE -ne 0) { $failed++ }
}
if ($failed) { Write-Warning "$failed command(s) failed. Read the messages above." }
else { Write-Host 'Groups and members created.' }

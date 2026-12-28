# Calls the shop every second and records which cloud answered, so downtime can be measured.
# Stop it with Ctrl+C. The log stays on your computer.
param(
    [string]$Url = 'https://shop.gcpcloudhub.in',
    [string]$Log = 'watch-site.log'
)
while ($true) {
    $time = Get-Date -Format 'HH:mm:ss'
    try {
        $s = Invoke-RestMethod -Uri "$Url/api/status" -TimeoutSec 5
        $line = "$time  OK    app=$($s.app_cloud)  db=$($s.db_cloud)  orders=$($s.orders)"
    }
    catch {
        $line = "$time  DOWN  $($_.Exception.Message)"
    }
    Write-Host $line
    Add-Content -Path $Log -Value $line
    Start-Sleep -Seconds 1
}

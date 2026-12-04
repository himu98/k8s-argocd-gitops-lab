# Checks that every tool the lab needs is installed and Docker Desktop is running.
$tools = @('docker', 'kind', 'kubectl', 'git')
$missing = @()
foreach ($t in $tools) {
    if (Get-Command $t -ErrorAction SilentlyContinue) {
        Write-Host "[ok]      $t" -ForegroundColor Green
    } else {
        Write-Host "[missing] $t" -ForegroundColor Red
        $missing += $t
    }
}
if ($missing.Count -gt 0) {
    Write-Host "`nInstall the missing tools (see README, step 1), open a NEW PowerShell window and run this again." -ForegroundColor Yellow
    exit 1
}
docker info *> $null
if ($LASTEXITCODE -ne 0) {
    Write-Host "`nDocker is installed but not running. Start Docker Desktop and wait until it says 'Engine running'." -ForegroundColor Yellow
    exit 1
}
Write-Host "`nAll tools found and Docker is running." -ForegroundColor Green
kind version
kubectl version --client

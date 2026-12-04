# Registers the web app with Argo CD. From here on, Git is the only way to change it.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
kubectl config use-context kind-gitops-lab
kubectl apply -f "$root\argocd\web-app.yaml"
Write-Host "`nWaiting for Argo CD to sync the app..."
for ($i = 0; $i -lt 36; $i++) {
    $sync = kubectl -n argocd get application web -o jsonpath="{.status.sync.status}" 2>$null
    $health = kubectl -n argocd get application web -o jsonpath="{.status.health.status}" 2>$null
    Write-Host ("  sync={0}  health={1}" -f $sync, $health)
    if ($sync -eq 'Synced' -and $health -eq 'Healthy') { break }
    Start-Sleep -Seconds 5
}
kubectl -n web-demo get deploy,rs,pods,svc
Write-Host "`nOpen http://localhost:8081 to see the app." -ForegroundColor Green

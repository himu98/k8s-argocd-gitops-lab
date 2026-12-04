# Shows what Argo CD thinks of the app, plus pods and recent events.
param([switch]$Watch)
do {
    if ($Watch) { Clear-Host }
    $sync   = kubectl -n argocd get application web -o jsonpath="{.status.sync.status}"
    $health = kubectl -n argocd get application web -o jsonpath="{.status.health.status}"
    $rev    = kubectl -n argocd get application web -o jsonpath="{.status.sync.revision}"
    $op     = kubectl -n argocd get application web -o jsonpath="{.status.operationState.phase}"
    $cond   = kubectl -n argocd get application web -o jsonpath="{.status.conditions[*].message}"
    Write-Host "Argo CD app 'web'  sync=$sync  health=$health  lastSync=$op  revision=$rev" -ForegroundColor Cyan
    if ($cond) { Write-Host "Conditions: $cond" -ForegroundColor Yellow }
    Write-Host ""
    kubectl -n web-demo get deploy,rs,pods -o wide
    Write-Host "`nRecent events:"
    kubectl -n web-demo get events --sort-by=.lastTimestamp | Select-Object -Last 8
    if ($Watch) { Start-Sleep -Seconds 5 }
} while ($Watch)

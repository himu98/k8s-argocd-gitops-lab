<#
Breaks or restores the app the GitOps way: it rewrites apps/web/kustomization.yaml,
commits the change, pushes it to GitHub and asks Argo CD to refresh.

  .\scripts\scenario.ps1 -Name 01-bad-image-tag
  .\scripts\scenario.ps1 -Name 02-failing-readiness-probe
  .\scripts\scenario.ps1 -Name 03-crashloop
  .\scripts\scenario.ps1 -Name 04-unschedulable
  .\scripts\scenario.ps1 -Name 05-broken-manifest
  .\scripts\scenario.ps1 -Name reset          # back to the healthy version

Add -NoPush to only change and commit locally.
#>
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('01-bad-image-tag', '02-failing-readiness-probe', '03-crashloop',
                 '04-unschedulable', '05-broken-manifest', 'reset')]
    [string]$Name,
    [switch]$NoPush
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$file = Join-Path $root 'apps/web/kustomization.yaml'

$resources = "resources:`n  - deployment.yaml`n  - service.yaml`n"
$patches = ''
switch ($Name) {
    '05-broken-manifest' { $resources += "  - ingress.yaml   # SCENARIO 05: this file does not exist`n" }
    'reset'              { }
    default              { $patches = "`n# SCENARIO: $Name`npatches:`n  - path: scenarios/$Name.yaml`n" }
}

$content = @"
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization

$resources
# The page content lives in index.html. Kustomize adds a hash to the
# ConfigMap name, so every change to index.html triggers a new rollout.
configMapGenerator:
  - name: web-content
    files:
      - index.html

labels:
  - pairs:
      app.kubernetes.io/part-of: gitops-lab
$patches
"@
# Write UTF-8 without BOM and with LF line endings, so Kustomize reads it cleanly.
[System.IO.File]::WriteAllText($file, ($content -replace "`r`n", "`n"))

Push-Location $root
try {
    git add apps/web/kustomization.yaml
    git diff --cached --quiet
    if ($LASTEXITCODE -eq 0) { Write-Host "Nothing changed: the app is already in state '$Name'."; return }
    if ($Name -eq 'reset') { $msg = 'Restore healthy web app' } else { $msg = "Scenario $Name" }
    git commit -m $msg
    if (-not $NoPush) {
        git push
        # Ask Argo CD to check Git now instead of waiting up to 3 minutes.
        kubectl -n argocd annotate application web argocd.argoproj.io/refresh=normal --overwrite | Out-Null
        Write-Host "`nPushed. Watch it with: .\scripts\status.ps1 -Watch" -ForegroundColor Green
    }
} finally {
    Pop-Location
}

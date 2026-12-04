# Creates the local Kubernetes cluster (1 control-plane + 1 worker) with kind.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$existing = kind get clusters 2>$null
if ($existing -contains 'gitops-lab') {
    Write-Host "Cluster 'gitops-lab' already exists. Run 99-delete-cluster.ps1 first if you want a fresh one."
} else {
    kind create cluster --config "$root\setup\kind-config.yaml"
}
kubectl config use-context kind-gitops-lab
Write-Host "`nWaiting for nodes to be Ready..."
kubectl wait --for=condition=Ready nodes --all --timeout=180s
kubectl get nodes -o wide

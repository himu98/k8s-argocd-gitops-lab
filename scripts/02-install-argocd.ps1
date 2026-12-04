# Installs Argo CD into the 'argocd' namespace and prints the admin password.
$ErrorActionPreference = 'Stop'
kubectl config use-context kind-gitops-lab
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
# Server-side apply is required: the Argo CD CRDs are too large for client-side apply.
kubectl apply -n argocd --server-side --force-conflicts -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml

Write-Host "`nWaiting for Argo CD to start (this can take 2-4 minutes the first time)..."
kubectl -n argocd rollout status deployment/argocd-server --timeout=300s
kubectl -n argocd rollout status deployment/argocd-repo-server --timeout=300s
kubectl -n argocd rollout status statefulset/argocd-application-controller --timeout=300s

$b64 = kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath="{.data.password}"
$pw = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($b64))
Write-Host "`nArgo CD is ready." -ForegroundColor Green
Write-Host "Username: admin"
Write-Host "Password: $pw"
Write-Host "`nOpen the UI: run 'kubectl port-forward svc/argocd-server -n argocd 8080:443' in a second window,"
Write-Host "then go to https://localhost:8080 (accept the self-signed certificate warning)."

# Kubernetes GitOps Lab with Argo CD

A local Kubernetes cluster on Windows where Argo CD deploys a web app straight from this GitHub repo. I built it to learn Kubernetes and Argo CD hands-on the way a support engineer would: deploy something, break it on purpose, and write down how to find and fix each failure.

**Stack:** Windows 11, Docker Desktop (WSL 2), kind, kubectl, Argo CD, Kustomize, Git/GitHub, PowerShell

```
GitHub repo (apps/web)  --->  Argo CD (argocd namespace)  --->  web app (web-demo namespace)
      ^                         polls Git, syncs, self-heals         2 nginx pods + NodePort service
      |                                                                     |
  git push                                                       http://localhost:8081
```

## What's in the repo

| Path | What it is |
|---|---|
| `setup/kind-config.yaml` | kind cluster: 1 control-plane + 1 worker, NodePort 30080 mapped to localhost:8081 |
| `apps/web/` | The app Argo CD deploys: Deployment, Service, and a Kustomize ConfigMap generator for the page |
| `apps/web/scenarios/` | Patches that break the app in specific ways |
| `argocd/web-app.yaml` | Argo CD Application with automated sync, prune and self-heal |
| `scripts/` | PowerShell scripts for setup, breaking/restoring the app, and status checks |
| `runbook/RUNBOOK.md` | Symptoms, diagnosis and fix for every failure scenario |

## 1. Install the tools (once)

Open **PowerShell as Administrator**:

```powershell
winget install -e --id Docker.DockerDesktop
winget install -e --id Kubernetes.kind
winget install -e --id Kubernetes.kubectl
winget install -e --id Git.Git
```

Then restart the PC, open Docker Desktop, accept the terms and wait until it shows **Engine running**. Docker Desktop uses WSL 2; if it asks you to install or update WSL, run `wsl --install` and restart again.

Give Docker at least 4 GB of memory: Docker Desktop > Settings > Resources (on WSL 2 this follows your system memory by default).

## 2. Put the repo on GitHub

Argo CD pulls from GitHub, so the repo has to be there and **public**.

1. Create an empty public repo named `k8s-argocd-gitops-lab` on github.com/himu98 (no README, no .gitignore).
2. In a normal PowerShell window, inside this folder:

```powershell
git init -b main
git add .
git commit -m "Initial GitOps lab"
git remote add origin https://github.com/himu98/k8s-argocd-gitops-lab.git
git push -u origin main
```

If your GitHub username or repo name is different, change `repoURL` in `argocd/web-app.yaml` before you commit.

## 3. Allow the scripts to run

Windows blocks downloaded scripts by default. Inside this folder:

```powershell
Set-ExecutionPolicy -Scope CurrentUser RemoteSigned
Get-ChildItem -Recurse .\scripts | Unblock-File
```

## 4. Build the lab

```powershell
.\scripts\00-check-tools.ps1      # all tools found, Docker running
.\scripts\01-create-cluster.ps1   # kind cluster, 2 nodes Ready
.\scripts\02-install-argocd.ps1   # Argo CD running, prints admin password
.\scripts\03-deploy-app.ps1       # Argo CD syncs the app: Synced + Healthy
```

- App: http://localhost:8081
- Argo CD UI: run `kubectl port-forward svc/argocd-server -n argocd 8080:443` in a second window, open https://localhost:8080, log in as `admin` with the printed password.

## 5. Ship a normal release

Edit `apps/web/index.html`, change `Version: v1` to `Version: v2`, then:

```powershell
git commit -am "Release v2"
git push
kubectl -n argocd annotate application web argocd.argoproj.io/refresh=normal --overwrite
.\scripts\status.ps1 -Watch
```

Kustomize gives the ConfigMap a new hashed name, so the Deployment rolls out new pods one at a time. Refresh http://localhost:8081 to see v2.

**Roll back:** `git revert HEAD` then `git push`. Argo CD's own rollback button is disabled while automated sync is on, so in a GitOps setup the rollback is a Git commit.

## 6. Break it on purpose

Each scenario is one command. It edits `apps/web/kustomization.yaml`, commits, pushes and asks Argo CD to refresh. Run `.\scripts\status.ps1 -Watch` in a second window to watch what happens, and keep the Argo CD UI open.

| # | Command | What breaks | What Argo CD shows |
|---|---|---|---|
| 01 | `.\scripts\scenario.ps1 -Name 01-bad-image-tag` | Image tag doesn't exist | Synced, Progressing then Degraded |
| 02 | `.\scripts\scenario.ps1 -Name 02-failing-readiness-probe` | Probe checks a path that returns 404 | Synced, Progressing then Degraded |
| 03 | `.\scripts\scenario.ps1 -Name 03-crashloop` | Container exits on start | Synced, Progressing then Degraded |
| 04 | `.\scripts\scenario.ps1 -Name 04-unschedulable` | Pod requests 64 CPUs | Synced, Progressing then Degraded |
| 05 | `.\scripts\scenario.ps1 -Name 05-broken-manifest` | Kustomize points at a missing file | Sync status Unknown, ComparisonError |
| 06 | `kubectl -n web-demo scale deployment web --replicas=5` | Someone changes the cluster by hand | OutOfSync, then self-heals back to 2 |
| 07 | Release v2, then `git revert` | Normal release and rollback | New revision, rolling update |

After each one: `.\scripts\scenario.ps1 -Name reset`

In scenarios 01 to 04 the site at localhost:8081 **stays up**. The Deployment uses `maxUnavailable: 0`, so the old pods keep serving until a new pod is Ready, and a new pod never becomes Ready. `progressDeadlineSeconds: 120` makes Kubernetes mark the rollout as failed after two minutes, which is when Argo CD switches to Degraded.

The full diagnosis and fix for each one is in [runbook/RUNBOOK.md](runbook/RUNBOOK.md).

## 7. Clean up

```powershell
.\scripts\99-delete-cluster.ps1
```

## Things I learned building this

- **Synced and Healthy are separate.** Argo CD can apply a manifest successfully (Synced) while the rollout fails (Degraded). A failed sync and a failed rollout are debugged in different places.
- **Argo CD checks Git every 3 minutes or so** by default. The refresh annotation (or the Refresh button) makes it check right away.
- **Self-heal undoes `kubectl` changes within seconds.** In a GitOps setup, the fix has to go into Git or it gets reverted.
- **Rollback is `git revert`** when automated sync is on, because Argo CD's own rollback is disabled in that mode.
- **A ConfigMap change alone doesn't restart pods.** Kustomize's generated hash suffix is what triggers the rollout.
- **Rolling update settings decide whether users notice.** With `maxUnavailable: 0`, every broken release in this lab failed without taking the site down.

## Screenshots

Put these in `docs/screenshots/` after you run the lab:

1. `01-argocd-healthy.png`: Argo CD app tree, Synced + Healthy
2. `02-app-v1.png`: the app at localhost:8081
3. `03-bad-image-degraded.png`: Argo CD showing Degraded with ImagePullBackOff
4. `04-comparison-error.png`: the ComparisonError from scenario 05
5. `05-self-heal.png`: OutOfSync during the manual scale, then back to Synced
6. `06-terminal-status.png`: `status.ps1` output during a scenario

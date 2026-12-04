# Runbook: web app on Argo CD

Each entry has the same parts: how to trigger it, what you see, how to find the cause, and the fix. The commands assume the app is called `web`, it runs in the `web-demo` namespace, and Argo CD is in `argocd`.

## Triage order

Work from the top down and stop at the first thing that looks wrong.

1. **Argo CD app status**: `.\scripts\status.ps1`
   - Sync = `Unknown` or a ComparisonError: Argo CD can't build the manifests. The problem is in Git. Go to scenario 05.
   - Sync = `OutOfSync` and it doesn't fix itself: something in the cluster differs from Git, or the last sync failed. Look at `status.operationState.message`.
   - Synced but `Progressing` or `Degraded`: the manifests were applied, but the rollout isn't working. Keep going.
2. **Deployment and ReplicaSets**: `kubectl -n web-demo get deploy,rs`
   - Two ReplicaSets with pods means a rollout is in progress or stuck. The new one is the problem.
3. **Pods**: `kubectl -n web-demo get pods`
   - Read the STATUS and READY columns. They point to the scenario below.
4. **Pod details and events**: `kubectl -n web-demo describe pod <pod>` and `kubectl -n web-demo get events --sort-by=.lastTimestamp`
5. **Logs**: `kubectl -n web-demo logs <pod>` and, for a restarting pod, `kubectl -n web-demo logs <pod> --previous`

Rule for every fix: change Git, not the cluster. Self-heal reverts manual changes.

---

## 01. Bad image tag (ImagePullBackOff)

**Trigger:** `.\scripts\scenario.ps1 -Name 01-bad-image-tag`

**What you see**
- Argo CD: Synced, Progressing, then Degraded after about 2 minutes.
- `kubectl get pods`: one new pod in `ErrImagePull`, then `ImagePullBackOff`. The two old pods are still `Running 1/1`.
- The site at localhost:8081 still works.

**Find the cause**
```powershell
kubectl -n web-demo describe pod <new-pod>
```
Events show `Failed to pull image "nginx:1.27.99-does-not-exist"` and a "not found" error from the registry.

**Root cause:** the release points at an image tag that was never published.

**Fix:** `.\scripts\scenario.ps1 -Name reset` (or `git revert HEAD` and push). The stuck pod is replaced and the ReplicaSet scales down.

**Prevent it:** check that the tag exists before merging (`docker manifest inspect <image:tag>`), pin tags in CI, and never use a tag that is typed by hand.

---

## 02. Failing readiness probe (Running but 0/1)

**Trigger:** `.\scripts\scenario.ps1 -Name 02-failing-readiness-probe`

**What you see**
- Argo CD: Synced, Progressing, then Degraded.
- `kubectl get pods`: the new pod is `Running` but READY is `0/1`, with no restarts.
- The site still works, served by the old pods.

**Find the cause**
```powershell
kubectl -n web-demo describe pod <new-pod>
```
Events show `Readiness probe failed: HTTP probe failed with statuscode: 404`.

Confirm it from inside the pod:
```powershell
kubectl -n web-demo exec <new-pod> -- wget -qO- -S http://localhost/healthz-missing
```
This returns 404, while `http://localhost/` returns 200.

**Root cause:** the probe checks `/healthz-missing`, which the app doesn't serve. The container is fine; Kubernetes just never sends it traffic.

**Fix:** point the probe at a path that exists (`/`), or add the health endpoint to the app. Here: `.\scripts\scenario.ps1 -Name reset`.

**Note:** Running + 0/1 + no restarts points to a readiness problem. If the restarts count goes up, it's the liveness probe or the app itself (see 03).

---

## 03. CrashLoopBackOff

**Trigger:** `.\scripts\scenario.ps1 -Name 03-crashloop`

**What you see**
- Argo CD: Synced, Progressing, then Degraded.
- `kubectl get pods`: the new pod goes `Error`, then `CrashLoopBackOff`, with RESTARTS increasing.

**Find the cause**
```powershell
kubectl -n web-demo logs <new-pod> --previous
kubectl -n web-demo describe pod <new-pod>
```
The logs show `FATAL: required setting APP_MODE is not set`. In `describe`, Last State is `Terminated`, Reason `Error`, Exit Code `1`.

**Root cause:** the app exits on start because a required setting is missing. Exit code 1 means the app itself quit. Exit code 137 would point to the container being killed, usually for memory (OOMKilled).

**Fix:** add the missing setting (env var or ConfigMap) in Git, or roll back. Here: `.\scripts\scenario.ps1 -Name reset`.

**Tip:** `--previous` matters. Without it, `kubectl logs` often shows the new container, which hasn't printed anything yet.

---

## 04. Pod stuck in Pending (unschedulable)

**Trigger:** `.\scripts\scenario.ps1 -Name 04-unschedulable`

**What you see**
- Argo CD: Synced, Progressing, then Degraded.
- `kubectl get pods`: the new pod stays `Pending` and never gets a node.

**Find the cause**
```powershell
kubectl -n web-demo describe pod <new-pod>
kubectl describe nodes | Select-String -Pattern "Allocatable" -Context 0,6
```
Events show `FailedScheduling` with `Insufficient cpu`. The pod asks for 64 CPUs, and the nodes have far less.

**Root cause:** the resource request is larger than any node can give.

**Fix:** set requests to what the app really needs (this app runs on `50m`). Here: `.\scripts\scenario.ps1 -Name reset`.

**Note:** Pending with `FailedScheduling` is a capacity or placement problem: requests, node selectors, taints, or a full cluster. It's never an image or app problem, because the container hasn't started yet.

---

## 05. Broken manifest (ComparisonError)

**Trigger:** `.\scripts\scenario.ps1 -Name 05-broken-manifest`

**What you see**
- Argo CD: Sync status `Unknown` with a red ComparisonError condition. Health usually still shows Healthy, because nothing in the cluster changed.
- `kubectl get pods`: no change at all.

**Find the cause**
```powershell
kubectl -n argocd get application web -o jsonpath="{.status.conditions[*].message}"
kubectl kustomize .\apps\web
```
Both show `accumulating resources from 'ingress.yaml'` and a "no such file" error. Running `kubectl kustomize` locally reproduces exactly what Argo CD's repo server sees.

**Root cause:** `kustomization.yaml` lists `ingress.yaml`, but the file was never committed. Argo CD can't generate manifests, so it can't compare or sync anything.

**Fix:** commit the missing file or remove the line. Here: `.\scripts\scenario.ps1 -Name reset`.

**Prevent it:** run `kubectl kustomize apps/web` before every push (or in CI). If it fails locally, Argo CD will fail the same way.

---

## 06. Manual change in the cluster (drift and self-heal)

**Trigger**
```powershell
kubectl -n web-demo scale deployment web --replicas=5
.\scripts\status.ps1 -Watch
```

**What you see:** Argo CD briefly shows OutOfSync, the extra pods start, then self-heal syncs back to the 2 replicas defined in Git within a few seconds. The extra pods are terminated.

Try it with a deletion too: `kubectl -n web-demo delete service web`. Argo CD recreates it.

**Why it matters:** with self-heal on, a hotfix made with `kubectl` is undone almost immediately. To change the cluster, change Git. If an emergency change really has to stay, turn off self-heal for the app first and put the change in Git straight after.

**See what Argo CD considers different:** in the UI, open the app and click **App Diff**.

---

## 07. Normal release and rollback

**Release:** change `Version: v1` to `Version: v2` in `apps/web/index.html`, commit, push, refresh (see README step 5).

**What you see:** Kustomize renames the ConfigMap (new hash), the Deployment gets a new pod template, and a new ReplicaSet rolls out one pod at a time. `kubectl -n web-demo rollout history deployment web` shows the new revision.

**Roll back**
```powershell
git revert HEAD
git push
kubectl -n argocd annotate application web argocd.argoproj.io/refresh=normal --overwrite
```

**Why not the Rollback button:** Argo CD disables its own rollback while automated sync is on. Otherwise the next sync would immediately re-apply what's in Git. With GitOps, Git history is the rollback history.

---

## Quick reference

| Symptom | Most likely cause | First command |
|---|---|---|
| Sync `Unknown`, ComparisonError | Manifest can't be generated | `kubectl kustomize apps/web` |
| `ErrImagePull` / `ImagePullBackOff` | Wrong image or tag, or registry auth | `kubectl describe pod` |
| `Running` but `0/1`, no restarts | Readiness probe failing | `kubectl describe pod` |
| `CrashLoopBackOff` | App exits on start | `kubectl logs --previous` |
| `Pending` | Not enough CPU/memory, or placement rules | `kubectl describe pod` (FailedScheduling) |
| OutOfSync then back to Synced on its own | Manual change reverted by self-heal | App Diff in the UI |
| Synced + Degraded | Rollout failed after a successful apply | `kubectl get rs,pods` |

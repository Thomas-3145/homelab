# Runbook — Upgrade ArgoCD

ArgoCD manages everything else but **not itself**: it is applied by hand from the
upstream manifest plus the KSOPS patches in `kubernetes/infrastructure/argocd/patches/`.
Go one minor version at a time and read the upstream upgrade notes for each.

| Date | From | To |
|---|---|---|
| 2026-12-22 | v3.3.6 | v3.4.19 |

## Steps

Run in an empty scratch directory. `REPO` is the path to this repo.

```bash
VERSION=v3.4.19
cp $REPO/kubernetes/infrastructure/argocd/patches/*.yaml .
# The upstream ConfigMap has no namespace, so the patch must not have one either
sed -i '/^  namespace: argocd$/d' argocd-cm-kustomize.yaml
curl -sfLO https://raw.githubusercontent.com/argoproj/argo-cd/$VERSION/manifests/install.yaml
cat > kustomization.yaml <<EOF
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
namespace: argocd
resources: [install.yaml]
patches:
  - path: argocd-cm-kustomize.yaml
  - path: repo-server-ksops.yaml
EOF
kubectl kustomize . > out.yaml

# Review: argocd-cm must keep oidc.config, and repo-server must keep install-ksops
kubectl diff --server-side --force-conflicts --field-manager=kubectl -f out.yaml

velero backup create pre-argocd --from-schedule daily-cluster   # wait for Completed
kubectl apply --server-side --force-conflicts --field-manager=kubectl -f out.yaml
kubectl rollout status -n argocd deploy/argocd-repo-server
kubectl get applications -n argocd   # all Synced/Healthy
```

Then log in at https://argocd.3145.blog through Authentik. To roll back, repeat with
the previous `VERSION`.

## Before v3.5

v3.5 renders charts with Helm 4, which can put apps `OutOfSync`; upstream names the Loki
chart. Compare `helm template` output from Helm 3 and Helm 4 for each chart first.

# Commit Guide

## Format

```
type(scope): description
```

## Types

| Type | When |
|------|------|
| `feat` | New functionality |
| `fix` | Bug fix |
| `docs` | Documentation only |
| `refactor` | Code change, no new feature or fix |
| `chore` | Maintenance, deps, config |
| `ci` | CI/CD changes |
| `test` | Adding or updating tests |

Add `!` after type for breaking changes: `feat!:`

## Scopes

Use the area you're changing: `terraform`, `ansible`, `k3s`, `argocd`, `homepage`, etc.
Scope is optional but recommended.

## Examples

```bash
feat(terraform): add monitoring VM
fix(ansible): correct DNS resolver config
test(terraform): add validation for VM config
docs: update roadmap with phase 4
refactor: rename .yml files to .yaml
chore(deps): bump ingress-nginx to 4.12
ci: add gitleaks to the lint workflow
feat!: migrate from Traefik to ingress-nginx
```

## What happens on push

1. GitHub Actions runs `.github/workflows/lint.yaml`: Terraform, yamllint, ansible-lint, kubeconform, Kustomize render, gitleaks and Trivy
2. ArgoCD syncs changes under `kubernetes/` to the cluster — it does not wait for CI

There are no automated releases; semantic-release was removed.

## Pre-commit hooks

Hooks run automatically on every commit:
- **Commit message** — must follow conventional commits format
- **Trailing whitespace** — auto-fixed
- **End of file** — ensures newline at end
- **YAML lint** — validates YAML files
- **Terraform fmt** — auto-formats .tf files
- **Gitleaks** — blocks secrets
- **Kustomize render** — builds and schema-checks every overlay when `kubernetes/` changes
- **Ansible lint** — runs when `ansible/` changes

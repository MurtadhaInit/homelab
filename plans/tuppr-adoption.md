# tuppr Adoption (GitOps-driven Talos and Kubernetes upgrades)

Move Talos OS and Kubernetes upgrades from hand-run `talosctl upgrade` /
`talosctl upgrade-k8s` loops to [tuppr](https://github.com/home-operations/tuppr):
a controller that reconciles a declared target version (`TalosUpgrade`,
`KubernetesUpgrade` CRs, delivered by Flux) into a health-gated, node-by-node
rollout.

## Rationale

- Upgrades today follow the runbook in `docs/upgrade.md` by hand. The node loop,
  the `talosctl health` checks and the Longhorn `healthy` wait between workers are
  all manual and easy to skip.
- tuppr checks the same things automatically before every node: Node `Ready`,
  Talos `MachineStatus` running, and etcd with one healthy voting member per
  control plane. It upgrades control planes strictly one at a time. CEL health
  checks on any object, such as Longhorn volumes, cover the rest.
- The target version becomes a line in git: reviewable, revertible, and bumpable
  by Renovate.
- It's the common pattern in the Talos homelab community (home-operations), so
  it's worth learning in its own right.

## Goals

1. A Talos or Kubernetes upgrade is a one-line commit; Flux and tuppr do the rest.
2. No node reboots while any Longhorn volume is degraded.
3. OpenTofu and tuppr never fight over versions: one clear owner per value, and
   a documented order of operations.
4. `talosctl` stays the documented break-glass path for when the cluster can't
   run tuppr.

## Non-goals

- Config contract bumps stay a manual OpenTofu migration (`docs/upgrade.md`).
- Cilium and Longhorn upgrades are unchanged (HelmRelease / `helm_release` bumps).

## Current State

```
OpenTofu (Terraform-OpenTofu/)
├── var.talos_version (v1.14.7)  → boot image for new VMs + `talos_upgrade_image` output
├── var.k8s_version   (v1.36.7)  → component images in the generated machine config
└── talos_machine_configuration_apply → pushes config to all 5 nodes

Nodes: talos-cp-{1,2,3} (.60-.62), talos-worker-{1,2} (.70-.71), Talos v1.14.7, k8s v1.36.7
├── running schematic: 1c9db06… (nocloud, qemu-guest-agent, amd/intel-ucode, iscsi-tools, util-linux-tools)
└── UnattendedInstallConfig.installer.image:
      factory.talos.dev/metal-installer/376567988ad3…:v1.14.0   ← contract default, wrong (see Phase 1)

Flux: infrastructure-controllers → infrastructure-configs (dependsOn, wait: true)
Alertmanager: kube-prometheus-stack-alertmanager.monitoring.svc:9093
```

## Version ownership (the design decision)

| Value                  | Owner                                   | Why                                                    |
| ---------------------- | --------------------------------------- | ------------------------------------------------------ |
| Running Talos version  | `TalosUpgrade` (Flux)                   | Orchestrated rollout                                   |
| `var.talos_version`    | OpenTofu, kept equal to `TalosUpgrade`  | Boot image + install image for **new** nodes           |
| Running k8s version    | `KubernetesUpgrade` (Flux)              | Orchestrated rollout                                   |
| `var.k8s_version`      | OpenTofu, kept equal to `KubernetesUpgrade` | It's baked into the generated machine config       |
| Config contract        | OpenTofu only                           | Deliberate migration, never automated                  |

The hazard is `k8s_version`. A `tofu apply` with a **newer** value pushes the new
component images to every node at once, outside tuppr's ordering. An **older**
value rolls the cluster back. Rule: bump both in the same commit, let tuppr
finish, *then* `tofu apply` (it should then change nothing on the nodes; check
with the dry-run recipe in `docs/upgrade.md`). `talos_version` has no such
hazard: the generated config doesn't depend on it.

## Plan

### Phase 1 — Fix the install image in the machine config (OpenTofu)

Worth doing regardless of tuppr. Every node's `UnattendedInstallConfig.installer.image`
is the contract default (the plain metal installer, empty schematic, `v1.14.0`),
while the nodes run our nocloud schematic:

- tuppr derives each node's upgrade image by version-swapping that field, and
  refuses (its "safety net") when the running schematic isn't in it.
- A bare `talosctl upgrade` without `--image` installs that image today, which drops
  `iscsi-tools` and breaks Longhorn.

Add a patch to **both** roles in `talos.tf`, pointing it at our installer:

```hcl
yamlencode({
  apiVersion = "v1alpha1"
  kind       = "UnattendedInstallConfig"
  installer  = { image = data.talos_image_factory_urls.this.urls.installer }
}),
```

Before writing it, verify that a partial `UnattendedInstallConfig` patch merges
with the generated document rather than replacing it, so `provisioning.diskSelector`
survives.

Side effect: the generated config now depends on `talos_version`, so every Talos
bump shows 5 config updates in `tofu plan` (no reboot). That's intended: the
install image follows the release.

Verify:

```nu
tofu -chdir=Terraform-OpenTofu plan  # 5 × talos_machine_configuration_apply, nothing else
# dry-run each node per docs/upgrade.md "Previewing a machine config change":
# expect only the installer image diff, applied without a reboot
tofu -chdir=Terraform-OpenTofu apply
talosctl -n 10.20.30.70 get mc -o yaml | lines | where $it =~ 'nocloud-installer'
```

### Phase 2 — Grant tuppr Talos API access (OpenTofu)

Add to the **control plane** patches in `talos.tf` (the v1.14 replacement for
`machine.features.kubernetesTalosAPIAccess`):

```hcl
# Lets tuppr (namespace system-upgrade) drive upgrades over the Talos API.
# os:admin can reboot, reset and wipe nodes: keep that namespace locked down.
yamlencode({
  apiVersion                  = "v1alpha1"
  kind                        = "KubeTalosAPIAccessConfig"
  allowedRoles                = ["os:admin"]
  allowedKubernetesNamespaces = ["system-upgrade"]
}),
```

Talos only accepts this document on control planes, though tuppr's docs say
"every node". Start with control planes only; revisit only if upgrade Jobs fail
to authenticate.

This must land **before** Phase 3. The chart creates a `talos.dev/v1alpha1`
ServiceAccount, whose CRD only exists once the feature is on.

Verify:

```nu
kubectl get crd serviceaccounts.talos.dev
```

### Phase 3 — Install tuppr (Flux)

`k8s/infrastructure/controllers/tuppr.yaml`, following `reloader.yaml`'s shape:

- `Namespace` `system-upgrade`, PodSecurity `restricted`. The chart's pods are
  non-root with seccomp `RuntimeDefault`; check the upgrade and hook Jobs also pass.
- `OCIRepository` `url: oci://ghcr.io/home-operations/charts/tuppr`, `ref.tag`
  `0.5.14` (latest at time of writing; re-check)
- `HelmRelease` `tuppr` with `chartRef` to that `OCIRepository`
  - `install.crds: Create`, `upgrade.crds: CreateReplace` (the CRDs ship in the
    chart's `crds/` directory).
  - `rbac.healthCheckRules`: narrow the default (read **everything**, Secrets
    included) to the kinds our health checks use: `nodes`, and `volumes` in
    `longhorn.io`.
  - `silences.enabled: true`,
    `silences.alertmanager.address: http://kube-prometheus-stack-alertmanager.monitoring.svc:9093`
  - `monitoring.serviceMonitor.enabled: true`,
    `monitoring.prometheusRule.enabled: true`,
    `monitoring.dashboards.enabled: true` with the Grafana sidecar label
    (`grafana_dashboard: "1"`).
  - Resource requests in line with the other controllers (check actual usage after a week).

The webhook's TLS Secret is rendered by the chart itself (no cert-manager needed);
confirm that it survives Flux reconciles without being regenerated each time.

Add it to `k8s/infrastructure/controllers/kustomization.yaml`.

Verify:

```nu
flux -n system-upgrade get helmreleases tuppr
kubectl -n system-upgrade get pods
kubectl -n system-upgrade get secrets  # the Talos-generated <name>-talosconfig Secret exists
```

### Phase 4 — Declare the upgrades (Flux)

`k8s/infrastructure/configs/talos-upgrades.yaml` (configs depend on controllers,
so the CRDs exist first):

```yaml
apiVersion: tuppr.home-operations.com/v1alpha1
kind: TalosUpgrade
metadata:
  name: cluster
spec:
  talos:
    # Keep equal to var.talos_version in Terraform-OpenTofu/variables.tf.
    version: v1.14.7
  policy:
    # Longhorn volumes detach before the reboot, so pods don't hit Multi-Attach
    # when they reschedule.
    waitForVolumeDetach: true
  healthChecks:
    # Detached volumes report robustness "unknown", so only gate on attached ones.
    - apiVersion: longhorn.io/v1beta2
      kind: Volume
      namespace: longhorn-system
      expr: status.state != "attached" || status.robustness == "healthy"
      description: attached Longhorn volumes healthy
  silences:
    - matchers:
        - name: alertname
          value: ^(KubeNodeNotReady|KubeNodeUnreachable|TargetDown|KubeDaemonSetRolloutStuck|etcdMembersDown|etcdInsufficientMembers)$
          matchType: "=~"
---
apiVersion: tuppr.home-operations.com/v1alpha1
kind: KubernetesUpgrade
metadata:
  name: kubernetes
spec:
  kubernetes:
    # Keep equal to var.k8s_version: a tofu apply with a different value
    # re-pushes component images outside tuppr's ordering.
    version: v1.36.7
```

Things to verify while writing:
- The exact CEL semantics for a check without `name`/`labelSelector`: does it
  evaluate every object of the kind in the namespace, the way the docs' `Node`
  example does?
- The alert names in `silences` against the rules kube-prometheus-stack
  actually ships (list them with the Grafana MCP or `kubectl get prometheusrules -A`).
- Maintenance window: probably none at first; consider one (e.g. weekend night)
  once Renovate opens PRs.

Both CRs are created **at the versions the cluster already runs**, so the first
reconcile is a no-op. That's the safe smoke test.

Verify:

```nu
kubectl get talosupgrade,kubernetesupgrade
kubectl describe talosupgrade cluster  # HealthChecksPassed event, phase Completed, nothing upgraded
```

### Phase 5 — First real run

The next Talos patch release (or a deliberate extension change) is the first real
test. Watch it end to end:

```nu
kubectl get talosupgrade cluster -w
kubectl -n system-upgrade get jobs -w
kubectl -n longhorn-system get volumes.longhorn.io -o json | from json | get items | select metadata.name status.state status.robustness
```

Expected order: the node running the tuppr controller first, then by name
(cp-1, cp-2, cp-3, worker-1, worker-2), control planes one at a time.

### Phase 6 — Renovate (optional, after a successful manual run)

- Add `# renovate: datasource=docker depName=ghcr.io/siderolabs/talos` (and
  `…/kubelet`) comments to both CRs **and** to `talos_version` / `k8s_version` in
  `variables.tf`.
- `renovate.json`: a regex `customManagers` entry matching those comments in
  `k8s/**/*.yaml` and `Terraform-OpenTofu/*.tf`, plus `packageRules` that:
  - group the CR and the variable into one PR, so both values move together;
  - set `separateMinorPatch` and `separateMajorMinor`, so each PR is one supported hop.
- The `tofu apply` after merge stays manual (see Version ownership).

### Phase 7 — Docs

- `docs/upgrade.md`: rewrite "Talos Upgrade" and "Kubernetes Upgrade" around the CRs:
  bump in git → watch → `tofu apply`. Keep the `talosctl` loops as a
  "Break-glass" subsection, with explicit `--image` (Phase 1 makes the default safe
  too). Update "Who owns what".
- `docs/decisions.md`: entry for adopting tuppr, the version ownership split, and
  the `os:admin` trade-off.
- `README.md`: add tuppr to the architecture overview if controllers are listed there.

## Risks

- **`os:admin` from inside the cluster.** Anything that can run a pod or read a
  Secret in `system-upgrade` can reboot or wipe nodes. Mitigations: PodSecurity
  `restricted`, no other workloads there, and narrowed `healthCheckRules`.
- **tuppr depends on a working cluster.** When the cluster is broken, use the
  break-glass `talosctl` path.
- **No enforced minor-by-minor path.** The webhook rejects jumps Talos can't upgrade
  straight to, but stepping through each minor is still on us (Renovate's
  `separateMinorPatch` helps).
- **Two-step Kubernetes bumps** (merge, then `tofu apply`). If the order is
  forgotten, the config dry-run catches the drift before it's pushed.

## Rollback

- Delete the CRs (stops any further node upgrades; an in-flight node finishes).
- Remove `tuppr.yaml` from the controllers kustomization (Flux prunes it).
- Revert the `KubeTalosAPIAccessConfig` patch and `tofu apply`.
- Keep the Phase 1 install image fix: it's correct regardless.

# Infrastructure Upgrade Guide

## Renovate

Renovate ([config](../renovate.json)) opens update PRs weekly (Monday before 4am UTC) and lists
everything pending on the Dependency Dashboard issue. Majors only get a PR once approved there.
Squash-merge PRs; closing one skips that version.

Updates that need the same step after merging share one PR:

| PR | After merging |
| --- | --- |
| `k8s/` images and charts (one PR each) | Nothing: Flux deploys it. Check it goes healthy. |
| kube-prometheus-stack (+ its CRDs chart) | Same as above. Before merging, check the CRDs chart is on the operator version the new stack ships. |
| Flux (operator chart + FluxInstance minor) | Same as above. Before merging, check the operator's release notes support that Flux minor. |
| Karakeep (app + Chrome image) | Same as above. Before merging, set Meilisearch in `meilisearch.yaml` (on the PR branch) to the version Karakeep's `docker/docker-compose.yml` ships at that release. |
| OpenTofu (providers, modules) | `just deploy-plan`, then `just deploy-apply` |
| Cilium (own PR) | Follow [Cilium Upgrade](#cilium-upgrade) instead of a plain apply. |
| Gateway API CRDs (own PR) | Merge only when the running Cilium supports that version. |
| Ansible toolchain (collections + Python deps) | See [Ansible toolchain](#ansible-toolchain) |
| Docker host (Arcane, Dozzle images) | Re-run `ansible/playbooks/ubuntu-docker.yaml` |
| mise tools | `mise install` |
| Lock file maintenance | `uv sync`; for `flake.lock`, `just nix-hashes` then `just nix-deploy` |

- Patch and digest updates under `k8s/apps/` automerge 3 days after release.
- Prowlarr versions wait for approval on the Dependency Dashboard, since its image also tags beta
  builds: approve only ones marked stable on [its releases](https://github.com/Prowlarr/Prowlarr/releases).
- Not handled by Renovate: `kubectl`/`talosctl` (bumped with the cluster), Talos and Kubernetes,
  Meilisearch (bumped with Karakeep), and Caddy's plugin pin in `Nix/modules/caddy.nix`.

### Handling a PR

1. Read the review comment ([workflow](../.github/workflows/renovate-review.yml)).
2. If the PR has a manual step, preview it from the PR branch with `gh pr checkout <number>` then `just deploy-plan` for instance (OpenTofu).
3. Squash-merge on GitHub.
   - For `k8s/` PRs that's it: Flux deploys the merge, so check it goes healthy.
   - Otherwise switch back to `main`, pull, and run the step there, so what's applied matches `main`.
4. If it breaks, revert with `gh pr revert <number>` and merge the revert PR (then re-run the step
   for non-`k8s/` PRs).

## Updating skills

- `bunx skills list` to show which skills are installed at the project level.
- `bunx skills update` to update skills.

## Ansible toolchain

The collections (pinned in `ansible/requirements.yml`) each declare the `ansible-core` versions
they support (`requires_ansible`, on their Galaxy page). The `ansible-core` bounds in
`pyproject.toml` follow those declarations, so both move in the same Renovate PR rather than drift.

1. Before merging, check every bumped collection's `requires_ansible` against the `ansible-core`
   bounds. If they disagree, fix the bounds on the PR branch.
2. After merging, install what the PR pinned:

   ```nu
   uv sync
   ansible-galaxy collection install --upgrade -r ansible/requirements.yml
   ```

The weekly lock file maintenance PR refreshes `uv.lock` within those bounds (what `uv lock
--upgrade` does by hand). After merging it, only `uv sync` is needed.

## Talos Upgrade

### Who owns what

- **OpenTofu** generates the machine config and stages the boot image for *new* VMs. It doesn't
  upgrades a running node (`ignore_changes` on the Talos VMs' source image).
- **`talosctl upgrade`** replaces the OS on a running node from an installer image.
- Two variables in OpenTofu's `variables.tf`:
  - `talos_version`: the release the nodes run (the source image). Bumped on every upgrade.
  - `talos_config_contract`: the format and defaults of the generated config. Left alone during
    upgrades; bumping it is a separate migration (see below).

### Rules

- Step through every minor release, landing on its latest patch (e.g. `v1.12.12 →
  v1.13.13 → v1.14.7`). Upgrades are only tested between adjacent minors.
- Each release on the path must support the running Kubernetes version (Talos support matrix).
  Upgrade Talos first, Kubernetes afterwards.
- Read the release notes and the "Before/After upgrade to vX" sections of the Talos upgrade docs
  for every minor on the path.
- One node at a time: control planes first, then workers.

### Pre-flight

1. Bump `talosctl` in `mise.toml` to the target minor.
2. Cluster healthy and an `etcd` snapshot taken. The snapshot contains the cluster's Secrets (it's sensitive).

   ```nu
   talosctl -n 10.20.30.60 health
   talosctl -n 10.20.30.60 etcd snapshot $"($nu.home-dir)/Downloads/etcd-(date now | format date '%F').snapshot"
   ```

3. All Longhorn volumes `healthy`:

   ```nu
   kubectl -n longhorn-system get volumes.longhorn.io -o json | from json | get items | select metadata.name status.robustness
   ```

4. Room for a ~0.3 GB boot image on the Proxmox nodes' configured image storage.

### Steps

1. Set `talos_version` to the **final** target and `tofu apply`. The plan should only replace
   both `proxmox_download_file.talos_image` (new boot image per host), change the
   `talos_upgrade_image` output, and update the schematic if extensions changed. Stop if a VM or `talos_machine_configuration_apply`
   shows up.
2. For each hop, upgrade every node to the latest patch of that minor. The schematic ID doesn't
   depend on the version, so intermediate hops reuse the installer with a different tag:

   ```nu
   let installer = (tofu -chdir=Terraform-OpenTofu output -raw talos_upgrade_image | split row ':' | first)
   let image = $"($installer):v1.13.13"

   talosctl -n 10.20.30.60 upgrade --image $image  # drains, reboots, waits, uncordons
   talosctl -n 10.20.30.60 health                  # whole cluster healthy before the next node
   # repeat for .61, .62, then .70, .71
   ```

   Between workers, wait for every Longhorn volume to be `healthy` again (pre-flight step 3).
   Draining one of the two workers moves its pods onto the other and degrades its Longhorn
   replicas until they rebuild.
3. After each hop, confirm every node is on the new release and the same schematic:

   ```nu
   kubectl get nodes -o wide
   talosctl get extensions
   ```

### Changing extensions

Edit the `exact_filters` names in `vm-talos.tf` and `tofu apply`: a new schematic and boot images,
but no node changes. Then roll every node through `talosctl upgrade` (steps 2 and 3 above) to the
**same** release with the new installer image: `tofu -chdir=Terraform-OpenTofu output -raw talos_upgrade_image`.

### Bumping the config contract

A deliberate config migration, done on its own and never alongside an OS upgrade. Newer
contracts generate new documents and defaults.

1. Set `talos_config_contract`, and dry-run the planned config against every node (see below).
2. `tofu plan` passing proves nothing here, e.g. a node rejects a config that sets a deprecated
   `v1alpha1` field next to its replacement document, so check what new documents the new contract generates. Review new defaults and opt out with a config patch where needed.
3. `tofu apply`.
4. Reboot the nodes one at a time (drain first, control planes first, mind Longhorn volumes) if a new setting only
   applies at boot.

### Previewing a machine config change

`tofu plan` hides the config (it's sensitive). To see the diff each node would get and whether it
reboots, dry-run the planned config against the nodes. This takes the config from a saved plan:
`tofu console` would show the config in state, without the pending edits.

```nu
let plan = (mktemp -t tfplan.XXXXXX)
tofu -chdir=Terraform-OpenTofu plan -out $plan
tofu -chdir=Terraform-OpenTofu show -json $plan | from json | get resource_changes
| where type == talos_machine_configuration_apply
| each {|r|
    let f = (mktemp -t mc.XXXXXX.yaml)
    $r.change.after.machine_configuration | save -f $f  # role config + per-node patches
    print $"=== ($r.index)"
    talosctl -n $r.change.after.node apply-config --dry-run -f $f
    rm $f
  }
rm $plan  # both hold cluster secrets
```

## Cilium Upgrade

1. Go one minor at a time. First move to the latest patch of the current minor (`tofu apply`),
   then to the latest patch of the next one. Read the target minor's "Upgrade Notes" in
   Cilium's upgrade guide.
2. Bump the Gateway API CRDs first, to the version the target Cilium release documents (its
   Gateway API install page). Newer CRDs keep serving the older API versions, so the running
   Cilium is unaffected. This is in `gateway-api-crds.yaml` (Flux).
3. Run the pre-flight check, which pre-pulls the new image on every node and validates the
   CiliumNetworkPolicies. It creates resources outside GitOps, so delete them afterwards:

   ```nu
   let preflight = (helm template cilium cilium --repo https://helm.cilium.io/ --version 1.20.5 --namespace kube-system --set preflight.enabled=true --set agent=false --set operator.enabled=false --set k8sServiceHost=localhost --set k8sServicePort=7445)
   $preflight | kubectl create -f -
   kubectl -n kube-system get daemonset cilium cilium-pre-flight-check  # same READY count
   kubectl -n kube-system get deployment cilium-pre-flight-check        # 1/1
   $preflight | kubectl delete -f -
   ```

4. Bump `version` (`helm_release.cilium` in `talos.tf`) and `tofu apply`. Leave `upgradeCompatibility` alone. Then verify:

   ```nu
   kubectl -n kube-system rollout status daemonset/cilium
   kubectl get gateway -A  # PROGRAMMED True
   ```

   To roll back, revert `version` and `tofu apply`.

## Kubernetes Upgrade

Done separately, after any Talos upgrade, one minor at a time to its latest patch.

1. Check compatibility of the target version: the Talos support matrix, Cilium's Kubernetes
   compatibility page, and Longhorn's. Upgrade those first where needed (see Cilium Upgrade).
2. Run the upgrade (pre-pulls images, checks for removed APIs, then rolls the control plane
   components and kubelets node by node):

   ```nu
   talosctl -n 10.20.30.60 upgrade-k8s --to 1.36.7 --dry-run
   talosctl -n 10.20.30.60 upgrade-k8s --to 1.36.7
   ```

3. Straight after, set `k8s_version` to the same version and bump `kubectl` in `mise.toml`.
   `k8s_version` sets the component images in the generated config, so a `tofu apply` before it
   is bumped rolls the control plane back.

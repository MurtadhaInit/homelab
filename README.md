# Home Infrastructure

> A declarative, GitOps-driven homelab on Proxmox, Talos Linux, NixOS, and Kubernetes.

[![Kubernetes](https://img.shields.io/badge/dynamic/regex?url=https%3A%2F%2Fraw.githubusercontent.com%2FMurtadhaInit%2Fhomelab%2Fmain%2FTerraform-OpenTofu%2Fvariables.tf&search=variable+%22k8s_version%22%5B%5Cs%5CS%5D%2A%3Fdefault%5Cs%2A%3D%5Cs%2A%22%28%5B%5E%22%5D%2B%29%22&replace=%241&label=Kubernetes&color=326CE5&logo=kubernetes&style=for-the-badge&logoColor=white)](https://kubernetes.io)
[![Talos Linux](https://img.shields.io/badge/dynamic/regex?url=https%3A%2F%2Fraw.githubusercontent.com%2FMurtadhaInit%2Fhomelab%2Fmain%2FTerraform-OpenTofu%2Fvariables.tf&search=variable+%22talos_version%22%5B%5Cs%5CS%5D%2A%3Fdefault%5Cs%2A%3D%5Cs%2A%22%28%5B%5E%22%5D%2B%29%22&replace=%241&label=Talos+Linux&color=FF7300&logo=talos&style=for-the-badge&logoColor=white)](https://www.talos.dev)
[![Flux](https://img.shields.io/badge/dynamic/yaml?url=https%3A%2F%2Fraw.githubusercontent.com%2FMurtadhaInit%2Fhomelab%2Fmain%2Fk8s%2Fclusters%2Fhomelab%2Fflux-system%2Fflux-instance.yaml&query=%24.spec.distribution.version&label=Flux&color=5468FF&logo=flux&style=for-the-badge&logoColor=white)](https://fluxcd.io)
[![Nix Flakes](https://img.shields.io/badge/Nix-Flakes-5277C3?style=for-the-badge&logo=nixos&logoColor=white)](https://nixos.org)

This repo is primarily intended to give you inspiration and ideas on how to deploy
applications and services in your homelab using either the Nix or Kubernetes ecosystem,
while also showcasing various explorations into self-hosting technologies and approaches.

<p align="center">
  <img src="./docs/architecture.svg" alt="Architecture diagram"/>
</p>

## Table of Contents

- [Home Infrastructure](#home-infrastructure)
  - [Table of Contents](#table-of-contents)
  - [Overview](#overview)
  - [Quick Start](#quick-start)
  - [Design and Implementation](#design-and-implementation)
    - [Workflow](#workflow)
    - [Nix](#nix)
    - [Kubernetes](#kubernetes)
    - [Networking](#networking)
    - [Storage](#storage)
    - [Observability](#observability)
    - [Agentic GitOps, observability, and troubleshooting](#agentic-gitops-observability-and-troubleshooting)
  - [Services](#services)
  - [Roadmap](#roadmap)
  - [License](#license)

## Overview

This is essentially a collection of various IaC files, scripts, and guides whose
primary goal is to declaratively define and document all my home infrastructure
and self-hosted services, as well as to provide the ability to bootstrap everything
from scratch in the least amount of time and with minimal manual setup. The
observability stack gradually introduced aims to keep the infrastructure and services
continuously reliable.

See the overall [aims and motivation](./docs/aims-motivation.md) behind this project
for more details.

## Quick Start

To get started you need `mise` and `just` installed. Then executing the `just` command
anywhere inside the repo will show all the available recipes. This includes a
step-by-step numbered sequence for getting the infrastructure up and running. E.g.,
`just bootstrap` will take care of installing all the required CLIs locally through
`mise`.

Common utility commands for deployment (which are likely to be triggered more frequently)
are grouped together per the respective platform (e.g., Kubernetes vs. Nix).

Updates for tools, dependencies, and services are largely handled by Renovate and more nuanced or complex upgrades (like those of the k8s cluster) are documented in the [upgrade guide](./docs/upgrade.md).

## Design and Implementation

This is an ever-evolving design which has gone through major changes over time.
The approaches and technologies employed here are constantly changing. Some of these
technologies include:

<table>
  <tr>
    <td align="center" width="110"><img height="40" alt="Proxmox" src="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/svg/proxmox.svg"/><br/><sub>Proxmox</sub></td>
    <td align="center" width="110"><img height="40" alt="Talos" src="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/svg/talos.svg"/><br/><sub>Talos</sub></td>
    <td align="center" width="110"><img height="40" alt="NixOS" src="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/svg/nixos.svg"/><br/><sub>NixOS</sub></td>
    <td align="center" width="110"><img height="40" alt="Docker" src="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/svg/docker-engine.svg"/><br/><sub>Docker</sub></td>
    <td align="center" width="110"><img height="40" alt="Kubernetes" src="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/svg/kubernetes.svg"/><br/><sub>Kubernetes</sub></td>
    <td align="center" width="110"><img height="40" alt="Cilium" src="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/svg/cilium.svg"/><br/><sub>Cilium</sub></td>
  </tr>
  <tr>
    <td align="center" width="110"><img height="40" alt="Flux" src="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/svg/flux-cd.svg"/><br/><sub>Flux</sub></td>
    <td align="center" width="110"><img height="40" alt="Helm" src="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/svg/helm.svg"/><br/><sub>Helm</sub></td>
    <td align="center" width="110"><img height="40" alt="cert-manager" src="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/svg/cert-manager.svg"/><br/><sub>cert-manager</sub></td>
    <td align="center" width="110"><img height="40" alt="Longhorn" src="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/svg/longhorn.svg"/><br/><sub>Longhorn</sub></td>
    <td align="center" width="110"><img height="40" alt="OpenTofu" src="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/svg/opentofu.svg"/><br/><sub>OpenTofu</sub></td>
    <td align="center" width="110"><img height="40" alt="Ansible" src="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/svg/ansible.svg"/><br/><sub>Ansible</sub></td>
  </tr>
  <tr>
    <td align="center" width="110"><img height="40" alt="AdGuard Home" src="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/svg/adguard-home.svg"/><br/><sub>AdGuard Home</sub></td>
    <td align="center" width="110"><img height="40" alt="Grafana" src="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/svg/grafana.svg"/><br/><sub>Grafana</sub></td>
    <td align="center" width="110"><img height="40" alt="Prometheus" src="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/svg/prometheus.svg"/><br/><sub>Prometheus</sub></td>
    <td align="center" width="110"><img height="40" alt="VictoriaLogs" src="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/svg/victorialogs.svg"/><br/><sub>VictoriaLogs</sub></td>
    <td align="center" width="110"><img height="40" alt="Uptime Kuma" src="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/svg/uptime-kuma.svg"/><br/><sub>Uptime Kuma</sub></td>
    <td align="center" width="110"><img height="40" alt="Cloudflare" src="https://cdn.jsdelivr.net/gh/selfhst/icons@main/svg/cloudflare.svg"/><br/><sub>Cloudflare</sub></td>
  </tr>
  <tr>
    <td align="center" width="110"><img height="40" alt="SOPS" src="https://cdn.jsdelivr.net/gh/cncf/artwork@main/projects/sops/icon/color/sops-icon-color.svg"/><br/><sub>SOPS</sub></td>
    <td align="center" width="110"><img height="40" alt="Reloader" src="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/svg/reloader.svg"/><br/><sub>Reloader</sub></td>
    <td align="center" width="110"><img height="40" alt="OpenTelemetry" src="https://cdn.jsdelivr.net/gh/cncf/artwork@main/projects/opentelemetry/icon/color/opentelemetry-icon-color.svg"/><br/><sub>OpenTelemetry</sub></td>
    <td align="center" width="110"><img height="40" alt="UniFi" src="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/svg/unifi.svg"/><br/><sub>UniFi</sub></td>
    <td align="center" width="110"><picture><source media="(prefers-color-scheme: dark)" srcset="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/svg/tailscale-light.svg"/><img height="40" alt="Tailscale" src="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/svg/tailscale.svg"/></picture><br/><sub>Tailscale</sub></td>
  </tr>
</table>

> [!TIP]
> For the rationale behind each of these choices (and the associated trade-offs),
> see the [technical decisions doc](docs/decisions.md). It also includes a
> timestamped log of design decisions taken over the project's lifetime.

My approach here is to establish a stable foundation to build upon, which is
why my Hypervisor layer (Proxmox) is kept intentionally minimal in terms of adjustments:
I don't cluster nodes nor use HA or Ceph storage, and there are only a few changes
applied to Proxmox hosts, mainly focusing on baseline hardening and basic configuration
(SSH access, instrumentation, storage setup, etc). Instead, I defer things like
HA further up the stack into my k8s cluster where I also make use of a distributed
storage system like Longhorn for data availability and resilience.

Some of the services I self-host are installed on a NixOS LXC container on the Proxmox
host, while others are running containerised on my k8s cluster.

The advantage of deploying NixOS services is that they mostly "just work" and
most configurations are fully declarative including those of the host itself.
However, this also comes down to the availability of high quality NixOS modules,
the number of options they expose, the reliability at which those configurations
are deterministically applied, how often the modules get updated, and how soon
those updates get merged into `nixpkgs`.

For my local DNS solution (AdGuard Home), it's easier to define all the configurations,
including DNS re-writes, filtering lists, and even login credentials (via `agenix`)
in one hand-crafted NixOS module file that wraps the AdGuard system service and
which can simply be toggled on or off for any host type. Additionally, the
"off" here means the service is gone, binaries are unlinked, and even the firewall
ports previously open are now closed. This makes it trivially easy to deploy
a failover AdGuard instance on another physical machine with identical and perfectly
synced configurations without requiring support for DNS server clustering feature.

This NixOS idempotency can be contrasted with a tool like Ansible operating on a
generic Linux distribution, which can't be considered _truly_ declarative nor
_fully_ idempotent out of the box. E.g., removing a task to install a service from
a playbook and re-running that playbook against the same target machine won't
remove that service. You still have to manually SSH in and uninstall it yourself.

This NixOS workflow is made easier here due to `deploy-rs` and its many niceties,
like being able to revert to the previous working revision automatically when a
deployment fails, preventing downtime and service disruption.

For everything else, I prefer the GitOps approach for declaratively defining and
continuously deploying my k8s workloads via Flux (as Helm releases or as handwritten
manifests). Often times, this is the preferred route since most application
developers maintain their own Docker images while most projects don't have an official
Nix flake and many others in `nixpkgs` are not regularly updated or maintained.
With the official images there is no 3rd party involved, no separate re-packaging
process, and image tags are updated as often as the app itself is updated or released.

Finally, Docker (installed and configured on the Ubuntu VM through Ansible)
serves as the testing playground for new applications: I use the `compose` content
from the app's documentation for a new project in Arcane, make a few adjustments,
then deploy the app from the Arcane Web UI right away. Once satisfied, and if I've
decided to keep the app, I translate that `compose` file into appropriate kubernetes
primitives then commit the resulting manifests to deploy the app on my cluster
and delete the Arcane project afterwards.

### Workflow

```mermaid
flowchart TD
    A[Install Proxmox<br/>on bare metal] --> B[Generate SSH keys<br/>+ bootstrap Proxmox access]
    B --> C[Configure Proxmox hosts<br/>with Ansible playbooks]
    C --> D[Provision VMs/LXCs<br/>+ Talos cluster<br/>via OpenTofu]
    D --> E[Baseline-configure<br/>VMs/LXCs with Ansible]
    E --> F1[Nix path:<br/>deploy-rs + Flake]
    E --> F2[Kubernetes path:<br/>Flux + Helm/manifests]
```

<details>
<summary><strong>Detailed steps</strong></summary>

1. After installing Proxmox on bare metal, we start first by generating an SSH key
   pair on the current workstation and then supplying the public key to the Proxmox
   root user. This prepares the Proxmox hosts for configuration management tools
   by bootstrapping access to the hypervisor layer.
   - Everything is done through consecutive `justfile` recipes.
   - A particular location for the generated keys is assumed (see the `justfile`).
2. We can then configure Proxmox hosts with Ansible playbooks.
   - One general playbook will perform basic hardening and preparation like
     disabling SSH password access, creating a regular user, giving it sudo
     access, switching Proxmox APT repos... etc.
   - Another playbook will configure storage on the Proxmox node, which is specific
     to my particular layout for this particular host (and only for this current
     Proxmox installation).
   - These playbooks also rely on the Proxmox API, and hence a token needs to be
     generated for each Proxmox host with `just pve-token <host>`, which
     creates/rotates a `root@pam!automation` token on the host over SSH then
     stores it SOPS-encrypted in the corresponding Ansible `host_vars` directory.
     The same token is consumed on the OpenTofu side (single source of truth).
   - Like k8s secrets, these API tokens (along with the regular-user credentials)
     are SOPS/age-encrypted. When running playbooks, they are decrypted on the
     fly via the `community.sops.sops` vars plugin.
   - And finally, another playbook will install Prometheus `node_exporter` to
     expose metrics from the Proxmox nodes for scraping and subsequent alerting
     and monitoring.
3. We deploy resources primarily with OpenTofu (Terraform can also be used)
   , and we provision most VMs with static IP addresses (and/or other initialisation
   steps) using CloudInit, either as templates or as the minimal equivalent
   initialisation block from Proxmox.
   - The `bpg/proxmox` provider is used to create VMs and LXC containers. It reads
     the _same_ Proxmox API SOPS-encrypted token as Ansible, via the `carlpett/sops`
     provider. We also provide it with SSH credentials (the key generated earlier)
     to perform tasks not ordinarily possible with API access alone, as per the
     provider docs.
   - A `proxmox-hosts.auto.tfvars` file should be created, providing values for
     `pve_host_port`, `pve_host_user`, and the `pve_hosts` map (each Proxmox
     node's `ip` + `inventory_host`, the name given to it in Ansible inventory's
     `hosts.ini`).
   - Standalone (un-clustered) nodes don't share an API, so each node gets its
     own aliased provider instance which reads its own SOPS token; and every
     resource states its node explicitly via `provider = proxmox.<node>` and
     `node_name = "<node>"`.
   - We use the official `talos` provider to provision the Talos cluster after
     creating the worker and controlplane VMs (generate secrets, define machine
     config, bootstrap `etcd`... etc).
4. Once VMs / LXC containers are created, baseline/further configurations are
   performed using Ansible playbooks as well.
   - We deploy NixOS as a privileged LXC container (unprivileged has caused various
     file permission issues), and hence we require additional steps after creating
     the container since token-based Proxmox API access cannot perform those steps.
     This applies to both the Terraform/OpenTofu provider as well as the
     Ansible collection. So instead we use an Ansible playbook with imperative commands
     for that purpose.
   - We use a playbook to install and configure Docker, Arcane, and Dozzle on the
     newly created Ubuntu VM and another to join that VM to the tailnet as a tagged client for
     remote development (see [Tailscale setup](./docs/tailscale-setup.md#ubuntu-vm-regular-client)).
5. At this point, VMs and containers have the required baseline configuration, and
   each can be managed going forward with the specialised tools and technologies
   suitable for each platform. This is also where services and applications are
   deployed. See the [Nix](#nix) and [Kubernetes](#kubernetes) sections below.

</details>

### Nix

I write custom modules that wrap the official NixOS ones to add further configurations
and to customise the exposed settings, so that these modules can be readily included
and toggled for any NixOS target host. E.g., if I switch to a VM instead of an LXC
container, or if I split apps into separate containers, the same modules can be
reused and my own module options serve as the interface.

`deploy-rs` is then used to deploy NixOS configurations to target machines (for
now, just the LXC container). See the relevant `justfile` recipe under the `nix`
group.

`agenix` takes care of deploying secret files that I have stored encrypted in this
repo. So with login credentials already in my password manager, this makes many
services a truly one-command-deploy. See the `modules` directory for available services.

> [!NOTE]
> Building Linux derivations on macOS requires a linux builder, so we build on
  the target deployment machine instead (using a platform-scoped Justfile recipe
  variant). We _additionally_ register the provisioned NixOS host (LXC container)
  as a remote `x86_64-linux` builder for the mac (via SSH over the LAN). So another
  Justfile recipe generates the key and tests with a remote build, and `nix-darwin`
  can register the remote builder on the mac side.

### Kubernetes

The current cluster deployment goes like this:

Once we hit `tofu apply -auto-approve` OpenTofu will start deploying VMs and
creating other resources on Proxmox. This includes the download of an appropriate
Talos image from the Talos Image Factory (embedding the required system extensions)
on each Proxmox host (since Proxmox hosts are standalone). This image is then used
to create 5 VMs in total, 3 controlplane + 2 workers nodes: `talos-cp-1`, `talos-cp-2`,
and `talos-worker-1` on `prox`, and `talos-cp-3` and `talos-worker-2` on `prox2`.
Those are defined (along with cluster information) in `vm-talos.tf`.

The control plane is spread 2:1 but isn't HA: there is no quorum-safe way to spread
`etcd` across two nodes, as losing `prox` (two members) still loses quorum, while
losing `prox2` doesn't. But we at least get a full copy of `etcd` on a second
machine, so a dead `prox` doesn't permanently take the cluster state with it. Spreading
the workers has the benefit that Longhorn's 2-replica setting places those replicas
on two separate _physical_ machines rather than on two VMs sharing one host.
A 3rd physical host is planned to achieve true control-plane HA.

OpenTofu will take care of generating cluster secrets (PKI), machine configurations
per role (controlplane vs. worker), push those configurations to the newly
created VMs, bootstrap `etcd` (once), retrieve `talosconfig` and `kubeconfig`
and save them to disk, and finally install the minimally-necessary infrastructure
software on the cluster for it to be ready. This includes Cilium, a CNI and network
solution, installed through the Helm provider. All of this takes place in `talos.tf`.

The Flux Operator (along with Flux itself) are then bootstrapped into the cluster
by the official [`flux-operator-bootstrap`][flux-operator-bootstrap] Terraform module.
It installs the Flux Operator chart, applies the `FluxInstance` manifest
from `k8s/clusters/homelab/flux-system/flux-instance.yaml`, and seeds
the SOPS age key as `Secret/sops-age` in the `flux-system` namespace. All of
this is done via an ephemeral in-cluster `Job`. This is defined in `flux.tf`.

And since the `FluxInstance` defines a `sync` configuration to deploy resources
from this Git repo, once Flux is up, it will start automatically reconciling
everything defined in `k8s/clusters/homelab` by pulling this repo and applying
these resources in a GitOps manner. Flux will also self-reconcile the same `FluxInstance`
from the repo, closing the GitOps loop on its own configuration (changing that
manifest will cause the operator to change Flux itself). The same goes for the operator:
`flux-operator.yaml` adopts the Helm release the bootstrap installed, so its upgrades
also go through Git.

```mermaid
sequenceDiagram
    participant Tofu as OpenTofu (flux.tf)
    participant Job as Bootstrap Job
    participant Op as Flux Operator
    participant Flux as Flux controllers
    participant Git as Git repo
    actor Renovate

    Note over Tofu,Git: Bootstrap (fresh cluster)
    Tofu->>Job: run with flux-instance.yaml + sops-age key
    Job->>Op: helm install (latest chart)
    Job->>Op: apply FluxInstance
    Op->>Flux: install Flux
    Flux->>Git: sync k8s/clusters/homelab
    Flux->>Op: adopt the Helm release (flux-operator.yaml)
    Flux->>Op: adopt the FluxInstance (flux-instance.yaml)
    Note over Tofu,Job: Later runs skip whatever Flux has adopted

    Note over Tofu,Git: Upgrades
    Op->>Flux: roll out Flux patch releases automatically
    Renovate->>Git: PR: operator chart + Flux minor
    Flux->>Git: pull the merged commit
    Flux->>Op: helm upgrade to the pinned chart
    Op->>Flux: upgrade Flux to the new minor
```

Going forward, changes made to resources inside the `./k8s` directory are automatically
reconciled by Flux controllers with the current state of the cluster, otherwise
alerts are sent in the case of failure.

This workflow essentially means (assuming nothing goes wrong) the entire cluster
and everything installed on it can be bootstrapped from scratch using OpenTofu
and Flux with one `just deploy-apply` command. Adding or removing k8s-deployed
applications is simply writing or removing manifests in `./k8s/apps`, comitting,
and pushing.

> [!IMPORTANT]
> Before running `just deploy-apply`, the SOPS age private key must exist at
> `~/.ssh/keys/sops-age.txt`.
> The file is read at plan time; missing it fails fast before the cluster is
> touched. See the [secrets guide](docs/secrets.md) for creating, editing, and
> rotating SOPS secrets.

[flux-operator-bootstrap]: https://github.com/controlplaneio-fluxcd/terraform-kubernetes-flux-operator-bootstrap

### Networking

At the moment, I'm using two reverse proxies simultaneously: the first is Caddy,
deployed on my NixOS LXC container and is proxying to my Nix services on the
same container as well as to services on other VMs/LXCs and to each Proxmox node's
Web UI (one `<node>.<domain>` per node). The second is Cilium Envoy through the
Gateway API on my k8s cluster. The future plan is to consolidate onto one reverse
proxy (Cilium), and to retire Caddy (disabling the Nix module) but keeping it as
an emergency backup.

My local DNS solution is currently AdGuard Home. In addition to block lists, I
have three DNS rewrites configured:

1. The first is a wildcard for all subdomains of `home.murtadha.dev`. It points
   at `10.20.30.50` (the LXC container's static IP) where my Caddy reverse proxy
   listens for web traffic (port `80`/`443`) and routes it based on the subdomain
   to the appropriate backend (likely a NixOS service on the same container —`localhost`).
2. The second is a wildcard for subdomains of `k8s.murtadha.dev`, pointing at
   `10.20.30.80`. That IP isn't bound to any physical interface — instead, Cilium's
   LB IPAM allocates it (from a `CiliumLoadBalancerIPPool`) to the `LoadBalancer`
   Service backing the `homelab` Gateway, and the worker nodes make it reachable
   on the LAN by answering ARP requests for it (`CiliumL2AnnouncementPolicy`).
   Once a connection lands on a worker, Cilium's managed Envoy forwards the request
   to the right in-cluster Service based on the matching `HTTPRoute` (hostname/path).
3. The third covers the few cluster apps shared with invited tailnet members, by exact
   name. They point at `10.20.30.81`, a second Gateway that serves only those
   apps, because Tailscale can restrict members to an IP but not to a hostname.

Obviously, the existence of two domain names is unnecessary, especially with one
revealing underlying implementation details (`*.k8s`) for no reason. So in the
future, only the first will be used, pointing at the k8s gateway. The gateway should
also proxy to services outside the cluster, like those deployed on the NixOS container.

Cloudflare is my external DNS solution. Both web servers are terminating client
connections with TLS using DNS-01 type of challenge through Let's Encrypt. They
both use the Cloudflare API to automatically create and tear down DNS records to
satisfy the challenge when obtaining/renewing certificates.

Nix makes it easy to bake a Caddy plugin into the compiled Caddy binary, avoiding
one of the main downsides of Caddy. The token is injected into Caddy's environment
and is stored encrypted in this repo using `agenix`. Similarly, a token is provided
to `cert-manager` inside the k8s cluster in the form of a k8s `Secret` deployed
with Flux (and it's also stored encrypted in this repo but this time using `SOPS`).
`cert-manager` takes care of creating certificate signing requests and renewing
certificates before expiration. Signed certificates are in turn used by the annotated
`Gateway` resource for TLS encryption.

For remote access I use [Tailscale](https://tailscale.com/) (a mesh VPN built on
WireGuard) to reach my self-hosted services from anywhere and _without_
exposing anything publicly. This means no port forwarding and no services on a
public IP, just an authenticated, fine-controlled, end-to-end encrypted overlay
mesh network (a "tailnet") between peers.

Rather than installing Tailscale on every host, the NixOS LXC container runs as
a **subnet router**: it sits on both the tailnet and the LAN, and advertises the
`10.20.30.0/24` route. That single node then forwards traffic from any tailnet peer
onto the LAN, so remote clients can reach things like the k8s Gateway at
`10.20.30.80` or Caddy at `10.20.30.50` as if they were on the home network.
A second, minimal NixOS LXC on `prox2` (`nixos-ct-2`) runs another subnet router
and AdGuard instance from the same Nix modules. Tailscale fails over to it
automatically if `nixos-ct` (or `prox`) goes down.

AdGuard Home is registered as the tailnet's _global_ nameserver with _Override
DNS servers_ enabled, so every DNS query from a connected device is resolved by
AdGuard whether I'm home or away (rather than split DNS that would only forward
the homelab domain, e.g. `home.murtadha.dev`). The internal names still
resolve to the same LAN IPs and route through the subnet router, plus the same
block lists and filtering follow me off the network as a bonus.

The tailnet's access policy is versioned in [`tailscale/policy.hujson`](tailscale/policy.hujson),
tested on pull requests and applied on merge by GitHub Actions.

See the end-to-end [setup guide](docs/tailscale-setup.md).

### Storage

Below is the physical storage layout (number, type, and capacity of drives), the
filesystem on each, and the corresponding mount point on the Proxmox host.

<p>
  <img src="./docs/storage.svg" alt="Storage overview diagram"/>
</p>

### Observability

<p align="center">
  <img src="./docs/observability.svg" alt="Observability diagram"/>
</p>

> [!NOTE]
> Work in progress — see [Roadmap](#roadmap) for the next observability milestones.

The current setup relies on Prometheus as a metrics backend and Grafana as an encompassing monitoring frontend (UI, alerting, and MCP). Both are deployed in Kubernetes via the `kube-prometheus-stack` Helm chart. Each Proxmox host has a `node_exporter` installed with an Ansible playbook, allowing it to be scraped for metrics by Prometheus.

Pod logs are tailed on every node by an OpenTelemetry Collector agent (deployed through
the OTel Operator), enriched with Kubernetes metadata, and shipped over OTLP to
VictoriaLogs, which Grafana queries with LogsQL through the VictoriaLogs datasource plugin.

On the Docker side, Dozzle serves as a simple and effective log solution for observing containers while their applications are being tested or evaluated. Agents can use its MCP server (read-only tools; OAuth with Dozzle login) for investigation and debugging.

### Agentic GitOps, observability, and troubleshooting

The [Flux Operator MCP Server](https://fluxoperator.dev/docs/mcp/prompting/)
is configured in this repo (`.mcp.json`) and automatically installed as a CLI
through `mise` along with the other tools. This gives any MCP-compatible AI
assistant (Claude Code, Cursor, Codex, etc.) direct access to the Kubernetes cluster
and its Flux resources. The assistant can be prompted to inspect Flux installations,
query resource status and events, search up-to-date Flux documentation, analyze
pod logs and metrics, trigger reconciliations, and perform structured root cause
analysis on failing HelmReleases or Kustomizations.

The 3 official [GitOps Agent Skills](https://github.com/fluxcd/agent-skills) from
Flux CD are already included in the repo for most agents (via `.agents/skills`)
and for Claude Code (via symlinks in `.claude/skills`). They are installed using
Vercel's `skills` CLI so they can also be updated with `npx skills update`.
These skills give agents expertise in Flux CD, Kubernetes, and GitOps best
practices; and combined with the
[Flux Schema MCP Server](https://schemas.fluxoperator.dev/agents/) agents can
generate up-to-date schema-accurate manifests, answer Flux questions, debug the
live cluster, or audit the repo from various aspects.

Alongside that, the [Grafana MCP Server](https://github.com/grafana/mcp-grafana)
is also wired up in `.mcp.json`. It's authenticated with a Grafana service account
token kept in the OS keyring and injected into the server's environment at runtime
by `mise`. See the [setup guide](docs/grafana-mcp.md) for details.

This lets an assistant query Prometheus with PromQL to surface cluster bottlenecks
and saturation, explore the available metrics, and draft or refine dashboards
directly against the live Grafana instance. Since dashboards created through
the API only live in Grafana, the GitOps-friendly workflow is to create the dashboard
and iterate over it with the assistant and then commit the final exported JSON as
a `ConfigMap` so Flux remains the source of truth.

## Services

| Service | Description | Platform | Status |
| --- | --- | --- | :---: |
| **Syncthing** | File sync between MacBook and homelab (as a hub); stable device IDs via Nix mean both ends pair automatically with shared ignore patterns, suitable versioning, and pre-defined shared folders | NixOS module | ![Deployed](https://img.shields.io/badge/-deployed-success?style=flat-square) |
| **Karakeep** | Bookmark manager with AI tagging and summarisation (among other features), exposed to my AI agents through its MCP server (see [post-deploy steps](docs/karakeep.md)) | Kubernetes | ![Deployed](https://img.shields.io/badge/-deployed-success?style=flat-square) |
| **Hermes Agent** | Always-on personal AI agent(s) with persistent memory and skills; open source and not locked in to any provider | Kubernetes | ![Deployed](https://img.shields.io/badge/-deployed-success?style=flat-square) |
| Media and *arr stack (**Seer**, **Sonarr**, **Jellyfin**, **BookOrbit**, etc) | Completely automated media request, consumption, and management pipeline; the [media guide](./docs/media.md) explains how they all fit together and how to set up and use each component | Most on K8S; few on NixOS | ![Deployed](https://img.shields.io/badge/-deployed-success?style=flat-square) |
| **Home Assistant** | Home automation hub for everything IoT and smart home related, running as Home Assistant OS (see the [setup guide](./docs/home-assistant.md)) | Proxmox VM | ![Deployed](https://img.shields.io/badge/-deployed-success?style=flat-square) |

More services to come.

## Roadmap

- [X] **Flux Operator**: migrate from vanilla Flux (see `plans/flux-operator-migration.md`)
- [ ] **Complete the observability stack**: ⚡ VictoriaLogs + Prometheus + AlertManager (or Grafana Alerts + other alerts, e.g. from Flux) + Grafana (consider Perses) + start collecting metrics from various sources and building dashboards and custom alerts
- [ ] **Reverse proxy consolidation**: route everything through the k8s Gateway API; keep Caddy disabled but available as a fallback
- [ ] **Single domain**: drop `*.k8s.murtadha.dev` and route all traffic via `home.murtadha.dev`
- [ ] **DNS**: evaluate Technitium as a potential AdGuard Home replacement
- [X] **Remote Linux Nix builder**: build NixOS derivations on a Linux machine inside my infra (avoiding macOS build issues)
- [X] **Too many secret solutions**: attempt to eliminate some and simplify this aspect
- [ ] **Split LXC containers** to minimise potential downtime if things go wrong with one NixOS service / deployment
- [ ] **Make use of VLANs** for network isolation and security
- [X] **DNS redundancy** to avoid network issues if the local DNS server goes down
- [X] **Integrate Tailscale** for remote access (subnet router on the NixOS LXC, AdGuard as the tailnet nameserver)
- [X] **Replace Portainer with Arcane** for improved Docker environment management
- [ ] **More services** to self-host
- [X] **Adopt Renovate** ⚡ to open update PRs for images and all sorts of dependencies + add an AI PR review tool
- [ ] **Storage**: ⚡ fix the diagram, build a clear mental model, adopt a clear choice for new nodes / fresh installations, and rewrite the storage section here including the adoption of some cloud backup option.
- [ ] **Adopt Kyverno** to refuse to run an image not carrying valid provenance attestation from my pipeline (for the e-store deployment)
- [ ] **Install a homepage app** ⚡ to curate an accessible one stop shop of all self-hosted services and avoid massive bookmark lists (+ add a few useful widgets).
- [ ] **Deploy remaining core services**: ⚡ Immich, ~~BookOrbit~~, Paperless-ngx, ~~Hermes~~, and OpenCloud.
- [ ] **Unify authentication across self-hosted services** ⚡

## License

This project is licensed under the [MIT License](LICENSE).

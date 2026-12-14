# =============================================================================
# Talos cluster configuration, bootstrap, and outputs
#
# This file takes the VMs created in vm-talos.tf and turns them into a
# functioning Kubernetes cluster. The flow is:
#
#   1. Generate cluster secrets (PKI, tokens)
#   2. Build machine configs (one per role: controlplane / worker)
#   3. Push configs to each node over the Talos API
#   4. Bootstrap etcd on one control plane node
#   5. Retrieve talosconfig and kubeconfig
#   6. Install Cilium CNI via Helm
#
# After bootstrap, nodes are NotReady (no CNI). Cilium is then installed via
# a Helm release — its pods tolerate the NotReady taint, so they start and
# establish networking. Once Cilium is running, nodes become Ready.
# =============================================================================

# === 1. Cluster secrets ===
# All PKI material for the cluster: etcd CA, Kubernetes CA, machine certs,
# bootstrap tokens, and encryption keys. Created once and stored in state.
resource "talos_machine_secrets" "this" {
  talos_version = var.talos_config_contract
  lifecycle {
    # Changing it regenerates every secret in place, so it stays at the contract the
    # cluster was created with.
    ignore_changes = [talos_version]
  }
}

# === 2. Machine configurations ===
# The base config for each role. Think of this as the "template" —
# further per-node customizations can be applied as patches in step 3.

data "talos_machine_configuration" "controlplane" {
  talos_version      = var.talos_config_contract
  kubernetes_version = var.k8s_version
  cluster_name       = local.talos_cluster_name
  cluster_endpoint   = local.talos_cluster_endpoint
  machine_type       = "controlplane"
  machine_secrets    = talos_machine_secrets.this.machine_secrets

  config_patches = [
    # Disable the default Flannel CNI and kube-proxy — Cilium replaces both.
    # Cilium is installed separately via Helm after bootstrap (step 6).
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "KubeFlannelCNIConfig"
      "$patch"   = "delete"
    }),
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "KubeProxyConfig"
      enabled    = false
    }),

    # By default Talos binds these components to 127.0.0.1, which is
    # secure but blocks Prometheus from scraping their /metrics endpoints
    # (kube-prometheus-stack creates a Service whose Endpoints point at
    # the node IPs). Bind to all interfaces so the secure metrics ports
    # (10257 / 10259) are reachable from in-cluster Prometheus.
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "KubeControllerManagerConfig"
      extraArgs  = { bind-address = "0.0.0.0" }
    }),
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "KubeSchedulerConfig"
      extraArgs  = { bind-address = "0.0.0.0" }
    }),

    yamlencode({
      # Virtual IP shared across control plane nodes for HA.
      # One CP node holds this IP; if it goes down, another takes over.
      machine = {
        network = {
          interfaces = [
            {
              deviceSelector = { busPath = "0*" }
              vip            = { ip = local.talos_cluster_vip }
            }
          ]
        }
      }
    })
  ]
}

data "talos_machine_configuration" "worker" {
  talos_version      = var.talos_config_contract
  kubernetes_version = var.k8s_version
  cluster_name       = local.talos_cluster_name
  cluster_endpoint   = local.talos_cluster_endpoint
  machine_type       = "worker"
  machine_secrets    = talos_machine_secrets.this.machine_secrets

  config_patches = [
    # Provision the dedicated Longhorn disk as a user volume.
    # Talos auto-formats, partitions, and mounts it at /var/mnt/longhorn.
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "UserVolumeConfig"
      name       = "longhorn"
      provisioning = {
        diskSelector = {
          match = "!system_disk && disk.transport == 'virtio'"
        }
        minSize = "1GiB"
        grow    = true
      }
    }),

    # The OS, kubelet, and containerd use ~750Mi on a worker, twice Talos's default 384Mi
    # reservation, which lets a pod memory spike exhaust the whole node (global OOM kills,
    # node NotReady). Reserving enough makes pods hit their shared cgroup ceiling first, and
    # the higher eviction threshold lets the kubelet evict the pod furthest over its request
    # before even that.
    # Both maps replace the defaults whole, so the untouched Talos/kubelet values are repeated.
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "KubeletConfig"
      config = {
        systemReserved = {
          cpu                 = "50m"
          memory              = "1Gi"
          "ephemeral-storage" = "256Mi"
          pid                 = "100"
        }
        evictionHard = {
          "memory.available"   = "500Mi"
          "nodefs.available"   = "10%"
          "nodefs.inodesFree"  = "5%"
          "imagefs.available"  = "15%"
          "imagefs.inodesFree" = "5%"
        }
      }
    })
  ]
}

# === 3. Apply configs to each node ===

# Pushes the machine config to each node over the Talos gRPC API.
# The provider retries until the node's API becomes reachable after boot.
resource "talos_machine_configuration_apply" "this" {
  for_each = local.talos_nodes

  client_configuration = talos_machine_secrets.this.client_configuration
  machine_configuration_input = (
    each.value.role == "controlplane"
    ? data.talos_machine_configuration.controlplane.machine_configuration
    : data.talos_machine_configuration.worker.machine_configuration
  )
  node = each.value.ip

  # Hostname is set automatically by Proxmox cloud-init (from the VM name)
  # via the NoCloud datasource — no need to set it here.

  depends_on = [proxmox_virtual_environment_vm.talos]

  lifecycle {
    # Re-apply config when the VM is recreated (new ID), not on in-place
    # updates like memory/CPU changes. A new VM boots with no config even
    # though this resource's inputs haven't changed.
    replace_triggered_by = [proxmox_virtual_environment_vm.talos[each.key].id]
  }
}

# === 4. Bootstrap ===
# Initializes etcd on exactly one control plane node. This is what brings the
# cluster to life. Other CP nodes join the etcd cluster automatically once
# their configs are applied. You only ever bootstrap once per cluster.
resource "talos_machine_bootstrap" "this" {
  client_configuration = talos_machine_secrets.this.client_configuration
  node                 = local.talos_nodes["talos-cp-1"].ip

  depends_on = [talos_machine_configuration_apply.this]

  lifecycle {
    # Re-bootstrap only when the VM is rebuilt from scratch.
    # Referencing the whole resource (instead of by `.id`) also fires on in-place
    # updates (memory, cores, tags), and replacing this on a live cluster fails.
    replace_triggered_by = [proxmox_virtual_environment_vm.talos["talos-cp-1"].id]
  }
}

# === 5. Retrieve configs ===

# talosconfig — needed for `talosctl` to authenticate against the Talos API
data "talos_client_configuration" "this" {
  cluster_name         = local.talos_cluster_name
  client_configuration = talos_machine_secrets.this.client_configuration
  nodes                = [for name, node in local.talos_nodes : node.ip]
  endpoints            = [for name, node in local.controlplane_nodes : node.ip]
}

# kubeconfig — needed for `kubectl` (and other clients like Flux) to talk to the Kubernetes API
resource "talos_cluster_kubeconfig" "this" {
  client_configuration = talos_machine_secrets.this.client_configuration
  node                 = local.talos_nodes["talos-cp-1"].ip

  depends_on = [talos_machine_bootstrap.this]

  # Refresh the cached kubeconfig when the cluster is re-bootstrapped (new CA,
  # new everything). Using a whole-resource reference here (instead of by `.id`)
  # to also catch a machine_secrets rotation, which shows up as an in-place update
  # on the bootstrap.
  lifecycle {
    replace_triggered_by = [talos_machine_bootstrap.this]
  }
}

# === 5a. Write client configs to disk ===
# Automatically written on apply — no manual step needed.
# Paths match the TALOSCONFIG and KUBECONFIG env vars set in mise.toml.
resource "local_sensitive_file" "talosconfig" {
  content  = data.talos_client_configuration.this.talos_config
  filename = "${path.module}/../k8s/talosconfig"
}

resource "local_sensitive_file" "kubeconfig" {
  content  = talos_cluster_kubeconfig.this.kubeconfig_raw
  filename = "${path.module}/../k8s/kubeconfig"
}

# === 6. Cilium CNI (installed via Helm) ===
# Installed as a Helm release after bootstrap. The kube-apiserver uses host
# networking so it's reachable even without a CNI — Helm can talk to it via
# the kubeconfig. Cilium's pods tolerate the NotReady taint, so they start
# on the CNI-less nodes and establish networking.
#
# On a fresh cluster, this resource waits for the kubeconfig to be written
# to disk before attempting to install (via depends_on).

resource "helm_release" "cilium" {
  name       = "cilium"
  namespace  = "kube-system"
  repository = "https://helm.cilium.io/"
  chart      = "cilium"
  version    = "1.20.5"

  values = [yamlencode({
    # Ensures that the configMap for Cilium will not change critical values that could cause
    # disruption at the version the cluster was installed with (like the Talos config contract).
    # Don't bump on upgrades; not required on a fresh installation.
    upgradeCompatibility = "1.19"

    ipam = { mode = "kubernetes" }

    # Restart pods when their ConfigMap changes, so an apply takes effect
    # immediately instead of lingering until the next restart.
    rollOutCiliumPods = true

    # Requests track observed usage so the scheduler accounts for these pods (the agent's
    # memory: ~7-day p95 on the workers, its busiest nodes).
    resources = { requests = { cpu = "75m", memory = "320Mi" } }

    operator = {
      rollOutPods = true
      resources   = { requests = { cpu = "10m", memory = "80Mi" } }
    }
    envoy = {
      rollOutPods = true
      resources   = { requests = { cpu = "10m", memory = "32Mi" } }
    }

    # Replaces kube-proxy with eBPF-based routing (we disabled kube-proxy in Talos)
    kubeProxyReplacement = true

    # Enable the Gateway API controller (CRDs installed separately via Flux)
    gatewayAPI = { enabled = true }

    # L2 announcements — respond to ARP on the LAN for LoadBalancer Service IPs,
    # so the Gateway gets a reachable address without an external LB like MetalLB.
    # Paired with CiliumL2AnnouncementPolicy + CiliumLoadBalancerIPPool CRs applied via Flux.
    l2announcements = { enabled = true }

    # L2 uses leader-election leases, which amplifies API-server traffic.
    # Raise the client rate limit so cilium-agent isn't throttled under load.
    k8sClientRateLimit = { qps = 50, burst = 100 }

    # KubePrism is Talos's local API server proxy running on every node.
    # Cilium needs the API server to start, but without Cilium there's no pod
    # networking to reach it — KubePrism breaks this chicken-and-egg by providing
    # a localhost endpoint that works before the CNI is up.
    k8sServiceHost = "localhost"
    k8sServicePort = 7445

    # Talos already mounts cgroups — tell Cilium not to try
    cgroup = {
      autoMount = { enabled = false }
      hostRoot  = "/sys/fs/cgroup"
    }

    # Talos blocks SYS_MODULE (no kernel module loading from pods),
    # so we explicitly list only the capabilities Cilium actually needs
    securityContext = {
      capabilities = {
        ciliumAgent      = ["CHOWN", "KILL", "NET_ADMIN", "NET_RAW", "IPC_LOCK", "SYS_ADMIN", "SYS_RESOURCE", "DAC_OVERRIDE", "FOWNER", "SETGID", "SETUID"]
        cleanCiliumState = ["NET_ADMIN", "SYS_ADMIN", "SYS_RESOURCE"]
      }
    }
  })]

  depends_on = [local_sensitive_file.kubeconfig]
}

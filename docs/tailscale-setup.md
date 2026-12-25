# Tailscale setup

1. Signup (creating a tailnet).
2. Set up the [policy file in Git](#policy-file-gitops): it declares `tag:subnet-router` and
   auto-approves its `10.20.30.0/24` route (auto-approvers don't retroactively approve
   already-advertised routes; i.e. set the policy first then deploy the router).
3. Settings -> Trust credentials -> new Credential -> OAuth. Give the token the `auth_keys`
   (write) access scope with the `tag:subnet-router` tag.
   - Its secret doesn't expire, unlike auth keys (90 days max).
4. Supply the client secret to the Nix module with `agenix` (see [agenix-rules.nix](../Nix/secrets/agenix-rules.nix)).
5. The LXC needs the TUN device + nesting (see the [Ansible playbook](../ansible/playbooks/proxmox-nixos-ct.yaml),
   apply with `just pve-postconfig`).
6. Deploy the Tailscale NixOS module with `deploy-rs` (`just nix-deploy`).
7. Then back to the Tailscale admin console:
   1. DNS → Nameservers → Add nameserver → Custom, then enter your local DNS
      server's (e.g., AdGuard's) tailnet IP (`100.x.y.z`). You can either...
      - Restrict to domain: e.g., `k8s.murtadha.dev` (and repeat for other domains
        like `home.murtadha.dev`) to only direct DNS queries for those names to
        the local DNS server. Or...
      - Don't restrict to domain, but instead add the server and then toggle 'Override
        DNS servers' to resolve all names outside the tailnet via that address
        (i.e. when away, clients direct *all* DNS queries to the AdGuard server
        at home through the subnet-router).
      - We use the tailnet IP instead of the LAN IP because the tailnet IP works
        from any peer regardless of whether the local subnet route is approved,
        whether that peer has `--accept-routes` on, or whether the peer's own LAN
        collides with the advertised route. Pointing at the LAN address would also
        make tailnet DNS dependent on subnet routing working.
   2. MagicDNS enabled ✅.
   3. Tailscale disables key expiry by default for tagged devices ✅.

## Workflow

```mermaid
flowchart TD
    A[deploy] --> B[nixos-ct self-registers<br/> with the tagged key]
    B --> C[advertises 10.20.30.0/24]
    C --> D[autoApprover approves it]
    D --> E[every tailnet peer<br/> learns the route]
    E --> F["traffic to 10.20.30.80 (for instance) flows encrypted to nixos-ct"]
    F --> G[which in turn forwards it onto the LAN.]
```

> [!NOTE]
> A **subnet router** is a node that bridges the tailnet and a *physical subnet*:
> it sits on both (`nixos-ct` is on the LAN at `10.20.30.50` and on the tailnet at
> some `100.x.y.z`) and forwards packets between the WireGuard tunnel and the LAN.

## Redundancy

`nixos-ct-2` (on `prox2`) is a second subnet router and AdGuard instance, so remote
access and DNS survive `nixos-ct` or `prox` going down.

- **Routing fails over automatically**: both nodes advertise the *exact same*
  prefix (a broader route doesn't count as a fallback). The oldest advertiser
  (`nixos-ct`) is primary; the other takes over within ~15s of it going offline,
  dropping open connections.
- **DNS doesn't fail over on its own**: add `nixos-ct-2`'s tailnet IP as a second
  global nameserver next to `nixos-ct`'s (step 7.1), otherwise every tailnet client
  loses DNS with `nixos-ct`.
- The TUN device comes from the same [Ansible playbook](../ansible/playbooks/proxmox-nixos-ct.yaml)
  as above, and the host's (public) SSH key must be a recipient of `tailscale-oauth-secret.age`
  before its first deploy.

## `ubuntu-vm` (regular client)

The VM is already reachable through the subnet routers, but joining it directly
gives remote development a direct WireGuard path, a MagicDNS name (`ubuntu-vm`),
per-device ACLs, and keeps it reachable if both routers are down.

1. `tag:dev` is declared in the [policy file](#policy-file-gitops).
2. Settings -> Trust credentials -> new Credential -> OAuth with the `auth_keys` (write) scope
   and the `tag:dev` tag.
3. Store the client secret SOPS-encrypted in the VM's host_vars:
   `sops ansible/inventory/host_vars/ubuntu-vm/tailscale-oauth.sops.yaml`, with
   the key `tailscale_oauth_secret`.
4. Apply the [Ansible playbook](../ansible/playbooks/ubuntu-tailscale.yaml)
   (also part of `just pve-postconfig`).

The VM doesn't use Tailscale DNS (`--accept-dns=false`): `tag:dev` has no grant to reach
the AdGuard tailnet nameservers, and a LAN server should keep its LAN resolver
anyway. Peers still reach it as `ubuntu-vm`, since MagicDNS resolves on their side.

## Policy file (GitOps)

[`tailscale/policy.hujson`](../tailscale/policy.hujson) decides who can reach what on the tailnet.
It is edited here rather than in the admin console, and a
[GitHub Actions workflow](../.github/workflows/tailscale.yml) sends it to Tailscale:

- **On a pull request**, Tailscale checks the file and runs its tests. Nothing changes.
- **On merge to `main`**, it runs the same checks, then replaces the tailnet's policy with the file.

DNS settings aren't part of the policy, so they stay in the console. This repo is public, so grants
use roles (`autogroup:owner`, `autogroup:member`) instead of people's logins or emails.

### One-time setup

The workflow needs permission to change the tailnet. Instead of storing a Tailscale key in GitHub,
we tell Tailscale to trust this repo's workflow runs: GitHub vouches for each run with a signed
token, and Tailscale exchanges it for a temporary one of its own.

**1. Create two credentials in Tailscale.** One can only check the policy, the other can also change
it, so a pull request can never alter the live policy. For each one, go to Settings -> Trust
credentials -> Credential -> OpenID Connect, choose GitHub as the issuer, and enter:

|             | Test (pull requests)                     | Apply (`main`)                                  |
| ----------- | ---------------------------------------- | ----------------------------------------------- |
| **Description** | e.g. `github-read-policy` | e.g. `github-apply-policy` |
| **Subject** | `repo:MurtadhaInit/homelab:pull_request` | `repo:MurtadhaInit/homelab:ref:refs/heads/main` |
| **Scopes**  | `policy_file:read`                       | `policy_file` (write)                                   |
|             | `devices:posture_attributes:read`        | `devices:posture_attributes` (write)                    |
|             | `devices:core:read`                      | `devices:core:read`                             |

The subject says which runs may use the credential. Tailscale requires the two `devices` scopes
whenever a policy one is used.

**2. Copy their details to GitHub.** Tailscale shows a client ID and an audience for each credential.
Save them in the repo's Settings -> Secrets and variables -> Actions -> **Variables** -> Repository variables:

| Variable             | Value                                                                  |
| -------------------- | ---------------------------------------------------------------------- |
| `TS_TEST_CLIENT_ID`  | Client ID of the test credential                                       |
| `TS_TEST_AUDIENCE`   | Audience of the test credential                                        |
| `TS_APPLY_CLIENT_ID` | Client ID of the apply credential                                      |
| `TS_APPLY_AUDIENCE`  | Audience of the apply credential                                       |
| `TS_TAILNET`         | Tailnet name, shown next to the logo at the top left of the console    |

These are identifiers, not secrets: they're useless without GitHub's signed token.

**3. Run it once.** Open a pull request that touches the policy file and check that the workflow
passes. Merge it, then confirm the new version in the console's policy history.

**4. Lock the console editor.** Settings -> Policy file management -> *Prevent edits in the admin
console*, with this repo's policy file as the external reference. Otherwise the next merge would
overwrite anything edited there.

### What invited members can reach

| Service           | Address                                    | Opened by                       |
| ----------------- | ------------------------------------------ | ------------------------------- |
| Jellyfin          | `http://jellyfin.home.murtadha.dev:8096`   | port 8096 on `nixos-ct`         |
| Seerr             | `https://seerr.k8s.murtadha.dev`           | the `shared` gateway            |
| BookOrbit         | `https://bookorbit.k8s.murtadha.dev`       | the `shared` gateway            |
| DNS (AdGuard)     | set automatically by Tailscale             | port 53 on both subnet routers  |

Tailscale filters by IP and port and never sees the hostname. Opening Caddy or the main gateway for
one app would therefore open all of them, admin UIs included. That's why the shared cluster apps
have a second gateway with its own IP (`10.20.30.81`).

To share another cluster app:

1. Add its namespace to the `shared` Gateway in [`gateway.yaml`](../k8s/infrastructure/configs/gateway.yaml).
2. Add `shared` to the `parentRefs` of the app's `HTTPRoute`.
3. Add its subdomain to `sharedApps` in [`adguardhome.nix`](../Nix/modules/adguardhome.nix) and
   deploy both NixOS hosts.

### Going back to the console

Delete the workflow and turn the lock off. The tailnet keeps the last applied policy, and earlier
versions stay in the console's policy history.

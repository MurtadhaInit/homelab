# Tailscale policy file in Git

Move the tailnet policy file (ACL grants, tags, auto-approvers, tests) from the admin console's
editor into this repo, tested on pull requests and applied on merge by a GitHub Actions workflow.

## Rationale

The policy is the one piece of the remote-access setup that isn't in code: the subnet routers,
their OAuth secrets and the `ubuntu-vm` client are all declared (Nix, agenix, Ansible, SOPS), but
the rules that decide who reaches what are edited by hand in the console. That leaves no review,
no history, and nothing to rebuild from if the tailnet is ever recreated.

Upcoming changes make this matter more: a `group:family` with narrow grants (Seerr through the
gateway, Jellyfin through Caddy, the AdGuard nameservers) is exactly the kind of rule that should
be reviewed as a diff and guarded by tests.

## Approach

Tailscale's official [`gitops-acl-action`](https://github.com/tailscale/gitops-acl-action)
(v1.5.2): `action: test` validates the file and runs its `tests` / `sshTests` without changing
anything; `action: apply` does the same and then replaces the tailnet's policy.

- **Auth: workload identity federation**, not an OAuth secret or API key. GitHub's OIDC token is
  exchanged for a short-lived Tailscale token, so nothing is stored in GitHub (API keys also
  expire after 90 days). The client gets the `policy_file` scope, plus
  `devices:posture_attributes` and `devices:core:read`, which Tailscale requires alongside it.
- **Lock the console**: Settings -> Policy file management -> *Prevent edits in the admin console*,
  with the external reference pointing at the file in this repo. Every apply overwrites the
  tailnet's policy, so a console edit would be silently reverted on the next merge.
- **Considered: OpenTofu** (`tailscale/tailscale` provider, `tailscale_acl` resource). It fits
  the existing `Terraform-OpenTofu/` stack, but changes would only land on a manual `tofu apply`,
  and that stack is for infrastructure that changes rarely. A push-to-apply workflow matches how
  the cluster itself is run (Flux) and gives PR checks for free.

### The repo is public

The policy file would be readable by anyone, so it must not identify people:

- **No email addresses.** Use autogroups instead: `autogroup:admin` for tag owners and admin
  grants, and `autogroup:member` for family grants (it includes admins too, who already have
  broader access). Family members' logins never appear in the file.
- What it does reveal is already public in this repo (the `10.20.30.0/24` LAN, host roles, tag
  names). The tailnet name goes in a repository variable rather than the file.

## Current state

```
Tailscale admin console (hand-edited policy)
├── tagOwners: tag:subnet-router, tag:dev
├── autoApprovers: 10.20.30.0/24 -> tag:subnet-router
├── grants: … (tag:dev has no grant to the AdGuard nameservers)
└── DNS: AdGuard on nixos-ct / nixos-ct-2 tailnet IPs (DNS settings are not part of the policy file)
.github/workflows/
├── renovate-review.yml   actions pinned by SHA, kept current by Renovate
└── ci.yml                kube-linter
```

## Plan

1. [ ] **Export the live policy.** Copy it from Access controls (JSON editor) into
       `tailscale/policy.hujson`, unchanged. Diffing it against the console must show nothing.
2. [ ] **Clean it for a public repo.** Replace email addresses with autogroups, drop stale rules,
       and add short comments on rationale (HuJSON allows comments and trailing commas).
3. [ ] **Add tests** that pin the important behaviour, so a bad edit fails the PR:
       - `autogroup:admin` reaches `10.20.30.0/24`;
       - `tag:dev` cannot reach the AdGuard nameservers or the LAN beyond what it has today.
4. [ ] **Create the federated credential.** Settings -> Trust credentials -> new credential ->
       OpenID Connect, GitHub issuer, subject limited to this repo
       (`repo:MurtadhaInit/homelab:ref:refs/heads/main` for apply, plus a pull-request subject for
       test), scopes as above. Store the client ID and audience, and the tailnet name, as
       repository **variables** (`TS_OAUTH_ID`, `TS_AUDIENCE`, `TS_TAILNET`): none of them are
       secrets.
5. [ ] **Add `.github/workflows/tailscale.yml`:**

       ```yaml
       name: Tailscale policy
       on:
         push:
           branches: [main]
           paths: [tailscale/policy.hujson, .github/workflows/tailscale.yml]
         pull_request:
           paths: [tailscale/policy.hujson, .github/workflows/tailscale.yml]

       permissions:
         contents: read
         id-token: write # GitHub OIDC token, exchanged for a Tailscale one

       concurrency:
         group: tailscale-policy
         cancel-in-progress: false # never interrupt an apply

       jobs:
         policy:
           runs-on: ubuntu-latest
           steps:
             - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
               with:
                 persist-credentials: false
             - uses: tailscale/gitops-acl-action@5a4a17f5708e9bf96f4ee915a95e9f83c2eebe1a # v1.5.2
               with:
                 oauth-client-id: ${{ vars.TS_OAUTH_ID }}
                 audience: ${{ vars.TS_AUDIENCE }}
                 tailnet: ${{ vars.TS_TAILNET }}
                 policy-file: tailscale/policy.hujson
                 action: ${{ github.event_name == 'push' && 'apply' || 'test' }}
       ```

       Check the action's README for its `version-cache.json` cache step (it uses it to warn about
       console edits) and add it if still recommended.
6. [ ] **First run.** Open a PR with the unchanged export plus the workflow: `test` must pass.
       Merge: `apply` must report no effective change. Confirm in the console's policy history.
7. [ ] **Lock the console** (Policy file management, see above).
8. [ ] **Docs.** `docs/tailscale-setup.md`: replace the console steps for tags and auto-approvers
       with a pointer to the file and the workflow, and record the console lock.
       `docs/decisions.md`: an entry for the policy in Git (workflow over OpenTofu, federation over
       stored secrets, autogroups because the repo is public). README remote-access section: one line.

## After this

- **Family access** as a normal PR: invite family as tailnet users, then grant
  `autogroup:member` the gateway (`10.20.30.80:443`), nixos-ct's Caddy (`10.20.30.50:443`) and
  the AdGuard nameservers, with tests proving they can't reach anything else on the LAN.

## Rollback

Delete the workflow and turn the console lock off: the tailnet keeps the last applied policy, and
the console becomes the editor again. Every applied version is also in the console's policy
history.

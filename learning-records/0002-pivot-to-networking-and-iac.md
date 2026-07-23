# 0002 - Pivot: distributed-systems/networking focus, IaC-first

**Date:** 2026-07-10
**Status:** active - supersedes the framing in [0001](0001-mission-and-baseline.md)

## What changed
Two corrections surfaced after Lesson 01:

1. **Learner is further along than intake said.** Repo already had `docs/` + `README.md`: Thiago had
   manually built a 1-server + 2-worker k3s cluster (Fedora host, KVM/libvirt) and tested
   drain/reschedule. "Some kubectl" undersold him.
2. **The real mission is broader and networking-shaped.** Thiago shared a 7-experiment roadmap:
   libvirt lab → router VM → static routes → strongSwan IPsec → GCP Cloud VPN → BGP/FRRouting →
   expose k3s privately. The deeper driver (from his draft blog post) is **distributed systems /
   eventual consistency / reliability**. k3s is the bench, gVisor + Knative are parked for later.

## Decisions
- **IaC-first.** Rebuild from scratch with Terraform + libvirt; reproducibility (destroy/recreate in
  one command) is a first-class requirement, because the point is breaking things on purpose.
- **Focus Experiment 1 only** for now (libvirt). Hybrid-cloud experiments 5-7 parked.
- Lab code lives in `labs/NN-name/`. First: `labs/01-libvirt-cluster/`.
- MISSION.md roadmap + DoD updated to match. NOTES.md updated (PT-BR writing, Astro blog, old Dell).

## Delivered this session
- `labs/01-libvirt-cluster/` - full Terraform (versions/variables/main/outputs, cloud-init template,
  tfvars example, .gitignore, README). Fixes 4 bugs from his hand-written draft: shared disk →
  per-node CoW overlays; no cloud-init → per-node cloud-init w/ SSH key; mangled image URL → var;
  inconsistent count.
- Pinned provider `~> 0.8` (classic schema). Flagged the trap that the provider's `main` branch has
  an unreleased, incompatible schema rewrite.
- Lesson 02 (`lessons/02-terraform-libvirt-provisioning.html`).
- `writing-as-thiago` skill updated with Astro frontmatter + PT-BR + series format.

## Open / next
- **Not yet validated:** no terraform/tofu binary on the dev machine. Install (mise/dnf) → `fmt` +
  `validate` + real `apply` on the Dell. This is the immediate verification gap.
- After apply works: Experiment 2 (router VM / gateway) - the networking really starts there.
- Reconcile or archive the old `docs/01`, `docs/02` (they describe the torn-down manual cluster).
- Blog: "Laboratório de Confiabilidade Backend (Parte 1)" once the lab actually runs - use the
  persona skill, do NOT write results before they exist.

# 0001 — Mission set & learner baseline

**Date:** 2026-07-10
**Status:** active

## Context
First session. Established why Thiago wants to learn this stack and where his starting line is,
so future lessons land in the zone of proximal development.

## Mission (see MISSION.md)
Career DevOps skill + homelab curiosity, understanding-driven. Three-stop arc:
k3s (3 VMs) → gVisor → Knative-as-mini-Cloud-Run.

## Baseline (from intake)
- **Kubernetes:** "some kubectl" — deployed to managed clusters, fuzzy on internals & networking.
- **Infra:** local hypervisor for the 3 VMs (Proxmox / libvirt-KVM / VirtualBox, not finalized).
- **Learning style:** concept-first, then hands-on. Diagrams land hard. (→ NOTES.md)

## Decisions
- Teach the arc in order; each stop runs on the previous.
- 3-node topology chosen as **three server nodes w/ embedded etcd** (HA) rather than
  1 server + 2 agents — matches the "understand HA/quorum" learning goal, and etcd quorum is
  itself a teachable concept.
- Lessons are HTML, Tufte-styled via `assets/styles.css`, diagram per lesson, cited.

## Lesson 01 delivered
`0001-k3s-architecture-and-3-node-topology.html` — concept-only: what k3s is, server vs agent,
the 3-node topology, and the quorum argument for *why three*. Two retrieval-check quizzes.
Not yet confirmed as understood by learner.

## Open / next
- Confirm hypervisor choice + VM provisioning approach before Lesson 02 (hands-on install).
- Lesson 02: provision 3 VMs, run k3s HA installer, `kubectl get nodes` → 3 Ready.
- Watch for: does the quorum idea land? Is networking (CNI/flannel) a gap to backfill?

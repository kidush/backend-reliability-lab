# Building a 3-node K3s cluster with VMs on Fedora

## Goal

The goal of this experiment was to build a local multi-node Kubernetes cluster using K3s and virtual machines.

Instead of using a single-node local Kubernetes environment, I wanted a setup that allows me to practice more realistic operational scenarios, including node joins, pod scheduling, worker failures, and node recovery.

## Environment

Host machine:

- OS: Fedora
- Virtualization: KVM/libvirt
- VM management: virt-manager / virsh

Kubernetes cluster:

| Node | Role | Internal IP | OS | Container Runtime |
|---|---|---|---|---|
| k3s-server | control-plane | 192.168.122.217 | Ubuntu | containerd |
| k3s-worker-1 | worker | 192.168.122.36 | Ubuntu | containerd |
| k3s-worker-2 | worker | 192.168.122.132 | Ubuntu | containerd |

## Cluster topology

```text
Fedora host
  └── libvirt NAT network: 192.168.122.0/24
        ├── k3s-server     192.168.122.217
        ├── k3s-worker-1   192.168.122.36
        └── k3s-worker-2   192.168.122.132

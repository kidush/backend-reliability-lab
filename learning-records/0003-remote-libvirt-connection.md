# 0003 - Getting Terraform to connect to the homelab libvirt

**Date:** 2026-07-21
**Status:** active - closes the "not yet validated" gap from [0002](0002-pivot-to-networking-and-iac.md). The provider connects, `apply` builds the 3 VMs, and they are reachable from the LAN in both directions. One re-apply still pending to clear a taint.

This is a first-person record of the debugging I did to make `terraform apply` reach libvirtd on
the homelab. Writing it down while it's fresh so I can turn it into a blog post later.

## What I set out to do

Run Terraform from my PC against libvirtd on the homelab (the old Dell, Fedora, `homelab` =
192.168.1.78) over `qemu+ssh`, using the `dmacvicar/libvirt` provider. If the provider can't
connect, the whole lab is stuck at step zero, so this had to work before anything else.

It did not work on the first try. It took three separate problems to get a clean plan.

## Problem 1 - the config was written for the wrong provider version

The `main.tf` had drifted to the 0.9.x schema (the ground-up rewrite: `devices { interfaces = [...] }`,
`os = { type = {...} }`). I want the classic API, so I pinned `0.8.3` and rewrote the resources back
to the classic block syntax. Two real bugs came out of this while I was in there:

- The per-VM disks had no backing image (`capacity` only), so they would have booted blank. Fixed
  with `base_volume_id` pointing at the base cloud image.
- The cloud-init disk was built but never attached to the domain, so there would have been no
  `ubuntu` user and no SSH key. Fixed with `cloudinit = ...` on the domain.
- Minor but annoying: `file("~/.ssh/id_rsa.pub")` fails because Terraform's `file()` does not expand
  `~`. Needs `pathexpand()`.

## Problem 2 - SSH auth failed even though `ssh` worked fine

```
Error: failed to connect: failed to connect to remote host 'homelab': ssh: handshake failed:
ssh: unable to authenticate, attempted methods [none publickey], no supported methods remain
```

`ssh tlins@homelab` from the same shell worked, which was the confusing part. The reason: the
provider defaults to ssh-agent auth, and my agent had no identities loaded. Plain `ssh` reads the key
file off disk directly, so it never needed the agent.

Fix: point the provider at the key explicitly.

```
qemu+ssh://tlins@homelab/system?keyfile=/home/thiagoflins/.ssh/id_rsa&sshauth=privkey
```

## Problem 3 - "Cannot find start time for pid"

Auth passed, then this showed up on every plan:

```
Error: failed to connect: internal error: Cannot find start time for pid 604104
```

This one took a while. What I checked:

- Client and server libvirt are the same version (12.0.0). Not a version skew.
- `virsh -c qemu+ssh://...` connects fine. So the transport itself is not broken.
- A forwarded unix socket (`ssh -L`) with that same working `virsh` client fails with the exact same
  error.
- The provider binary is statically built and uses `digitalocean/go-libvirt`, a pure-Go libvirt
  client. It never uses `virt-ssh-helper`.

The homelab journal had the tell: the pid in the error was an `sshd-session` process that had already
logged "Connection closed" - libvirtd tried to read that pid's start time after the connection was
already gone.

So the shape of it: this homelab's libvirtd (kernel 7.1.3 / libvirt 12) rejects the peer-pid
start-time check on every connection path except `virt-ssh-helper`. System `virsh` works because it
proxies through that helper. The pure-Go provider can't, so it always trips the check.

I confirmed this was a dead end for the provider itself: I rebuilt the provider from source with cgo
hoping it would link system libvirt and use the helper. It does not - it is pure Go, no libvirt
linkage, identical behavior. Dropped that approach.

## The fix - a local socket relayed through virt-ssh-helper

The one path that works is `virt-ssh-helper`. So I put it in front of the provider: a `socat` relay
that listens on a local unix socket and pipes each connection to `virt-ssh-helper` running on the
homelab. The provider then connects to a plain local socket, and the process libvirtd sees on the
homelab side is `virt-ssh-helper` - the path it accepts.

```
provider "libvirt" {
  uri = "qemu+unix:///system?socket=/tmp/lv-homelab.sock"
}
```

The relay is `labs/01-libvirt-cluster/relay.sh` (`./relay.sh` to start, `./relay.sh stop` to tear
down). It has to be running for every Terraform command, since it is the transport.

Two things that bit me while writing the relay:

- `socat`'s `EXEC:`/`SYSTEM:` mis-parse an inline command that contains spaces on this version
  ("wrong number of parameters"). The relay writes a one-line wrapper script and hands `socat` that
  single token instead.
- The wrapper uses `exec ssh ...` so ssh owns stdio directly. Without `exec`, an intermediate shell
  buffers and corrupts the binary libvirt RPC stream and the connection drops with EOF mid-request.

After that, `terraform plan` is clean: 11 resources to add.

## Problem 4 - the provider needs mkisofs on my machine, not on the homelab

With the relay up, the first real `apply` stopped at the cloud-init disks. The provider builds the
cloud-init ISO locally and then uploads it to the pool, so it shells out to `mkisofs` on whichever
machine runs Terraform. My PC did not have it.

```
sudo dnf install genisoimage
```

On Fedora that is the package that provides `/usr/bin/mkisofs`. I installed it on the homelab too
out of reflex, but only the PC copy mattered. The split is worth remembering because it cuts against
the pattern: nearly everything else in this setup happens on the homelab, and this one step does not.

## Problem 5 - the VMs were running and Terraform still called it a failure

After the ISO built, apply created all 11 resources and then exited with an error. That was
confusing, because the VMs were plainly fine:

```
 Id   Name                State
 1    k3s-worker-2        running
 2    k3s-control-plane   running
 3    k3s-worker-1        running
```

All three had DHCP leases and I could SSH in as `ubuntu` with the key cloud-init injected. But
`terraform output` returned nothing, and plan wanted to rebuild every domain:

```
# libvirt_domain.vms["k3s-control-plane"] is tainted, so must be replaced
Plan: 3 to add, 0 to change, 3 to destroy.
```

Terraform does not persist outputs when apply exits non-zero, so the empty `k3s_cluster_ips` was a
symptom, not the bug. The taint was the real signal.

Working backwards:

1. `main.tf` sets `qemu_agent = true`, so the provider asks the guest agent for addresses while
   creating each domain.
2. The agent was not answering: `virsh domifaddr k3s-control-plane --source agent` gave
   `Guest agent is not responding: QEMU guest agent is not connected`.
3. It was not answering because it was never installed. cloud-init had failed:
   ```
   ('package_update_upgrade_install', PackageInstallerError("Failed to install
   the following packages: {'qemu-guest-agent'}..."))
   ```
4. apt failed because the VMs had no route to the internet.

So a missing route on the router made Terraform mark three healthy VMs as broken. Nothing in the
Terraform error points anywhere near routing, which is what made it worth writing down.

## Problem 6 - routed mode has no return path until you build one

This is the part I had parked as "host + router setup, do it later". It turns out it is not optional
polish, it is what makes the VMs work at all.

From inside a VM, the homelab was reachable and nothing past it was:

```
192.168.1.78   OK     (the homelab itself)
192.168.1.1    FAIL   (the router)
192.168.1.87   FAIL   (my PC)
1.1.1.1        FAIL
```

My first guess was the homelab firewall. It was already correct:

```
net.ipv4.ip_forward = 1

libvirt-routed-out (active)  ingress: libvirt-routed -> egress: ANY  target: ACCEPT
libvirt-routed-in  (active)  ingress: ANY -> egress: libvirt-routed  target: ACCEPT
masquerade: no
```

libvirt writes those firewalld policies itself when it creates a routed network, so packets were
leaving the homelab fine. The gap was on the way back: nothing else on the LAN knew where
`192.168.100.0/24` lived, so replies had nowhere to go.

That is exactly what NAT hides. With masquerade the VM's source address gets rewritten to the host,
replies come back to the host, and the host rewrites them again on the way in. Nobody else needs to
know the subnet exists. Routed mode drops that trick on purpose, which is the whole point of picking
it, and the cost is that the rest of the network has to be told.

The fix was one entry on the router, a TP-Link ER605, under Transmission > Routing > Static Routing:

| Field | Value |
|---|---|
| Destination IP | `192.168.100.0` |
| Subnet Mask | `255.255.255.0` |
| Next Hop | `192.168.1.78` |
| Interface | LAN |

Multi-Nets NAT is on by default on the ER605, so a subnet reached through a static route already
gets NATed out the WAN. No second entry needed.

After that, both directions work, and my PC reaches the VMs directly with no jump host:

```
PC -> 192.168.100.142   OK
VM -> 1.1.1.1           OK
VM -> archive.ubuntu.com OK
```

One detail on the DHCP reservation that pins the homelab to `192.168.1.78`. Fedora's NetworkManager
defaults to `wifi.cloned-mac-address=stable-ssid`, so the MAC the router sees is not the hardware
MAC:

```
Permanent address:  5c:cd:5b:f6:38:35
wlp0s20f3 current:  ce:9d:61:22:13:57
```

The reservation has to target the second one. It survives reboots, but it changes if I rename the
SSID or recreate the connection profile, and the static route dies with it. `nmcli c mod LinsHome
wifi.cloned-mac-address permanent` would make that immune if it ever bites.

## Decisions

- Pin the provider to `0.8.3` (classic schema). The 0.9.x rewrite is a different, more verbose API
  and loses the conveniences this lab uses (base-volume clones, `cloudinit`, the IP output).
- Connect over a `socat` + `virt-ssh-helper` relay, not raw `qemu+ssh`. Documented in `relay.sh` so I
  don't have to rediscover it.
- Networking: use a libvirt **routed** network (`192.168.100.0/24`), not NAT. The homelab uplink is
  WiFi, and 802.11 can't be bridged, so the VMs get routed access to the rest of the LAN via a static
  route on the router instead. Routed mode avoids the NAT masquerade that would otherwise break
  inbound connections.
- Keep `qemu_agent = true` even though it is what failed the apply. It turned a silent problem (VMs
  with no egress, cloud-init half applied) into a loud one. A domain that cannot report its own
  address is not a domain I want Terraform calling healthy.
- Set the router static route up front, not after the first apply. In routed mode it is part of the
  network, not an afterthought, and skipping it breaks cloud-init rather than just LAN access.

## Open / next

- Re-run `apply` to clear the taint on the three domains. They will be recreated, and this time
  cloud-init has egress, so `qemu-guest-agent` installs and `k3s_cluster_ips` populates.
- Then k3s install and Experiment 2 (router VM / gateway).

## Prerequisites, collected

Everything the first clean run needs, since it took three sessions to find them all:

- On the PC (Terraform client): `terraform`, `socat`, `genisoimage`, an SSH key the homelab accepts.
- On the homelab: `libvirt`, `qemu`, a `default` storage pool, and `virt-ssh-helper` on `PATH`.
- On the router: static route `192.168.100.0/24` via the homelab, and a DHCP reservation for the
  homelab against the MAC the router actually sees.
- Every Terraform command: `./relay.sh` first.

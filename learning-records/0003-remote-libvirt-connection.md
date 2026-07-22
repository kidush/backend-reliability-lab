# 0003 - Getting Terraform to connect to the homelab libvirt

**Date:** 2026-07-21
**Status:** active - resolves the "not yet validated" gap from [0002](0002-pivot-to-networking-and-iac.md) (config now validates and the provider connects; real `apply` still pending)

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

## Decisions

- Pin the provider to `0.8.3` (classic schema). The 0.9.x rewrite is a different, more verbose API
  and loses the conveniences this lab uses (base-volume clones, `cloudinit`, the IP output).
- Connect over a `socat` + `virt-ssh-helper` relay, not raw `qemu+ssh`. Documented in `relay.sh` so I
  don't have to rediscover it.
- Networking: use a libvirt **routed** network (`192.168.100.0/24`), not NAT. The homelab uplink is
  WiFi, and 802.11 can't be bridged, so the VMs get routed access to the rest of the LAN via a static
  route on the router instead. Routed mode avoids the NAT masquerade that would otherwise break
  inbound connections.

## Open / next

- Run the real `apply` (downloads the Ubuntu 26.04 cloud image, creates 3 VMs).
- Host + router setup for LAN reachability: `ip_forward` on the homelab, a firewalld policy allowing
  the uplink zone to forward into the libvirt bridge, and the router static route
  `192.168.100.0/24 -> homelab IP`.
- Then k3s install and Experiment 2 (router VM / gateway).

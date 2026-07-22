terraform {
  required_providers {
    libvirt = {
      source  = "dmacvicar/libvirt"
      version = "0.8.3" # classic API. 0.9.x is a full rewrite that breaks this syntax.
    }
  }
}

provider "libvirt" {
  # Connect via a LOCAL unix socket relayed to homelab's virt-ssh-helper (see relay.sh).
  # The pure-Go provider can't use virt-ssh-helper itself, and every raw remote path trips
  # this homelab's libvirtd peer-pid bug ("Cannot find start time for pid"). The relay makes
  # the homelab-side peer be virt-ssh-helper (the only path that works), exposed locally.
  # Start the relay before apply:  ./relay.sh
  uri = "qemu+unix:///system?socket=/tmp/lv-homelab.sock"
}

locals {
  total_workers = 2

  control_plane = {
    "k3s-control-plane" = {
      cpu       = 2
      memory    = 4096
      disk_size = 21474836480 # 20GB
    }
  }

  workers = {
    for i in range(1, local.total_workers + 1) : "k3s-worker-${i}" => {
      cpu       = 2
      memory    = 2048
      disk_size = 16106127360 # 15GB
    }
  }

  virtual_machines = merge(local.control_plane, local.workers)
}

# Routed network (forward mode = route): libvirt runs DHCP but does NOT masquerade,
# so VMs stay directly routable from the rest of the LAN (via a router static route).
# Gateway is 192.168.100.1 (the homelab host on this virtual net).
resource "libvirt_network" "k3s" {
  name      = "k3s-routed"
  mode      = "route"
  domain    = "k3s.local"
  addresses = ["192.168.100.0/24"]

  dhcp {
    enabled = true
  }

  dns {
    enabled = true
  }
}

# Base cloud image, downloaded once into the pool.
resource "libvirt_volume" "ubuntu_base" {
  name   = "ubuntu-26.04.qcow2"
  pool   = "default"
  source = "https://cloud-images.ubuntu.com/releases/26.04/release/ubuntu-26.04-server-cloudimg-amd64.img"
  format = "qcow2"
}

# Per-VM disk = copy-on-write clone of the base image, grown to disk_size.
resource "libvirt_volume" "vm_disks" {
  for_each       = local.virtual_machines
  name           = "${each.key}-disk.qcow2"
  pool           = "default"
  base_volume_id = libvirt_volume.ubuntu_base.id
  size           = each.value.disk_size
}

resource "libvirt_cloudinit_disk" "commoninit" {
  for_each  = local.virtual_machines
  name      = "${each.key}-init.iso"
  pool      = "default"
  user_data = <<-EOF
    #cloud-config
    hostname: ${each.key}
    package_update: true
    packages:
      - qemu-guest-agent
    runcmd:
      - [ systemctl, enable, --now, qemu-guest-agent ]
    users:
      - name: ubuntu
        sudo: ['ALL=(ALL) NOPASSWD:ALL']
        shell: /bin/bash
        ssh_authorized_keys:
          - ${file(pathexpand("~/.ssh/id_rsa.pub"))}
  EOF

  meta_data = yamlencode({
    instance-id    = each.key
    local-hostname = each.key
  })
}

resource "libvirt_domain" "vms" {
  for_each = local.virtual_machines
  name     = each.key
  memory   = each.value.memory
  vcpu     = each.value.cpu

  cloudinit  = libvirt_cloudinit_disk.commoninit[each.key].id
  qemu_agent = true # backup path for IP reporting; routed net also gives real leases

  network_interface {
    network_id     = libvirt_network.k3s.id
    wait_for_lease = true # routed net has libvirt DHCP, so lease + addresses populate
  }

  disk {
    volume_id = libvirt_volume.vm_disks[each.key].id
  }

  # Serial console so `virsh console <name>` and cloud-init logs work for debugging.
  console {
    type        = "pty"
    target_port = "0"
    target_type = "serial"
  }
}

output "k3s_cluster_ips" {
  value = {
    for name, vm in libvirt_domain.vms : name => try(vm.network_interface[0].addresses[0], "pending-agent")
  }
  description = "IPs gerados para o cluster K3s (via qemu-guest-agent)"
}

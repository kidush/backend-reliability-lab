# Resources

High-trust sources, grounding the lessons. Prefer official docs over blogs.

## Terraform + libvirt (Experiment 1 - the substrate)

- **[dmacvicar/libvirt provider docs](https://registry.terraform.io/providers/dmacvicar/libvirt/latest/docs)** ⭐ primary - resources: `libvirt_domain`, `libvirt_volume`, `libvirt_cloudinit_disk`. ⚠️ Pin `~> 0.8`; the `main` branch has an unreleased, incompatible schema.
- [libvirt_domain resource](https://registry.terraform.io/providers/dmacvicar/libvirt/latest/docs/resources/domain) - disk/network_interface/cloudinit args.
- [Cloud-init config reference](https://cloudinit.readthedocs.io/en/latest/reference/examples.html) - user-data examples (users, ssh keys, runcmd).
- [Ubuntu cloud images](https://cloud-images.ubuntu.com/noble/current/) - the Noble base image.
- [Terraform templatefile()](https://developer.hashicorp.com/terraform/language/functions/templatefile) - rendering per-node cloud-init.

## k3s (the cluster)

- **[k3s Architecture](https://docs.k3s.io/architecture)** ⭐ primary - server vs agent nodes, datastore.
- [k3s HA with embedded etcd](https://docs.k3s.io/datastore/ha-embedded) - the 3-server quorum setup.
- [k3s Quick-Start](https://docs.k3s.io/quick-start) - the one-line install, token join.
- [k3s Networking](https://docs.k3s.io/networking) - flannel CNI, CoreDNS, Traefik, ServiceLB defaults.
- [Rancher k3s repo](https://github.com/k3s-io/k3s) - source, issues, release notes.

## gVisor (the sandbox)

- **[gVisor Docs home](https://gvisor.dev/docs/)** ⭐ primary - the "what is gVisor" overview.
- [Architecture Guide](https://gvisor.dev/docs/architecture_guide/) - Sentry, Gofer, platforms.
- [gVisor + Kubernetes / containerd](https://gvisor.dev/docs/user_guide/containerd/quick_start/) - runsc + RuntimeClass.
- [gVisor: The Container Security Platform (Google)](https://gvisor.dev/) - project landing.

## Knative (the Cloud Run layer)

- **[Knative Serving](https://knative.dev/docs/serving/)** ⭐ primary - Service/Config/Revision/Route.
- [Knative install (YAML)](https://knative.dev/docs/install/yaml-install/serving/install-serving-with-yaml/) - deploy on any cluster.
- [Knative Autoscaling / scale-to-zero](https://knative.dev/docs/serving/autoscaling/) - KPA, activator.
- [Kourier networking layer](https://knative.dev/docs/install/installing-kourier/) - lightweight ingress for homelab.

## Cloud Run (the thing we're imitating)

- [Cloud Run container contract](https://cloud.google.com/run/docs/container-contract) - what "Cloud Run-shaped" means. Knative is Cloud Run's open-source ancestor (Knative → Cloud Run).

## Communities (for wisdom)

- r/kubernetes, r/homelab, r/selfhosted (Reddit).
- [k3s GitHub Discussions](https://github.com/k3s-io/k3s/discussions).
- CNCF Slack (`#knative`, `#k3s`), Rancher Slack.

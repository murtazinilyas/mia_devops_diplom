locals {
  cloud_id           = file("/home/van/ter-homeworks/cloud_id")
  folder_id          = file("/home/van/ter-homeworks/folder_id")
  hosts_content      = templatefile("${path.module}/hosts.tftpl", {
    master           = module.master_node.all
    workers          = module.worker_node.all
    user             = var.username
    private_key_path = var.private_key
  })
  master_ips         = { for k, v in module.vpc.static_ips : k => v if startswith(k, "${var.master_name}-") }
  worker_ips         = { for k, v in module.vpc.static_ips : k => v if startswith(k, "${var.worker_name}-") }
}
module "worker_node" {
  source             = "./vm"
  env_name           = var.env_name
  network_id         = module.vpc.network_id
  nat_ips            = local.worker_ips
  subnet_zones       = module.vpc.zone
  subnet_ids         = module.vpc.subnet_id
  subnet_offset      = var.master.count
  security_group_ids = module.vpc.security_group_ids
  instance_name      = var.worker_name
  instance_count     = var.worker.count
  image_id           = var.image_id
  instance_memory    = var.worker.ram
  public_ip          = true
  private_key        = var.private_key

  metadata = {
    user-data          = data.template_file.cloudinit.rendered
    serial-port-enable = 1
  }

}
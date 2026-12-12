module "master_node" {
  source             = "./vm"
  env_name           = var.env_name
  network_id         = module.vpc.network_id
  nat_ips            = local.master_ips
  subnet_zones       = module.vpc.zone
  subnet_ids         = module.vpc.subnet_id
  subnet_offset      = var.subnet_offset
  security_group_ids = module.vpc.security_group_ids
  instance_name      = var.master_name
  instance_count     = var.master.count
  instance_cores     = var.master.cores
  instance_core_fraction = var.master.core_fraction
  instance_memory    = var.master.ram
  image_id           = var.image_id
  public_ip          = true
  private_key        = var.private_key

  metadata = {
    user-data          = data.template_file.cloudinit.rendered
    serial-port-enable = 1
  }

}

data template_file "cloudinit" {
  template = file("./cloud-init.yml")

  vars = {
    username           = var.username
    ssh_public_key     = file(var.public_key)
  }
}
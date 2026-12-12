module "vpc" {
  source          = "./vpc"
  env_name        = var.env_name
  subnets         = var.subnets
  ingress_ports   = var.ingress_ports
  sg_ingress_list = var.sg_ingress_list
  static_ip_zones = merge(
    { for i in range(var.master.count) : "${var.master_name}-${i}" =>
        element(var.subnets[*].zone, i + var.subnet_offset) },
    { for i in range(var.worker.count) : "${var.worker_name}-${i}" =>
        element(var.subnets[*].zone, i + var.subnet_offset + var.master.count) }
  )
}

terraform {
  required_providers {
    yandex = {
      source = "yandex-cloud/yandex"
    }
  }
  required_version = ">1.12.0"
}

locals {
  labels = length(keys(var.labels)) >0 ? var.labels: {
    "env"=var.env_name
  }
}

resource "yandex_compute_instance" "vm" {
  count = var.instance_count

  name               = var.env_name == null ? "${var.instance_name}-${count.index}" : "${var.env_name}-${var.instance_name}-${count.index+1}"
  platform_id        = var.platform
  hostname           = var.env_name == null ? "${var.instance_name}-${count.index}" : "${var.env_name}-${var.instance_name}-${count.index+1}"
  zone               = element(var.subnet_zones, count.index + var.subnet_offset)
  service_account_id = var.service_account_id
  scheduling_policy {
    preemptible = var.preemptible
  }
  
  resources {
    cores         = var.instance_cores
    memory        = var.instance_memory
    core_fraction = var.instance_core_fraction
  }

  boot_disk {
    initialize_params {
      image_id = var.image_id
      type     = var.boot_disk_type
      size     = var.boot_disk_size
    }
  }

  network_interface {
    subnet_id  = element(var.subnet_ids, count.index + var.subnet_offset)
    nat        = var.public_ip
    nat_ip_address = var.nat_ips["${var.instance_name}-${count.index}"]
    ip_address = var.known_internal_ip
    security_group_ids = var.security_group_ids
  }

  metadata = {
    for k, v in var.metadata : k => v
  }
  
  labels = {
    for k, v in local.labels : k => v
  }

  allow_stopping_for_update = true
}
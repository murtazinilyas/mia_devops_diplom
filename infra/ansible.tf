resource "local_file" "config_hosts_cfg" {
  content = local.hosts_content
  filename = "${var.config_dir}/hosts.cfg"
}

resource "null_resource" "config_hosts_hash" {
  triggers = {
    hosts_hash = local_file.config_hosts_cfg.content_base64sha256
  }
  depends_on = [local_file.config_hosts_cfg]
}

resource "null_resource" "helm_install" {
  triggers = {
    cluster_ready = null_resource.kubespray_install.id
    playbook      = filemd5("${var.config_dir}/helm_install.yml")
  }

  provisioner "local-exec" {
    command     = "ansible-playbook -i ${var.config_dir}/hosts.cfg ${var.config_dir}/helm_install.yml"
    interpreter = ["bash", "-c"]
    working_dir = var.config_dir
  }

  depends_on = [null_resource.kubespray_install, local_file.config_hosts_cfg]
}

resource "null_resource" "ingress_install" {
  triggers = {
    helm_done = null_resource.helm_install.id
    playbook        = filemd5("${var.config_dir}/ingress_install.yml")
  }

  provisioner "local-exec" {
    command     = "ansible-playbook -i ${var.config_dir}/hosts.cfg ${var.config_dir}/ingress_install.yml"
    interpreter = ["bash", "-c"]
    working_dir = var.config_dir
  }

  depends_on = [null_resource.helm_install]
}

resource "null_resource" "monitoring_install" {
  triggers = {
    ingress_done = null_resource.ingress_install.id
    playbook        = filemd5("${var.config_dir}/monitoring_install.yml")
  }

  provisioner "local-exec" {
    command     = "ansible-playbook -i ${var.config_dir}/hosts.cfg ${var.config_dir}/monitoring_install.yml"
    interpreter = ["bash", "-c"]
    working_dir = var.config_dir
  }

  depends_on = [null_resource.ingress_install]
}

resource "null_resource" "test_app_install" {
  triggers = {
    monitoring_done = null_resource.monitoring_install.id
    playbook        = filemd5("${var.config_dir}/test_app_install.yml")
  }

  provisioner "local-exec" {
    command     = "ansible-playbook -i ${var.config_dir}/hosts.cfg ${var.config_dir}/test_app_install.yml"
    interpreter = ["bash", "-c"]
    working_dir = var.config_dir
  }

  depends_on = [null_resource.monitoring_install]
}

resource "null_resource" "deployer_sa_create" {
  triggers = {
    test_app_done = null_resource.test_app_install.id
    playbook        = filemd5("${var.config_dir}/deployer_sa_create.yml")
  }

  provisioner "local-exec" {
    command     = "ansible-playbook -i ${var.config_dir}/hosts.cfg ${var.config_dir}/deployer_sa_create.yml"
    interpreter = ["bash", "-c"]
    working_dir = var.config_dir
  }

  depends_on = [null_resource.test_app_install]
}
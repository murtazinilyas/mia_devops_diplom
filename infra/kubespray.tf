resource "local_file" "kubespray_hosts_cfg" {
  content = local.hosts_content
  filename = "${var.kubespray_dir}/hosts.cfg"
}

resource "null_resource" "kubespray_hosts_hash" {
  triggers = {
    hosts_hash = local_file.kubespray_hosts_cfg.content_base64sha256
  }
  depends_on = [local_file.kubespray_hosts_cfg]
}

resource "null_resource" "kubespray_install" {
  triggers = {
    inventory   = local_file.kubespray_hosts_cfg.content_base64sha256
    cluster_yml = filemd5("${var.kubespray_playbook_dir}/cluster.yml")
  }

  provisioner "local-exec" {
    command     = "ansible-playbook -i ${var.kubespray_dir}/hosts.cfg ${var.kubespray_playbook_dir}/cluster.yml"
    interpreter = ["bash", "-c"]
    working_dir = var.kubespray_playbook_dir
  }

  depends_on = [local_file.kubespray_hosts_cfg]
}
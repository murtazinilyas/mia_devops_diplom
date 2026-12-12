###cloud vars
variable "public_key" {
  type    = string
  default = "/home/van/.ssh/id_ed25519.pub"
  description = "Path to public key"
}

variable "private_key" {
  type    = string
  default = "/home/van/.ssh/id_ed25519"
  description = "Path to private key"
}

variable "username" {
  type    = string
  default = "user"
  description = "Username"
}

variable "subnets" {
  type    = list(object({zone = string, cidr = list(string)}))
  default = [
    { zone = "ru-central1-a", cidr = ["192.168.0.0/24"]},
    { zone = "ru-central1-d", cidr = ["192.168.1.0/24"]},
    { zone = "ru-central1-e", cidr = ["192.168.2.0/24"]},
    ]
}

variable "ingress_ports" {
  type = map(string)
  default = {
    "SSH access"                     = "22",
    "HTTP access"                    = "80",
    "HTTPS access"                   = "443", 
    "K8s API access"                 = "6443"
    "kube-scheduler access"          = "10259"
    "kube-controller-manager access" = "10257"
    "kube-proxy access"              = "10256"
  }
  description = "Ingress ports."
}

variable "sg_ingress_list" {
  description = "secrules ingress"
  type = list(object(
    {
      protocol       = string
      description    = string
      v4_cidr_blocks = list(string)
      port           = optional(number)
      from_port      = optional(number)
      to_port        = optional(number)
  }))
  default = [
    {
      protocol          = "ANY"
      description       = "Self security group rule"
      v4_cidr_blocks    = ["0.0.0.0/0"]
      predefined_target = "self_security_group"
      from_port         = 0
      to_port           = 65535
    },
    {
      protocol       = "TCP"
      description    = "NodePort Services"
      v4_cidr_blocks = ["0.0.0.0/0"]
      from_port      = 30000
      to_port        = 32767
    },
    {
      protocol       = "UDP"
      description    = "NodePort Services"
      v4_cidr_blocks = ["0.0.0.0/0"]
      from_port      = 30000
      to_port        = 32767
    },
  ]
}

variable "env_name" {
  type        = string
  default     = "mia-devops-diplom"
  description = "Environment name"
}

variable "kubespray_dir" {
  type        = string
  default     = "/home/van/homeworks/yc_dip/kubespray/inventory/mycluster"
}

variable "kubespray_playbook_dir" {
  type        = string
  default     = "/home/van/homeworks/yc_dip/kubespray"
  description = "Playbook directory"
}

variable "config_dir" {
  type        = string
  default     = "/home/van/homeworks/yc_dip/config"
}

variable "image_id" {
  type    = string
  default = "fd8hs46n44ou616ibm83"
}

variable "master_name" {
  type    = string
  default = "master-node"
}

variable "master" {
  type = map(number)
  default = {
    count = 1
    cores = 2
    core_fraction = 20
    ram = 4
  }
}

variable "worker_name" {
  type    = string
  default = "worker-node"
}

variable "worker" {
  type = map(number)
  default = {
    count = 2
    ram = 2
  }
}

variable "subnet_offset" {
  type        = number
  default     = 0
}
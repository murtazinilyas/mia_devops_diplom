resource "yandex_storage_bucket" "mia-bucket" {
  anonymous_access_flags {
    read        = false
    list        = false
    config_read = false
  }
  bucket                  = "mia-devops-diplom"  
  default_storage_class   = "STANDARD"
  disabled_statickey_auth = false
  folder_id               = local.folder_id
  max_size                = 1073741824
  versioning {
    enabled = false
  }
}
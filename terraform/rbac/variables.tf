variable "SF_ORGANIZATION_NAME" {
  type    = string
  default = "IVUTLPR"
}

variable "SF_ACCOUNT_NAME" {
  type = string
}

variable "SF_USERNAME" {
  type      = string
  sensitive = true
}

variable "SF_PRIVATE_KEY" {
  type      = string
  sensitive = true
}

variable "SF_PRIVATE_KEY_PASSPHRASE" {
  type      = string
  sensitive = true
  default   = ""
}

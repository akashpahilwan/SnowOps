variable "SF_ORGANIZATION_NAME" {
  type      = string
  sensitive = false
  default   = "pahilwanacademy"
}

variable "SF_ACCOUNT_NAME" {
  type      = string
  sensitive = false
}

variable "SF_USERNAME" {
  type      = string
  sensitive = true
}

variable "SF_PRIVATE_KEY" {
  type      = string
  sensitive = true
  default   = <<EOF
-----BEGIN PRIVATE KEY-----
REPLACE_WITH_PRIVATE_KEY
-----END PRIVATE KEY-----
EOF
}

variable "SF_PRIVATE_KEY_PASSPHRASE" {
  type      = string
  sensitive = true
  default   = ""
}

variable "SF_ROLE" {
  type    = string
  default = "SYSADMIN"
}

variable "SF_WAREHOUSE" {
  type    = string
}

variable "SF_ENV" {
  type        = string
  description = "Environment identifier stamped on every table via _SNOWFLAKE_ENV column (DEV, QA, PROD)"
}

variable "SF_DEV_DB" {
  type    = string
  default = "DEV_DB"
}

variable "SF_QA_DB" {
  type    = string
  default = "QA_DB"
}

variable "SF_PROD_DB" {
  type    = string
  default = "PROD_DB"
}

variable "project_id" {
  description = "GCP project in which the Cloud SQL instance and secret are created."
  type        = string
}

variable "region" {
  description = "Region for the Cloud SQL instance."
  type        = string
}

variable "instance_name" {
  description = "Name of the Cloud SQL instance."
  type        = string
}

variable "database_version" {
  description = "Cloud SQL PostgreSQL engine version."
  type        = string
  default     = "POSTGRES_16"
}

variable "tier" {
  description = "Machine tier for the instance (e.g. db-f1-micro for dev, a db-custom-* tier for prod). Shared-core tiers do not support regional HA."
  type        = string
}

variable "availability_type" {
  description = "ZONAL (single zone) or REGIONAL (synchronous standby in a second zone for automatic failover)."
  type        = string

  validation {
    condition     = contains(["ZONAL", "REGIONAL"], var.availability_type)
    error_message = "availability_type must be either ZONAL or REGIONAL."
  }
}

variable "disk_size" {
  description = "Initial data disk size in GB. Autoresize is enabled, so this is a floor rather than a cap."
  type        = number
  default     = 10
}

variable "deletion_protection" {
  description = "When true, the instance cannot be destroyed until this is flipped off. On in prod, off in dev."
  type        = bool
}

variable "backup_enabled" {
  description = "Whether automated backups run."
  type        = bool
}

variable "point_in_time_recovery_enabled" {
  description = "Whether write-ahead-log archiving is on, enabling restore to any point within the retention window. Requires backup_enabled."
  type        = bool
}

variable "backup_start_time" {
  description = "Daily backup start time in UTC (HH:MM). Ignored when backups are disabled."
  type        = string
  default     = "03:00"
}

variable "transaction_log_retention_days" {
  description = "Days of transaction logs kept for point-in-time recovery (1-7). Ignored when PITR is disabled."
  type        = number
  default     = 7
}

variable "database_flags" {
  description = "Optional list of Cloud SQL database flags to set on the instance."
  type = list(object({
    name  = string
    value = string
  }))
  default = []
}

variable "database_name" {
  description = "Name of the application database created inside the instance."
  type        = string
}

variable "database_user" {
  description = "Name of the application database user."
  type        = string
}

variable "database_url_secret_id" {
  description = "Secret Manager secret id under which the assembled DATABASE_URL is stored."
  type        = string
}

variable "network_self_link" {
  description = "Self link of the VPC the instance attaches to via its private IP. Supplied by the networking module."
  type        = string
}

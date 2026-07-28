# All environment-specific behaviour is expressed as values for these variables.
# dev and prod share this file verbatim; environments differ only in the values
# supplied to it.
#
# Values reach this module two ways, both of which keep project specifics out of
# version control:
#   - Locally:  terraform.tfvars (gitignored; copy from terraform.tfvars.example).
#   - In CI:    TF_VAR_* environment variables set from per-environment GitHub
#               Variables (see .github/workflows/terraform.yml and the README).
#
# Variables WITHOUT a default are the per-environment differentiators that must
# always be supplied (project id and the dev/prod hardening profile). Variables
# WITH a default are universal across both environments — dev and prod live in
# separate projects, so identical names do not collide — and only need
# overriding for a non-standard case.

variable "project_id" {
  description = "GCP project id for this environment. No default: always supplied per environment."
  type        = string
}

variable "region" {
  description = "Region all resources are created in."
  type        = string
  default     = "us-central1"
}

variable "environment" {
  description = "Short environment name (e.g. dev, prod). Surfaced to the app as the ENVIRONMENT variable."
  type        = string
}

# --- Networking ---

variable "network_name" {
  description = "Name of the VPC. Universal default; safe to share across environments because they live in separate projects."
  type        = string
  default     = "bookings-vpc"
}

variable "subnet_cidr" {
  description = "CIDR range for the regional subnet."
  type        = string
  default     = "10.10.0.0/24"
}

variable "create_vpc_connector" {
  description = "Whether to create a serverless VPC connector. Off by default; the database is reached over the Cloud SQL socket, not the VPC."
  type        = bool
  default     = false
}

variable "vpc_connector_cidr" {
  description = "Unused /28 for the serverless VPC connector, required only when create_vpc_connector is true."
  type        = string
  default     = null
}

# --- Database ---

variable "db_instance_name" {
  description = "Name of the Cloud SQL instance. Universal default; separate projects keep it unique per environment."
  type        = string
  default     = "bookings-db"
}

variable "db_version" {
  description = "Cloud SQL PostgreSQL engine version."
  type        = string
  default     = "POSTGRES_16"
}

variable "db_tier" {
  description = "Cloud SQL machine tier. Per-environment differentiator (db-f1-micro for dev; a db-custom-* tier for prod). No default: always supplied."
  type        = string
}

variable "db_availability_type" {
  description = "ZONAL for dev, REGIONAL for prod. Per-environment differentiator, always supplied."
  type        = string
}

variable "db_disk_size" {
  description = "Initial data disk size in GB (autoresize is on)."
  type        = number
  default     = 10
}

variable "db_deletion_protection" {
  description = "Whether the instance is protected from deletion."
  type        = bool
}

variable "db_backup_enabled" {
  description = "Whether automated backups run."
  type        = bool
}

variable "db_point_in_time_recovery_enabled" {
  description = "Whether point-in-time recovery (WAL archiving) is on. Requires db_backup_enabled."
  type        = bool
}

variable "db_transaction_log_retention_days" {
  description = "Days of transaction logs retained for PITR (1-7). Ignored when PITR is off."
  type        = number
  default     = 7
}

variable "db_name" {
  description = "Name of the application database."
  type        = string
  default     = "bookings"
}

variable "db_user" {
  description = "Name of the application database user."
  type        = string
  default     = "bookings_app"
}

variable "database_url_secret_id" {
  description = "Secret Manager secret id for the assembled DATABASE_URL. Universal default."
  type        = string
  default     = "bookings-database-url"
}

# --- Application service (Cloud Run) ---

variable "service_name" {
  description = "Name of the Cloud Run service."
  type        = string
  default     = "bookings-api"
}

variable "service_account_id" {
  description = "Account id for the service's dedicated runtime service account. Universal default."
  type        = string
  default     = "bookings-api-run"
}

variable "image" {
  description = "Initial container image. After first apply the live image is managed by CD and ignored by Terraform. Universal default (a public placeholder image) so the first apply has something to deploy."
  type        = string
  default     = "us-docker.pkg.dev/cloudrun/container/hello"
}

variable "run_min_instances" {
  description = "Minimum Cloud Run instances. Per-environment differentiator: 0 in dev (scale to zero), >0 in prod (warm). No default: always supplied."
  type        = number
}

variable "run_max_instances" {
  description = "Maximum Cloud Run instances."
  type        = number
  default     = 4
}

variable "run_cpu" {
  description = "CPU limit per instance."
  type        = string
  default     = "1"
}

variable "run_memory" {
  description = "Memory limit per instance."
  type        = string
  default     = "512Mi"
}

variable "allow_unauthenticated" {
  description = "Whether the service accepts unauthenticated requests (run.invoker granted to allUsers)."
  type        = bool
  default     = true
}

variable "health_check_path" {
  description = "HTTP path the liveness probe requests."
  type        = string
  default     = "/healthz"
}

variable "secret_key_secret_id" {
  description = "Secret Manager secret id for the generated application signing key. Universal default."
  type        = string
  default     = "bookings-secret-key"
}

# --- Artifact Registry ---

variable "artifact_repository_id" {
  description = "Repository id for the Docker Artifact Registry."
  type        = string
  default     = "bookings-api"
}

variable "artifact_keep_recent_count" {
  description = "Number of most-recent image versions the cleanup policy retains."
  type        = number
  default     = 10
}

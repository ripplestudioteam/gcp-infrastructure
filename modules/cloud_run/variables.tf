variable "project_id" {
  description = "GCP project in which the service and its service account are created."
  type        = string
}

variable "region" {
  description = "Region (Cloud Run location) for the service."
  type        = string
}

variable "service_name" {
  description = "Name of the Cloud Run service."
  type        = string
}

variable "service_account_id" {
  description = "Account id (the part before the @) for the dedicated runtime service account."
  type        = string
}

variable "image" {
  description = "Container image to deploy. This is the initial value only; after creation the live image is managed by CD and ignored by Terraform."
  type        = string
}

variable "container_port" {
  description = "Port the container listens on and that probes target."
  type        = number
  default     = 8080
}

variable "cpu" {
  description = "CPU limit per instance (e.g. \"1\", \"2\")."
  type        = string
  default     = "1"
}

variable "memory" {
  description = "Memory limit per instance (e.g. \"512Mi\", \"1Gi\")."
  type        = string
  default     = "512Mi"
}

variable "min_instances" {
  description = "Minimum number of instances. 0 allows scale-to-zero; a value above 0 keeps warm instances to avoid cold starts."
  type        = number
  default     = 0
}

variable "max_instances" {
  description = "Maximum number of instances the service may scale to."
  type        = number
  default     = 4
}

variable "ingress" {
  description = "Ingress setting: INGRESS_TRAFFIC_ALL, INGRESS_TRAFFIC_INTERNAL_ONLY, or INGRESS_TRAFFIC_INTERNAL_LOAD_BALANCER."
  type        = string
  default     = "INGRESS_TRAFFIC_ALL"
}

variable "allow_unauthenticated" {
  description = "When true, grants run.invoker to allUsers so the service accepts unauthenticated requests."
  type        = bool
  default     = false
}

variable "env" {
  description = "Plain (non-secret) environment variables, as a name => value map."
  type        = map(string)
  default     = {}
}

variable "secret_env" {
  description = "Secret-backed environment variables. The map key is the env var name; secret_id is the Secret Manager secret and version is usually \"latest\"."
  type = map(object({
    secret_id = string
    version   = string
  }))
  default = {}
}

variable "cloudsql_instance" {
  description = "Connection name (project:region:instance) of a Cloud SQL instance to mount as a unix socket, or null for no database."
  type        = string
  default     = null
}

variable "health_check_path" {
  description = "HTTP path the liveness probe requests."
  type        = string
  default     = "/healthz"
}

variable "startup_probe_initial_delay" {
  description = "Seconds to wait before the first startup probe."
  type        = number
  default     = 0
}

variable "startup_probe_failure_threshold" {
  description = "Consecutive startup-probe failures tolerated before the container is considered failed. With a 10s period this is roughly the cold-start budget."
  type        = number
  default     = 30
}

variable "liveness_probe_initial_delay" {
  description = "Seconds to wait after startup succeeds before the first liveness probe."
  type        = number
  default     = 10
}

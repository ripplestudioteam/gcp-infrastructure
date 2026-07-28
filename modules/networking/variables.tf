variable "project_id" {
  description = "GCP project in which the network resources are created."
  type        = string
}

variable "region" {
  description = "Region for the subnet and, if enabled, the serverless VPC connector."
  type        = string
}

variable "network_name" {
  description = "Name of the VPC. Also used as the prefix for the subnet, the PSA range, and the connector."
  type        = string
}

variable "subnet_cidr" {
  description = "Primary CIDR range for the regional subnet."
  type        = string
}

variable "private_services_prefix_length" {
  description = "Prefix length for the range reserved for Private Services Access. A /24 leaves Google room to allocate managed-service IPs (Cloud SQL and any future peered services)."
  type        = number
  default     = 24
}

variable "create_vpc_connector" {
  description = "Whether to create a Serverless VPC Access connector. Not required for Cloud SQL access over the unix socket; enable only if Cloud Run must reach other private-IP resources."
  type        = bool
  default     = false
}

variable "vpc_connector_cidr" {
  description = "Unused /28 CIDR for the serverless VPC connector. Required only when create_vpc_connector is true."
  type        = string
  default     = null
}

variable "vpc_connector_min_instances" {
  description = "Minimum connector instances. The platform floor is 2."
  type        = number
  default     = 2
}

variable "vpc_connector_max_instances" {
  description = "Maximum connector instances the connector may scale to."
  type        = number
  default     = 3
}

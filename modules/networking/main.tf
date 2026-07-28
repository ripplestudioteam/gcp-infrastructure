# ---------------------------------------------------------------------------
# Networking module
#
# The private foundation the rest of the stack sits on: a custom-mode VPC, one
# regional subnet, and the Private Services Access peering that Cloud SQL needs
# in order to expose a private (non-internet) IP.
# ---------------------------------------------------------------------------

# Custom-mode (auto_create_subnetworks = false) rather than auto-mode: auto-mode
# silently creates a subnet in every region with fixed, hard-to-change CIDRs.
# One explicit subnet keeps the address plan legible and free of surprise ranges.
resource "google_compute_network" "vpc" {
  name                    = var.network_name
  project                 = var.project_id
  auto_create_subnetworks = false

  # This stack is single-region by design, so regional routing keeps route
  # advertisement scoped rather than propagating across a global fabric we do
  # not use.
  routing_mode = "REGIONAL"
}

resource "google_compute_subnetwork" "subnet" {
  name          = "${var.network_name}-${var.region}"
  project       = var.project_id
  region        = var.region
  network       = google_compute_network.vpc.id
  ip_cidr_range = var.subnet_cidr

  # Lets instances without external IPs reach Google APIs (Secret Manager,
  # Artifact Registry) over Google's backbone instead of the public internet.
  private_ip_google_access = true
}

# A dedicated range handed to Google's managed-services tenancy. Cloud SQL's
# private IP is allocated out of this block, so it must not overlap the subnet
# range above.
resource "google_compute_global_address" "private_services" {
  name          = "${var.network_name}-psa"
  project       = var.project_id
  purpose       = "VPC_PEERING"
  address_type  = "INTERNAL"
  prefix_length = var.private_services_prefix_length
  network       = google_compute_network.vpc.id
}

# The VPC peering to the servicenetworking tenant project. Any Cloud SQL
# instance with a private IP attaches to the network through THIS connection,
# which is why it must exist before such an instance is created. The database
# module is wired to depend on this module so that ordering holds (see
# environments/*/main.tf).
resource "google_service_networking_connection" "private_vpc_connection" {
  network                 = google_compute_network.vpc.id
  service                 = "servicenetworking.googleapis.com"
  reserved_peering_ranges = [google_compute_global_address.private_services.name]
}

# Optional Serverless VPC Access connector. This stack does NOT need it to reach
# the database (Cloud Run uses the mounted Cloud SQL unix socket, not the VPC),
# so it is off by default. It exists as a toggle so an environment that later
# needs Cloud Run to reach *other* private-IP resources can enable it through a
# variable rather than forking the module.
resource "google_vpc_access_connector" "connector" {
  count = var.create_vpc_connector ? 1 : 0

  name          = "${var.network_name}-vpcc"
  project       = var.project_id
  region        = var.region
  network       = google_compute_network.vpc.name
  ip_cidr_range = var.vpc_connector_cidr

  min_instances = var.vpc_connector_min_instances
  max_instances = var.vpc_connector_max_instances

  lifecycle {
    precondition {
      condition     = var.vpc_connector_cidr != null
      error_message = "vpc_connector_cidr must be set (an unused /28) when create_vpc_connector is true."
    }
  }
}

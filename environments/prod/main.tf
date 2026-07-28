# ---------------------------------------------------------------------------
# Root configuration for the bookings-api stack.
#
# This file is identical across environments: dev and prod differ ONLY in the
# variable values supplied through terraform.tfvars. If prod ever needs a
# resource dev does not have, the right fix is a new module variable, not a
# forked root.
# ---------------------------------------------------------------------------

provider "google" {
  project = var.project_id
  region  = var.region
}

# Enable the APIs the stack depends on. disable_on_destroy = false means tearing
# down this stack never disables an API that another workload in the same
# project might rely on.
resource "google_project_service" "services" {
  for_each = toset([
    "run.googleapis.com",
    "sqladmin.googleapis.com",
    "secretmanager.googleapis.com",
    "artifactregistry.googleapis.com",
    "servicenetworking.googleapis.com",
    "compute.googleapis.com",
    "vpcaccess.googleapis.com",
    "iam.googleapis.com",
  ])

  project            = var.project_id
  service            = each.value
  disable_on_destroy = false
}

# Container registry the CD pipeline pushes to and Cloud Run pulls from. The
# cleanup policies keep it from growing without bound.
resource "google_artifact_registry_repository" "images" {
  project       = var.project_id
  location      = var.region
  repository_id = var.artifact_repository_id
  format        = "DOCKER"

  cleanup_policies {
    id     = "keep-recent"
    action = "KEEP"
    most_recent_versions {
      keep_count = var.artifact_keep_recent_count
    }
  }

  cleanup_policies {
    id     = "delete-untagged"
    action = "DELETE"
    condition {
      tag_state  = "UNTAGGED"
      older_than = "604800s" # 7 days
    }
  }

  depends_on = [google_project_service.services]
}

module "networking" {
  source = "../../modules/networking"

  project_id           = var.project_id
  region               = var.region
  network_name         = var.network_name
  subnet_cidr          = var.subnet_cidr
  create_vpc_connector = var.create_vpc_connector
  vpc_connector_cidr   = var.vpc_connector_cidr

  depends_on = [google_project_service.services]
}

module "database" {
  source = "../../modules/database"

  project_id                     = var.project_id
  region                         = var.region
  instance_name                  = var.db_instance_name
  database_version               = var.db_version
  tier                           = var.db_tier
  availability_type              = var.db_availability_type
  disk_size                      = var.db_disk_size
  deletion_protection            = var.db_deletion_protection
  backup_enabled                 = var.db_backup_enabled
  point_in_time_recovery_enabled = var.db_point_in_time_recovery_enabled
  transaction_log_retention_days = var.db_transaction_log_retention_days
  database_name                  = var.db_name
  database_user                  = var.db_user
  database_url_secret_id         = var.database_url_secret_id
  network_self_link              = module.networking.network_self_link

  # The Cloud SQL private IP attaches through the Private Services Access peering
  # created in the networking module. Depending on the whole module guarantees
  # that peering is established before the instance is created — the instance's
  # private_network reference alone only orders it after the VPC, not the peering.
  depends_on = [module.networking]
}

# Application signing key. Generated here rather than in a module because it is
# app-specific configuration, not a property of any single piece of
# infrastructure. Written straight to Secret Manager; no human ever sees it.
resource "random_password" "secret_key" {
  length  = 50
  special = true
}

resource "google_secret_manager_secret" "secret_key" {
  project   = var.project_id
  secret_id = var.secret_key_secret_id

  replication {
    auto {}
  }

  depends_on = [google_project_service.services]
}

resource "google_secret_manager_secret_version" "secret_key" {
  secret      = google_secret_manager_secret.secret_key.id
  secret_data = random_password.secret_key.result
}

module "cloud_run" {
  source = "../../modules/cloud_run"

  project_id         = var.project_id
  region             = var.region
  service_name       = var.service_name
  service_account_id = var.service_account_id
  image              = var.image

  min_instances = var.run_min_instances
  max_instances = var.run_max_instances
  cpu           = var.run_cpu
  memory        = var.run_memory

  allow_unauthenticated = var.allow_unauthenticated
  cloudsql_instance     = module.database.instance_connection_name
  health_check_path     = var.health_check_path

  env = {
    ENVIRONMENT = var.environment
  }

  # DATABASE_URL and SECRET_KEY are injected from Secret Manager at revision
  # start. The module grants this service's account secretAccessor on exactly
  # these two secrets and nothing else.
  secret_env = {
    DATABASE_URL = {
      secret_id = module.database.database_url_secret_id
      version   = "latest"
    }
    SECRET_KEY = {
      secret_id = google_secret_manager_secret.secret_key.secret_id
      version   = "latest"
    }
  }

  depends_on = [google_project_service.services]
}

# ---------------------------------------------------------------------------
# Database module
#
# A Cloud SQL for PostgreSQL instance on a private IP, its application database
# and user, a generated password no human ever sees, and the assembled
# DATABASE_URL written to Secret Manager for the service to consume.
# ---------------------------------------------------------------------------

# Generated once and stored only in Terraform state and Secret Manager. `special`
# is disabled so the password is URL-safe and needs no escaping when embedded in
# the DATABASE_URL below.
resource "random_password" "db" {
  length  = 32
  special = false
}

resource "google_sql_database_instance" "postgres" {
  name    = var.instance_name
  project = var.project_id
  region  = var.region

  database_version    = var.database_version
  deletion_protection = var.deletion_protection

  settings {
    tier              = var.tier
    availability_type = var.availability_type
    disk_size         = var.disk_size
    disk_autoresize   = true

    ip_configuration {
      # No public IP. The instance is reachable only through the VPC peering,
      # so nothing about this database is exposed to the internet.
      ipv4_enabled    = false
      private_network = var.network_self_link
    }

    backup_configuration {
      enabled = var.backup_enabled
      # Point-in-time recovery requires backups; environments keep the two flags
      # consistent (both on in prod, both off in dev).
      point_in_time_recovery_enabled = var.point_in_time_recovery_enabled
      start_time                     = var.backup_start_time
      transaction_log_retention_days = var.transaction_log_retention_days
    }

    dynamic "database_flags" {
      for_each = var.database_flags
      content {
        name  = database_flags.value.name
        value = database_flags.value.value
      }
    }
  }

  # The private IP is drawn from the Private Services Access peering created in
  # the networking module. Environments declare depends_on = [module.networking]
  # on this module so the peering is fully established before the instance is
  # created; without that ordering the instance creation fails.
}

resource "google_sql_database" "app" {
  name     = var.database_name
  project  = var.project_id
  instance = google_sql_database_instance.postgres.name
}

resource "google_sql_user" "app" {
  name     = var.database_user
  project  = var.project_id
  instance = google_sql_database_instance.postgres.name
  password = random_password.db.result
}

locals {
  # Cloud Run mounts the instance's unix socket at /cloudsql/<connection_name>.
  # The libpq/SQLAlchemy URL form for a unix socket leaves the netloc host empty
  # and passes the socket directory in the `host` query parameter.
  database_url = format(
    "postgresql://%s:%s@/%s?host=/cloudsql/%s",
    google_sql_user.app.name,
    random_password.db.result,
    google_sql_database.app.name,
    google_sql_database_instance.postgres.connection_name,
  )
}

resource "google_secret_manager_secret" "database_url" {
  project   = var.project_id
  secret_id = var.database_url_secret_id

  replication {
    auto {}
  }
}

resource "google_secret_manager_secret_version" "database_url" {
  secret      = google_secret_manager_secret.database_url.id
  secret_data = local.database_url
}

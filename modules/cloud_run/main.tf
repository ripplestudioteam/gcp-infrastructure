# ---------------------------------------------------------------------------
# Cloud Run module
#
# A Cloud Run (v2) service with its own dedicated service account, environment
# values injected from Secret Manager, startup and liveness probes, and an
# optional Cloud SQL unix-socket mount.
# ---------------------------------------------------------------------------

# One service account per service, created inside the module. Scoping the
# identity to the service keeps every IAM grant below narrow: the service can
# reach exactly the secrets and the database it is given, and nothing else.
resource "google_service_account" "run" {
  project      = var.project_id
  account_id   = var.service_account_id
  display_name = "Runtime identity for ${var.service_name}"
}

# One secretAccessor grant per injected secret. Granting per-secret (rather than
# a project-wide role) keeps the service account's reach limited to the secrets
# it actually consumes.
resource "google_secret_manager_secret_iam_member" "secret_access" {
  for_each = var.secret_env

  project   = var.project_id
  secret_id = each.value.secret_id
  role      = "roles/secretmanager.secretAccessor"
  member    = google_service_account.run.member
}

# cloudsql.client is what lets the runtime open the mounted socket. Granted only
# when a Cloud SQL instance is actually attached, so a service with no database
# gets no database permissions.
resource "google_project_iam_member" "cloudsql_client" {
  count = var.cloudsql_instance != null ? 1 : 0

  project = var.project_id
  role    = "roles/cloudsql.client"
  member  = google_service_account.run.member
}

resource "google_cloud_run_v2_service" "service" {
  name     = var.service_name
  project  = var.project_id
  location = var.region
  ingress  = var.ingress

  template {
    service_account = google_service_account.run.email

    scaling {
      min_instance_count = var.min_instances
      max_instance_count = var.max_instances
    }

    # Attach the Cloud SQL instance to the execution environment. The socket
    # then appears inside the container under /cloudsql (see volume_mounts).
    dynamic "volumes" {
      for_each = var.cloudsql_instance != null ? [var.cloudsql_instance] : []
      content {
        name = "cloudsql"
        cloud_sql_instance {
          instances = [volumes.value]
        }
      }
    }

    containers {
      image = var.image

      ports {
        container_port = var.container_port
      }

      resources {
        limits = {
          cpu    = var.cpu
          memory = var.memory
        }
        # When the service can scale to zero, throttle CPU between requests so an
        # idle-but-not-zero instance is not billed for full vCPU. A warm service
        # (min_instances > 0) keeps the CPU always allocated instead.
        cpu_idle          = var.min_instances == 0
        startup_cpu_boost = true
      }

      # Plain, non-sensitive environment values.
      dynamic "env" {
        for_each = var.env
        content {
          name  = env.key
          value = env.value
        }
      }

      # Secret-backed environment values, resolved from Secret Manager when a
      # revision starts. The secret material never appears in the service spec.
      dynamic "env" {
        for_each = var.secret_env
        content {
          name = env.key
          value_source {
            secret_key_ref {
              secret  = env.value.secret_id
              version = env.value.version
            }
          }
        }
      }

      dynamic "volume_mounts" {
        for_each = var.cloudsql_instance != null ? [1] : []
        content {
          name       = "cloudsql"
          mount_path = "/cloudsql"
        }
      }

      # Gate traffic on the container actually being up. A TCP probe is used so
      # readiness does not depend on the HTTP stack being fully initialised, and
      # the generous failure threshold covers a cold start plus first-request
      # warmup.
      startup_probe {
        tcp_socket {
          port = var.container_port
        }
        initial_delay_seconds = var.startup_probe_initial_delay
        timeout_seconds       = 3
        period_seconds        = 10
        failure_threshold     = var.startup_probe_failure_threshold
      }

      # Restart a container that has wedged after starting successfully. This
      # points at the app's health endpoint.
      liveness_probe {
        http_get {
          path = var.health_check_path
          port = var.container_port
        }
        initial_delay_seconds = var.liveness_probe_initial_delay
        timeout_seconds       = 3
        period_seconds        = 30
        failure_threshold     = 3
      }
    }
  }

  lifecycle {
    # Continuous delivery updates the image on every deploy. If Terraform also
    # managed the image, each apply would revert the service to whatever image
    # the last apply pinned. Ignoring it hands image management to CD.
    # Tradeoff: `terraform plan` no longer reports which image is actually live.
    ignore_changes = [
      template[0].containers[0].image,
    ]
  }
}

# Public invocation is opt-in. When enabled, anyone can reach the service URL and
# authentication is expected to live inside the application. When disabled, only
# principals granted run.invoker can call it.
resource "google_cloud_run_v2_service_iam_member" "invoker" {
  count = var.allow_unauthenticated ? 1 : 0

  project  = var.project_id
  location = var.region
  name     = google_cloud_run_v2_service.service.name
  role     = "roles/run.invoker"
  member   = "allUsers"
}

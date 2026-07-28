output "instance_name" {
  description = "Name of the Cloud SQL instance."
  value       = google_sql_database_instance.postgres.name
}

output "instance_connection_name" {
  description = "Instance connection name in the form project:region:instance. Cloud Run mounts the socket at /cloudsql/<this>."
  value       = google_sql_database_instance.postgres.connection_name
}

output "database_url_secret_id" {
  description = "Secret Manager secret id holding the assembled DATABASE_URL. Passed to the Cloud Run module for injection."
  value       = google_secret_manager_secret.database_url.secret_id
}

output "database_name" {
  description = "Name of the application database."
  value       = google_sql_database.app.name
}

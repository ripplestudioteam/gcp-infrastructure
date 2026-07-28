output "service_uri" {
  description = "HTTPS URL of the deployed Cloud Run service."
  value       = module.cloud_run.service_uri
}

output "service_account_email" {
  description = "Runtime service account the CD pipeline deploys as."
  value       = module.cloud_run.service_account_email
}

output "instance_connection_name" {
  description = "Cloud SQL instance connection name (project:region:instance)."
  value       = module.database.instance_connection_name
}

output "artifact_registry_repository" {
  description = "Full path of the Artifact Registry repository images are pushed to."
  value       = google_artifact_registry_repository.images.id
}

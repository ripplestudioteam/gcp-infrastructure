output "service_uri" {
  description = "HTTPS URL of the deployed Cloud Run service."
  value       = google_cloud_run_v2_service.service.uri
}

output "service_name" {
  description = "Name of the Cloud Run service."
  value       = google_cloud_run_v2_service.service.name
}

output "service_account_email" {
  description = "Email of the dedicated runtime service account. CD grants this identity permission to be deployed as."
  value       = google_service_account.run.email
}

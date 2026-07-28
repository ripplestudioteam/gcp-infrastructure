output "network_id" {
  description = "Fully-qualified id of the VPC network."
  value       = google_compute_network.vpc.id
}

output "network_self_link" {
  description = "Self link of the VPC. Cloud SQL consumes this as its private_network."
  value       = google_compute_network.vpc.self_link
}

output "subnet_id" {
  description = "Id of the regional subnet."
  value       = google_compute_subnetwork.subnet.id
}

output "private_vpc_connection_id" {
  description = "Id of the Private Services Access peering. Consumers take a module-level dependency on networking so this exists before any private-IP Cloud SQL instance is created."
  value       = google_service_networking_connection.private_vpc_connection.id
}

output "vpc_connector_id" {
  description = "Id of the serverless VPC connector, or null when it is disabled."
  value       = var.create_vpc_connector ? google_vpc_access_connector.connector[0].id : null
}

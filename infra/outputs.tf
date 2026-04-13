# ──────────────────────────────────────────────────────────────────────────────
# Pill Cosby — Terraform Outputs
# ──────────────────────────────────────────────────────────────────────────────

output "static_ip" {
  description = "Reserved static external IP for the Pill Cosby GPU instance"
  value       = google_compute_address.pill_cosby_ip.address
}

output "instance_name" {
  description = "Name of the GCE instance"
  value       = google_compute_instance.pill_cosby.name
}

output "vllm_health_url" {
  description = "vLLM health check endpoint — should return 200 when model is loaded"
  value       = "http://${google_compute_address.pill_cosby_ip.address}:8000/health"
}

output "ssh_command" {
  description = "SSH into the instance for debugging"
  value       = "gcloud compute ssh admin@${google_compute_instance.pill_cosby.name} --zone=${var.gcp_zone} --project=${var.gcp_project}"
}

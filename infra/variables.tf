# ──────────────────────────────────────────────────────────────────────────────
# Pill Cosby — Terraform Variables
# ──────────────────────────────────────────────────────────────────────────────
#
# Prerequisites before running terraform apply:
#   1. Request NVIDIA_L4_GPUS quota in northamerica-northeast1 via GCP Console
#   2. Enable APIs: compute, iam, storage, logging, secretmanager
#   3. Create GCS bucket "pill-cosby-terraform-state" in northamerica-northeast1
#   4. Accept Gemma 4 E4B terms on HuggingFace + generate access token
#
# Provide values via terraform.tfvars (never committed):
#   pharmacy_ip    = "203.0.113.50"
#   gcp_project    = "pill-cosby-prod"
#   ssh_public_key = "ssh-ed25519 AAAA... admin@pharmacy"
#   hf_token       = "hf_..."
# ──────────────────────────────────────────────────────────────────────────────

variable "pharmacy_ip" {
  description = "Public IP of pharmacy machine — firewall allows only this IP on port 8000"
  type        = string
}

variable "gcp_project" {
  description = "GCP project ID"
  type        = string
}

variable "ssh_public_key" {
  description = "SSH public key for instance access (admin/debug only). Format: ssh-ed25519 AAAA... user@host"
  type        = string
  sensitive   = true
}

variable "hf_token" {
  description = "HuggingFace access token for downloading Gemma 4 E4B model weights. Stored in Secret Manager."
  type        = string
  sensitive   = true
}

# PHIPA hard constraint — data must stay in Montreal
variable "gcp_region" {
  description = "GCP region. PHIPA compliance requires northamerica-northeast1 (Montreal)."
  type        = string
  default     = "northamerica-northeast1"

  validation {
    condition     = var.gcp_region == "northamerica-northeast1"
    error_message = "PHIPA compliance violation: region must be northamerica-northeast1 (Montreal). Data must remain in Canada."
  }
}

variable "gcp_zone" {
  description = "GCP zone within the region"
  type        = string
  default     = "northamerica-northeast1-b"
}

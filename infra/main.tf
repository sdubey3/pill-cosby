# ──────────────────────────────────────────────────────────────────────────────
# Pill Cosby — GCP Infrastructure
# ──────────────────────────────────────────────────────────────────────────────
#
# Single pharmacy installation: one GPU instance for vLLM inference.
# PHIPA compliance: all resources in northamerica-northeast1 (Montreal).
#
# Architecture: g2-standard-4 (NVIDIA L4, 24GB VRAM) running Gemma 4 E4B-it
# via vLLM. Instance is stopped when idle and started on demand to keep costs
# at ~$40-45/mo vs ~$330/mo always-on.
# ──────────────────────────────────────────────────────────────────────────────

terraform {
  required_version = ">= 1.5"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 7.0"
    }
  }
}

provider "google" {
  project = var.gcp_project
  region  = var.gcp_region
}

# ──────────────────────────────────────────────────────────────────────────────
# Data Sources
# ──────────────────────────────────────────────────────────────────────────────

# Deep Learning VM image — Ubuntu 22.04 with NVIDIA driver 570 + CUDA pre-installed.
# Using a data source so terraform plan fails fast if the image family is deprecated.
data "google_compute_image" "dl_vm" {
  project = "deeplearning-platform-release"
  family  = "common-gpu-ubuntu-2204-nvidia-570"
}

# ──────────────────────────────────────────────────────────────────────────────
# Service Account
# ──────────────────────────────────────────────────────────────────────────────

resource "google_service_account" "pill_cosby" {
  account_id   = "pill-cosby-instance"
  display_name = "Pill Cosby GPU Instance"
  project      = var.gcp_project
}

# Logging only — no Storage, no PHI egress.
# Using _member (additive) not _binding (destructive).
resource "google_project_iam_member" "logging_writer" {
  project = var.gcp_project
  role    = "roles/logging.logWriter"
  member  = "serviceAccount:${google_service_account.pill_cosby.email}"
}

# ──────────────────────────────────────────────────────────────────────────────
# Secret Manager — HuggingFace Token
# ──────────────────────────────────────────────────────────────────────────────

# Replication pinned to Montreal only — PHIPA compliance.
resource "google_secret_manager_secret" "hf_token" {
  secret_id = "pill-cosby-hf-token"
  project   = var.gcp_project

  replication {
    user_managed {
      replicas {
        location = var.gcp_region
      }
    }
  }

  labels = {
    project = "pill-cosby"
    purpose = "model-download"
  }
}

resource "google_secret_manager_secret_version" "hf_token" {
  secret      = google_secret_manager_secret.hf_token.id
  secret_data = var.hf_token
}

# Grant access to the instance SA — scoped to this one secret, not project-wide.
resource "google_secret_manager_secret_iam_member" "hf_token_access" {
  secret_id = google_secret_manager_secret.hf_token.secret_id
  project   = var.gcp_project
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${google_service_account.pill_cosby.email}"
}

# ──────────────────────────────────────────────────────────────────────────────
# Static External IP
# ──────────────────────────────────────────────────────────────────────────────

# Reserved separately — survives instance stop/start cycles.
resource "google_compute_address" "pill_cosby_ip" {
  name         = "pill-cosby-static-ip"
  region       = var.gcp_region
  address_type = "EXTERNAL"
}

# ──────────────────────────────────────────────────────────────────────────────
# Compute Instance — g2-standard-4 (NVIDIA L4)
# ──────────────────────────────────────────────────────────────────────────────

resource "google_compute_instance" "pill_cosby" {
  name                      = "pill-cosby-gpu"
  machine_type              = "g2-standard-4"
  zone                      = var.gcp_zone
  allow_stopping_for_update = true
  tags                      = ["pill-cosby-server"]

  # L4 GPU is included in g2 machine type — no guest_accelerator block needed.

  boot_disk {
    auto_delete = false # Model weights persist on this disk across stop/start

    initialize_params {
      image = data.google_compute_image.dl_vm.self_link
      size  = 100
      type  = "pd-ssd"
    }
  }

  network_interface {
    network = "default"

    access_config {
      nat_ip = google_compute_address.pill_cosby_ip.address
    }
  }

  scheduling {
    on_host_maintenance = "TERMINATE" # Required for GPU instances
    automatic_restart   = false       # We manage restarts via stop/start logic
  }

  metadata = {
    startup-script = file("${path.module}/startup.sh")
    ssh-keys       = "admin:${var.ssh_public_key}"
  }

  service_account {
    email = google_service_account.pill_cosby.email
    # cloud-platform scope needed for Secret Manager access.
    # Actual permissions locked down via IAM: logging.logWriter + secretAccessor
    # on one secret only. Scopes are a legacy layer — IAM is the real gate.
    scopes = ["https://www.googleapis.com/auth/cloud-platform"]
  }

  labels = {
    project = "pill-cosby"
    managed = "terraform"
  }

  # Don't recreate instance if startup script is edited after first boot.
  # The sentinel file in the script prevents re-execution anyway.
  lifecycle {
    ignore_changes = [metadata["startup-script"]]
  }
}

# ──────────────────────────────────────────────────────────────────────────────
# Firewall Rules
# ──────────────────────────────────────────────────────────────────────────────

# Ingress: vLLM API access from pharmacy machine only.
resource "google_compute_firewall" "allow_pharmacy_ingress" {
  name    = "pill-cosby-allow-inference"
  network = "default"

  direction = "INGRESS"

  allow {
    protocol = "tcp"
    ports    = ["8000"]
  }

  source_ranges = ["${var.pharmacy_ip}/32"]
  target_tags   = ["pill-cosby-server"]

  description = "Allow vLLM inference access from pharmacy machine only"
}

# Egress: HTTPS for HuggingFace model download + Secret Manager API.
# Can be tightened or removed after initial model download.
resource "google_compute_firewall" "allow_egress_https" {
  name    = "pill-cosby-allow-hf-download"
  network = "default"

  direction = "EGRESS"

  allow {
    protocol = "tcp"
    ports    = ["443"]
  }

  destination_ranges = ["0.0.0.0/0"]
  target_tags        = ["pill-cosby-server"]

  description = "Allow HTTPS egress for model download and Secret Manager. Tighten after setup."
}

# ──────────────────────────────────────────────────────────────────────────────
# Terraform Remote State — GCS Backend
# ──────────────────────────────────────────────────────────────────────────────
#
# The state bucket must be created manually before running terraform init:
#
#   gcloud storage buckets create gs://pill-cosby-terraform-state \
#     --location=northamerica-northeast1 \
#     --uniform-bucket-level-access \
#     --public-access-prevention
#
#   gcloud storage buckets update gs://pill-cosby-terraform-state --versioning
#
# This bucket stores Terraform state ONLY — never PHI.
# ──────────────────────────────────────────────────────────────────────────────

terraform {
  backend "gcs" {
    bucket = "pill-cosby-terraform-state"
    prefix = "terraform/state"
  }
}

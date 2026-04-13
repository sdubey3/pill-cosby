#!/bin/bash
# ──────────────────────────────────────────────────────────────────────────────
# Pill Cosby — GCP Startup Script
# ──────────────────────────────────────────────────────────────────────────────
#
# Runs on first boot only (guarded by sentinel file).
# On subsequent stop/start cycles, systemd auto-restarts vLLM — this script
# exits immediately.
#
# The Deep Learning VM image provides: NVIDIA drivers (570), CUDA 12.8,
# PyTorch 2.7, Ubuntu 22.04. This script only needs to install uv, vLLM,
# and download the model.
# ──────────────────────────────────────────────────────────────────────────────

set -euo pipefail

SENTINEL="/opt/.pill-cosby-initialized"
LOGFILE="/var/log/pill-cosby-startup.log"

# Redirect all output to log file and console
exec > >(tee -a "$LOGFILE") 2>&1

echo "=== Pill Cosby startup script: $(date -u +%Y-%m-%dT%H:%M:%SZ) ==="

# Guard — only run full setup once
if [ -f "$SENTINEL" ]; then
    echo "Already initialized (sentinel exists). Exiting."
    exit 0
fi

echo "First boot — setting up inference server..."

# ── Step 1: Install uv ───────────────────────────────────────────────────────

echo "[1/6] Installing uv..."
curl -LsSf https://astral.sh/uv/install.sh | sh
export PATH="/root/.local/bin:$PATH"

# ── Step 2: Install Python 3.13.4 ────────────────────────────────────────────

echo "[2/6] Installing Python 3.13.4..."
uv python install 3.13.4

# ── Step 3: Install vLLM ─────────────────────────────────────────────────────

echo "[3/6] Installing vLLM..."
uv tool install vllm --python 3.13.4

# ── Step 4: Fetch HuggingFace token from Secret Manager ──────────────────────

echo "[4/6] Fetching HuggingFace token from Secret Manager..."
PROJECT_ID=$(curl -s -H "Metadata-Flavor: Google" \
    "http://metadata.google.internal/computeMetadata/v1/project/project-id")

export HUGGING_FACE_HUB_TOKEN=$(gcloud secrets versions access latest \
    --secret=pill-cosby-hf-token \
    --project="$PROJECT_ID")

# ── Step 5: Download model weights ───────────────────────────────────────────

echo "[5/6] Downloading google/gemma-4-E4B-it model weights..."
mkdir -p /opt/models

uv tool run huggingface-cli download google/gemma-4-E4B-it \
    --local-dir /opt/models/gemma-4-E4B-it \
    --local-dir-use-symlinks False \
    --quiet

# ── Step 6: Create and start systemd service ─────────────────────────────────

echo "[6/6] Creating vLLM systemd service..."
cat > /etc/systemd/system/vllm.service << 'SERVICEEOF'
[Unit]
Description=Pill Cosby vLLM Inference Server
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=root
Environment="PATH=/root/.local/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin"
ExecStart=/root/.local/bin/vllm serve /opt/models/gemma-4-E4B-it \
    --host 0.0.0.0 \
    --port 8000 \
    --disable-log-requests \
    --max-model-len 32768
Restart=always
RestartSec=10
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
SERVICEEOF

systemctl daemon-reload
systemctl enable vllm.service
systemctl start vllm.service

# ── Done ─────────────────────────────────────────────────────────────────────

touch "$SENTINEL"
echo "=== Setup complete: $(date -u +%Y-%m-%dT%H:%M:%SZ) ==="
echo "vLLM starting — check health at http://localhost:8000/health"

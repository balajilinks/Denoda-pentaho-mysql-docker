#!/usr/bin/env bash
set -euo pipefail

MOUNT_PATH="${S3_MOUNT_PATH:-/mnt/s3}"
BUCKET="${S3_BUCKET:-denodo-exports}"
ENDPOINT="${MINIO_ENDPOINT:-http://minio:9000}"

mkdir -p "${MOUNT_PATH}"
echo "${MINIO_ROOT_USER}:${MINIO_ROOT_PASSWORD}" > /etc/passwd-s3fs
chmod 600 /etc/passwd-s3fs

cleanup() {
    sync || true
    if mountpoint -q "${MOUNT_PATH}"; then
        echo "[python-extractor] Unmounting ${MOUNT_PATH} to flush S3 objects..."
        fusermount3 -u "${MOUNT_PATH}" || umount "${MOUNT_PATH}" || true
    fi
}
trap cleanup EXIT

echo "[python-extractor] Waiting for MinIO at ${ENDPOINT}..."
until curl -sf "${ENDPOINT}/minio/health/live" >/dev/null 2>&1; do
    sleep 2
done

echo "[python-extractor] Mounting S3 bucket s3://${BUCKET} -> ${MOUNT_PATH}..."
for attempt in $(seq 1 15); do
    if s3fs "${BUCKET}" "${MOUNT_PATH}" \
        -o passwd_file=/etc/passwd-s3fs \
        -o url="${ENDPOINT}" \
        -o use_path_request_style \
        -o allow_other \
        -o mp_umask=000 \
        -o nonempty; then
        break
    fi
    echo "[python-extractor] Mount attempt ${attempt} failed; retrying in 2s..."
    sleep 2
done

mountpoint -q "${MOUNT_PATH}" || {
    echo "[python-extractor] ERROR: Failed to mount ${MOUNT_PATH}" >&2
    exit 1
}

echo "[python-extractor] S3 mount ready. Running extraction script..."
python3 /app/extract_denodo_views.py

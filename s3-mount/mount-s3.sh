#!/usr/bin/env bash
set -euo pipefail

MOUNT_PATH="${S3_MOUNT_PATH:-/mnt/s3}"
BUCKET="${S3_BUCKET:-denodo-exports}"
ENDPOINT="${MINIO_ENDPOINT:-http://minio:9000}"

mkdir -p "${MOUNT_PATH}"

echo "${MINIO_ROOT_USER}:${MINIO_ROOT_PASSWORD}" > /etc/passwd-s3fs
chmod 600 /etc/passwd-s3fs

echo "[s3-mount] Waiting for MinIO bucket '${BUCKET}' at ${ENDPOINT}..."
until curl -sf "${ENDPOINT}/minio/health/live" >/dev/null 2>&1; do
    sleep 2
done

echo "[s3-mount] Mounting s3://${BUCKET} at ${MOUNT_PATH} via s3fs (foreground)..."
exec s3fs "${BUCKET}" "${MOUNT_PATH}" \
    -f \
    -o passwd_file=/etc/passwd-s3fs \
    -o url="${ENDPOINT}" \
    -o use_path_request_style \
    -o allow_other \
    -o mp_umask=000 \
    -o nonempty

#!/usr/bin/env bash
set -euo pipefail

MOUNT_PATH="${S3_MOUNT_PATH:-/mnt/s3}"
SUBDIR="${S3_SUBDIR:-tsv}"
BUCKET="${S3_BUCKET:-denodo-exports}"
ENDPOINT="${MINIO_ENDPOINT:-http://minio:9000}"

mkdir -p "${MOUNT_PATH}"
echo "${MINIO_ROOT_USER}:${MINIO_ROOT_PASSWORD}" > /etc/passwd-s3fs
chmod 600 /etc/passwd-s3fs

cleanup() {
    if mountpoint -q "${MOUNT_PATH}"; then
        echo "[pentaho-pdi] Unmounting ${MOUNT_PATH}..."
        fusermount3 -u "${MOUNT_PATH}" || umount "${MOUNT_PATH}" || true
    fi
}
trap cleanup EXIT

# Write Kettle properties so ${VAR} substitution always resolves reliably
mkdir -p /root/.kettle
cat > /root/.kettle/kettle.properties <<EOF
S3_MOUNT_PATH=${MOUNT_PATH}
S3_SUBDIR=${SUBDIR}
MYSQL_HOST=${MYSQL_HOST:-mysql-db}
MYSQL_PORT=${MYSQL_PORT:-3306}
MYSQL_DATABASE=${MYSQL_DATABASE:-analytics_dw}
MYSQL_USER=${MYSQL_USER:-etl_user}
MYSQL_PASSWORD=${MYSQL_PASSWORD:-etl_pass}
EOF

echo "[pentaho-pdi] Waiting for MinIO at ${ENDPOINT}..."
until curl -sf "${ENDPOINT}/minio/health/live" >/dev/null 2>&1; do
    sleep 2
done

echo "[pentaho-pdi] Mounting S3 bucket s3://${BUCKET} -> ${MOUNT_PATH}..."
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
    echo "[pentaho-pdi] Mount attempt ${attempt} failed; retrying in 2s..."
    sleep 2
done

mountpoint -q "${MOUNT_PATH}" || {
    echo "[pentaho-pdi] ERROR: Failed to mount ${MOUNT_PATH}" >&2
    exit 1
}

echo "[pentaho-pdi] Waiting for MySQL at ${MYSQL_HOST}:${MYSQL_PORT}..."
until nc -z "${MYSQL_HOST}" "${MYSQL_PORT}" >/dev/null 2>&1; do
    sleep 2
done

SUCCESS_FILE="${MOUNT_PATH}/${SUBDIR}/_SUCCESS"
echo "[pentaho-pdi] Waiting for S3 TSV extraction marker (${SUCCESS_FILE})..."
for attempt in $(seq 1 30); do
    if [ -f "${SUCCESS_FILE}" ]; then
        break
    fi
    sleep 2
done

if [ ! -f "${SUCCESS_FILE}" ]; then
    echo "[pentaho-pdi] ERROR: Timed out waiting for ${SUCCESS_FILE}" >&2
    exit 1
fi

echo "[pentaho-pdi] Found TSV files in ${MOUNT_PATH}/${SUBDIR}:"
ls -lh "${MOUNT_PATH}/${SUBDIR}"

echo "[pentaho-pdi] Running Pentaho PDI job etl_s3_to_mysql.kjb..."
/opt/pentaho/data-integration/kitchen.sh \
    -file=/opt/pentaho/jobs/etl_s3_to_mysql.kjb \
    -level=Basic

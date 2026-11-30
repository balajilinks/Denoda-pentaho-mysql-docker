FROM debian:bookworm-slim

RUN apt-get update && apt-get install -y --no-install-recommends \
    s3fs \
    fuse3 \
    ca-certificates \
    curl \
    util-linux \
    && rm -rf /var/lib/apt/lists/* \
    && echo "user_allow_other" >> /etc/fuse.conf

COPY mount-s3.sh /usr/local/bin/mount-s3.sh
RUN chmod +x /usr/local/bin/mount-s3.sh

ENTRYPOINT ["/usr/local/bin/mount-s3.sh"]

FROM eclipse-temurin:11-jre-jammy

ENV PDI_VERSION=9.4.0.0-343
ENV PDI_HOME=/opt/pentaho/data-integration
ENV MYSQL_CONNECTOR_VERSION=8.4.0
ENV PENTAHO_DI_JAVA_OPTIONS="-Xms512m -Xmx1024m"

RUN apt-get update && apt-get install -y --no-install-recommends \
    s3fs \
    fuse3 \
    curl \
    unzip \
    util-linux \
    netcat-openbsd \
    ca-certificates \
    && rm -rf /var/lib/apt/lists/* \
    && echo "user_allow_other" >> /etc/fuse.conf

# Download Pentaho Data Integration Community Edition (open-source)
RUN mkdir -p /opt/pentaho /opt/pentaho/jobs \
    && curl -fL "https://privatefilesbucket-community-edition.s3.us-west-2.amazonaws.com/9.4.0.0-343/ce/client-tools/pdi-ce-${PDI_VERSION}.zip" -o /tmp/pdi-ce.zip \
    && unzip -q /tmp/pdi-ce.zip -d /opt/pentaho \
    && rm -f /tmp/pdi-ce.zip \
    && chmod +x ${PDI_HOME}/*.sh

# Add open-source MySQL Connector/J JDBC driver
RUN curl -fL "https://repo1.maven.org/maven2/com/mysql/cj/mysql-connector-j/${MYSQL_CONNECTOR_VERSION}/mysql-connector-j-${MYSQL_CONNECTOR_VERSION}.jar" \
    -o "${PDI_HOME}/lib/mysql-connector-j-${MYSQL_CONNECTOR_VERSION}.jar"

COPY jobs/ /opt/pentaho/jobs/
COPY entrypoint.sh /opt/pentaho/entrypoint.sh
RUN chmod +x /opt/pentaho/entrypoint.sh

WORKDIR /opt/pentaho
ENTRYPOINT ["/opt/pentaho/entrypoint.sh"]

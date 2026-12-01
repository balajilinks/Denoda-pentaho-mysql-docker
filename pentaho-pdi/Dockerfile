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

# RUN mkdir -p /opt/pentaho /opt/pentaho/jobs \
#     && curl -fL -A "Mozilla/5.0" "https://downloads.sourceforge.net/project/pentaho/Pentaho%2010.2/client-tools/pdi-ce-${PDI_VERSION}.zip" -o /tmp/pdi-ce.zip \
#     && unzip -q /tmp/pdi-ce.zip -d /opt/pentaho \
#     && rm -f /tmp/pdi-ce.zip \
#     && chmod +x ${PDI_HOME}/*.sh 
    
COPY pdi-ce-9.4.0.0-343.zip /tmp/pdi-ce.zip
RUN mkdir -p /opt/pentaho /opt/pentaho/jobs \
    && unzip -q /tmp/pdi-ce.zip -d /opt/pentaho \
    && rm -f /tmp/pdi-ce.zip \
    && chmod +x ${PDI_HOME}/*.sh
    # # Download Pentaho Data Integration Community Edition (open-source)
# RUN mkdir -p /opt/pentaho /opt/pentaho/jobs \
#     && curl -fL "https://privatefilesbucket-community-edition.s3.us-west-2.amazonaws.com/9.4.0.0-343/ce/client-tools/pdi-ce-${PDI_VERSION}.zip" -o /tmp/pdi-ce.zip \
#     && unzip -q /tmp/pdi-ce.zip -d /opt/pentaho \
#     && rm -f /tmp/pdi-ce.zip \
#     && chmod +x ${PDI_HOME}/*.sh

# Add open-source MySQL Connector/J JDBC driver
RUN curl -fL "https://repo.loohpjames.com/repository/com/mysql/mysql-connector-j/8.4.0/mysql-connector-j-8.4.0.jar" \
    -o "${PDI_HOME}/lib/mysql-connector-j-${MYSQL_CONNECTOR_VERSION}.jar"

COPY jobs/ /opt/pentaho/jobs/
COPY entrypoint.sh /opt/pentaho/entrypoint.sh
RUN chmod +x /opt/pentaho/entrypoint.sh

WORKDIR /opt/pentaho
ENTRYPOINT ["/opt/pentaho/entrypoint.sh"]

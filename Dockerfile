FROM maven:3.10.0-eclipse-temurin-21@sha256:d49bca545509b98965a808175862337dfdd24e1a8a4b11005cc8ce0578e52e8c as utilities-builder

ARG POSTGRESQL_VERSION=42.7.13
ARG LIQUIBASE_EXT_SCHEMA_VERSION=0.1.0-SNAPSHOT.7
ARG NEXUS_URL
ARG CI_USERNAME
ARG CI_PASSWORD

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

WORKDIR /utilities

RUN mkdir -p liquibase/lib report-publisher notification-template-publisher \
    registry-regulations-cli camunda-auth-cli

#hadolint ignore=DL3008
RUN apt-get update \
    && apt-get install -y --no-install-recommends gnupg \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /tmp

COPY pom.xml .
COPY settings.xml .
COPY pgjdbc-releases-pubkey.asc .

RUN mvn -f pom.xml --settings settings.xml -Dartifactory.baseUrl="${NEXUS_URL}" \
     -Dartifactory.username="${CI_USERNAME}" -Dartifactory.password="${CI_PASSWORD}" \
    -Dartifactory.groupPath=krci-maven-group -Dartifactory.releasePath=krci-maven-releases \
    -Dartifactory.snapshotsPath=krci-maven-snapshots dependency:copy-dependencies

RUN mv target/dependency/liquibase-ddm-ext*.jar /utilities/liquibase/lib/liquibase-ddm-ext.jar \
    && mv target/dependency/liquibase-core-*.jar /utilities/liquibase/liquibase.jar \
    && mv target/dependency/picocli-*.jar /utilities/liquibase/lib/picocli.jar \
    && mv target/dependency/jackson-databind-3*.jar /utilities/liquibase/lib/jackson-databind.jar \
    && mv target/dependency/jackson-core-3*.jar /utilities/liquibase/lib/jackson-core.jar \
    && mv target/dependency/jackson-annotations-2*.jar /utilities/liquibase/lib/jackson-annotations.jar \
    && mv target/dependency/commons-lang3-*.jar /utilities/liquibase/lib/commons-lang3.jar \
    && mv target/dependency/commons-collections4-*.jar /utilities/liquibase/lib/commons-collections4.jar \
    && mv target/dependency/commons-text-*.jar /utilities/liquibase/lib/commons-text.jar \
    && mv target/dependency/commons-io-*.jar /utilities/liquibase/lib/commons-io.jar \
    && mv target/dependency/opencsv-*.jar /utilities/liquibase/lib/opencsv.jar \
    && mv target/dependency/snakeyaml-2*.jar /utilities/liquibase/lib/snakeyaml.jar \
    && mv target/dependency/jaxb-api-*.jar /utilities/liquibase/lib/jaxb-api.jar \
    && mv target/dependency/report-publisher*.jar /utilities/report-publisher/report-publisher.jar \
    && mv target/dependency/notification-template-publisher*.jar /utilities/notification-template-publisher/notification-template-publisher.jar \
    && mv target/dependency/registry-regulations-validator-cli*.jar /utilities/registry-regulations-cli/registry-regulations-cli.jar \
    && mv target/dependency/camunda-auth-cli*.jar /utilities/camunda-auth-cli/camunda-auth-cli.jar \
    && curl --silent --output /utilities/liquibase/lib/postgresql-${POSTGRESQL_VERSION}.jar "https://repo1.maven.org/maven2/org/postgresql/postgresql/${POSTGRESQL_VERSION}/postgresql-${POSTGRESQL_VERSION}.jar" \
    && curl --silent --output /tmp/postgresql.jar.asc "https://repo1.maven.org/maven2/org/postgresql/postgresql/${POSTGRESQL_VERSION}/postgresql-${POSTGRESQL_VERSION}.jar.asc" \
    && gpg --batch --import pgjdbc-releases-pubkey.asc \
    && gpg --batch --with-colons --fingerprint pgjdbc-releases@jdbc.postgresql.org | grep -q "^fpr:::::::::86C0144909739E0EE3D1B545305F296EAC47556B:" \
    && gpg --batch --verify /tmp/postgresql.jar.asc /utilities/liquibase/lib/postgresql-${POSTGRESQL_VERSION}.jar \
    && rm -f /tmp/postgresql.jar.asc

RUN mkdir -p /tmp/xsd-jar/www.liquibase.org/xml/ns/dbchangelog-ext \
    && curl -fsSL -u "${CI_USERNAME}:${CI_PASSWORD}" \
        -o /tmp/xsd-jar/www.liquibase.org/xml/ns/dbchangelog-ext/dbchangelog-ddm.xsd \
        "${NEXUS_URL}/repository/extensions/com/epam/digital/data/platform/liquibase-ext-schema/${LIQUIBASE_EXT_SCHEMA_VERSION}/liquibase-ext-schema-${LIQUIBASE_EXT_SCHEMA_VERSION}.xsd" \
    && jar -cf /utilities/liquibase/lib/liquibase-ddm-schema.jar -C /tmp/xsd-jar www.liquibase.org \
    && rm -rf /tmp/xsd-jar

FROM alpine:3.21@sha256:f765c92e59538d44c6946f8073bdbffd2e8d5916981161faed1b30aa0ef0c2c5 AS downloader

ARG HELM_VERSION=4.3.0
ARG KUBECTL_VERSION=1.36.5
ARG TEKTON_VERSION=0.46.1
ARG AWSCLI_VERSION=2.37.8
ARG COSIGN_VERSION=3.1.1
ARG YQ_VERSION=4.54.1

SHELL ["/bin/ash", "-o", "pipefail", "-c"]

#hadolint ignore=DL3018
RUN apk add --no-cache \
    curl \
    ca-certificates \
    unzip \
    gnupg

COPY aws-cli-pubkey.asc /tmp/aws-cli-pubkey.asc

RUN curl -fsSLO "https://github.com/sigstore/cosign/releases/download/v${COSIGN_VERSION}/cosign-linux-amd64" \
    && curl -fsSLO "https://github.com/sigstore/cosign/releases/download/v${COSIGN_VERSION}/cosign_checksums.txt" \
    && grep " cosign-linux-amd64$" cosign_checksums.txt | sha256sum -c - \
    && rm -f cosign_checksums.txt \
    && chmod 755 cosign-linux-amd64 \
    && mv cosign-linux-amd64 /usr/local/bin/cosign

RUN curl -fsSLO "https://dl.k8s.io/release/v${KUBECTL_VERSION}/bin/linux/amd64/kubectl" \
    && curl -fsSLO "https://dl.k8s.io/release/v${KUBECTL_VERSION}/bin/linux/amd64/kubectl.sha256" \
    && echo "$(cat kubectl.sha256)  kubectl" | sha256sum -c - \
    && curl -fsSLO "https://dl.k8s.io/release/v${KUBECTL_VERSION}/bin/linux/amd64/kubectl.sig" \
    && curl -fsSLO "https://dl.k8s.io/release/v${KUBECTL_VERSION}/bin/linux/amd64/kubectl.cert" \
    && base64 -d kubectl.cert > kubectl.cert.pem \
    && cosign verify-blob kubectl \
        --certificate kubectl.cert.pem \
        --signature kubectl.sig \
        --certificate-identity="krel-staging@k8s-releng-prod.iam.gserviceaccount.com" \
        --certificate-oidc-issuer="https://accounts.google.com" \
    && rm -f kubectl.sha256 kubectl.sig kubectl.cert kubectl.cert.pem \
    && chmod 755 kubectl \
    && mv ./kubectl /usr/local/bin/kubectl

RUN curl -fsSL -O \
    "https://github.com/tektoncd/cli/releases/download/v${TEKTON_VERSION}/tkn_${TEKTON_VERSION}_Linux_x86_64.tar.gz" \
    && curl -fsSL -O \
    "https://github.com/tektoncd/cli/releases/download/v${TEKTON_VERSION}/checksums.txt" \
    && grep " tkn_${TEKTON_VERSION}_Linux_x86_64.tar.gz$" checksums.txt | sha256sum -c - \
    && tar xvzf "tkn_${TEKTON_VERSION}_Linux_x86_64.tar.gz" -C /usr/local/bin/ tkn \
    && rm -f "tkn_${TEKTON_VERSION}_Linux_x86_64.tar.gz" checksums.txt

RUN curl -fsSL -o helm-v${HELM_VERSION}-linux-amd64.tar.gz "https://get.helm.sh/helm-v${HELM_VERSION}-linux-amd64.tar.gz" \
    && curl -fsSL -o helm-v${HELM_VERSION}-linux-amd64.tar.gz.sha256sum "https://get.helm.sh/helm-v${HELM_VERSION}-linux-amd64.tar.gz.sha256sum" \
    && sha256sum -c helm-v${HELM_VERSION}-linux-amd64.tar.gz.sha256sum \
    && tar xzf helm-v${HELM_VERSION}-linux-amd64.tar.gz linux-amd64/helm \
    && mv linux-amd64/helm /usr/local/bin/helm \
    && rm -rf helm-v${HELM_VERSION}-linux-amd64.tar.gz helm-v${HELM_VERSION}-linux-amd64.tar.gz.sha256sum linux-amd64

RUN gpg --batch --import /tmp/aws-cli-pubkey.asc \
    && curl -fsSL "https://awscli.amazonaws.com/awscli-exe-linux-x86_64-${AWSCLI_VERSION}.zip" -o awscliv2.zip \
    && curl -fsSL "https://awscli.amazonaws.com/awscli-exe-linux-x86_64-${AWSCLI_VERSION}.zip.sig" -o awscliv2.sig \
    && gpg --batch --verify awscliv2.sig awscliv2.zip \
    && unzip awscliv2.zip \
    && ./aws/install \
    && rm -rf awscliv2.zip awscliv2.sig aws /tmp/aws-cli-pubkey.asc /root/.gnupg

RUN curl -fsSL -o /usr/local/bin/yq \
        "https://github.com/mikefarah/yq/releases/download/v${YQ_VERSION}/yq_linux_amd64" \
    && curl -fsSL -o /tmp/yq_checksums.txt \
        "https://github.com/mikefarah/yq/releases/download/v${YQ_VERSION}/checksums" \
    && grep "^yq_linux_amd64 " /tmp/yq_checksums.txt | awk '{print $19"  /usr/local/bin/yq"}' | sha256sum -c - \
    && rm -f /tmp/yq_checksums.txt \
    && chmod 755 /usr/local/bin/yq

FROM amazoncorretto:21-al2023-headless@sha256:5085e890043da2b63af83b0fa7259b90e6687f867db2deed628f1b68c798cadb as builder

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

#hadolint ignore=DL3041
RUN dnf install -y \
    openssh-clients \
    ca-certificates \
    git \
    jq \
    findutils \
    && dnf clean all

COPY --from=downloader /usr/local/bin/kubectl       /usr/local/bin/kubectl
COPY --from=downloader /usr/local/bin/tkn           /usr/local/bin/tkn
COPY --from=downloader /usr/local/bin/helm          /usr/local/bin/helm
COPY --from=downloader /usr/local/bin/yq            /usr/local/bin/yq
COPY --from=downloader /usr/local/aws-cli           /usr/local/aws-cli
COPY --from=downloader /usr/local/bin/aws           /usr/local/bin/aws
COPY --from=downloader /usr/local/bin/aws_completer /usr/local/bin/aws_completer

WORKDIR /utilities
COPY --from=utilities-builder /utilities .
WORKDIR /tmp

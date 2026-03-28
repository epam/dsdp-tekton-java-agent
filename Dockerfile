FROM maven:3.9.12-eclipse-temurin-17 as builder

ARG POSTGRESQL_VERSION=42.7.8
ARG NEXUS_URL
ARG CI_USERNAME
ARG CI_PASSWORD

WORKDIR /utilities

RUN mkdir -p liquibase/lib service-generation-utility report-publisher notification-template-publisher \
    registry-regulations-cli camunda-auth-cli

WORKDIR /tmp

COPY pom.xml .
COPY settings.xml .

RUN mvn -f pom.xml --settings settings.xml -Dartifactory.baseUrl="${NEXUS_URL}" \
     -Dartifactory.username="${CI_USERNAME}" -Dartifactory.password="${CI_PASSWORD}" \
    -Dartifactory.groupPath=krci-maven-group -Dartifactory.releasePath=krci-maven-releases \
    -Dartifactory.snapshotsPath=krci-maven-snapshots dependency:copy-dependencies

RUN mv target/dependency/liquibase-ddm-ext*.jar /utilities/liquibase/lib/liquibase-ddm-ext.jar \
    && mv target/dependency/liquibase-core-*.jar /utilities/liquibase/liquibase.jar \
    && mv target/dependency/picocli-*.jar /utilities/liquibase/lib/picocli.jar \
    && mv target/dependency/jackson-databind-2*.jar /utilities/liquibase/lib/jackson-databind.jar \
    && mv target/dependency/jackson-core-*.jar /utilities/liquibase/lib/jackson-core.jar \
    && mv target/dependency/jackson-annotations-*.jar /utilities/liquibase/lib/jackson-annotations.jar \
    && mv target/dependency/service-generation-utility*.jar /utilities/service-generation-utility/service-generation-utility.jar \
    && mv target/dependency/report-publisher*.jar /utilities/report-publisher/report-publisher.jar \
    && mv target/dependency/notification-template-publisher*.jar /utilities/notification-template-publisher/notification-template-publisher.jar \
    && mv target/dependency/registry-regulations-validator-cli*.jar /utilities/registry-regulations-cli/registry-regulations-cli.jar \
    && mv target/dependency/camunda-auth-cli*.jar /utilities/camunda-auth-cli/camunda-auth-cli.jar \
    && curl --silent --output /utilities/liquibase/lib/postgresql-${POSTGRESQL_VERSION}.jar "https://jdbc.postgresql.org/download/postgresql-${POSTGRESQL_VERSION}.jar"

FROM maven:3.9.12-eclipse-temurin-17

ARG HELM_VERSION=3.20.0 
ARG OCP_VERSION=4.21.0 
ARG TEKTON_VERSION=0.43.0 
ARG KNATIVE_VERSION=1.20.0 
ARG KNATIVE_FUNC_VERSION=1.21.1 

#hadolint ignore=DL3008
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
    bash \
    openssh-client \
    curl \
    ca-certificates \
    git \
    jq \
    yq \
    xmlstarlet \
    && rm -rf /var/lib/apt/lists/*

RUN curl -fsSL -o oc.tar.gz \
    "https://mirror.openshift.com/pub/openshift-v4/x86_64/clients/ocp/${OCP_VERSION}/openshift-client-linux-${OCP_VERSION}.tar.gz" \
    && tar -zxf oc.tar.gz \
    && mv oc kubectl /usr/local/bin/ \
    && rm -rf oc.tar.gz

RUN curl -fsSL -o tekton.tar.gz \
    "https://github.com/tektoncd/cli/releases/download/v${TEKTON_VERSION}/tkn_${TEKTON_VERSION}_Linux_x86_64.tar.gz" \
    && tar xvzf tekton.tar.gz -C /usr/local/bin/ tkn \
    && rm -rf tekton.tar.gz

ENV VERIFY_CHECKSUM=false
RUN curl -fsSL -o get_helm.sh https://raw.githubusercontent.com/helm/helm/master/scripts/get-helm-3 \
    && chmod 700 get_helm.sh \
    && ./get_helm.sh -v "${HELM_VERSION}" \
    && rm -f get_helm.sh

ADD "https://github.com/knative/client/releases/download/knative-v${KNATIVE_VERSION}/kn-linux-amd64" kn
RUN chmod +x kn && \
    mv kn /usr/bin/kn

ADD "https://github.com/knative/func/releases/download/knative-v${KNATIVE_FUNC_VERSION}/func_linux_amd64" func
RUN chmod +x func && \
    cp func /usr/bin/func && \
    mv func /usr/bin/kn-func

WORKDIR /utilities
COPY --from=builder /utilities .
WORKDIR /tmp

FROM python:3.11-slim

LABEL maintainer="entra-workload-migrator"
LABEL description="Migration agent for on-premises workload inventory and Terraform plan generation"

ARG TERRAFORM_VERSION=1.7.5
ARG TARGETARCH=amd64

RUN apt-get update && apt-get install -y \
    curl \
    unzip \
    openssh-client \
    iputils-ping \
    net-tools \
    jq \
    && rm -rf /var/lib/apt/lists/*

RUN curl -fsSL https://releases.hashicorp.com/terraform/${TERRAFORM_VERSION}/terraform_${TERRAFORM_VERSION}_linux_${TARGETARCH}.zip \
    -o /tmp/terraform.zip \
    && unzip /tmp/terraform.zip -d /usr/local/bin/ \
    && rm /tmp/terraform.zip \
    && chmod +x /usr/local/bin/terraform

WORKDIR /app

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY agent/ ./agent/
COPY modules/ ./modules/

RUN useradd -m -u 1000 migrationagent && \
    chown -R migrationagent:migrationagent /app

USER migrationagent

ENV PYTHONUNBUFFERED=1
ENV AGENT_LOG_LEVEL=INFO
ENV AGENT_OUTPUT_DIR=/app/output

VOLUME ["/app/output", "/app/config"]

ENTRYPOINT ["python", "-m", "agent.main"]
CMD ["--help"]

#!/usr/bin/env bash
set -euo pipefail

STAGE="${1:-Dev}"
STAGE_LC="$(echo "$STAGE" | tr '[:upper:]' '[:lower:]')"
CFG_FILE="configs/${STAGE_LC}_config.json"

if [[ ! -f "$CFG_FILE" ]]; then
  echo "❌ Config not found: $CFG_FILE"
  exit 1
fi

# Tiny JSON parser using python3
json_get () {
  python3 - <<PY
import json
print(json.load(open("$CFG_FILE"))["$1"])
PY
}

AWS_REGION="$(json_get AWS_REGION)"
INSTANCE_TYPE="$(json_get INSTANCE_TYPE)"
KEY_NAME="$(json_get KEY_NAME)"
SECURITY_GROUP_NAME="$(json_get SECURITY_GROUP_NAME)"
STOP_AFTER_MIN="$(json_get STOP_AFTER_MIN)"
REPO_URL="$(json_get REPO_URL)"
APP_JAR="$(json_get APP_JAR)"

echo "🚀 Stage: $STAGE"
echo "🌍 Region: $AWS_REGION"
echo "🔑 Key: $KEY_NAME"
echo "🛡️ SG: $SECURITY_GROUP_NAME"
echo "📦 Repo: $REPO_URL"

# Get latest Ubuntu 22.04 AMI
AMI_ID="$(aws ssm get-parameters \
  --region "$AWS_REGION" \
  --names /aws/service/canonical/ubuntu/server/22.04/stable/current/amd64/hvm/ebs-gp3/ami-id \
  --query 'Parameters[0].Value' --output text)"

echo "✅ Using AMI: $AMI_ID"

# Ensure Security Group
SG_NAME="${SECURITY_GROUP_NAME}-${STAGE_LC}"
SG_ID="$(aws ec2 describe-security-groups --region "$AWS_REGION" \
  --filters "Name=group-name,Values=$SG_NAME" \
  --query 'SecurityGroups[0].GroupId' --output text 2>/dev/null || true)"

if [[ -z "$SG_ID" || "$SG_ID" == "None" ]]; then
  echo "🔨 Creating Security Group..."
  VPC_ID="$(aws ec2 describe-vpcs --region "$AWS_REGION" --query 'Vpcs[0].VpcId' --output text)"
  SG_ID="$(aws ec2 create-security-group --region "$AWS_REGION" \
    --group-name "$SG_NAME" --description "Techeazy SG ($STAGE)" --vpc-id "$VPC_ID" \
    --query 'GroupId' --output text)"
  aws ec2 authorize-security-group-ingress --region "$AWS_REGION" --group-id "$SG_ID" \
    --protocol tcp --port 22 --cidr 0.0.0.0/0
  aws ec2 authorize-security-group-ingress --region "$AWS_REGION" --group-id "$SG_ID" \
    --protocol tcp --port 80 --cidr 0.0.0.0/0
else
  echo "✅ Reusing existing SG: $SG_ID"
fi

# Build user-data (cloud-init script)
USERDATA=$(mktemp)
cat > "$USERDATA" <<CLOUD
#cloud-config
package_update: true
runcmd:
  - apt-get update -y
  - apt-get install -y wget curl git maven apt-transport-https gnupg
  - mkdir -p /etc/apt/keyrings
  - curl -fsSL https://packages.adoptium.net/artifactory/api/gpg/key/public | gpg --dearmor -o /etc/apt/keyrings/adoptium.gpg
  - echo "deb [signed-by=/etc/apt/keyrings/adoptium.gpg] https://packages.adoptium.net/artifactory/deb jammy main" > /etc/apt/sources.list.d/adoptium.list
  - apt-get update -y && apt-get install -y temurin-21-jdk
  - cd /opt && git clone $REPO_URL app || true
  - cd /opt/app && mvn -q -DskipTests clean package
  - cat >/etc/systemd/system/techeazy.service <<EOF
[Unit]
Description=Techeazy Spring Boot App
After=network-online.target
[Service]
User=ubuntu
WorkingDirectory=/opt/app
ExecStart=/usr/bin/java -jar /opt/app/target/$APP_JAR --server.port=80
Restart=always
RestartSec=5
AmbientCapabilities=CAP_NET_BIND_SERVICE
CapabilityBoundingSet=CAP_NET_BIND_SERVICE
NoNewPrivileges=false
[Install]
WantedBy=multi-user.target
EOF
  - systemctl daemon-reload && systemctl enable --now techeazy.service
  - shutdown -h +$STOP_AFTER_MIN
CLOUD

# Launch EC2
INSTANCE_ID="$(aws ec2 run-instances \
  --region "$AWS_REGION" \
  --image-id "$AMI_ID" \
  --instance-type "$INSTANCE_TYPE" \
  --key-name "$KEY_NAME" \
  --security-group-ids "$SG_ID" \
  --user-data "file://$USERDATA" \
  --tag-specifications "ResourceType=instance,Tags=[{Key=Name,Value=techeazy-${STAGE_LC}}]" \
  --query 'Instances[0].InstanceId' --output text)"

echo "⌛ Waiting for instance to be running..."
aws ec2 wait instance-running --region "$AWS_REGION" --instance-ids "$INSTANCE_ID"

IP="$(aws ec2 describe-instances --region "$AWS_REGION" --instance-ids "$INSTANCE_ID" \
  --query 'Reservations[0].Instances[0].PublicIpAddress' --output text)"

echo "✅ Instance ID: $INSTANCE_ID"
echo "🌍 Public IP: $IP"
echo "📡 Test: http://$IP/hello"

#!/usr/bin/env bash
# Nordvik - driftsatter hela miljon fran repot i ratt ordning.
# Kors i AWS CloudShell (eu-north-1) fran repots rotkatalog:
#   ADMIN_CIDR=x.x.x.x/32 ALERT_EMAIL=namn@exempel.se bash scripts/deploy.sh   # alla stackar
#   bash scripts/deploy.sh web        # bara en stack (network|s3|iam|data|web|monitoring|budget)
set -euo pipefail

# ======== PARAMETRAR ========
PREFIX="nordvik"
REGION="eu-north-1"
USERNAME="farideh"            # gor S3-bucketnamnet globalt unikt
SERIAL="01"
ADMIN_CIDR="${ADMIN_CIDR:-1.2.3.4/32}"       # Under arbetet: din IP/32. Vid driftsattning: 198.51.100.0/24
ALERT_EMAIL="${ALERT_EMAIL:-din.epost@example.com}"  # Under arbetet: din e-post. Vid driftsattning: Nordviks driftmejl
DB_MULTI_AZ="true"
DB_BACKUP_DAYS="1"           # RDS-snapshots. Free plan-konto tillater max 1 dag; 30 dagars backup ligger i S3
# ============================

ONLY="${1:-all}"
CFN="aws cloudformation deploy --region $REGION --no-fail-on-empty-changeset"

stack_exists() {
  aws cloudformation describe-stacks --region "$REGION" --stack-name "$1" >/dev/null 2>&1
}
want() { [[ "$ONLY" == "all" || "$ONLY" == "$1" ]]; }

if want iam && [[ "$ADMIN_CIDR" == "1.2.3.4/32" ]]; then
  echo "Satt ADMIN_CIDR forst, t.ex: ADMIN_CIDR=x.x.x.x/32 bash scripts/deploy.sh" >&2; exit 1
fi
if { want monitoring || want budget; } && [[ "$ALERT_EMAIL" == "din.epost@example.com" ]]; then
  echo "Satt ALERT_EMAIL forst, t.ex: ALERT_EMAIL=namn@exempel.se bash scripts/deploy.sh" >&2; exit 1
fi

if want network; then
  echo ">> network (VPC, subnat, NAT, NACL, security groups)"
  $CFN --stack-name "${PREFIX}-network" --template-file cloudformation/01-network.yaml \
    --parameter-overrides Prefix="$PREFIX" HighAvailabilityNat=false --tags Project="$PREFIX"
fi

if want s3; then
  echo ">> s3 (backup-bucket)"
  $CFN --stack-name "${PREFIX}-s3" --template-file cloudformation/02-s3-backup.yaml \
    --parameter-overrides Prefix="$PREFIX" Username="$USERNAME" Serial="$SERIAL" --tags Project="$PREFIX"
fi

if want iam; then
  echo ">> iam (grupper, anvandare, roller)"
  PW_ARG=()
  if ! stack_exists "${PREFIX}-iam"; then
    read -r -s -p "Startlosenord for IAM-anvandarna (minst 12 tecken): " INITIAL_PASSWORD; echo
    PW_ARG=(InitialPassword="$INITIAL_PASSWORD")
  fi
  $CFN --stack-name "${PREFIX}-iam" --template-file cloudformation/03-iam.yaml \
    --capabilities CAPABILITY_NAMED_IAM \
    --parameter-overrides Prefix="$PREFIX" AdminCidr="$ADMIN_CIDR" "${PW_ARG[@]}" --tags Project="$PREFIX"
fi

if want data; then
  echo ">> data (RDS Multi-AZ + EFS) - tar ca 15-25 minuter"
  $CFN --stack-name "${PREFIX}-data" --template-file cloudformation/04-data.yaml \
    --parameter-overrides Prefix="$PREFIX" DbMultiAZ="$DB_MULTI_AZ" DbBackupRetentionDays="$DB_BACKUP_DAYS" --tags Project="$PREFIX"
fi

if want web; then
  echo ">> web (Launch Template, ALB, Auto Scaling) - tar ca 5-10 minuter"
  $CFN --stack-name "${PREFIX}-web" --template-file cloudformation/05-web.yaml \
    --parameter-overrides Prefix="$PREFIX" --tags Project="$PREFIX"
fi

if want monitoring && [[ -f cloudformation/06-monitoring.yaml ]]; then
  echo ">> monitoring (larm, SNS, dashboard)"
  $CFN --stack-name "${PREFIX}-monitoring" --template-file cloudformation/06-monitoring.yaml \
    --parameter-overrides Prefix="$PREFIX" AlertEmail="$ALERT_EMAIL" --tags Project="$PREFIX"
fi

if want budget; then
  echo ">> budget (120 USD/man med larm) - i us-east-1, dar AWS Budgets stods i CloudFormation"
  aws cloudformation deploy --region us-east-1 --no-fail-on-empty-changeset \
    --stack-name "${PREFIX}-budget" --template-file cloudformation/07-budget.yaml \
    --parameter-overrides Prefix="$PREFIX" AlertEmail="$ALERT_EMAIL" --tags Project="$PREFIX"
fi

echo ">> Klart. Outputs:"
for s in network s3 iam data web monitoring; do
  stack_exists "${PREFIX}-$s" || continue
  echo "--- ${PREFIX}-$s"
  aws cloudformation describe-stacks --region "$REGION" --stack-name "${PREFIX}-$s" \
    --query 'Stacks[0].Outputs[].[OutputKey,OutputValue]' --output table
done

#!/usr/bin/env bash
# Nordvik - Dag 1: natverk, S3-backup och IAM
# Kors i AWS CloudShell (region eu-north-1) fran repots rotkatalog:
#   bash scripts/deploy-day1.sh
set -euo pipefail

# ======== ANDRA DESSA ========
PREFIX="nordvik"
REGION="eu-north-1"
USERNAME="farideh"            # ditt anvandarnamn (sma bokstaver, inga a/a/o)
SERIAL="01"
ADMIN_CIDR="1.2.3.4/32"       # DIN publika IP + /32 (vid driftsattning: 198.51.100.0/24)
# =============================

if [[ "$ADMIN_CIDR" == "1.2.3.4/32" ]]; then
  echo "Andra ADMIN_CIDR till din egen IP forst." >&2
  exit 1
fi

read -r -s -p "Startlosenord for IAM-anvandarna (minst 12 tecken): " INITIAL_PASSWORD
echo

CFN="aws cloudformation deploy --region $REGION --no-fail-on-empty-changeset"

echo ">> 1/3 Natverk"
$CFN --stack-name "${PREFIX}-network" \
  --template-file cloudformation/01-network.yaml \
  --parameter-overrides Prefix="$PREFIX" HighAvailabilityNat=false \
  --tags Project="$PREFIX"

echo ">> 2/3 S3-backup"
$CFN --stack-name "${PREFIX}-s3" \
  --template-file cloudformation/02-s3-backup.yaml \
  --parameter-overrides Prefix="$PREFIX" Username="$USERNAME" Serial="$SERIAL" \
  --tags Project="$PREFIX"

echo ">> 3/3 IAM"
$CFN --stack-name "${PREFIX}-iam" \
  --template-file cloudformation/03-iam.yaml \
  --capabilities CAPABILITY_NAMED_IAM \
  --parameter-overrides Prefix="$PREFIX" AdminCidr="$ADMIN_CIDR" InitialPassword="$INITIAL_PASSWORD" \
  --tags Project="$PREFIX"

echo ">> Klart. Outputs:"
for s in network s3 iam; do
  aws cloudformation describe-stacks --region "$REGION" --stack-name "${PREFIX}-$s" \
    --query 'Stacks[0].Outputs[].[OutputKey,OutputValue]' --output table
done

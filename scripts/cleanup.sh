#!/usr/bin/env bash
# Nordvik - tar bort alla stackar i omvand ordning (sparar kostnad).
#   bash scripts/cleanup.sh
set -uo pipefail

PREFIX="nordvik"
REGION="eu-north-1"

delete_stack() {
  local s="$1"
  if aws cloudformation describe-stacks --region "$REGION" --stack-name "$s" >/dev/null 2>&1; then
    echo ">> Tar bort $s"
    aws cloudformation delete-stack --region "$REGION" --stack-name "$s"
    aws cloudformation wait stack-delete-complete --region "$REGION" --stack-name "$s" \
      && echo "   $s borttagen" || echo "   !! $s kunde inte tas bort, kolla i konsolen"
  fi
}

empty_bucket() {
  local b="$1"
  echo ">> Tommer bucket $b (alla versioner)"
  python3 - "$b" "$REGION" <<'EOF'
import json, subprocess, sys
bucket, region = sys.argv[1], sys.argv[2]
while True:
    raw = subprocess.check_output(["aws", "s3api", "list-object-versions", "--bucket", bucket,
                                   "--region", region, "--max-keys", "1000", "--output", "json"])
    out = json.loads(raw or b"{}") or {}
    objs = [{"Key": o["Key"], "VersionId": o["VersionId"]}
            for o in (out.get("Versions") or []) + (out.get("DeleteMarkers") or [])]
    if not objs:
        break
    subprocess.check_call(["aws", "s3api", "delete-objects", "--bucket", bucket, "--region", region,
                           "--delete", json.dumps({"Objects": objs, "Quiet": True})])
EOF
}

# Budget-stacken ligger i us-east-1
if aws cloudformation describe-stacks --region us-east-1 --stack-name "${PREFIX}-budget" >/dev/null 2>&1; then
  echo ">> Tar bort ${PREFIX}-budget (us-east-1)"
  aws cloudformation delete-stack --region us-east-1 --stack-name "${PREFIX}-budget"
  aws cloudformation wait stack-delete-complete --region us-east-1 --stack-name "${PREFIX}-budget" \
    && echo "   ${PREFIX}-budget borttagen"
fi

for s in monitoring web data; do
  delete_stack "${PREFIX}-$s"
done

delete_stack "${PREFIX}-iam"

BUCKET=$(aws cloudformation describe-stacks --region "$REGION" --stack-name "${PREFIX}-s3" \
  --query "Stacks[0].Outputs[?OutputKey=='BucketName'].OutputValue" --output text 2>/dev/null || true)
if [[ -n "${BUCKET:-}" && "$BUCKET" != "None" ]]; then
  empty_bucket "$BUCKET"
fi
delete_stack "${PREFIX}-s3"

delete_stack "${PREFIX}-network"

# Loggrupper: CloudWatch-agenten kan aterskapa dem medan servrarna stangs ner,
# sa de tas bort aven har (annars stoppar de nasta driftsattning).
for lg in access error backup bootstrap; do
  aws logs delete-log-group --region "$REGION" --log-group-name "/${PREFIX}/web/$lg" 2>/dev/null || true
done

echo ">> Kontroll av kvarvarande kostnadsdrivare:"
aws ec2 describe-nat-gateways --region "$REGION" --filter Name=state,Values=available,pending \
  --query 'NatGateways[].NatGatewayId' --output text
aws ec2 describe-addresses --region "$REGION" --query 'Addresses[].PublicIp' --output text
echo ">> (Tomma rader ovan = inget kvar)"

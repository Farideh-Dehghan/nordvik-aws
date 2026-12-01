# Nordvik Fastigheter AB – Hyresgästportal på AWS

Examination AWS Uppgift 8. Infrastruktur som kod (CloudFormation) för en skalbar,
robust och säker WordPress-portal i `eu-north-1` (Stockholm).

## Struktur

```
cloudformation/
  01-network.yaml     VPC, 3 lager subnät x 2 AZ, NAT, S3-endpoint, NACL, security groups
  02-s3-backup.yaml   Backup-bucket, kryptering, versionering, lifecycle 30 dagar
  03-iam.yaml         IT-drift, extern konsult (läs), roll för webbservrar
scripts/
  deploy-day1.sh      Driftsätter stackarna i rätt ordning
  cleanup.sh          Tar bort allt i omvänd ordning
```

## Driftsättning (AWS CloudShell, eu-north-1)

```bash
git clone https://github.com/<ditt-konto>/nordvik-aws.git
cd nordvik-aws
nano scripts/deploy-day1.sh     # sätt USERNAME och ADMIN_CIDR
bash scripts/deploy-day1.sh
```

## Byte till kontorsnätet vid driftsättning

Administrativ åtkomst styrs av parametern `AdminCidr`. Under arbetet används egen IP (`x.x.x.x/32`).
Vid driftsättning uppdateras stacken:

```bash
aws cloudformation deploy --stack-name nordvik-iam \
  --template-file cloudformation/03-iam.yaml --capabilities CAPABILITY_NAMED_IAM \
  --parameter-overrides AdminCidr=198.51.100.0/24 InitialPassword=<...>
```

## Rensning

```bash
bash scripts/cleanup.sh
```

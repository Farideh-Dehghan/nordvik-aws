# Nordvik Fastigheter AB – Hyresgästportal på AWS

Examination AWS Uppgift 8. Hela miljön provisioneras som kod med CloudFormation
i `eu-north-1` (Stockholm) och kan återskapas från detta repo med ett kommando.

## Arkitektur

```
Internet
   │  HTTP 80
   ▼
nordvik-alb  (publika subnät, AZ a + b)          ← /wp-admin endast från AdminCidr
   │  endast från ALB-SG
   ▼
nordvik-web-asg  (privata app-subnät, AZ a + b)   ← Launch Template, min 2 / max 6
   │  WordPress, CloudWatch Agent, nattlig backup
   ├──► nordvik-efs   (delade uppladdade filer, NFS endast från webb-SG)
   ├──► nordvik-db    (RDS MySQL Multi-AZ, isolerade db-subnät, endast från webb-SG + NACL)
   └──► nordvik-backup-<user>-01  (S3 via gateway endpoint, 30 dagars lifecycle)
```

## Struktur

```
cloudformation/
  01-network.yaml   VPC, 3 lager subnät x 2 AZ, NAT, S3-endpoint, NACL, security groups
  02-s3-backup.yaml Backup-bucket: kryptering, versionering, lifecycle 30 dagar
  03-iam.yaml       IT-drift (admin endast från kontorsnätet), konsult (läs), roll för servrar
  04-data.yaml      RDS MySQL Multi-AZ + Secrets Manager, EFS med mount targets i båda AZ
  05-web.yaml       Launch Template (WordPress + CloudWatch Agent + backup), ALB, Auto Scaling
  06-monitoring.yaml SNS till driftmejl, larm CPU/minne/disk, dashboard
  07-budget.yaml    Månadsbudget 120 USD med larm (us-east-1, där Budgets stöds i CloudFormation)
scripts/
  deploy.sh         Driftsätter alla stackar i rätt ordning (eller en enskild)
  cleanup.sh        Tar bort allt i omvänd ordning
```

Stackarna kopplas ihop med CloudFormation exports (`Fn::ImportValue`), så ordningen är
network → s3 → iam → data → web → monitoring (+ budget i us-east-1).

## Driftsättning (AWS CloudShell, eu-north-1)

```bash
git clone https://github.com/Farideh-Dehghan/nordvik-aws.git
cd nordvik-aws
ADMIN_CIDR=x.x.x.x/32 ALERT_EMAIL=namn@exempel.se bash scripts/deploy.sh        # alla stackar
ADMIN_CIDR=x.x.x.x/32 ALERT_EMAIL=namn@exempel.se bash scripts/deploy.sh web    # endast en stack
```

## Byte till kontorsnätet vid driftsättning

`AdminCidr` sätts på ett ställe (IAM-stacken) och används både av IAM-policyn
`nordvik-deny-outside-office` och av ALB-regeln som skyddar `/wp-admin`.

```bash
ADMIN_CIDR=198.51.100.0/24 bash scripts/deploy.sh iam
ADMIN_CIDR=198.51.100.0/24 bash scripts/deploy.sh web
```

## Rensning

```bash
bash scripts/cleanup.sh
```

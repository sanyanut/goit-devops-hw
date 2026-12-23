# Звіт про виконання — Lesson DB module

Модуль [`modules/rds`](modules/rds) перевірено в AWS CloudShell 23.12.2026 (регіон `us-west-2`).
ID акаунта замінено на `<ACCOUNT_ID>`. Після перевірки всі створені ресурси видалено.

Опис модуля та інструкції — у [README.md](README.md).

## Підсумок

| Перевірка | Результат |
|---|---|
| `use_aurora = false` | Створено RDS instance PostgreSQL 17.9 |
| `use_aurora = true` | RDS замінено на Aurora PostgreSQL 17.7 зміною одного прапора |
| Subnet group, security group, parameter group | Створено в обох режимах |
| Пароль головного користувача | Згенеровано RDS і збережено в Secrets Manager |
| Видалення | 13 ресурсів видалено |

Розгортали лише БД і потрібну їй мережу (`-target=module.rds`), без EKS, Jenkins та Argo CD.

## 1. Звичайна RDS

```
$ terraform apply -target=module.rds
Apply complete! Resources: 11 added, 0 changed, 0 destroyed.

db_endpoint   = "lesson-db-module.c1g2myu22g4l.us-west-2.rds.amazonaws.com"
db_engine     = "postgres 17.9"
db_secret_arn = "arn:aws:secretsmanager:us-west-2:<ACCOUNT_ID>:secret:rds!db-000d3bab-b9e9-49a1-969f-3706785e7c11-N1MGuz"
```

Стан інстансу за даними `aws rds describe-db-instances`:

| Class | Engine | Version | MultiAZ | Status | ParameterGroup | SubnetGroup |
|---|---|---|---|---|---|---|
| db.t4g.micro | postgres | 17.9 | False | available | lesson-db-module-20261223015141831600000001 | lesson-db-module-subnet-group |

## 2. Перемикання на Aurora

```
$ terraform apply -target=module.rds -var="db_use_aurora=true"
Plan: 4 to add, 0 to change, 2 to destroy.
Apply complete! Resources: 4 added, 0 changed, 2 destroyed.

db_endpoint        = "lesson-db-module.cluster-c1g2myu22g4l.us-west-2.rds.amazonaws.com"
db_engine          = "aurora-postgresql 17.7"
db_reader_endpoint = "lesson-db-module.cluster-ro-c1g2myu22g4l.us-west-2.rds.amazonaws.com"
db_secret_arn      = "arn:aws:secretsmanager:us-west-2:<ACCOUNT_ID>:secret:rds!cluster-025ac82c-0902-4f38-9d03-253a9b451672-cQOwKX"
```

- Додано: Aurora Cluster, writer-інстанс, parameter group кластера та parameter group інстансу для `aurora-postgresql17`.
- Видалено: RDS instance та її parameter group.
- VPC, підмережі, subnet group і security group не змінилися.

## 3. Видалення ресурсів

```
$ terraform destroy -target=module.rds -target=module.vpc -var="db_use_aurora=true"
Destroy complete! Resources: 13 destroyed.
```

## Що не перевірено в реальному AWS

- MySQL та Aurora MySQL, `multi_az` і репліки Aurora: їх протестовано лише через `terraform test` з mock-провайдерами.
- Підключення до БД і фактичні значення `max_connections`, `log_statement`, `work_mem`.
- Розгортання всієї інфраструктури цієї гілки разом. EKS, Jenkins та Argo CD перевірено в попередньому завданні.

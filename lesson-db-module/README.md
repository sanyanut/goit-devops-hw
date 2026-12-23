# Lesson DB module — універсальний Terraform-модуль для RDS та Aurora

Модуль [`modules/rds`](modules/rds) створює звичайну RDS instance або Aurora Cluster (PostgreSQL чи MySQL)
залежно від прапора `use_aurora`. Його підключено до інфраструктури з попереднього завдання: VPC, ECR, EKS, Jenkins, Argo CD
(регіон `us-west-2`).

> Звіт про перевірку в AWS — у [REPORT.md](REPORT.md).

| Ресурс | `use_aurora = false` | `use_aurora = true` |
|---|---|---|
| База даних | `aws_db_instance` | `aws_rds_cluster` + `aws_rds_cluster_instance` (writer і, за потреби, reader) |
| DB Subnet Group | так | так |
| Security Group | так | так |
| Parameter Group | `aws_db_parameter_group` | `aws_db_parameter_group` + `aws_rds_cluster_parameter_group` |

## Структура проєкту

```
lesson-db-module/
├── main.tf                  # Провайдери та підключення модулів
├── backend.tf               # Бекенд для стейтів (S3 + DynamoDB)
├── variables.tf             # Змінні проєкту, зокрема db_*
├── outputs.tf               # Загальні виводи
├── terraform.tfvars.example # Приклад значень
├── Jenkinsfile
├── modules/
│   ├── rds/
│   │   ├── rds.tf           # RDS instance
│   │   ├── aurora.tf        # Aurora Cluster, інстанси, parameter group кластера
│   │   ├── shared.tf        # Subnet group, security group, parameter group, обчислення значень
│   │   ├── variables.tf
│   │   └── outputs.tf
│   ├── s3-backend/          # S3 і DynamoDB для стейту
│   ├── vpc/
│   ├── ecr/
│   ├── eks/
│   ├── jenkins/
│   └── argo_cd/
└── charts/django-app/       # Helm-чарт застосунку
```

## Приклад використання модуля

Обов'язкові лише `name`, `vpc_id` і `subnet_ids`. Цей код створює PostgreSQL 17 на `db.t4g.micro`:

```hcl
module "rds" {
  source = "./modules/rds"
  name   = "my-app-db"

  vpc_id              = module.vpc.vpc_id
  subnet_ids          = module.vpc.private_subnet_ids
  allowed_cidr_blocks = ["10.0.4.0/24", "10.0.5.0/24", "10.0.6.0/24"]
}
```

Aurora PostgreSQL з одним writer — додайте один рядок:

```hcl
  use_aurora = true
```

Приклад із більшою кількістю налаштувань:

```hcl
module "rds" {
  source = "./modules/rds"
  name   = "my-app-db"

  use_aurora           = true
  engine               = "postgres"
  engine_version       = "17.7"
  instance_class       = "db.r7g.large"
  multi_az             = true
  aurora_replica_count = 2

  db_name  = "app"
  username = "dbadmin"

  vpc_id                     = module.vpc.vpc_id
  subnet_ids                 = module.vpc.private_subnet_ids
  allowed_security_group_ids = [module.eks.cluster_security_group_id]

  parameters = {
    max_connections = { value = "300" }
    work_mem        = { value = "16384", apply_method = "immediate" }
  }

  backup_retention_period = 14
  tags                    = { Environment = "production" }
}
```

## Як змінити тип БД, engine, версію та клас інстансу

| Що змінити | Як |
|---|---|
| RDS ↔ Aurora | `use_aurora = true` або `false`. `engine` змінювати не потрібно: `postgres` стає `aurora-postgresql`, `mysql` — `aurora-mysql` |
| PostgreSQL ↔ MySQL | `engine = "postgres"` або `"mysql"`. Порт, версія та параметри за замовчуванням зміняться самі |
| Версію | `engine_version = "17"`. Family для parameter group визначається автоматично. Для нової мажорної версії додайте `allow_major_version_upgrade = true` |
| Клас інстансу | `instance_class = "db.t4g.large"`. Aurora не підтримує `micro` і `small` |
| Високу доступність | `multi_az = true`: для RDS — резервна копія в іншій зоні, для Aurora — щонайменше одна репліка |
| Кількість реплік Aurora | `aurora_replica_count = 2` |
| Параметри СУБД | `parameters = { work_mem = { value = "16384" } }` |

У цьому проєкті те саме задається в `terraform.tfvars` через `db_use_aurora`, `db_engine`, `db_engine_version`,
`db_instance_class` і `db_multi_az`.

- **Зміна `use_aurora` або `engine` для наявної БД видаляє її та створює нову, порожню.** Дані потрібно перенести окремо,
  наприклад через snapshot або `pg_dump`. Значення `deletion_protection = true` захищає від випадкового видалення.
- Якщо задано `engine_version` або `instance_class`, під час перемикання перевірте, що нова СУБД їх підтримує, або приберіть їх.
  Для Aurora вказуйте повну версію. Доступні версії:

  ```bash
  aws rds describe-db-engine-versions --engine aurora-postgresql --region us-west-2 \
    --query 'DBEngineVersions[].EngineVersion' --output text
  ```

- Без `apply_immediately = true` зміни класу чи версії чекають на вікно обслуговування.
- Параметри мають `apply_method = "pending-reboot"`, тож на наявній БД набувають чинності після перезавантаження.
  Для динамічних параметрів можна вказати `immediate`.

## Базові параметри СУБД

| PostgreSQL | Значення | MySQL | Значення |
|---|---|---|---|
| `max_connections` | 100 | `max_connections` | 100 |
| `log_statement` | `ddl` | `slow_query_log` | 1 |
| `work_mem` | 8192 КБ | `sort_buffer_size` | 524288 байтів |

У MySQL немає `log_statement` і `work_mem`, тому використано найближчі аналоги.

## Змінні модуля

### Тип бази даних

| Змінна | Тип | За замовчуванням | Опис |
|---|---|---|---|
| `name` | `string` | обов'язкова | Ідентифікатор БД і префікс назв пов'язаних ресурсів |
| `use_aurora` | `bool` | `false` | `true` — Aurora Cluster, `false` — звичайна RDS |
| `engine` | `string` | `"postgres"` | `postgres` або `mysql` (також `aurora-postgresql`, `aurora-mysql`) |
| `engine_version` | `string` | `null` | Версія. `null` — postgres 17, mysql 8.4, aurora-postgresql 17.7, aurora-mysql 8.0 |
| `parameter_group_family` | `string` | `null` | Family для parameter group. `null` — визначається автоматично |
| `instance_class` | `string` | `null` | Клас інстансу. `null` — `db.t4g.micro` для RDS, `db.t4g.medium` для Aurora |
| `multi_az` | `bool` | `false` | Висока доступність |
| `aurora_replica_count` | `number` | `0` | Кількість реплік Aurora, крім writer (0–15) |

### База даних і доступ

| Змінна | Тип | За замовчуванням | Опис |
|---|---|---|---|
| `db_name` | `string` | `"app"` | Назва початкової бази |
| `username` | `string` | `"dbadmin"` | Логін головного користувача |
| `password` | `string` | `null` | Пароль. `null` — RDS генерує його і зберігає в Secrets Manager |
| `port` | `number` | `null` | Порт. `null` — 5432 для PostgreSQL, 3306 для MySQL |

### Мережа

| Змінна | Тип | За замовчуванням | Опис |
|---|---|---|---|
| `vpc_id` | `string` | обов'язкова | VPC для security group |
| `subnet_ids` | `list(string)` | обов'язкова | Щонайменше дві підмережі в різних зонах |
| `allowed_cidr_blocks` | `list(string)` | `[]` | CIDR-блоки, яким дозволено доступ |
| `allowed_security_group_ids` | `list(string)` | `[]` | Security groups, яким дозволено доступ |
| `publicly_accessible` | `bool` | `false` | Публічна IP-адреса |

Якщо не задати ні `allowed_cidr_blocks`, ні `allowed_security_group_ids`, підключитися до БД не зможе ніхто.

### Параметри, сховище, обслуговування

| Змінна | Тип | За замовчуванням | Опис |
|---|---|---|---|
| `parameters` | `map(object)` | `{}` | Доповнює або замінює базові параметри: `{ value, apply_method }` |
| `allocated_storage` | `number` | `20` | Розмір диска, ГБ (лише RDS) |
| `max_allocated_storage` | `number` | `100` | Межа автозбільшення диска, ГБ; `0` — вимкнено (лише RDS) |
| `storage_type` | `string` | `"gp3"` | Тип диска (лише RDS) |
| `storage_encrypted` | `bool` | `true` | Шифрування сховища |
| `kms_key_id` | `string` | `null` | ARN KMS-ключа. `null` — ключ `aws/rds` |
| `backup_retention_period` | `number` | `7` | Скільки днів зберігати резервні копії (0–35, для Aurora — від 1) |
| `deletion_protection` | `bool` | `true` | Захист від видалення |
| `skip_final_snapshot` | `bool` | `false` | Не створювати фінальний snapshot `<name>-final` |
| `apply_immediately` | `bool` | `false` | Застосовувати зміни одразу |
| `auto_minor_version_upgrade` | `bool` | `false` | Автоматичне оновлення мінорної версії |
| `allow_major_version_upgrade` | `bool` | `false` | Дозволити оновлення мажорної версії |
| `cloudwatch_logs_exports` | `list(string)` | `[]` | Журнали для CloudWatch: `["postgresql"]` або `["error", "slowquery"]` |
| `tags` | `map(string)` | `{}` | Додаткові теги |

### Виводи модуля

`endpoint`, `reader_endpoint`, `port`, `db_name`, `username`, `master_user_secret_arn`, `identifier`, `engine`, `engine_version`,
`instance_class`, `security_group_id`, `subnet_group_name`, `parameter_group_name`, `cluster_parameter_group_name`.

`endpoint` веде на RDS instance або на writer Aurora, тому після перемикання застосунок бере адресу з того самого виводу.

## Запуск

Потрібні: Terraform >= 1.5, AWS CLI v2 (`aws configure`), для повного запуску — також kubectl.

> **Вартість.** EKS, ноди, NAT Gateway, балансувальники, RDS/Aurora та секрет у Secrets Manager платні.
> Після перевірки [видаліть ресурси](#видалення-ресурсів).

```bash
cd lesson-db-module
cp terraform.tfvars.example terraform.tfvars   # впишіть github_token, за потреби db_*
```

**Перший запуск.** S3-бакет для стейту створює цей самий проєкт, тому спочатку закоментуйте блок `terraform { ... }` у `backend.tf`.

### Лише база даних

Найшвидший спосіб перевірити модуль: створюються тільки VPC, підмережі та БД, без EKS, NAT Gateway, Jenkins і Argo CD.
`github_token` тут не використовується, тож підійде будь-яке значення.

```bash
terraform init
terraform apply -target=module.rds                              # звичайна RDS
terraform apply -target=module.rds -var="db_use_aurora=true"    # заміна на Aurora
```

Після перевірки видаліть створене (для Aurora додайте `-var="db_use_aurora=true"`):

```bash
terraform destroy -target=module.rds -target=module.vpc
```

### Уся інфраструктура

```bash
terraform init
terraform plan
terraform apply
```

Потім розкоментуйте `backend.tf` і перенесіть стейт у S3: `terraform init -migrate-state`.

Для Jenkins та Argo CD потрібні GitOps-репозиторій і GitHub token, а Jenkins збирає образ із гілки `lesson-db-module` на GitHub.
Якщо акаунт забороняє `iam:CreateRole`, задайте в `terraform.tfvars` готові ролі (приклад — у `terraform.tfvars.example`).
Докладно про CI/CD — у README гілки [`lesson-8-9`](https://github.com/sanyanut/goit-devops-hw/blob/lesson-8-9/lesson-8-9/README.md).

### Підключення до БД

```bash
terraform output db_endpoint
terraform output db_engine

# логін і пароль
aws secretsmanager get-secret-value --region us-west-2 \
  --secret-id "$(terraform output -raw db_secret_arn)" --query SecretString --output text
```

База доступна лише з приватних підмереж. Після повного запуску підключитися можна з пода в EKS:

```bash
kubectl run psql --rm -it --image=postgres:17 --restart=Never -- \
  psql "host=$(terraform output -raw db_endpoint) dbname=django_db user=django sslmode=require"
```

У psql перевірте параметри: `SHOW max_connections;`, `SHOW log_statement;`, `SHOW work_mem;`.

## Видалення ресурсів

`terraform destroy` видаляє й S3-бакет із DynamoDB-таблицею, у яких зберігається стейт. Порядок дій:

1. Якщо розгортали Argo CD, спочатку видаліть застосунок, інакше його балансувальник заблокує видалення VPC:

   ```bash
   kubectl delete application django-app -n argocd
   ```

2. Якщо стейт уже в S3, закоментуйте `backend.tf` і поверніть стейт локально: `terraform init -migrate-state`.
3. Видаліть усе:

   ```bash
   terraform destroy
   ```

У `main.tf` для БД вимкнено `deletion_protection` і фінальний snapshot, щоб `destroy` спрацював без додаткових кроків.
**Для продакшну приберіть ці рядки:** безпечні значення модуль має за замовчуванням.

Щоб розгорнути проєкт знову, почніть із розділу «Перший запуск»: бакета для стейту вже немає.

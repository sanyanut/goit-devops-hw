# Lesson 5 — Terraform: S3-бекенд, VPC та ECR на AWS

Terraform-проєкт, що розгортає базову інфраструктуру в AWS (регіон `us-west-2`):

- **S3 + DynamoDB** — віддалене зберігання стейту з версіюванням і блокуванням;
- **VPC** — мережа з 3 публічними та 3 приватними підмережами, Internet Gateway, NAT Gateway і таблицями маршрутів;
- **ECR** — приватний реєстр Docker-образів з автоматичним скануванням.

## Структура проєкту

```
lesson-5/
│
├── main.tf                  # Провайдер AWS і підключення модулів
├── backend.tf               # Бекенд для стейтів (S3 + DynamoDB)
├── outputs.tf               # Загальні вихідні дані з усіх модулів
│
├── modules/
│   ├── s3-backend/          # S3-бакет для стейтів + таблиця DynamoDB для блокування
│   │   ├── s3.tf
│   │   ├── dynamodb.tf
│   │   ├── variables.tf
│   │   └── outputs.tf
│   │
│   ├── vpc/                 # VPC, підмережі, IGW, NAT, маршрутизація
│   │   ├── vpc.tf
│   │   ├── routes.tf
│   │   ├── variables.tf
│   │   └── outputs.tf
│   │
│   └── ecr/                 # ECR-репозиторій
│       ├── ecr.tf
│       ├── variables.tf
│       └── outputs.tf
│
└── README.md
```

## Вимоги

- [Terraform](https://developer.hashicorp.com/terraform/install) >= 1.5
- [AWS CLI](https://aws.amazon.com/cli/) з налаштованими обліковими даними (`aws configure`)
- IAM-користувач із правами на S3, DynamoDB, EC2/VPC та ECR

Перевірити, що облікові дані працюють:

```bash
aws sts get-caller-identity
```

> Назва S3-бакета має бути **глобально унікальною**. Якщо `sanyanut-terraform-state-lesson-5` зайнята,
> змініть її в `main.tf` (модуль `s3_backend`) **і** в `backend.tf`.

## Команди

```bash
terraform init      # ініціалізація: завантаження провайдерів, модулів, підключення бекенду
terraform plan      # попередній перегляд змін
terraform apply     # створення / оновлення ресурсів
terraform destroy   # видалення всіх ресурсів
```

Корисні додатково:

```bash
terraform fmt -recursive   # форматування коду
terraform validate         # перевірка синтаксису та конфігурації
terraform output           # перегляд вихідних даних
```

## Перший запуск (bootstrap бекенду)

S3-бакет і таблиця DynamoDB, у яких зберігається стейт, створюються **цим же** проєктом.
Тому при першому запуску бекенду ще не існує, і стейт спочатку зберігається локально:

1. Закоментуйте блок `terraform { backend "s3" { ... } }` у `backend.tf`.
2. Створіть інфраструктуру з локальним стейтом:
   ```bash
   terraform init
   terraform apply
   ```
3. Розкоментуйте `backend.tf` і перенесіть стейт у S3:
   ```bash
   terraform init -migrate-state
   ```
   На запитання `Do you want to copy existing state to the new backend?` відповідайте `yes`.
4. Після цього стейт зберігається в `s3://sanyanut-terraform-state-lesson-5/lesson-5/terraform.tfstate`,
   а блокування виконується через таблицю `sanyanut-terraform-locks`. Локальний `terraform.tfstate` можна видалити.

Надалі достатньо звичайних `terraform plan` / `terraform apply`.

## Видалення інфраструктури

> ⚠️ Невикористані ресурси коштують грошей (особливо **NAT Gateway** та Elastic IP).
> Після перевірки обов'язково видаляйте ресурси.

`terraform destroy` видаляє **також** S3-бакет і таблицю DynamoDB, у яких лежить сам стейт.
Щоб видалення пройшло коректно, спочатку поверніть стейт локально:

1. Закоментуйте блок у `backend.tf`.
2. Перенесіть стейт із S3 на локальний диск:
   ```bash
   terraform init -migrate-state
   ```
3. Видаліть усі ресурси:
   ```bash
   terraform destroy
   ```

Для наступного розгортання знову виконайте кроки з розділу [«Перший запуск»](#перший-запуск-bootstrap-бекенду) —
спочатку створюється бекенд, і лише потім стейт переноситься в нього.

## Модулі

### `s3-backend`

Створює інфраструктуру для віддаленого зберігання стейту.

| Ресурс | Призначення |
|---|---|
| `aws_s3_bucket` | Бакет для файлів `terraform.tfstate` |
| `aws_s3_bucket_versioning` | Версіювання — історія всіх змін стейту, можливість відкату |
| `aws_s3_bucket_server_side_encryption_configuration` | Шифрування AES256 на боці сервера |
| `aws_s3_bucket_public_access_block` | Повна заборона публічного доступу |
| `aws_s3_bucket_ownership_controls` | Вимкнення ACL (`BucketOwnerEnforced`) |
| `aws_dynamodb_table` | Таблиця з ключем `LockID` для блокування стейту (`PAY_PER_REQUEST`) |

**Змінні:** `bucket_name`, `table_name` (default `terraform-locks`), `force_destroy` (default `true`).
**Виходи:** `s3_bucket_name`, `s3_bucket_arn`, `s3_bucket_url`, `dynamodb_table_name`, `dynamodb_table_arn`.

### `vpc`

Створює мережеву інфраструктуру.

- **VPC** із заданим CIDR (`10.0.0.0/16`), увімкнені DNS support / hostnames.
- **3 публічні підмережі** (`10.0.1.0/24`–`10.0.3.0/24`) у зонах `us-west-2a/b/c`, з автопризначенням публічних IP.
- **3 приватні підмережі** (`10.0.4.0/24`–`10.0.6.0/24`) у тих самих зонах.
- **Internet Gateway** — вихід в інтернет для публічних підмереж.
- **NAT Gateway** (з Elastic IP) у першій публічній підмережі — вихідний доступ в інтернет для приватних підмереж.
- **Route Tables:**
  - публічна: `0.0.0.0/0 → Internet Gateway`, асоційована з усіма публічними підмережами;
  - приватна: `0.0.0.0/0 → NAT Gateway`, асоційована з усіма приватними підмережами.

> Для навчального проєкту використовується один NAT Gateway (дешевше). У продакшені зазвичай
> створюють по NAT Gateway у кожній зоні доступності для відмовостійкості.

**Змінні:** `vpc_cidr_block`, `public_subnets`, `private_subnets`, `availability_zones`, `vpc_name`.
**Виходи:** `vpc_id`, `vpc_cidr_block`, `public_subnet_ids`, `private_subnet_ids`, `internet_gateway_id`,
`nat_gateway_id`, `public_route_table_id`, `private_route_table_id`.

### `ecr`

Створює приватний реєстр Docker-образів.

- **`aws_ecr_repository`** з `scan_on_push = true` — кожен завантажений образ автоматично сканується на вразливості; шифрування AES256.
- **`aws_ecr_repository_policy`** — політика доступу: push/pull дозволено лише IAM-сутностям поточного AWS-акаунта.
- **`aws_ecr_lifecycle_policy`** — зберігаються лише останні `max_image_count` (10) образів, старіші видаляються автоматично.

**Змінні:** `ecr_name`, `scan_on_push` (default `true`), `image_tag_mutability` (default `MUTABLE`),
`force_delete` (default `true`), `max_image_count` (default `10`).
**Виходи:** `repository_url`, `repository_arn`, `repository_name`.

#### Завантаження образу в ECR

```bash
REPO_URL=$(terraform output -raw ecr_repository_url)
aws ecr get-login-password --region us-west-2 | docker login --username AWS --password-stdin "${REPO_URL%%/*}"
docker build -t lesson-5-app .
docker tag lesson-5-app:latest "$REPO_URL:latest"
docker push "$REPO_URL:latest"
```

## Вихідні дані (`outputs.tf`)

| Output | Опис |
|---|---|
| `s3_bucket_name` / `s3_bucket_url` | Назва та URL S3-бакета зі стейтами |
| `dynamodb_table_name` | Таблиця DynamoDB для блокування |
| `vpc_id` | ID VPC |
| `public_subnet_ids` / `private_subnet_ids` | ID підмереж |
| `internet_gateway_id` / `nat_gateway_id` | ID шлюзів |
| `ecr_repository_url` | URL ECR-репозиторію |

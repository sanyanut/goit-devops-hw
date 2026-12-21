# Lesson 7 — EKS, ECR та Helm-чарт для Django

Terraform-проєкт розгортає в AWS (регіон `us-west-2`) інфраструктуру для Django-застосунку з теми 4,
а Helm-чарт запускає його в Kubernetes:

- **S3 + DynamoDB** — віддалений стейт Terraform з версіюванням і блокуванням;
- **VPC** — та сама мережа, що й у попередньому ДЗ (3 публічні + 3 приватні підмережі, IGW, NAT),
  плюс теги підмереж, потрібні EKS для створення LoadBalancer;
- **ECR** — приватний реєстр для Docker-образу Django;
- **EKS** — кластер Kubernetes із managed node group у приватних підмережах і add-on `metrics-server`;
- **Helm-чарт `django-app`** — Deployment, Service (LoadBalancer), HPA (2→6 подів при CPU > 70%), ConfigMap.

> Звіт про фактичне розгортання з виводами команд — у [REPORT.md](REPORT.md).

## Структура проєкту

```
lesson-7/
│
├── main.tf                  # Провайдер AWS і підключення модулів
├── backend.tf               # Бекенд для стейтів (S3 + DynamoDB)
├── outputs.tf               # Загальні вихідні дані з усіх модулів
├── variables.tf             # Опційні ARN існуючих IAM-ролей для EKS
│
├── modules/
│   ├── s3-backend/          # S3-бакет для стейтів + DynamoDB для блокування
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
│   ├── ecr/                 # ECR-репозиторій
│   │   ├── ecr.tf
│   │   ├── variables.tf
│   │   └── outputs.tf
│   │
│   └── eks/                 # EKS-кластер, IAM-ролі, node group, metrics-server
│       ├── eks.tf
│       ├── variables.tf
│       └── outputs.tf
│
├── charts/
│   └── django-app/
│       ├── templates/
│       │   ├── deployment.yaml   # Django з образом з ECR, envFrom: ConfigMap + Secret
│       │   ├── service.yaml      # Service типу LoadBalancer
│       │   ├── configmap.yaml    # Змінні середовища з теми 4
│       │   ├── hpa.yaml          # HorizontalPodAutoscaler 2–6 подів, CPU 70%
│       │   ├── secret.yaml       # Чутливі змінні (пароль БД, SECRET_KEY)
│       │   ├── postgres.yaml     # PostgreSQL для застосунку (Deployment + Service)
│       │   ├── _helpers.tpl
│       │   └── NOTES.txt
│       ├── Chart.yaml
│       ├── values.yaml           # Параметри образу, сервісу, конфігурації та autoscaler
│       └── values-eks-auto-mode.yaml  # Додаткові значення для кластера в EKS Auto Mode (NLB)
│
├── README.md
└── REPORT.md                # Звіт про розгортання та перевірку
```

## Вимоги

- [Terraform](https://developer.hashicorp.com/terraform/install) >= 1.5
- [AWS CLI v2](https://aws.amazon.com/cli/) з налаштованими обліковими даними (`aws configure`)
- [kubectl](https://kubernetes.io/docs/tasks/tools/)
- [Helm 3](https://helm.sh/docs/intro/install/)
- Docker
- IAM-користувач із правами на S3, DynamoDB, EC2/VPC, ECR, EKS та IAM (створення ролей)

```bash
aws sts get-caller-identity
```

> **Вартість.** EKS control plane (~$0.10/год), дві ноди `t3.medium`, NAT Gateway і Load Balancer
> оплачуються погодинно. Після перевірки видаліть ресурси (див. [Видалення](#видалення-ресурсів)).

## 1. Створення інфраструктури (Terraform)

### Перший запуск (bootstrap бекенду)

S3-бакет і таблиця DynamoDB для стейту створюються **цим же** проєктом, тому спочатку стейт локальний:

1. Закоментуйте блок `terraform { backend "s3" { ... } }` у `backend.tf`.
2. Створіть інфраструктуру:
   ```bash
   cd lesson-7
   terraform init
   terraform plan
   terraform apply
   ```
   Створення EKS-кластера та node group триває ~15 хвилин.
3. Розкоментуйте `backend.tf` і перенесіть стейт у S3:
   ```bash
   terraform init -migrate-state
   ```

Надалі достатньо `terraform init` / `plan` / `apply`.

> Назва S3-бакета має бути глобально унікальною. Якщо `sanyanut-tfstate-lesson-7-usw2` зайнята,
> змініть її в `main.tf` (модуль `s3_backend`) **і** в `backend.tf`.

### Модуль `eks`

| Ресурс | Призначення |
|---|---|
| `aws_iam_role.cluster` + `AmazonEKSClusterPolicy` | Роль, від імені якої працює control plane |
| `aws_eks_cluster.main` | Кластер у VPC з модуля `vpc` (приватні + публічні підмережі), публічний і приватний endpoint API |
| `access_config` | Режим `API_AND_CONFIG_MAP`; користувач, що створив кластер, автоматично отримує cluster-admin — `kubectl` працює одразу |
| `aws_iam_role.node` + `AmazonEKSWorkerNodePolicy`, `AmazonEKS_CNI_Policy`, `AmazonEC2ContainerRegistryReadOnly` | Роль нод: реєстрація в кластері, мережа подів, pull образів з ECR |
| `aws_eks_node_group.main` | Managed node group (`t3.medium`, 1–3 ноди, бажано 2) у **приватних** підмережах, вихід в інтернет через NAT |
| `aws_eks_addon.metrics_server` | `metrics-server` — джерело метрик CPU для HPA |

**Змінні:** `cluster_name`, `cluster_version` (default `1.35`), `private_subnet_ids`, `public_subnet_ids`,
`public_access_cidrs`, `node_instance_types`, `node_disk_size`, `node_desired_size`, `node_min_size`,
`node_max_size`, `enable_metrics_server`.
**Виходи:** `cluster_name`, `cluster_endpoint`, `cluster_version`, `cluster_arn`,
`cluster_certificate_authority_data`, `cluster_security_group_id`, `node_group_name`, `node_role_arn`.

#### Якщо немає прав на `iam:CreateRole`

В акаунтах, де IAM-ролі створює адміністратор, `terraform apply` падає з `AccessDenied ... iam:CreateRole`.
Тоді модуль може використати вже існуючі ролі (змінні `cluster_role_arn` / `node_role_arn`;
у корені — `eks_cluster_role_arn` / `eks_node_role_arn`). Знайти ролі:

```bash
aws iam list-roles --query "Roles[].[RoleName,Arn]" --output table
```

Потрібні: роль із trust policy для `eks.amazonaws.com` і `AmazonEKSClusterPolicy`, та роль для
`ec2.amazonaws.com` з `AmazonEKSWorkerNodePolicy`, `AmazonEKS_CNI_Policy`, `AmazonEC2ContainerRegistryReadOnly`.

```bash
terraform apply \
  -var 'eks_cluster_role_arn=arn:aws:iam::<ACCOUNT_ID>:role/<cluster-role>' \
  -var 'eks_node_role_arn=arn:aws:iam::<ACCOUNT_ID>:role/<node-role>'
```

#### EKS Auto Mode (`auto_mode = true`)

Модуль підтримує два режими:

| | Managed node group (за замовчуванням) | EKS Auto Mode |
|---|---|---|
| Ноди | `aws_eks_node_group` (t3.medium, 1–3) | AWS сам підбирає й масштабує EC2 (node pools `general-purpose`, `system`) |
| Мережа подів, LB, диски | add-ons + in-tree контролер | вбудовані в Auto Mode |
| Політики ролі нод | `AmazonEKSWorkerNodePolicy`, `AmazonEKS_CNI_Policy`, `AmazonEC2ContainerRegistryReadOnly` | `AmazonEKSWorkerNodeMinimalPolicy`, `AmazonEC2ContainerRegistryPullOnly` |
| Політики ролі кластера | `AmazonEKSClusterPolicy` | + `AmazonEKSComputePolicy`, `AmazonEKSBlockStoragePolicy`, `AmazonEKSLoadBalancingPolicy`, `AmazonEKSNetworkingPolicy` |

У навчальному акаунті курсу підготовлено ролі саме для Auto Mode, тому `terraform.tfvars` виглядає так:

```hcl
eks_auto_mode        = true
eks_cluster_role_arn = "arn:aws:iam::<ACCOUNT_ID>:role/focc-eks-cluster-role"
eks_node_role_arn    = "arn:aws:iam::<ACCOUNT_ID>:role/focc-eks-node-role"
```

В Auto Mode `kubectl get nodes` спочатку порожній — ноди з'являються, щойно в кластер потрапляють поди
(metrics-server, застосунок). Сервіс `LoadBalancer` обслуговує вбудований контролер Auto Mode, тому чарт
встановлюється з `-f charts/django-app/values-eks-auto-mode.yaml` (NLB, `internet-facing`).

> Якщо у вашому регіоні версія `1.35` недоступна, перегляньте підтримувані:
> `aws eks describe-cluster-versions --region us-west-2` і змініть `cluster_version` у `main.tf`.

### Модуль `ecr`

- `aws_ecr_repository` (`lesson-7-django-app`) зі `scan_on_push = true` і шифруванням AES256;
- `aws_ecr_repository_policy` — push/pull лише для IAM-сутностей поточного акаунта;
- `aws_ecr_lifecycle_policy` — зберігаються останні 10 образів.

**Змінні:** `ecr_name`, `scan_on_push`, `image_tag_mutability`, `force_delete`, `max_image_count`.
**Виходи:** `repository_url`, `repository_arn`, `repository_name`.

### Модуль `vpc`

Як у lesson-5, плюс змінна `cluster_name`: якщо її задано, підмережі отримують теги
`kubernetes.io/cluster/<cluster_name>=shared`, а також `kubernetes.io/role/elb=1` (публічні) та
`kubernetes.io/role/internal-elb=1` (приватні). За ними EKS обирає підмережі для Load Balancer.

## 2. Доступ до кластера через kubectl

```bash
aws eks update-kubeconfig --region us-west-2 --name lesson-7-eks
kubectl get nodes
kubectl get pods -n kube-system
```

Ту ж команду показує `terraform output kubeconfig_command`.

## 3. Завантаження Docker-образу Django в ECR

Образ збирається з `app/` (тема 4) у корені репозиторію. Ноди EKS — `linux/amd64`,
тому на Apple Silicon збирайте з `--platform linux/amd64`.

```bash
cd lesson-7
REPO_URL=$(terraform output -raw ecr_repository_url)

aws ecr get-login-password --region us-west-2 \
  | docker login --username AWS --password-stdin "${REPO_URL%%/*}"

docker build --platform linux/amd64 -t django-app ../app
docker tag django-app:latest "$REPO_URL:latest"
docker push "$REPO_URL:latest"

aws ecr list-images --repository-name lesson-7-django-app --region us-west-2
```

PowerShell-варіант перших двох кроків:

```powershell
$REPO_URL = terraform output -raw ecr_repository_url
aws ecr get-login-password --region us-west-2 | docker login --username AWS --password-stdin $REPO_URL.Split('/')[0]
```

## 4. Розгортання застосунку через Helm

### Що є в чарті

- **Deployment** — образ Django з ECR; змінні середовища підключені через `envFrom`
  (`configMapRef` + `secretRef`); readiness/liveness-проби; `resources.requests.cpu` (потрібен для HPA);
  init-контейнер чекає готовності PostgreSQL. Анотації `checksum/config` перезапускають поди при зміні конфігурації.
- **Service** — тип `LoadBalancer`, порт 80 → 8000 контейнера.
- **HPA** — `autoscaling/v2`, від 2 до 6 подів, ціль — 70% CPU від `requests`.
- **ConfigMap** — змінні середовища з теми 4 (`docker-compose.yml` / `.env.example`):
  `DJANGO_DEBUG`, `DJANGO_ALLOWED_HOSTS`, `POSTGRES_DB`, `POSTGRES_USER`, `POSTGRES_HOST`, `POSTGRES_PORT`.
- **Secret** — чутливі змінні з теми 4: `DJANGO_SECRET_KEY`, `POSTGRES_PASSWORD`
  (в ConfigMap паролі не зберігаються).
- **PostgreSQL** — застосунок з теми 4 при старті виконує `migrate`, тому чарт піднімає БД
  (`postgres:16-alpine`, Service `<release>-postgres`). Дані в `emptyDir` — лише для навчання;
  вимикається `postgresql.enabled=false`, тоді в `config.POSTGRES_HOST` вкажіть зовнішню БД (наприклад, RDS).

### Основні параметри `values.yaml`

| Параметр | Значення за замовчуванням |
|---|---|
| `image.repository` / `image.tag` | URL ECR-репозиторію / `latest` |
| `service.type` / `service.port` | `LoadBalancer` / `80` |
| `autoscaling.minReplicas` / `maxReplicas` | `2` / `6` |
| `autoscaling.targetCPUUtilizationPercentage` | `70` |
| `config.*` | Змінні для ConfigMap |
| `secret.*` | Змінні для Secret |
| `postgresql.enabled` | `true` |

### Встановлення

```bash
cd lesson-7
helm lint charts/django-app

helm upgrade --install django-app charts/django-app \
  --set image.repository="$(terraform output -raw ecr_repository_url)" \
  --set image.tag=latest \
  --set secret.DJANGO_SECRET_KEY="$(openssl rand -hex 32)"
```

Для кластера в EKS Auto Mode додайте файл зі значеннями для NLB:

```bash
helm upgrade --install django-app charts/django-app \
  -f charts/django-app/values-eks-auto-mode.yaml \
  --set image.repository="$(terraform output -raw ecr_repository_url)" \
  --set secret.DJANGO_SECRET_KEY="$(openssl rand -hex 32)"
```

### Перевірка

```bash
helm list
kubectl get deploy,pods,svc,hpa,configmap

# змінні з ConfigMap всередині контейнера
kubectl exec deploy/django-app -- env | grep -E 'DJANGO|POSTGRES'

# зовнішня адреса LoadBalancer (з'являється за 1–3 хв)
kubectl get svc django-app -o jsonpath='{.status.loadBalancer.ingress[0].hostname}'
```

Відкрийте `http://<hostname>` — сторінка покаже версію PostgreSQL, тобто Django отримав параметри
підключення з ConfigMap/Secret.

Перевірка HPA під навантаженням:

```bash
kubectl top pods
kubectl run load --rm -it --image=busybox:1.37 --restart=Never -- \
  sh -c 'while true; do wget -q -O- http://django-app >/dev/null; done'

# в іншому терміналі
kubectl get hpa django-app -w
```

Коли CPU перевищить 70%, кількість реплік зросте (максимум 6), після зняття навантаження — повернеться до 2.

### Оновлення та видалення релізу

```bash
helm upgrade django-app charts/django-app --reuse-values --set image.tag=v2
helm rollback django-app 1
helm uninstall django-app
```

## Видалення ресурсів

Спочатку видаліть Helm-реліз — інакше Load Balancer, створений Kubernetes, залишиться у VPC
і заблокує видалення підмереж:

```bash
helm uninstall django-app
terraform destroy
```

Бекенд (S3 + DynamoDB) теж створений цим проєктом. Щоб видалити його разом з усім іншим,
спочатку перенесіть стейт локально: закоментуйте `backend.tf`, виконайте `terraform init -migrate-state`,
потім `terraform destroy`.

## Вихідні дані (`outputs.tf`)

| Output | Опис |
|---|---|
| `s3_bucket_name` / `s3_bucket_url` | S3-бакет зі стейтами |
| `dynamodb_table_name` | Таблиця DynamoDB для блокування |
| `vpc_id`, `public_subnet_ids`, `private_subnet_ids` | Мережа |
| `internet_gateway_id` / `nat_gateway_id` | Шлюзи |
| `ecr_repository_url` | URL ECR-репозиторію |
| `eks_cluster_name` / `eks_cluster_endpoint` | Кластер EKS |
| `eks_node_group_name` | Node group |
| `kubeconfig_command` | Команда для налаштування kubectl |

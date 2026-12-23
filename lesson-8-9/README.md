# Lesson 8-9 — CI/CD: Jenkins + Kaniko + ECR + Helm + Argo CD

Після `git push` застосунок оновлюється в кластері без ручних дій: Jenkins збирає образ і публікує його в ECR,
записує новий тег у Helm-чарт в окремому Git-репозиторії, а Argo CD синхронізує цей чарт із кластером EKS.
Уся інфраструктура, включно з Jenkins та Argo CD, створюється через Terraform (регіон `us-west-2`).

> Звіт про фактичне розгортання з виводами команд — у [REPORT.md](REPORT.md).

## Схема CI/CD

```mermaid
flowchart LR
    dev([Розробник]) -->|git push| src[(goit-devops-hw<br/>гілка lesson-8-9<br/>app/ + Jenkinsfile)]

    subgraph eks[EKS-кластер]
        jenkins[Jenkins] -->|створює под| agent[Kubernetes-агент<br/>Kaniko + Git]
        argo[Argo CD] -->|sync| app[Django<br/>Deployment, Service, HPA]
    end

    src -->|1. pollSCM, ~5 хв| jenkins
    agent -->|2. push образу| ecr[(Amazon ECR)]
    agent -->|3. новий тег у values.yaml| gitops[(goit-devops-hw-gitops<br/>гілка main<br/>charts/django-app)]
    gitops -->|4. перевірка, ~1-2 хв| argo
    ecr -->|5. pull образу| app
```

| Репозиторій | Що містить | Хто змінює |
|---|---|---|
| `goit-devops-hw`, гілка `lesson-8-9` | Код Django (`app/`), `Jenkinsfile`, Terraform | Розробник |
| `goit-devops-hw-gitops`, гілка `main` | Helm-чарт `charts/django-app` | Jenkins (тег образу), розробник (решта) |

Окремий GitOps-репозиторій потрібен, щоб коміти Jenkins не запускали нову збірку.
Каталог `charts/django-app` у цьому проєкті — початкова версія чарта, яку копіюють у GitOps-репозиторій один раз.

## Структура проєкту

```
lesson-8-9/
├── main.tf                      # Провайдери AWS, Kubernetes, Helm і підключення модулів
├── backend.tf                   # Бекенд для стейтів (S3 + DynamoDB)
├── variables.tf                 # Змінні: токен GitHub, репозиторії, IAM
├── outputs.tf                   # Адреси та паролі Jenkins і Argo CD, ECR, EKS
├── terraform.tfvars.example     # Приклад значень
├── Jenkinsfile                  # Pipeline: Kaniko → ECR → тег у GitOps-репозиторії
│
├── modules/
│   ├── s3-backend/              # S3 і DynamoDB для стейту
│   ├── vpc/                     # VPC, підмережі, IGW, NAT
│   ├── ecr/                     # ECR-репозиторій
│   ├── eks/
│   │   ├── eks.tf               # Кластер, node group, metrics-server
│   │   ├── aws_ebs_csi_driver.tf # OIDC-провайдер, IAM-роль і add-on EBS CSI
│   │   ├── variables.tf
│   │   └── outputs.tf
│   ├── jenkins/
│   │   ├── jenkins.tf           # Helm release, IAM-роль агента, секрети, StorageClass
│   │   ├── values.yaml          # Плагіни, JCasC: credentials, змінні, job
│   │   ├── providers.tf
│   │   ├── variables.tf
│   │   └── outputs.tf
│   └── argo_cd/
│       ├── argo_cd.tf           # Helm release Argo CD + реліз із applications
│       ├── values.yaml
│       ├── providers.tf
│       ├── variables.tf
│       ├── outputs.tf
│       └── charts/              # Helm-чарт для Application і repository
│           ├── Chart.yaml
│           ├── values.yaml
│           └── templates/
│               ├── application.yaml
│               └── repository.yaml
│
└── charts/django-app/           # Чарт застосунку (копіюється в GitOps-репозиторій)
```

## 1. Підготовка

Потрібні: Terraform >= 1.5, AWS CLI v2 (`aws configure`), kubectl, Git.

> **Вартість.** EKS, три ноди `t3.medium`, NAT Gateway, три балансувальники й диск Jenkins оплачуються погодинно.
> Після перевірки [видаліть ресурси](#5-видалення-ресурсів).

### GitOps-репозиторій

1. Створіть на GitHub порожній публічний репозиторій `goit-devops-hw-gitops` (без README).
2. Скопіюйте в нього чарт. Команди виконуються з кореня `goit-devops-hw`:

   ```bash
   git clone https://github.com/sanyanut/goit-devops-hw-gitops.git ../goit-devops-hw-gitops
   mkdir -p ../goit-devops-hw-gitops/charts
   cp -r lesson-8-9/charts/django-app ../goit-devops-hw-gitops/charts/
   cd ../goit-devops-hw-gitops
   git checkout -B main
   git add . && git commit -m "Add django-app chart" && git push -u origin main
   ```

Для приватного репозиторію задайте `gitops_repo_private = true`: тоді Argo CD читатиме його з тим самим токеном.
Репозиторій із кодом має бути публічним, бо Jenkins клонує його без credentials.

### GitHub token

GitHub → Settings → Developer settings → Fine-grained tokens. Дайте доступ лише до репозиторію
`goit-devops-hw-gitops` з правом **Contents: Read and write**.

### Код у GitHub

Гілку `lesson-8-9` потрібно запушити до першої збірки: Jenkins бере з неї `Jenkinsfile` і `app/`.

## 2. Як застосувати Terraform

```bash
cd lesson-8-9
cp terraform.tfvars.example terraform.tfvars   # впишіть github_token; файл у .gitignore
```

**Перший запуск.** S3-бакет для стейту створює цей самий проєкт, тому спочатку стейт локальний:

1. Закоментуйте блок `terraform { backend "s3" { ... } }` у `backend.tf`.
2. Створіть інфраструктуру (~20–25 хвилин):

   ```bash
   terraform init
   terraform plan
   terraform apply
   ```

3. Розкоментуйте `backend.tf` і перенесіть стейт у S3:

   ```bash
   terraform init -migrate-state
   ```

Далі достатньо `terraform init` / `plan` / `apply`. Після створення кластера налаштуйте kubectl:

```bash
aws eks update-kubeconfig --region us-west-2 --name lesson-8-9-eks
kubectl get nodes
kubectl get pods -n jenkins
kubectl get pods -n argocd
```

### Якщо акаунт забороняє `iam:CreateRole`

За замовчуванням Terraform створює OIDC-провайдер та IAM-ролі для EBS CSI і Jenkins-агентів (IRSA),
тому статичні ключі AWS не потрібні. В акаунті курсу створювати ролі заборонено, тож у `terraform.tfvars` вкажіть:

```hcl
enable_irsa                   = false
eks_cluster_role_arn          = "arn:aws:iam::<ACCOUNT_ID>:role/<cluster-role>"
eks_node_role_arn             = "arn:aws:iam::<ACCOUNT_ID>:role/<node-role>"
```

- Terraform сам отримує тимчасовий пароль до ECR від імені вашого користувача і передає його лише контейнеру Kaniko.
  Пароль діє 12 годин. Якщо збірка падає з помилкою авторизації в ECR, виконайте `terraform apply` ще раз.
- EBS CSI driver у цьому режимі використовує роль нод. Якщо вона не має `AmazonEBSCSIDriverPolicy`,
  add-on не стане активним і `terraform apply` завершиться помилкою. Тоді додайте `jenkins_persistence_enabled = false`:
  add-on не встановлюється, а Jenkins працює без диска. Job і credentials відновлюються з JCasC, але історія збірок зникне після перезапуску пода.

## 3. Як перевірити Jenkins job

```bash
terraform output -raw jenkins_url
terraform output -raw jenkins_admin_password   # логін: admin
```

1. Увійдіть у Jenkins. Job **`django-app-ci-cd`** уже створено через JCasC, вручну нічого налаштовувати не потрібно.
2. Натисніть **Build Now** або зачекайте: Jenkins перевіряє гілку `lesson-8-9` кожні ~5 хвилин.
3. Поки йде збірка, у кластері видно под агента з контейнерами `kaniko`, `git` і `jnlp`:

   ```bash
   kubectl get pods -n jenkins -w
   ```

4. Успішна збірка проходить три етапи: `Prepare` → `Build and push image` → `Update Helm chart in Git`.

| Етап | Що відбувається |
|---|---|
| `Prepare` | Формується тег `<номер збірки>-<коміт>`, наприклад `3-a1b2c3d` |
| `Build and push image` | Kaniko збирає `app/Dockerfile` без Docker daemon і пушить образ з цим тегом та `latest` |
| `Update Helm chart in Git` | `image.repository` і `image.tag` у `values.yaml` оновлюються, коміт іде в `main` GitOps-репозиторію |

Результат:

```bash
# образ із новим тегом
aws ecr describe-images --repository-name lesson-8-9-django-app --region us-west-2 \
  --query 'sort_by(imageDetails,&imagePushedAt)[-1].imageTags'

# коміт "Update django-app image to ..."
git -C ../../goit-devops-hw-gitops pull
git -C ../../goit-devops-hw-gitops log --oneline -3
```

## 4. Як побачити результат в Argo CD

```bash
terraform output -raw argocd_url
terraform output -raw argocd_admin_password    # логін: admin
```

Сертифікат самопідписаний, тому браузер покаже попередження.

Відкрийте застосунок **`django-app`**. Після синхронізації він має статуси **Synced** і **Healthy**,
а в **History and rollback** видно коміт Jenkins. Те саме через kubectl:

```bash
kubectl get application django-app -n argocd
kubectl get deploy,pods,svc,hpa -n django-app

# тег має збігатися з тегом останньої збірки Jenkins
kubectl get deploy django-app -n django-app \
  -o jsonpath='{.spec.template.spec.containers[0].image}{"\n"}'

# адреса застосунку
kubectl get svc django-app -n django-app -o jsonpath='{.status.loadBalancer.ingress[0].hostname}{"\n"}'
```

> До першої успішної збірки `django-app` має статус `Progressing` або `Degraded`: у `values.yaml` ще стоїть
> `<ACCOUNT_ID>` замість справжньої адреси ECR. Jenkins замінить її сам.

### Перевірка всього ланцюжка

1. Змініть текст заголовка в `app/core/views.py`, закомітьте та запуште в `lesson-8-9`.
2. За ~5 хвилин Jenkins сам запустить збірку.
3. Ще за 1–2 хвилини після коміту в GitOps-репозиторій Argo CD оновить поди, і на сторінці з'явиться новий текст.

Синхронізація повна: `prune` видаляє з кластера те, що видалено з Git, а `selfHeal` скасовує ручні зміни.
Наприклад, видалений сервіс Argo CD створить знову:

```bash
kubectl delete svc django-app-postgres -n django-app
kubectl get svc -n django-app -w
```

## 5. Видалення ресурсів

Спочатку видаліть застосунок, поки працює Argo CD. Інакше його балансувальник залишиться у VPC і заблокує видалення підмереж:

```bash
kubectl delete application django-app -n argocd    # видаляє і всі ресурси застосунку
kubectl get svc -n django-app                      # має бути порожньо
terraform destroy
```

`terraform destroy` видаляє і бакет зі стейтом, тому перед ним перенесіть стейт локально:
закоментуйте `backend.tf` і виконайте `terraform init -migrate-state`.

## Безпека

- `github_token` і тимчасовий пароль ECR зберігаються в Terraform state. Бакет зашифрований і закритий від публічного доступу,
  а `terraform.tfvars` не потрапляє в Git.
- Jenkins доступний через HTTP. Обмежте доступ своєю IP-адресою: `ui_allowed_cidrs = ["<IP>/32"]`.
- `DJANGO_SECRET_KEY` і `POSTGRES_PASSWORD` у `values.yaml` — навчальні значення, видимі в Git.
  Для продакшну потрібен External Secrets або Sealed Secrets.
- PostgreSQL зберігає дані в `emptyDir`: після перезапуску пода БД вони зникають.

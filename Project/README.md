# Фінальний проєкт — DevOps-інфраструктура на AWS

Terraform створює в AWS (регіон `us-west-2`) кластер EKS, базу даних RDS і повний CI/CD для Django-застосунку.
Після `git push` Jenkins тестує код, збирає образ і публікує його в ECR, а Argo CD розгортає нову версію в кластері.
Prometheus збирає метрики, Grafana їх показує, а HPA змінює кількість подів залежно від навантаження.

> Звіт про фактичне розгортання в AWS — у [REPORT.md](REPORT.md).

## Архітектура

```mermaid
flowchart LR
    dev([Розробник]) -->|git push| src[(goit-devops-hw<br/>гілка final-project)]
    user([Користувач]) -->|HTTP| lb[Load Balancer]

    subgraph vpc[VPC 10.0.0.0/16]
        lb
        subgraph private[Приватні підмережі]
            subgraph eks[EKS]
                jenkins[Jenkins] --> agent[Агент:<br/>тести, Kaniko, Git]
                argo[Argo CD] -->|sync| app[Django<br/>2–6 подів, HPA]
                prom[Prometheus] -->|метрики| app
                grafana[Grafana] --> prom
            end
            rds[(RDS PostgreSQL)]
        end
    end

    src -->|pollSCM, ~5 хв| jenkins
    agent -->|образ| ecr[(ECR)]
    agent -->|новий тег| gitops[(goit-devops-hw-gitops<br/>гілка final-project)]
    gitops --> argo
    lb --> app
    app -->|5432| rds
```

| Компонент | Модуль | Що створює |
|---|---|---|
| Стейт | `s3-backend` | S3-бакет із версіюванням і шифруванням, таблиця DynamoDB для блокування |
| Мережа | `vpc` | VPC, по 3 публічні та приватні підмережі, Internet Gateway, NAT Gateway |
| Образи | `ecr` | Репозиторій зі скануванням образів |
| Kubernetes | `eks` | Кластер, 3 ноди `t3.medium`, metrics-server, EBS CSI driver |
| База даних | `rds` | PostgreSQL 17: звичайна RDS або Aurora (`db_use_aurora`) |
| CI | `jenkins` | Jenkins із готовим job `django-app-ci-cd` |
| CD | `argo_cd` | Argo CD і Application `django-app` з автосинхронізацією |
| Моніторинг | `monitoring` | Prometheus, Grafana, dashboard застосунку |

## Структура

```
Project/
├── main.tf                   # Провайдери, підключення модулів, секрет застосунку
├── backend.tf                # Бекенд для стейтів (S3 + DynamoDB)
├── variables.tf
├── outputs.tf
├── terraform.tfvars.example  # Приклад значень
├── REPORT.md                 # Звіт про розгортання
├── modules/
│   ├── s3-backend/
│   ├── vpc/
│   ├── ecr/
│   ├── eks/
│   ├── rds/
│   ├── jenkins/
│   ├── argo_cd/              # Разом із чартом charts/ для Application і repository
│   └── monitoring/           # Prometheus і Grafana, dashboards/django-app.json
├── charts/django-app/        # Чарт застосунку: Deployment, Service, ConfigMap, HPA, PodMonitor
└── Django/
    ├── app/                  # Код Django
    ├── Dockerfile
    ├── Jenkinsfile
    └── docker-compose.yaml   # Локальний запуск
```

## 1. Підготовка

Потрібні: Terraform >= 1.5, AWS CLI v2 (`aws configure`), kubectl, Git. Команди нижче — для Bash (наприклад, AWS CloudShell).

> **Вартість.** EKS, ноди, NAT Gateway, RDS і балансувальник оплачуються погодинно.
> Після перевірки [видаліть ресурси](#6-видалення-ресурсів).

**Код.** Гілка `final-project` має бути на GitHub: Jenkins бере з неї `Jenkinsfile` і код.

**GitOps-репозиторій.** Jenkins записує тег образу в окремий репозиторій, щоб його коміти не запускали нову збірку.
Один раз скопіюйте туди чарт (з кореня `goit-devops-hw`):

```bash
git clone https://github.com/sanyanut/goit-devops-hw-gitops.git ../goit-devops-hw-gitops
git -C ../goit-devops-hw-gitops switch -c final-project
rm -r ../goit-devops-hw-gitops/charts/django-app
cp -r Project/charts/django-app ../goit-devops-hw-gitops/charts/
git -C ../goit-devops-hw-gitops add .
git -C ../goit-devops-hw-gitops commit -m "Add final project chart"
git -C ../goit-devops-hw-gitops push -u origin final-project
```

**GitHub token.** Fine-grained token з доступом лише до `goit-devops-hw-gitops` і правом **Contents: Read and write**.

**Змінні.**

```bash
cd Project
cp terraform.tfvars.example terraform.tfvars   # впишіть github_token; файл у .gitignore
```

| Змінна | За замовчуванням | Опис |
|---|---|---|
| `github_token` | обов'язкова | Токен для GitOps-репозиторію |
| `eks_public_access_cidrs` | `["0.0.0.0/0"]` | Звідки доступний Kubernetes API. Краще вказати свою IP-адресу |
| `db_use_aurora`, `db_instance_class`, `db_multi_az` | `false`, `null`, `false` | Тип і розмір бази даних |
| `enable_irsa` | `true` | IAM-ролі для подів. `false` — якщо створювати ролі заборонено |
| `eks_cluster_role_arn`, `eks_node_role_arn` | `null` | Готові IAM-ролі, якщо створювати нові заборонено |
| `jenkins_persistence_enabled` | `true` | Диск EBS для Jenkins |

**Акаунт курсу** забороняє створювати IAM-ролі, тому додайте в `terraform.tfvars`:

```hcl
enable_irsa                 = false
eks_cluster_role_arn        = "arn:aws:iam::<ACCOUNT_ID>:role/<cluster-role>"
eks_node_role_arn           = "arn:aws:iam::<ACCOUNT_ID>:role/<node-role>"
jenkins_persistence_enabled = false
```

У цьому режимі пароль Jenkins до ECR діє 12 годин. Щоб оновити його, виконайте `terraform apply` ще раз.

## 2. Розгортання

S3-бакет для стейту створює цей самий проєкт, тому перший запуск відбувається з локальним стейтом:

1. Закоментуйте блок `terraform { ... }` у `backend.tf`.
2. Створіть інфраструктуру:

   ```bash
   terraform init
   terraform plan
   terraform apply
   ```

3. Розкоментуйте `backend.tf` і перенесіть стейт у S3:

   ```bash
   terraform init -migrate-state
   ```

Налаштуйте kubectl і перевірте стан ресурсів:

```bash
aws eks update-kubeconfig --region us-west-2 --name final-project-eks

kubectl get nodes
kubectl get all -n jenkins
kubectl get all -n argocd
kubectl get all -n monitoring
```

## 3. Доступ до сервісів

Jenkins, Argo CD і Grafana не мають публічних адрес. Кожну команду `port-forward` запускайте в окремому терміналі.
Логін усюди — `admin`.

| Сервіс | Команда | Адреса | Пароль |
|---|---|---|---|
| Jenkins | `kubectl port-forward svc/jenkins 8080:8080 -n jenkins` | http://localhost:8080 | `terraform output -raw jenkins_admin_password` |
| Argo CD | `kubectl port-forward svc/argocd-server 8081:443 -n argocd` | https://localhost:8081 | `terraform output -raw argocd_admin_password` |
| Grafana | `kubectl port-forward svc/grafana 3000:80 -n monitoring` | http://localhost:3000 | `terraform output -raw grafana_admin_password` |
| Prometheus | `kubectl port-forward svc/kube-prometheus-stack-prometheus 9090:9090 -n monitoring` | http://localhost:9090 | — |

Сертифікат Argo CD самопідписаний, тому браузер покаже попередження.

## 4. CI/CD

Job `django-app-ci-cd` створюється автоматично і перевіряє гілку кожні ~5 хвилин. Першу збірку можна запустити кнопкою **Build Now**.

| Етап | Що відбувається |
|---|---|
| `Prepare` | Формується тег `<номер збірки>-<коміт>` |
| `Test` | Запускаються тести Django. Якщо вони не пройшли, образ не збирається |
| `Build and push image` | Kaniko збирає образ і публікує його в ECR |
| `Update Helm chart in Git` | Новий тег записується в `values.yaml` GitOps-репозиторію |

Далі Argo CD за 1–2 хвилини оновлює застосунок:

```bash
kubectl get application django-app -n argocd      # Synced / Healthy
kubectl get deploy,pods,svc,hpa -n django-app
kubectl get svc django-app -n django-app -o jsonpath='{.status.loadBalancer.ingress[0].hostname}{"\n"}'
```

Сторінка за цією адресою показує версію PostgreSQL, тобто підтверджує зв'язок застосунку з RDS.
До першої збірки поди не стартують: у чарті ще немає справжньої адреси образу. Jenkins підставить її сам.

Щоб перевірити весь ланцюжок, змініть заголовок у `Django/app/core/views.py` і зробіть `git push`.

## 5. Моніторинг і автомасштабування

У Grafana відкрийте **Dashboards**:

- **Django app** — запити, помилки, час відповіді, CPU і пам'ять подів, робота HPA;
- **Kubernetes / Compute Resources / ...** — стандартні dashboards для кластера, нод і подів.

Метрики застосунку віддає окремий порт `8001`. Його немає в Service, тому ззовні вони недоступні.

HPA тримає від 2 до 6 подів і додає нові, коли середнє навантаження CPU перевищує 70% від запитаного. Перевірка:

```bash
# навантаження
kubectl create deployment load -n django-app --image=busybox:1.37 --replicas=3 -- \
  sh -c 'while true; do wget -q -O- http://django-app > /dev/null; done'

kubectl get hpa django-app -n django-app -w       # REPLICAS зростає

# прибрати навантаження: приблизно через 5 хвилин кількість подів зменшиться
kubectl delete deployment load -n django-app
```

Кількість нод автоматично не змінюється: для цього потрібен Cluster Autoscaler або Karpenter з окремою IAM-роллю.
Межі node group (1–4) задано в `main.tf`.

## Безпека

- **Мережа.** Ноди та RDS працюють у приватних підмережах. Публічні лише балансувальник застосунку та Kubernetes API, доступ до якого обмежує `eks_public_access_cidrs`.
- **Security Groups.** Порт БД відкритий тільки для security group кластера EKS.
- **IAM.** Jenkins-агент і EBS CSI driver мають окремі ролі (IRSA) з мінімальними правами, статичних ключів AWS немає.
- **Секрети.** Паролі БД і Grafana та ключ Django генерує Terraform. У Git їх немає, застосунок отримує свої через Kubernetes Secret.
  Вони зберігаються і в стейті, тому S3-бакет зашифрований і закритий від публічного доступу.
- **Контейнер.** Django працює без прав root.

Що варто додати для продакшну: HTTPS і домен для застосунку, `deletion_protection` та фінальний snapshot БД,
NAT Gateway у кожній зоні, постійне сховище для Prometheus.

## 6. Видалення ресурсів

1. Видаліть застосунок, поки працює Argo CD. Інакше його балансувальник заблокує видалення VPC:

   ```bash
   kubectl delete application django-app -n argocd
   kubectl get svc -n django-app                    # має бути порожньо
   ```

2. Видаліть об'єкт `Prometheus`, поки працює його оператор. Інакше `terraform destroy` може зависнути на релізі
   `kube-prometheus-stack`:

   ```bash
   kubectl delete prometheus --all -n monitoring
   ```

3. Поверніть стейт із S3 локально, бо бакет теж буде видалено: закоментуйте `backend.tf` і виконайте

   ```bash
   terraform init -migrate-state
   ```

4. Видаліть інфраструктуру:

   ```bash
   terraform destroy
   ```

Щоб розгорнути проєкт знову, почніть із [розділу 2](#2-розгортання): бакета і таблиці для стейту вже немає.

## Локальний запуск

```bash
cd Project/Django
docker compose up --build
```

Застосунок — http://localhost:8000, метрики — http://localhost:8001/metrics.

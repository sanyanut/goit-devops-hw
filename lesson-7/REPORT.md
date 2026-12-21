# Звіт про виконання — Lesson 7

Документ описує, що було розгорнуто і як перевірено роботу кожного компонента.
Нижче наведено фактичні виводи команд, отримані під час розгортання 21.12.2026 в AWS CloudShell
(регіон `us-west-2`). ID акаунта замінено на `<ACCOUNT_ID>`, секретні значення приховано.

Після перевірки ресурси видаляються (`helm uninstall` + `terraform destroy`), щоб не нараховувалась оплата.

---

## 1. Кластер Kubernetes створений через Terraform і працює

### Що зроблено

- Написано модуль [`modules/eks`](modules/eks): IAM-ролі, `aws_eks_cluster`, `aws_eks_node_group`, add-on `metrics-server`.
- Кластер `lesson-7-eks` (Kubernetes 1.35) створено в тій самій VPC, що й у попередньому ДЗ
  (модуль `vpc`, `10.0.0.0/16`, 3 публічні + 3 приватні підмережі).
- Managed node group `lesson-7-eks-nodes`: 2 × `t3.medium` у приватних підмережах.

### Робота з IAM в акаунті курсу

IAM-користувачу в навчальному акаунті заборонено `iam:CreateRole`, тому Terraform не міг створити ролі сам.
Модуль доповнено змінними `cluster_role_arn` / `node_role_arn`: без них ролі створюються Terraform,
з ними — використовуються існуючі. Для акаунта курсу підібрано підготовлені ролі:

```hcl
# terraform.tfvars (не комітиться)
eks_auto_mode        = false
eks_cluster_role_arn = "arn:aws:iam::<ACCOUNT_ID>:role/focc-eks-cluster-role-devops-lab"
eks_node_role_arn    = "arn:aws:iam::<ACCOUNT_ID>:role/focc-eks-node-role-devops-lab"
```

Також було перевірено варіант EKS Auto Mode (ролі `focc-eks-cluster-role` / `focc-eks-node-role`):
кластер створювався, але NodeClass не ставав Ready (`InstanceProfileCreationFailed`) через permission
boundary `Foundations-of-Cloud-Computing-lab-scope`. Підтримку Auto Mode залишено в модулі як опцію
(`auto_mode = true`), а фінальне розгортання виконано в класичному режимі з managed node group.

### Результат `terraform apply`

```
Apply complete! Resources: 3 added, 0 changed, 2 destroyed.

Outputs:
dynamodb_table_name  = "sanyanut-terraform-locks-lesson-7"
ecr_repository_url   = "<ACCOUNT_ID>.dkr.ecr.us-west-2.amazonaws.com/lesson-7-django-app"
eks_cluster_name     = "lesson-7-eks"
eks_node_group_name  = "lesson-7-eks-nodes"
kubeconfig_command   = "aws eks update-kubeconfig --region us-west-2 --name lesson-7-eks"
s3_bucket_name       = "sanyanut-tfstate-lesson-7-usw2"
vpc_id               = "vpc-0081ec130743b3c7a"
```

(Перший `apply` створив 29 ресурсів у режимі Auto Mode; цей `apply` перевів кластер у режим з node group.)

Після цього стейт перенесено в S3:

```
$ terraform init -migrate-state
Successfully configured the backend "s3"! Terraform will automatically
use this backend unless the backend configuration changes.
```

### Доступ через kubectl

```
$ aws eks update-kubeconfig --region us-west-2 --name lesson-7-eks
Updated context arn:aws:eks:us-west-2:<ACCOUNT_ID>:cluster/lesson-7-eks in /home/cloudshell-user/.kube/config

$ kubectl get nodes
NAME                                       STATUS   ROLES    AGE    VERSION
ip-10-0-4-70.us-west-2.compute.internal    Ready    <none>   2m6s   v1.35.11-eks-609cc31
ip-10-0-5-85.us-west-2.compute.internal    Ready    <none>   2m3s   v1.35.11-eks-609cc31

$ kubectl get pods -A
NAMESPACE     NAME                              READY   STATUS    RESTARTS   AGE
kube-system   aws-node-db7jr                    2/2     Running   0          2m12s
kube-system   aws-node-mpnvw                    2/2     Running   0          2m9s
kube-system   coredns-6bc5dc9574-lwk4q          1/1     Running   0          4m57s
kube-system   coredns-6bc5dc9574-qx7g6          1/1     Running   0          4m57s
kube-system   kube-proxy-5hg5g                  1/1     Running   0          2m12s
kube-system   kube-proxy-rhwks                  1/1     Running   0          2m9s
kube-system   metrics-server-5956d5d474-lksf5   1/1     Running   0          79s
kube-system   metrics-server-5956d5d474-rnsj5   1/1     Running   0          79s
```

Ноди мають IP з приватних підмереж `10.0.4.0/24` і `10.0.5.0/24`; усі системні поди та `metrics-server` працюють.

---

## 2. ECR створений і містить Docker-образ

- Модуль [`modules/ecr`](modules/ecr) створив репозиторій `lesson-7-django-app` (scan on push, AES256, lifecycle — 10 образів).
- Образ зібрано з `app/` (Django-застосунок з теми 4) і завантажено через AWS CLI:

```
$ aws ecr get-login-password --region us-west-2 | docker login --username AWS --password-stdin <ACCOUNT_ID>.dkr.ecr.us-west-2.amazonaws.com
$ docker build -t django-app ../app
$ docker tag django-app:latest "$REPO_URL:latest"
$ docker push "$REPO_URL:latest"
The push refers to repository [<ACCOUNT_ID>.dkr.ecr.us-west-2.amazonaws.com/lesson-7-django-app]
...
latest: digest: sha256:afea1e58ad5d6d40c344f1324dca6b03d2d4e9271bef3c2abae1aac454a0d4f5 size: 2199

$ aws ecr list-images --repository-name lesson-7-django-app --region us-west-2
{
    "imageIds": [
        {
            "imageDigest": "sha256:afea1e58ad5d6d40c344f1324dca6b03d2d4e9271bef3c2abae1aac454a0d4f5",
            "imageTag": "latest"
        }
    ]
}
```

---

## 3. Deployment, Service і HPA створені та працюють через Helm

```
$ helm upgrade --install django-app charts/django-app \
    --set image.repository="$REPO_URL" \
    --set secret.DJANGO_SECRET_KEY="$(openssl rand -hex 32)"
```

Стан одразу після встановлення (10 секунд):

```
$ kubectl get deploy,pods,svc,hpa,configmap
NAME                                  READY   UP-TO-DATE   AVAILABLE   AGE
deployment.apps/django-app-postgres   0/1     1            0           10s

NAME                                       READY   STATUS     RESTARTS   AGE
pod/django-app-58bc7c8c99-8lvms            0/1     Init:0/1   0          10s
pod/django-app-postgres-78db9cd495-btm5g   0/1     Running    0          10s

NAME                          TYPE           CLUSTER-IP      EXTERNAL-IP                                                                PORT(S)        AGE
service/django-app            LoadBalancer   172.20.151.18   a74f5da9134c743b2ba4dc768e120c66-730336091.us-west-2.elb.amazonaws.com    80:31859/TCP   10s
service/django-app-postgres   ClusterIP      172.20.173.234  <none>                                                                     5432/TCP       10s
service/kubernetes            ClusterIP      172.20.0.1      <none>                                                                     443/TCP        10m

NAME                                             REFERENCE               TARGETS              MINPODS   MAXPODS   REPLICAS   AGE
horizontalpodautoscaler.autoscaling/django-app   Deployment/django-app   cpu: <unknown>/70%   2         6         0          11s

NAME                          DATA   AGE
configmap/django-app-config   6      11s
configmap/kube-root-ca.crt    1      9m58s
```

- **Deployment** `django-app`: init-контейнер чекає PostgreSQL (`Init:0/1`), після чого стартує Django.
- **Service** `django-app` типу `LoadBalancer` отримав зовнішню адресу ELB.
- **HPA** `django-app`: `MINPODS 2`, `MAXPODS 6`, ціль `70%` CPU.

Через кілька хвилин, після появи метрик:

```
$ kubectl get hpa django-app -w
NAME         REFERENCE               TARGETS       MINPODS   MAXPODS   REPLICAS   AGE
django-app   Deployment/django-app   cpu: 7%/70%   2         6         2          5m45s
```

HPA отримує метрики CPU від `metrics-server` і тримає мінімальні 2 репліки; при навантаженні понад 70%
масштабує Deployment до 6 подів.

---

## 4. ConfigMap створено та використовується застосунком

ConfigMap `django-app-config` містить 6 змінних середовища з теми 4, Secret `django-app-secret` — 2 чутливі.
Обидва підключені до контейнера через `envFrom`. Змінні всередині запущеного контейнера:

```
$ kubectl exec deploy/django-app -c django -- env | grep -E 'DJANGO|POSTGRES'
DJANGO_ALLOWED_HOSTS=*                    # ConfigMap
DJANGO_SECRET_KEY=***                     # Secret
POSTGRES_PASSWORD=***                     # Secret
DJANGO_DEBUG=0                            # ConfigMap
POSTGRES_DB=django_db                     # ConfigMap
POSTGRES_HOST=django-app-postgres         # ConfigMap (ім'я Service БД з чарту)
POSTGRES_PORT=5432                        # ConfigMap
POSTGRES_USER=django                      # ConfigMap
```

Django читає ці змінні в `app/config/settings.py` (`os.environ.get(...)`) і за ними підключається до PostgreSQL.
Відповідність змінним з теми 4:

| Тема 4 (`docker-compose.yml`) | Lesson 7 |
|---|---|
| `DJANGO_DEBUG`, `DJANGO_ALLOWED_HOSTS` | ConfigMap |
| `POSTGRES_DB`, `POSTGRES_USER`, `POSTGRES_HOST`, `POSTGRES_PORT` | ConfigMap |
| `DJANGO_SECRET_KEY`, `POSTGRES_PASSWORD` | Secret |

---

## 5. Репозиторій

Код запушено в гілку [`lesson-7`](https://github.com/sanyanut/goit-devops-hw/tree/lesson-7),
інструкції з розгортання — у [README.md](README.md).

## Видалення ресурсів

```bash
helm uninstall django-app
terraform destroy
```

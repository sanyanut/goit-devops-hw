# Звіт про виконання — фінальний проєкт

Проєкт розгорнуто й перевірено 23.12.2026 в AWS CloudShell (регіон `us-west-2`).
ID акаунта замінено на `<ACCOUNT_ID>`. Після перевірки ресурси видалено, щоб не нараховувалась оплата.

Інструкції та архітектура — у [README.md](README.md).

## Підсумок

| Вимога | Результат |
|---|---|
| Інфраструктура через Terraform | 49 ресурсів створено одним `terraform apply` |
| Мережа та доступ | Ноди й RDS у приватних підмережах; Jenkins, Argo CD і Grafana без публічних адрес |
| CI: Jenkins | Збірка `1-aad0b97`: тести, образ в ECR, новий тег у Git — 1 хв 9 с |
| CD: Argo CD | `Synced` / `Healthy`, новий образ розгорнуто автоматично |
| База даних | Застосунок працює з RDS PostgreSQL 17.9 |
| Моніторинг | Prometheus і Grafana показують метрики застосунку та кластера |
| Автомасштабування | Під навантаженням HPA збільшив кількість подів з 2 до 6 |

## 1. Інфраструктура

```
Apply complete! Resources: 49 added, 0 changed, 0 destroyed.

Outputs:
db_endpoint            = "final-project.c1g2myu22g4l.us-west-2.rds.amazonaws.com"
db_engine              = "postgres 17.9"
dynamodb_table_name    = "sanyanut-terraform-locks-final-project"
ecr_repository_url     = "<ACCOUNT_ID>.dkr.ecr.us-west-2.amazonaws.com/final-project-django-app"
eks_cluster_name       = "final-project-eks"
s3_bucket_name         = "sanyanut-tfstate-final-project-usw2"
```

Виводи скорочено. Після створення бакета стейт перенесено в S3 (`terraform init -migrate-state`).

```
$ kubectl get nodes
NAME                                       STATUS   ROLES    AGE    VERSION
ip-10-0-4-27.us-west-2.compute.internal    Ready    <none>   8m9s   v1.35.12-eks-8332631
ip-10-0-5-150.us-west-2.compute.internal   Ready    <none>   8m9s   v1.35.12-eks-8332631
ip-10-0-6-213.us-west-2.compute.internal   Ready    <none>   8m8s   v1.35.12-eks-8332631
```

Поди з виводів `kubectl get all` для трьох namespace:

```
# jenkins
pod/jenkins-0                                                   2/2   Running   0   6m34s

# argocd
pod/argocd-application-controller-0                             1/1   Running   0   5m11s
pod/argocd-applicationset-controller-754f64fc8b-2wblq           1/1   Running   0   5m11s
pod/argocd-redis-7fd5467486-cbqr2                               1/1   Running   0   5m11s
pod/argocd-repo-server-57b6ff97d8-qt5qf                         1/1   Running   0   5m11s
pod/argocd-server-7b85847f75-2wccg                              1/1   Running   0   5m11s

# monitoring
pod/grafana-76664b6bf9-dl2xh                                    3/3   Running   0   6m26s
pod/kube-prometheus-stack-kube-state-metrics-7db66d9f65-l5nmf   1/1   Running   0   6m26s
pod/kube-prometheus-stack-operator-5f7877f79f-5twld             1/1   Running   0   6m26s
pod/kube-prometheus-stack-prometheus-node-exporter-cnq45        1/1   Running   0   6m26s
pod/kube-prometheus-stack-prometheus-node-exporter-w2849        1/1   Running   0   6m26s
pod/kube-prometheus-stack-prometheus-node-exporter-zvhgm        1/1   Running   0   6m26s
pod/prometheus-kube-prometheus-stack-prometheus-0               2/2   Running   0   6m15s
```

Усі сервіси в цих namespace мають тип `ClusterIP`. До них підключалися через `kubectl port-forward`.

## 2. CI: Jenkins

Job створено автоматично, перша збірка запустилася без ручних дій.

| Етап | Час |
|---|---|
| Checkout SCM | 4 с |
| Prepare | < 1 с |
| Test | 8 с |
| Build and push image | 19 с |
| Update Helm chart in Git | 2 с |

Повний час збірки разом із запуском агента — 1 хв 9 с.

Наприкінці Jenkins записав тег у GitOps-репозиторій: коміт
[`882870a`](https://github.com/sanyanut/goit-devops-hw-gitops/commit/882870a) «Update django-app image to 1-aad0b97».

## 3. CD: Argo CD

```
$ kubectl get application django-app -n argocd
NAME         SYNC STATUS   HEALTH STATUS
django-app   Synced        Healthy

$ kubectl get deploy django-app -n django-app -o jsonpath='{.spec.template.spec.containers[0].image}{"\n"}'
<ACCOUNT_ID>.dkr.ecr.us-west-2.amazonaws.com/final-project-django-app:1-aad0b97
```

Відповідь застосунку через публічний балансувальник підтверджує підключення до RDS:

```html
<h1>Final project: Django on AWS EKS</h1><p>Connected to PostgreSQL: PostgreSQL 17.9 on aarch64-unknown-linux-gnu, ...</p>
```

## 4. Моніторинг і автомасштабування

Навантаження створювали три поди `busybox`, які безперервно зверталися до застосунку.

```
$ kubectl get hpa -n django-app
# до навантаження
NAME         REFERENCE               TARGETS       MINPODS   MAXPODS   REPLICAS   AGE
django-app   Deployment/django-app   cpu: 2%/70%   2         6         2          5m28s

# через ~2,5 хвилини
django-app   Deployment/django-app   cpu: 196%/70%   2       6         6          9m24s
```

Dashboard **Django app** у Grafana під час навантаження показував:

- 89 запитів за секунду, 0% відповідей 5xx;
- час відповіді: близько 30 мс (p50) і 50 мс (p95);
- зростання на графіку HPA з 2 до 6 подів.

## 5. Видалення ресурсів

Спочатку видалено Application разом із балансувальником, потім стейт повернуто з S3 і запущено `terraform destroy`.

Перший запуск зупинився на релізі `kube-prometheus-stack` через тайм-аут 15 хвилин. Helm видалив Prometheus Operator
раніше, ніж той зняв фіналізатор `monitoring.coreos.com/status-cleanup` з об'єкта `Prometheus`, і об'єкт завис.
Фіналізатор знято вручну, після чого видалення завершилося:

```
$ kubectl patch prometheus kube-prometheus-stack-prometheus -n monitoring --type=merge -p '{"metadata":{"finalizers":null}}'
prometheus.monitoring.coreos.com/kube-prometheus-stack-prometheus patched

$ terraform destroy
Destroy complete! Resources: 12 destroyed.
```

12 — це ресурси, що залишилися після першого запуску. Щоб ситуація не повторювалася, в
[інструкцію з видалення](README.md#6-видалення-ресурсів) додано окремий крок.

## 6. Обмеження акаунта курсу

- **Немає прав створювати IAM-ролі.** Використано готові ролі, а IRSA вимкнено (`enable_irsa = false`).
  Для push в ECR Terraform отримує тимчасовий пароль, який діє 12 годин.
- **Роль нод не має прав на EBS**, тому Jenkins працював без постійного диска.

**Не перевірено в реальному AWS:** IAM-ролі через IRSA, EBS CSI driver і режим Aurora в складі цього проєкту.
Їхній код перевірено лише через `terraform test` з mock-провайдерами.

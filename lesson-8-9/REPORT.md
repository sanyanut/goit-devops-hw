# Звіт про виконання — Lesson 8-9

Документ описує, що було розгорнуто і як перевірено роботу CI/CD-конвеєра.
Нижче наведено фактичні результати розгортання 23.12.2026 в AWS CloudShell (регіон `us-west-2`).
ID акаунта замінено на `<ACCOUNT_ID>`. Після перевірки всі ресурси видалено, щоб не нараховувалась оплата.

Інструкції із запуску та схема CI/CD — у [README.md](README.md).

## Підсумок

| Вимога | Результат |
|---|---|
| Jenkins через Helm + Terraform | Встановлено модулем [`modules/jenkins`](modules/jenkins), job створюється автоматично |
| Pipeline: збірка, push в ECR, оновлення Git | Дві успішні збірки: `1-81de825` і `2-3d0069c` |
| Argo CD через Helm + Terraform | Встановлено модулем [`modules/argo_cd`](modules/argo_cd) |
| Application з автосинхронізацією | `Synced` / `Healthy`, новий тег застосовано без ручних дій |
| Увесь ланцюжок від `git push` | Нова версія сторінки в кластері через 4 хв 37 с |

---

## 1. Інфраструктура створена через Terraform

```
Apply complete! Resources: 36 added, 0 changed, 0 destroyed.

Outputs:
argocd_admin_password  = <sensitive>
argocd_url             = "https://a1c7def5434b846aaa62069e58f501a3-1909161052.us-west-2.elb.amazonaws.com"
dynamodb_table_name    = "sanyanut-terraform-locks-lesson-8-9"
ecr_repository_url     = "<ACCOUNT_ID>.dkr.ecr.us-west-2.amazonaws.com/lesson-8-9-django-app"
eks_cluster_name       = "lesson-8-9-eks"
eks_node_group_name    = "lesson-8-9-eks-nodes"
jenkins_admin_password = <sensitive>
jenkins_url            = "http://a44fe4594f4e1450185ddab6a22fbd4d-1832323471.us-west-2.elb.amazonaws.com"
s3_bucket_name         = "sanyanut-tfstate-lesson-8-9-usw2"
```

Після створення бакета стейт перенесено в S3 (`terraform init -migrate-state`).

```
$ kubectl get nodes
NAME                                       STATUS   ROLES    AGE     VERSION
ip-10-0-4-45.us-west-2.compute.internal    Ready    <none>   4m48s   v1.35.12-eks-8332631
ip-10-0-5-132.us-west-2.compute.internal   Ready    <none>   4m46s   v1.35.12-eks-8332631
ip-10-0-6-109.us-west-2.compute.internal   Ready    <none>   4m45s   v1.35.12-eks-8332631
```

---

## 2. Jenkins працює, збірки виконуються в Kubernetes-агенті

```
$ kubectl get pods -n jenkins
NAME                                 READY   STATUS        RESTARTS   AGE
django-app-ci-cd-1-rnrz8-6sxfh-2ghsq 3/3     Terminating   0          65s
jenkins-0                            2/2     Running       0          6m1s
```

- `jenkins-0` — сам Jenkins, встановлений Helm-чартом.
- `django-app-ci-cd-1-...` — тимчасовий под агента з трьома контейнерами: `kaniko`, `git` і `jnlp`.
  Після збірки Jenkins його видаляє, тому на виводі статус `Terminating`.

Job `django-app-ci-cd`, credentials і змінні створені через JCasC, без налаштувань у веб-інтерфейсі.

### Перша збірка (`1-81de825`)

| Етап | Час |
|---|---|
| Checkout SCM | 4 с |
| Prepare | < 1 с |
| Build and push image (Kaniko → ECR) | 19 с |
| Update Helm chart in Git | 2 с |

Повний час збірки разом із запуском агента — близько 53 с.

### Коміт Jenkins у GitOps-репозиторії

Коміт [`1edea78`](https://github.com/sanyanut/goit-devops-hw-gitops/commit/1edea78), автор `jenkins`:

```diff
 image:
-  repository: <ACCOUNT_ID>.dkr.ecr.us-west-2.amazonaws.com/lesson-8-9-django-app
-  tag: latest
+  repository: <реальний ID>.dkr.ecr.us-west-2.amazonaws.com/lesson-8-9-django-app
+  tag: "1-81de825"
```

---

## 3. Argo CD синхронізує Helm-чарт

```
$ kubectl get pods -n argocd
NAME                                                READY   STATUS    RESTARTS   AGE
argocd-application-controller-0                     1/1     Running   0          2m58s
argocd-applicationset-controller-754f64fc8b-msp69   1/1     Running   0          2m58s
argocd-redis-7fd5467486-s22qd                       1/1     Running   0          2m58s
argocd-repo-server-57b6ff97d8-nmq6x                 1/1     Running   0          2m58s
argocd-server-7b85847f75-ntr4l                      1/1     Running   0          2m58s
```

До першої збірки `django-app` мав статус `Synced` / `Progressing`: чарт застосовано, але образу в ECR ще не було.
Після коміту Jenkins:

```
$ kubectl get application django-app -n argocd
NAME         SYNC STATUS   HEALTH STATUS
django-app   Synced        Healthy

$ kubectl get deploy,pods,svc,hpa -n django-app
NAME                                  READY   UP-TO-DATE   AVAILABLE   AGE
deployment.apps/django-app            2/2     2            2           7m33s
deployment.apps/django-app-postgres   1/1     1            1           7m33s

NAME                                       READY   STATUS    RESTARTS   AGE
pod/django-app-9dc6bcf6d-7gt9w             1/1     Running   0          75s
pod/django-app-9dc6bcf6d-8sf7d             1/1     Running   0          93s
pod/django-app-postgres-78db9cd495-qpcvw   1/1     Running   0          7m33s

NAME                          TYPE           CLUSTER-IP       EXTERNAL-IP                                                                PORT(S)        AGE
service/django-app            LoadBalancer   172.20.229.212   a8d8e6518f3a64b499fd359a6dba22f2-1609009230.us-west-2.elb.amazonaws.com   80:32317/TCP   7m34s
service/django-app-postgres   ClusterIP      172.20.214.133   <none>                                                                     5432/TCP       7m34s

NAME                                             REFERENCE               TARGETS       MINPODS   MAXPODS   REPLICAS   AGE
horizontalpodautoscaler.autoscaling/django-app   Deployment/django-app   cpu: 7%/70%   2         6         2          7m34s

$ kubectl get deploy django-app -n django-app -o yaml | grep image:
        image: <ACCOUNT_ID>.dkr.ecr.us-west-2.amazonaws.com/lesson-8-9-django-app:1-81de825
        image: busybox:1.37
```

Поди Django молодші за сам Deployment: Argo CD замінив їх, коли в Git з'явився новий тег.
`busybox` — init-контейнер, який чекає на PostgreSQL.

---

## 4. Перевірка всього ланцюжка без ручних дій

У [`app/core/views.py`](../app/core/views.py) змінено заголовок сторінки й виконано лише `git push`
(коміт [`3d0069c`](https://github.com/sanyanut/goit-devops-hw/commit/3d0069c)). Кнопку **Build Now** не натискали.
Скрипт кожні ~15 с перевіряв GitOps-репозиторій і сторінку застосунку:

| Подія | Час після push |
|---|---|
| Jenkins помітив коміт, зібрав образ і записав тег `2-3d0069c` (коміт [`9b30644`](https://github.com/sanyanut/goit-devops-hw-gitops/commit/9b30644)) | 2 хв 42 с |
| Argo CD оновив застосунок, сторінка показує новий текст | 4 хв 37 с |

Відповідь застосунку після оновлення:

```html
<h1>Django CI/CD: Jenkins + Argo CD</h1><p>Connected to PostgreSQL: PostgreSQL 16.16 on x86_64-pc-linux-musl, ...</p>
```

---

## 5. Обмеження акаунта курсу

- **Немає прав створювати IAM-ролі та ключі доступу.** Використано готові ролі `focc-eks-cluster-role-devops-lab`
  і `focc-eks-node-role-devops-lab`, а IRSA вимкнено (`enable_irsa = false`). Для push в ECR Terraform отримує
  тимчасовий пароль, який діє 12 годин.
- **Роль нод не має прав на EBS.** Тому EBS CSI driver не встановлювався, а Jenkins працював без постійного диска
  (`jenkins_persistence_enabled = false`).

**Не перевірено в реальному кластері:** EBS CSI driver та IAM-ролі через IRSA. Код для них є в модулях `eks` і `jenkins`
та увімкнений за замовчуванням, але його протестовано лише через `terraform test` з mock-провайдерами.

---

## 6. Видалення ресурсів

Спочатку видалено Application разом із балансувальником застосунку, потім стейт повернуто з S3 і видалено інфраструктуру:

```
$ kubectl delete application django-app -n argocd
application.argoproj.io "django-app" deleted from argocd namespace

$ kubectl get svc -n django-app
No resources found in django-app namespace.

$ terraform destroy
Destroy complete! Resources: 36 destroyed.
```

Після цього перевірено, що від lesson-8-9 не лишилося EKS, EC2, VPC, NAT Gateway, Elastic IP, балансувальників,
ECR, S3 і DynamoDB.

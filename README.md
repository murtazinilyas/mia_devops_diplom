# Дипломный практикум в Yandex.Cloud Муртазин И.А. FOPS-42

## Цели:

1. Подготовить облачную инфраструктуру на базе облачного провайдера Яндекс.Облако.
2. Запустить и сконфигурировать Kubernetes кластер.
3. Установить и настроить систему мониторинга.
4. Настроить и автоматизировать сборку тестового приложения с использованием Docker-контейнеров.
5. Настроить CI для автоматической сборки и тестирования и CD для автоматического развёртывания приложения.

### Подготовка к выполнению задания

1. Дипломное задание состоит из нескольких этапов, которые нужно выполнить на провайдере Yandex Cloud.
2. Инфраструктура описывается кодом — всё делается с помощью Terraform.
3. Kubernetes-кластер поднимается самостоятельно (не Managed Kubernetes).
4. Перед началом работы настраиваю доступ к облачным ресурсам из Terraform, используя материалы прошлых лекций и домашних заданий.

---

## Этап 1. Создаю облачную инфраструктуру, устанавливаю и конфигурирую Kubernetes-кластер

Создал сервисные аккаунты с необходимыми правами для работы с Terraform и GitHub Actions:

![Сервисный аккаунт](screenshots/sa.png)

Написал terraform-манифест для создания S3-бакета, куда будет записываться terraform-state файл основной инфраструктуры.

<details>
<summary> infra/bucket/main.tf </summary>

```hcl
resource "yandex_storage_bucket" "mia-bucket" {
  anonymous_access_flags {
    read        = false
    list        = false
    config_read = false
  }
  bucket                  = "mia-devops-diplom"  
  default_storage_class   = "STANDARD"
  disabled_statickey_auth = false
  folder_id               = local.folder_id
  max_size                = 1073741824
  versioning {
    enabled = false
  }
}
```

</details>

Написал terraform-манифесты. Конфигурацию сервисного аккаунта и бакета вынес в отдельную папку [`infra/bucket`](infra/bucket), основную инфраструктуру держу в [`infra`](infra).

Бэкенд для хранения стейта настроил на S3-бакет:

<details>
<summary> providers.tf </summary>


```hcl
terraform {
  required_providers {
    yandex = {
      source = "yandex-cloud/yandex"
    }
  }
  required_version = ">1.12.0"

  backend "s3" {
    profile = "devops-diplom"
    region  = "ru-central1"

    bucket  = "mia-devops-diplom"
    key     = "mia_diplom/terraform.tfstate"
    encrypt = false

    use_lockfile = true

    skip_credentials_validation = true
    skip_region_validation      = true
    skip_requesting_account_id  = true
    skip_s3_checksum            = true

    endpoints = {
      s3 = "https://storage.yandexcloud.net"
    }
  }
}
```

</details>

[VPC](infra/network.tf) создаётся с тремя подсетями в разных зонах доступности, статическими публичными IP и группой безопасности.

<details>
<summary> network.tf </summary>

```hcl
module "vpc" {
  source          = "./vpc"
  env_name        = var.env_name
  subnets         = var.subnets
  ingress_ports   = var.ingress_ports
  sg_ingress_list = var.sg_ingress_list
  static_ip_zones = merge(
    { for i in range(var.master.count) : "${var.master_name}-${i}" =>
        element(var.subnets[*].zone, i + var.subnet_offset) },
    { for i in range(var.worker.count) : "${var.worker_name}-${i}" =>
        element(var.subnets[*].zone, i + var.subnet_offset + var.master.count) }
  )
}
```

</details>

ВМ [Master-ноды](infra/master.tf) и [worker-нод](infra/workers.tf) создаются в разных зонах доступности, каждой назначается статический IP-адрес.

<details>
<summary> master.tf </summary>

```hcl
module "master_node" {
  source             = "./vm"
  env_name           = var.env_name
  network_id         = module.vpc.network_id
  nat_ips            = local.master_ips
  subnet_zones       = module.vpc.zone
  subnet_ids         = module.vpc.subnet_id
  subnet_offset      = var.subnet_offset
  security_group_ids = module.vpc.security_group_ids
  instance_name      = var.master_name
  instance_count     = var.master.count
  instance_cores     = var.master.cores
  instance_core_fraction = var.master.core_fraction
  instance_memory    = var.master.ram
  image_id           = var.image_id
  public_ip          = true
  private_key        = var.private_key

  metadata = {
    user-data          = data.template_file.cloudinit.rendered
    serial-port-enable = 1
  }

}

data template_file "cloudinit" {
  template = file("./cloud-init.yml")

  vars = {
    username           = var.username
    ssh_public_key     = file(var.public_key)
  }
}
```

</details>

<details>
<summary> workers.tf </summary>

```hcl
module "worker_node" {
  source             = "./vm"
  env_name           = var.env_name
  network_id         = module.vpc.network_id
  nat_ips            = local.worker_ips
  subnet_zones       = module.vpc.zone
  subnet_ids         = module.vpc.subnet_id
  subnet_offset      = var.master.count
  security_group_ids = module.vpc.security_group_ids
  instance_name      = var.worker_name
  instance_count     = var.worker.count
  image_id           = var.image_id
  instance_memory    = var.worker.ram
  public_ip          = true
  private_key        = var.private_key

  metadata = {
    user-data          = data.template_file.cloudinit.rendered
    serial-port-enable = 1
  }

}
```

</details>

Kubernetes кластер поднимается через Kubespray. Terraform по шаблону генерирует ansible-inventory и запускает `cluster.yml`:

<details>
<summary> hosts.tftpl </summary>

```ini
[kube_control_plane]

%{~ for i, m in master ~}
${m["name"]}   ansible_host=${m["network_interface"][0]["nat_ip_address"]} ip=${m["network_interface"][0]["ip_address"]} etcd_member_name=etcd${i + 1}

%{~ endfor ~}

[etcd:children]
kube_control_plane

[kube_node]

%{~ for i in workers ~}
${i["name"]}   ansible_host=${i["network_interface"][0]["nat_ip_address"]} ip=${i["network_interface"][0]["ip_address"]}

%{~ endfor ~}
```

</details>

<details>
<summary> kubespray.tf </summary>

```hcl
resource "null_resource" "kubespray_install" {
  triggers = {
    inventory   = local_file.kubespray_hosts_cfg.content_base64sha256
    cluster_yml = filemd5("${var.kubespray_playbook_dir}/cluster.yml")
  }

  provisioner "local-exec" {
    command     = "ansible-playbook -i ${var.kubespray_dir}/hosts.cfg ${var.kubespray_playbook_dir}/cluster.yml"
    interpreter = ["bash", "-c"]
    working_dir = var.kubespray_playbook_dir
  }

  depends_on = [local_file.kubespray_hosts_cfg]
}
```

</details>

Установку сервисов в кластер автоматизировал ansible-плейбуками, которые запускаются из Terraform по цепочке (`null_resource` + `triggers`):

1. [`config/helm_install.yml`](config/helm_install.yml) — установка Helm на control-plane.
2. [`config/ingress_install.yml`](config/ingress_install.yml) — установка ingress-nginx.
3. [`config/monitoring_install.yml`](config/monitoring_install.yml) — установка kube-prometheus-stack (Prometheus, Grafana, Alertmanager, node-exporter, kube-state-metrics).
4. [`config/test_app_install.yml`](config/test_app_install.yml) — деплой тестового nginx.
5. [`config/deployer_sa_create.yml`](config/deployer_sa_create.yml) — создание сервисного аккаунта Kubernetes для работы с GitHub Actions.

<details>
<summary> helm_install.yml </summary>

```yaml
---
- name: Install Helm on control plane nodes
  hosts: kube_control_plane

  vars:
    helm_version: "3.18.1"
    helm_arch: "linux-amd64"
    helm_tmp_dir: /tmp/helm-install

  tasks:
    - name: Create temporary directory
      file:
        path: "{{ helm_tmp_dir }}"
        state: directory
        mode: "0755"

    - name: Download Helm archive
      get_url:
        url: "https://mirrors.huaweicloud.com/helm/v{{ helm_version }}/helm-v{{ helm_version }}-{{ helm_arch }}.tar.gz" # Выбрано это зеркало, т.к. основной репозиторий был недоступен
        dest: "{{ helm_tmp_dir }}/helm.tar.gz"
        mode: "0644"
        timeout: 120
      register: helm_download
      retries: 5
      delay: 15
      until: helm_download is succeeded

    - name: Unpack archive
      unarchive:
        src: "{{ helm_tmp_dir }}/helm.tar.gz"
        dest: "{{ helm_tmp_dir }}"
        remote_src: true

    - name: Install helm binary
      copy:
        src: "{{ helm_tmp_dir }}/{{ helm_arch }}/helm"
        dest: /usr/local/bin/helm
        mode: "0755"
        remote_src: true

    - name: Clean up temporary directory
      file:
        path: "{{ helm_tmp_dir }}"
        state: absent

    - name: Verify installation
      command: helm version --short
      changed_when: false
      register: helm_check

    - name: Show installed version
      debug:
        var: helm_check.stdout
```

</details>

<details>
<summary> ingress_install.yml </summary>

```yaml
---
- name: Install ingress-nginx on control plane
  hosts: kube_control_plane
  become: true

  vars:
    ingress_namespace: ingress-nginx
    ingress_release: ingress-nginx
    helm_repo_url: https://kubernetes.github.io/ingress-nginx
    chart_version: "4.15.1"
    kubeconfig: /etc/kubernetes/admin.conf
    ingress_http_port: 80
    ingress_https_port: 443

  tasks:
    - name: Check helm is installed
      command: /usr/local/bin/helm version --short
      changed_when: false
      register: helm_check

    - name: Add ingress-nginx helm repository
      command:
        cmd: >
          /usr/local/bin/helm repo add ingress-nginx {{ helm_repo_url }}
          --force-update --kubeconfig {{ kubeconfig }}
      changed_when: true

    - name: Update helm repositories
      command:
        cmd: /usr/local/bin/helm repo update --kubeconfig {{ kubeconfig }}
      changed_when: true

    - name: Install / upgrade ingress-nginx release
      command:
        cmd: >
          /usr/local/bin/helm upgrade --install {{ ingress_release }}
          ingress-nginx/ingress-nginx
          --namespace {{ ingress_namespace }}
          --create-namespace
          --kubeconfig {{ kubeconfig }}
          {{ '--version ' ~ chart_version if chart_version | length > 0 else '' }}
          --set controller.kind=DaemonSet
          --set controller.hostPort.enabled=true
          --set controller.hostPort.ports.http={{ ingress_http_port }}
          --set controller.hostPort.ports.https={{ ingress_https_port }}
          --set controller.service.type=ClusterIP
          --set controller.tolerations[0].key=node-role.kubernetes.io/control-plane
          --set controller.tolerations[0].operator=Exists
          --set controller.tolerations[0].effect=NoSchedule
          --set controller.tolerations[1].key=node-role.kubernetes.io/master
          --set controller.tolerations[1].operator=Exists
          --set controller.tolerations[1].effect=NoSchedule
          --set controller.admissionWebhooks.enabled=false
      register: helm_install
      changed_when: "'has upgraded' in helm_install.stdout or 'has installed' in helm_install.stdout"

    - name: Wait for ingress-nginx controller to be ready
      command:
        cmd: >
          kubectl --kubeconfig {{ kubeconfig }}
          -n {{ ingress_namespace }}
          rollout status ds/{{ ingress_release }}-controller --timeout=300s
      changed_when: false
      register: rollout
      until: rollout.rc == 0
      retries: 3
      delay: 15

    - name: Show controller daemonset and pods
      command:
        cmd: >
          kubectl --kubeconfig {{ kubeconfig }}
          -n {{ ingress_namespace }} get ds,pods -o wide
      changed_when: false
      register: ctrl_info

    - name: Print controller status
      debug:
        var: ctrl_info.stdout_lines
```

</details>

<details>
<summary> monitoring_install.yml </summary>

```yaml
- name: Install kube-prometheus-stack on control plane
  hosts: kube_control_plane
  become: true

  vars:
    monitoring_namespace: monitoring
    stack_release: prometheus
    chart_version: "93.5.0"
    kubeconfig: /etc/kubernetes/admin.conf
    app_domain: pc-master-bgm.ru
    app_scheme: https
    grafana_root_url: "{{ app_scheme }}://{{ app_domain }}/grafana/"

  tasks:
    - name: Install / upgrade kube-prometheus-stack release
      command:
        cmd: >
          /usr/local/bin/helm upgrade --install {{ stack_release }}
          prometheus-community/kube-prometheus-stack
          --namespace {{ monitoring_namespace }}
          --create-namespace
          --kubeconfig {{ kubeconfig }}
          --set grafana.adminPassword={{ grafana_admin_password | default('admin')}}
          --set-string grafana.env.GF_SERVER_ROOT_URL={{ grafana_root_url }}
          --set-string grafana.env.GF_SERVER_SERVE_FROM_SUBDOMAIN=false
```

</details>

<details>
<summary> test_app_install.yml </summary>

```yaml
---
- name: Deploy static nginx app to Kubernetes
  hosts: kube_control_plane
  become: true

  vars:
    app_namespace: mia-devops-diplom-test-app
    app_name: mia-nginx-static
    app_nodeport: 30880
    kubeconfig: /etc/kubernetes/admin.conf
    app_replicas: 2
    app_image: nginx:1.27-alpine

  tasks:
    - name: Create application namespace
      command:
        cmd: >
          kubectl --kubeconfig {{ kubeconfig }} create ns {{ app_namespace }}
      register: ns_create
      changed_when: "'created' in ns_create.stdout"
      failed_when: ns_create.rc != 0 and 'already exists' not in ns_create.stderr

    - name: Render index.html
      copy:
        dest: /tmp/nginx-index.html
        mode: "0644"
        content: |
          <!DOCTYPE html>
          <html>
          <head>
            <meta charset="utf-8">
            <title>{{ app_name }} on Kubernetes</title>
            <style>
              body { font-family: sans-serif; display: flex; justify-content: center;
                     align-items: center; height: 100vh; margin: 0; background: #1a1a2e; }
              h1 { color: #16f4b9; }
            </style>
          </head>
          <body><h1>Hello from Murtazin Ilyas!</h1></body>
          </html>

    - name: Create ConfigMap with static page
      shell:
        cmd: >
          kubectl --kubeconfig {{ kubeconfig }}
          -n {{ app_namespace }} create configmap {{ app_name }}-page
          --from-file=index.html=/tmp/nginx-index.html
          --dry-run=client -o yaml | kubectl apply -f -
      register: cm_create
      changed_when: "'configured' in cm_create.stdout or cm_create.stdout is search('created')"

    - name: Render manifests
      copy:
        dest: /tmp/{{ app_name }}.yaml
        mode: "0644"
        content: |
          ---
          apiVersion: apps/v1
          kind: Deployment
          metadata:
            name: {{ app_name }}
            namespace: {{ app_namespace }}
            labels:
              app: {{ app_name }}
          spec:
            replicas: {{ app_replicas }}
            selector:
              matchLabels:
                app: {{ app_name }}
            template:
              metadata:
                labels:
                  app: {{ app_name }}
              spec:
                containers:
                  - name: nginx
                    image: {{ app_image }}
                    ports:
                      - containerPort: 80
                        name: http
                    resources:
                      requests:
                        cpu: 50m
                        memory: 64Mi
                      limits:
                        cpu: 200m
                        memory: 128Mi
                    volumeMounts:
                      - name: page
                        mountPath: /usr/share/nginx/html
                  - name: nginx-exporter
                    image: nginx/nginx-prometheus-exporter:1.4.1
                    args:
                      - --nginx.scrape-uri=http://localhost/stub_status
                    ports:
                      - containerPort: 9113
                        name: http-metrics
                    resources:
                      requests:
                        cpu: 20m
                        memory: 32Mi
                      limits:
                        cpu: 100m
                        memory: 64Mi
                volumes:
                  - name: page
                    configMap:
                      name: {{ app_name }}-page
          ---
          apiVersion: v1
          kind: Service
          metadata:
            name: {{ app_name }}
            namespace: {{ app_namespace }}
            labels:
              app: {{ app_name }}
          spec:
            type: NodePort
            selector:
              app: {{ app_name }}
            ports:
              - name: http
                port: 80
                targetPort: http
                nodePort: {{ app_nodeport }}

    - name: Apply manifests
      command:
        cmd: kubectl --kubeconfig {{ kubeconfig }} apply -f /tmp/{{ app_name }}.yaml
      register: apply_res
      changed_when: "'created' in apply_res.stdout or 'configured' in apply_res.stdout"

    - name: Wait for deployment to be available
      command:
        cmd: >
          kubectl --kubeconfig {{ kubeconfig }}
          -n {{ app_namespace }} wait --for=condition=Available
          deployment/{{ app_name }} --timeout=300s
      register: deploy_wait
      changed_when: false
      retries: 3
      delay: 10
      until: deploy_wait.rc == 0

    - name: Get nodes for access
      command:
        cmd: kubectl --kubeconfig {{ kubeconfig }} get nodes -o wide
      register: nodes_info
      changed_when: false

    - name: Deployment summary
      debug:
        msg: >-
          App deployed: http://<public_ip_of_any_node>:{{ app_nodeport }}
          (nodes: {{ nodes_info.stdout_lines | join(' | ') }})

```

</details>

Выполнил `terraform apply`, инфраструктура создалась и настроилась без ручных действий:

![terraform apply](screenshots/terraform_apply_complete.png)

Стейт основной конфигурации хранится удалённо в бакете:

![tfstate](screenshots/tfstate.png)

Получил кластер из одной control-plane ноды и двух worker-нод. Доступ к API-серверу — по публичному адресу мастер-ноды. Кластер развёрнут и настроен:

![Кластер развернут и настроен](screenshots/k8s_deployed_and_configured.png)

---

## Этап 2. Создание основного приложения

Основной приложение, для сборки в docker-контейнер — сайт «ПК-Мастер» (навайбкодил себе ранее, решил развернуть его имперсонализированную версию без бэкенда в дипломной работе), лежит в каталоге [`site`](site). Написал Dockerfile на базе nginx:

<details>
<summary> Dockerfile </summary>

```Dockerfile
FROM nginx:stable-alpine3.24-perl

WORKDIR /app
COPY . /usr/share/nginx/html/
```

</details>

## Этап 3. Подготовка CI/CD

CI/CD сделал на GitHub Actions — пайплайн [`.github/workflows/build.yml`](.github/workflows/build.yml). На пуш в `main` собирается образ с тегом по короткому SHA, а на пуш тега `v*.*.*` — дополнительно деплой в кластер:

<details>
<summary> build.yml </summary>

```yaml
name: Build and Deploy

on:
  push:
    branches:
      - 'main'
    tags:
      - 'v*.*.*'

env:
  REGISTRY: cr.yandex
  REGISTRY_ID: ${{ secrets.YC_REGISTRY_ID }}
  IMAGE_NAME: mia-devops-diplom-test-site
  APP_NAME: mia-devops-diplom-test-site
  K8S_NAMESPACE: default
  APP_DIR: site
  MANIFEST_PATH: k8s/deployment.yaml

jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - name: Checkout
        uses: actions/checkout@v4
      - name: Login to Yandex Container Registry
        env:
          YC_KEY: ${{ secrets.YC_SA_JSON_CREDENTIALS }}
        run: printf '%s' "$YC_KEY" | docker login cr.yandex --username json_key --password-stdin
      - name: Build and push image
        uses: docker/build-push-action@v6
        with:
          context: ${{ env.APP_DIR }}
          file: ${{ env.APP_DIR }}/Dockerfile
          push: true

  deploy:
    if: startsWith(github.ref, 'refs/tags/')
    needs: build
    runs-on: ubuntu-latest
    steps:
      - name: Configure kubeconfig
        run: |
          mkdir -p ~/.kube
          echo "${{ secrets.KUBE_CONFIG_B64 }}" | base64 -d > ~/.kube/config
      - name: Deploy to Kubernetes
        run: |
          VERSION=${GITHUB_REF#refs/tags/}
          IMAGE="${REGISTRY}/${REGISTRY_ID}/${IMAGE_NAME}"
          sed -e "s|IMAGE_PLACEHOLDER|${IMAGE}:${VERSION}|g" \
              -e "s|APP_VERSION|${VERSION}|g" \
              "${MANIFEST_PATH}" > /tmp/deployment.yaml
          kubectl apply -f /tmp/deployment.yaml
          kubectl rollout status deployment/${APP_NAME} -n ${K8S_NAMESPACE} --timeout=120s
```

</details>

Деплой производится с помощью манифеста [deployment.yaml](k8s/deployment.yaml). Разворачивается две реплики приложения, настраивается NodePort-сервис и Ingress на доступ к приложению извне по домену [pc-master-bgm.ru](http://pc-master-bgm.ru) (был куплен мной ранее, в данный момент не использую, у хостинг-провайдера обновил DNS A-запись после получения статического IP master-нодой)

<details>
<summary> deployment.yaml </summary>

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: mia-devops-diplom-test-site
  labels:
    app: mia-devops-diplom-test-site
    version: "APP_VERSION"
spec:
  replicas: 2
  selector:
    matchLabels:
      app: mia-devops-diplom-test-site
  template:
    metadata:
      labels:
        app: mia-devops-diplom-test-site
    spec:
      imagePullSecrets:
        - name: ycr-cred
      containers:
        - name: site
          image: IMAGE_PLACEHOLDER
          ports:
            - containerPort: 80
---
apiVersion: v1
kind: Service
metadata:
  name: mia-devops-diplom-test-site
  labels:
    app: mia-devops-diplom-test-site
spec:
  type: NodePort
  selector:
    app: mia-devops-diplom-test-site
  ports:
    - port: 80
      targetPort: 80
      nodePort: 31000
---
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: mia-devops-diplom-site
  namespace: default
  annotations:
    nginx.ingress.kubernetes.io/ssl-redirect: "false"
spec:
  ingressClassName: nginx
  rules:
    - host: pc-master-bgm.ru
      http:
        paths:
          - path: /
            pathType: Prefix
            backend:
              service:
                name: mia-devops-diplom-test-site
                port:
                  number: 80
---
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: grafana
  namespace: monitoring
  annotations:
    nginx.ingress.kubernetes.io/ssl-redirect: "false"
    nginx.ingress.kubernetes.io/use-regex: "true"
    nginx.ingress.kubernetes.io/rewrite-target: /$2
spec:
  ingressClassName: nginx
  rules:
    - host: pc-master-bgm.ru
      http:
        paths:
          - path: /grafana(/|$)(.*)
            pathType: ImplementationSpecific
            backend:
              service:
                name: prometheus-grafana
                port:
                  number: 80
---
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: mia-nginx-static
  namespace: mia-devops-diplom-test-app
  annotations:
    nginx.ingress.kubernetes.io/ssl-redirect: "false"
    nginx.ingress.kubernetes.io/use-regex: "true"
    nginx.ingress.kubernetes.io/rewrite-target: /$2
spec:
  ingressClassName: nginx
  rules:
    - host: pc-master-bgm.ru
      http:
        paths:
          - path: /test(/|$)(.*)
            pathType: ImplementationSpecific
            backend:
              service:
                name: mia-nginx-static
                port:
                  number: 80
```

</details>

Для деплоя создал отдельный ServiceAccount `github-deployer` с минимальными RBAC-правами ([`config/deployer_sa_create.yml`](config/deployer_sa_create.yml)) — он же формирует внешний kubeconfig. 
Секреты для работы GHA создал заранее и загрузил скриптом [`add_github_action_secrets.sh`](add_github_action_secrets.sh):

<details>
<summary> add_github_action_secrets.sh </summary>

```bash
#!/usr/bin/bash

# Заливаем секреты для деплоя в GitHub (Actions их подхватит по именам):
#   KUBE_CONFIG_B64         — kubeconfig деплойер-SA в base64
#   YC_REGISTRY_ID          — ID реестра YCR
#   YC_SA_JSON_CREDENTIALS  — авторизованный ключ SA (JSON) для пуша в YCR

set -e

KUBECONFIG_B64=".secrets/github-deployer-kubeconfig.b64"
REGISTRY_ID_FILE=".secrets/repo_id"
SA_KEY_FILE=".secrets/key.json"

err() { echo "Ошибка: $*" >&2; exit 1; }

# Проверяем исходники
[[ -s "$KUBECONFIG_B64" ]] || err "нет файла $KUBECONFIG_B64 (прогони плейбук deployer_sa_create?)"
[[ -s "$REGISTRY_ID_FILE" ]] || err "нет файла $REGISTRY_ID_FILE (yc container registry list | grep -o ...)"
[[ -s "$SA_KEY_FILE" ]] || err "нет файла $SA_KEY_FILE (yc iam key create --output ...)"

echo "==> KUBE_CONFIG_B64"
KUBE_B64="$(base64 -d "$KUBECONFIG_B64" | base64 -w0)"
gh secret set KUBE_CONFIG_B64 --body "$KUBE_B64"

echo "==> YC_REGISTRY_ID"
REGISTRY_ID="$(tr -d '[:space:]' < "$REGISTRY_ID_FILE")"
gh secret set YC_REGISTRY_ID --body "$REGISTRY_ID"

echo "==> YC_SA_JSON_CREDENTIALS"
gh secret set YC_SA_JSON_CREDENTIALS < "$SA_KEY_FILE"

echo
echo "Готово. Сейчас в репозитории:"
gh secret list
```

</details>

Секреты на месте:

![Секреты GitHub Actions](screenshots/gha_secrets.png)

Пайплайны:

![Workflow-и](screenshots/gha_workflows.png)

Сборка и деплой отработали:

![Сборка и деплой завершены](screenshots/build_and_deploy_complete.png)

Основное приложение задеплоено в кластер и работает:

![Основное приложение задеплоено](screenshots/ci-cd_works.png)

Образ в Yandex Container Registry после отработки CI/CD-пайплайна:

![Образ в YCR](screenshots/ycr.png)

Состояние кластера после CI/CD:

![Состояние кластера после CI/CD](screenshots/k8s_state_after_ci-cd.png)

Проверил работу тестового статичного сайта, ingress настроен на его выдачу по подпути `/test`:

![Проверка приложения](screenshots/test_nginx.png)

Grafana сконфигурирована на работу по подпути `/grafana` (`root_url` + `serve_from_subdomain=false`):

![Grafana](screenshots/grafana.png)


---

## Результат

Инфраструктура создана и настроена корректно, приложение собирается и деплоится автоматически. Что получилось:

* инфраструктура в Yandex Cloud создаётся Terraform-ом, стейт хранится в S3-бакете;
* Kubernetes-кластер (1 control-plane + 2 worker) развёрнут Kubespray;
* установка Helm, ingress-nginx и стека мониторинга автоматизирована Ansible;
* образ приложения хранится в Yandex Container Registry;
* CI/CD на GitHub Actions: сборка по коммиту, деплой по тегу;
* мониторинг Prometheus + Grafana + Alertmanager;
* приложение и сервисы опубликованы через ingress-nginx по домену `pc-master-bgm.ru`.

Доступы:

* Тестовый сайт: <http://pc-master-bgm.ru/>
* Grafana: <http://pc-master-bgm.ru/grafana/>
* Тестовый nginx: <http://pc-master-bgm.ru/test>
* CI/CD: <https://github.com/mia-devops-diplom/actions>

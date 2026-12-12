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
# Убираем возможные переводы строк из base64 — секрет должен быть одной строкой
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

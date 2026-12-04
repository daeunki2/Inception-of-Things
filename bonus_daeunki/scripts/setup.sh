#!/usr/bin/env bash
set -euo pipefail

CLUSTER_NAME="iot-bonus"
CONTEXT="k3d-${CLUSTER_NAME}"
ARGOCD_VERSION="v2.14.11"

# [자동 비밀번호] GitHub 저장소 내용을 로컬 GitLab의 이 프로젝트로 자동으로 옮깁니다.
#   이전: 웹 UI에서 chanypar/iot 프로젝트를 직접 만들고 공개로 설정
#   변경: root 계정으로 push → GitLab이 비공개 프로젝트를 자동 생성
GITHUB_REPO="https://github.com/BEAN4222/iotp3.git"
GITLAB_PROJECT="root/iot"
# VM 안에서 GitLab에 접속하는 주소 (VM:8080 → Node:30080 → GitLab:80)
GITLAB_LOCAL_URL="127.0.0.1:8080"
# 클러스터 안에서 GitLab에 접속하는 주소 (Argo CD가 사용)
GITLAB_CLUSTER_URL="gitlab.gitlab.svc.cluster.local"

# 스크립트 위치를 기준으로 설정 파일 경로를 계산합니다.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONF_DIR="$(cd "${SCRIPT_DIR}/../confs" && pwd)"

# VM에 설치된 kubectl 실행 파일을 선택합니다.
if command -v kubectl-p3 >/dev/null 2>&1; then
    KUBECTL="kubectl-p3"
elif command -v kubectl >/dev/null 2>&1; then
    KUBECTL="kubectl"
else
    echo "[ERROR] kubectl이 설치되어 있지 않습니다."
    exit 1
fi

# Bonus 클러스터에 Kubernetes 명령을 실행합니다.
kube() {
    sudo "$KUBECTL" --context "$CONTEXT" "$@"
}

# 필요한 명령어가 설치되어 있는지 확인합니다.
# [자동 비밀번호] git, openssl 추가
for command in docker k3d git openssl; do
    if ! command -v "$command" >/dev/null 2>&1; then
        echo "[ERROR] ${command}이 설치되어 있지 않습니다."
        exit 1
    fi
done

# Docker 데몬에 접근할 수 있는지 확인합니다.
if ! sudo docker info >/dev/null 2>&1; then
    echo "[ERROR] Docker daemon에 접근할 수 없습니다."
    exit 1
fi

# 필요한 설정 파일이 존재하는지 확인합니다.
# [자동 비밀번호] gitlab-repo.yaml 추가
for file in \
    gitlab-storage.yaml \
    gitlab-deployment.yaml \
    gitlab-service.yaml \
    argocd-service.yaml \
    gitlab-repo.yaml \
    application.yaml
do
    if [[ ! -f "${CONF_DIR}/${file}" ]]; then
        echo "[ERROR] 설정 파일이 없습니다: ${CONF_DIR}/${file}"
        exit 1
    fi
done

# [참고] P3 클러스터(iot-p3)가 켜져 있으면 아래 클러스터 생성이 실패할 수 있습니다.
# sudo k3d cluster stop iot-p3 2>/dev/null || true

# Bonus 전용 Kubernetes 클러스터를 준비합니다.
echo "[INFO] Bonus 클러스터 준비 중..."

if ! sudo k3d cluster list -o json | grep -Eq "\"name\"[[:space:]]*:[[:space:]]*\"${CLUSTER_NAME}\""; then
    echo "[INFO] 새로운 Bonus 클러스터를 생성합니다."

    sudo k3d cluster create "$CLUSTER_NAME" \
        --servers 1 \
        --agents 0 \
        --port "8080:30080@server:0" \
        --port "8081:30081@server:0" \
        --port "8888:8888@loadbalancer" \
        --wait
else
    echo "[INFO] 기존 클러스터를 시작합니다."
    sudo k3d cluster start "$CLUSTER_NAME"
fi

# 올바른 Kubernetes 클러스터에 연결되었는지 확인합니다.
echo "[INFO] Kubernetes 클러스터 확인 중..."
kube get nodes

# GitLab, Argo CD, Playground 네임스페이스를 준비합니다.
echo "[INFO] 네임스페이스 준비 중..."

for namespace in gitlab argocd dev; do
    kube create namespace "$namespace" \
        --dry-run=client -o yaml \
        | kube apply -f -
done

# [자동 비밀번호] GitLab root 비밀번호를 무작위로 만들어 Secret에 보관합니다.
#   이미 Secret이 있으면 그대로 사용 → 재실행해도 비밀번호가 바뀌지 않음
#   (GitLab은 첫 DB 초기화 때만 이 값을 읽으므로, PVC와 비밀번호가 항상 짝을 이룸)
echo "[INFO] GitLab root 비밀번호 준비 중..."

if ! kube get secret gitlab-root-password -n gitlab >/dev/null 2>&1; then
    kube create secret generic gitlab-root-password \
        -n gitlab \
        --from-literal=password="$(openssl rand -hex 16)"
fi

GITLAB_PASSWORD="$(kube get secret gitlab-root-password \
    -n gitlab \
    -o jsonpath='{.data.password}' | base64 -d)"

# GitLab 데이터를 저장할 PVC를 생성합니다.
echo "[INFO] GitLab 스토리지 준비 중..."
kube apply -n gitlab -f "${CONF_DIR}/gitlab-storage.yaml"

# GitLab Deployment와 외부 접속 Service를 적용합니다.
echo "[INFO] GitLab 배포 중..."
kube apply -n gitlab -f "${CONF_DIR}/gitlab-deployment.yaml"
kube apply -n gitlab -f "${CONF_DIR}/gitlab-service.yaml"

# GitLab Pod가 Ready 상태가 될 때까지 기다립니다.
# rollout status는 Deployment 기본 진행 기한(10분)을 넘기면 실패하므로 condition으로 기다립니다.
echo "[INFO] GitLab 준비 대기 중... (첫 부팅은 10~30분 걸릴 수 있음)"
kube wait --for=condition=available deployment/gitlab -n gitlab --timeout=2400s

echo "[INFO] GitLab 배포 완료"

# 공식 Argo CD 설치 매니페스트를 적용합니다.
echo "[INFO] Argo CD 설치 중..."

kube apply -n argocd \
    -f "https://raw.githubusercontent.com/argoproj/argo-cd/${ARGOCD_VERSION}/manifests/install.yaml"

# Argo CD 서버가 정상 실행될 때까지 기다립니다.
echo "[INFO] Argo CD 서버 준비 대기 중..."
kube rollout status deployment/argocd-server \
    -n argocd \
    --timeout=300s

# Git 저장소를 읽는 Repository Server를 확인합니다.
echo "[INFO] Argo CD Repository Server 준비 대기 중..."
kube rollout status deployment/argocd-repo-server \
    -n argocd \
    --timeout=300s

# Git과 Kubernetes 상태를 비교하는 컨트롤러를 확인합니다.
echo "[INFO] Argo CD Application Controller 준비 대기 중..."
kube rollout status statefulset/argocd-application-controller \
    -n argocd \
    --timeout=300s

# 브라우저에서 Argo CD에 접속할 수 있도록 Service를 설정합니다.
echo "[INFO] Argo CD 외부 접속 Service 설정 중..."
kube apply -n argocd -f "${CONF_DIR}/argocd-service.yaml"

# [자동 비밀번호] GitHub 저장소를 GitLab으로 복사합니다.
#   없는 프로젝트에 push하면 GitLab이 비공개 프로젝트를 자동 생성합니다.
#   이미 내용이 있으면 건너뜀 → 재실행해도 GitLab에서 수정한 내용을 덮어쓰지 않음
echo "[INFO] GitLab 저장소 준비 중..."

export GIT_TERMINAL_PROMPT=0   # 인증 실패 시 입력 대기로 멈추지 않게
GITLAB_PUSH_URL="http://root:${GITLAB_PASSWORD}@${GITLAB_LOCAL_URL}/${GITLAB_PROJECT}.git"

if [[ -z "$(git ls-remote "$GITLAB_PUSH_URL" HEAD 2>/dev/null || true)" ]]; then
    WORK_DIR="$(mktemp -d)"
    trap 'rm -rf "$WORK_DIR"' EXIT
    git clone --quiet --bare --single-branch "$GITHUB_REPO" "$WORK_DIR/repo.git"

    # 웹이 떠도 내부 서비스 준비가 덜 됐을 수 있어서 최대 5분 재시도
    pushed=false
    for _ in $(seq 1 30); do
        if git -C "$WORK_DIR/repo.git" push --quiet "$GITLAB_PUSH_URL" --all; then
            pushed=true
            break
        fi
        sleep 10
    done

    if [[ "$pushed" != true ]]; then
        echo "[ERROR] GitLab으로 push 실패: ${GITLAB_PROJECT}"
        exit 1
    fi

    echo "[INFO] GitHub → GitLab 복사 완료"
else
    echo "[INFO] GitLab 저장소가 이미 있어서 복사를 건너뜁니다."
fi

# GitLab 저장소가 클러스터 안에서 실제로 접근 가능한지 확인합니다.
echo "[INFO] GitLab 저장소 확인 중..."

# [자동 비밀번호] 비공개 프로젝트이므로 root 계정 정보로 접근합니다.
GITLAB_REPO_URL="http://root:${GITLAB_PASSWORD}@${GITLAB_CLUSTER_URL}/${GITLAB_PROJECT}.git"

# 이전 실행에서 남아 있을 수 있는 확인용 Pod를 정리합니다.
kube delete pod gitlab-repo-check \
    -n gitlab \
    --ignore-not-found \
    --wait=true

# 임시 Pod를 생성하여 GitLab 저장소에 접근합니다.
# git ls-remote는 저장소의 원격 Git 참조를 조회합니다.
if ! kube run gitlab-repo-check \
    -n gitlab \
    --image=alpine/git:latest \
    --restart=Never \
    --rm \
    -i \
    --command -- \
    git ls-remote "$GITLAB_REPO_URL" HEAD; then

    echo "[ERROR] 클러스터 안에서 GitLab 저장소에 접근할 수 없습니다."
    exit 1
fi

echo "[INFO] GitLab 저장소 확인 완료"

# [자동 비밀번호] Argo CD에 GitLab 접속 정보(root 계정)를 등록합니다.
echo "[INFO] Argo CD 저장소 인증 정보 등록 중..."
sed "s/__GITLAB_PASSWORD__/${GITLAB_PASSWORD}/g" "${CONF_DIR}/gitlab-repo.yaml" \
    | kube apply -f -

# 저장소 확인이 성공한 경우에만 Argo CD Application을 등록합니다.
echo "[INFO] Argo CD Application 등록 중..."
kube apply -n argocd -f "${CONF_DIR}/application.yaml"

# [자동 비밀번호] Argo CD admin 초기 비밀번호를 Secret에서 읽습니다.
until kube get secret argocd-initial-admin-secret -n argocd >/dev/null 2>&1; do
    sleep 2
done

ARGOCD_PASSWORD="$(kube get secret argocd-initial-admin-secret \
    -n argocd \
    -o jsonpath='{.data.password}' | base64 -d)"

# 설치된 Kubernetes 리소스의 최종 상태를 확인합니다.
echo ""
echo "========== Final Status =========="

echo ""
echo "=== GitLab Pods ==="
kube get pods -n gitlab

echo ""
echo "=== Argo CD Pods ==="
kube get pods -n argocd

echo ""
echo "=== Playground Pods ==="
kube get pods -n dev

echo ""
echo "=== Argo CD Applications ==="
kube get applications -n argocd

echo ""
echo "=== Namespaces ==="
kube get namespaces

echo ""
echo "=================================="

echo "[SUCCESS] Bonus 클러스터 설정 완료"
echo "[INFO] GitLab : http://192.168.56.110:8080"
echo "[INFO]   계정 : root / ${GITLAB_PASSWORD}"
echo "[INFO]   저장소 : http://192.168.56.110:8080/${GITLAB_PROJECT}.git"
echo "[INFO] Argo CD: https://192.168.56.110:8081"
echo "[INFO]   계정 : admin / ${ARGOCD_PASSWORD}"
echo ""
echo "[INFO] 비밀번호를 다시 보려면:"
echo "  sudo ${KUBECTL} --context ${CONTEXT} -n gitlab get secret gitlab-root-password -o jsonpath='{.data.password}' | base64 -d; echo"
echo "  sudo ${KUBECTL} --context ${CONTEXT} -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d; echo"

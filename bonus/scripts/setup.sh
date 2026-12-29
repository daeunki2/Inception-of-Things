#!/bin/bash
# k3d 클러스터 + Argo CD + [BONUS] 로컬 GitLab 구성 (root로 실행: Vagrant provisioner 또는 sudo ./setup.sh)
# $1: confs 폴더 경로 (안 주면 스크립트 기준 ../confs)
# GITLAB_HOST: 브라우저에서 GitLab에 접속할 주소 (Vagrantfile이 VM IP를 넘겨 줌)
set -euo pipefail

CONFS_DIR="${1:-$(cd "$(dirname "$0")/../confs" && pwd)}"
CLUSTER="iot"
TARGET_USER="${SUDO_USER:-vagrant}"

# [BONUS] GitHub 저장소 내용을 로컬 GitLab의 이 프로젝트로 옮김
GITHUB_REPO="https://github.com/BEAN4222/suna-p3.git"
GITLAB_PROJECT="root/chanypar-iot"
GITLAB_HOST="${GITLAB_HOST:-$(hostname -I | awk '{print $1}')}"

# ① k3d 클러스터 생성 (이미 있으면 건너뜀)
#   -p 8888:8888@loadbalancer : VM의 8888 → 클러스터 LB → 앱 Service(LoadBalancer, 8888)
#   -p 8443:443@loadbalancer  : VM의 8443 → Argo CD 웹 UI
#   -p 8929:8929@loadbalancer : [BONUS] VM의 8929 → GitLab 웹 UI / git clone·push
#   traefik 끔 : Argo CD 서버를 LoadBalancer로 열 때 80/443 포트가 traefik과 겹치지 않게
if ! k3d cluster list --no-headers | awk '{print $1}' | grep -qx "$CLUSTER"; then
  k3d cluster create "$CLUSTER" \
    -p "8888:8888@loadbalancer" \
    -p "8443:443@loadbalancer" \
    -p "8929:8929@loadbalancer" \
    --k3s-arg "--disable=traefik@server:0" \
    --wait
fi

# root가 만든 kubeconfig를 일반 유저에게도 복사 → vagrant ssh 후 바로 kubectl 사용
if id "$TARGET_USER" &>/dev/null; then
  USER_HOME="$(getent passwd "$TARGET_USER" | cut -d: -f6)"
  mkdir -p "$USER_HOME/.kube"
  k3d kubeconfig get "$CLUSTER" > "$USER_HOME/.kube/config"
  chown -R "$TARGET_USER:" "$USER_HOME/.kube"
  chmod 600 "$USER_HOME/.kube/config"
fi

# ② 네임스페이스 3개 (재실행해도 에러 안 나게 apply 방식)
for ns in argocd dev gitlab; do
  kubectl create namespace "$ns" --dry-run=client -o yaml | kubectl apply -f -
done

# ③ Argo CD 설치
#   CRD가 커서 client-side apply는 annotation 크기 제한에 걸림 → server-side apply
kubectl apply -n argocd --server-side --force-conflicts \
  -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml

kubectl wait --for=condition=established crd/applications.argoproj.io --timeout=120s
echo "Argo CD 기동 대기 중..."
kubectl wait --for=condition=available deployment --all -n argocd --timeout=600s

# 웹 UI를 VM 밖(호스트 브라우저)에서 열 수 있게 LoadBalancer로 변경
kubectl patch svc argocd-server -n argocd -p '{"spec":{"type":"LoadBalancer"}}'

# ④ [BONUS] GitLab 설치
#   root 비밀번호는 무작위로 만들어 Secret에 보관 (재실행해도 기존 비밀번호 유지)
if ! kubectl -n gitlab get secret gitlab-root-password &>/dev/null; then
  kubectl -n gitlab create secret generic gitlab-root-password \
    --from-literal=password="$(openssl rand -hex 16)"
fi
GITLAB_PASSWORD="$(kubectl -n gitlab get secret gitlab-root-password -o jsonpath='{.data.password}' | base64 -d)"

sed "s/__GITLAB_HOST__/${GITLAB_HOST}/g" "$CONFS_DIR/gitlab.yaml" | kubectl apply -f -

# rollout status는 Deployment 기본 진행 기한(10분)을 넘기면 실패하므로 condition으로 기다림
echo "GitLab 기동 대기 중... (이미지 다운로드 + 첫 DB 초기화로 10~30분 걸릴 수 있음)"
kubectl wait --for=condition=available deployment/gitlab -n gitlab --timeout=2400s

# ⑤ [BONUS] GitHub 저장소를 GitLab으로 복사
#   없는 프로젝트에 push하면 GitLab이 비공개 프로젝트를 자동 생성함
#   이미 내용이 있으면 건너뜀 → 재실행해도 GitLab에서 수정한 내용을 덮어쓰지 않음
export GIT_TERMINAL_PROMPT=0   # 인증 실패 시 입력 대기로 멈추지 않게
GITLAB_PUSH_URL="http://root:${GITLAB_PASSWORD}@127.0.0.1:8929/${GITLAB_PROJECT}.git"
if [ -z "$(git ls-remote "$GITLAB_PUSH_URL" HEAD 2>/dev/null || true)" ]; then
  WORK_DIR="$(mktemp -d)"
  trap 'rm -rf "$WORK_DIR"' EXIT
  git clone --quiet --bare --single-branch "$GITHUB_REPO" "$WORK_DIR/repo.git"

  # 웹이 떠도 내부 서비스 준비가 덜 됐을 수 있어서 최대 5분 재시도
  pushed=false
  for _ in $(seq 1 30); do
    if git -C "$WORK_DIR/repo.git" push "$GITLAB_PUSH_URL" --all; then
      pushed=true
      break
    fi
    sleep 10
  done
  if [ "$pushed" != true ]; then
    echo "GitLab으로 push 실패: ${GITLAB_PROJECT}" >&2
    exit 1
  fi
fi

# ⑥ Argo CD에 GitLab 접속 정보를 등록하고 Application 생성
#   → 이후 로컬 GitLab 저장소를 보고 dev 네임스페이스에 자동 배포
sed "s/__GITLAB_PASSWORD__/${GITLAB_PASSWORD}/g" "$CONFS_DIR/gitlab-repo.yaml" | kubectl apply -f -
kubectl apply -f "$CONFS_DIR/application.yaml"

until kubectl -n argocd get secret argocd-initial-admin-secret &>/dev/null; do sleep 2; done
PASSWORD="$(kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d)"

# [BONUS] hostname -I의 마지막 값은 Docker 브리지 IP일 수 있어서 GITLAB_HOST를 사용
IP="$GITLAB_HOST"
echo
echo "=========================================="
echo " Argo CD UI : https://${IP}:8443  (VM 안: https://localhost:8443)"
echo " 계정       : admin / ${PASSWORD}"
echo " GitLab UI  : http://${IP}:8929"
echo " 계정       : root / ${GITLAB_PASSWORD}"
echo " 저장소     : http://${IP}:8929/${GITLAB_PROJECT}.git"
echo " 앱         : curl http://localhost:8888/"
echo "=========================================="

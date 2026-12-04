# Bonus 비밀번호 자동 관리: 무엇을 바꿨나

daeunki2 브랜치의 `bonus`를 기준으로, **비밀번호와 저장소 접근을 손으로 하던 부분을 자동으로 바꾼 내용**을 정리한 문서입니다.
(나머지 구조인 VirtualBox VM, `iot-bonus` 클러스터, 8080/8081/8888 포트, Argo CD `v2.14.11`, GitLab `19.5.1`은 daeunki2와 같습니다.)

---

## 1. 한눈에 보기

| 항목 | daeunki2 (이전) | bonus_daeunki (변경) |
|---|---|---|
| GitLab root 비밀번호 | 웹 UI에서 직접 정하고 yaml 주석에 메모 (`#root chanypar+suna`) | `openssl rand -hex 16`으로 만들어 **Secret에 보관** |
| GitLab에 비밀번호 전달 | 없음 (첫 로그인 때 직접 설정) | Secret → 환경변수 `GITLAB_ROOT_PASSWORD` → `initial_root_password` |
| GitLab 프로젝트 | 웹에서 `chanypar/iot`를 만들고 **공개**로 설정 | GitHub 저장소를 root로 push → 비공개 `root/iot`가 **자동 생성** |
| Argo CD가 저장소를 읽는 방법 | 공개 저장소라 인증 없음 | `gitlab-repo.yaml` Secret에 **root 계정 등록** |
| 저장소 확인 Pod | 인증 없이 `git ls-remote` | root 계정으로 `git ls-remote` |
| Argo CD admin 비밀번호 | yaml 주석에 메모 (`#admin suna+chanypar`) | 마지막에 `argocd-initial-admin-secret`에서 읽어 **출력** |
| 파일에 적힌 비밀번호 | 있음 (주석 3곳) | **없음** |

---

## 2. 전체 흐름

```
setup.sh 실행
 │
 ├─ ① 클러스터 / 네임스페이스 준비 ............ (daeunki2와 같음)
 │
 ├─ ② root 비밀번호 Secret 생성 / 읽기 ........ [새로 추가]
 │      openssl rand → Secret gitlab-root-password → $GITLAB_PASSWORD
 │
 ├─ ③ GitLab 배포 ............................ [수정]
 │      Deployment가 Secret을 환경변수로 받아 root 비밀번호로 사용
 │
 ├─ ④ Argo CD 설치 ........................... (daeunki2와 같음)
 │
 ├─ ⑤ GitHub → GitLab 자동 push ............... [새로 추가]
 │      root:$GITLAB_PASSWORD 로 push → root/iot 프로젝트 자동 생성
 │
 ├─ ⑥ 클러스터 안에서 저장소 확인 ............. [수정]
 │      root:$GITLAB_PASSWORD 로 ls-remote
 │
 ├─ ⑦ Argo CD 저장소 인증 Secret 등록 ......... [새로 추가]
 │      gitlab-repo.yaml 의 __GITLAB_PASSWORD__ → 실제 비밀번호로 바꿔 apply
 │
 ├─ ⑧ Application 등록 ....................... [repoURL만 수정]
 │
 └─ ⑨ 두 비밀번호 출력 ........................ [새로 추가]
```

비밀번호가 흘러가는 길:

```
openssl rand -hex 16
      │
      ▼
Secret: gitlab/gitlab-root-password ──────────────┐
      │                                           │ (secretKeyRef)
      │ kubectl get secret | base64 -d            ▼
      ▼                                     GitLab Pod 환경변수 GITLAB_ROOT_PASSWORD
  $GITLAB_PASSWORD (setup.sh 변수)                │
      │                                           ▼
      ├──► git push  (VM → 127.0.0.1:8080)   gitlab_rails['initial_root_password']
      ├──► git ls-remote  (확인용 Pod)            = root 계정 비밀번호
      ├──► sed → Secret: argocd/gitlab-repo ──► Argo CD가 저장소를 읽을 때 사용
      └──► 마지막에 화면 출력
```

---

## 3. 단계별 코드

### ② root 비밀번호 Secret 생성 / 읽기: 새로 추가
`scripts/setup.sh` 102~115줄

```bash
# Secret이 없을 때만 새로 만듦 → 다시 실행해도 비밀번호가 바뀌지 않음
if ! kube get secret gitlab-root-password -n gitlab >/dev/null 2>&1; then
    kube create secret generic gitlab-root-password \
        -n gitlab \
        --from-literal=password="$(openssl rand -hex 16)"
fi

# 뒤 단계에서 쓰려고 변수로 읽어 둠
GITLAB_PASSWORD="$(kube get secret gitlab-root-password \
    -n gitlab \
    -o jsonpath='{.data.password}' | base64 -d)"
```

- `openssl rand -hex 16`: 32자리 16진수(0-9, a-f)라서 URL이나 sed에 넣어도 특수문자 문제가 없습니다.
- GitLab Deployment보다 **먼저** 만들어야 합니다. 그래야 GitLab Pod가 시작할 때 Secret을 읽을 수 있습니다.

### ③ GitLab 배포: 수정
`confs/gitlab-deployment.yaml`

```diff
           env:
+            - name: GITLAB_ROOT_PASSWORD
+              valueFrom:
+                secretKeyRef:
+                  name: gitlab-root-password
+                  key: password
+
             - name: GITLAB_OMNIBUS_CONFIG
               value: |
                 external_url 'http://192.168.56.110:8080'
                 nginx['listen_port'] = 80
                 nginx['listen_https'] = false
                 letsencrypt['enable'] = false
+
+                gitlab_rails['initial_root_password'] = ENV['GITLAB_ROOT_PASSWORD']
 ...
-            #chanypar+suna
```

- GitLab은 **처음 DB를 만들 때만** 이 값을 root 비밀번호로 씁니다.
- Secret과 PVC는 같은 클러스터에 같이 있어서, 클러스터를 지우면 둘 다 같이 사라집니다. 그래서 비밀번호와 데이터가 항상 맞습니다.

### ⑤ GitHub → GitLab 자동 push: 새로 추가
`scripts/setup.sh` 161~192줄

```bash
GITLAB_PUSH_URL="http://root:${GITLAB_PASSWORD}@127.0.0.1:8080/root/iot.git"

# GitLab 저장소가 비어 있을 때만 실행 → GitLab에서 수정한 내용을 덮어쓰지 않음
if [[ -z "$(git ls-remote "$GITLAB_PUSH_URL" HEAD 2>/dev/null || true)" ]]; then
    git clone --quiet --bare --single-branch "$GITHUB_REPO" "$WORK_DIR/repo.git"

    # GitLab 웹이 떠도 내부 준비가 덜 됐을 수 있어서 10초 간격 최대 30번 재시도
    for _ in $(seq 1 30); do
        if git -C "$WORK_DIR/repo.git" push --quiet "$GITLAB_PUSH_URL" --all; then
            pushed=true; break
        fi
        sleep 10
    done
fi
```

- daeunki2에서는 이 단계가 없어서, 실행 전에 **웹에서 프로젝트를 직접 만들고 공개로 바꿔야** 했습니다.
- 없는 프로젝트에 push하면 GitLab이 **비공개 프로젝트를 자동으로 만듭니다**.
- 접속 경로: `VM 127.0.0.1:8080 → k3d Node 30080 → GitLab Service 80 → Pod`

### ⑥ 클러스터 안에서 저장소 확인: 수정
`scripts/setup.sh` 197~219줄

```diff
-GITLAB_REPO_URL="http://gitlab.gitlab.svc.cluster.local/chanypar/iot.git"
+GITLAB_REPO_URL="http://root:${GITLAB_PASSWORD}@gitlab.gitlab.svc.cluster.local/root/iot.git"

 kube run gitlab-repo-check ... --command -- git ls-remote "$GITLAB_REPO_URL" HEAD
```

- 프로젝트가 비공개라서 인증 없이 `ls-remote`를 하면 실패합니다. 그래서 root 계정 정보를 붙였습니다.
- 확인 방식(임시 Pod로 클러스터 DNS를 통해 접근)은 daeunki2와 같습니다.

### ⑦ Argo CD 저장소 인증 Secret 등록: 새로 추가
`scripts/setup.sh` 223~226줄

```bash
sed "s/__GITLAB_PASSWORD__/${GITLAB_PASSWORD}/g" "${CONF_DIR}/gitlab-repo.yaml" \
    | kube apply -f -
```

`confs/gitlab-repo.yaml` (새 파일):

```yaml
apiVersion: v1
kind: Secret
metadata:
  name: gitlab-repo
  namespace: argocd
  labels:
    argocd.argoproj.io/secret-type: repository   # 이 label이 있으면 Argo CD가 저장소 설정으로 인식
stringData:
  type: git
  url: http://gitlab.gitlab.svc.cluster.local/root/iot.git   # application.yaml의 repoURL과 똑같아야 함
  username: root
  password: __GITLAB_PASSWORD__                               # setup.sh가 실제 값으로 바꿈
```

- 파일에는 `__GITLAB_PASSWORD__`라는 자리표시만 있고, 실제 비밀번호는 **실행할 때만** 들어갑니다.

### ⑧ Application 등록: repoURL만 수정
`confs/application.yaml`

```diff
-    repoURL: http://gitlab.gitlab.svc.cluster.local/chanypar/iot.git
+    repoURL: http://gitlab.gitlab.svc.cluster.local/root/iot.git
```

### ⑨ 두 비밀번호 출력: 새로 추가
`scripts/setup.sh` 232~277줄

```bash
until kube get secret argocd-initial-admin-secret -n argocd >/dev/null 2>&1; do sleep 2; done
ARGOCD_PASSWORD="$(kube get secret argocd-initial-admin-secret -n argocd \
    -o jsonpath='{.data.password}' | base64 -d)"

echo "[INFO] GitLab : http://192.168.56.110:8080"
echo "[INFO]   계정 : root / ${GITLAB_PASSWORD}"
echo "[INFO] Argo CD: https://192.168.56.110:8081"
echo "[INFO]   계정 : admin / ${ARGOCD_PASSWORD}"
```

---

## 4. 파일별 변경 목록

| 파일 | 변경 |
|---|---|
| `confs/gitlab-storage.yaml` | 없음 |
| `confs/gitlab-deployment.yaml` | `GITLAB_ROOT_PASSWORD` 환경변수, `initial_root_password` 추가, 비밀번호 주석 삭제 |
| `confs/gitlab-service.yaml` | 비밀번호 주석(`#root chanypar+suna`) 삭제 |
| `confs/argocd-service.yaml` | 비밀번호 주석(`#admin suna+chanypar`) 삭제 |
| `confs/application.yaml` | `chanypar/iot` → `root/iot` |
| `confs/gitlab-repo.yaml` | **새 파일**: Argo CD 저장소 인증 Secret |
| `scripts/install.sh` | `git`, `openssl` 확인 추가 (없으면 apt로 설치) |
| `scripts/setup.sh` | 위 ②⑤⑥⑦⑨ 추가 / 수정, git·openssl·gitlab-repo.yaml 확인 추가 |

### 비밀번호와 상관없는 변경 2가지
- **GitLab 대기 방식 (129줄):** `rollout status --timeout=900s`에서 `wait --for=condition=available --timeout=2400s`로 바꿨습니다. 기존 방식은 Deployment 기본 진행 기한(10분)을 넘기면 실패하기 때문입니다.
- **p3 클러스터 정지 (68~69줄):** 주석으로만 넣었습니다. `iot-p3`와 `iot-bonus`가 둘 다 VM의 8888 포트를 쓰기 때문에, p3가 켜져 있으면 주석을 풀어서 먼저 끕니다.

---

## 5. 사용법

```bash
# VM 안에서 (p3 install.sh를 먼저 실행해 둔 상태)
cd ~/bonus
bash scripts/install.sh
bash scripts/setup.sh
```

비밀번호를 나중에 다시 볼 때:

```bash
# GitLab root
sudo kubectl-p3 --context k3d-iot-bonus -n gitlab get secret gitlab-root-password \
  -o jsonpath='{.data.password}' | base64 -d; echo

# Argo CD admin
sudo kubectl-p3 --context k3d-iot-bonus -n argocd get secret argocd-initial-admin-secret \
  -o jsonpath='{.data.password}' | base64 -d; echo
```

## 6. 주의할 점
- **이전 데이터가 남아 있으면 비밀번호가 안 맞음:** GitLab은 처음 한 번만 비밀번호를 읽습니다. 이전 실행의 PVC가 남아 있는데 Secret만 지우고 새로 만들면 비밀번호가 맞지 않습니다. 이럴 때는 클러스터를 통째로 다시 만드세요 (`sudo k3d cluster delete iot-bonus`).
- **최종 저장소에 넣을 때 폴더 이름:** daeunki2의 `p2/Vagrantfile`이 `../bonus`를 VM에 연결하므로, 이 폴더 이름을 `bonus`로 바꿔야 합니다.

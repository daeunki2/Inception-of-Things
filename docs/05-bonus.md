# 05-2 · 보너스 구현과 실습 — 로컬 GitLab을 Argo CD에 연결하기

[이전 — 보너스 문제와 원리](05-bonus-why.md) · [문서 목록](../README.md) · [다음 — 문제 해결](06-troubleshooting.md)

목표는 로컬 GitLab에서 변경한 앱 버전이 `dev`에 자동으로 배포되는 것을 보여주는 것이다. GitHub는 최초에 프로젝트 내용을 가져올 때 사용한다.

## 1. 설치 흐름

[보너스 Vagrantfile](../bonus/Vagrantfile)은 `chanyparB`에 가상 CPU 4개와 RAM 8192 MiB를 할당한다. 호스트 VM의 기본 메모리가 10 GiB이므로 다른 실습 환경을 먼저 중지한다.

1. [설치 스크립트](../bonus/scripts/install.sh)가 P3의 도구에 Git과 OpenSSL을 추가한다.
2. [구성 스크립트](../bonus/scripts/setup.sh)가 게스트 안에서 k3d 클러스터와 `argocd`, `dev`, `gitlab` 네임스페이스를 생성한다.
3. [GitLab 설정](../bonus/confs/gitlab.yaml)은 `gitlab/gitlab-ce:latest`를 사용한다. 10 GiB PVC에 설정, 데이터, 로그를 저장한다. Pod가 교체돼도 같은 볼륨을 다시 사용할 수 있다.
4. GitLab이 준비되면 GitHub의 기본 브랜치를 로컬 `root/chanypar-iot`로 복사한다. 로컬 저장소의 HEAD가 정상 조회되면 재복사를 건너뛴다.
5. [저장소 인증 정보](../bonus/confs/gitlab-repo.yaml)와 [Application](../bonus/confs/application.yaml)을 적용한다. 두 파일은 같은 클러스터 내부 주소를 사용한다.

### 개발자와 Argo CD는 어떻게 인증할까?

[구성 스크립트](../bonus/scripts/setup.sh)는 처음에 GitLab 관리자 암호를 생성하고 `gitlab` 네임스페이스의 `gitlab-root-password`에 저장한다. GitLab 컨테이너는 이 값을 초기 설정에 사용한다.

Argo CD는 별도로 `argocd` 네임스페이스의 `gitlab-repo` Secret을 읽는다. 스크립트는 여기에 같은 관리자 계정 정보를 넣는다. 이 실습은 HTTP와 관리자 계정을 사용하므로 사내 운영 환경에 그대로 옮기기에는 권한 범위가 크다.

## 2. 호스트 VM에서 실행

```bash
cd ~/iot/bonus
vagrant up --provider=libvirt
vagrant ssh chanyparB
```

처음에는 이미지 다운로드와 데이터베이스 초기화에 시간이 걸린다. 구성 스크립트는 GitLab Deployment가 사용 가능해질 때까지 최대 40분 기다린다. 출력에 GitLab과 Argo CD의 관리자 암호가 포함되므로 화면 공유에 주의한다.

## 3. 보너스 게스트 안에서 확인

```bash
kubectl get namespaces
kubectl -n gitlab get pods,svc,pvc
kubectl -n gitlab get pods -o custom-columns='NAME:.metadata.name,IMAGE_ID:.status.containerStatuses[*].imageID'
kubectl -n argocd get application wil-playground -o jsonpath='{.spec.source.repoURL}{"\n"}'
kubectl -n dev get deployments,pods,svc
curl -fsS http://localhost:8888/
```

PVC의 기대 상태는 `Bound`다. GitLab의 실제 버전은 관리자 화면에서 확인한다. `latest`는 실행 중인 버전 번호를 알려주지 않는다.

| 접속 주체 | 주소 |
|---|---|
| 호스트 VM의 브라우저 | `http://192.168.57.110:8929/root/chanypar-iot` |
| 호스트 VM의 Argo CD 사용자 | `https://192.168.57.110:8443` |
| 클러스터 내부의 Argo CD | `http://gitlab.gitlab.svc.cluster.local:8929/root/chanypar-iot.git` |

보너스 게스트에서 암호를 출력하지 않고 Argo CD에 등록한 저장소 주소만 조회한다.

```bash
kubectl -n argocd get secret gitlab-repo -o jsonpath='{.data.url}' | base64 -d
echo
```

위 주소가 Application의 `repoURL`과 같은지 확인한다. 주소가 일치하더라도 실제로 읽을 수 있는지는 다음 단계에서 로컬 커밋이 반영되는지로 판단한다.

### 직접 확인 — GitLab의 데이터는 어디에 남을까?

보너스 게스트에서 다음 명령으로 GitLab 컨테이너의 경로가 어떤 저장 공간에 연결되는지 확인한다.

```bash
kubectl -n gitlab describe deployment gitlab
kubectl -n gitlab get pvc gitlab-data -o wide
kubectl get pv
```

Deployment의 `Mounts`에서 `/etc/gitlab`, `/var/opt/gitlab`, `/var/log/gitlab`을 찾는다. 세 경로는 `gitlab-data`라는 하나의 볼륨 요청(PVC)을 서로 다른 하위 경로로 사용한다. PVC의 `VOLUME` 열과 실제 볼륨(PV)의 이름이 일치하는지 확인한다.

반면 `/dev/shm`은 메모리 기반 `emptyDir`이다. Pod를 새로 만들면 이 임시 공간은 새로 생긴다. 같은 PVC에 저장한 GitLab 데이터는 새 Pod에서 다시 연결할 수 있지만, 게스트 자체를 삭제할 상황에 대비하려면 별도 백업이 필요하다.

## 4. GitLab에서만 버전을 바꿔 보기

1. **호스트 VM의 브라우저**에서 위 GitLab 프로젝트를 열고 `root`로 로그인한다. 최초 복사 시점에 따라 v2로 시작할 수 있다. 이 경우 먼저 GitLab에서 v1으로 변경하고 아래 명령으로 v1 응답을 확인한다.
2. **GitLab 기본 브랜치**에서 Deployment의 이미지 태그를 `wil42/playground:v2`로 변경하고 커밋 ID를 기록한다. GitHub는 그대로 둔다.
3. **보너스 게스트**에서 다음 명령으로 동기화 결과와 실제 앱 응답을 비교한다.

```bash
kubectl -n argocd get application wil-playground -o custom-columns='COMMIT:.status.sync.revision,SYNC:.status.sync.status,HEALTH:.status.health.status'
kubectl -n dev get pods -o custom-columns='IMAGE:.spec.containers[*].image,READY:.status.containerStatuses[*].ready'
curl -fsS http://localhost:8888/
```

GitLab에서만 만든 커밋이 `COMMIT`과 일치하고 준비된 Pod의 이미지와 응답이 모두 v2라면, 로컬 저장소에서 시작한 변경이 앱까지 전달된 것이다.

## 5. 종료

게스트에서 `exit`로 나온 뒤 호스트 VM의 `~/iot/bonus`에서 `vagrant halt`로 종료한다. 게스트를 삭제하면 내부의 GitLab 저장소와 볼륨도 잃을 수 있다.

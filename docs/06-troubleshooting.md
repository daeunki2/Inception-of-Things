# 06 · 증상별 문제 해결

[이전 — 보너스](05-bonus.md) · [문서 목록](../README.md) · [다음 — 평가 준비](07-evaluation.md)

아래는 저장소 설정에서 예상할 수 있는 문제의 진단 순서다. 실제 장애 이력이나 실행 로그는 포함하지 않았다.

## 어디에서 확인할까?

먼저 `hostname`으로 현재 터미널이 어느 머신인지 확인한다. 특히 P3와 보너스는 클러스터 이름과 앱 포트가 같아서 다른 VM에서 명령을 실행해도 정상처럼 보이는 결과가 나올 수 있다.

| 증상 | 확인할 위치 | 처음 비교할 값 |
|---|---|---|
| 워커가 목록에 없다 | P1 서버와 워커 | 서버 IP와 에이전트의 접속 대상 |
| 다른 앱이 열린다 | 호스트 VM과 P2 게스트 | 요청의 Host와 Ingress 규칙 |
| 커밋 후에도 v1이 표시된다 | P3 호스트 VM 또는 보너스 게스트 | Git 커밋과 Argo CD의 반영 커밋 |
| GitLab에는 접속되는데 배포가 안 된다 | 보너스 게스트 | Application에 지정한 주소와 저장소 인증용 주소 |

## P1에서 워커가 보이지 않는다

호스트 VM의 `~/iot/p1`에서 실행한다.

```bash
vagrant status
vagrant ssh chanyparS -c 'sudo journalctl -u k3s -n 40 --no-pager'
vagrant ssh chanyparSW -c 'ip -br -4 addr; sudo journalctl -u k3s-agent -n 40 --no-pager'
```

- 연결 시간 초과가 보이면 워커의 `192.168.56.111` 주소와 서버의 `192.168.56.110:6443` 접근 경로를 확인한다.
- 인증 오류라면 VM을 만든 뒤 `p1/confs/k3s_token`을 삭제하거나 다시 생성했는지 확인한다. 토큰 값은 로그나 문서에 남기지 않는다.
- 에이전트의 대기 루프는 재시도 횟수를 소진해도 설치로 넘어간다. 최종 판단은 서버의 `kubectl get nodes -o wide`로 한다.

## P2를 시작할 때 이름 또는 네트워크가 충돌한다

호스트 VM에서 아래 두 목록을 비교한다.

```bash
virsh -c qemu:///system list --all
virsh -c qemu:///system net-list --all
ip route
```

P1과 P2의 서버 이름은 같다. `iot-p1`과 `iot-p2`도 같은 IP 대역을 사용한다. P1 소유의 VM이 남았다면 [P1 전환 절차](02-p1.md)를 확인한다. 네트워크만 남았다면 `virsh -c qemu:///system net-dumpxml iot-p1`로 대역을 조회하고 다른 VM이 사용하는지 확인한 후 정리 여부를 판단한다.

## P2에서 앱이 응답하지 않는다

```bash
cd ~/iot/p2
vagrant ssh chanyparS -c 'kubectl -n kube-system get pods,svc'
vagrant ssh chanyparS -c 'kubectl describe ingress apps-ingress'
vagrant ssh chanyparS -c 'kubectl get pods --show-labels; kubectl get endpointslices'
```

| 증상 | 먼저 살펴볼 곳 |
|---|---|
| 모든 요청에서 연결 실패 | VM 주소와 경로, Traefik의 Pod와 Service |
| 항상 app3가 표시됨 | 요청의 `Host` 헤더와 Ingress의 `host` 철자 |
| 하나의 앱만 실패 | 해당 Service의 선택자, Pod 라벨, 준비 상태, 대상 포트 |
| Pod가 `ImagePullBackOff` | `kubectl describe pod`의 이벤트에서 이미지 이름과 다운로드 오류 확인 |

## P3를 다시 실행하거나 앱이 갱신되지 않는다

호스트 VM에서 실행한다. 보너스라면 `chanyparB` 안에서 실행한다.

```bash
sudo k3d cluster list
sudo kubectl config current-context
kubectl config current-context
```

구성 스크립트는 root로 실행하며 기존 클러스터가 있으면 생성을 생략한다. 일반 사용자와 root의 설정이 다를 수 있다. 기존 `iot`를 재사용할 때 root의 대상이 `k3d-iot`인지 확인하고 다른 클러스터가 선택되어 있다면 적용을 중단한다. 첫 설치 전에는 아직 컨텍스트가 없을 수 있다.

```bash
kubectl -n argocd get application wil-playground -o custom-columns='SOURCE:.spec.source.repoURL,COMMIT:.status.sync.revision,SYNC:.status.sync.status'
kubectl -n argocd describe application wil-playground
kubectl -n dev get deployments,pods,svc
kubectl -n dev get events --sort-by=.metadata.creationTimestamp
```

1. 최신 커밋이 보이지 않으면 Application의 저장소 주소와 기본 브랜치, 경로, 저장소 접근 오류를 확인한다.
2. `Synced`인데 앱이 준비되지 않았다면 Pod 이벤트와 이미지 태그를 확인한다.
3. Pod가 준비됐는데 `curl`만 실패하면 Service의 포트와 k3d의 `8888` 포트 매핑을 확인한다.
4. P3의 출력 주소로 Argo CD가 열리지 않으면 호스트 VM 안에서 `https://localhost:8443`을 연다. 스크립트가 선택한 마지막 IP가 Docker 브리지 주소일 수 있다.

## 보너스에서 GitLab 기동이 오래 걸린다

보너스 게스트에서 실행한다.

```bash
free -h
df -h
kubectl -n gitlab get pods,pvc
kubectl -n gitlab describe deployment gitlab
kubectl -n gitlab get events --sort-by=.metadata.creationTimestamp
```

Pod가 `Pending`이면 메모리 요청량과 PVC 상태를 먼저 본다. 컨테이너가 실행 중이지만 준비되지 않았다면 초기화 진행 상황과 `/users/sign_in` 검사 실패를 확인한다. 웹 화면만 열리고 동기화가 실패하면 Argo CD의 저장소 주소와 로컬 프로젝트 생성 여부를 비교한다.

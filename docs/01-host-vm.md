# 01 · 공통 실습 환경 준비

[이전 — 개요](00-overview.md) · [문서 목록](../README.md) · [다음 — P1](02-p1-why.md)

목표는 학교 PC 안에 Debian 13 VM `iot-kvm`을 만들고, 그 안에서 다시 Vagrant로 VM을 실행할 수 있게 하는 것이다. 설치 화면을 여는 방법과 사용자별 설정은 [기존 한국어 가이드](../host_vm/GUIDE_KR.md)에 정리되어 있다.

## 학교 PC 안에 왜 VM을 하나 더 만들까?

여러 사람이 쓰는 학교 PC에 패키지와 가상 네트워크를 직접 구성하면 실습 환경이 그 PC의 설정에 영향을 받는다. 이 프로젝트는 Debian VM 안에 도구와 설정을 모은다. 학교 PC에서는 바깥 VM을 실행하고, 실습에 필요한 패키지는 그 안에 설치한다.

| 작업 위치 | 여기서 하는 일 | 먼저 확인할 것 |
|---|---|---|
| 학교 PC | `iot-kvm` 생성과 시작 | KVM 사용 권한과 디스크 공간 |
| 호스트 VM `iot-kvm` | Vagrant 실행, P3의 Docker와 k3d 실행 | VM 안에서 다시 KVM을 쓸 수 있는지 |
| Vagrant 게스트 | P1과 P2의 K3s 또는 보너스 환경 실행 | SSH로 접속한 머신의 이름 |

호스트 VM 내부에서 다시 가상머신을 실행하는 기능을 **중첩 가상화**라고 한다. P3만 실습할 때는 Docker가 호스트 VM 안에서 직접 K3s 노드 컨테이너를 실행한다.

## 1. 학교 PC에서 가상화 지원 확인

```bash
command -v virsh virt-install virt-viewer openssl
ls -l /dev/kvm
cat /sys/module/kvm_intel/parameters/nested
free -h
nproc
df -h /sgoinfre
```

[생성 스크립트](../host_vm/create-iot-kvm.sh)는 Intel KVM의 중첩 가상화 값이 `Y`인지 확인한다. `host-passthrough`로 CPU 기능을 호스트 VM에 전달한다. 기본 할당량은 가상 CPU 8개, 메모리 10 GiB, 최대 80 GiB의 가상 디스크다. 디스크는 사용량에 따라 커지므로 실제 여유 공간도 확인한다.

## 2. 학교 PC에서 Debian 설치

저장소 루트에서 실행한다. 기본 VM 계정은 `daeunki2`다. 변경하려면 설치 전에 [계정 변경 안내](../host_vm/GUIDE_KR.md)를 확인한다.

```bash
cp -r host_vm "/sgoinfre/goinfre/Perso/$USER/"
cd "/sgoinfre/goinfre/Perso/$USER/host_vm"
bash create-iot-kvm.sh
```

입력한 비밀번호의 해시를 [자동 설치 설정](../host_vm/preseed.cfg)의 임시 사본에 넣는다. Debian 설치가 끝날 때 환경 설정 스크립트를 VM 사용자의 홈 디렉터리에 복사한다. 같은 이름의 VM이나 디스크가 이미 있으면 생성 스크립트가 중단된다.

```bash
virsh -c qemu:///session list --all
# VM이 꺼져 있을 때만 실행
virsh -c qemu:///session start iot-kvm
virt-viewer -c qemu:///session iot-kvm
```

## 3. 호스트 VM 안에서 실습 환경 준비

일반 사용자로 로그인한 다음 실행한다.

```bash
cd ~
bash setup-iot-host.sh
```

[환경 설정 스크립트](../host_vm/setup-iot-host.sh)는 KVM과 libvirt, Vagrant 및 libvirt 플러그인을 설치한다. 사용자를 `kvm`과 `libvirt` 그룹에 추가하고 Vagrant가 기본으로 libvirt를 사용하며 VM을 순차적으로 시작하도록 설정한다.

로그아웃한 뒤 다시 로그인하고 확인한다.

```bash
id -nG
ls -l /dev/kvm
vagrant --version
vagrant plugin list
virsh -c qemu:///system list --all
```

학교 PC의 `qemu:///session`은 사용자 계정으로 만든 호스트 VM을 관리한다. 호스트 VM 안의 `qemu:///system`은 그 안에서 실행하는 게스트를 관리한다. 두 명령의 VM 목록이 다른 이유다.

### 직접 확인 — 물리 PC와 호스트 VM 구분하기

학교 PC와 호스트 VM의 터미널에서 각각 다음 명령을 실행해 결과를 비교한다.

```bash
hostname
id -un
ls -l /dev/kvm
```

`hostname`이 `iot-kvm`인 터미널에서 이후의 Vagrant 명령을 실행한다. 두 환경 모두 `/dev/kvm`을 확인하는 이유는 학교 PC가 호스트 VM을 실행하고, 호스트 VM은 다시 P1과 P2의 게스트를 실행하기 때문이다.

## 4. 저장소 준비와 종료

처음 복제하는 경우 호스트 VM에서 아래 명령을 실행하고 **이 과제의 Git 주소**를 입력한다. P3의 앱 배포용 저장소는 별도다.

```bash
read -r -p '과제 저장소 Git 주소 입력 > ' repo_url
git clone "$repo_url" "$HOME/iot"
```

이후 문서는 `~/iot`를 기준으로 한다. 이미 복제했다면 아래 명령으로 위치만 확인한다.

```bash
cd ~/iot
ls -d p1 p2 p3 bonus
```

실습을 마칠 때는 실행 중인 게스트를 해당 파트 디렉터리에서 `vagrant halt`로 종료하고 호스트 VM에서 `sudo poweroff`를 실행한다. 다시 시작할 때는 학교 PC에서 2단계의 시작 및 화면 열기 명령을 사용한다.

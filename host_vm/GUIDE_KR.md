# 호스트 VM 설치 가이드

이 디렉토리는 Inception of Things 프로젝트를 실행하기 위한 Debian 13 기반 호스트 가상머신의 생성 및 환경 설정 스크립트를 포함합니다.

KVM, libvirt, Vagrant를 기반으로 하며 P1, P2, P3 및 Bonus를 실행하기 위한 환경을 구축합니다.

## 1. 가상머신 설정

| 항목 | 설정 |
|---|---|
| 운영체제 | Debian 13 (Trixie) |
| 가상머신 이름 | iot-kvm |
| 하이퍼바이저 | KVM / QEMU |
| Libvirt 연결 | qemu:///session |
| CPU | 8 vCPU |
| RAM | 10 GiB |
| 디스크 | 80 GiB (Sparse QCOW2) |
| 네트워크 | User-mode networking |
| 데스크톱 환경 | XFCE |
| 중첩 가상화 | 활성화 |
| Vagrant Provider | libvirt |

## 2. 파일 구성

```text
host_vm/
├── create-iot-kvm.sh
├── preseed.cfg
├── setup-iot-host.sh
├── README.md
└── README_KR.md
```

- `create-iot-kvm.sh`: 가상머신 생성 및 Debian 설치를 수행합니다.
- `preseed.cfg`: Debian 설치 과정과 운영체제 초기 설정을 자동화합니다.
- `setup-iot-host.sh`: 가상머신 내부에 Vagrant, KVM, libvirt 및 필요한 패키지를 설치합니다.

## 3. 설치 전 환경 확인

물리적인 학교 PC에서 다음 명령어를 실행합니다.

```bash
free -h
nproc
df -h /sgoinfre
ls -l /dev/kvm
cat /sys/module/kvm_intel/parameters/nested
```

중첩 가상화가 활성화되어 있어야 하며, 마지막 명령어의 결과는 `Y`여야 합니다.

다음 명령어를 사용할 수 있어야 합니다.

```bash
command -v virsh virt-install virt-viewer openssl
```

가상머신을 생성하기 전에 충분한 CPU, 메모리 및 디스크 공간이 있는지 확인합니다.

현재 스크립트는 Intel 기반 KVM 환경을 기준으로 작성되었습니다.

## 4. 호스트 VM 생성

42 학교 환경에서는 홈 디렉토리의 저장 공간 제한을 고려하여 `/sgoinfre`를 사용합니다.

프로젝트의 최상위 디렉토리에서 `host_vm` 디렉토리를 개인 저장 공간으로 복사합니다.

```bash
cp -r host_vm /sgoinfre/goinfre/Perso/$USER/
cd /sgoinfre/goinfre/Perso/$USER/host_vm
```

설치 스크립트를 실행합니다.

```bash
bash create-iot-kvm.sh
```

비밀번호 입력을 요청하면 가상머신에서 사용할 비밀번호를 입력합니다.

스크립트는 다음 작업을 자동으로 수행합니다.

1. KVM 및 중첩 가상화 환경 확인
2. 사용자 비밀번호 설정
3. Debian 자동 설치 파일 준비
4. QCOW2 가상 디스크 생성
5. Debian 13 가상머신 설치

설치가 완료되면 다음 명령어로 가상머신 화면을 엽니다.

```bash
virt-viewer -c qemu:///session iot-kvm
```

가상머신이 종료된 상태라면 먼저 시작합니다.

```bash
virsh -c qemu:///session start iot-kvm
```

## 5. 호스트 VM 내부 환경 설정

설치 과정에서 설정한 사용자 이름과 비밀번호로 로그인합니다.

이후 가상머신 내부에서 일반 사용자 권한으로 다음 명령어를 실행합니다.

```bash
cd ~
bash setup-iot-host.sh
```

이 스크립트는 다음 항목을 설치하고 설정합니다.

- QEMU / KVM
- libvirt
- Vagrant
- Vagrant libvirt 플러그인
- 기타 필수 시스템 패키지

또한 다음 환경 변수를 `~/.bashrc`에 추가합니다.

```bash
export VAGRANT_DEFAULT_PROVIDER=libvirt
export VAGRANT_NO_PARALLEL=yes
```

설치가 완료되면 사용자 그룹 권한과 환경 변수를 적용하기 위해 로그아웃한 후 다시 로그인합니다.

설치 결과를 확인합니다.

```bash
vagrant --version
vagrant plugin list
virsh -c qemu:///system list --all
ls -l /dev/kvm
```

## 6. 프로젝트 저장소 복제

호스트 VM 내부에서 필요한 경우 SSH 키를 생성합니다.

```bash
ssh-keygen -t ed25519
cat ~/.ssh/id_ed25519.pub
```

출력된 공개키를 사용하는 저장소에 따라 GitHub 또는 42 Intra에 등록합니다.

자신의 프로젝트 저장소를 복제합니다.

```bash
git clone <repository-url> ~/iot
cd ~/iot
```

특정 브랜치를 사용해야 하는 경우:

```bash
git switch <branch-name>
```

호스트 VM의 설치 과정은 프로젝트 저장소와 독립적입니다.

단, 프로젝트의 Vagrantfile이 libvirt Provider를 지원하는지 확인해야 합니다.

Vagrant를 사용하는 파트에서는 해당 파트의 디렉토리로 이동한 후 다음 명령어를 실행합니다.

```bash
vagrant up --provider=libvirt
```

## 7. 사용자별 설정 변경

### 7.1. 사용자 이름 변경

기본 사용자 이름은 `daeunki2`입니다.

다른 사용자 이름을 사용하려면 다음 두 파일에 포함된 모든 `daeunki2`를 자신의 사용자 이름으로 변경합니다.

- `create-iot-kvm.sh`
- `preseed.cfg`

사용자 이름, 홈 디렉토리 경로 및 파일 소유권 설정이 서로 일치해야 합니다.

변경은 가상머신을 생성하기 전에 진행합니다.

### 7.2. 하드웨어 자원 변경

물리적인 컴퓨터의 자원에 따라 `create-iot-kvm.sh`의 다음 설정을 변경할 수 있습니다.

```bash
--memory 10240
--vcpus 8
--disk path="$DISK",size=80,format=qcow2,bus=virtio,sparse=yes
```

| 옵션 | 의미 | 단위 |
|---|---|---|
| memory | 가상머신 메모리 | MiB |
| vcpus | 가상 CPU 개수 | 개 |
| size | 가상 디스크 용량 | GiB |

현재 설정은 P1, P2, P3 및 Bonus의 기본 실행 환경에서 테스트되었습니다.

특히 Bonus에서는 GitLab을 실행하기 때문에 메모리 할당량을 줄이면 정상적으로 작동하지 않을 수 있습니다.

### 7.3. 프로젝트 저장소 변경

다른 Git 저장소를 사용하더라도 호스트 VM 설치 스크립트를 수정할 필요는 없습니다.

호스트 VM 내부에서 원하는 저장소를 복제하면 됩니다.

다만 프로젝트에 따라 다음 항목은 과제 코드에서 별도로 변경해야 할 수 있습니다.

- Vagrantfile의 가상머신 이름
- 가상머신의 IP 주소
- Vagrant Provider
- Argo CD가 참조하는 Git 저장소 주소
- 프로젝트별 환경 변수 및 경로

호스트 VM 설치 환경과 프로젝트 설정은 별도로 관리합니다.

## 8. 가상머신 관리

다음 명령어는 물리적인 학교 PC에서 실행합니다.

### 가상머신 목록 확인

```bash
virsh -c qemu:///session list --all
```

### 가상머신 시작

```bash
virsh -c qemu:///session start iot-kvm
```

### 가상머신 화면 열기

```bash
virt-viewer -c qemu:///session iot-kvm
```

### 가상머신 종료

```bash
virsh -c qemu:///session shutdown iot-kvm
```

또는 호스트 VM 내부에서 다음 명령어를 실행합니다.

```bash
sudo poweroff
```

가상머신을 정상적으로 종료해도 설치된 프로그램, 설정 파일 및 프로젝트 데이터는 삭제되지 않습니다.

다음 사용 시 가상머신을 다시 시작하면 기존 환경을 그대로 사용할 수 있습니다.

## 9. 주의사항

- `create-iot-kvm.sh`는 물리적인 학교 PC에서 실행합니다.
- `setup-iot-host.sh`는 호스트 VM 내부에서 실행합니다.
- `setup-iot-host.sh`는 root가 아닌 일반 사용자로 실행합니다.
- Docker, K3d, kubectl 및 Argo CD는 각 프로젝트의 설치 스크립트를 통해 별도로 설치합니다.
- 가상 디스크는 `create-iot-kvm.sh`와 동일한 디렉토리에 생성됩니다.
- 생성된 QCOW2 가상 디스크와 SSH 개인키는 Git 저장소에 업로드하지 않습니다.
- 다른 학교 PC로 이동할 경우 libvirt에 가상머신 등록 정보가 유지되는지 확인해야 합니다.
- 현재 환경은 libvirt 기반 프로젝트에서 테스트되었으며, 다른 Provider를 사용하는 프로젝트와의 호환성은 별도로 확인해야 합니다.

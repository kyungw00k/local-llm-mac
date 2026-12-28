<div align="center">

# local-llm-mac

Apple Silicon Mac에서 Qwen4-35B-A3B를 로그인할 때마다 자동으로 띄우는 로컬 LLM 서버

[시작하기](#시작하기) | [사용법](#사용법) | [운영](#운영) | [설정](#설정) | [제거](#제거)

</div>

- 빈 Mac에서 `./install.sh` 한 번으로 Homebrew, 엔진, 모델, 데몬 등록까지 처리
- 엔진: [Splash](https://github.com/incoai/splash)
- 모델: [Qwen4-35B-A3B](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF) 4-bit(`UD-Q4_K_M`), 텍스트와 이미지, PDF 입력
- 한국어 답변에 한자가 섞이는 문제를 줄이는 [LoRA](https://huggingface.co/LPFchan/Qwen4-35B-A3B-Multilingual-Fix-LoRA) 포함
- OpenAI 호환 API: `http://127.0.0.1:8100/v1`

> [!IMPORTANT]
> - API 키 위치: `~/.config/splash/api-key`, 설치할 때 Mac마다 새로 생성
> - 키 파일은 공유하거나 저장소에 커밋 금지
> - 서버는 `127.0.0.1`에만 열림, 다른 기기에서는 접속 불가

## 시작하기

### 필요한 것

| 항목 | 조건 |
|---|---|
| Mac | Apple Silicon |
| macOS | 26.4 이상 |
| 메모리 | 32GB 이상(36GB에서 사용 확인) |
| 디스크 여유 | 55GB 이상(모델 37GB, 캐시 최대 16GB) |
| 계정 | 관리자 권한(Homebrew 설치용) |

### 설치

받은 폴더에서 실행

```bash
./install.sh
```

실행 순서: 환경 확인 → Homebrew → Splash → API 키와 LoRA → `~/.local-llm`에 파일 복사 → 모델 다운로드 → 데몬 등록 → 응답 확인

- 다운로드가 끊긴 경우: `./install.sh` 다시 실행
- 다시 실행해도 기존 API 키 유지, 떠 있던 데몬은 재시작

- 데몬은 `~/.local-llm`의 파일만 사용, 받은 폴더는 설치 뒤 삭제 가능

## 사용법

### API 호출

```bash
curl http://127.0.0.1:8100/v1/chat/completions \
  -H "Authorization: Bearer $(cat ~/.config/splash/api-key)" \
  -H "Content-Type: application/json" \
  -d '{
    "model": "unsloth/Qwen4-35B-A3B-GGUF:UD-Q4_K_M",
    "messages": [{"role": "user", "content": "안녕, 한 문장으로 답해줘"}]
  }'
```

### 앱과 코딩 에이전트 연결

| 항목 | 값 |
|---|---|
| Base URL | `http://127.0.0.1:8100/v1` |
| API 키 | `~/.config/splash/api-key`의 내용 |
| 모델 | `unsloth/Qwen4-35B-A3B-GGUF:UD-Q4_K_M` |
| 추론 강도 | `low`, `high`(기본), `xhigh` |

Splash가 연결을 지원하는 에이전트: `claude`, `opencode`, `codex`, `hermes`, `pi`(에이전트는 따로 설치)

```bash
SPLASH_API_KEY=$(cat ~/.config/splash/api-key) splash opencode --port 8100
```

> [!TIP]
> 브라우저 채팅 화면: <http://127.0.0.1:8100>

## 운영

| 할 일 | 명령 |
|---|---|
| 준비 확인 | `curl http://127.0.0.1:8100/ready` |
| 로그 | `tail -f ~/Library/Logs/local-llm.log` |
| 재시작 | `launchctl kickstart -k gui/$(id -u)/local.llm` |
| 중지 | `launchctl bootout gui/$(id -u)/local.llm` |
| 다시 시작 | `launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/local.llm.plist` |

- 중지해도 다음 로그인 때 다시 실행
- 비정상 종료 시 자동 재시작
- 10분 동안 요청이 없으면 모델을 메모리에서 내림, 다음 요청 때 다시 올리느라 첫 응답 지연

### 문제 해결

| 증상 | 확인할 것 |
|---|---|
| 8100 포트 사용 중 | 설치 화면에 표시된 프로세스 종료 후 다시 실행 |
| `401` 응답 | `Authorization: Bearer` 헤더와 키 파일 내용 |
| 데몬이 준비되지 않음 | `~/Library/Logs/local-llm.log` |
| 메모리 부족, 느려짐 | 다른 앱 종료, `~/.local-llm/serve.sh`의 `--max-memory` |

## 설정

`~/.local-llm/serve.sh`의 옵션 수정 후 재시작, 전체 옵션은 `splash serve --help`

| 옵션 | 값 | 의미 |
|---|---|---|
| `--max-memory` | `20G` | GPU 메모리 상한 |
| `--idle-release` | `10m` | 유휴 시 모델을 내리는 시간 |
| `--max-concurrent-requests` | `2` | 동시에 처리하는 요청 수 |
| `--max-cache-disk` | `16G` | SSD 캐시 상한 |
| `--max-cache-disk-writes` | `50G` | SSD 캐시의 하루 쓰기 상한 |
| `--offline` | | 받아 둔 모델만 사용, Hugging Face 접속 안 함 |

> [!NOTE]
> - `--model`을 바꾼 경우 재시작 대신 `~/.local-llm/install.sh` 실행: `--offline` 상태에서는 새 모델을 받지 못함
> - LoRA는 Qwen4-35B-A3B 전용이라 다른 모델에서는 `--lora` 제거
> - 포트를 바꾸는 경우 `~/.local-llm`의 `serve.sh`와 `install.sh`에서 `8100`을 함께 수정한 뒤 `~/.local-llm/install.sh` 실행
> - 받은 폴더의 `install.sh`를 다시 실행하면 `serve.sh`를 덮어씀, 고친 내용은 `serve.sh.bak`에 보관

### 파일

설치 뒤 위치: `~/.local-llm`

| 파일 | 역할 |
|---|---|
| `install.sh` | 설치와 데몬 등록 |
| `serve.sh` | 서버 실행 옵션, 데몬이 실행하는 파일 |
| `local.llm.plist` | launchd 설정 틀, 경로는 설치할 때 채움 |

## 제거

```bash
launchctl bootout gui/$(id -u)/local.llm
rm ~/Library/LaunchAgents/local.llm.plist
rm -r ~/.local-llm
brew uninstall splash
```

모델과 키까지 지우는 경우(약 37GB 확보)

```bash
rm -r ~/.cache/huggingface/hub/models--unsloth--Qwen4-35B-A3B-GGUF
rm -r ~/.cache/huggingface/hub/models--incoai--Qwen4-35B-A3B-DFlash2
rm -r ~/.config/splash ~/Library/Application\ Support/Splash
```

> [!WARNING]
> 다른 용도로도 Splash를 쓰고 있다면 마지막 줄은 실행 금지: 키와 다른 모델 설정까지 삭제

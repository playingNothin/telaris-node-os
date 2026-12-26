# Telaris Node OS — Validação e testes

> Versão 0.1.12-alpha. Este documento distingue claramente o que foi
> **testado e verificado**, o que foi **testado em máquina virtual**, o que foi
> **construído mas não testado fisicamente** e o que está **não testado**.

## 1. Resumo

| Categoria | Resultado |
|---|---|
| Build reproduzível (kernel, initramfs, rootfs, ISO) | ✅ concluído |
| Checks estáticos (`tests/check-scripts.sh`) | ✅ todos passam |
| Smoke test em QEMU — live ISO + instalação + boot do disco (BIOS) | ✅ 20/20 (ver §3) |
| Teste UEFI em QEMU (OVMF) — live, instalação e boot do disco | ✅ 5/5 (`tests/qemu-uefi.py`) |
| Boot no estilo USB (ISO gravada como disco, layout do `dd`) | ✅ validado em QEMU |
| Pipeline de display (master: Xvfb+ffmpeg; receptor C/SDL2) | ✅ testado no host (`Xvfb` + `x11grab` → receptor → 20 quadros decodificados) |
| Validação física no LG 22V240 | ❌ **não realizada** (equipamento não disponível nesta fase) |
| VA-API (decodificação acelerada) | ⚠️ construído (drivers no rootfs); receptor usa decodificação em software |
| UEFI real do LG | ⚠️ construído (GRUB UEFI + ISO híbrida); não testado no firmware do LG |

## 2. Matriz de aceitação (seção 15 da especificação)

Legenda: **VM** = verificado em QEMU; **HW** = precisa de validação no LG;
**N/T** = não testado.

### Boot
| Critério | Status | Evidência |
|---|---|---|
| Kernel carrega | ✅ VM | `uname -r` → `6.12.123` no console serial |
| Initramfs inicia | ✅ VM | mensagens `TELARIS: initramfs ...` na serial |
| Hardware detectado | ✅ VM / ⚠️ HW | CPU/RAM/nproc no VM; GPU/Ethernet reais no LG: **a medir** |
| Rede disponível | ✅ VM | DHCP em eth0 (10.0.2.15) |
| Worker inicia automaticamente | ✅ VM | `rc-service distccd status` → running |
| Initramfs troca para o root | ✅ VM | `switch_root` → OpenRC 0.64.3 |

### Memória
| Critério | Status | Evidência |
|---|---|---|
| Kernel reconhece a RAM | ✅ VM | `MemTotal` ≈ 1024 MB (VM `-m 1024`) |
| Monitoração reporta valores corretos | ✅ VM | `metrics.json` com `mem_total_kb`, `mem_available_kb` |
| Tarefas alocam RAM local | ✅ VM | job runner local, cgroup `memory.max` |
| Sem desktop consumindo recursos | ✅ | rootfs sem X/Wayland/desktop |
| RAM real do LG (8 GB reportados) | ⚠️ HW | `telaris-node metrics` no equipamento |

### CPU
| Critério | Status | Evidência |
|---|---|---|
| Todos os núcleos detectados | ✅ VM | `nproc` == 2 (VM `-smp 2`) |
| Múltiplas tarefas em paralelo | ✅ VM | jobs + distccd disponível |
| Utilização observável remotamente | ✅ | `telaris-metrics` (JSON com `cpu_usage_pct`) |
| Limites térmicos aceitáveis | ⚠️ HW | `temps_c` no LG físico |

### Network Display
| Critério | Status | Evidência |
|---|---|---|
| Master reconhece display estendido independente | ✅ host | `telaris-display-master start` → `Xvfb :100` (1920×1080), `run` usa `DISPLAY=:100` |
| LG exibe a área adicional | ❌ HW | requer o LG |
| Imagem transmitida por Ethernet | ✅ host | pipeline `x11grab → libx264 → mpegts → TCP → decodificação` validado |
| Display operacional durante carga | ❌ HW | teste simultâneo no LG |
| Receptor decodifica e apresenta | ✅ host | 20 quadros em `SDL_VIDEODRIVER=x11` (Xvfb) |
| Decodificação em KMSDRM (console) | ❌ HW | depende do driver i915 no LG |

### Compute Worker
| Critério | Status | Evidência |
|---|---|---|
| Master submete tarefa | ✅ VM | `telaris-job run -- ...` |
| LG executa localmente | ✅ VM | `output.log` com `hello-telaris` |
| Logs e resultados retornam | ✅ VM | `telaris-job logs` / arquivo de saída |
| Cancelamento funciona | ✅ VM | `telaris-job cancel` → `exit=143` |
| Compatibilidade de toolchain | ⚠️ | `apk add gcc g++` no nó; comparar versões no LG |
| distccd funcional | ✅ VM | serviço running após correção do init |
| distcc ponta a ponta (master→nó) | ⚠️ HW | testar com `distcc` real no LG |

### Operação simultânea
| Critério | Status | Evidência |
|---|---|---|
| Display + Worker concorrentes | ❌ HW | requer o LG |
| Estabilidade do display sob build | ❌ HW | requer o LG |
| Adaptação de CPU/RAM | ⚠️ | cgroup/limits implementados; medir no LG |

## 3. Smoke test em QEMU (o que roda em `tests/qemu-smoke.py`)

Ambiente: QEMU 8.2.2 + KVM, BIOS legado (SeaBIOS), 1024 MB RAM, 2 vCPUs,
disco virtual de 4 GB (`/dev/vda`), rede user-mode (virtio-net) e console
serial (`ttyS0`, autologin root).

**Fase 1 — ISO live**

| # | Verificação | Resultado |
|---|---|---|
| 1 | arquivo de versão | PASS |
| 2 | kernel 6.12.123 | PASS |
| 3 | 2 threads de CPU | PASS |
| 4 | memória reconhecida (~1024 MB) | PASS |
| 5 | distccd em execução | PASS |
| 6 | telaris-metrics em execução | PASS |
| 7 | JSON de métricas | PASS |
| 8 | cgroup v2 `telaris-jobs` | PASS |
| 9 | submissão de job | PASS |
| 10 | execução local do job | PASS |
| 11 | cancelamento do job | PASS |
| 12 | DHCP na Ethernet | PASS |
| 13 | `telaris-install --disk /dev/vda --yes` | PASS |

**Fase 2 — sistema instalado (boot do /dev/vda)**

| # | Verificação | Resultado |
|---|---|---|
| 14 | marcador de instalação | PASS |
| 15 | hostname `telaris-test` | PASS |
| 16 | `root=UUID=` na linha de comando | PASS |
| 17 | raiz em `/dev/vda` | PASS |
| 18 | sshd em execução | PASS |
| 19 | distccd em execução | PASS |
| 20 | arquivos de boot (`vmlinuz`, `initramfs`) | PASS |

> O teste completo (20 verificações) passou na execução final; os registros
> de log ficam em `/tmp/telaris-smoke/phase{1,2}-serial.log` (execução de
> 2026-12-26, QEMU 8.2.2 + KVM).

### 3.1 UEFI (OVMF) — `tests/qemu-uefi.py`

| # | Verificação | Resultado |
|---|---|---|
| 1 | sistema live em modo UEFI (`/sys/firmware/efi`) | PASS |
| 2 | `telaris-install` em UEFI (inclui `grub-install x86_64-efi`) | PASS |
| 3 | disco instalado inicia sob UEFI | PASS |
| 4 | sistema instalado em modo UEFI | PASS |
| 5 | `EFI/BOOT/BOOTX64.EFI` (caminho removível) presente | PASS |

### 3.2 Boot no estilo USB (ISO como disco)

A ISO foi gravada como disco virtual (`-drive if=virtio`, como um pendrive
com `dd`) e iniciada: o sistema subiu, `cat /etc/telaris/version` devolveu
`0.1.12-alpha` e `lsblk` mostrou `vda 192.1M TELARIS_LIVE` (partições
isohybrid `vda1..`). Esse é o mesmo layout do pendrive gravado com `dd`.

## 4. Teste do pipeline de display (host)

- `Xvfb :99` (1280×720) + `ffmpeg -f x11grab … -c:v libx264 -f mpegts -listen 1 tcp://127.0.0.1:5000`
- receptor C compilado (glibc, libs do host) com `SDL_VIDEODRIVER=x11`
- resultado: `telaris-display-recv: 20 frames, 3.4 fps, …` (quadros
  decodificados e apresentados; execução encerrada por timeout).

Também foi validado no host o script `telaris-display-master`:
`start` → `status` (encoder running, porta 5000) → `run` (`DISPLAY=:100`) →
`stop`.

## 5. O que ainda precisa ser medido no LG físico

Ver `06-descoberta-hardware.md` e a lista abaixo (ordem sugerida):

1. `sh scripts/hardware-discovery.sh -o /root/hardware-report.txt` no LG.
2. Confirmar modo de firmware (UEFI/BIOS) e boot pelo pendrive.
3. Confirmar driver i915 + `/dev/dri/card0` + tela 1920×1080.
4. Confirmar Ethernet (driver, link, IP) e SSH do master.
5. Rodar o receptor no console (`telaris-node display set-host <ip>`) e
   ver a imagem na tela.
6. `telaris-node submit --cpus 2 -- sh -c 'stress-ng --cpu 2 --timeout 20'`
   e observar `telaris-node metrics` (CPU, temp) durante o display.
7. `distcc` real: `eval "$(telaris-node distcc-env)"` e compilar um projeto.
8. Medir RAM real (`MemTotal`) e temperatura em idle/carga.
9. Opcional: `vainfo` para VA-API.

## 6. Limitações e riscos conhecidos

- Nenhuma validação física no LG 22V240 nesta fase.
- Kernel monolítico de ~12 MB: drivers embutidos cobrem Intel (GPU) e
  Intel/Realtek (NIC). GPU AMD/NVIDIA exigiria recompilar o kernel.
- O receptor usa decodificação H.264 em software; VA-API está instalado mas
  não integrado ao receptor.
- O display é uma tela virtual independente (Xvfb :100), não um monitor
  "arrastável" no layout do X11.
- O UEFI foi validado em VM (OVMF); o firmware UEFI do LG 22V240 ainda não.
- O boot a partir de pendrive foi validado em QEMU com a ISO gravada no
  layout do `dd` (isohybrid); falta o teste no hardware.

## 7. Como reproduzir

```bash
./tests/check-scripts.sh
./scripts/build-all.sh
python3 tests/qemu-smoke.py --timeout 240
```

No CI (`.github/workflows/build.yml`) os mesmos passos rodam em
`ubuntu-24.04` a cada push, push de tag `v*` e pull request.

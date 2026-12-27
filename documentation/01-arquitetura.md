# Telaris Node OS — Arquitetura técnica

> Versão 0.1.13-alpha · alvo: LG 22V240 All-in-One (2016) · master: Linux Mint

Este documento descreve as decisões de arquitetura do Telaris Node OS, o que
foi avaliado, o que foi escolhido e por quê.

## 1. Objetivo

Transformar o LG 22V240 em um nó Linux dedicado que, ao mesmo tempo:

1. funciona como **monitor estendido real** (segundo desktop) para o PC com
   Linux Mint;
2. executa **trabalho computacional** na própria CPU/RAM (compilação
   distribuída e jobs arbitrários);
3. **não depende** de uma instalação de desktop no LG: inicia direto no seu
   kernel + initramfs + userspace mínimo.

Ambas as funções são obrigatórias e precisam operar simultaneamente, com
prioridade para o display (ver seção 7).

## 2. Visão geral

```
┌──────────────────────── Linux Mint (MASTER) ────────────────────────┐
│  GPU do master renderiza os aplicativos                            │
│  Xvfb :100 (1920x1080x24) ── x11grab ── ffmpeg ── H.264/MPEG-TS    │
│                                   TCP :5000 (listener)             │
│  distcc client · telaris-node CLI (ssh) · telaris-display-master   │
└───────────────────────────────┬─────────────────────────────────────┘
                       Ethernet (LAN)
┌───────────────────────────────┴─────────────────────────────────────┐
│                      LG 22V240 (NODE) — Telaris Node OS             │
│  GRUB → kernel 6.12 LTS (monolítico) → initramfs (BusyBox)         │
│      → switch_root → Alpine minirootfs (OpenRC)                     │
│  telaris-display-recv (C + FFmpeg + SDL2/KMSDRM) ← TCP :5000       │
│  distccd (:3632) · telaris-job (cgroups) · telaris-metrics (JSON)   │
│  sshd (:22, somente chave) · telaris-recovery                       │
└─────────────────────────────────────────────────────────────────────┘
```

## 3. Decisões de arquitetura

### 3.1 Base do sistema operacional

| Candidata | Prós | Contras | Decisão |
|---|---|---|---|
| **Buildroot** | gera imagem mínima e reproduzível | sem gerenciador de pacotes no alvo; atualizar exigiria reconstruir; empacotar ffmpeg/SDL2/GRUB dá trabalho | não escolhida |
| **Alpine Linux** | ~5 MB, musl, BusyBox, OpenRC leve, repositórios com ffmpeg/SDL2/distcc/vaapi/grub, `apk` no alvo para manutenção | base musl | **escolhida** |
| Debian Minimal | familiar, systemd | ~500 MB, systemd pesado para um nó | não escolhida |
| Yocto | controle total | complexo demais para o objetivo, curva de aprendizado alta | não escolhida |

**Escolha: Alpine Linux 3.25** (minirootfs x86_64) como userspace.
Justificativa: menor consumo de RAM/CPU entre as opções com gerenciador de
pacotes, ferramentas prontas (fdmpeg com h264, SDL2 com KMSDRM, distcc,
OpenRC), atualização simples via `apk` e manutenção fácil.

O kernel e o initramfs são próprios (não usamos o initramfs do Alpine).

### 3.2 Boot: GRUB + kernel + initramfs

- **GRUB** (BIOS e UEFI) — instalado no disco com três entradas: normal,
  recuperação (`telaris.recovery=1`) e console de diagnóstico
  (`telaris.shell=1`). O ISO é híbrido (El Torito BIOS + UEFI).
- **Kernel Linux 6.12.123 LTS** — configurado com `x86_64_defconfig` +
  fragmento (`kernel/config.fragment`) e resolvido em `kernel/config.telaris`.
  É **monolítico** (`CONFIG_MODULES=n`): todos os drivers necessários são
  embutidos, então o initramfs não precisa de árvore de módulos.
  Habilitados: `i915` (GPU Intel), `simpledrm`/`bochs`/`virtio-gpu` (QEMU),
  `e1000/e1000e/igb/r8169/8139` (Ethernet), `sata_ahci`/`nvme`/`usb-storage`,
  `ext4/vfat/iso9660/squashfs/overlayfs`, USB xHCI/EHCI/UHCI, cgroups v2
  (`CGROUPS`, `MEMCG`, `CPUSETS`, `BLK_CGROUP`), `SECCOMP`, namespaces,
  cpufreq + `schedutil`, thermal (`X86_PKG_TEMP_THERMAL`, `SENSORS_CORETEMP`),
  `SERIAL_8250_CONSOLE`.
  Desligados por serem inúteis no nó: som (`SOUND/SND`), Wi-Fi
  (`WLAN/CFG80211/MAC80211`), suporte multimídia e os demais fabricantes de
  NIC (mantidos apenas Intel e Realtek).
- **Initramfs** (`/init` em BusyBox estático, ~640 KB):
  1. monta `/proc`, `/sys`, `/dev`, `/run`, `/tmp` e **cgroup2**;
  2. lê a linha de comando (`root=UUID=`, `telaris.live=1`,
     `telaris.recovery=1`, `telaris.shell=1`);
  3. modo instalado: acha o dispositivo por UUID/LABEL, monta o ext4 e faz
     `switch_root /newroot /sbin/init`;
  4. modo live (ISO): acha o disco com rótulo `TELARIS_LIVE`, monta o ISO,
     monta o `squashfs` como `lowerdir` e cria um `overlay` em tmpfs; deixa o
     ISO disponível em `/media/cdrom` para o instalador;
  5. em falha, abre um shell de diagnóstico.

### 3.3 Espaço de usuário (rootfs Alpine)

Pacotes principais: `alpine-base` (BusyBox + OpenRC), `openssh`, `distcc`,
`ffmpeg`, `ffmpeg-libs`, `sdl2`, `libva-intel-driver`, `intel-media-driver`,
`mesa-gbm`, `e2fsprogs`, `util-linux`, `parted`, `dosfstools`, `grub`,
`grub-efi`, `grub-bios`, `rsync`, `curl`, `ifupdown-ng`, `iproute2`,
`pciutils`, `shadow`.

Serviços (OpenRC):

| Serviço | Runlevel | Função |
|---|---|---|
| `telaris-tweaks` | boot | cgroup2, sysctl, marca de recuperação, descoberta da NIC |
| `networking` | boot | ifupdown-ng (`/etc/network/interfaces`) |
| `sshd` | default | SSH somente por chave (`PermitRootLogin prohibit-password`) |
| `distccd` | default | worker de compilação (porta 3632, `nice 10`) |
| `telaris-metrics` | default | loop que escreve `/run/telaris/metrics.json` a cada 5 s |
| `telaris-display` | default | receptor de vídeo (só sobe se `TELARIS_DISPLAY_HOST` existir) |

Console: `tty1` com autologin root (console de diagnóstico), `tty2` login,
`ttyS0` console serial (testes em VM).

### 3.4 Network Display

**No master (Linux Mint, X11):**

- `telaris-display-master` inicia `Xvfb :100 -screen 0 1920x1080x24` — uma
  tela X **independente** — e opcionalmente um WM (`openbox`).
- `ffmpeg -f x11grab -video_size 1920x1080 -framerate 30 -i :100` codifica
  H.264 (`libx264 -preset ultrafast -tune zerolatency`, ou `h264_vaapi` se
  houver GPU) e serve MPEG-TS em `tcp://0.0.0.0:5000` (`-listen 1`).
- Um laço reinicia o listener após cada desconexão do cliente.
- Aplicativos vão para a tela estendida com `telaris-display-master run ...`
  (`DISPLAY=:100`).

**No nó (LG):**

- `telaris-display-recv` (C, ~400 linhas): abre `tcp://master:5000` com
  libavformat, decodifica H.264 com libavcodec (low-delay, multithread),
  converte com libswscale (YUV420P→BGRA) e apresenta em tela cheia via SDL2.
- Sem X/Wayland, o wrapper exporta `SDL_VIDEODRIVER=kmsdrm` — o SDL2 usa
  DRM/KMS direto no framebuffer do console (i915).
- Reconexão automática; logs em `/var/log/telaris/display.log`.

**Por que não VNC/xpra/deskreen/moonlight?** VNC não é indicado para
full-motion vídeo (compressão fraca); xpra exige Python/GTK no nó; deskreen é
Electron (pesado) e espelha a tela; Moonlight/Sunshine exige GL e stack
gráfica completa no cliente. A combinação Xvfb + ffmpeg + receptor SDL2/KMS
usa componentes maduros, é leve no nó (sem servidor gráfico) e é um
**verdadeiro desktop estendido** (tela virtual independente).

### 3.5 Compute Worker

- **distccd** (Alpine, porta 3632): compilação distribuída.
  `--jobs $(nproc)`, `--nice 10`, `--allow` restrito às redes locais.
- **telaris-job**: executa comandos arbitrários com:
  - diretório de trabalho e log por job (`/var/lib/telaris/jobs/<id>/`);
  - limites por cgroup v2 (`cpu.max`, `memory.max` em
    `/sys/fs/cgroup/telaris-jobs/<id>`);
  - `timeout` opcional; código de saída em `exit`;
  - cancelamento pelo grupo de processos (`setsid`) + `cgroup.kill`;
  - consulta de status/logs e coleta da pasta de artefatos.
- **telaris-node** (master, bash): CLI via SSH (chave) com `status`,
  `metrics`, `specs`, `submit`, `jobs`, `job-*`, `put/get`, `display`,
  `distcc-env`, `reboot/shutdown`.

### 3.6 Gerenciamento de recursos

- Prioridade do display: `distccd` roda com `nice 10`; jobs podem receber
  `--cpus N`/`--mem MB`; o `telaris-metrics` reporta CPU/RAM/temperatura.
- Sem ambiente gráfico no nó: nenhum serviço de desktop consome memória.
- `vm.swappiness=10`; CPU governor `schedutil` (dinâmico); térmicas via
  `x86_pkg_temp_thermal` + `coretemp`.
- Nada mantém a CPU artificialmente em 100%: os jobs só usam o que pedem.

### 3.7 Instalador e ISO

- `scripts/build-all.sh`: chroot Alpine (criado por `prepare-chroot.sh` via
  `unshare -r` quando não-root, ou direto como root) → rootfs → kernel →
  initramfs → ISO.
- `build-iso.sh`: `grub-mkrescue` (BIOS + UEFI), rótulo `TELARIS_LIVE`,
  contendo `/boot/vmlinuz-linux`, `/boot/initramfs-linux.img`,
  `/live/rootfs.squashfs` e `grub.cfg` (3 entradas).
- `installer/telaris-install` (roda no live): GPT (bios_boot 1 MB + ESP
  512 MB + root ext4), `rsync` do squashfs, fstab por UUID, hostname,
  `telaris.conf`, `authorized_keys`, GRUB para BIOS e UEFI (`--no-nvram` +
  `--removable`), backup da tabela de partições, confirmação explícita.

### 3.8 Repositório / CI

- Estrutura: `boot/ kernel/ initramfs/ rootfs/ display/ compute/ network/
  config/ scripts/ installer/ documentation/ tests/ .github/workflows/`.
- `.github/workflows/build.yml`: checks estáticos → build completo →
  checksums → smoke test em QEMU (live + instalado) → artefatos → release
  (em tag `v*`, pré-release).
- Versão: `VERSION` (semver, atualmente `0.1.13-alpha`).

## 4. Fluxo de boot (instalado)

1. UEFI/BIOS → GRUB → `vmlinuz-linux root=UUID=... ro console=tty0`
2. kernel (monolítico) → `/init` (initramfs BusyBox)
3. monta cgroup2, monta root ext4 → `switch_root` → `/sbin/init` (OpenRC)
4. `telaris-tweaks` (boot) → `networking` (DHCP/estático)
5. `sshd`, `distccd`, `telaris-metrics`, `telaris-display` (se configurado)
6. `agetty` no tty1 (autologin root), tty2, ttyS0

## 5. Fluxo do display

```
master:  app → Xvfb :100 → x11grab → libx264 → mpegts → TCP 5000
node:    tcp → avformat (mpegts) → avcodec (h264) → sws (BGRA) →
         SDL2 texture → KMSDRM (tela cheia)
```

Latência esperada em LAN gigabit (x264 ultrafast/zerolatency): ~30–80 ms;
com VA-API, menor. O oscilador de reconexão reconecta em 1 s.

## 6. Limitações conhecidas desta versão

- Não validado fisicamente no LG 22V240 (ver `05-validacao-e-testes.md`).
- O receptor decodifica em software (libavcodec); VA-API está instalado no
  rootfs mas o receptor ainda não usa `hwaccel` diretamente.
- O display é uma tela virtual independente (Xvfb) — não é um monitor
  "arrastável" fisicamente ao lado da tela principal no X11.
- O kernel monolítico tem ~12 MB e suporta apenas hardware Intel/Realtek de
  rede e GPU Intel (adequado ao LG; para outras GPUs é preciso ajustar o
  fragmento).
- `telaris-install` exige o ambiente live (ISO) — não instala a partir de um
  sistema já instalado em outro disco.

## 7. Prioridades de recurso

| Componente | Prioridade | Como é garantido |
|---|---|---|
| Kernel/serviços essenciais | obrigatória | cgroup v2 + initramfs mínimo |
| Rede | alta | `networking` no boot; serviços dependem de `net` |
| Recepção de display | alta | `telaris-display` com prioridade normal; receptor leve |
| Decodificação de vídeo | alta | software (libavcodec) multithread |
| Compute worker | dinâmica | `nice 10` no distccd; cgroup `cpu.max`/`memory.max` por job |
| Monitoração | baixa | loop de 5 s |
| Console de diagnóstico | sob demanda | tty1/ttyS0 |

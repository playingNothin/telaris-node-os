# Telaris Node OS v0.1.10-alpha — experimental

## Mudanças desde 0.1.10-alpha

- **Kernel: suporte a firmware comprimido** — `CONFIG_FW_LOADER_COMPRESS`,
  `_ZSTD` e `_XZ`. Os pacotes `linux-firmware-*` do Alpine distribuem os
  arquivos como `.fw.zst`; sem isso o kernel não achava o
  `rtl8168f-1.fw` e a Ethernet do LG ficava sem firmware.
- **Persistência opcional no pendrive** — partição `TELARIS_PERSIST` (ext4)
  é detectada pelo initramfs e usada como overlay persistente (configurações
  e logs sobrevivem ao reboot).
- **Log de boot** em `/var/log/telaris/dmesg-boot.log` (persistido quando
  `TELARIS_PERSIST` existe).

# Telaris Node OS v0.1.1-alpha — experimental

## Mudanças desde 0.1.0-alpha

- **Firmware Realtek (r8169) e Intel i915** incluídos no rootfs e no initramfs
  (`linux-firmware-rtl_nic`, `linux-firmware-i915`) — resolve o erro
  `Unable to load firmware rtl_nic/rtl8168f-1.fw (-2)` que deixava a Ethernet
  do LG sem funcionar.
- **Configuração do master embutida** no sistema live: chave SSH pública do
  master em `/etc/telaris/authorized_keys` e
  `TELARIS_DISPLAY_HOST="192.168.0.25"` em `/etc/telaris/telaris.conf`.
- **Modo portátil**: o instalador não abre mais automaticamente no tty1 do
  live; apenas mostra uma dica (instalar continua sendo `telaris-install`).
- **avahi/mDNS** no nó (hostname `telaris-node` → `telaris-node.local`),
  com `dbus` habilitado.

**Sistema operacional leve para o LG 22V240 All-in-One**: monitor estendido
real do Linux Mint + nó de computação na rede local, com Linux próprio
(kernel 6.12 LTS + initramfs BusyBox + Alpine/OpenRC), sem desktop.

> **Status: pré-release experimental.** Validado em máquina virtual (QEMU);
> **não validado fisicamente no LG 22V240**. Não use em produção antes de
> completar a matriz de aceitação de `documentation/05-validacao-e-testes.md`.

## Arquivos desta release

| Arquivo | Descrição |
|---|---|
| `telaris-node-os-0.1.10-alpha-x86_64.iso` | ISO híbrida (BIOS + UEFI): live + instalador |
| `SHA256SUMS` | Checksums SHA-256 dos artefatos |
| `build/out/kernel/bzImage` (artifact) | Kernel Linux 6.12.123 LTS monolítico |
| `build/out/initramfs-linux.img` (artifact) | Initramfs BusyBox (~640 KB) |
| `build/out/rootfs.squashfs` (artifact) | Rootfs Alpine + Telaris (~166 MB) |

Verificação:

```bash
sha256sum -c SHA256SUMS
```

## O que há dentro

- **Kernel** Linux 6.12.123 LTS (`kernel/config.telaris`): i915, e1000/e1000e/
  igb/r8169, AHCI/NVMe, USB, ext4/squashfs/overlayfs, cgroups v2, thermal,
  cpufreq schedutil. Monolítico (sem módulos). Som e Wi-Fi desligados.
- **Initramfs** próprio: boot instalado por UUID; modo live por overlay
  (squashfs + tmpfs); entradas de recuperação e shell de diagnóstico.
- **Rootfs** Alpine 3.25: OpenRC, OpenSSH (só chave), distccd, métricas,
  receptor de display (C + FFmpeg + SDL2/KMSDRM), `telaris-job`,
  `telaris-recovery`, `telaris-install`.
- **Instalador** `telaris-install`: GPT (BIOS boot + ESP + ext4), GRUB
  BIOS+UEFI, backup da tabela de partições, confirmação explícita.
- **Display** `telaris-display-master` (Xvfb :100 + ffmpeg H.264/MPEG-TS
  TCP 5000) e `telaris-display-recv` (decodifica e apresenta em KMSDRM).
- **Compute** `telaris-node` (CLI SSH do master), `telaris-job` (cgroups,
  timeout, logs, cancelamento, artefatos), `distccd` (porta 3632).

## Validado (QEMU, BIOS legado)

- boot da ISO (GRUB → kernel → initramfs → Alpine/OpenRC);
- kernel 6.12.123, detecção de CPU/RAM, cgroup v2;
- serviços: distccd, telaris-metrics, sshd;
- job runner: execução local, log, cancelamento;
- DHCP em interface virtio-net;
- `telaris-install` em disco virtual (GPT + GRUB + cópia);
- boot do sistema instalado a partir do disco.

## Não validado fisicamente (LG 22V240)

- UEFI do LG, menu de boot e Secure Boot;
- GPU Intel i915 e tela 1920×1080 em KMSDRM;
- Ethernet real do LG (driver e link);
- RAM/CPU reais, temperaturas e governador de frequência;
- decodificação VA-API;
- operação simultânea display + compilação.

## Limitações conhecidas

- O receptor decodifica H.264 em software (libavcodec); VA-API está
  instalado no rootfs mas ainda não é usado pelo receptor.
- O display é uma tela virtual independente (Xvfb :100); não é um monitor
  “arrastável” no layout X11.
- Kernel monolítico (~12 MB): suporta GPU Intel e NICs Intel/Realtek;
  outros hardwares exigem ajustar `kernel/config.fragment`.
- `telaris-install` roda apenas no ambiente live (ISO).

## Instalação rápida

1. Grave a ISO em um pendrive:
   `sudo dd if=telaris-node-os-0.1.10-alpha-x86_64.iso of=/dev/sdX bs=4M status=progress conv=fsync`
2. Boot no LG pelo pendrive (F10/F12; Secure Boot desligado).
3. No console live: `telaris-install` (escolhe o disco, confirma, instala).
4. Reinicie, conecte o master e ative o display:
   `telaris-display-master start` (no Mint) e
   `telaris-node display set-host <IP-do-mint>` (no nó).

Guia completo (pt-BR): `documentation/02-guia-instalacao-pt-BR.md`.

## Build e recuperação

- Build reproduzível: `./scripts/build-all.sh` — veja `documentation/07-build.md`.
- Recuperação: entradas de recuperação/diagnóstico no GRUB, `telaris-recovery`,
  backup da tabela de partições — veja `documentation/04-recuperacao.md`.

## Créditos e licenças

MIT (projeto). Upstream mantém suas licenças: Linux (GPL-2.0), Alpine
(MIT/GPL conforme pacote), BusyBox (GPL-2.0), OpenRC (BSD-2), FFmpeg (LGPL/GPL),
SDL2 (zlib), distcc (GPL-2.0), GRUB (GPL-3.0).

# Telaris Node OS — Componentes externos, versões e licenças

O Telaris Node OS reutiliza componentes maduros e mantém suas licenças e
atribuições. Versões fixadas no build (Alpine 3.25.1):

| Componente | Versão | Licença | Papel |
|---|---|---|---|
| Linux kernel | 6.12.123 LTS | GPL-2.0-only | kernel monolítico |
| Alpine Linux (minirootfs) | 3.25.1 | MIT (metapackage) / várias | userspace base (musl) |
| BusyBox | 1.38.0 | GPL-2.0 | initramfs e utilitários |
| OpenRC | 0.64.3 | BSD-2-Clause | init/serviços |
| OpenSSH | 10.6p2 | BSD (OpenSSH) | SSH |
| distcc | 3.4 | GPL-2.0 | compilação distribuída |
| FFmpeg (libs) | 9.1 | LGPL-2.1+/GPL | decodificação H.264 |
| SDL2 | 2.32.10 | zlib | saída de vídeo (KMSDRM) |
| libva / intel-media-driver | — | MIT / BSD | VA-API (Intel) |
| GRUB | 2.16 | GPL-3.0 | bootloader (BIOS/UEFI) |
| e2fsprogs / dosfstools | 1.47 / 4.2 | GPL-2 / GPL-3 | formatação |
| util-linux / parted | — | GPL-2 / GPL-3 | disco/partições |
| rsync | 3.5.2 | GPL-3.0 | cópia de arquivos |
| ifupdown-ng | 0.13.0 | ISC | rede |
| iproute2 / pciutils | — | GPL-2 | rede/diagnóstico |
| Xvfb / ffmpeg (master) | pacotes do Mint | MIT / LGPL | display no master |

## Patching de terceiros

- **Nenhum código de terceiros foi modificado nesta versão.** Todo o código
  original do projeto (scripts, initramfs `/init`, receptor C, job runner,
  CLI, instalador, descoberta de hardware, build) está no repositório sob MIT.
- O kernel é compilado a partir do fonte upstream 6.12.123 **sem patches**;
  apenas a configuração (`kernel/config.telaris`) é do projeto.

## Onde a licença de cada componente está

- No rootfs gerado: `/usr/share/licenses/` (quando o pacote fornece) e os
  arquivos de licença de cada pacote Alpine.
- No repositório: este documento e a declaração em `README.md`.
- Upstream: repositórios oficiais de cada projeto citado acima.

## Toolchain do build

- gcc do Alpine (musl), make, flex, bison, perl, pkgconf, openssl-dev,
  elfutils-dev, ncurses-dev, busybox-static, squashfs-tools, grub, xorriso,
  mtools, ffmpeg-dev, sdl2-dev.

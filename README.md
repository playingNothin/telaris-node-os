# Telaris Node OS

Sistema operacional Linux dedicado e leve para transformar o **LG 22V240
All-in-One (2016)** em um nó de computação em rede que funciona,
simultaneamente, como:

1. **Monitor estendido real** (segunda tela) para o PC principal com Linux Mint;
2. **Nó de computação** que usa a própria CPU e RAM para executar tarefas
   (compilação distribuída com distcc, jobs arbitrários, etc.).

O LG inicia direto no seu próprio kernel + initramfs + userspace mínimo
(Alpine Linux / BusyBox / OpenRC), **sem ambiente gráfico convencional**,
com SSH, serviços de métricas, receptor de vídeo e worker de compilação
iniciados automaticamente desde o boot.

> **Status: 0.1.13-alpha (experimental / pré-release).**
> O sistema foi construído, validado em máquina virtual (QEMU) e documentado.
> A validação física no LG 22V240 depende do equipamento e está descrita em
> [documentation/05-validacao-e-testes.md](documentation/05-validacao-e-testes.md).
> Não trate esta versão como estável antes de rodar a matriz de aceitação no
> hardware real.

## Sumário

| Documento | Conteúdo |
|---|---|
| [Guia de instalação (pt-BR)](documentation/02-guia-instalacao-pt-BR.md) | Tutorial completo, passo a passo, do zero ao nó funcionando |
| [Arquitetura](documentation/01-arquitetura.md) | Decisões técnicas, base escolhida, kernel, initramfs, display, worker |
| [Solução de problemas](documentation/03-solucao-de-problemas.md) | Diagnóstico e problemas comuns |
| [Recuperação e rollback](documentation/04-recuperacao.md) | Boot de recuperação, console de diagnóstico, reversão |
| [Validação e testes](documentation/05-validacao-e-testes.md) | Matriz de aceitação, o que foi testado e como |
| [Descoberta de hardware](documentation/06-descoberta-hardware.md) | Como levantar os dados reais do LG 22V240 |
| [Build reproduzível](documentation/07-build.md) | Como recompilar kernel, initramfs, rootfs e ISO |
| [Master Linux Mint](documentation/08-master-linux-mint.md) | Configuração do PC principal |

## Visão geral da arquitetura

```
                    Linux Mint (MASTER)                         LG 22V240 (NODE)
              ┌────────────────────────────┐            ┌───────────────────────────┐
              │ Xvfb :100 (1920x1080)      │  H.264/TS  │ telaris-display-recv      │
              │ ffmpeg x11grab + libx264   ├──TCP:5000──►  SDL2 KMSDRM (tela cheia) │
              │ telaris-display-master     │            │                           │
              └────────────────────────────┘            │ Telaris Node OS           │
              ┌────────────────────────────┐            │  kernel 6.12 LTS (mono)  │
              │ distcc / telaris-node CLI  │──SSH:22────►  initramfs BusyBox       │
              │ telaris-job (remoto)       │            │  Alpine minirootfs+OpenRC │
              └────────────────────────────┘            │  sshd, distccd, metrics   │
                                                        └───────────────────────────┘
```

- **Kernel**: Linux 6.12.123 LTS, configuração enxuta e *monolítica* (sem
  módulos): drivers Intel i915, e1000/e1000e/r8169, AHCI/NVMe, USB, ext4,
  squashfs, overlayfs, cgroups v2, thermal/cpufreq — tudo embutido.
- **Initramfs**: BusyBox estático + `/init` próprio (monta root por UUID ou
  inicializa o modo live por overlay/squashfs a partir do ISO).
- **Rootfs**: Alpine Linux 3.25 (musl, ~200 MB) com OpenRC, SSH, distcc,
  receptor de display (C + FFmpeg + SDL2) e scripts Telaris.
- **Instalador**: ISO híbrida (BIOS + UEFI) live com `telaris-install`,
  que particiona em GPT (BIOS boot + ESP + root ext4), instala o GRUB nos
  dois modos e configura tudo. Nada é apagado sem confirmação explícita.
- **Display**: tela virtual independente (`Xvfb :100`) no master, encoding
  H.264 (libx264 ou VAAPI) em MPEG-TS sobre TCP; receptor decodifica e
  apresenta em tela cheia no console do LG (KMSDRM, sem X/Wayland).
- **Compute**: `distccd` (compilação distribuída) + `telaris-job`
  (execução remota com cgroup v2: cpu.max, memory.max, timeout, logs,
  cancelamento, artefatos), controlado pelo CLI `telaris-node` no master.

## Instalação rápida

```bash
# Na ISO (build/out/telaris-node-os-0.1.13-alpha-x86_64.iso):
# 1) gravar em um pendrive (cuidado: verifique o dispositivo!)
sudo dd if=telaris-node-os-0.1.13-alpha-x86_64.iso of=/dev/sdX bs=4M status=progress conv=fsync

# 2) no LG, boot pela mídia; no console live:
telaris-install            # assistente interativo (escolhe disco, confirma, instala)

# 3) no Linux Mint (master):
cp /caminho/para/telaris-node ~/.local/bin/   # CLI de controle
mkdir -p ~/.config/telaris
cat > ~/.config/telaris/node.conf <<'EOF'
TELARIS_NODE_HOST=192.168.1.50
EOF
ssh-keygen -t ed25519 -f ~/.ssh/telaris_node -N ""
telaris-node exec "cat /etc/telaris/authorized_keys"   # (ou use telaris-install --master-key)
telaris-node status
telaris-display-master start
telaris-node display set-host 192.168.1.10
```

Passo a passo completo: [documentation/02-guia-instalacao-pt-BR.md](documentation/02-guia-instalacao-pt-BR.md).

## Estrutura do repositório

```
boot/          configuração GRUB do ISO
kernel/        fragmento de configuração + config resolvida (config.telaris)
initramfs/     /init (PID 1) e script de construção
rootfs/        overlay do sistema (serviços OpenRC, scripts, configs)
display/       receptor de vídeo (C) + script do master (Xvfb + ffmpeg)
compute/       telaris-job (nó) e telaris-node (master)
network/       rede e descoberta
config/        padrões
scripts/       build (chroot, kernel, rootfs, ISO), descoberta de hardware
installer/     telaris-install (live/ISO)
documentation/ documentação técnica e guia pt-BR
tests/         verificação de scripts, smoke test em QEMU
.github/workflows/  CI: build, testes e release
```

## Licença

MIT — veja [LICENSE](LICENSE). Os componentes de terceiros (Linux, Alpine,
BusyBox, OpenRC, FFmpeg, SDL2, distcc, GRUB) mantêm suas próprias licenças.

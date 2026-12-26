# Telaris Node OS — Guia de instalação (Português do Brasil)

> **Versão:** 0.1.11-alpha (experimental / pré-release)
> **Alvo:** LG 22V240 All-in-One (2016) — PC com Linux Mint como *master*
> **O que você vai obter:** o LG inicia no seu próprio Linux dedicado e passa
> a funcionar como **monitor estendido** do Linux Mint **e** como **nó de
> compilação/computação** na rede local, sem ambiente gráfico tradicional.

Este guia foi escrito para um usuário Linux comum. Todos os comandos estão
explicados. Nada é apagado do LG sem uma confirmação explícita.

---

## Sumário

1. [Pré-requisitos de hardware](#1-pré-requisitos-de-hardware)
2. [Downloads necessários](#2-downloads-necessários)
3. [Backup — antes de qualquer coisa](#3-backup--antes-de-qualquer-coisa)
4. [Preparação da mídia USB](#4-preparação-da-mídia-usb)
5. [Configuração da BIOS/UEFI](#5-configuração-da-biosuefi)
6. [Iniciando pela mídia de instalação](#6-iniciando-pela-mídia-de-instalação)
7. [Verificação de compatibilidade de hardware (teste sem instalar)](#7-verificação-de-compatibilidade-de-hardware-teste-sem-instalar)
8. [Identificação do disco](#8-identificação-do-disco)
9. [Procedimento de instalação](#9-procedimento-de-instalação)
10. [GRUB — instalação e configuração](#10-grub--instalação-e-configuração)
11. [Primeiro boot](#11-primeiro-boot)
12. [Configuração da rede Ethernet](#12-configuração-da-rede-ethernet)
13. [Conexão com o master (Linux Mint)](#13-conexão-com-o-master-linux-mint)
14. [Ativação do Network Display (monitor estendido)](#14-ativação-do-network-display-monitor-estendido)
15. [Ativação do Compute Worker (compilação distribuída)](#15-ativação-do-compute-worker-compilação-distribuída)
16. [Verificação de RAM e CPU disponíveis](#16-verificação-de-ram-e-cpu-disponíveis)
17. [Gerenciamento remoto](#17-gerenciamento-remoto)
18. [Solução de problemas](#18-solução-de-problemas)
19. [Recuperação e rollback](#19-recuperação-e-rollback)

---

## 1. Pré-requisitos de hardware

| Item | Mínimo | Recomendado |
|---|---|---|
| Computador alvo | LG 22V240 (ou outro x86_64 com BIOS/UEFI) | — |
| Memória RAM | 2 GB | 4 GB ou mais (o LG tem 8 GB reportados — confirme) |
| Espaço em disco | 2 GB | 10 GB |
| Rede | 1 porta Ethernet cabeada (100 Mbps+) | Gigabit |
| Pendrive | 4 GB | 8 GB |
| Teclado | USB (para o console do LG) | — |
| PC master | Linux Mint com X11 | mesmo (Cinnamon) |

> **Importante:** não assumimos as especificações do LG 22V240. A seção 7
> mostra como levantar os dados reais (CPU, GPU, RAM, Ethernet, BIOS/UEFI)
> antes de instalar. Anote os resultados: eles confirmam se o kernel do
> Telaris reconhece tudo.

Você também vai precisar, no PC master com Linux Mint:

```bash
sudo apt install xvfb ffmpeg openbox     # display (Xvfb + ffmpeg + WM)
sudo apt install distcc                  # opcional: cliente distcc
```

---

## 2. Downloads necessários

Tudo está na página de releases do projeto:

<https://github.com/playingNothin/telaris-node-os/releases>

Baixe (versão `0.1.11-alpha`):

| Arquivo | Para que serve |
|---|---|
| `telaris-node-os-0.1.11-alpha-x86_64.iso` | Imagem bootável (live + instalador) |
| `SHA256SUMS` | Verificação de integridade |
| `telaris-node` | CLI de controle (roda no master) |
| `telaris-display-master` | Script do display (roda no master) |
| `telaris-job` | Runner de jobs (vai para o nó, já incluído na ISO) |

Verifique a integridade do download (o comando precisa dizer **OK**):

```bash
cd ~/Downloads
sha256sum -c SHA256SUMS
```

Coloque os dois scripts do master no PATH:

```bash
mkdir -p ~/.local/bin
install -m 755 telaris-node telaris-display-master ~/.local/bin/
echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.bashrc
exec bash
```

---

## 3. Backup — antes de qualquer coisa

O instalador grava uma cópia da tabela de partições em `/root/` do ambiente
live, mas **você** deve guardar o que é importante antes de começar.

**3.1. Salve a tabela de partições do disco do LG** (troque `sdX` pelo disco
correto — veja a seção 8 se não souber qual é). Este comando **não apaga
nada**, apenas lê a tabela e salva um arquivo:

```bash
sudo sfdisk --dump /dev/sdX > ~/backup-tabela-particoes-sdX.txt
```

**3.2. Guarde seus arquivos pessoais** (documentos, fotos, etc.) copiando
para um disco externo ou DVD. Se o LG tiver uma instalação antiga que você
quer preservar, use uma ferramenta de imagem (Clonezilla, `dd`) para clonar o
disco inteiro:

```bash
# ATENÇÃO: /dev/sdX = disco do LG; /dev/sdY = disco externo de destino.
# A imagem será o tamanho total do disco (pode ser grande).
sudo dd if=/dev/sdX of=/mnt/externo/lg-backup.img bs=8M status=progress
```

> Sempre verifique **duas vezes** qual é o disco de destino (`lsblk`).
> Escrever em `/dev/sda` quando o certo era `/dev/sdb` é irreversível.

---

## 4. Preparação da mídia USB

> **Atenção:** o comando `dd` apaga **todo** o conteúdo do pendrive.
> Identifique corretamente o dispositivo do pendrive (normalmente
> `/dev/sdb`, `/dev/sdc`…). Vamos confirmar antes.

**4.1. Descubra o dispositivo do pendrive** (insira-o antes):

```bash
lsblk -o NAME,SIZE,MODEL,TRAN,MOUNTPOINTS
```

Procure a linha com `TRAN=usb` e o tamanho aproximado do pendrive (ex.:
`8G /dev/sdb`). Se o pendrive já estiver montado, desmonte suas partições:

```bash
sudo umount /dev/sdb?*     # ajuste o número do dispositivo
```

**4.2. Grave a ISO** (troque `sdX` pelo dispositivo do **pendrive**):

```bash
sudo dd if=~/Downloads/telaris-node-os-0.1.11-alpha-x86_64.iso \
        of=/dev/sdX bs=4M status=progress conv=fsync
sync
```

* O que faz: copia a ISO byte a byte para o pendrive. A ISO é **híbrida**:
  inicia em BIOS legado e em UEFI.
* NÃO use `of=/dev/sdX1` (partição) — é o disco inteiro.

**4.3. Confira** que o pendrive tem o rótulo `TELARIS_LIVE`:

```bash
lsblk -o NAME,LABEL | grep TELARIS
```

---

## 5. Configuração da BIOS/UEFI

1. Ligue o LG e pressione a tecla de setup durante a contagem inicial.
   Em placas LG, as teclas mais comuns são **F2** (setup) e **F10** (menu de
   boot); teste também **F12**.
2. No setup, verifique:
   - **Modo de boot**: deixe **UEFI** se disponível; se o computador for
     apenas BIOS legado, o ISO também funciona.
   - **Secure Boot**: **desligue** (a imagem não é assinada). Em firmwares
     LG antigos a opção pode não existir.
   - **CSM/Legacy**: se estiver em UEFI e o pendrive não aparecer no menu de
     boot, ative o modo "Legacy/CSM" e tente novamente.
   - **Ordem de boot**: coloque o pendrive USB (ou "USB HDD") primeiro para
     este boot. Você vai restaurar a ordem depois.
3. Salve e saia (**F10** normalmente).

> Se depois da instalação a máquina não iniciar sozinha, repita o passo 2 e
> troque a ordem de boot para o disco interno (ou use o menu de boot).

---

## 6. Iniciando pela mídia de instalação

1. Com o pendrive inserido, ligue o LG e escolha o pendrive no menu de boot.
2. O **GRUB** mostra três entradas:

   | Entrada | O que faz |
   |---|---|
   | **Telaris Node OS — live / installer** | Inicia em modo live (padrão em 5 s) |
   | **Telaris Node OS — live (verbose boot log)** | Mesmo, mostrando os logs |
   | **Diagnostic shell (initramfs)** | Shell de emergência antes do sistema |

3. Escolha a primeira. O sistema live inicia em poucos segundos, sem
   interface gráfica. No monitor do LG aparece o console (`tty1`), já com
   login automático do root e uma mensagem do instalador.
4. Se você conectou um cabo de rede com DHCP, o endereço IP aparece em
   `telaris-info` (digite no console).

### 6.1. Modo portátil com persistência (opcional)

O pendrive pode ser usado como **sistema portátil** (sem instalar em disco).
Por padrão o sistema live roda em RAM (as alterações se perdem no reboot).
Para persistir alterações e logs, crie no pendrive uma partição ext4 com o
rótulo `TELARIS_PERSIST` (por exemplo, com o GParted ou `parted`):

```bash
# ATENÇÃO: substitua sdX pelo pendrive e escolha uma região livre do disco
sudo parted /dev/sdX mkpart persistencia ext4 1GiB 100%
sudo mkfs.ext4 -L TELARIS_PERSIST /dev/sdX5
```

No boot seguinte o initramfs detecta a partição, usa-a como camada
persistente (overlay) e grava os logs do boot em
`/var/log/telaris/dmesg-boot.log` e `/var/log/messages`.

> **Este é o teste não destrutivo.** Ao ficar no modo live, nada é gravado
> no disco: você pode abrir o console, testar rede, ver o hardware, etc.
> Só o comando `telaris-install` grava no disco.

---

## 7. Verificação de compatibilidade de hardware (teste sem instalar)

No console do ambiente live (ou em qualquer Linux já instalado no LG), rode:

```bash
sh /caminho/para/scripts/hardware-discovery.sh -o /root/hardware-report.txt
```

O script (também disponível no repositório, em `scripts/hardware-discovery.sh`)
é **somente leitura** e gera um relatório com:

- modelo exato do CPU, arquitetura, threads e flags (avx2 etc.);
- memória total e configuração física (se `dmidecode` estiver disponível);
- GPU (lspci), driver em uso, saída de vídeo, suporte a VA-API;
- controlador Ethernet e driver (`e1000e`, `r8169`, …);
- disco SATA/NVMe e partições;
- firmware: **UEFI** ou **BIOS legado**, Secure Boot;
- zonas térmicas, sensores, governadores de frequência.

Confira o relatório e compare com o que o kernel Telaris traz embutido
(`kernel/config.telaris`):

| Componente | Driver esperado no kernel Telaris |
|---|---|
| GPU Intel | `CONFIG_DRM_I915=y` |
| GPU (QEMU/VM) | `CONFIG_DRM_VIRTIO_GPU`, `CONFIG_DRM_BOCHS`, `CONFIG_DRM_SIMPLEDRM` |
| Ethernet Intel | `CONFIG_E1000`, `CONFIG_E1000E`, `CONFIG_IGB` |
| Ethernet Realtek | `CONFIG_R8169`, `CONFIG_8139CP` |
| Disco SATA/NVMe | `CONFIG_SATA_AHCI`, `CONFIG_BLK_DEV_NVME` |
| USB | `CONFIG_USB_XHCI_HCD`, `CONFIG_USB_EHCI_HCD`, `CONFIG_USB_STORAGE` |
| Vídeo decodificação | `ffmpeg` + `libva` + `intel-media-driver` (instalados no rootfs) |

Se algo não aparecer no relatório (ex.: a GPU é AMD), **pare aqui** e abra
uma issue: será preciso habilitar o driver antes de usar em produção.
O kernel também aceita detecção via `lsmod`/`lspci -k` no próprio live.

Comandos úteis no live para conferir na hora:

```bash
lspci -nnk | grep -iE "vga|ethernet"     # dispositivos e drivers
ip -4 addr                                # rede
nproc; free -m                            # CPU e RAM
rc-service telaris-metrics status         # métricas
telaris-info                              # resumo do nó
```

---

## 8. Identificação do disco

**8.1. Liste os discos** (não confunda o pendrive com o disco interno!):

```bash
lsblk -o NAME,SIZE,MODEL,TRAN,FSTYPE,MOUNTPOINTS
```

Exemplo de saída:

```
NAME   SIZE MODEL              TRAN   FSTYPE MOUNTPOINTS
sda    240G WDC WD240...       sata   ├─sda1 ext4  /
...
sdb     8G SanDisk Cruzer      usb    iso9660 /media/cdrom
```

- O **pendrive** aparece com `TRAN=usb`, tamanho pequeno e costuma estar
  montado em `/media/cdrom`.
- O **disco interno** do LG aparece com `TRAN=sata`/`nvme` e tamanho grande
  (ex.: 240G, 500G).

**8.2. Confirme pelo caminho estável** (opcional, mais seguro):

```bash
ls -l /dev/disk/by-id/
```

Anote o caminho do disco interno (pelo exemplo, `/dev/sda`). **Você vai
digitar esse caminho no instalador — ele nunca adivinha.**

> Se o disco tiver dados que você quer manter, pare e volte à seção 3.

---

## 9. Procedimento de instalação

O instalador `telaris-install` faz tudo: particiona em GPT (partição BIOS
boot + ESP de 512 MB + raiz ext4), copia o sistema, configura rede/SSH/GRUB e
grava os arquivos de boot. Ele **não toca em nenhum outro disco**.

**9.1. Modo interativo (recomendado na primeira vez):**

```bash
telaris-install
```

O instalador irá:

1. mostrar todos os discos e pedir o caminho do disco de destino;
2. alertar que a operação é **destrutiva** e pedir que você digite o
   caminho exatamente (ex.: `/dev/sda`) para confirmar;
3. perguntar (opcionalmente) o nome do nó, o IP do master e a chave SSH
   pública do master (ENTER aceita o padrão);
4. criar as partições e formatá-las;
5. copiar o sistema (alguns minutos);
6. instalar e configurar o GRUB (BIOS e UEFI);
7. mostrar o resumo e oferecer reiniciar.

**9.2. Modo não interativo (para automação):**

```bash
telaris-install --disk /dev/sda --yes \
    --node-name telaris-node \
    --display-host 192.168.1.10 \
    --master-key-file /root/master.pub
```

Opções:

| Opção | Efeito |
|---|---|
| `--disk /dev/sdX` | Disco de destino (**obrigatório**; é apagado) |
| `--yes` | Não faz perguntas (use só quando tiver certeza) |
| `--node-name NOME` | Hostname do nó |
| `--display-host IP` | IP do Linux Mint para o Network Display |
| `--master-key-file ARQ` | Instala a chave pública SSH do master |
| `--master-key "ssh-ed25519 ..."` | A mesma chave, na linha de comando |
| `--static-ip 192.168.1.50/24 --gateway 192.168.1.1` | IP fixo em vez de DHCP |
| `--dry-run` | Só mostra o plano, não grava nada |

**9.3. O que o instalador grava (resumo):**

| Item | Onde |
|---|---|
| Tabela GPT | disco inteiro |
| Partição 1 | 1 MB, BIOS boot (GRUB BIOS) |
| Partição 2 | 512 MB, ESP FAT32 (GRUB UEFI), rótulo `TELARIS_ESP` |
| Partição 3 | restante, ext4, rótulo `TELARIS_ROOT` |
| Kernel | `/boot/vmlinuz-linux` |
| Initramfs | `/boot/initramfs-linux.img` |
| Config do nó | `/etc/telaris/telaris.conf` |
| Chave SSH | `/etc/telaris/authorized_keys` |
| Backup da tabela antiga | `/root/telaris-partition-backup-*.txt` (ambiente live) |

**9.4. Editar depois** (no nó): `/etc/telaris/telaris.conf` e
`/etc/network/interfaces`.

---

## 10. GRUB — instalação e configuração

O instalador já chama o `grub-install` automaticamente. Para entender (ou
refazer manualmente):

- **BIOS legado** (o firmware não tem `/sys/firmware/efi`):

  ```bash
  grub-install --target=i386-pc --boot-directory=/boot --recheck /dev/sdX
  ```

  Grava o stage 1 na área de boot do disco e os módulos em `/boot/grub/i386-pc`.

- **UEFI** (há `/sys/firmware/efi`):

  ```bash
  grub-install --target=x86_64-efi --efi-directory=/boot/efi \
      --boot-directory=/boot --bootloader-id=telaris --no-nvram
  grub-install --target=x86_64-efi --efi-directory=/boot/efi \
      --boot-directory=/boot --bootloader-id=telaris --no-nvram --removable
  ```

  O segundo comando instala o caminho removível `EFI/BOOT/BOOTX64.EFI`, que
  a maioria das firmwares encontra sozinha (sem depender da NVRAM).

O arquivo `/boot/grub/grub.cfg` gerado tem três entradas:

| Entrada | Parâmetro extra no kernel | Uso |
|---|---|---|
| Telaris Node OS | — | boot normal |
| Telaris Node OS (recuperação) | `telaris.recovery=1` | serviços opcionais desligados |
| Console de diagnóstico (shell) | `telaris.shell=1` | shell antes do root (initramfs) |

Para ver/editar:

```bash
cat /boot/grub/grub.cfg
```

---

## 11. Primeiro boot

1. Remova o pendrive e reinicie (`reboot`).
2. O GRUB inicia o Telaris Node OS (o kernel é só ~12 MB; boot em segundos).
3. No monitor do LG: console (`tty1`) com login automático do root e
   `telaris-info` mostrando o resumo.
4. O SSH inicia automaticamente (chave pública apenas; senha desabilitada).
5. A rede sobe por DHCP (ou pelo IP estático informado no instalador).

Verificações rápidas no console do nó:

```bash
telaris-info                       # resumo: kernel, CPU, RAM, rede
rc-status                          # serviços em execução
cat /etc/telaris/version
ip -4 addr
```

---

## 12. Configuração da rede Ethernet

**12.1. DHCP (padrão).** O serviço `telaris-tweaks` (executado antes da
rede) descobre a interface Ethernet (o nome pode ser `eth0`, `enp3s0`,
`eno1`…) e a adiciona a `/etc/network/interfaces` como DHCP.

**12.2. IP fixo.** No instalador: `--static-ip 192.168.1.50/24 --gateway
192.168.1.1`. Ou manualmente no nó:

```bash
cat /etc/network/interfaces
# edite e deixe assim (troque o nome da interface pelo seu):
#   auto enp3s0
#   iface enp3s0 inet static
#       address 192.168.1.50/24
#       gateway 192.168.1.1
rc-service networking restart
```

**12.3. Testar:**

```bash
ip -4 addr show scope global
ping -c 3 192.168.1.10        # IP do master
```

**12.4. Firewall no master (se usar ufw):**

```bash
sudo ufw allow 5000/tcp      # receber o display (master -> nó)
sudo ufw allow 3632/tcp      # distccd (nó -> master)
sudo ufw allow 22/tcp
```

> Os serviços do nó **não devem ser expostos à internet**. O SSH é apenas por
> chave e o distccd só aceita redes locais (`--allow 10.0.0.0/8`,
> `172.16.0.0/12`, `192.168.0.0/16`).

---

## 13. Conexão com o master (Linux Mint)

**13.1. Gere uma chave SSH no master** (se ainda não tiver):

```bash
ssh-keygen -t ed25519 -f ~/.ssh/telaris_node -N ""
cat ~/.ssh/telaris_node.pub
```

**13.2. Instale a chave no nó.** Duas formas:

- No momento da instalação: `telaris-install --master-key "ssh-ed25519 AAAA…"`
  (ou `--master-key-file`).
- Depois, pelo console do LG (login automático do root):

  ```bash
  echo 'ssh-ed25519 AAAA… voce@mint' >> /etc/telaris/authorized_keys
  ```

**13.3. Configure o CLI no master:**

```bash
mkdir -p ~/.config/telaris
cat > ~/.config/telaris/node.conf <<'EOF'
TELARIS_NODE_HOST=192.168.1.50
TELARIS_NODE_PORT=22
TELARIS_NODE_USER=root
TELARIS_NODE_KEY=~/.ssh/telaris_node
EOF
```

**13.4. Teste:**

```bash
telaris-node wait
telaris-node status
telaris-node metrics
telaris-node specs
```

Se `telaris-node status` mostrar o nó, a conexão está pronta.

---

## 14. Ativação do Network Display (monitor estendido)

O display é uma **tela estendida real**: no master é criada uma tela virtual
independente (`Xvfb :100`, 1920×1080) onde você abre aplicativos; o vídeo é
codificado em H.264 e enviado por Ethernet; o LG recebe, decodifica e mostra
em tela cheia, **sem X11/Wayland no LG**.

### 14.1. No master (Linux Mint)

```bash
sudo apt install xvfb ffmpeg openbox
telaris-display-master start
telaris-display-master status
```

`start` faz:

1. sobe o `Xvfb :100` em 1920×1080×24;
2. sobe um gerenciador de janelas (openbox) se disponível;
3. sobe o `ffmpeg` lendo `x11grab` de `:100` e codificando H.264/MPEG-TS
   (`libx264`, ultrafast, zerolatency; ou `h264_vaapi` se houver GPU Intel);
4. escuta em `tcp://0.0.0.0:5000`.

Abrir aplicativos na tela estendida:

```bash
telaris-display-master run xterm             # terminal
telaris-display-master run firefox           # navegador
telaris-display-master run gnome-terminal
# ou:
DISPLAY=:100 nome-do-programa
```

> **Nunca** use `telaris-display-master run` sem argumento. O aplicativo abre
> na tela `:100`, que é a tela do LG — e não na tela principal.

### 14.2. No nó (LG)

```bash
# no master:
telaris-node display set-host 192.168.1.10   # IP do master
telaris-node display status
```

Ou edite `/etc/telaris/telaris.conf` no nó:

```sh
TELARIS_DISPLAY_HOST="192.168.1.10"
TELARIS_DISPLAY_PORT="5000"
```

e reinicie o serviço: `rc-service telaris-display restart`.

O serviço `telaris-display` sobe o receptor `/usr/local/bin/telaris-display-recv`
com `SDL_VIDEODRIVER=kmsdrm` (saída direta no console/KMS do LG). O receptor
reconecta sozinho se o stream cair.

### 14.3. Verificar

```bash
# no master
telaris-display-master status      # deve mostrar o encoder running e a porta 5000
tail -f ~/.cache/... (ou o log do encoder)

# no nó
telaris-node exec "rc-service telaris-display status"
telaris-node exec "tail -n 20 /var/log/telaris/display.log"
```

### 14.4. Ajustes

No master, em `~/.config/telaris/display.conf`:

```sh
TELARIS_DISPLAY_NUM=:100
TELARIS_DISPLAY_WIDTH=1920
TELARIS_DISPLAY_HEIGHT=1080
TELARIS_DISPLAY_FPS=30
TELARIS_DISPLAY_PORT=5000
TELARIS_DISPLAY_BITRATE=8M
TELARIS_DISPLAY_ENCODER=auto     # auto | libx264 | vaapi
```

Depois de mudar: `telaris-display-master stop && telaris-display-master start`.

> O display é uma **área de trabalho independente** (segunda tela). Ele não
> duplica a tela principal: os aplicativos abertos com `run`/`DISPLAY=:100`
> aparecem só no LG. Para uma experiência de "arrastar janelas", use o
> `xvfb` como tela virtual (o fluxo é: abrir o app na tela `:100`).

---

## 15. Ativação do Compute Worker (compilação distribuída)

O nó já inicia o `distccd` (porta 3632) e o `telaris-job`.

### 15.1. distcc (compilação em paralelo)

No master:

```bash
eval "$(telaris-node distcc-env)"
# isso define DISTCC_HOSTS, CC e CXX
make -j$(nproc)            # agora compila no master + no LG
```

Exemplo de uso em um projeto C/C++:

```bash
export DISTCC_HOSTS="192.168.1.50/$(telaris-node exec nproc)"
export CC="distcc gcc"
export CXX="distcc g++"
make -j 8
```

O `distccd` do nó aceita só redes locais e roda com `nice 10` (não rouba CPU
do display).

### 15.2. `telaris-job` — execução remota com limites

```bash
# rodar um comando no nó (com cgroup: CPU e RAM limitados)
telaris-node submit --name build --cpus 2 --mem 1024 --timeout 600 -- \
    sh -c 'cd /tmp && git clone ... && make -j2'

# acompanhar
telaris-node jobs
telaris-node job-logs <ID> -f
telaris-node job-status <ID>
telaris-node job-wait <ID>

# buscar artefatos (a pasta de trabalho do job)
telaris-node job-result <ID> ./resultado

# cancelar
telaris-node job-cancel <ID>
```

O `telaris-job` no nó grava saída em `output.log`, o código de saída em
`exit`, e aplica `cpu.max`/`memory.max` no cgroup
`/sys/fs/cgroup/telaris-jobs/<ID>`.

### 15.3. Instalar um toolchain igual ao do master

Para compilar C/C++ remoto, o nó precisa do mesmo compilador. No Alpine:

```bash
telaris-node exec "apk add --no-cache gcc g++ make"
```

(O `apk` do nó usa a rede; se não houver internet no nó durante a instalação,
copie o toolchain do master com `telaris-node put`.)

---

## 16. Verificação de RAM e CPU disponíveis

```bash
telaris-node metrics        # JSON: cpu_count, cpu_usage_pct, mem_total_kb ...
telaris-node specs          # CPU, memória, GPU, rede, disco
telaris-node exec "nproc"   # número de threads
telaris-node exec "free -m" # RAM total/livre
telaris-node exec "cat /proc/cpuinfo | grep 'model name' | head -1"
```

O worker **usa a RAM e a CPU físicas do LG** (não há "RAM remota
compartilhada"): quando você roda um job, os processos executam no LG e
consomem a memória do LG. O `telaris-metrics` mostra o consumo real.

Para ver o efeito de um job na CPU:

```bash
telaris-node submit --cpus 2 -- sh -c 'stress-ng --cpu 2 --timeout 20' &
telaris-node metrics
```

---

## 17. Gerenciamento remoto

```bash
telaris-node exec "comando"        # executa no nó
telaris-node put arq /caminho      # envia arquivo
telaris-node get /caminho arq      # baixa arquivo
telaris-node display start|stop|restart|status|set-host IP
telaris-node reboot
telaris-node shutdown
telaris-node ssh                   # sessão SSH interativa
```

Serviços no nó (via `telaris-node exec`):

```bash
telaris-node exec "rc-service telaris-display status"
telaris-node exec "rc-service distccd status"
telaris-node exec "rc-service telaris-metrics status"
telaris-node exec "telaris-recovery status"
```

---

## 18. Solução de problemas

| Sintoma | Causa provável | O que fazer |
|---|---|---|
| O pendrive não aparece no menu de boot | Secure Boot ou UEFI/CSM | Desligue Secure Boot; ative CSM/Legacy; tente F10/F12 |
| `GRUB` não carrega | Ordem de boot voltou para o disco antigo | Menu de boot: escolha "telaris" / disco interno |
| Kernel não monta a raiz | UUID errado | Boot na entrada "Diagnostic shell"; `blkid`; veja `cat /proc/cmdline` |
| Sem rede no nó | Interface não configurada | `telaris-node exec "ip a"`; veja `/etc/network/interfaces`; `rc-service networking restart` |
| SSH recusa | Chave não instalada | Console do LG: `echo "ssh-ed25519 ..." >> /etc/telaris/authorized_keys` |
| Display preto | master não está servindo / firewall | `telaris-display-master status`; `sudo ufw allow 5000/tcp`; `telaris-node exec "tail /var/log/telaris/display.log"` |
| Display sem som/imagem travada | stream caiu | O receptor reconecta; verifique o encoder no master; `telaris-display-master logs` |
| distccd recusa | IP fora das redes permitidas | Ajuste `TELARIS_DISTCC_ALLOW` em `/etc/telaris/telaris.conf` no nó |
| Compilação remota falha | toolchain diferente | Instale gcc/g++ no nó (`apk add gcc g++`); compare versões |
| Boot lento no LG | pendrive/disco lento | Use o disco interno; o kernel é monolítico e grande (~12 MB) |

Diagnóstico no nó (console ou SSH):

```bash
telaris-recovery status     # discos, serviços, rede, temperaturas
telaris-recovery capture    # gera /tmp/telaris-diag-*.txt para anexar em issue
dmesg | grep -i telaris
logread | tail -50
```

---

## 19. Recuperação e rollback

### 19.1. Entradas de recuperação no GRUB

- **Telaris Node OS (recuperação)** — passa `telaris.recovery=1`: o sistema
  sobe com rede e SSH, mas **os serviços opcionais (display e distccd) ficam
  desligados**. Use se o display ou o worker estiverem atrapalhando o boot.
- **Console de diagnóstico (shell)** — passa `telaris.shell=1`: cai num shell
  (initramfs) antes de montar a raiz. Útil para `blkid`, checar UUID etc.

No modo recuperação, no nó:

```bash
telaris-recovery status
telaris-recovery safe-mode       # para display + distccd
telaris-recovery restart-net     # reinicia networking + sshd
```

### 19.2. Voltar ao sistema anterior

O instalador **salva** a tabela de partições antiga em
`/root/telaris-partition-backup-*.txt` (dentro do ambiente live, que é volátil
— copie o arquivo para um pendrive antes de reiniciar, se precisar) e
**não apaga** o bootloader antigo se ele estava em outro lugar; porém a
partição de disco foi reescrita.

Para restaurar a tabela antiga (se você tiver o backup):

```bash
sudo sfdisk /dev/sdX < backup-tabela-particoes-sdX.txt
```

Se você tem a imagem `lg-backup.img`:

```bash
sudo dd if=/mnt/externo/lg-backup.img of=/dev/sdX bs=8M status=progress conv=fsync
```

### 19.3. Reinstalar

Basta bootar novamente pela ISO (o modo live não depende do disco) e rodar
`telaris-install` de novo. O instalador sempre parte de uma tabela nova.

### 19.4. Rollback do sistema pós-instalação

Se algo der errado depois de uma alteração manual:

1. Boot na entrada **Telaris Node OS (recuperação)**.
2. `mount -o remount,rw /` (se a raiz estiver somente leitura).
3. Corrija o arquivo (ex.: `/etc/network/interfaces`, `/etc/telaris/telaris.conf`).
4. `reboot`.

Como última alternativa, reinstale a partir da ISO.

---

## Apêndice A — O que foi testado (e o que não foi)

Veja [05-validacao-e-testes.md](05-validacao-e-testes.md). Em resumo:

- **Testado em VM (QEMU):** boot da ISO, kernel, initramfs, rootfs, serviços,
  métricas, job runner, instalador, boot do sistema instalado.
- **Não testado fisicamente no LG 22V240:** GPU/decodificação VA-API,
  Ethernet do LG, BIOS/UEFI do LG, tela 1920×1080, operação simultânea
  display+compilação. Use esta versão como **experimental** até completar a
  matriz de aceitação no equipamento real.

## Apêndice B — Comandos úteis de verificação

```bash
# No nó
cat /etc/telaris/version
uname -r
telaris-info
telaris-metrics
telaris-job list
telaris-recovery status

# No master
telaris-node status
telaris-node metrics
telaris-display-master status
```

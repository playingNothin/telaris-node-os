# Telaris Node OS — Configuração do master (Linux Mint)

Este documento cobre o lado do PC principal (Linux Mint) que controla o nó,
envia o display estendido e distribui compilação.

## 1. Instalação dos componentes

```bash
# dependências do display
sudo apt install xvfb ffmpeg openbox
# (opcional) cliente distcc para compilação distribuída
sudo apt install distcc
# (opcional) rsync para baixar artefatos de jobs
sudo apt install rsync
```

Copie os scripts para `~/.local/bin`:

```bash
mkdir -p ~/.local/bin
install -m 755 telaris-node telaris-display-master ~/.local/bin/
echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.bashrc
exec bash
```

## 2. Configuração do nó

`~/.config/telaris/node.conf`:

```sh
TELARIS_NODE_HOST=192.168.1.50
TELARIS_NODE_PORT=22
TELARIS_NODE_USER=root
TELARIS_NODE_KEY=~/.ssh/telaris_node
```

Chave SSH (se ainda não tiver):

```bash
ssh-keygen -t ed25519 -f ~/.ssh/telaris_node -N ""
cat ~/.ssh/telaris_node.pub    # instale no nó (guia de instalação, seção 13)
```

Teste:

```bash
telaris-node wait
telaris-node status
```

## 3. Display estendido (Network Display)

```bash
telaris-display-master start
telaris-display-master status
```

O script cria:

- `Xvfb :100` (1920×1080×24) — tela virtual independente;
- um WM leve (`openbox`) se disponível;
- `ffmpeg` com `x11grab` + `libx264` (ou `h264_vaapi`) → MPEG-TS em
  `tcp://0.0.0.0:5000` (`-listen 1`, com laço de reconexão).

Configuração (`~/.config/telaris/display.conf`):

```sh
TELARIS_DISPLAY_NUM=:100
TELARIS_DISPLAY_WIDTH=1920
TELARIS_DISPLAY_HEIGHT=1080
TELARIS_DISPLAY_FPS=30
TELARIS_DISPLAY_PORT=5000
TELARIS_DISPLAY_BITRATE=8M
TELARIS_DISPLAY_ENCODER=auto      # auto | libx264 | vaapi
```

Abrir programas na tela do LG:

```bash
telaris-display-master run xterm
telaris-display-master run firefox
telaris-display-master run code
```

Ver `~/.cache/telaris-display-*` para logs (ou `telaris-display-master logs`).

## 4. Ativar o receptor no nó

```bash
telaris-node display set-host 192.168.1.10     # IP do master
telaris-node display status
```

(o comando altera `TELARIS_DISPLAY_HOST` no `/etc/telaris/telaris.conf` do
nó e reinicia o `telaris-display`).

Se usar firewall no master:

```bash
sudo ufw allow 5000/tcp
```

## 5. Compute Worker

### 5.1 distcc

```bash
eval "$(telaris-node distcc-env)"
# exporta DISTCC_HOSTS="192.168.1.50/<threads>", CC="distcc gcc", CXX="distcc g++"
make -j 8
```

Teste rápido:

```bash
echo 'int main(){return 0;}' > /tmp/t.c
distcc gcc -c /tmp/t.c -o /tmp/t.o && echo "distcc OK"
```

### 5.2 Jobs remotos

```bash
# executa no nó, com limites de CPU/RAM e log
ID=$(telaris-node submit --name build --cpus 2 --mem 1024 --timeout 600 -- \
      sh -c 'cd /tmp && make -j2 -C /caminho')
telaris-node job-logs "$ID" -f
telaris-node job-status "$ID"
telaris-node job-result "$ID" ./artefatos
```

### 5.3 Arquivos

```bash
telaris-node put ./arquivo.tar.gz /tmp/
telaris-node get /tmp/resultado.txt ./
```

## 6. Monitoração

```bash
telaris-node metrics          # JSON (cpu, mem, temps, freqs)
telaris-node specs            # CPU/GPU/rede/disco
telaris-node exec "telaris-recovery status"
```

## 7. Solução de problemas (lado master)

- `telaris-display-master status` não mostra a porta 5000: veja
  `telaris-display-master logs`; verifique `Xvfb` (`/tmp/.X11-unix/X100`).
- `Cannot open display :100`: o Xvfb não subiu; veja
  `${XDG_RUNTIME_DIR:-/tmp}/telaris-display-$USER/xvfb.log`.
- Conexão recusada no nó: firewall no master, IP errado no
  `TELARIS_DISPLAY_HOST`, ou encoder parado.
- latência alta: reduza `TELARIS_DISPLAY_FPS`/`BITRATE`; prefira Gigabit.

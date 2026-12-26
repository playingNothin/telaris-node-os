# Telaris Node OS — Solução de problemas

Este documento cobre os problemas mais comuns. Sempre que possível, inclua
o resultado de `telaris-recovery capture` em uma issue do GitHub.

## 1. O LG não inicia pelo pendrive

1. Confirme que a ISO foi gravada no **dispositivo** (ex.: `/dev/sdb`) e não
   na partição (`/dev/sdb1`):
   ```bash
   lsblk -o NAME,SIZE,LABEL
   ```
   O pendrive deve mostrar o rótulo `TELARIS_LIVE` (a ISO tem uma partição
   ISO9660 híbrida).
2. Entre no menu de boot do LG (F10/F12) e escolha "USB HDD"/"USB".
3. Desligue o Secure Boot no setup (F2). Se o firmware for UEFI e não
   funcionar, ative CSM/Legacy.
4. Alguns firmwares só iniciam USB em portas USB 2.0 — troque de porta.

## 2. O GRUB aparece, mas o kernel não acha a raiz

Sintoma: mensagens do initramfs `TELARIS: root device ... not found` e o
shell de diagnóstico.

- No shell de diagnóstico:
  ```bash
  blkid
  cat /proc/cmdline
  ```
  O `root=UUID=...` da linha de comando precisa existir no `blkid`.
- Se o UUID mudou (disco clonado), edite a entrada no GRUB (tecla `e`) ou
  regenere o `grub.cfg` com o UUID correto.
- Verifique se o controlador SATA está em modo AHCI no setup (não IDE/RAID).

## 3. Sem rede no nó

```bash
ip link                 # a interface existe? (eth0/enp3s0/...)
ip a                    # tem endereço?
cat /etc/network/interfaces
rc-service networking status
```

- O serviço `telaris-tweaks` adiciona a interface Ethernet a
  `/etc/network/interfaces` automaticamente no primeiro boot. Se o arquivo
  já tiver o marcador `# telaris-keep` (IP estático), ele não mexe.
- Para forçar DHCP:
  ```bash
  echo "auto enp3s0" >> /etc/network/interfaces
  echo "iface enp3s0 inet dhcp" >> /etc/network/interfaces
  rc-service networking restart
  ```
- Teste o cabo/porta com outro aparelho.
- Se o driver não estiver carregado, `lspci -k` mostra o driver. O kernel
  Telaris inclui `e1000`, `e1000e`, `igb`, `r8169`, `8139cp/too`.

## 4. SSH recusa conexão

- O SSH só aceita **chave pública** (`PasswordAuthentication no`).
- Instale a chave no nó (console do LG):
  ```bash
  mkdir -p /root/.ssh
  echo 'ssh-ed25519 AAAA... user@mint' >> /etc/telaris/authorized_keys
  ```
  O `sshd` lê `/etc/telaris/authorized_keys` (veja
  `AuthorizedKeysFile` em `/etc/ssh/sshd_config`).
- Teste com `ssh -v -i ~/.ssh/telaris_node root@IP`.
- Verifique o serviço: `rc-service sshd status`.

## 5. O display não aparece no LG

1. No master: `telaris-display-master status` — o encoder deve estar
   `running` e a porta 5000 escutando (`ss -ltnp | grep 5000`).
2. Firewall do master: `sudo ufw allow 5000/tcp`.
3. No nó: `telaris-node display status` e
   `telaris-node exec "tail -n 30 /var/log/telaris/display.log"`.
4. Confirme `TELARIS_DISPLAY_HOST` no `/etc/telaris/telaris.conf` (IP do
   master) e reinicie: `rc-service telaris-display restart`.
5. Teste a rede: `ping IP_DO_MASTER` a partir do nó.

Se aparecer "SDL init failed" no log:

- `SDL_VIDEODRIVER=kmsdrm` exige `/dev/dri/card0` funcional (driver i915).
  Verifique `ls /dev/dri` e `dmesg | grep -i i915`.
- Se outro processo estiver usando a sessão DRM (raro), reinicie o serviço.

## 6. Display com atraso, congelando ou "travando"

- Reduza a taxa: `TELARIS_DISPLAY_FPS=20` e `TELARIS_DISPLAY_BITRATE=4M` em
  `~/.config/telaris/display.conf` (master), depois `stop`/`start`.
- Prefira cabo Gigabit; 100 Mbps aguenta 1080p30 com bitrate ~8M mas com
  menos folga.
- Se o encoder estiver usando `libx264` e o master tiver GPU Intel, teste
  `TELARIS_DISPLAY_ENCODER=vaapi`.
- O receptor reconecta sozinho; o laço do encoder reinicia o listener.

## 7. distccd recusa conexões

- `/etc/telaris/telaris.conf` no nó define `TELARIS_DISTCC_ALLOW` (redes
  permitidas). Se o seu master está em outra faixa (ex.: 192.168.50.0/24),
  adicione-a à variável.
- Reinicie: `rc-service distccd restart`.
- Verifique: `telaris-node exec "rc-service distccd status"` e
  `netstat -ltn | grep 3632` (ou `ss -ltn`).

## 8. A compilação distribuída falha

- O nó precisa do mesmo compilador: `telaris-node exec "apk add gcc g++ make"`.
- Compare versões: `gcc --version` no master e `telaris-node exec "gcc --version"`.
- Flags de arquitetura: o nó é x86_64 como o master; `-march=native` no
  master pode gerar código incompatível com o CPU do LG — evite (use
  `-march=x86-64` ou configure `DISTCC_HOSTS` com `--cpus`).
- `distcc` mostra os servidores com `distccmon-text 1`.

## 9. Um job não termina, ou precisa ser cancelado

```bash
telaris-node jobs
telaris-node job-cancel <ID>
telaris-node job-status <ID>
```

Se o cancelamento não resolver, no nó:
`cat /sys/fs/cgroup/telaris-jobs/<ID>/cgroup.procs` e mate os PIDs.

## 10. Memória esgotada durante builds (OOM)

- Limite os jobs: `telaris-node submit --mem 2048 ...` (cgroup `memory.max`).
- O OOM killer do kernel age dentro do cgroup; o restante do sistema não
  é afetado (proteção do display).
- Veja `telaris-node metrics` para o uso real antes/depois.

## 11. O sistema não desliga / reinicia

```bash
telaris-node shutdown
telaris-node reboot
```

No console: `poweroff` / `reboot`. O ACPI do LG pode exigir
`acpi=force` na linha do kernel — edite a entrada no GRUB (`e`) para testar.

## 12. Como coletar informações para um relato de bug

```bash
telaris-recovery capture       # grava /tmp/telaris-diag-*.txt no nó
telaris-node get /tmp/telaris-diag-*.txt ./
```

Anexe também `telaris-node metrics` e o relatório de
`scripts/hardware-discovery.sh`.

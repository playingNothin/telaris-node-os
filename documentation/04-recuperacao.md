# Telaris Node OS — Recuperação e rollback

O sistema foi desenhado para que **nunca seja necessário reinstalar** para
resolver um problema simples. Existem quatro níveis de recuperação.

## 1. Entradas de boot do GRUB

O GRUB instalado pelo `telaris-install` tem três entradas:

| Entrada | Parâmetro | Comportamento |
|---|---|---|
| **Telaris Node OS** | — | boot normal |
| **Telaris Node OS (recuperação)** | `telaris.recovery=1` | sobe com rede+SSH, mas `telaris-display` e `distccd` não iniciam; é marcado `/run/telaris/recovery` |
| **Console de diagnóstico (shell)** | `telaris.shell=1` | shell BusyBox (initramfs) **antes** de montar a raiz |

Para escolher: no menu do GRUB use as setas; para editar uma entrada
temporariamente tecle `e` (a edição não é salva).

## 2. Console de diagnóstico (initramfs)

Use quando a raiz não monta. Comandos úteis:

```sh
cat /proc/cmdline        # parâmetros efetivos do kernel
blkid                    # UUIDs e rótulos dos discos
ls /dev/sd* /dev/nvme*   # discos presentes
mount /dev/sda3 /newroot # tente montar manualmente
cat /newroot/etc/fstab   # (se montou) confira os UUIDs
dmesg | tail -30         # erros do kernel
```

Para sair/continuar: `exit` (o script tenta o boot normal) ou `poweroff`.

## 3. Serviços no nó

```bash
telaris-recovery status       # discos, serviços, rede, temperaturas, erros
telaris-recovery safe-mode    # para os serviços opcionais (display, distccd)
telaris-recovery restart-net  # reinicia networking + sshd
telaris-recovery capture      # gera /tmp/telaris-diag-*.txt para anexar em issue
```

Manualmente:

```bash
rc-service telaris-display stop
rc-service distccd stop
rc-service networking restart
rc-service sshd restart
```

Primeira verificação quando "nada funciona": `telaris-recovery status`.

## 4. Rollback da instalação

### 4.1. Voltar à tabela de partições anterior

Antes de apagar, o instalador executa `sfdisk --dump` e salva em
`/root/telaris-partition-backup-<data>.txt` **no ambiente live**
(que é volátil — copie para um pendrive antes de reiniciar se precisar).

Restaurar (destrutivo — reescreve a tabela de partições):

```bash
sudo sfdisk /dev/sdX < /caminho/backup-tabela-particoes-sdX.txt
```

### 4.2. Restaurar uma imagem completa do disco

Se você fez o backup com `dd` (seção 3 do guia de instalação):

```bash
sudo dd if=/mnt/externo/lg-backup.img of=/dev/sdX bs=8M status=progress conv=fsync
sync
```

### 4.3. Reinstalar

O modo live não depende do disco: basta bootar pela ISO novamente e
executar `telaris-install`. O instalador cria uma tabela nova do zero.

### 4.4. Reverter alterações de configuração

Se o sistema ainda inicia (SSH ou console):

```bash
# exemplo: desfazer uma edição de rede
nano /etc/network/interfaces
rc-service networking restart

# voltar a configuração de display para o padrão
sed -i 's/^TELARIS_DISPLAY_HOST=.*/TELARIS_DISPLAY_HOST=""/' /etc/telaris/telaris.conf
rc-service telaris-display restart
```

## 5. Atualização segura / reversão de atualização

Esta versão não tem um mecanismo A/B de partições. Para atualizar com risco
baixo:

1. faça o backup da raiz (`tar czf /root/raiz-backup.tgz --exclude=/proc ...`);
2. aplique a mudança;
3. teste; se falhar, boote pela ISO, monte a raiz em `/mnt` e restaure os
   arquivos do backup.

O kernel e o initramfs antigos estão em `/boot` — guarde cópias
(`cp /boot/vmlinuz-linux /boot/vmlinuz-linux.bak`) antes de substituí-los.

## 6. Procedimento de emergência resumido

1. **Não inicia?** Boot pela ISO; o sistema live funciona sem o disco.
2. **Inicia mas sem SSH?** Console do LG (tty1, autologin root).
3. **Display/worker travando?** Boot na entrada de **recuperação**.
4. **Raiz corrompida?** Boot no **Console de diagnóstico** e rode `fsck`.
5. **Nada resolve?** `telaris-install` de novo na ISO — o disco é regravado.

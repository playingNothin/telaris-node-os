# Telaris Node OS — Descoberta de hardware (LG 22V240)

> **Regra do projeto:** nenhuma especificação é assumida. O perfil físico do
> LG 22V240 precisa ser **medido** com o script de descoberta antes de
> afirmar compatibilidade.

## 1. Como executar

No LG, com o Linux que já está instalado (ou a partir da ISO, no modo live):

```bash
sh scripts/hardware-discovery.sh -o /root/hardware-report.txt
```

O script é **somente leitura** (não altera nada). Ele salva o relatório e
mostra o caminho. Copie o arquivo para o master:

```bash
scp root@IP_DO_LG:/root/hardware-report.txt ./lg-22v240-hardware.txt
```

Na ISO live, o script está em `/usr/local/bin/hardware-discovery.sh`
(ou copie do repositório com `telaris-node put`).

## 2. O que o relatório contém

| Bloco | O que confirma |
|---|---|
| Identificação DMI | modelo exato (product_name), BIOS |
| Firmware | **UEFI ou BIOS legado**, Secure Boot |
| CPU | modelo, threads, flags (lm, sse4_2, avx, avx2) |
| Memória | `MemTotal`, configuração física (dmidecode) |
| GPU / vídeo | lspci, driver em uso, DRM, VA-API |
| Rede | interface, endereço, controlador, driver |
| Armazenamento | disco, transporte (SATA/NVMe), partições |
| Térmico | zonas térmicas, sensores hwmon |
| Boot | entradas EFI, GRUB |

## 3. Como comparar com o kernel Telaris

O kernel é montado a partir de `kernel/config.fragment` (fragmento aplicado
sobre `x86_64_defconfig`) e resolvido em `kernel/config.telaris`. Drivers
embutidos que interessam ao LG:

| Se o relatório mostrar… | O kernel Telaris tem? |
|---|---|
| GPU Intel (HD Graphics / UHD) | `CONFIG_DRM_I915=y` ✔ |
| Ethernet Intel (e1000/e1000e/igb) | ✔ |
| Ethernet Realtek (r8169) | ✔ |
| Controlador SATA AHCI | `CONFIG_SATA_AHCI=y` ✔ |
| NVMe | `CONFIG_BLK_DEV_NVME=y` ✔ |
| USB (xHCI/EHCI) | ✔ |
| Wi-Fi | **não** (`CONFIG_WLAN=n`) — o projeto usa Ethernet |
| GPU AMD/NVIDIA | **não** — seria necessário habilitar no fragmento |
| Áudio | **não** (`CONFIG_SOUND=n`) |

Se o relatório mostrar um componente sem driver, adicione-o a
`kernel/config.fragment`, reconstrua e valide (ver `07-build.md`).

## 4. O que ainda precisa ser medido no LG físico

A configuração de kernel atual foi montada de forma conservadora para
hardware Intel x86_64 de 2016 em geral. Estes pontos só podem ser
confirmados no aparelho:

1. **Modo de firmware real** (UEFI x BIOS legado) e comportamento do
   menu de boot (F2/F10/F12).
2. **GPU**: modelo e se o driver `i915` sobe sem erros; se a saída de vídeo
   é diretamente pelo KMS (`/dev/dri/card0`).
3. **Tela**: resolução nativa 1920×1080 e modo correto no KMS.
4. **Ethernet**: qual driver (`e1000e` x `r8169`) e link a 1 Gbps.
5. **RAM**: 8 GB reportados — confirmar `MemTotal` real (reservas de
   hardware) e se há swap.
6. **Térmico**: temperaturas em idle e sob carga; o limitador de frequência.
7. **VA-API**: decodificação H.264 acelerada (vainfo) e consumo de CPU com
   o receptor em software x VA-API.

Registre os resultados em `hardware-report.txt` e anexe à issue/validação.

## 5. Comandos manuais equivalentes

Se o script não puder ser executado:

```bash
cat /sys/class/dmi/id/product_name
cat /sys/class/dmi/id/bios_version
[ -d /sys/firmware/efi ] && echo UEFI || echo BIOS
lscpu
lspci -nnk | grep -iE 'vga|ethernet|sata|nvme'
ip -o link show | grep -v lo
lsblk -o NAME,SIZE,TYPE,TRAN,MODEL
cat /proc/meminfo | head -3
cat /sys/class/thermal/thermal_zone*/type
for z in /sys/class/thermal/thermal_zone*/temp; do cat $z; done
```

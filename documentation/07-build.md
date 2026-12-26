# Telaris Node OS — Build reproduzível

O repositório contém tudo para gerar a ISO do zero. O build é feito dentro
de um **chroot Alpine** criado automaticamente, o que garante o mesmo
resultado em uma máquina sem privilégios (via `unshare -r`) e em um runner
de CI (root).

## 1. Requisitos do host

- Linux x86_64 com `bash`, `curl`, `tar`, `xz`, `cpio`.
- Acesso à internet (baixa Alpine minirootfs, kernel 6.12.123 e pacotes).
- **Não precisa** de sudo: o `prepare-chroot.sh` usa `unshare -r` quando
  não é root.
- ~6 GB livres em disco para o build.

## 2. Build completo

```bash
git clone https://github.com/playingNothin/telaris-node-os.git
cd telaris-node-os
./scripts/build-all.sh
```

O script:

1. baixa a minirootfs do Alpine 3.25.1 para `build/cache/` e cria o chroot
   em `build/alpine/` (`scripts/prepare-chroot.sh`);
2. executa, **dentro do chroot**, `scripts/build-all.sh`:
   - `scripts/build-rootfs.sh` → `build/out/rootfs.squashfs`
     (instala pacotes, overlay, compila o receptor, ativa serviços);
   - `scripts/build-kernel.sh` → `build/out/kernel/bzImage`
     (usa `kernel/config.telaris`);
   - `initramfs/build-initramfs.sh` → `build/out/initramfs-linux.img`;
   - `scripts/build-iso.sh` → `build/out/telaris-node-os-<versão>-x86_64.iso`
     + `.sha256`.

Saída esperada (nomes em `build/out/`):

```
kernel/bzImage                          ~12 MB
initramfs-linux.img                     ~0,6 MB
rootfs.squashfs                         ~166 MB
telaris-node-os-0.1.11-alpha-x86_64.iso  ~190 MB
telaris-node-os-...iso.sha256
```

## 3. Build passo a passo

```bash
./scripts/prepare-chroot.sh                    # cria/atualiza o chroot
# dentro do chroot (o build-all faz isso):
export TELARIS_CHROOT_BINDS="$PWD=/repo"
./scripts/chroot-run.sh build/alpine env TELARIS_REPO=/repo /repo/scripts/build-rootfs.sh
./scripts/chroot-run.sh build/alpine env TELARIS_REPO=/repo /repo/scripts/build-kernel.sh
./scripts/chroot-run.sh build/alpine env TELARIS_REPO=/repo /repo/initramfs/build-initramfs.sh
./scripts/chroot-run.sh build/alpine env TELARIS_REPO=/repo /repo/scripts/build-iso.sh
```

## 4. Como o kernel é configurado

- `kernel/config.fragment` — regras do projeto (drivers embutidos, cgroups,
  thermal, etc.) aplicadas sobre `make x86_64_defconfig`.
- `kernel/config.telaris` — configuração **resolvida** (resultado de
  `olddefconfig`), usada no build para ser determinística.

Para alterar a configuração:

```bash
# edite kernel/config.fragment, depois:
./scripts/prepare-chroot.sh
TELARIS_CHROOT_BINDS="$PWD=/repo" ./scripts/chroot-run.sh build/alpine bash -c '
  cd /repo/build/kernel/linux-6.12.123 2>/dev/null || true
  make -s x86_64_defconfig
  bash scripts/kconfig/merge_config.sh -m .config /repo/kernel/config.fragment >/dev/null
  make -s olddefconfig
  cp .config /repo/kernel/config.telaris'
```

(É necessário o kernel extraído em `build/kernel/linux-6.12.123`, o que o
build já faz.)

## 5. Versão

A versão vem do arquivo `VERSION` (semver). Ao criar uma release:

1. atualize `VERSION` (ex.: `0.1.11-alpha` → `0.2.0-alpha`);
2. `git tag v0.2.0-alpha && git push --tags`;
3. o workflow `build-and-release` compila, roda os testes e publica uma
   **pré-release** no GitHub com ISO, checksums e artefatos.

## 6. Testes

```bash
./tests/check-scripts.sh                       # checagens estáticas (rápido)
python3 tests/qemu-smoke.py --timeout 240      # boot da ISO + instalação + boot do disco
```

`qemu-smoke.py` precisa de `qemu-system-x86_64` (pacote do sistema ou
`QEMU_BIN`/`QEMU_DATA` apontando para uma extração local). Ele:

1. sobe a ISO em modo live pelo console serial (`ttyS0`, autologin);
2. verifica kernel, CPU, RAM, distccd, métricas, cgroup, job runner,
   cancelamento e DHCP;
3. roda `telaris-install --disk /dev/vda --yes` num disco virtual;
4. reinicia a partir do disco instalado e valida o sistema instalado.

## 7. CI (GitHub Actions)

`.github/workflows/build.yml`:

- dispara em push para `main`, pull request, tags `v*` e manualmente;
- roda `check-scripts.sh`, `build-all.sh` (com `sudo`), gera `SHA256SUMS`,
  roda o smoke test QEMU, publica artefatos e, em tags, cria a release
  (pré-release).

## 8. Notas de reprodutibilidade

- Versões fixadas: Alpine 3.25.1, Linux 6.12.123 (sha256 em
  `build/cache/*.sha256` quando baixado local).
- O chroot é recriado do zero com `rm -rf build/alpine` + `./scripts/prepare-chroot.sh`.
- O build não usa credenciais; nada sensível é versionado.

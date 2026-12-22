# OpenZFS 2.4.5 DKMS for Linux 7.4 (Allwinner A733)

Stock Debian/Ubuntu `zfs-dkms` (2.2.x) does not compile against Linux 7.4 due to VFS/MM API changes. This directory provides a Linux 7.4 compatibility patch and DKMS installer for OpenZFS 2.4.5.

## Included Changes (`zfs-2.4.5-linux-7.4.patch`)
- `META`: bump `Linux-Maximum` to `7.4`
- `configure`, `xattr_compat.h`, `types.h`, `zpl.h`, `vfs_compat.h`, `zpl_*.c`: `const struct mnt_idmap *` compatibility
- `abd_os.c`: remove `SetPagePrivate`/`ClearPagePrivate` (removed in 7.4)
- `zpl_file.c`, `zfs_vnops_os.c`: `PageWriteback(pp)` -> `folio_test_writeback(page_folio(pp))`
- `zfs_ctldir.c`: include `<linux/umh.h>`
- `arc_os.c`: `current_is_kswapd()` -> `current_is_reclaim_thread()` (avoids GPL-only modpost error in CDDL `zfs.ko`)

## Usage on Target Board
```bash
sudo ./install-zfs-dkms.sh
sudo apt-get install -y zfsutils-linux
```

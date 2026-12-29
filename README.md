# TWRP device tree for Infinix Note 12 VIP (X672)

[![Build TWRP](https://github.com/akolume/twrp_device_infinix_X672/actions/workflows/build.yml/badge.svg)](https://github.com/akolume/twrp_device_infinix_X672/actions/workflows/build.yml)

TWRP 12.1 (`3.7.1_12`) device tree for the **Infinix Note 12 VIP (X672)** —
MediaTek MT6781, Android 12 / XOS V2312. Uses the stock V2312 kernel and DTB.

The device has no dedicated recovery partition, so recovery is built as a
**recovery-as-boot** image (`boot.img`) and flashed to `boot_a`.

> [!WARNING]
> For Infinix Note 12 VIP (X672) only. Do not flash it on X670, X6739 or any
> other model. Keep a backup of the stock V2312 `boot.img` before flashing —
> it is required to boot Android again or to roll back.

## Tested on device

Boots from `boot_a`: touch, ADB root shell, USB MTP, `/data` decryption
(FBE v2 + metadata encryption), `/persist`, TEE / Keymaster and dynamic
partitions (`super`).

## Building

### GitHub Actions

1. Open **Actions → Build TWRP → Run workflow**.
2. Keep the default inputs and start the run.
3. Download `boot.img` from the workflow artifact or from the created release.

### Manual build

```bash
repo init --depth=1 -u https://github.com/minimal-manifest-twrp/platform_manifest_twrp_aosp -b twrp-12.1
repo sync -j$(nproc --all)
git clone https://github.com/akolume/twrp_device_infinix_X672 -b main device/infinix/Infinix-X672
source build/envsetup.sh
export ALLOW_MISSING_DEPENDENCIES=true
lunch twrp_X672-eng
make bootimage -j$(nproc --all)
```

The image is written to `out/target/product/Infinix-X672/boot.img`.

## Flashing

From the bootloader:

```bash
fastboot flash boot_a boot.img
fastboot reboot
```

Or from an existing TWRP session:

```bash
adb push boot.img /tmp/boot.img
adb shell dd if=/tmp/boot.img of=/dev/block/by-name/boot_a bs=1M
adb reboot
```

To boot Android again, flash the stock V2312 `boot.img` back to `boot_a` the
same way.

## Credits

- Base tree: [blksapphire/twrp_device_infinix_X672](https://github.com/blksapphire/twrp_device_infinix_X672)
- Reference: [xoo2001/android_twrp_infinix_X670](https://github.com/xoo2001/android_twrp_infinix_X670)
- Workflow based on: [azwhikaru/Action-TWRP-Builder](https://github.com/azwhikaru/Action-TWRP-Builder)
- Stock firmware: Infinix XOS V2312 (Android 12) for X672
- [TeamWin Recovery Project](https://github.com/TeamWin)

## License

Device tree sources are licensed under the Apache License 2.0 (see
[LICENSE](LICENSE)). Files with their own license headers (for example under
`bootctrl/`) remain under those licenses. Proprietary blobs remain the property
of their respective owners (MediaTek, Infinix, Trustonic).

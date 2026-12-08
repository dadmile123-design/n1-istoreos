#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# Pre-build & Post-build Deep Verification for Phicomm N1 Custom iStoreOS
# Usage:
#   bash scripts/verify-n1-build.sh pre  <openwrt-dir>
#   bash scripts/verify-n1-build.sh post <openwrt-dir> <output-dir>
# ==============================================================================

MODE="${1:-}"
TREE="${2:-}"
OUT_DIR="${3:-}"

if [ -z "${MODE}" ] || [ -z "${TREE}" ]; then
  echo "Usage: $0 <pre|post> <openwrt-dir> [output-dir]" >&2
  exit 1
fi

TREE="$(cd "${TREE}" && pwd)"

if [ "${MODE}" = "pre" ]; then
  echo "=== [PRE-CHECK] 编译前强制校验 .config 与固件物料 ==="
  CFG="${TREE}/.config"
  REQUIRED_SYMS=(
    "CONFIG_TARGET_amlogic=y"
    "CONFIG_TARGET_amlogic_meson=y"
    "CONFIG_TARGET_amlogic_meson_DEVICE_phicomm_n1=y"
    "CONFIG_PACKAGE_luci-app-store=y"
    "CONFIG_PACKAGE_uhttpd=y"
    "CONFIG_PACKAGE_uhttpd-mod-ubus=y"
    "CONFIG_PACKAGE_luci-mod-admin-full=y"
    "CONFIG_PACKAGE_luci-app-openclash=y"
    "CONFIG_PACKAGE_dnsmasq-full=y"
    "CONFIG_PACKAGE_kmod-sound-core=y"
    "CONFIG_PACKAGE_kmod-sound-soc-core=y"
    "CONFIG_PACKAGE_kmod-sound-meson-hdmi=y"
    "CONFIG_PACKAGE_kmod-usb-audio=y"
    "CONFIG_PACKAGE_kmod-usb-serial-option=y"
    "CONFIG_PACKAGE_alsa-lib=y"
    "CONFIG_PACKAGE_alsa-utils=y"
    "CONFIG_PACKAGE_adb=y"
    "CONFIG_BUILD_PATENTED=y"
    "CONFIG_PACKAGE_libopus=y"
    "CONFIG_PACKAGE_libv4l=y"
    "CONFIG_PACKAGE_libffmpeg-full=y"
    "CONFIG_PACKAGE_ffmpeg=y"
    "CONFIG_PACKAGE_ffprobe=y"
    "CONFIG_PACKAGE_v4l-utils=y"
    "CONFIG_PACKAGE_udpxy=y"
    "CONFIG_PACKAGE_luci-app-udpxy=y"
    "CONFIG_PACKAGE_minidlna=y"
    "CONFIG_PACKAGE_luci-app-minidlna=y"
    "CONFIG_PACKAGE_dockerd=y"
    "CONFIG_PACKAGE_luci-app-dockerman=y"
    "CONFIG_PACKAGE_zram-swap=y"
    "CONFIG_PACKAGE_kmod-usb-storage=y"
    "CONFIG_PACKAGE_kmod-fs-ntfs3=y"
    "CONFIG_PACKAGE_kmod-fs-exfat=y"
    "CONFIG_PACKAGE_iperf3=y"
  )

  MISSING=0
  for sym in "${REQUIRED_SYMS[@]}"; do
    if ! grep -qx "${sym}" "${CFG}"; then
      echo "  [FAIL] .config 缺少必须项: ${sym}" >&2
      MISSING=1
    else
      echo "  [OK] ${sym}"
    fi
  done

  # 确认未出现冲突项
  for bad in \
    "CONFIG_PACKAGE_dnsmasq=y" \
    "CONFIG_PACKAGE_libffmpeg-mini=y" \
    "CONFIG_PACKAGE_libffmpeg-audio-dec=y" \
    "CONFIG_PACKAGE_TAR_BZIP2=y" \
    "CONFIG_PACKAGE_TAR_XZ=y" \
    "CONFIG_PACKAGE_TAR_ZSTD=y"; do
    if grep -qx "${bad}" "${CFG}"; then
      echo "  [FAIL] 发现冲突项: ${bad}" >&2
      MISSING=1
    fi
  done

  # 确认 GXL VPU 解码固件已就位
  for fw in gxl_h264.bin gxl_hevc.bin gxl_hevc_mmu.bin gxl_vp9.bin; do
    if [ ! -s "${TREE}/files/lib/firmware/meson/vdec/${fw}" ]; then
      echo "  [FAIL] 缺少 VDEC 固件: files/lib/firmware/meson/vdec/${fw}" >&2
      MISSING=1
    else
      echo "  [FW OK] ${fw}"
    fi
  done

  if [ "${MISSING}" -ne 0 ]; then
    echo "ERROR: 编译前断言检查未通过，已中止！" >&2
    exit 1
  fi
  echo "✅ 编译前全部校验通过！"
  exit 0
fi

if [ "${MODE}" = "post" ]; then
  if [ -z "${OUT_DIR}" ]; then
    echo "ERROR: post 模式需要指定 output-dir" >&2
    exit 1
  fi
  mkdir -p "${OUT_DIR}"
  BIN_SRC="${TREE}/bin/targets/amlogic/meson"

  echo "=== [POST-CHECK 1/4] 校验目标固件与 Manifest ==="
  IMG_FILE="$(find "${BIN_SRC}" -maxdepth 1 -type f -name '*phicomm_n1*sysupgrade.img.gz' | head -n 1 || true)"
  MANIFEST_FILE="$(find "${BIN_SRC}" -maxdepth 1 -type f -name '*.manifest' | head -n 1 || true)"
  if [ -z "${IMG_FILE}" ] || [ -z "${MANIFEST_FILE}" ]; then
    echo "ERROR: 未找到 N1 sysupgrade.img.gz 或 manifest 文件！目录内容:" >&2
    ls -la "${BIN_SRC}" >&2 || true
    exit 1
  fi
  echo "  [OK] IMG: $(basename "${IMG_FILE}") ($(du -h "${IMG_FILE}" | awk '{print $1}'))"
  echo "  [OK] MANIFEST: $(basename "${MANIFEST_FILE}")"

  echo "=== [POST-CHECK 2/4] 校验 Manifest 包清单 ==="
  for pkg in \
    luci-app-store uhttpd uhttpd-mod-ubus luci-mod-admin-full \
    luci-app-openclash dnsmasq-full \
    kmod-sound-core kmod-sound-soc-core kmod-sound-meson-hdmi \
    kmod-usb-audio kmod-usb-serial-option \
    alsa-utils adb libffmpeg-full ffmpeg ffprobe v4l-utils \
    udpxy luci-app-udpxy minidlna luci-app-minidlna \
    dockerd luci-app-dockerman zram-swap smartdns; do
    if grep -qE "^${pkg} " "${MANIFEST_FILE}"; then
      echo "  [MANIFEST OK] $(grep -E "^${pkg} " "${MANIFEST_FILE}")"
    else
      echo "  [MANIFEST FAIL] 未找到包: ${pkg}" >&2
      exit 1
    fi
  done

  echo "=== [POST-CHECK 3/4] 校验实际编译后的 Linux 6.6 内核 .config ==="
  KCFG="$(find "${TREE}/build_dir" -maxdepth 4 -path '*/linux-amlogic_meson/linux-6.6.*/.config' | head -n 1 || true)"
  if [ -n "${KCFG}" ] && [ -f "${KCFG}" ]; then
    for ksym in \
      "CONFIG_DRM_MESON=y" \
      "CONFIG_DRM_MESON_DW_HDMI=y" \
      "CONFIG_VIDEO_MESON_VDEC=y" \
      "CONFIG_VIDEO_MESON_GE2D=y" \
      "CONFIG_DRM_LIMA=y" \
      "CONFIG_CEC_MESON_AO=y" \
      "CONFIG_SND_MESON_AIU=m" \
      "CONFIG_SND_MESON_GX_SOUND_CARD=m" \
      "CONFIG_SND_SOC_MESON_T9015=m" \
      "CONFIG_SND_SOC_SPDIF=m" \
      "CONFIG_SND_SOC_SIMPLE_AMPLIFIER=m" \
      "CONFIG_DRM_DW_HDMI_I2S_AUDIO=m" \
      "CONFIG_SND_SOC_HDMI_CODEC=m" \
      "CONFIG_SND_USB_AUDIO=m" \
      "CONFIG_USB_SERIAL_OPTION=m"; do
      if grep -qx "${ksym}" "${KCFG}"; then
        echo "  [KERNEL OK] ${ksym}"
      else
        echo "  [KERNEL FAIL] 内核实际未生效: ${ksym}" >&2
        grep -E "${ksym%=*}" "${KCFG}" >&2 || true
        exit 1
      fi
    done
  else
    echo "WARN: 未定位到内核 .config，跳过内核配置复核。"
  fi

  echo "=== [POST-CHECK 4/4] 实包校验 RootFS 内部驱动、固件与核心二进制 ==="
  ROOT_DIR="$(find "${TREE}/build_dir" -maxdepth 3 -type d -name 'root-amlogic' | head -n 1 || true)"
  if [ -n "${ROOT_DIR}" ] && [ -d "${ROOT_DIR}" ]; then
    for target in \
      "snd-soc-meson-gx-sound-card.ko" \
      "snd-soc-meson-t9015.ko" \
      "snd-soc-spdif-tx.ko" \
      "snd-soc-simple-amplifier.ko" \
      "snd-soc-meson-aiu.ko" \
      "dw-hdmi-i2s-audio.ko" \
      "snd-soc-hdmi-codec.ko" \
      "snd-usb-audio.ko" \
      "option.ko" \
      "gxl_h264.bin" \
      "gxl_hevc.bin" \
      "gxl_vp9.bin" \
      "aplay" \
      "arecord" \
      "adb" \
      "ffmpeg" \
      "v4l2-ctl" \
      "udpxy" \
      "uhttpd" \
      "dockerd" \
      "n1-media-check" \
      "99-n1-media-defaults"; do
      HIT="$(find "${ROOT_DIR}" -name "${target}" | head -n 1 || true)"
      if [ -n "${HIT}" ]; then
        echo "  [ROOTFS OK] ${target} -> ${HIT#${ROOT_DIR}}"
      else
        echo "  [ROOTFS FAIL] 根文件系统中未找到: ${target}" >&2
        exit 1
      fi
    done
    if [ -x "${ROOT_DIR}/etc/openclash/core/clash_meta" ]; then
      python3 -c "
hdr = open('${ROOT_DIR}/etc/openclash/core/clash_meta', 'rb').read(20)
assert hdr[:4] == b'\x7fELF' and hdr[18:20] == b'\xb7\x00', f'Invalid clash_meta ELF: {hdr[:8]!r}'
print('  [ROOTFS OK] /etc/openclash/core/clash_meta (valid ARM64 ELF)')
"
    else
      echo "  [INFO] /etc/openclash/core/clash_meta 未预置（开机后可在线下载）"
    fi
  fi

  STAMP="$(TZ=Asia/Shanghai date '+%Y.%m.%d_%H.%M')"
  rm -rf "${OUT_DIR:?}"/*
  cp -vf "${IMG_FILE}" "${OUT_DIR}/${STAMP}-$(basename "${IMG_FILE}")"
  cp -vf "${MANIFEST_FILE}" "${OUT_DIR}/${STAMP}-$(basename "${MANIFEST_FILE}")"
  (cd "${OUT_DIR}" && sha256sum *.img.gz *.manifest > SHA256SUMS.txt)

  echo "=================================================================="
  echo "✅ 斐讯 N1 定制 iStoreOS 全部编译与深度校验均已通过！"
  ls -lh "${OUT_DIR}"
  echo "=================================================================="
  exit 0
fi

echo "ERROR: 未知模式 '${MODE}' (应为 pre 或 post)" >&2
exit 1

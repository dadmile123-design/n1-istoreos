#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# Apply Phicomm N1 Media / HDMI Audio / VPU / OpenClash customizations
# Usage: bash scripts/apply-n1-media.sh <openwrt-istoreos-dir>
# ==============================================================================

if [ $# -ne 1 ]; then
  echo "Usage: $0 <openwrt-istoreos-dir>" >&2
  exit 1
fi

TREE="$(cd "$1" && pwd)"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

echo "=== [1/5] 注册 Amlogic Meson HDMI 音频内核模块包 (kmod-sound-meson-hdmi) ==="
cp -vf "${REPO_DIR}/patches/meson-audio.mk" "${TREE}/package/kernel/linux/modules/meson-audio.mk"

echo "=== [2/5] 修补 Amlogic 6.6 内核配置 (开启 VDEC 硬解 / GE2D / Lima GPU / IR，解除 HDMI 音频屏蔽) ==="
AML_CFG="${TREE}/target/linux/amlogic/config-6.6"
MESON_CFG="${TREE}/target/linux/amlogic/meson/config-6.6"

if [ ! -f "${MESON_CFG}" ]; then
  echo "ERROR: 未找到 ${MESON_CFG}，请确认使用的是 istoreos-24.10 分支！" >&2
  exit 1
fi

# 1) 解除 target/linux/amlogic/config-6.6 中对 Meson 音频驱动的禁用行，交由 kmod-sound-meson-hdmi 按模块编译
if [ -f "${AML_CFG}" ]; then
  sed -i \
    -e '/^# CONFIG_DRM_DW_HDMI_I2S_AUDIO is not set$/d' \
    -e '/^# CONFIG_SND_MESON_AIU is not set$/d' \
    -e '/^# CONFIG_SND_MESON_GX_SOUND_CARD is not set$/d' \
    -e '/^# CONFIG_SND_MESON_CARD_UTILS is not set$/d' \
    -e '/^# CONFIG_SND_MESON_CODEC_GLUE is not set$/d' \
    -e '/^# CONFIG_SND_SOC_MESON_T9015 is not set$/d' \
    "${AML_CFG}"
fi

# 2) 在 target/linux/amlogic/meson/config-6.6 中移除屏蔽项并开启内置 S905D 硬解 VPU / GE2D / GPU / IR / 音频辅助 codec
sed -i \
  -e '/^# CONFIG_DRM_DW_HDMI_I2S_AUDIO is not set$/d' \
  -e '/^# CONFIG_VIDEO_MESON_GE2D is not set$/d' \
  -e '/^# CONFIG_IR_MESON is not set$/d' \
  -e '/^# CONFIG_STAGING is not set$/d' \
  -e '/^# CONFIG_STAGING_MEDIA is not set$/d' \
  -e '/^# CONFIG_VIDEO_MESON_VDEC is not set$/d' \
  -e '/^# CONFIG_DRM_LIMA is not set$/d' \
  -e '/^# CONFIG_SND_SOC_SPDIF is not set$/d' \
  -e '/^# CONFIG_SND_SOC_SIMPLE_AMPLIFIER is not set$/d' \
  "${MESON_CFG}"

ensure_kcfg() {
  local file="$1"
  local sym="$2"
  local val="$3"
  if grep -qE "^(${sym}=|# ${sym} is not set)" "${file}"; then
    sed -i "s|^.*${sym}.*|${sym}=${val}|" "${file}"
  else
    echo "${sym}=${val}" >> "${file}"
  fi
}

# DRM & MEDIA_SUPPORT 在原生 meson/config-6.6 中已为 =y，以下驱动直接编入内核最稳且零 .ko 冲突
ensure_kcfg "${MESON_CFG}" "CONFIG_VIDEO_DEV" "y"
ensure_kcfg "${MESON_CFG}" "CONFIG_STAGING" "y"
ensure_kcfg "${MESON_CFG}" "CONFIG_STAGING_MEDIA" "y"
ensure_kcfg "${MESON_CFG}" "CONFIG_VIDEO_MESON_VDEC" "y"
ensure_kcfg "${MESON_CFG}" "CONFIG_VIDEO_MESON_GE2D" "y"
ensure_kcfg "${MESON_CFG}" "CONFIG_DRM_LIMA" "y"
ensure_kcfg "${MESON_CFG}" "CONFIG_RC_CORE" "y"
ensure_kcfg "${MESON_CFG}" "CONFIG_RC_DEVICES" "y"
ensure_kcfg "${MESON_CFG}" "CONFIG_IR_MESON" "y"
# N1 /sound 设备树额外依赖 spdif-dit 与 simple-audio-amplifier，内置以确保 gx-sound-card 一次探针成功
ensure_kcfg "${MESON_CFG}" "CONFIG_SND_SOC_SPDIF" "y"
ensure_kcfg "${MESON_CFG}" "CONFIG_SND_SOC_SIMPLE_AMPLIFIER" "y"

# 3) 开启 CONFIG_STAGING / STAGING_MEDIA / RC_DEVICES 会暴露新子选项；
#    在 Kernel/Configure/Default 拷贝 .config 后自动执行一次 olddefconfig 补齐默认值，避免无交互终端 oldconfig EOF 报错
KDEF_MK="${TREE}/include/kernel-defaults.mk"
if [ -f "${KDEF_MK}" ] && ! grep -q "olddefconfig" "${KDEF_MK}"; then
  python3 -c '
p = "'"${KDEF_MK}"'"
s = open(p, "r", encoding="utf-8").read()
old = "\t\tcp $(LINUX_DIR)/.config.set $(LINUX_DIR)/.config.prev; \\\n\t}"
new = "\t\tcp $(LINUX_DIR)/.config.set $(LINUX_DIR)/.config.prev; \\\n\t\t$(KERNEL_MAKE) olddefconfig; \\\n\t}"
assert old in s, "Expected .config.prev block not found in kernel-defaults.mk"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("  [OK] Patched include/kernel-defaults.mk with olddefconfig")
'
fi

echo "=== [3/5] 拉取晶晨 S905D (GXL) VPU 硬件解码固件 (/lib/firmware/meson/vdec) ==="
VDEC_DIR="${TREE}/files/lib/firmware/meson/vdec"
mkdir -p "${VDEC_DIR}"
GXL_BINS=(
  "gxl_h263.bin"
  "gxl_h264.bin"
  "gxl_hevc.bin"
  "gxl_hevc_mmu.bin"
  "gxl_mjpeg.bin"
  "gxl_mpeg12.bin"
  "gxl_mpeg4_5.bin"
  "gxl_vp9.bin"
)

for fw in "${GXL_BINS[@]}"; do
  if [ -s "${VDEC_DIR}/${fw}" ]; then
    echo "  [CACHED] ${fw}"
    continue
  fi
  OK=0
  for base in \
    "https://raw.githubusercontent.com/ophub/firmware/main/firmware/meson/vdec" \
    "https://git.kernel.org/pub/scm/linux/kernel/git/firmware/linux-firmware.git/plain/meson/vdec"; do
    if curl -fsSL --retry 3 --max-time 30 "${base}/${fw}" -o "${VDEC_DIR}/${fw}"; then
      if [ -s "${VDEC_DIR}/${fw}" ]; then
        echo "  [OK] ${fw} ($(wc -c < "${VDEC_DIR}/${fw}") bytes)"
        OK=1
        break
      fi
    fi
  done
  if [ "${OK}" -ne 1 ]; then
    echo "ERROR: 无法下载晶晨 VDEC 解码固件: ${fw}" >&2
    exit 1
  fi
done

echo "=== [4/5] 集成 vernesong/OpenClash 并预置 Mihomo (Clash Meta) arm64 内核 ==="
OC_DIR="${TREE}/package/luci-app-openclash"
if [ ! -d "${OC_DIR}" ]; then
  TMP_OC="$(mktemp -d)"
  git clone --depth 1 --filter=blob:none --sparse https://github.com/vernesong/OpenClash.git "${TMP_OC}"
  git -C "${TMP_OC}" sparse-checkout set luci-app-openclash
  cp -a "${TMP_OC}/luci-app-openclash" "${OC_DIR}"
  rm -rf "${TMP_OC}"
fi

# 预置 Mihomo (Clash Meta) arm64 核心到 /etc/openclash/core/clash_meta，开机即用
CORE_DIR="${TREE}/files/etc/openclash/core"
mkdir -p "${CORE_DIR}"
rm -f "${CORE_DIR}/clash_meta"
META_URL="https://raw.githubusercontent.com/vernesong/OpenClash/core/master/meta/clash-linux-arm64.tar.gz"
TMP_CORE="$(mktemp -d)"
mkdir -p "${TMP_CORE}/ex"
echo "  Downloading OpenClash Mihomo arm64 core..."
if curl -fsSL --retry 3 --max-time 60 "${META_URL}" -o "${TMP_CORE}/clash_meta.tar.gz"; then
  tar -xzf "${TMP_CORE}/clash_meta.tar.gz" -C "${TMP_CORE}/ex"
  FOUND_BIN="$(find "${TMP_CORE}/ex" -type f | head -n 1 || true)"
  if [ -n "${FOUND_BIN}" ]; then
    cp -f "${FOUND_BIN}" "${CORE_DIR}/clash_meta"
    chmod 0755 "${CORE_DIR}/clash_meta"
    python3 -c "
p = '${CORE_DIR}/clash_meta'
hdr = open(p, 'rb').read(20)
assert hdr[:4] == b'\x7fELF', f'Not an ELF binary! hdr={hdr[:8]!r}'
assert hdr[18] == 0xb7 and hdr[19] == 0x00, f'Not AArch64 ELF! machine={hdr[18:20].hex()}'
print('  [OK] Verified ARM64 ELF clash_meta')
"
    echo "  [OK] Preloaded clash_meta ($(du -h "${CORE_DIR}/clash_meta" | awk '{print $1}'))"
  else
    echo "ERROR: 压缩包中未找到 clash 二进制！" >&2
    exit 1
  fi
else
  echo "WARN: 预下载 clash_meta 失败，首次启动后可在 OpenClash 页面在线下载。"
fi
rm -rf "${TMP_CORE}"

echo "=== [5/5] 注入 N1 硬件自检脚本与开机默认配置 ==="
mkdir -p "${TREE}/files/usr/bin" "${TREE}/files/etc/uci-defaults"
cp -vf "${REPO_DIR}/files/usr/bin/n1-media-check" "${TREE}/files/usr/bin/n1-media-check"
chmod 0755 "${TREE}/files/usr/bin/n1-media-check"
cp -vf "${REPO_DIR}/files/etc/uci-defaults/99-n1-media-defaults" "${TREE}/files/etc/uci-defaults/99-n1-media-defaults"
chmod 0755 "${TREE}/files/etc/uci-defaults/99-n1-media-defaults"

echo "✅ N1 定制补丁、解码固件、OpenClash 与自检脚本均已就绪！"

# SPDX-License-Identifier: GPL-2.0-only
#
# Amlogic Meson GX/GXL (Phicomm N1 / S905D) HDMI Audio kernel modules
# Packaged as modules (=m) so kmod-sound-core & kmod-usb-audio build cleanly
# alongside HDMI audio without symbol/file conflicts.

define KernelPackage/sound-meson-hdmi
  SUBMENU:=$(SOUND_MENU)
  TITLE:=Amlogic Meson GX/GXL HDMI Audio support (Phicomm N1)
  DEPENDS:=@TARGET_amlogic +kmod-sound-core +kmod-sound-soc-core
  KCONFIG:= \
	CONFIG_SND_PCM_IEC958=y \
	CONFIG_SND_SOC_HDMI_CODEC \
	CONFIG_SND_SOC_SPDIF \
	CONFIG_SND_SOC_SIMPLE_AMPLIFIER \
	CONFIG_DRM_DW_HDMI_I2S_AUDIO \
	CONFIG_SND_MESON_CARD_UTILS \
	CONFIG_SND_MESON_CODEC_GLUE \
	CONFIG_SND_MESON_AIU \
	CONFIG_SND_MESON_GX_SOUND_CARD \
	CONFIG_SND_SOC_MESON_T9015
  FILES:= \
	$(LINUX_DIR)/sound/soc/codecs/snd-soc-hdmi-codec.ko \
	$(LINUX_DIR)/sound/soc/codecs/snd-soc-spdif-tx.ko \
	$(LINUX_DIR)/sound/soc/codecs/snd-soc-spdif-rx.ko \
	$(LINUX_DIR)/sound/soc/codecs/snd-soc-simple-amplifier.ko \
	$(LINUX_DIR)/drivers/gpu/drm/bridge/synopsys/dw-hdmi-i2s-audio.ko \
	$(LINUX_DIR)/sound/soc/meson/snd-soc-meson-card-utils.ko \
	$(LINUX_DIR)/sound/soc/meson/snd-soc-meson-codec-glue.ko \
	$(LINUX_DIR)/sound/soc/meson/snd-soc-meson-aiu.ko \
	$(LINUX_DIR)/sound/soc/meson/snd-soc-meson-gx-sound-card.ko \
	$(LINUX_DIR)/sound/soc/meson/snd-soc-meson-t9015.ko
  AUTOLOAD:=$(call AutoProbe,snd-soc-hdmi-codec snd-soc-spdif-tx snd-soc-simple-amplifier dw-hdmi-i2s-audio snd-soc-meson-card-utils snd-soc-meson-codec-glue snd-soc-meson-aiu snd-soc-meson-gx-sound-card snd-soc-meson-t9015)
endef

define KernelPackage/sound-meson-hdmi/description
  Kernel modules for Amlogic Meson GX/GXL (S905D / Phicomm N1) HDMI audio output
  (AIU, DW-HDMI I2S audio bridge, HDMI codec, and GX sound card).
endef

$(eval $(call KernelPackage,sound-meson-hdmi))

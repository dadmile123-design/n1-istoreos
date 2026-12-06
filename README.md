# 斐讯 N1（Amlogic S905D）定制 iStoreOS 24.10 编译工程

本工程基于 **iStoreOS 官方原生 `amlogic/meson` (`phicomm_n1`) 目标（Linux 6.6 LTS）** 定制，专为斐讯 N1 打造：**旁路由 + 全套 HDMI 音频/4K VPU 硬件解码驱动通道 + 大疆 4G 模块 USB 驱动 + 内置 OpenClash + Docker 容器支持**。

## 一、核心定制内容

1. **原生 iStoreOS 旁路由栈**：
   - iStore 应用商店、QuickStart 首页、Argon 主题、TTYD 终端、SmartDNS、Tailscale、UPnP
   - 内置 **OpenClash**（`dnsmasq-full` + `nftables/tproxy`），并自动预置 **Mihomo (Clash Meta) arm64 内核**到 `/etc/openclash/core/clash_meta`
2. **HDMI 显示 + S905D 视频硬解 VPU + HDMI 音频底层（为后续电视直播软件铺好完整驱动）**：
   - HDMI 2.0 显示驱动（`CONFIG_DRM_MESON=y`、`CONFIG_DRM_MESON_DW_HDMI=y`）与 HDMI-CEC 遥控（`CONFIG_CEC_MESON_AO=y`）
   - 晶晨 S905D 视频硬解 VPU（`CONFIG_VIDEO_MESON_VDEC=y`、`CONFIG_VIDEO_MESON_GE2D=y`）+ Mali-450 开源 GPU（`CONFIG_DRM_LIMA=y`）+ 完整 GXL 解码固件 `/lib/firmware/meson/vdec/gxl_*.bin`
   - 定制内核模块包 **`kmod-sound-meson-hdmi`**（`snd-soc-meson-gx-sound-card` + `snd-soc-meson-aiu` + `dw-hdmi-i2s-audio` + `snd-soc-hdmi-codec` + `snd-pcm-iec958`），开机自动探测加载
   - `libffmpeg-full`、`ffmpeg`、`ffprobe`、`v4l-utils`、`alsa-lib`、`alsa-utils`
3. **大疆 4G 模块（QDC507）兼容 + 流媒体转发 + Docker**：
   - `kmod-usb-audio`、`kmod-usb-serial-option`、`kmod-usb-net-qmi-wwan/rndis/cdc-ether/cdc-ncm`、`adb`、`usbutils`
   - `udpxy` + `luci-app-udpxy`、`minidlna` + `luci-app-minidlna`、`samba4`
   - `docker`、`dockerd`、`docker-compose`、`luci-app-dockerman`、`zram-swap`（适配 N1 2GB 内存）

## 二、GitHub Actions 云编译步骤

1. 在 GitHub 新建一个仓库（例如 `n1-istoreos-media`），把本目录（`d:\项目\OPENCLASH\n1-istoreos\`）下全部文件推送上去：
   - `.github/workflows/build-n1-istoreos.yml`
   - `config/n1-media.seed`
   - `patches/meson-audio.mk`
   - `scripts/apply-n1-media.sh`
   - `scripts/verify-n1-build.sh`
   - `files/usr/bin/n1-media-check`
2. 进入仓库 **Actions** 页面 → 选择 **Build Phicomm N1 Custom iStoreOS (Media + Audio + OpenClash)** → 点击 **Run workflow**。
3. 云编译会自动完成：
   - **编译前强制断言**（缺包或冲突立即中止）；
   - **编译后四重验尸**（Manifest 包清单 + 实际编译内核 `.config` + 根文件系统 `.ko`/固件/二进制存在性校验 + `SHA256SUMS.txt`）。
4. 编译成功后，在本次运行的 **Artifacts** 下载 `phicomm-n1-istoreos-media-openclash`（内含 `*-amlogic-meson-phicomm_n1-squashfs-sysupgrade.img.gz`）。

## 三、U 盘无损启动与实机验收

1. 解压 `.img.gz`（或直接用 **BalenaEtcher / Rufus**）写入一个高速 U 盘。
2. 将 U 盘插入 N1 **靠近 HDMI / 网口一侧的 USB 口**，接上网线和 HDMI 线通电启动。
3. 默认后台地址：`http://192.168.100.1`（账号 `root`，密码 `password`）。
4. SSH 登录后运行内置自检命令：
   ```sh
   n1-media-check
   ```
   确认 `/dev/dri/card0`、`/dev/video*`（`meson-vdec`）、`/proc/asound/cards`（HDMI 声卡与 USB 声卡）、`/lib/firmware/meson/vdec/gxl_*.bin`、`ffmpeg`、`adb`、`dockerd`、OpenClash 内核全部显示 `[OK]`。
5. U 盘验证全部正常后，即可部署 Docker 版 HDMI 电视直播播放器，并按需写入 N1 内置 eMMC。

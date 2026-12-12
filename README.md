# Aliyun AP8220 ImmortalWrt SNAPSHOT (Qualcomm NSS) 云编译仓库

专为 **阿里云 AP8220（IPQ8071 / 2GB RAM / 512MB NAND）** 打造的模块化 ImmortalWrt SNAPSHOT（`apk` 包管理 + Qualcomm NSS 硬件加速）云编译仓库。

默认仅启用 3 个核心插件（精简干净，不预装 `upnp` / `wol` / `autoreboot` 等非必需应用，可在 `plugins.txt` 中按需取消注释开启）：
- **OpenClash**（预置最新版 Mihomo / Clash Meta `arm64` 内核）
- **Tailscale**（原生 `tailscale` + `luci-app-tailscale-community` 中文界面）
- **Aurora 主题**（`luci-theme-aurora` + `luci-app-aurora-config`，默认布局为 **下拉菜单 `dropdown`**）
- **Qualcomm NSS 硬件加速 + 全量常用 `kmod` 底座**（不装 `ua3f`，但保留其及常见代理/网络插件所需的全部内核模块）

---

## 目录结构一览

```text
.
├── settings.env                  # 【最常改】个人默认设置（IP、主机名、密码、2.4G/5G Wi-Fi、主题布局）
├── plugins.txt                   # 【最常改】DIY 插件清单（一行一个，# 注释禁用，-pkg 强制移除）
├── packages.tsv                  # 第三方外部插件仓库登记表（仅在 plugins.txt 启用时按需拉取）
├── configs/
│   ├── base/
│   │   ├── common.config         # 核心编译参数、LuCI 中文与常用 CLI 工具
│   │   └── kmods.config          # 全量内核模块底座（网络/代理/VPN/存储/USB 等）
│   ├── features/
│   │   ├── openclash.config      # OpenClash 及依赖（dnsmasq-full / ruby / nft-tproxy）
│   │   ├── tailscale.config      # Tailscale 社区版及依赖
│   │   └── aurora.config         # Aurora 主题及配置插件
│   ├── targets/
│   │   └── ap8220.config         # 纯净 AP8220 单机型目标配置（qualcommax/ipq807x）
│   └── local.config              # （已 gitignore）本地私有覆盖配置
├── scripts/
│   ├── lib/common.sh             # 公共函数库（配置加载、插件解析、带 Token 的 GitHub API 请求）
│   ├── sync-packages.sh          # 按 plugins.txt 从 packages.tsv 按需拉取外部插件并刷新 feeds
│   ├── assemble-config.sh        # 分层合并 .config、执行 make defconfig 并校验必选插件未丢失
│   ├── apply-defaults.sh         # 生成 /etc/uci-defaults/99-custom-defaults 与系统调优覆盖文件
│   ├── collect-firmware.sh       # 仅筛选收集 factory.ubi 与 sysupgrade.bin 并生成 Release 说明
│   └── hooks.d/                  # 按插件启用状态触发的构建钩子（Mihomo 内核预置、Aurora 模板）
└── .github/workflows/
    ├── build.yml                 # 每两月自动编译 / 手动编译（三层缓存、支持 dry_run 校验、安全清理旧版）
    └── cache-clean.yml           # 每季度 / 手动清理 Actions 缓存（绝不误删 Release）
```

---

## 3 步快速自定义

### 第 1 步：修改基础设置（[`settings.env`](settings.env)）

打开 [`settings.env`](settings.env) 即可一站式修改出厂默认值：

| 配置项 | 默认值 | 说明 |
| :--- | :--- | :--- |
| `WRT_REPO` / `WRT_BRANCH` | `VIKINGYFY/immortalwrt` / `main` | 上游 ImmortalWrt NSS 源码与分支 |
| `LAN_IP` | `192.168.2.1` | 路由器后台管理地址 |
| `HOSTNAME` | `HomeCloud` | 主机名 |
| `ROOT_PASSWORD` | `""`（空） | 留空表示无密码；可填明文，或通过 GitHub **Actions Secrets**（`ROOT_PASSWORD`）安全注入 |
| `WIFI_COUNTRY` | `US` | 无线国家代码（AP8220 `ath11k` 自管固件下 `US` 可同时解锁 2.4G 与 5G UNII-3 最高 30 dBm 满血功率且终端兼容性最佳；`AU` 会将 2.4G 限制在 20 dBm） |
| `WIFI_2G_SSID` / `WIFI_2G_PASSWORD` | `HomeCloud-2.4G` / `""` | 2.4G Wi-Fi（默认信道 `1`、`HE20`、`TXPOWER="max"`；留空开放，>=8 位启用 `psk2+ccmp`；支持 Secrets `WIFI_2G_PASSWORD`） |
| `WIFI_5G_SSID` / `WIFI_5G_PASSWORD` | `HomeCloud-5G` / `""` | 5G Wi-Fi（默认信道 `149`、`HE80`、`TXPOWER="max"`；自动按频段匹配射频；支持 Secrets `WIFI_5G_PASSWORD`） |
| `WIFI_CELL_DENSITY` / `WIFI_MU_BEAMFORMER` | `0` / `true` | `cell_density=0` 最大覆盖灵敏度，默认开启 MU-MIMO 与 SU/MU Beamforming |
| `WIFI_ROAMING` / `WIFI_MOBILITY_DOMAIN` / `WIFI_NASID` | `true` / `3607` / `ap8220` | 双频 802.11k/v/r 无缝漫游参数（与 `immortalwrt-360t7` 默认配对对齐） |
| `LUCI_THEME` / `AURORA_NAV_LAYOUT` | `aurora` / `dropdown` | 默认主题与 Aurora 导航栏布局（`dropdown` / `mega-menu` / `sidebar`） |
| `KEEP_RELEASES` | `3` | 发布新固件成功后保留的最近 Release 数量 |

> **安全提示**：如果是公开仓库，建议将 `settings.env` 中的密码留空，改在仓库 **Settings -> Secrets and variables -> Actions** 中配置 `ROOT_PASSWORD`、`WIFI_2G_PASSWORD`、`WIFI_5G_PASSWORD`，编译时会自动覆盖且不暴露在代码与日志中。

### 第 2 步：增删 DIY 插件（[`plugins.txt`](plugins.txt)）

打开 [`plugins.txt`](plugins.txt)，**一行一个包名**：
- 取消 `#` 注释或直接新增一行包名即可启用（如 `luci-app-mosdns`）
- 加上 `#` 注释即可移除（对应外部仓库也会自动跳过克隆，加快编译）
- 前缀 `-` 可强制关闭默认依赖包（如 `-luci-app-attendedsysupgrade`）
- 如需引入官方 feeds 中没有的第三方插件，在 [`packages.tsv`](packages.tsv) 中追加一行 `pkg_name\trepo\tbranch\tmode\tsubdir\treplace_paths` 即可被自动识别与按需拉取。

### 第 3 步：触发编译（自动 / 手动）

- **自动编译**：每两个月自动运行一次（1/3/5/7/9/11 月 1 日 05:00 CST）。若上游源码与本仓库自上次 Release 以来均无新提交，将自动跳过以节省额度。
- **手动编译**：进入仓库 **Actions -> Build AP8220 Firmware -> Run workflow**：
  - `dry_run = true`：仅同步插件、生成并校验 `.config`，将 `.config` 与 `diffconfig.txt` 上传至 **Artifacts**，不执行耗时编译、不发布 Release。
  - `lan_ip` / `hostname` / `extra_plugins`：支持单次编译临时覆盖参数，无需修改代码。
  - 编译并成功发布新 Release 后，才会自动清理超出 `KEEP_RELEASES` 数量的旧版 Release 与 Tag，确保任何情况下都不会丢失最后一个可用固件。

---

## 刷机说明

每次 Release 仅上传两个纯净固件文件，请按场景选择：

| 文件名 | 适用场景 |
| :--- | :--- |
| `ImmortalWrt-AP8220-NSS-*-factory.ubi` | **U-Boot Web 恢复页面** 首次刷入或救砖 |
| `ImmortalWrt-AP8220-NSS-*-sysupgrade.bin` | **ImmortalWrt / OpenWrt Web 后台（系统 -> 备份与升级）** 或 **过渡固件** 升级 |

- 首次刷机或跨大版本升级建议 **取消勾选“保留配置”**，让 `/etc/uci-defaults/99-custom-defaults` 完整生效（自动配置 LAN IP、双频 Wi-Fi、Aurora 下拉菜单与 NSS 参数）。
- 刷入后访问 `http://192.168.2.1`（或自定义 `LAN_IP`），默认 root 密码为空（若已配置 Secrets 则使用对应密码）。

---

## 无线性能与满血功率优化

针对 AP8220（IPQ8071 / 2GB RAM / `ath11k`）默认内置以下无线性能调优：

- **Qualcomm NSS Wi-Fi 硬件卸载 + 2GB 完整内存池**：基于 `VIKINGYFY/immortalwrt` (`main`) 原生启用 `ath11k` NSS 卸载（`nss_offload=1`），不施加 256MB/512MB 低内存上限，充分利用 2GB RAM 缓冲池。
- **完整无线组件栈**：编译期预装完整版 **`wpad-openssl`**（支持 WPA2/WPA3-SAE 与完整 802.11r/k/v，禁用精简版 `wpad-basic-*` / `wpad-mini`）、**`iw-full`** 与 **`wireless-regdb`**。
- **多核中断均衡**：默认启用 **`irqbalance`** 并保持 `network.globals.packet_steering='0'`，将 `ath11k` 与 NSS 中断均衡分配到 4 核 A53，同时避免软件分流与 NSS 冲突。
- **满血功率与射频调优**（均可在 `settings.env` 调整）：
  - `WIFI_COUNTRY="US"` + `WIFI_2G_TXPOWER="max"` / `WIFI_5G_TXPOWER="max"`（不人为限幅，直接跑满 `ath11k` 自管固件与硬件 BDF 上限；在 `US` 区域下同时解锁 **2.4G（信道 1–11）与 5G UNII-3（信道 149–161）双频最高 30 dBm / 1000 mW** 且所有终端兼容良好，相比 `AU` 将 2.4G 限制在 20 dBm 表现更优）。
  - 5G 默认锁定非 DFS 的 **UNII-3 信道 `149` + `HE80`**（无雷达避让断流，满血 30 dBm，避免 `HE160` 触发 DFS 与 24 dBm 降功率）；2.4G 默认锁定信道 **`1`** + `HE20`。
  - 默认 `WIFI_CELL_DENSITY="0"`（最大覆盖与接收灵敏度）并开启 **`WIFI_MU_BEAMFORMER="true"`**（MU-MIMO 与 SU/MU Beamforming）。

---

## 与 `immortalwrt-360t7` 有线中继无缝漫游配对（LAN to LAN）

本仓库的无线漫游参数已与 [`ChingningLam/immortalwrt-360t7`](https://github.com/ChingningLam/immortalwrt-360t7) 有线 AP 固件默认对齐，开箱即可组建无冲突双频 802.11r/k/v 无缝漫游网络：

- **预对齐参数**：完整 `wpad-openssl`、`WIFI_ROAMING="true"`、`WIFI_MOBILITY_DOMAIN="3607"`、`WIFI_NASID="ap8220"`、`ft_over_ds=0`、`ft_psk_generate_local=1`、`reassociation_deadline=20000`，以及双频 802.11k（`rrm_neighbor_report=1`、`rrm_beacon_report=1`）与 802.11v（`bss_transition=1`）。
- **天然错开信道，零同频干扰**：
  - **AP8220（主路由）**：5G 信道 **`149`** (`HE80`) / 2.4G 信道 **`1`** (`HE20`)
  - **360T7（有线 AP）**：5G 信道 **`36`** (`HE80`) / 2.4G 信道 **`11`** (`HE20`)
- **重要提示（802.11r 需要 WPA2 密码）**：802.11r 快速切换要求加密方式为 `psk2+ccmp`。当 `WIFI_2G_PASSWORD` / `WIFI_5G_PASSWORD` 留空（开放网络）时仅启用 802.11k/v；在 `settings.env`（或 GitHub Secrets / LuCI 无线页面）填入 >=8 位密码后，802.11r 将自动生效。
- **360T7 一键配对命令**（将主路由 LAN 口网线接入 360T7 的 LAN 口后，在 360T7 SSH 中执行，SSID 与密码需与 AP8220 一致）：
  ```sh
  360t7-ap-setup -s "<5G-SSID>" -S "<2.4G-SSID>" -k "<password>" -i 192.168.2.2 -g 192.168.2.1 -m 3607 -n 360t7
  ```
- **可选 DAWN 主动踢弱信号**：建议先使用纯 802.11r/k/v 体验（稳定低开销）；如后续需要弱信号主动引导，可在 [`plugins.txt`](plugins.txt) 中取消注释 `# dawn` 与 `# luci-app-dawn` 即可一键编入。

---

## 硬件加速与 kmod 说明

- **Qualcomm NSS 全栈加速**：基于 `VIKINGYFY/immortalwrt` (`main`)，原生启用 `qca-nss-drv`、`qca-nss-ecm`、`qca-nss-pppoe` 与 `ath11k` Wi-Fi 卸载；默认关闭 `packet_steering` 且**不要**在防火墙中同时勾选软件流量分载（Software Flow Offloading）。
- **OpenClash 建议**：推荐使用 **TUN 模式（Mihomo 内核）**，代理流量经 `tun` 由 CPU 处理，直连流量与 PPPoE/Wi-Fi 仍走 NSS 硬件加速，兼顾稳定与低占用。
- **Tailscale 社区版**：直接采用 ImmortalWrt 官方源内置的 `tailscale` + `luci-app-tailscale-community`（纯 `ucode`、适配 `apk`），并预置 `net.ipv4.conf.{all,default}.rp_filter=0` 避免子网路由 / Exit Node 与 NSS 产生非对称路由丢包。
- **全量 `kmod` 底座**：[`configs/base/kmods.config`](configs/base/kmods.config) 保留完整的网络、Netfilter/nftables、代理/UA3F 依赖、QoS/CAKE、BBR、Fullcone、VPN/隧道、USB 与文件系统内核模块，避免在 `apk` SNAPSHOT 固件上后续安装插件时因 `vermagic` 缺失内核依赖。

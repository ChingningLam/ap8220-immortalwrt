# 阿里云 AP8220 ImmortalWrt 固件

专为阿里云 AP8220（IPQ8071 / 2GB + 512MB）打造的 ImmortalWrt 高通 NSS 固件，开箱即用，前往 **[Releases](../../releases)** 下载即可刷入。

## 默认信息

| 项目 | 默认值 |
| :--- | :--- |
| **管理地址** | `http://192.168.2.1`（主机名 `HomeCloud`） |
| **账号 / 密码** | `root` / 无密码（留空） |
| **默认 Wi-Fi** | `HomeCloud-2.4G` / `HomeCloud-5G`（开放无密码） |
| **界面主题** | Aurora（简体中文，下拉菜单布局） |
| **源码基线** | `VIKINGYFY/immortalwrt`（`main` / `apk`） |

## 已预装与核心特性

- **OpenClash**：已内置最新 Mihomo 内核，开箱可用（建议 TUN 模式）
- **Tailscale**：原生社区版中文界面，开箱即连
- **Aurora 主题**：中文界面，默认下拉菜单布局
- **满血性能底座**：高通 NSS 硬件加速 + 满血无线功率 + 802.11r/k/v 漫游就绪 + 全量常用 `kmod` 底座

## 下载与刷机

| 固件文件 | 适用场景 |
| :--- | :--- |
| `*-factory.ubi` | **U-Boot** 首次刷入或救砖 |
| `*-sysupgrade.bin` | **Web 后台（系统 → 备份与升级）** 或过渡固件升级 |

- 首次刷入或跨版本升级，建议取消勾选 **「保留配置」**。
- 进后台后建议第一时间设置登录密码和 Wi-Fi 密码（设置 WPA2 密码后 802.11r 快速漫游会自动生效）。

---

## 自行定制与云编译（Fork 后使用）

1. **改默认配置**：编辑 [`settings.env`](settings.env) 修改管理 IP、主机名、密码、双频 Wi-Fi 与主题布局（密码默认留空，可直接明文填写，或在仓库 **Settings → Secrets → Actions** 中配置 `ROOT_PASSWORD` / `WIFI_2G_PASSWORD` / `WIFI_5G_PASSWORD` 覆盖）。
2. **增删插件**：编辑 [`plugins.txt`](plugins.txt) 一行一个包名（取消 `#` 启用、加 `#` 移除、`-包名` 强制禁用）；引入官方源外的新插件时在 [`packages.tsv`](packages.tsv) 补一行仓库记录即可。
3. **触发编译**：进入 **Actions → Build AP8220 Firmware → Run workflow**（勾选 `dry_run` 可只校验 `.config` 并输出 Artifacts；默认每两个月有更新时自动编译，成功发布后保留最近 `3` 个 Release）。

<details>
<summary>进阶参考：无线调优、漫游配对、目录结构与 CI 架构</summary>

### 日常使用与调优说明

- **OpenClash 与 NSS 配合**：推荐使用内置 Mihomo 内核的 **TUN 模式**，代理流量走 CPU、直连与 PPPoE / Wi-Fi 仍走 NSS 硬件加速；防火墙中**不要**同时勾选「软件流量分载（Software Flow Offloading）」。
- **Tailscale 子网路由 / Exit Node**：已预置 `net.ipv4.conf.{all,default}.rp_filter=0` 适配 NSS 转发，避免非对称路由丢包。
- **扩展底座**：[`configs/base/kmods.config`](configs/base/kmods.config) 预编译全量常用 `kmod` 与轻量 eBPF/XDP 内核支持（不装 `ua3f` 但保留其及常见代理/网络插件所需的全部内核依赖），避免 `apk` SNAPSHOT 后续安装插件时因 `vermagic` 缺内核模块。

### 无线满血功率与 `immortalwrt-360t7` 有线漫游配对

- **无线硬件栈**：基于 `VIKINGYFY/immortalwrt` (`main`) 原生启用 `ath11k` NSS Wi-Fi 卸载（`nss_offload=1`）与 2GB RAM 完整内存池；编译期内置完整 `wpad-openssl`（移除 `wpad-basic-*`）、`iw-full`、`wireless-regdb`，运行时开启 `irqbalance` 并保持 `network.globals.packet_steering='0'`。
- **双频满血功率与信道**：AP8220 的 `ath11k` 为自管区域固件，默认 `WIFI_COUNTRY="US"` 可同时解锁 **2.4G（信道 1–11）与 5G UNII-3（信道 149–161）双频最高 30 dBm（1000 mW）** 且终端兼容性佳（`AU` 会将 2.4G 限制在 20 dBm）。配合 `WIFI_2G_TXPOWER="max"` / `WIFI_5G_TXPOWER="max"`、`WIFI_CELL_DENSITY="0"` 与 `WIFI_MU_BEAMFORMER="true"` 跑满硬件上限；5G 锁定非 DFS 信道 `149` + `HE80`（避免 `HE160` 触发 DFS 雷达断流与 24 dBm 降功率），2.4G 锁定信道 `1` + `HE20`。
- **与 [immortalwrt-360t7](https://github.com/ChingningLam/immortalwrt-360t7) 有线中继（LAN to LAN）配对**：默认参数已与 360T7 对齐（`WIFI_ROAMING="true"`、`WIFI_MOBILITY_DOMAIN="3607"`、`WIFI_NASID="ap8220"`、`ft_over_ds=0`、`ft_psk_generate_local=1`、`reassociation_deadline=20000` 及双频 802.11k/v），信道天然错开（AP8220：5G `149` / 2.4G `1`；360T7：5G `36` / 2.4G `11`）。将主路由 LAN 口接入 360T7 LAN 口后，在 360T7 SSH 执行（SSID 与 WPA2 密码需与 AP8220 一致）：
  ```sh
  360t7-ap-setup -s "<5G-SSID>" -S "<2.4G-SSID>" -k "<password>" -i 192.168.2.2 -g 192.168.2.1 -m 3607 -n 360t7
  ```
- **可选 DAWN**：建议先使用纯 802.11r/k/v；如需弱信号主动踢出，可在 [`plugins.txt`](plugins.txt) 取消注释 `# dawn` 与 `# luci-app-dawn`。

### 仓库目录结构

```text
.
├── settings.env                  # 个人默认配置（源码、IP、主机名、密码、双频 Wi-Fi、漫游与主题）
├── plugins.txt                   # DIY 插件清单（一行一个，# 注释禁用，-pkg 强制移除）
├── packages.tsv                  # 第三方外部插件仓库登记表（仅在 plugins.txt 启用时按需拉取）
├── configs/
│   ├── base/
│   │   ├── common.config         # 核心编译参数、LuCI 中文与常用 CLI 工具
│   │   └── kmods.config          # 全量内核模块底座（网络/代理/eBPF/XDP/VPN/存储/USB）
│   ├── features/
│   │   ├── openclash.config      # OpenClash 及其依赖（dnsmasq-full / ruby / nft-tproxy）
│   │   ├── tailscale.config      # Tailscale 社区版及依赖
│   │   └── aurora.config         # Aurora 主题及配置插件
│   ├── targets/
│   │   └── ap8220.config         # 纯净 AP8220 单机型配置（qualcommax/ipq807x + wpad-openssl）
│   └── local.config              # （已 gitignore）本地私有覆盖配置
├── scripts/
│   ├── lib/common.sh             # 公共函数库（配置加载、插件解析、带 Token 的 GitHub API 请求）
│   ├── sync-packages.sh          # 按 plugins.txt 从 packages.tsv 按需拉取外部插件并刷新 feeds
│   ├── assemble-config.sh        # 分层合并 .config、执行 make defconfig 并校验必选插件未丢失
│   ├── apply-defaults.sh         # 生成 /etc/uci-defaults/99-custom-defaults 与 sysctl 调优文件
│   ├── collect-firmware.sh       # 仅收集 factory.ubi 与 sysupgrade.bin 并生成 Release 说明
│   └── hooks.d/                  # 按插件状态触发的构建钩子（Mihomo 内核预置、Aurora 模板）
└── .github/workflows/
    ├── build.yml                 # 每两月自动 / 手动编译（三层缓存、dry_run 校验、安全清理旧版）
    └── cache-clean.yml           # 每季度 / 手动清理 Actions 缓存（不触碰 Release）
```

### CI 三层缓存与发布安全机制

- **三层独立缓存**：将 `staging_dir/{host,toolchain-*}`（按工具链哈希精确命中）、`ccache`（上限 `2.5G` 压缩）与 `dl/` 源码包拆分缓存，兼顾构建速度与 GitHub 10GB 缓存配额。
- **发布与清理安全**：每次 Release 严格校验仅上传 `.ubi` / `.bin` 固件文件；旧版 Release 仅在新版发布成功后才会按 `KEEP_RELEASES` 清理，且 `cache-clean.yml` 绝不触碰任何 Release 或 Tag。

</details>

# CLX S20P — Linux 5.4 + MTK 闭源 WiFi + LuCI 18.06 界面

针对 **CLX S20P / 超级网关 S20P**（设备树 `supergateway,s20p`，MT7986A、2GB RAM、128GB eMMC、GPT 分区）的定制 OpenWrt 固件构建层。

- **内核**：Linux 5.4.284（上游 `SmartRouterZone/CLX-S20P` 的 `21.02-mtk-k5.4` 分支）
- **无线**：MTK 闭源 `mt_wifi` **7.6.7.2**（已合入 **SAEnguine** 安全补丁，27 个防御性补丁 + SHA256 校验）
- **界面**：LuCI **18.06 老 Lua 界面**（`immortalwrt/luci:openwrt-18.06-k5.4`），保留 `luci-app-mtk` 作为无线配置页
- **交换模式**：`clx-s20p-gsw`（swconfig，18.06 原生支持）

> 本仓库只保存**修改层**（约 100KB），不含上游完整源码。`build.sh` 会自动拉取上游源码树、切换 LuCI feed、打补丁并编译。

## 为什么是 7.6.7.2 + SAEnguine 补丁

2026-12-12 披露的 **SAEnguine** 漏洞影响 `mt_wifi` 7.6.x 全系：关联请求中携带 6 字节 WPS 元素即可绕过 RSN 校验，用全零 PMK 完成四次握手，WPA2/WPA3 均可免密入网；驱动自研 32 位 LFSR 随机数（jiffies 播种）约 10 秒可恢复 WPA3 会话密钥；另有空指针帧可致内核 panic。关闭 WPS、改用 WPA2 或隐藏 SSID 均无法缓解。

补丁来自 [`TW641/MediaTek-MTK-SAEnguine-mt_wifi-Backport-Patches`](https://github.com/TW641/MediaTek-MTK-SAEnguine-mt_wifi-Backport-Patches) 的 `v7.6.7.2-hanwckf-k5.4.284-07a9d298`：27 个补丁已在 7.6.7.2 源码包上逐个验证 `patch -p1 --fuzz=0` 零模糊应用，并附 `SHA256SUMS`。选择 7.6.7.2 而非 7.6.7.3，是为了避开后者社区反馈的 WiFi 假死、打流断流与 5GHz 发射功率收紧问题。

## 目录结构

| 路径 | 说明 |
|---|---|
| `build.sh` | 一键构建脚本（9 步：拉上游 → 配置 → 换 feed → 打补丁 → 安全加固 → 翻译目录适配 → 编译） |
| `feeds.conf.default` | 将 `luci` feed 指向 `openwrt-18.06-k5.4`，其余 21.02 feed 保持不变 |
| `config/s20p-1806-override.config` | 板型 `clx-s20p-gsw`、`luci-app-mtk + wifi-profile` 互斥配方、主题与驱动选择 |
| `patches/001-luci-1806-disable-mac80211-wireless.patch` | 禁用 18.06 `luci-mod-admin-full` 的 mac80211 无线菜单，避免与 `luci-app-mtk` 双菜单冲突 |
| `patches/002-luci-app-mtk-1806-depends.patch` | `luci-app-mtk` 依赖补 `+luci-lib-jsonc` |
| `patches/003-saenguine-7672-mt_wifi.patch` | 保留 `_7673` Kconfig 外壳，把驱动 tarball 切到 7.6.7.2 |
| `patches/004-default-settings-luci-1806-depends.patch` | `default-settings` 依赖从 21.02 的 `luci-lib-base` 改为 18.06 的 `luci-base`，避免 opkg 安装失败 |
| `patches/saenguine-7672/` | 27 个 SAEnguine / Fortify / RRM / QoS / 端口安全补丁及 `SHA256SUMS` |

## 一、编译环境依赖

**必须**：Linux（推荐 Ubuntu 20.04 / 22.04），**非 root 用户**，路径不含空格或中文（OpenWrt 构建系统要求大小写敏感文件系统，不支持 Windows / NTFS / WSL 挂载 Windows 目录）。

- 内存 ≥ 4GB（建议 8GB+）
- 可用磁盘 ≥ 25GB（首次编译含下载约需 15–20GB）
- 稳定网络（需访问 GitHub 与 OpenWrt 下载源）

安装构建依赖：

```sh
sudo apt update
sudo apt install -y build-essential clang flex bison g++ gawk \
  gcc-multilib g++-multilib gettext git libncurses-dev libssl-dev \
  python3 python3-setuptools rsync unzip zlib1g-dev file wget curl \
  patch libelf-dev libllvm15 llvm-15 pkg-config swig
```

可选：使用 Docker 时可用 `immortalwrt/opde:base` 镜像挂载本仓库目录编译；或使用 GitHub Actions 云编译。

## 二、编译

```sh
git clone https://github.com/keduowei/clx-s20p-1806-mtwifi.git
cd clx-s20p-1806-mtwifi
bash build.sh
```

脚本会自动：
1. clone `SmartRouterZone/CLX-S20P`（`21.02-mtk-k5.4`）到 `s20p-base/`
2. 以 `defconfig/mt7986-ax6000.config` 为底，叠加 `config/s20p-1806-override.config`
3. 切换 LuCI feed 到 18.06 并 `./scripts/feeds update -a && install -a`
4. 依次应用补丁 001、002、003，覆盖 `patches-7673/` 并做 SHA256 校验
5. 若上游 `dl/` 缺 7.6.7.2 驱动包，自动从公开仓库补齐 `mt79xx_20231229-4012a0.tar.xz` 与 `warp_20231229-5f71ec.tar.xz`
6. 把 `po/zh_Hans` 复制为 `po/zh-cn` 以适配 18.06 `luci.mk`
7. `make defconfig && make download -j8 && make -j$(nproc) V=s`

固件产物在：`s20p-base/bin/targets/mediatek/mt7986/`，找含 `clx-s20p-gsw` 与 `squashfs-sysupgrade` 的 `.bin` 文件。

可以用 `bash build.sh /path/to/existing-s20p-base` 指定已有的上游源码目录（跳过 clone）。

## 三、刷机前备份（务必先做）

刷机不可逆，且跨版本/跨界面不建议恢复配置：

```sh
# 1. 备份当前配置（仅作参考，不建议跨版本恢复）
sysupgrade -b /tmp/backup.tar.gz

# 2. 备份引导、校准与 MAC 相关分区（按分区名，不要用编号硬猜）
ls -l /dev/disk/by-partlabel/
for p in factory bl2 u-boot-env fip; do
    [ -e "/dev/disk/by-partlabel/$p" ] && dd if="/dev/disk/by-partlabel/$p" of="/tmp/$p.bin"
done
# 把 /tmp 下的备份文件全部 SCP 到电脑保存

# 3. 记录关键信息
iwinfo ra0 info; iwinfo rax0 info; ip link show   # 所有 MAC 地址
cat /etc/config/network                            # PPPoE 账号、VLAN、网口命名
cat /etc/config/dhcp                               # 地址池与租约
```

建议同时准备 USB-TTL 串口线作为救砖兜底。

## 四、刷机步骤

1. **兼容性预检**（不要跳过）：
   ```sh
   sysupgrade -T /tmp/firmware-s20p-gsw-squashfs-sysupgrade.bin
   ```
   若提示设备不兼容 / 板名不符，**立即停止，绝不要用 `sysupgrade -F` 强刷**。

2. **刷写**（二选一）：
   - LuCI：系统 → 备份与升级 → 上传固件 → **取消勾选"保留配置"** → 执行升级
   - 命令行：`sysupgrade -n /tmp/firmware-s20p-gsw-squashfs-sysupgrade.bin`

3. **全程不断电**：刷写约 20–40 秒，首次启动约 1 分钟；等指示灯稳定、网络恢复后再操作。

4. **刷后核对**：
   ```sh
   cat /etc/openwrt_release               # 确认目标版本
   iwinfo                                  # 确认无线正常起、驱动为 mt_wifi
   cat /sys/module/mt_wifi/parameters/*    # 确认驱动已加载
   ```
   网口命名可能与原厂固件不同，按实际重新配置 WAN / PPPoE VLAN / LAN `192.168.1.1/24` 与 DHCP，再手工恢复无线 SSID 与密码。**不要直接恢复旧版 `/etc/config/*`。**

## 五、救砖兜底

若刷后无法启动：接 USB-TTL 进 U-Boot，通过 U-Boot Web 恢复界面重刷 sysupgrade 或 initramfs 临时启动；必要时才用串口/编程器恢复 `factory`、`bl2`、`u-boot-env`、`fip` 备份。**刷错 BL2 / FIP / GPT 分区会真正变砖，不要随意写这些分区。**

## 六、已知限制

- **漫游（802.11k/v/r）**：闭源 `mt_wifi` 未向 UCI 开放 `mobility_domain`、`r0kh`/`r1kh`、`bss_transition`、`rrm_nr` 入口，此限制与内核版本（5.4 / 6.6）、LuCI 版本（18.06 / 24.10）无关。本固件**不会改善**与开源 `mt76` 节点之间的跨机漫游；要彻底打通 k/v/r 需把两台设备统一到开源 `mt76 + hostapd`。
- **硬件加速冲突**：MTK `hwnat` 与主线 `flow-offload` / `turboacc` 互斥，不要同时启用；配置里已关闭 `luci-app-turboacc`。
- **未经实机编译验证**：本仓库在 Windows 环境下产出，编译需在 Linux 完成；首次编译后请先确认无线正常起、再切换为主路由。

## 来源与致谢

- [`SmartRouterZone/CLX-S20P`](https://github.com/SmartRouterZone/CLX-S20P)（`21.02-mtk-k5.4`，S20P 5.4 + 闭源 WiFi 适配）
- [`hanwckf/immortalwrt-mt798x`](https://github.com/hanwckf/immortalwrt-mt798x)（MT798x 闭源 WiFi 生态）
- [`immortalwrt/luci`](https://github.com/immortalwrt/luci)（`openwrt-18.06-k5.4`）
- [`z901251/Actions-OpenWrt-MT798X`](https://github.com/z901251/Actions-OpenWrt-MT798X)（S20P 云编译配方参考）
- [`TW641/MediaTek-MTK-SAEnguine-mt_wifi-Backport-Patches`](https://github.com/TW641/MediaTek-MTK-SAEnguine-mt_wifi-Backport-Patches)（SAEnguine 安全补丁）

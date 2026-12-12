# 睡眠故障排查记录

日期：2026-12-09 ～ 2026-12-11  
机器：Lenovo 台式机 · i5-10400 · UHD 630（无独显）· 16 GB · NVMe SSD · Intel AX201 Wi-Fi · 27" 2K

## 1. 背景

目标是空闲节能。初始状态：

- 电源模式 performance（后来改成 balanced）
- 空闲息屏 150 秒、锁屏 300 秒
- 睡眠走 `s2idle`（`/sys/power/mem_sleep` 默认 `[s2idle] deep`）
- CPU 只能进到 C3，C6/C7/C8/C10 不可用（固件/ACPI 只暴露到 C3）

## 2. 症状

1. 执行挂起后约 **1～2 秒自动醒来**，等于没睡。
2. 一次挂起后**完全无法唤醒**，按电源键也没有反应，最后长按电源键强制断电。
3. 小米智能插座显示空闲功率在 2 W 与 35 W 之间周期性波动。

## 3. 排查过程

### 3.1 先确认“到底有没有睡”

```
journalctl -k -g 'PM: suspend entry|PM: suspend exit'
cat /sys/power/suspend_stats/last_hw_sleep
```

结果：确实进入了 s2idle，但 `last_hw_sleep` 只有约 1 秒。`success` 计数正常增加，说明不是“挂起失败”，而是“睡着后立刻被叫醒”。

### 3.2 逐一排除唤醒源

| 尝试 | 操作 | 结果 |
|---|---|---|
| 无线键鼠接收器 | `echo disabled > /sys/bus/usb/devices/1-5/power/wakeup` | 仍 1～2 秒醒 |
| Wi-Fi WoWLAN | `sudo iw phy phy0 wowlan disable` | 仍醒 |
| USB 控制器 | `echo XHC > /proc/acpi/wakeup`（切成 disabled） | 仍醒 |
| Wi-Fi ACPI 唤醒 | `echo CNVW > /proc/acpi/wakeup` | 仍醒 |
| ACPI 唤醒闹钟 | `echo AWAC > /proc/acpi/wakeup` | 仍醒 |
| NVMe 根端口 / 有线网卡 | `echo RP21/GLAN > /proc/acpi/wakeup` | 仍醒 |
| GPE 中断 | `echo disable > /sys/firmware/acpi/interrupts/gpe13` | 仍醒 |
| RTC 设备唤醒 | `echo disabled > /sys/class/rtc/rtc0/device/power/wakeup` | 仍醒 |

每次挂起时 `gpe13` 计数都会暴涨（`pm_wakeup_irq=9`），但关掉 gpe13 也没用。

### 3.3 关键误判与事故

在“所有唤醒源都关掉、RTC 唤醒也关掉”的状态下又挂起了一次（09:05:25）。这次机器**真的睡住了，但谁也叫不醒**：

- 没有生效的 RTC 闹钟
- USB / Wi-Fi / ACPI 唤醒全关
- 电源键也没有反应（事后确认 `gpe13` 并不是电源键的 GPE，电源键在醒着时能正常打开系统菜单，`systemd-logind` 会记录 `Power key pressed short`）
- 一直睡到 16:34 被长按强制断电，开机后 uptime 归零

**教训：不要在关闭全部唤醒源、又没有 RTC 兜底的情况下挂起，尤其是远程操作时。**

### 3.4 功率计波动

主机单独空闲不可能跌到 2 W（电源待机 + 主板 + 内存的底噪就 ≥10 W）。机器的 CPU 平均 97.9% 空闲，没有周期性任务。判断是插座低负载计量失真、插座上还有别的设备（显示器待机 0.3 W 等），与本机无关。

### 3.5 真正的解法：从 s2idle 切到 S3

```
echo deep | sudo tee /sys/power/mem_sleep
cat /sys/power/mem_sleep      # s2idle [deep]
```

测试（RTC 闹钟 60 秒）：

```
16:43:29  PM: suspend entry (deep)
16:44:30  PM: suspend exit          ← 61 秒，RTC 闹钟准点唤醒
闹钟：已触发并自动清除
```

**一次成功。** 电源键、RTC 闹钟、USB 唤醒在 S3 下都正常，功耗也比 s2idle 低。

## 4. 根因结论

- 问题出在 **s2idle（S0ix）路径**，不是硬件损坏，也不是 RTC 不会用。
- s2idle 下某个唤醒事件会在 1～2 秒内触发；把所有可能的唤醒源都关掉后，resume 路径还会卡死。
- 传统 **S3（deep）** 完全绕开了这套固件/驱动组合，行为符合预期。

## 5. 最终配置

1. S3 持久化（systemd 官方选项，重启后仍生效）：

   `/etc/systemd/sleep.conf.d/50-s3.conf`
   ```ini
   [Sleep]
   MemorySleepMode=deep
   ```

2. RTC 闹钟助手（一次 sudo 安装，之后免密）：

   ```
   sudo ~/.config/omarchy/plugins/huang.power/install.sh
   ```

   安装内容：
   - `/usr/local/bin/omarchy-wake-alarm`（set / cancel / show）
   - `/etc/polkit-1/rules.d/50-omarchy-wake-alarm.rules`（本地活跃会话免密）

3. 栏上插件 `huang.power`：

   - 左键：电源模式 + 闹钟卡片
   - 右键：循环 节能 / 平衡 / 性能
   - 「设好闹钟并挂起」：先检查 RTC 唤醒是否 enabled，不满足就拒绝挂起
   - 闹钟设定成功后才执行 `systemctl suspend`

4. 电源模式：`balanced`（`omarchy powerprofiles set ac balanced`）

## 6. 验证命令

```bash
# 当前睡眠模式，应显示 [deep]
cat /sys/power/mem_sleep

# 60 秒 RTC 兜底测试（睡不死）
sudo rtcwake -m mem -s 60

# 查看最近入睡/醒来
journalctl -k -g 'PM: suspend entry|PM: suspend exit' --no-pager -o short-iso | tail -4

# 查看 RTC 闹钟
cat /sys/class/rtc/rtc0/wakealarm

# 查看唤醒能力
iw phy phy0 wowlan show
grep -E 'XHC|CNVW|AWAC|GLAN|RP21' /proc/acpi/wakeup
```

## 7. 不要做的事

- ❌ 远程、没有 RTC 兜底时挂起。s2idle 出问题时只能到机器前按电源或强制断电。
- ❌ 关闭全部 ACPI 唤醒源后再睡，尤其是电源键相关的路径。
- ❌ 手动 `iw phy ... wowlan disable` 后以为万事大吉：NetworkManager 会按连接里的 `wake-on-wlan` 设置在挂起时重新武装 Wi-Fi 唤醒。
- ❌ 用 `systemd-run --user --on-active=... --timer-property=WakeSystem=yes` 设 RTC 闹钟：用户定时器会忽略 `WakeSystem`，写不进 `wakealarm`，必须走 root 助手。
- ❌ 用小米/廉价智能插座判断 5 W 以下的待机功耗。

## 8. 时间线速查

```
12-09/10   s2idle 下反复挂起，日志显示 success 但持续极短
12-11 08:32  第一次复现 2 秒醒
12-11 08:34  定时挂起再次 2 秒醒
12-11 08:40  RTC 60 秒保险测试失败（2 秒醒，闹钟未触发）
12-11 08:43  拔接收器测试（实际未拔）→ 失败
12-11 08:46  禁用接收器 / WoWLAN 测试 → 失败
12-11 08:52  禁用 XHC / CNVW / AWAC / GLAN / RP21 → 失败
12-11 09:02  禁用 rtc0 唤醒 → 仍 1 秒醒
12-11 09:05  全部唤醒源关闭后挂起 → 睡死 7.5 小时，无法唤醒
12-11 16:34  强制断电重启
12-11 16:43  切换 S3 (deep) + RTC 60 秒 → 成功，61 秒准点唤醒
12-11 16:47  持久化 50-s3.conf，插件加安全校验
```

# Power & Wake (huang.power)

> **中文速览**：状态栏小部件。左键打开卡片切换电源模式（省电 / 平衡 / 性能）
> 并设置 RTC 唤醒闹钟，右键循环电源模式。闹钟需要一个一次性的 root 助手：
> `sudo ~/.config/omarchy/plugins/huang.power/install.sh`（装
> `/usr/local/bin/omarchy-wake-alarm` + 一条 polkit 规则，让当前活动会话免密
> 调用）。不装助手也能切换电源模式，只是设闹钟会失败。睡眠/唤醒的完整排查
> 记录见 `TROUBLESHOOTING.md`。

A small bar widget for Omarchy that combines:

- **Power profile** — power saver / balanced / performance, through
  power-profiles-daemon. Left click opens the card, right click cycles.
- **RTC wake alarm** — "wake in N minutes", set through the motherboard's
  RTC. Works together with suspend: arm the alarm, then suspend; the machine
  wakes at the set time even with no network.

## Install

The alarm needs one privileged helper. Run once, at the machine:

```bash
sudo ~/.config/omarchy/plugins/huang.power/install.sh
```

It installs `/usr/local/bin/omarchy-wake-alarm` and a polkit rule that allows
the local active session to call it without a password. Without it the card
still switches power profiles, but setting an alarm fails.

## Use

- Left click the bar glyph: open the card.
- Right click: cycle power profile.
- Pick a preset (15/30/60/120 min) or type minutes and press Set.
- Cancel alarm clears the RTC wake time.

The bar glyph is a leaf (power saver), a power symbol (balanced) or a bolt
(performance), and turns urgent-colored while an alarm is armed.

## Notes

- The full sleep/wake investigation (why s2idle woke after 1–2 s, the lockout,
  and the switch to S3) is written up in `TROUBLESHOOTING.md`.
- The alarm is stored in `/sys/class/rtc/rtc0/wakealarm`; it survives suspend
  and wake, and is cleared when it fires or when you cancel it.
- Wake from suspend needs the alarm set **before** suspending. After a full
  power-off it only works if the firmware keeps the RTC alarm across power
  loss (most desktop boards do; laptop batteries do).
- Remove: delete the plugin folder and the two files listed in `install.sh`.

## Files

| 文件 | 作用 |
|---|---|
| `BarWidget.qml` | 状态栏小部件：图标、左右键、卡片宿主 |
| `install.sh` | 一次性 root 安装：`/usr/local/bin/omarchy-wake-alarm` + polkit 规则 |
| `i18n/*.json` | 中英文本地化 |
| `TROUBLESHOOTING.md` | 睡眠故障排查记录（`s2idle` 秒醒 → 切 S3） |

## License

MIT — 见 `LICENSE`。`TROUBLESHOOTING.md` 是作者自己的机器排查记录，按原样收录。

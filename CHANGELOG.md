# Changelog

## 1.0.0 — 2026-12-12

首次公开发布。

- **电源模式**：走 power-profiles-daemon 的省电 / 平衡 / 性能，左键开卡片、
  右键循环切换，图标随模式变化。
- **RTC 唤醒闹钟**：15/30/60/120 分钟预设或自己填分钟数，写入
  `/sys/class/rtc/rtc0/wakealarm`，先设闹钟再挂起即可定时唤醒；已设闹钟时
  图标变警示色，取消即清除。
- **`install.sh`**：一次性安装 `/usr/local/bin/omarchy-wake-alarm` 和一条
  polkit 规则，让当前活动会话免密设置/取消闹钟。不装也能切电源模式，只是
  设闹钟会失败并提示。
- **本地化**：`i18n/` 提供中英文。
- **`TROUBLESHOOTING.md`**：`s2idle` 秒醒 → 切 S3 的完整排查记录（供同类
  机器参考）。

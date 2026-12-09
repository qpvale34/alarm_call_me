# Google Play İzin Beyanları ve Yayın Kontrol Listesi (`com.notecaller.app`)

## 1. Politika Reddi Nedeniyle Kaldırılan İzinler
| İzin / Bileşen | Neden Kaldırıldı? | Yerine Ne Kullanılıyor? |
|---|---|---|
| `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` | Alarm/hatırlatıcı uygulamalarında Play Store politikası tarafından kabul edilmez; ilk açılışta istemek red/askıya alma sebebidir. | İzinsiz `PowerManager.isIgnoringBatteryOptimizations` kontrolü + kullanıcı isterse `ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS`. |
| `USE_EXACT_ALARM` | Yalnızca saf çalar saat/zamanlayıcı ve takvim uygulamalarına izin verilir. | Kullanıcı izinli `SCHEDULE_EXACT_ALARM` + `canScheduleExactAlarms()` kontrolü ve inexact fallback. |
| `SYSTEM_ALERT_WINDOW` | Yüzen pencere (overlay) arayüzü olmadan yalnızca arka plan aktivitesi açmak için kullanımı red riski taşır. | Kilit ekranında `USE_FULL_SCREEN_INTENT`, açık ekranda yüksek öncelikli `CallStyle` bildirimi. |
| `android.intent.category.CALL` | Sistem varsayılan telefon/dialer uygulaması olmayan uygulamalarda gereksizdir. | Standart `MAIN` + `LAUNCHER` + `notecaller://` deep link. |
| `co.techFlow.auto_start_flutter.KeepAliveService` (`specialUse`), `BootReceiver`, `ScheduledTaskReceiver` & `FOREGROUND_SERVICE_SPECIAL_USE` | `auto_start_flutter` paketi beyansız `specialUse` ön plan servisi ve boot alıcısı enjekte eder; Play Store tarafından doğrudan reddedilir. | `tools:node="remove"` ile çıkarıldı; uygulamada yalnızca `AutoStart.openAutoStartSettings()` kullanılır. |
| `FOREGROUND_SERVICE_DATA_SYNC`, `FOREGROUND_SERVICE_SHORT_SERVICE` & `androidx.work.impl.foreground.SystemForegroundService` | `workmanager` paketi beyansız `dataSync|shortService` ön plan servisi enjekte eder; Play Store FGS beyanı olmadan reddeder. | `tools:node="remove"` ile çıkarıldı; `DailyAlarmMaintenanceService` yalnızca standart periyodik `JobScheduler` görevi kullanır. |
| `ACCESS_FINE_LOCATION`, `ACCESS_COARSE_LOCATION` & `com.xamdesign.safe_device.MockLocation.MainActivity` | `safe_device` paketi kullanılmayan konum izinleri ve sahte konum aktivitesi enjekte eder; Play Store / Data Safety uyumsuzluğu oluşturur. | `tools:node="remove"` ile çıkarıldı; `SecurityGuard` sahte konum kontrolü (`canMockLocation`) kullanmaz. |

## 2. Play Console Beyan Formları ve Demo Video Gereksinimleri (Korunan İzinler)

### A. `USE_FULL_SCREEN_INTENT` (Tam Ekran Bildirimler)
- **Play Console Alanı**: *Policy > App content > Sensitive app permissions / Full-screen intent*
- **Beyan Özeti (EN — yapıştırılabilir)**:
  > NoteCaller's core user-facing feature is delivering user-scheduled urgent alarm reminders as incoming-call-style alerts on the lock screen. When a user explicitly sets a reminder with call-style delivery, `USE_FULL_SCREEN_INTENT` displays the time-sensitive alarm screen with Answer/Dismiss controls even while the device is locked. If the user revokes this permission on Android 14+, the app checks `NotificationManager.canUseFullScreenIntent()` and gracefully falls back to a standard heads-up `CallStyle` notification.
- **Demo Video Gereksinimi** (kısa, liste dışı YouTube / dosya):
  1. Uygulama içinde kullanıcı tarafından zamanlanmış bir hatırlatıcı oluşturun (teslim modu: Arama / Call).
  2. Ekranı kilitleyin; alarm vaktinde kilit ekranında tam ekran arama ekranının açıldığını ve Cevapla/Reddet aksiyonlarını gösterin.

### B. `FOREGROUND_SERVICE_MEDIA_PLAYBACK` (`AlarmService`)
- **Play Console Alanı**: *Policy > App content > Foreground service permissions*
- **Beyan Özeti (EN — yapıştırılabilir)**:
  > `AlarmService` runs with `foregroundServiceType="mediaPlayback"` exclusively after a user-scheduled alarm fires via `AlarmManager`, to play the user's selected ringtone or TTS/voice note audio uninterrupted while displaying a persistent ongoing notification with Stop/Dismiss controls. It is never started from `BOOT_COMPLETED` (boot only reschedules pending triggers via `AlarmManager`).
- **Demo Video Gereksinimi**:
  1. Zilin çaldığı sırada bildirim çubuğunda kalıcı ön plan bildirimini ve durdurma kontrolünü gösterin; durdurunca servis ve sesin sonlandığını gösterin.

### C. `SCHEDULE_EXACT_ALARM` (Alarmlar ve Hatırlatıcılar)
- **Play Console Alanı**: *Policy > App content > Alarms & reminders / Exact alarm permission*
- **Beyan Özeti (EN — yapıştırılabilir)**:
  > NoteCaller allows users to schedule exact time-critical note reminders and alarms. `SCHEDULE_EXACT_ALARM` is used only for user-created scheduled reminders. The app checks `AlarmManager.canScheduleExactAlarms()` at runtime, directs users to system settings only when they choose to grant it, and falls back to `setAndAllowWhileIdle` if denied.

## 3. Yayın Öncesi Son Manuel Play Console Adımları
1. **Gerçek AdMob App ID**: Release AAB derlerken gerçek ID geçin (yoksa placeholder `ca-app-pub-0000000000000000~0000000000` kullanılır):
   ```powershell
   E:\flutter\bin\flutter.bat build appbundle --release --dart-define=ADMOB_ANDROID_APP_ID=ca-app-pub-XXXXXXXXXXXXXXXX~YYYYYYYYYY
   ```
2. **İmzalama ve Yedekleme**: `android/signing.properties` ve `android/keystore/release-key.jks` dosyalarını güvenli offline yedekleyin (`bundleRelease` keystore yoksa derlemeyi bilinçli olarak durdurur). GitHub Actions kullanılacaksa `NOTE_CALLER_KEYSTORE_BASE64`, `NOTE_CALLER_STORE_PASSWORD`, `NOTE_CALLER_KEY_ALIAS`, `NOTE_CALLER_KEY_PASSWORD` secret'larını tanımlayın.
3. **Mağaza ve Yasal Alanlar**:
   - Play Console > *App content > Privacy policy*: canlı HTTPS Gizlilik Politikası URL'si ekleyin.
   - Play Console > *Data safety*: şifreli yerel SQLite (`notes.db`), medya/mikrofon/kamera (yerel saklama), AdMob (eğer reklamlar aktifse reklam SDK veri toplama beyanı) ve Google Play Billing beyanlarını doldurun.
   - Store listing: ikon, özellik grafiği, telefon/tablet ekran görüntüleri ve içerik derecelendirmesi (IARC).

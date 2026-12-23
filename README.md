# NoteCaller (Not Asistanı)

Android odaklı akıllı hatırlatıcı ve çoklu medya not uygulaması. Planlanan notları zamanı geldiğinde tam ekran **Gelen Arama (`CallStyle`)** bildirimi, sesli okuma (TTS), ses kaydı, müzik/ses eki, görsel, video ve bağlantılarla birlikte sunar.

## Temel Özellikler

- **Tam Ekran Gelen Arama Deneyimi**: Android `CallStyle` ön plan servisi (`foregroundServiceType="mediaPlayback"`) ve kilit ekranı üstü tam ekran arama arayüzü (`USE_FULL_SCREEN_INTENT`).
- **Zengin Medya Notları**: Metin, sesli not (`.m4a`), ses dosyası, çoklu görsel/video, web bağlantıları, özel arayan kişi/unvan/avatar ve özel zil sesi.
- **Esnek Tekrarlama ve Erteleme (Snooze)**:
  - Tek seferlik, günlük (30 günlük kayan ufuk / *rolling horizon*) ve haftalık (seçili günler) tekrarlar.
  - Not bazlı seri kuyruk (`AlarmCoordinator` & `NoteAlarmService`) ile yarış durumlarına (*race condition*) karşı korumalı alarm zamanlama.
- **Şifreli Yerel Veritabanı**: `sqflite_sqlcipher` ile AES-256 şifreli `notes.db` ve `flutter_secure_storage` anahtar yönetimi.
- **Yedekleme ve Takvim Senkronizasyonu**:
  - `PortableBackupService` & `BackupCipherService`: Argon2id + AES-256-GCM şifreli `.notecaller-backup` arşivleri (medya dahil) ve medya yolları maskelenmiş düz `.json` dışa aktarım.
  - `ManualCalendarInsertService`: Google API veya takvim izni gerektirmeyen yerel takvim uygulamasına olay ekleme (`ACTION_INSERT`).
- **Ana Ekran Widget'ı ve Güvenli Deep Link**:
  - Aktif ve geçmiş notları gösteren Android ana ekran widget'ı (`HomeNoteWidgetProvider`).
  - `notecaller://create_note`, `notecaller://call` ve `notecaller://note/<id>` rotalarını doğrulayıp geçersiz şema/host bağlantılarını reddeden `DeepLinkRoute` ayrıştırıcısı (`lib/services/deep_link_router.dart`).
- **Çoklu Dil ve Tema**:
  - Türkçe (`tr`, varsayılan), İngilizce (`en`) ve Arapça (`ar`, RTL) için %100 anahtar eşitliğine sahip `easy_localization` çevirileri.
  - Neumorphic tasarım (`ThemeCubit` + `flutter_neumorphic_plus`); çalışma zamanı şu an Açık (`AppThemeType.light`) temaya sabitlidir (`lib/res/app_themes.dart` içinde `light`, `dark`, `amoled`, `glow` tanımları bulunur, `SettingsView` içinde tema seçici yoktur).

## Gereksinimler

- **Flutter SDK**: `>=3.2.6 <4.0.0` (test edilen sürüm: Flutter 3.47.0 / Dart 3.13.0)
- **Java / JDK**: JDK 17 (Android Studio JBR)
- **Android SDK**: `compileSdk 36`, `targetSdk 34`, `minSdkVersion flutter.minSdkVersion`

## Kurulum ve Çalıştırma

```bash
# Bağımlılıkları yükle
flutter pub get

# Bağlı Android cihazda veya emülatörde çalıştır
flutter run
```

### APK Derleme

```bash
# Debug APK
flutter build apk --debug

# Release APK (android/signing.properties yoksa otomatik debug imzasına düşer)
flutter build apk --release
```

## Kalite Kontrol ve Test Komutları

```bash
# Statik analiz (0 hata/uyarı hedeflenir)
flutter analyze

# Kod formatlama kontrolü
dart format --output=none --set-exit-if-changed lib test

# Tüm birim, cubit, widget, entegrasyon ve 12 kullanıcı yolculuğu testleri + kapsama raporu
flutter test --coverage
```

## Mimari Yapı

```text
lib/
├── core/                  # Hata yakalama, performans izleme (PerformanceTrace), güvenlik (SecurityGuard)
├── model/                 # Immutable NoteModel ve AlarmSyncState veri modelleri
├── res/                   # Tema tanımları (Light, Dark, AMOLED, Glow; aktif çalışma zamanı Light sabitli)
├── services/              # AlarmCoordinator, NoteAlarmService, DeepLinkRoute, HomeWidgetSyncHelper,
│                          # DailyAlarmMaintenanceService, PortableBackupService, BackupCipherService, ManualCalendarInsertService, TtsService
├── utils/                 # RepeatUtils, LocalizationUtils (trOrFallback)
├── view/                  # Ekranlar ve modüler widget bileşenleri (home_view, note_view, call_view, settings_view)
└── view_model/            # NoteCubit, ThemeCubit ve SQLCipher NoteDbHelper
packages/
└── alarm/                 # Çağrı bildirimi (CallStyle) özelleştirmelerini içeren vendored alarm eklentisi
```

## İlgili Belgeler

- [Ajan Talimatları (AGENTS.md)](AGENTS.md)
- [Mimari İnceleme (PROJECT_ARCHITECTURE_REVIEW.md)](PROJECT_ARCHITECTURE_REVIEW.md)
- [Android Test Planı (docs/ANDROID_TEST_PLAN.md)](docs/ANDROID_TEST_PLAN.md)
- [Performans Bütçesi (docs/PERFORMANCE_BUDGET.md)](docs/PERFORMANCE_BUDGET.md)

## Paket Bilgileri

| Alan | Değer |
|------|-------|
| Pub paketi | `clock_analog` |
| Android `applicationId` | `com.example.notecaller` |
| Uygulama adı | NoteCaller / Not Asistanı |

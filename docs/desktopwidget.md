# Ana ekran widget’ları

Ana widget iki sütunlu GridView kullanır. WidgetRemoteViewsService hücreleri kaydırıldıkça üretir. Önce aktif, sonra geçmiş notlar gelir. Her grubun sabitlenmiş notları önce sıralanır. Geçmişte başlık ve içerik soluk gösterilir. Sekme, sayfalama ve liste seçimi yoktur.

- Notlar değişince HomeWidgetSyncHelper tüm notların sınırlı uzunlukta önizlemelerini gönderir. Android aynı widget kimliğinde veri değişikliğini bildirir. Diziyi 25 notta kesme.
- Kart tıklamaları yalnızca MainActivity hedefli değiştirilebilir PendingIntent şablonunu kullanır. Sağ alttaki artı ve tek dokunuş kısayolları değiştirilemez PendingIntent kullanır.
- Premium ve gizlilik denetimini hem sağlayıcıda hem hücre üretiminde koru. Örnek önizlemelerde kullanıcı verisi kullanma.
- Hızlı Not ve Hızlı Ses Notu bağımsız kısayollardır. Dil ve Premium güncellendiğinde üç widget’ı birlikte yenile.
- GitHub emülatöründe 50 notla en sona ve başa kaydırmayı, iki sütunu, artı düğmesini ve iki kısayolu denetle. Xiaomi ana ekranı için gerçek cihaz kontrolü ayrıca gerekir.

## Kaldırmadan yenileme

- Ana ekran aynı servis Intent’ini yeniden uygularken eski GridView bağdaştırıcısını koruyabilir. Android 15 testinde ayrı liste bildirimi olmadan tam güncelleme gönderilince yeni kart yerine önceki kart kaldı.
- İçerik değiştiğinde widget_grid_slot değerini veriyle birlikte kaydet. Dört bağlantı kimliğini sırayla kullan. Kimliğe widget numarası, dil, gizlilik ve yuva girer. Not başlığı ve metni girmez. Yalnızca Intent eklerini değiştirmek yeni bağlantı kurdurmaz.
- updateAppWidget sonrasında notifyAppWidgetViewDataChanged çağrısını R.id.widget_notes_grid ile koru. onDataSetChanged veriyi yeniden okumalı. Yeniden kullanılan okuyucu da widget_revision değişimini kontrol etmeli.
- GitHub emülatöründe WidgetFlow etiketiyle W2 veri alımını, W3 kaydı, W4 widget yayınını, W5 liste bildirimini, W6 veri okumasını, W7 ilk hücreyi izler. Aynı sürümü takip et. W5 sonrasında W6 yoksa kimlik, bağlı okuyucu ve ana ekranın bildirim teslimini ayrı ayrı kontrol et.
- HomeNoteWidgetHostTest ile ayrı liste bildirimi olmadan ardışık düzenlemeleri, son notun silinmesini ve boş durumdan çıkışı dene. LauncherTest içinde Hızlı Not kaydının ilk bağlanan widget üzerinde göründüğünü doğrula.
- API 31+ üzerinde notlar `RemoteCollectionItems` ile doğrudan `RemoteViews` içinde gönderilir; böylece yenileme launcher'ın servisi yeniden sorgulamasına bağlı kalmaz.
- Notlar bütçeye sığmazsa veya API < 31 ise mevcut `WidgetRemoteViewsService` adaptörü yedek olarak kalır. Ayrıca bir launcher üzerinde `updateAppWidget` hata verirse (ör. `TransactionTooLarge`), `HomeNoteWidgetProvider` otomatik olarak `WidgetRemoteViewsService` (`allowInline = false`) yoluna geri düşer.
- Satır içi `RemoteCollectionItems` bütçesi `300 KB` (`INLINE_BUDGET_BYTES`) olarak sınırlıdır.
- Dört ayrı XML layout dosyası (`widget_scroll_grid.xml` ve `widget_scroll_grid_alt1..3.xml`) döndürülerek MIUI 13 / Android 12'de aynı `layout` kimliğinde `reapply()` önbelleğinin aşılması sağlanır; `advanceGridSlot`, `onStop()` arka plan yenilemesi (`pendingBackgroundFlush`, `EXIT_RECHECK_MS = 650L`), `known_widget_ids` ile kalıcı widget kimliği takibi ve `MainActivity.cleanUpFlutterEngine()` / arka plana geçişte kirli snapshot varsa yenilenir.
- Android 12+ (API 31+, Redmi Note 10S MIUI 13 dahil) cihazlarda varsayılan yol satır içi `RemoteCollectionItems` (`allowInline = true`) + 4 farklı XML layout döndürme + `MainActivity.onStop()` arka plan yenilemesi + MIUI izinleridir; klasik `WidgetRemoteViewsService` (`allowInline = false`) + `notifyAppWidgetViewDataChanged` + `Binder.clearCallingIdentity()` yolu yalnızca API < 31 / >300 KB / `TransactionTooLarge` yedek (fallback) durumu için kullanılır.

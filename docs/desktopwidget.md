# Ana ekran widget’ları

Ana widget iki sütunlu GridView kullanır. WidgetRemoteViewsService hücreleri kaydırıldıkça üretir. Önce aktif, sonra geçmiş notlar gelir. Her grubun sabitlenmiş notları önce sıralanır. Geçmişte başlık ve içerik soluk gösterilir. Sekme, sayfalama ve liste seçimi yoktur.

- Notlar değişince HomeWidgetSyncHelper tüm notların sınırlı uzunlukta önizlemelerini gönderir. Android aynı widget kimliğinde veri değişikliğini bildirir. Diziyi 25 notta kesme.
- Kart tıklamaları yalnızca MainActivity hedefli değiştirilebilir PendingIntent şablonunu kullanır. Sağ alttaki artı ve tek dokunuş kısayolları değiştirilemez PendingIntent kullanır.
- Premium ve gizlilik denetimini hem sağlayıcıda hem hücre üretiminde koru. Örnek önizlemelerde kullanıcı verisi kullanma.
- Hızlı Not ve Hızlı Ses Notu bağımsız kısayollardır. Dil ve Premium güncellendiğinde üç widget’ı birlikte yenile.
- GitHub emülatöründe 50 notla en sona ve başa kaydırmayı, iki sütunu, artı düğmesini ve iki kısayolu denetle. Xiaomi ana ekranı için gerçek cihaz kontrolü ayrıca gerekir.

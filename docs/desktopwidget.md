# Not Asistanı ana ekran widget’ı

## Sorunu ayırma

`simgelestirme` etiketi `2e0e65f` kaydına gider. Sorun bildirilen `e30b2c1` ile karşılaştırıldığında ana widget’ın ilk yerleşimi, kart XML’leri ve Flutter tarafındaki `HomeWidgetSyncHelper` aynıydı. `HomeNoteWidgetProvider` içindeki tek fark, Hızlı Not’un kullandığı işlevin erişim düzeyiydi. `WidgetRemoteViewsService` içindeki eski sekme ve sayfa önbelleği kaldırılmıştı. Bu düzeltmeyi koru.

“Not Asistanı hazırlanıyor…” metni `widget_initial.xml` içindeki statik başlangıç metnidir. Bu görünümün tek başına kalması, ana ekranın son içeriği almadığını veya sonradan başlangıç görünümüne döndüğünü gösterir. Boş not listesi, gizlilik ve Premium kilidi ayrı görünümler üretir. Bu iki sürümde ana widget için yerleştirme etkinliği tanımlı değildi. İlk yayın kaybolduğunda yeni bir olay gelene kadar tekrar çizim yapılmıyordu. MIUI cihaz günlüğü olmadan hangisinin yaşandığı kesinleştirilemez.

## Güncelleme planı ve korunacak davranış

1. Flutter’da `HomeWidgetSyncHelper` ile oluşturulan `widget_snapshot_v2` verisini `MainActivity` üzerinden kaydet. Önce kaydet, sonra widget’ı yenile. Kayıt başarısız olursa not veritabanını silme. Geçici hatada geçerli notları boş veriyle değiştirme.
2. `res/xml/widget_info.xml` içindeki `android:configure` ile `HomeWidgetSetupActivity` bağlantısını koru. Yerleştirme tamamlanmadan doğru sağlayıcı ve kimliği doğrula, eldeki notları yayınla. Hızlı Not ayrı sağlayıcıdır. Tek dokunuşta `notecaller://natural_note` açılmalıdır.
3. Sistem ve MIUI güncellemesi, paket yükseltme, yeniden başlatma ve kilit açma sonrasında veriyi yeniden oku. Ana ekran ilk görünümü geri koyarsa 1,2 saniye sonra tekrar yayınla. Gecikme boyunca Android yayın kuyruğunu bekletme. Boyut değişiminde yeni ölçüleri kullan.
4. Sekmeyi, sayfayı veya düzeni bir kez kaydet. Bekleyen yerleşim kontrolünü iptal et ve yeni görünümü hemen yayınla. Komutu tekrar çalıştırmak sayfa atlatır.
5. Çizimden önce Premium, gizlilik ve dili yeniden denetle. Sadece başlık modunda içerik, tarih, sabitleme ve ek simgelerini gösterme. Önizlemelerde gerçek not kullanma. Günlüklere not, bağlantı veya dosya yolu yazma.
6. `note_list_content.dart` içindeki kartı ve `app_themes.dart` renklerini referans al. Ana yüzey #E0E5EC, ışık sol üstten, koyu gölge sağ alttan gelir. Android RemoteViews için ölçeklenebilir NinePatch kullan. Seçili sekme içe basık, diğer düğmeler kabartmalı kalır. Simgeye ve etikete dokunmak aynı işlemi yapar.
7. Başlığı ve metni tam genişlikte tut. Sabitleme, tarih, hatırlatma türü, tekrar ve ekler tek alt satırda ortalanır. Liste, ızgara, küçük ve geniş düzenlerde aynı stilleri ve seçici önizlemesini denetle. Gölgeleri kesme. Kart yüksekliği veya boşluğu değişirse `resolvePageSize` hesabını ve testleri birlikte güncelle.

## Sık hatalar

- Yalnızca başlangıç metnini değiştirmek içeriği yüklemez. Yerleştirme, kayıt ve yayın adımlarını ayrı denetle.
- Eski Git sürümünden kaynakları tek tek geri alırken sağlayıcı, XML, stil ve kimlik dizileri uyumsuz kalabilir. `buildActivityPendingIntent` Hızlı Not tarafından da kullanılır.
- Gizli kartlar da ana ekranda oluşturulur. Küçük düzenleri koru. Liste ve ızgara için aynı kimlikleri tek görünümde iki kez kullanma. RemoteViews tarafından desteklenmeyen sınıf ve metotlardan kaçın.
- Sayfa sayısını sabit satır sınırıyla hesaplama. Tüm notlar sığıyorsa sayfalama alanı ayırma. Son sayfadaki tek kartı ve dar ekranda uzun tarihi dene.

## Yayın kontrolü

Eski proje kopyası (\`2948f3e\`) gibi her denetimin tek dokunma alanı olmalı. Sekme, sayfa ve düzen düğmeleri doğrudan \`HomeNoteWidgetProvider\` alıcısına gider. Simge ve metin için ayrı komut bağlama. Ara pencere açma. Seçimi kaydet, güncel notlarla \`updateAppWidget\` çağır. Premium ve gizlilik kontrollerini koru.

Xiaomi, Redmi, POCO ve birden fazla yükseklik bildirmeyen başlatıcılarda her kimlik için tek \`RemoteViews\` gönder. Sayfa kapasitesini widget’ın güncel boyutundan hesapla. Tek boyutta ilk yükleme tam güncellemedir. Sekme, sayfa ve düzen komutları aynı yerleşimde `partiallyUpdateAppWidget` kullanır. Liste modunda her satırın ikinci kartını GONE yap, ilk kart satırı doldursun. Sıralama için fiziksel kart indisini ikiye böl. İlk yüklemede, boyut veya erişim değişince ve kısmi gönderim hata verince tam güncelleme yap. Düzene ikinci kimlik verme. Diğer Android 12+ başlatıcılarda birden çok yükseklik bildirildiyse boyut haritasını kullan. Her düzenin sayfa düğmeleri kendi \`EXTRA_PAGE_SIZE\` değerini taşır.

Hızlı Not için tek hedef \`notecaller://natural_note\`. İlk açılışta \`getInitialUri\`, çalışan uygulamada \`takeQuickNote\` üzerinden isteği bir kez al. Metin paylaşımının içeriğini koru. Uygulama arka plandayken paneli açmak için devam etmesini bekle.

GitHub emülatöründe \`scripts/widget-host/verify.sh\` kilitli görünümü, 25 aktif ve 25 geçmiş notla sekmeleri, sayfa değişimlerini, liste ve ızgarayı, boyut değişimini ve Hızlı Not’a ilk dokunuşu sınar. Xiaomi’de ayrıca widget’ı kaldırmadan aynı akışı dene. Başlatıcı verilerini silme.

Dış çizgi, başlatıcının yuvarlak maskesine çarpmaması için 5 dp içeride başlar. Çizgi 3 dp, köşe yarıçapı 3 dp kalır. İç boşluğu iki kez ekleme.

### Kaynaklar
- [Android AppWidgetManager](https://developer.android.com/reference/android/appwidget/AppWidgetManager) güncelleme ve önbellek davranışını açıklar.
- [Xiaomi geliştirici belgesi](https://dev.mi.com/xiaomihyperos/documentation/detail?pId=1584) uygulamadan doğrudan güncellemeyi ve Xiaomi widget’larına özgü kuralları anlatır. Bu uygulama standart Android widget’ı kullanır.
- [HyperOS kullanıcı raporu](https://en.xiaomi-miui.gr/hyperos-widgets-pagonoun-xiaomi-launcher-digital-wellbeing/) bağlantı kopması için bir örnektir. Her MIUI cihazında aynı nedeni doğrulamaz.

Üst sıra beş simgeden oluşur. Yazılı etiketleri kaldırırken erişilebilirlik açıklamalarını koru. Kart, sekme ve dış çerçeve çizimleri `widget_card_frame`, `widget_tab_raised`, `widget_tab_pressed` ve `widget_outer_frame` kaynaklarındadır. Android başlatıcısı dış köşeleri kendi ayarına göre kesebilir.

Sekme ve sayfa testi, aynı ana ekran penceresindeki ilk kart başlığının piksellerini PixelCopy ile dokunuştan önce ve sonra karşılaştırır. Görseli kaydetmez. Yalnızca kayıtlı seçimin değişmesi testi geçirmez.

GitHub Actions üzerinden Flutter analiz ve testlerini, ardından `build-android-apk.yml` iş akışını `verify_android=true` ile çalıştır. `HomeNoteWidgetHostTest` ilk yerleşim, MIUI bildirimi, başlangıç görünümüne zorla dönüş ve boyut değişimini sınar. `HomeNoteWidgetRenderingTest` kartlar ve tıklama hedeflerini denetler. `scripts/widget-host` ayrı bir Android ana ekran uygulamasında kilitli kurulum ile 25 aktif ve 25 geçmiş örnek notu dener.

Gerçek MIUI veya HyperOS cihazında mevcut widget’ı kaldırmadan APK yükseltmesini, ilk eklemeyi, uygulama kapalıyken sekme ve sayfa geçişlerini, not ekleme, düzenleme, silme ve yeniden başlatmayı kontrol et. Seçimin yalnızca kaydedilmesi yeterli değildir. Görünen başlık ve sayfa numarası da değişmelidir. Android emülatörü üreticiye özgü ana ekran davranışını doğrulamaz.

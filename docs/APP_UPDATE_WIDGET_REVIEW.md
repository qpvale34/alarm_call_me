# Güncelleme, widget ve sonraki geliştirmeler

## Google Play üzerinden güncelleme

Uygulama, Google Play uygulama içi güncelleme API'sini kullanır. Kontrol ana ekran açıldıktan sonra yapılır; başlangıç ve not kaydı bu isteği beklemez. Normal kontroller günlük sınırlandırılır. Ayarlar > Uygulama güncellemesi bölümünden kullanıcı ayrıca kontrol başlatabilir.

Yeni sürüm bulunduğunda kullanıcı indirmeyi başlatır ve Google Play onayını verir. Esnek güncelleme indirilirken uygulama kullanılabilir. Kurulum için uygulamayı yeniden başlatma ayrıca onaylanır. Editör veya gelen arama üzerinde otomatik kurulum penceresi açılmaz. Bu özellik ücretsizdir.

Bu akış, Google Play'in uygun gördüğü kurulumlar içindir. GitHub'dan veya dosyadan yüklenen bağımsız APK'lara otomatik güncelleme sağlamaz. Yeni sürüm aynı uygulama kimliği ve uyumlu imzayla, daha büyük `versionCode` değeriyle ilgili Play test/yayın kanalına gönderilmelidir. Mevcut `pubspec.yaml` sürümü `1.0.0+1`; sonraki yayın için sürüm numarası artırılmalıdır. Bu çalışmada yayın veya sürüm artırımı yapılmaz.

Gerçek doğrulama: Play test kanalından kurulum, daha yüksek kodlu sürüm, güncelleme onayı, indirme sırasında uygulamadan çıkış/dönüş, iptal, ağ hatası ve indirilen güncellemeyi yeniden başlatarak tamamlama. Flutter birim/widget testleri Play kurulumunu veya Android derlemesini doğrulamaz.

Resmî kaynak: https://developer.android.com/guide/playcore/in-app-updates/kotlin-java

## Widget doğrulaması

Ana not widget'ının hedef başlangıç alanı 5 sütun × 4 satırdır; launcher'a göre başlangıç ölçüsü değişebilir. Yatay ve dikey yeniden boyutlandırma korunur. Tek karelik hızlı not widget'ının boyutu değiştirilmez. Önceden eklenen widget'ın launcher tarafından saklanan ölçüleri yenilenmeyebilir; kaldırıp yeniden eklemek notları silmez.

Kart kapasitesi, kullanılabilir yükseklik ve gerçek kart/satır ölçülerinden hesaplanmalıdır. Izgarada üç satırlık sabit sınır kaldırılmıştır. Tüm notlar tek sayfaya sığıyorsa sayfalama düğmeleri için gereksiz alan ayrılmaz. Statik düzen en fazla 25 not yuvası içerir; görünür kapasite gerçek alana göre azalır. Güvenli statik `RemoteViews` yuvaları, not renkleri, sekmeler, premium kontrolü ve not bağlantıları korunmalıdır.

## Öncelikli geliştirmeler

1. **Yayın öncesi premium doğrulaması:** `PremiumService` içindeki varsayılan `123456` kodu ve yerel premium bayrağı test altyapısıdır. Üretimde örnek kodu kapatın; Play satın alma jetonunu sunucuda doğrulayın. İade/iptal ve geri yükleme durumlarını aynı hak kaynağına bağlayın.
2. **Yedek içe aktarma sınırları:** Dışa aktarmadaki 50 MiB düz metin sınırını içe aktarmada da doğrulayın. Şifreli dosya/zarf sınırı, Base64 büyümesi ve küçük biçim ek yükü hesaba katılarak bu sınırdan türetilmelidir; uygulamanın kendi ürettiği geçerli yedekleri reddetmemelidir. Şifre çözme/JSON ayrıştırmadan önce dosya ve zarf boyutunu; ardından not sayısı, medya sayısı ve toplam açılan boyutu sınırlandırın. Mevcut şifre servisi 1 GiB düz metin sınırını çözümden sonra kontrol eder; bu, düşük bellekli cihazlarda güvenli bir çalışma bütçesi değildir.
3. **Ölçülmüş kayıt performansı:** Kayıt süresini veritabanı, alarm eşitleme ve widget yayını olarak ayrı ölçün; gerçek cihazda p50/p95 sürelerini izleyin. Ağır JSON/şifreleme işlerini arka iş parçacığına alın. Alarm kurulmadan `AlarmSyncState.ready` göstermeyin; hata ve bekleme durumlarını koruyun.
4. **Artımlı widget verisi:** Her değişiklikte tüm notları yükleyip sıralamak yerine sınırlı veri sorguları veya güncellenen bir önbellek kullanın. Tekrarlanan başlangıç/arka plan yenilemelerini birleştirin; başarısız yenilemeler için sınırlı yeniden deneme uygulayın.
5. **Gizlilik modu:** Widget'ta içerik gizleme/yalnızca başlık seçeneği, uygulama açılışında isteğe bağlı biyometrik kilit ve paylaşım yedeklerinin düzenli temizliği. Widget verisi uygulamanın özel depolamasında olsa da launcher üzerinden görülebilir.
6. **Hatırlatma sağlık ekranı:** Bildirim, kesin alarm, pil ve otomatik başlatma izinleri; son başarılı alarm kurulumu ve deneme hatırlatması tek ekranda gösterilsin. ABD dahil farklı saat dilimleri ve yaz/kış saati geçişleri için tekrar testleri ekleyin.
7. **Geri alınabilir silme:** Kısa süreli geri al ve isteğe bağlı çöp kutusu, yanlışlıkla silinen notları kurtarmayı kolaylaştırır. Çöp kutusundaki notların alarmı çalmamalıdır.

Bu maddeler değerlendirme ve sonraki iş önerileridir; bu çalışma bunların uygulandığını iddia etmez. APK/build/assemble çalıştırılmaz. Android launcher ve gerçek Google Play güncelleme akışı ayrıca cihazda doğrulanmalıdır.

## Yapılan doğrulama

- İlgili 26 Flutter testi geçti: güncelleme servisi 8, güncelleme arayüzü 3, widget veri eşitleme 8, ayarlar 5, premium 2.
- `flutter analyze --no-pub`: 0 sorun. `dart format --output=none --set-exit-if-changed lib test`: 118 dosya, 0 değişiklik. `git diff --check`: temiz.
- Değişen 6 Android XML dosyası ayrıştırıldı; 5x4 hedef ölçüleri, iki boyutlandırma ekseni, 82dp satır yüksekliği ve RemoteViews uyumlu temel görünümler doğrulandı.
- Android testleri güncellendi; build/assemble yasağı nedeniyle çalıştırılmadı. Yeni Play bağımlılığı Android derlemesiyle henüz doğrulanmadı; gerçek launcher ve Play test kanalı doğrulaması bekliyor.

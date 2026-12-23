# Güvenlik, performans, gizlilik ve kurtarma planı

Bu plan, önceki değerlendirmedeki 2–6 numaralı maddeler için uygulamadan önce hazırlanmıştır. Aşağıdaki iş sırası, bağımlılıklar ve kabul ölçütleri uygulamanın son haliyle birlikte korunur.

## Kapsam ve değişmez kurallar

- Yedek güvenliği, kayıt/widget performansı, gizlilik, alarm sağlığı ve geri alınabilir silme uygulanır. Premium sunucu doğrulaması bu çalışmanın kapsamı değildir.
- Mevcut değişiklikler ve kullanıcı verileri korunur. Veritabanı silinmez; yalnız veri koruyan sürüm geçişi yapılır. Önceki neumorphic widget ve güncelleme çalışması korunur.
- Alarm kimlikleri olağan düzenlemelerde korunur. Alarm işlemleri AlarmCoordinator/NoteAlarmService kuyruklarından geçer. Ertelenmiş kapsam işi bitmeden ready verilmez.
- Sistem TTS sesi ve kişisel ses tercihleri değiştirilmez. Uygulama kilidi planlanan hatırlatma aramasını engellemez; normal uygulama içeriği tekrar korunur.
- Bütün yeni kullanıcı metinleri Türkçe, İngilizce ve Arapça sağlanır. Dar ekran, RTL ve erişilebilir düzen dikkate alınır.
- APK, build veya assemble çalıştırılmaz. Kod analizi, format ve Flutter testleri çalıştırılır. Donanım/launcher doğrulaması yapılamadıysa açıkça belirtilir.

## A. Yedek güvenliği

### Veri yolu

1. Dosya seçildikten sonra, okumadan önce gerçek dosya uzunluğu kontrol edilir. Dosya okunurken yeniden sınır kontrolü yapılır; dosyanın büyümesi sınırsız okumaya yol açmaz.
2. Şifreli zarfın boyutu ve JSON biçimi doğrulanır. Biçim sürümü, KDF adı, bellek/iterasyon/paralellik parametreleri, salt, nonce ve MAC uzunlukları anahtar türetilmeden önce denetlenir.
3. Şifre çözme ve ağır JSON/medya işlemleri işçi isolate içinde yapılır; Flutter arayüzü Argon2 ve büyük Base64 dönüşümlerini çalıştırmaz.
4. Tüm notlar ve tüm medya önceden doğrulanır. Geçersiz bir son kayıt, önceki kayıtların dosya veya DB yazımını başlatamaz.
5. Geçerli şifreli ekler yalnız uygulamanın özel klasörüne güvenli UUID adlarıyla çıkarılır. İçe aktarılan yol doğrudan yerel dosya erişimi sağlamaz.
6. Düz JSON yalnız metin/alarm dışa aktarımıdır; medya ve yerel ek yolu taşımasına izin verilmez. Eski geçerli v1 şifreli yedeklerle uyumluluk korunur.

### Bütçeler

| Kaynak | Sınır |
| --- | --- |
| Açılmış JSON / düz JSON | 50 MiB |
| Şifreli Base64/JSON zarfı | 70 MiB |
| Not adedi | 10.000 |
| Medya adedi | 2.000 |
| Tek medya dosyası | 25 MiB |
| Toplam açılmış medya | 45 MiB; ayrıca 50 MiB JSON bütçesi geçerlidir |

Bu sınırlar birbirinden bağımsız izinler değildir. Örneğin Base64 büyümesi toplam JSON sınırını aşıyorsa daha az medya kabul edilir.

### Paylaşım temizliği

Dışa aktarım dosya adları çakışmaz. Android paylaşım hedefinin dosyayı sonradan okuyabileceği gözetilir. Uygulamaya ait kaynak dosya ve SharePlus kopyasının yaşam döngüleri ayrılır. İptal/hata ve 24 saatten eski kopyalar için güvenli temizlik uygulanır; başlangıç ve yeni dışa aktarım temizliği tetikler. Başka paylaşım dosyaları veya kullanıcının dış dosyaları silinmez.

Kabul: büyük/bozuk giriş maliyetli işlerden ve kalıcı yazımdan önce reddedilir; yanlış parola notları değiştirmez; geçerli v1 örneği ve yeni dışa aktarım geri yüklenir; bozuk medya/payload kısmi içe aktarım yapmaz.

## B. Kayıt ve widget performansı

1. DB okuma/yazma, toplam kayıt, alarm kurma, ertelenmiş alarm kapsamı, snapshot hazırlığı ve widget yayını ayrı ölçülür.
2. Ölçümler yereldir; not metni, kişi adı ve dosya yolu kaydedilmez. Her ölçüm için en fazla 128 örnek, en fazla 32 ölçüm tutulur. Son süre, p50 ve p95 sağlık ekranında gösterilir.
3. Aynı anda gelen yüklemeler ortak DB sorgusunu bekler. Sıralama karşılaştırmalarında tekrarlı liste taraması yerine kimlik-sıra eşlemesi kullanılır.
4. Salt içerik/renk düzenlemesi OS alarmı veya bildirim yükünü değiştirmiyorsa alarm iptal/kurulumuna girmez; etkin erteleme korunur. Başlık, kişi, zil sesi, bildirim görseli, teslim türü, tekrar veya zaman değişimi gereken alarm eşitlemesini yapar.
5. Widget için tüm notlar sıralanmaz. Sınırlı en iyi aday seçimi O(n log k), seçilenlerin sıralanması O(k log k) olur. Eşit öncelikte girdi sırası korunur.
6. Aynı snapshot gereksiz zorunlu yayınla tekrar gönderilmez. Başarılı fallback kabul edilir; gerçek yayın hatası sonraki istekte yeniden denenebilir.
7. Not/alarm hazır bilgisi hız uğruna yanlış verilmez. Cihazda ölçülmeden yüzde hızlanma veya p95 hedefi gerçekleşti denmez.

Kabul: eşzamanlı yüklemede tek DB okuması; metin düzenlemesinde sıfır alarm yenilemesi; zaman/bildirim değişiminde doğru yenileme; kimlik ve ertelemenin korunması; eski pin/tarih sıralamasının sürmesi; son değişikliğin widget'a ulaşması.

## C. Gizlilik ve uygulama kilidi

1. Ayarlar'a Gizlilik sayfası eklenir. Widget görünürlüğü tam içerik, yalnızca başlık veya gizli olarak seçilir.
2. Gizleme yalnız ekranda yapılmaz: Dart snapshot'ı redakte edilir. Native okuma ve kaydetme katmanı da eski v2/legacy snapshot'ları denetler. Başlık modu kişi/önizleme ayrıntılarını; gizli mod not içeriğini ve sayıları kaldırır.
3. Tercih native depoya kaydedilir ve widget hemen yenilenir. Tam görünüme dönüşte Dart verisi yeniden yayımlanır.
4. İsteğe bağlı kilit açılırken ve kapatılırken cihaz doğrulaması istenir. İptal erişim vermez. Eşzamanlı doğrulamalar birleştirilir.
5. Kalıcı tercih yüklenmeden içerik gösterilmez. Önceden etkin kilitte native kanal/okuma hatası erişim açmaz. Arka plandan dönüş yeniden doğrulama ister; doğrulama ekranının yaşam döngüsü kilit döngüsü oluşturmaz.
6. Kilit yalnız görüntüyü örtmez: korunan Navigator ağacı boyama, odak ve erişilebilirlikten çıkarılır; sistem/predictive Back ile alttaki içeriğe dönülmesi engellenir.
7. Yalnız gerçek gelen/cevaplanan hatırlatma araması kilit istisnasıdır. Arama rotaları opak ve geçişsizdir; alttaki not listesi animasyonda görünmez. Arama bitince koruma geri gelir.
8. Kilit açıkken ekran görüntüsü/son uygulamalar koruması uygulanır. Widget gizliliği ayrı tercihtir; arama istisnası ve bu ayrım kullanıcı açıklamasında belirtilir.
9. Desteklenmeyen doğrulamada kilit etkinleştirilmez. Uygulama biyometrik veri saklamaz; işletim sistemi yalnız başarı/başarısızlık sonucu verir.

Kabul: etkinleştirme iptali ayarı açmaz; başarısız kilit açma içeriği göstermez; yeniden kilit ve Back engeli çalışır; arama istisnası normal ekranlara taşmaz; eski snapshot gizleme seçimini aşamaz.

## D. Alarm sağlığı ve takvim güvenilirliği

1. Bildirim, kesin alarm, tam ekran, üstte gösterme, pil ve mikrofon durumları mevcut izin servisinden okunur. Eksik ve denetlenemeyen durumlar ayrılır.
2. Her izin için mevcut Android ayar/izin yönlendirmesi kullanılır. Üretici otomatik başlatma durumu taşınabilir API ile doğrulanamadığından bilinmiyor olarak gösterilir.
3. Canlı bekleyen/hatalı eşitleme sayıları, yerel saat dilimi, son başarılı eşitleme ve kayıt ölçümleri gösterilir. Başarısız işlem başarı zamanını ilerletmez.
4. Deneme hatırlatması yalnız kullanıcının düğmesine basmasıyla, bir dakika sonrası için normal Cubit üzerinden oluşturulur. Çift dokunma tek işlem yapar; hazır/bekleyen/hatalı sonuçlar ayrı açıklanır.
5. Günlük/haftalık/aylık tekrarlar takvim alanlarıyla hesaplanır. New York ve Berlin yaz/kış saati başlangıç/bitişleri, ay sonu ve artık yıl test edilir.
6. Yaz saati nedeniyle bulunmayan 02:30'un geçiş günü 03:30'a normalleşmesi, sonraki günlük kapsamın tamamını 03:30'a kaydırmamalıdır. Sonraki günlerde notun asıl saati kullanılır.

Kabul: izin ve canlı durumlar doğru; gerçek deneme yalnız kullanıcı isteğiyle; eşitleme zamanı yalnız başarıda; 23/25 saatlik günlerde seçilen takvim saati korunur ve sonraki günlere yanlış normalleşme yayılmaz.

## E. Geri al ve çöp kutusu

1. Mevcut şifreli DB şeması v14'ten v15'e yalnız note_trash tablosu ve indeksi eklenerek geçirilir. Canlı notlar değiştirilmez.
2. Çöp kutusu varsayılan açık ve 30 gün saklamalıdır. Kapatan kullanıcı sonraki silmelerin kalıcı olacağı konusunda bilgilendirilir; mevcut çöp kutusu sessizce boşaltılmaz.
3. Silmeden önce alarm/erteleme iptal edilir. Sonra asıl notun tüm alanları ve silinme zamanı aynı SQLCipher içindeki çöpe aktarılır; canlı kayıt atomik işlemde kaldırılır.
4. Çöp kayıtları normal liste, arama, widget, yedek ve başlangıç alarm eşitlemesine girmez. Silme sonrası sekiz saniyelik Geri al sunulur.
5. Geri yükleme kimlik ve içeriği korur. Gelecek/tekrarlı etkin not yeniden planlanır; geçmiş tek seferlik not devre dışı döner ve aniden çalmaz. Eski erteleme canlandırılmaz. Alarm kimliği başka canlı notla çakışırsa yeni güvenli kimlik ayrılır.
6. Not başına düzenleme/silme/geri yükleme sıralanır; yinelenen geri yükleme çoğaltmaz. DB geri yüklemesi başarılı fakat alarm hatalıysa bu durum kullanıcıya açıklanır.
7. Kalıcı silme ve kutuyu boşaltma açık onay ister. Tüm notları sil işlemi, onayından sonra hem canlı notları hem çöpteki kayıtları kalıcı kaldırır.
8. Süresi dolan kayıtlar başlangıçta ve çöp kutusu açılışında temizlenir. Kullanıcının dış dosyaları ve ortak ekler silinmez. DB kaydını silmek güvenli fiziksel disk silme iddiası taşımaz.

Kabul: veri geçişi koruyucu; iptal başarısızsa canlı kayıt kalır ve yeniden denenebilir; yeniden başlatmada çöp korunur; çift geri yükleme bir canlı not oluşturur; geçmiş not çalmaz; kalıcı işlem iptali hiçbir kaydı kaldırmaz.

## İş sırası, dosya sahipliği ve doğrulama

1. Plan kaydedilir; sonra kaynak değişiklikleri başlar.
2. Bağımsız yedek, gizlilik ve sağlık işleri yardımcı ajanlara ayrılır. Ana ajan ortak DB/Cubit, yönlendirme, çeviriler ve bütünleştirmeyi yönetir. Kritik güvenlik değişiklikleri ayrıca gözden geçirilir.
3. Servis davranışları önce test edilir; sayfalar bu servislerle birleştirilir. Sadece UI başarı mesajıyla tamamlanmış sayılmaz.
4. Hedefli servis/widget testleri, bütün uygulama testleri, statik analiz ve format kontrolü yapılır. Hata düzeltmesi sonrası ilgili testler yeniden çalıştırılır.
5. Test kapsamı: yedek kötü giriş/uyumluluk/yan etkisiz ret; kilit/iptal/yeniden kilit/Back; native eski snapshot; canlı sağlık sayacı; takvim/DST; çöp/geri al/kalıcı sil; kayıt/snapshot performans mantığı.
6. Sonuç belgesi, testlerin gerçekte hangi düzeyde çalıştığını ve cihaz üzerinde kalan doğrulamaları ayrı belirtir. APK/build/assemble alınmaz.

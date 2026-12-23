# Güvenlik, performans ve kurtarma: kullanım

## Yedekleme

Ayarlar > Yedekleme & Google Keep Aktarımı ekranındaki mevcut işlemler kullanılır. Şifreli v1 yedek biçimi korunur. Açılan JSON 50 MiB, şifreli zarf 70 MiB, not sayısı 10.000, medya sayısı 2.000, tek medya 25 MiB ve toplam medya 45 MiB ile sınırlıdır; toplam JSON sınırı ayrıca geçerlidir.

Dosya uzunluğu okumadan önce ve okuma sırasında denetlenir. Zarf/anahtar türetme parametreleri, notlar ve medya kalıcı yazımdan önce doğrulanır. Ağır JSON ve kriptografi işlemleri işçi isolate'ta çalışır. Düz JSON medya veya yerel dosya yolu taşıyamaz. Şifreli ekler uygulamanın özel klasörüne güvenli adlarla çıkarılır.

Paylaşım geçici dosyaları çakışmayan adlar kullanır. Android paylaşım hedefinin dosyayı okuma süresi korunur; iptal/hata temizliği ve başlangıç/yeni dışa aktarımda eski dosya temizliği uygulanır. Kullanıcının dışarıdaki dosyaları silinmez.

## Performans ve alarm sağlığı

Ayarlar > Alarm sağlığı ekranında izinler, bekleyen/hatalı eşitlemeler, saat dilimi, son başarılı eşitleme ve yerel kayıt süreleri görülebilir. Ölçümler yalnız uygulama oturumu boyunca bellekte tutulur; not metni veya kişi bilgisi içermez. Her ölçüm en fazla 128 örnek tutar; p50 ve p95 bu örneklerin yüzdelikleridir.

Yinelenen not yüklemeleri birleştirilir. Alarm/bildirim tanımını değiştirmeyen metin ve renk düzenlemeleri gereksiz alarm iptal/kurulumuna girmez; mevcut erteleme korunur. Widget en iyi sınırlı adayları seçer ve aynı veriyi gereksiz yere tekrar yayımlamaz.

Deneme düğmesi bir dakika sonrası için gerçek bir not oluşturur. Hazır, kurulumu süren ve hatalı sonuçlar ayrı belirtilir. Deneme notu sonradan normal not gibi silinebilir. Üreticinin otomatik başlatma durumu Android tarafından genel bir API ile doğrulanamadığından bilinmiyor olarak gösterilir.

Günlük/haftalık/aylık tarih hesapları yerel takvim saatini korur. Yaz saati boşluğunda normalleşen ilk saatin sonraki günlük alarmlara yayılması önlenir. Arka plan bakımının silinmiş/devre dışı/pending-delete bir not için eski snapshot'tan kurduğu kapsam yeniden denetlenip iptal edilir.

## Gizlilik

Ayarlar > Gizlilik ekranından uygulama kilidi ve widget görünürlüğü ayrı seçilir. Kilidi açmak veya kapatmak cihaz doğrulaması ister. Kullanıcı iptal ederse değişiklik yapılmaz. Uygulama arka plandan dönünce yeniden kilitlenir; desteklenen Android sürümünde biyometrik doğrulama veya cihaz ekran kilidi kullanılır.

Kilit açıkken ekran görüntüsü ve son uygulamalar önizlemesi korunur. Hatırlatma araması ve okuma ekranı kilitliyken de erişilebilir; aramadan normal ekranlara dönünce koruma sürer. Widget görünürlüğü ayrı bir tercihtir: tam içerik, yalnız başlık veya gizli. Gizleme Dart verisine ve native widget okuma/kaydetme katmanına uygulanır; eski snapshot'lar da denetlenir.

Uygulama biyometrik veri saklamaz. Bu kilit, uygulama arayüzünü işletim sistemi doğrulamasıyla korur; ek dosyaları biyometrik bir anahtarla yeniden şifreleyen ayrı bir dosya kasası değildir.

## Çöp kutusu ve geri al

Ayarlar > Çöp kutusu ekranında silinen notlar geri yüklenebilir. Çöp kutusu varsayılan açık ve 30 gün saklamalıdır. Normal silme alarmı iptal eder ve notu şifreli veritabanındaki çöp tablosuna taşır. Silmeden sonra sekiz saniyelik Geri al eylemi sunulur.

Gelecekteki/tekrarlı etkin not geri yüklendiğinde alarm yeniden planlanır. Geçmiş tek seferlik not devre dışı döner; aniden aramaz. Eski erteleme geri getirilmez. Kurulum bekliyor veya başarısızsa bu durum belirtilir.

Çöp kutusunu kapatmak mevcut kutuyu boşaltmaz. Sonraki silmeler kalıcı olur ve geri alınamaz. Tek kaydı kalıcı silme, kutuyu boşaltma ve Tüm notları silme açık onay gerektirir. Tüm notları silme hem canlı hem çöpteki kayıtları kaldırır. Kullanıcının dış dosyaları veya ortak ekleri silinmez; kayıt silmek güvenli fiziksel disk silme iddiası taşımaz.

Şema v14'ten v15'e yeni çöp tablosu/indeksi eklenerek geçirilir; mevcut canlı notlar korunur. Bu kodu cihazında ilk kez çalıştırmadan önce mevcut şifreli yedeğini saklamak iyi bir geri dönüş noktası sağlar.

## Doğrulama sınırları

Flutter testleri ve statik analiz, gerçek Android biyometrik donanımını, SQLCipher sürüm geçişini ve launcher davranışını doğrulamaz. Bu çalışmada APK/build/assemble alınmaz. Gerçek cihazda kilit açma/iptal, arka plandan dönüş, gelen arama istisnası, eski widget snapshot'ı, şema geçişi ve gerçek deneme alarmı ayrıca kontrol edilmelidir. Fiziksel cihazda performans ölçülmeden yüzde hızlanma iddiası yapılmaz.

## Çalıştırılan kontroller

- Genel Flutter test paketi çalıştırıldı. Bulunan eski test/fixture uyuşmazlıkları ve eşzamanlı okuma/geri yükleme hataları düzeltildi; etkilenen testler yeniden çalıştırıldı.
- Son hedefli grup: 42/42 başarılı. Not kurtarma ve eşzamanlı yükleme, mevcut Cubit akışları, widget snapshot'ı, silinmiş not için arka plan koruması, alarm sağlığı servisi ve DST boşluğu testleri dahildir.
- Ayrı alarm/tekrar/DST grubu 47/47; editör/premium/ayarlar/çöp kutusu grubu 15/15; uygulama gezinmesi/paylaşım/widget yolculukları grubu 26/26 geçti. Sağlık arayüzünün canlı sayaç ve RTL testleri ayrıca geçti.
- Yedek uyumluluğu/yan etkisiz ret, gizlilik servisi/Back kilidi ve diğer regresyonlar genel test çalıştırmasında geçti. Son değişikliklerden sonra genel paketin tek parça yeniden çalıştırması yerine etkilenen gruplar yeniden doğrulandı.
- Son statik analiz: 0 sorun. Format kontrolü: 142 dosya, 0 değişiklik. Değişiklik boşluk kontrolü temiz. Üç çeviri JSON dosyası ayrıştırıldı.
- APK/build/assemble, gerçek cihaz biyometrisi, SQLCipher geçişi ve launcher testi çalıştırılmadı.

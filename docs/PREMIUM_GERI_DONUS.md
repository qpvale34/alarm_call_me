# Premium öncesi geri dönüş noktası

Oluşturulma: 4 Aralık 2026. Bu kayıt, widget boyutları, premium, satın alma ve reklam değişikliklerinden önce oluşturuldu. Çalışma ağacı temizdi.

- Git commit: `5b85fb878febd936ca623b8fe90ca4e7ccb1d2bf`
- Kaynak arşivi: `docs/checkpoints/pre-premium-2026-12-04-5b85fb8.zip`
- Arşiv, bu commit içindeki takip edilen kaynakları içerir. APK, veritabanı, cihaz notları, indirilen ses paketleri ve derleme çıktıları içermez.

## Güvenli geri dönüş

Mevcut çalışmanızı korumak için proje klasörünü silmeyin veya üzerine arşiv açmayın. Arşivi yeni ve boş bir klasöre çıkarın. Bu klasörde premium öncesindeki kaynaklarla çalışabilirsiniz. Git geçmişi arşivde bulunmaz; mevcut depoda kalır.

Git üzerinden ayrı çalışma klasörü oluşturmak için proje klasöründe şu komutu çalıştırın:

```powershell
git worktree add --detach ..\alarm_call_me-premium-oncesi 5b85fb878febd936ca623b8fe90ca4e7ccb1d2bf
```

Bu komut mevcut dosyaları değiştirmez. Hedef klasör önceden bulunmamalıdır. Kod değişikliklerini geri almak, cihazdaki notları veya satın alma durumunu geri yüklemez. Gerekirse uygulamanın yedekleme sayfasından ayrıca şifreli veri yedeği alın.

## Test ve yayın ayrımı

Örnek sahip kodu `123456`, yerel geliştirme içindir. Uygulamaya gömülen kodlar veya yalnızca cihazda tutulan premium durumu, güvenilir lisans doğrulaması sağlamaz. Üretimde örnek kodu kapatın; yetkili kodlar için sunucuda doğrulama ve Google Play satın almaları için sunucu doğrulaması ekleyin.

Google Play ürün kimliği ve AdMob kimlikleri henüz hazır değildir. Gerçek ödeme ve reklam yayını, bu kimlikler yapılandırılıp mağaza testleri tamamlanana kadar etkinleştirilmemelidir. Reklam geliri ülke, doluluk, kullanıcı izinleri ve kullanım sıklığına bağlıdır; ABD veya başka bir bölge için gelir garantisi yoktur.

Yayın öncesi: Play Console içinde tek seferlik premium ürününü oluşturun, lisans test hesaplarıyla satın alma/geri yükleme/iptal akışlarını doğrulayın. AdMob uygulamasını ve reklam birimini oluşturun; gizlilik mesajlarını, ilgili ABD eyaletleri ve Avrupa kullanıcı izinlerini yapılandırın. Veri güvenliği ve gizlilik politikası beyanlarını kullanılan SDK'lara göre güncelleyin. Reklam testlerinde yalnızca test reklamlarını kullanın.

Resmî kaynaklar: https://developers.google.com/admob/flutter/privacy ve https://pub.dev/packages/in_app_purchase

## Bu sürümün ayarları

Ayarlar içindeki **Premium kilidini aç** sayfasında sahip kodu alanına `123456` yazın. Açılan premium durumu cihazda saklanır; iki ana ekran widget'ı yenilenir ve reklam alanı kaldırılır. Kodun uzunluğu altı rakamla sınırlı değildir; özel uzun bir kod kullanılabilir. Örnek kod üretim için güvenli değildir.

Premium kapsamına seçilen metni hızlı nota aktarma, paylaşılan metin/link/resimleri hızlı nota ekleme ve çevrimdışı doğal AI sesleri de dahildir. Kilitliyken paylaşım içeriği yükseltme ekranı boyunca korunur; premium açılıp geri dönüldüğünde hızlı not penceresi açılır. Kullanıcı kaydetmeden not oluşturulmaz. AI seslerinin indirme, seçme ve önizleme işlemleri kilitlidir; önceden seçilmiş AI sesi varsa normal hatırlatmalar kayıtlı sistem sesiyle okunur. Sistem sesi ve kişisel ses tercihleri değiştirilmez.

Ana widget'ın yatay/dikey yeniden boyutlandırma ayarı zaten açıktır. Yerleşimler mevcut genişliği doldurur; ortak iç boşluk ve hızlı not görselinin üst hizası düzenlenmiştir. Launcher'ın dış boşluğu ve önceden eklenen widget için sakladığı boyut bilgisi uygulama tarafından yönetilmez. Görünüm veya genişletme davranışı eski kalırsa widget'ı kaldırıp yeniden ekleyin; notlarınız korunur.

Derleme veya çalıştırma yapılandırmasına verilebilen Dart tanımları:

| Tanım | Anlamı |
| --- | --- |
| `PREMIUM_OWNER_CODE` | Örnek `123456` yerine kullanılacak sahip kodu. Uygulama paketinden çıkarılabilir. |
| `PREMIUM_OWNER_CODE_ENABLED` | Varsayılan `true`. Mağaza yayını için `false` yaparak yerel kodla açmayı kapatın. |
| `PREMIUM_PLAY_PRODUCT_ID` | Play Console içindeki tek seferlik premium ürün kimliği. Boşsa gerçek satın alma kullanılamaz. |
| `ADMOB_ANDROID_APP_ID` | Kendi AdMob Android uygulama kimliğiniz (`ca-app-pub-…~…`). Android manifestine de aynı tanımdan aktarılır. |
| `ADMOB_ANDROID_BANNER_ID` | Aynı yayıncı hesabının banner reklam birimi (`ca-app-pub-…/…`). |

Tanımlar `--dart-define=ANAHTAR=DEGER` biçimindedir. Debug çalıştırmada Google'ın test reklam kimlikleri kullanılır. Release sürümünde kendi geçerli uygulama ve banner kimlikleri birlikte verilmedikçe reklam istenmez. Profile sürümünde reklam kapalıdır.

Reklam yalnızca aktif/geçmiş notlara bakılan ana ekrandaki küçük banner alanındadır. Not yazarken, hızlı not penceresinde veya arama/okuma ekranında reklam gösterilmez. Premium açılınca banner kaldırılır. Reklam talebi, Google UMP izin akışından sonra `canRequestAds` sonucuna bağlıdır. Gerekli bölgelerde reklam gizlilik seçenekleri premium sayfasından yeniden açılabilir. Kesintili tam ekran reklam veya zorunlu ödüllü reklam eklenmemiştir.

Gelir optimizasyonunu yayın sonrasında ölçümle yapın: ABD ve diğer ülkelerde oturum başına reklam geliri, doluluk, gecikme ve kullanıcıların uygulamaya dönüş oranını birlikte izleyin. AdMob teklif verme/arabuluculuk ağlarını hesap üzerinden deneyebilirsiniz; ağ başına SDK, izin ve veri beyanı gerekebilir. Yalnızca eCPM artışına bakarak reklam sıklığını yükseltmeyin. Bu sürüme gelir veya kullanıcı profili tahmini eklenmemiştir.

Play akışı satın alma ve geri yükleme olaylarını dinler; eşleşen ürün ve satın alma durumunu kontrol eder, yerel hakkı kaydeder ve uygun işlemi tamamlar. Sunucu tarafında satın alma jetonu doğrulaması, iade/iptal sonrası hakkın kaldırılması ve cihazlar arası sahip kodu yönetimi henüz yoktur. Gerçek satışa geçmeden bunları tamamlayın; mevcut entegrasyon test altyapısıdır.

Bu çalışma sırasında APK/build/assemble çalıştırılmadı. Gerçek launcher boyutlandırması, Play test satın alması ve AdMob izin/reklam gösterimi ayrıca cihaz üzerinde doğrulanmalıdır. Yeni widget ölçülerinin launcher'a geçmesi için mevcut widget'ı kaldırıp yeniden eklemek gerekebilir; bu işlem notları silmez.

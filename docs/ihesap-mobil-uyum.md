# IHesap ile mobil uyum

Karşılaştırma kaynağı: IHesappWeb yerel `origin/main` referansı `7142321a`, IHesappBackend yerel `dev` dalı `037e8f14`, FilERP Mobile `dfd1439` ve bu çalışmadaki değişiklikler. Web çalışma kopyası `27c749f6` olduğu için daha yeni Git referansı incelendi.

Mobilde satış ve alış faturası, irsaliye, sipariş, teklif, cari ve stok kartları, ambar giriş/çıkış ve depo transferi, kasa/banka işlemleri, tahsilat, çek/senet akışları ve yönetici dashboard’u zaten bulunuyor. Aşağıdaki sıra, bu akışlarda eksik kalan işleri ve ayrı mobil ekran gerektiren modülleri gösterir.

| Sıra | İş | Mobildeki durum ve kapsam |
| --- | --- | --- |
| 1 | Satış e-fatura/e-arşiv ve e-irsaliye gönderimi | Android ve iOS kodu güncellendi. Mobil, IHesappBackend üzerindeki `EBelge/send-invoice/{id}` ve `EBelge/send-waybill/{id}` uçlarına belge kimliğiyle istek yapar. Doğrudan gönderim ile portal kuyruğu ayrı işlemlerdir. |
| 2 | Gelen alış faturalarını görüntüleme | Android ve iOS kodu güncellendi. Alış Faturaları ekranından açılır. `EBelge/alis-fatura/cari-liste` üzerinden tarih, cari VKN/TCKN ve eşleştirme durumu filtreleriyle sayfalı liste alınır. |
| Kapsam dışı | Gelen faturayı portaldan aktarma | Bu işlem IHesappWeb üzerinden yapılır. |
| Kapsam dışı | Alış faturası ve irsaliyesi e-belge eşleştirme | Eşleştirme ve eşleşmeyi kaldırma IHesappWeb üzerinden yapılır. |
| 5 | Cari ve ödeme işlemleri | Android ve iOS’ta ödeme listeleme, yeni kayıt, düzenleme ve onaylı silme mevcut. Alış faturası, kendi ödemelerini açar. Cari Detay’da özel hesap kapatma geçmişi, yeni kapatma ve silme yetkisiyle onaylı geri alma mevcut. Cari mutabakat şimdilik mobil kapsam dışıdır. Mevcut kasa/banka/tahsilat ekranlarının özel hesap kapatma davranışı ayrıca doğrulanmalı. Çek/senet avansı ve taksit alanları için DTO ve ekran bazında karşılaştırma gerekli. |
| 6 | Ticari onay ve satınalma | Alış/satış teklif ve siparişleri mevcut. Android ve iOS’ta sırası gelen alış ve satış siparişlerini listeleme, kalem onayı ve sonraki onaycıya aktarma mevcut. Talep, teklif onayı ve proforma fatura ayrı iş olarak duruyor. Onay yetkileri ve durum geçişleri her işlem için ayrı doğrulanmalı. |
| 7 | Stok sayımı ve kart işlemleri | Stok kartı, depo hareketleri, stok sayımı, sayım birleştirme/aktarma ve sayım fark raporu mevcut. Seri/parti ve fiyat listesi yönetimi için mobil ekranlar eksik. |
| 8 | İlave modüller | Üretim emri/kaydı, reçete, kapasite analizi, finans planı/takibi, gider fişi, muhasebe ve DYS için öncelik kullanım ihtiyacına göre belirlenecek. Bildirimler ve geri bildirim/sohbet ayrıca ele alınacak. |

Kapsam işlev bazındadır. Web’deki responsive ve CSS değişiklikleri Flutter ekranları için ayrı değerlendirilir. Gelen fatura iptali için önce güncel web akışı doğrulanmalı. Web’de eski gelen fatura servisi ve ekran bağlantısı kaldırıldığı için bu eski servis mobilde temel alınmayacak.

Her adım Android ve iOS’ta birlikte uygulanır. Kullanılan API sözleşmesi ve yetki kontrolü doğrulanır. E-belge testlerinde sahte yanıtlar veya kayıt oluşturmayan kontroller kullanılır.


## Mobil için önerilen sonraki işler

Aşağıdaki sıra kapsam görüşmesi içindir. İlk sürüm önerileri Android ve iOS için ortaktır.

| Öncelik | IHesappWeb işlevi | Mobilde önerilen ilk kapsam |
| --- | --- | --- |
| 1 | Alış/satış sipariş onayları | Android ve iOS’ta eklendi. Onay sırası gelen belgeler mevcut yetkilerle listelenir, kalemler tek tek onaylanır. Son aşamada onay tamamlanır, diğer aşamalarda sonraki onaycıya iletilir. |
| 2 | Stok sayımı | Depo ve sayım fişi seç, barkodla stok bul, sayılan miktarı kaydet ve farkı göster. Sayımı stok hareketlerine aktarmayı ayrı değerlendir. |
| 3 | Cari risk ve vade | Cari detayda risk, limit ve vadesi geçmiş hareketlerin özeti. Web’deki cari risk kayıtlarını mobilde önce görüntüle. |
| 4 | Stok fiyat listeleri | Stok detayından geçerli fiyatları ve dövizlerini görüntüle. Mobilde mevcut ürün aramasını kullan. |
| 5 | Satış proforma faturası | Proformaları listele ve görüntüle. Yeni kayıt açma ile PDF paylaşımını ayrı adım olarak değerlendir. |
| 6 | Alış talepleri | Mevcut talepleri listele ve kalemleri görüntüle. Talep kaydı ve kalem onaylarını sonraki aşamaya al. |
| 7 | Gider fişi | Sahada basit gider kaydı ve fiş geçmişi. Belge eki ihtiyacını ayrıca değerlendir. |
| 8 | Bildirim merkezi | Mevcut IHesap bildirimlerini uygulama içinde listele. Telefonun anlık bildirimleri ayrı kapsamdır. |

Üretim planlama, DYS ve finans planlamasında önce mobilde günlük yapılacak belirli iş seçilmeli. Avans, cari mutabakat, portaldan aktarma ve e-belge eşleştirme bu öncelik listesine dahil değildir.

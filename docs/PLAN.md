# MacBook Lively: Proje Planı

**Amaç:** MacBook'lar için ücretsiz, açık kaynak, Wallpaper Engine tarzı canlı duvar kağıdı uygulaması.

## Mimari

| Parça | Görev |
| --- | --- |
| `LivelyCore` | Kütüphane, YouTube bağlantıları, duraklatma kuralları, kilit ekranı katalogu (arayüzsüz, test edilebilir) |
| `MacBookLively` | SwiftUI arayüzü, menü çubuğu, masaüstü video motoru |
| `LoopRenderer` | Hazır arka planları Metal ile kusursuz döngü olarak üreten geliştirici aracı |

## Teknik kararlar

- **Masaüstü:** Her ekranda, simgelerin hemen altında tıklamaları geçiren bir pencere. Video donanımla çözülür; aynı videoyu gösteren ekranlar tek oynatıcıyı paylaşır.
- **Kilit ekranı:** macOS üçüncü taraf pencerelere izin vermez. Video, macOS'in kendi hareketli duvar kağıdı katalogunun kullanıcıya ait kopyasına eklenir. Yönetici şifresi gerekmez; önceki ayar yedeklenir ve geri yüklenebilir.
- **YouTube:** `yt-dlp` ve `deno` ilk kullanımda resmi sürümlerden indirilir, SHA-256 ile doğrulanır. Yalnızca görüntü akışı alınır, bu yüzden `ffmpeg` gerekmez.
- **Tasarruf:** Masaüstü görünmüyorsa, pildeyken, Düşük Güç Modu'nda, ısınmada, ekran kilitli ya da kapalıyken durur.

## Aşamalar

1. Proje iskeleti ve plan
2. Çekirdek kütüphane ve testler
3. Hazır arka planlar
4. Masaüstü motoru, arayüz, içe aktarma ve tasarruf ayarları
5. Kilit ekranı
6. Gerçek cihazda test, README ve ilk sürüm

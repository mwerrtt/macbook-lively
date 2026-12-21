<div align="center">

<img src="docs/images/icon.png" width="120" alt="MacBook Lively simgesi">

# MacBook Lively

**Mac'in için ücretsiz, açık kaynak canlı duvar kağıtları. Hem masaüstünde hem kilit ekranında.**

[English](README.md)

<img src="docs/images/library.png" width="860" alt="MacBook Lively kütüphanesi">

</div>

## Neler yapar?

- **Masaüstünü canlandırır.** Seçtiğin video tüm ekranlarda ve tüm masaüstü alanlarında, simgelerinin arkasında oynar.
- **Kilit ekranını canlandırır.** Tek tıkla videonu macOS'in hareketli duvar kağıtlarına ekler, tek tıkla eskisini geri getirir.
- **YouTube'dan ekler.** Bağlantıyı yapıştır, kaliteyi seç, videonun tamamını ya da bir bölümünü al.
- **Kendi dosyalarını ekler.** MP4, MOV ve M4V dosyalarını seç ya da pencereye sürükle.
- **Seni yormaz.** Görünmediği zaman kendiliğinden durur.

## Hazır duvar kağıtları

<img src="docs/images/wallpapers.gif" width="100%" alt="Kuzey Işıkları, Günbatımı Kumulları ve Derin Mavi">

<div align="center"><b>Kuzey Işıkları</b> · <b>Günbatımı Kumulları</b> · <b>Derin Mavi</b></div>

## Pil dostu

| Duvar kağıdı şu durumda durur | Varsayılan |
| --- | --- |
| Ekran kilitli ya da uykuda | Her zaman |
| Bir pencere masaüstünü kaplıyor | Açık |
| Düşük Güç Modu açık | Açık |
| Mac ısındı | Açık |
| Başka bir uygulama kullanıyorsun | İsteğe bağlı |
| Mac pille çalışıyor | İsteğe bağlı |

## Kurulum

macOS 14 ya da üzeri ve Xcode (ya da Command Line Tools) gerekir.

```bash
git clone https://github.com/mwerrtt/macbook-lively.git
cd macbook-lively
./scripts/build.sh
open dist
```

**MacBook Lively**'yi Uygulamalar klasörüne sürükleyip aç. Pencereyi kapatınca menü çubuğunda çalışmaya devam eder.

## Kilit ekranı

macOS kilit ekranında yalnızca kendi hareketli duvar kağıtlarını oynatır. Uygulama, videonu bu listenin sana ait kopyasına ekleyip seçer. Yönetici şifresi gerekmez ve önceki seçimin yedeklenir. Bu, Apple'ın resmi bir arayüzü olmadığı için bir macOS güncellemesi özelliği bozabilir. macOS 26 üzerinde geliştirildi ve denendi.

## YouTube

İlk kullanımda [yt-dlp](https://github.com/yt-dlp/yt-dlp) ve [Deno](https://github.com/denoland/deno) resmi sürümlerinden indirilir (yaklaşık 80 MB) ve SHA-256 ile doğrulanır. Ses indirilmez. Yalnızca kullanma hakkın olan videoları ekle; indirme YouTube'un koşullarına aykırı olabilir.

## Lisans

[MIT](LICENSE)

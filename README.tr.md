<div align="center">

<img src="docs/images/icon.png" width="120" alt="MacBook Lively simgesi">

# MacBook Lively

**Mac'in için ücretsiz, açık kaynak canlı duvar kağıtları. Hem masaüstünde hem kilit ekranında.**

[**macOS için indir**](https://github.com/mwerrtt/macbook-lively/releases/download/v1.2.0/MacBook-Lively-1.2.0.zip) · [Kurulum](#kurulum) · [Kilit ekranı](#kilit-ekranı) · [YouTube](#youtube) · [English](README.md)

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-1f6feb) ![Swift](https://img.shields.io/badge/Swift-SwiftUI-f05138) ![Lisans: MIT](https://img.shields.io/badge/lisans-MIT-2ea043)

<img src="docs/images/library.png" width="860" alt="MacBook Lively kütüphanesi">

</div>

## Neler yapar?

- **Masaüstünü canlandırır.** Seçtiğin video tüm ekranlarda ve tüm masaüstü alanlarında, simgelerinin arkasında oynar.
- **Kilit ekranını canlandırır.** Tek tıkla videonu macOS'in hareketli duvar kağıtlarına ekler, tek tıkla eskisini geri getirir.
- **YouTube'dan ekler.** Bağlantıyı yapıştır, kaliteyi seç, videonun tamamını ya da bir bölümünü al. Kaliteyi sonradan sağ tıkla değiştirebilirsin.
- **Kendi dosyalarını ekler.** MP4, MOV ve M4V dosyalarını seç ya da pencereye sürükle.
- **Seni yormaz.** Görünmediği zaman kendiliğinden durur.
- **Türkçe ve İngilizce.** Sistem dilini izler ya da ayarlardan seçtiğin dili kullanır.

## Hazır duvar kağıtları

<img src="docs/images/wallpapers.gif" width="100%" alt="Kuzey Işıkları, Günbatımı Kumulları ve Derin Mavi">

<div align="center"><b>Kuzey Işıkları</b> · <b>Günbatımı Kumulları</b> · <b>Derin Mavi</b></div>

## Pil dostu

<img src="docs/images/settings.png" width="640" alt="Güç ayarları">

| Duvar kağıdı şu durumda durur | Varsayılan |
| --- | --- |
| Ekran kilitli ya da uykuda | Her zaman |
| Bir pencere masaüstünü kaplıyor | Açık |
| Düşük Güç Modu açık | Açık |
| Mac ısındı | Açık |
| Başka bir uygulama kullanıyorsun | İsteğe bağlı |
| Mac pille çalışıyor | İsteğe bağlı |

## Kurulum

1. **[MacBook-Lively-1.2.0.zip](https://github.com/mwerrtt/macbook-lively/releases/download/v1.2.0/MacBook-Lively-1.2.0.zip)** dosyasını indirip aç. macOS 14 ya da üzeri gerekir.
2. **MacBook Lively**'yi Uygulamalar klasörüne sürükleyip aç.
3. Uygulamada ücretli Apple geliştirici imzası olmadığı için macOS ilk açılışı engeller. **Sistem Ayarları > Gizlilik ve Güvenlik** bölümünde aşağı inip **Yine de Aç**'a tıkla. Bunu yalnızca bir kez yaparsın.

Pencereyi kapatınca uygulama menü çubuğunda çalışmaya devam eder.

<details>
<summary><b>Kendin derlemek istersen</b></summary>

Xcode ya da Command Line Tools gerekir.

```bash
git clone https://github.com/mwerrtt/macbook-lively.git
cd macbook-lively
./scripts/build.sh
open dist
```

</details>

## Kilit ekranı

<img src="docs/images/lockScreen.png" width="640" alt="Kilit ekranı sayfası">

macOS kilit ekranında yalnızca kendi hareketli duvar kağıtlarını oynatır. Uygulama, videonu bu listenin sana ait kopyasına ekleyip seçer. Yönetici şifresi gerekmez ve önceki seçimin yedeklenir. Bu, Apple'ın resmi bir arayüzü olmadığı için bir macOS güncellemesi özelliği bozabilir. macOS 26 üzerinde geliştirildi ve denendi.

## YouTube

İlk kullanımda [yt-dlp](https://github.com/yt-dlp/yt-dlp) ve [Deno](https://github.com/denoland/deno) resmi sürümlerinden indirilir (yaklaşık 80 MB) ve SHA-256 ile doğrulanır. Ses indirilmez. Yalnızca kullanma hakkın olan videoları ekle; indirme YouTube'un koşullarına aykırı olabilir.

## Lisans

[MIT](LICENSE)

# LUME Music

Офлайн-плеер для iPhone (iOS 26): Swift, SwiftUI, Liquid Glass, AVAudioEngine, SwiftData.
Без рекламы, регистрации и серверов.

> **Статус: в разработке.** Приложение собирается, все 13 тестов на симуляторе iOS проходят,
> на iPhone приложение не проверялось. Подробнее: [TEST_REPORT.md](TEST_REPORT.md).

## Что написано
- Импорт из «Файлов», папок, ZIP, «Открыть в LUME», по Wi-Fi с компьютера.
- Скачивание по ссылке: прямые файлы и ZIP, Internet Archive, Яндекс Диск, Google Диск, Dropbox, ленты подкастов, страницы со ссылками на файлы. YouTube, Spotify, Apple Music, VK и другие стриминговые сервисы не поддерживаются: они не разрешают скачивать музыку.
- MP3, FLAC, WAV, AAC, M4A, ALAC, AIFF, OGG Vorbis, Opus.
- Очередь, shuffle, repeat, gapless, crossfade 0–12 с, нормализация, скорость, таймер сна, экран блокировки.
- 10-полосный эквалайзер с пресетами и защитой от клиппинга.
- Home, Search, Library, Playlists, Now Playing (3 режима), тексты LRC/TXT, LUME Recap.
- Виджеты, команды Siri, русский / английский / румынский.

## Документы
[Сборка](BUILD_GUIDE.md) · [Установка на iPhone](INSTALL_IPHONE.md) · [Архитектура](ARCHITECTURE.md) ·
[Тесты](TEST_REPORT.md) · [Прогресс](PROGRESS.md) · [Не сделано](TODO.md) · [Ошибки](BUG_REPORT.md) · [Изменения](CHANGELOG.md)

## Как добавить музыку
1. **С компьютера:** в приложении «Медиатека → + → Передача по Wi-Fi», откройте показанный адрес в браузере, введите код, перетащите файлы.
2. **Из «Файлов» или iCloud Drive:** «+ → Импорт из Файлов».
3. **AirDrop, мессенджеры:** «Поделиться → LUME».

Тексты: файл `.lrc` или `.txt` с тем же именем, что и песня, импортируется вместе с ней.

## Лицензии зависимостей
- [ZIPFoundation](https://github.com/weichsel/ZIPFoundation): MIT.
- [stb_vorbis](https://github.com/nothings/stb): public domain или MIT, лежит в `Packages/LumeCore/Sources/CStbVorbis`.
- Opus декодирует Core Audio; LUME только перепаковывает Ogg в CAF своим кодом.

# Архитектура

```
Packages/LumeCore   чистая логика без Apple-фреймворков (тестируется на Linux)
LumeMusic/App       точка входа, AppEnvironment (внедрение зависимостей), настройки
LumeMusic/Core      Audio, Database, Import, Metadata, Networking, Storage
LumeMusic/Features  экраны
LumeMusic/DesignSystem  тема и компоненты
Shared              данные виджетов и App Intents (приложение + расширение)
LumeWidgets         WidgetKit
Tests, UITests      тесты на симуляторе
project.yml         описание Xcode-проекта (XcodeGen)
```

## Ключевые решения
- **Хранение:** музыка в `Application Support/Lume/Music` (не кэш, переживает обновления). База — SwiftData. При ошибке открытия база не удаляется, создаётся отдельная «recovery».
- **Звук:** два `AVAudioPlayerNode` → mixer → EQ → TimePitch → PeakLimiter. Gapless ставит следующий файл в тот же узел; crossfade использует второй узел с равномощными кривыми.
- **OGG/Opus:** оригинал не меняется; перед воспроизведением создаётся CAF в кэше (Opus без перекодирования, Vorbis декодируется в PCM).
- **Поиск:** индекс в памяти, свёртка диакритики, транслитерация кириллицы, расстояние Дамерау–Левенштейна.
- **Wi-Fi Transfer:** `NWListener`, только пока открыт экран; одноразовый 6-значный код, 5 попыток, 30 минут, токен, очистка имён файлов, проверка сигнатуры. **HTTP без шифрования**, только для доверенной сети.
- **Локализация:** `scripts/translations.txt` → `scripts/localize.py` (CI падает на пропущенном ключе).

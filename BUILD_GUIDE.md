# Сборка

## Где собирать без Mac
- **GitHub Actions** (`.github/workflows/ci.yml`): запускается при push в `main` и `claude/**`. Для публичных репозиториев стандартные раннеры бесплатны.
- **Codemagic** (`codemagic.yaml`): войти через GitHub, выбрать репозиторий и workflow **LUME Music**, нажать Start. Из артефактов: `report.txt` (ошибки и тесты), IPA, скриншоты. Бесплатный лимит macOS ограничен, см. [codemagic.io/pricing](https://codemagic.io/pricing).

## Что делает CI (`.github/workflows/ci.yml`)
1. Тесты ядра на Linux.
2. macOS 26: проверка переводов, `xcodegen generate`, тесты на симуляторе.
3. Скриншоты экранов и `LumeMusic.xcodeproj` коммитятся обратно в ветку.
4. Неподписанный IPA сохраняется как артефакт `LUME-Music-unsigned-ipa`.

## Локально
```bash
cd Packages/LumeCore && swift test
```
На Mac с Xcode 26:
```bash
brew install xcodegen && xcodegen generate && open LumeMusic.xcodeproj
```

Подписанный IPA через CI не настроен: для него нужны сертификат и профили платного Apple Developer (для приложения и виджета).

# Прогресс (для продолжения в новой сессии)

- [x] Ядро LumeCore, 19 тестов проходят (`docker run swift:6.2-noble swift test`).
- [x] Код приложения, виджетов, тестов, CI, переводы, иконки.
- [x] Первая сборка на macOS; приложение запускается на симуляторе iOS 26.
- [ ] Исправить `PlayerTests.testPlaysAdvancesAndRestores` и `ScreenshotTests.testMainScreens`.
- [ ] Просмотреть скриншоты и доработать дизайн.
- [ ] Измерить производительность, проверить на устройстве.

Ошибки CI читаются без доступа к логам: `gh api repos/{owner}/{repo}/check-runs/{id}/annotations` (их пишет `scripts/ci_report.py`).

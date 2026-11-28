# ChessCheat — Capybara Chess Tweak

## Как использовать

### Вариант А — только dylib (нужен TrollStore или jailbreak)
1. Запусти GitHub Actions → скачай `ChessCheat-dylib`
2. Инжектируй в IPA сам через `insert_dylib` на Mac

### Вариант Б — готовый IPA (нужен свой IPA)
1. Загрузи оригинальный IPA в репо как `chess_original.ipa`
2. Запусти GitHub Actions
3. Скачай `chess-cheat-patched-ipa`
4. Подпиши через Sideloadly / TrollStore

## Управление
- **3 пальца одновременно** → открыть меню
- **[+] Auto Move** — автоматически делает лучший ход
- **[+] Show Move** — показывает стрелку лучшего хода
- **[+] Predict** — запускает анализ движка (depth 15)
- Меню **перетаскиваемое**

## Как добавить IPA в репо
```bash
git clone https://github.com/ТВОЙ_ЮЗЕР/chess-cheat.git
cd chess-cheat
cp /path/to/chess.ipa chess_original.ipa
git add chess_original.ipa
git commit -m "add ipa"
git push
```

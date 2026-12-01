# Частина 1: швидкі перемоги (01–07) — план

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans. Кроки з `- [ ]`.

**Goal:** сім локальних змін, що скорочують шлях до допомоги і прибирають шум з екранів.
**Architecture:** лише Flutter (`app/lib`), без змін у Rust. Кожна зміна — окремий коміт з віджет-тестом у `app/test`.
**Tech Stack:** Flutter 3.50, material_ui, url_launcher.
**Spec:** `docs/superpowers/specs/2026-12-01-ux-review-design.md`

## Global Constraints
- Ніякого автодзвінка: лише `tel:` → набирач (ACTION_DIAL).
- Статус рецензії лишається видимим на кожній картці.
- Тексти українською, «живі» (без канцеляриту, без тире-ланцюжків).

## Review Focus
- Привітання без каталогу (немає інтернету): «Відкрити довідку» видно і працює.
- `tel:` не відкривається (ПК, планшет без телефонії): панель показує номери, помилки не видно.
- Набір пакетів, де все зняте галочками: не «Усе вже на пристрої», а «Нічого не вибрано», кнопка неактивна.
- Перший запуск у збірці зі статистикою: діалог згоди не з'являється; на наступному запуску з'являється.
- Картка без `sourceQuote`: немає кнопки «Прочитати оригінал».

---

### Task 1 (№01): привітання починається з довідки
**Files:** `app/lib/screens/welcome_screen.dart`, test `app/test/downloads_screens_test.dart`
- [ ] Тест `привітання: першою дією відкрити довідку`: є `FilledButton` «Відкрити довідку», натискання викликає `onDone(false)`; набір пакетів схований, доки не натиснуто «Підготувати до роботи без інтернету».
- [ ] `WelcomeScreen` стає StatefulWidget з `bool _prepare`; `RecommendedSetCard` показується лише після «Підготувати…».
- [ ] Тести зелені, коміт.

### Task 2 (№02): смуга SOS відкриває панель номерів
**Files:** `app/lib/widgets/brand.dart`, `app/android/app/src/main/AndroidManifest.xml` (`<queries>` для `tel`), test `app/test/brand_screens_test.dart`
- [ ] Тест `SOS: натискання показує 112, 103, 101 з назвами служб`.
- [ ] `SosBar` → `InkWell` + `showModalBottomSheet` з трьома `ListTile` (≥48 px): «112 · Єдиний номер», «103 · Швидка», «101 · ДСНС». На Android/iOS — `launchUrl(Uri(scheme:'tel', path: n))`; на ПК рядки без дії, підпис «Наберіть з телефона». Semantics: button.
- [ ] Тести, коміт.

### Task 3 (№03): згода на статистику не на першому запуску
**Files:** `app/lib/main.dart`, `app/lib/screens/settings_screen.dart`, test `app/test/stats_test.dart`
- [ ] Тест: у діалозі згоди «Так» без `autofocus`; текст згадує, що надсилається, яку картку відкрили.
- [ ] `main.dart`: `askStatsConsent` лише якщо привітання вже було показане раніше (`prefs.welcomeDone` був true при старті) і `_welcomePending == false`.
- [ ] Тести, коміт.

### Task 4 (№04): правдивий підсумок вибору пакетів
**Files:** `app/lib/downloads/download_widgets.dart`, test `app/test/downloads_screens_test.dart`
- [ ] Тест `набір: зняли всі галочки — «Нічого не вибрано»` і `кнопка: «Завантажити вибране · X»`.
- [ ] `allDone` = усі пакети `set` встановлені; якщо `todo` порожній, а не все встановлено — текст «Нічого не вибрано»; підпис кнопки «Завантажити вибране · {розмір}».
- [ ] Тести, коміт.

### Task 5 (№05): QR одразу вгорі
**Files:** `app/lib/screens/share_screen.dart`
- [ ] Коли `_info.running`: зверху «Обмін увімкнено», QR (240 px, біле поле), адреса + «Копіювати», потім «Вимкнути обмін», а інструкція в `ExpansionTile` «Як підключити інший пристрій» (згорнута). Коли вимкнено — як зараз.
- [ ] `flutter analyze` чистий, коміт.

### Task 6 (№06): діагностика Помічника в меню
**Files:** `app/lib/screens/chat_screen.dart`
- [ ] Вибір моделі, рядок про завантаження/ОЗП/CPU і «перше слово за… · токен/с» переносяться в нижню панель «Модель і діагностика» (кнопка в заголовку). У розмові лишаються застереження, відповідь, джерела, скарга.
- [ ] Тести `ai_sources_test.dart` зелені, коміт.

### Task 7 (№07): статус і оригінал на картці
**Files:** `app/lib/screens/library_screen.dart`, test `app/test/brand_screens_test.dart`
- [ ] Тест: картка з `sourceQuote` має кнопку «Прочитати оригінал», цитата згорнута; без `sourceQuote` кнопки немає; позначка «не перевірено» видима.
- [ ] Під назвою рядок: бейдж + `TextButton` «Прочитати оригінал», що прокручує до/розгортає цитату; `ExpansionTile(initiallyExpanded: false)`.
- [ ] Тести, коміт; повний `flutter test` і `flutter analyze`.

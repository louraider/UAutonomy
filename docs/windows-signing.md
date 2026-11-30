# Цифровий підпис Windows-збірок

Без підпису Windows показує синє вікно «Windows protected your PC / Unknown
publisher» (SmartScreen), а Defender іноді просить хмарну перевірку. На
Windows 11 з увімкненим Smart App Control непідписаний exe взагалі не
запуститься.

## Які є шляхи

| Шлях | Ціна | Попередження | Стан |
| --- | --- | --- | --- |
| Microsoft Store (MSIX, підписує Microsoft) | безкоштовно | немає зовсім | Submission 1 на сертифікації з 2026-11-27, див. `docs/stores.md` |
| SignPath Foundation (сертифікат на «SignPath Foundation») | безкоштовно для відкритих проєктів | менше, зникає, коли накопичиться репутація | CI готовий, треба подати заявку |
| Сертифікат OV від CA (Certum, Sectigo тощо) | платно щороку, ключ лише в хмарному HSM або на токені | так само, як SignPath | запасний варіант |
| Azure Artifact Signing | $9.99/міс | так само | недоступно: фізичні особи лише зі США й Канади |

Жоден підпис не прибирає SmartScreen одразу: з березня 2024 і EV-сертифікати
не дають миттєвої довіри. Репутація набирається від завантажень (тижні). Тому
для звичайних людей головна кнопка на сайті має вести в Microsoft Store, а
підписаний інсталятор лишається для тих, хто не користується Store.

## SignPath Foundation: що робить власник

1. Подати заявку: <https://signpath.org/apply>. Репозиторій:
   `https://github.com/louraider/UAutonomy`, ліцензія Apache-2.0, сторінка
   політики підпису: <https://uautonomy.app/code-signing>, приватність:
   <https://uautonomy.app/privacy>.
2. Увімкнути двофакторну автентифікацію на GitHub (вимога SignPath для всіх,
   хто має права запису).
3. Після схвалення в SignPath:
   - додати trusted build system «GitHub.com» і прив’язати до проєкту;
   - проєкт зі slug `uautonomy`, політика `release-signing`;
   - дві artifact configuration: `app-files` і `installer`, вміст — з
     `tools/windows/signpath/app-files.xml` і `installer.xml`;
   - (бажано) встановити GitHub App <https://github.com/apps/signpath> на
     репозиторій;
   - створити користувача CI з правом submitter і його API-токен.
4. У GitHub (Settings → Secrets and variables → Actions):
   - секрет `SIGNPATH_API_TOKEN`;
   - змінна `SIGNPATH_ORGANIZATION_ID`;
   - за потреби змінні `SIGNPATH_PROJECT_SLUG`, `SIGNPATH_POLICY_SLUG`, якщо
     slug інший.

## Як випускається підписана версія

Реліз `app` (на нього веде сайт і перевірка оновлень) оновлює лише ручний
запуск. Push у `main` кладе свіжу збірку в окремий реліз `app-main` для
тестувальників.

Поки змінної `SIGNPATH_ORGANIZATION_ID` немає, випуск без підпису:
`gh workflow run ci.yml --ref main -f release=true`.

Щойно змінна є:

- реліз робить ручний запуск з підписом:
  `gh workflow run ci.yml --ref main -f release=true -f sign=true`;
- SignPath надсилає власнику лист «approve signing request», треба схвалити
  протягом години (два запити: файли програми й інсталятор);
- CI перевіряє підписи (`app/windows/installer/check-signature.ps1`),
  ставить і запускає підписаний інсталятор і публікує реліз.


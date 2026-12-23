# Спільні позначки укриттів

Людина ділиться укриттям зі списку «Мої укриття». Точку бачать усі, коли її позначили троє різних людей (рішення Іллі від 23 грудня 2026 року). Код готовий, але **вимкнений**: звичайна збірка нічого не надсилає і не показує кнопок, сервер відповідає 503.

## Правила

| Правило | Значення |
|---|---|
| Скільки людей потрібно | 3 з різних мереж (IPv4 або IPv6 /48); родина за одним Wi-Fi — один голос |
| Та сама точка | позначки в межах 40 м |
| Скільки діє позначка | 180 днів |
| «Там зачинено» | точка зникає, коли таких голосів більше за половину від «відчинено» (2 проти 3) |
| Обмеження | 30 позначок на добу з пристрою, 60 з мережі |
| Де не працює | Донецька, Луганська, Запорізька, Херсонська області, Крим. [Дія теж не показує укриттів цих чотирьох областей](https://www.kmu.gov.ua/news/nova-posluha-v-dii-znakhodte-naiblyzhche-ukryttia-v-kilka-klikiv) |

Слабке місце: хто має три різні з'єднання (наприклад, VPN), може підробити точку. Тому на карті написано, що її додали користувачі і ніхто не перевіряв, а власник проєкту може прибрати її назавжди: `node tools/site/shared_shelters.mjs remove <широта> <довгота>`.

Люди з одним мобільним оператором інколи виходять в інтернет з однієї адреси. Тоді їхні позначки злипнуться в один голос, і точка з'явиться пізніше.

## Що зберігається

Точка, «відчинено» чи «зачинено», день. Замість номера пристрою та IP-адреси — HMAC із секретом, окремий для кожної точки. Назва й нотатки з пристрою не йдуть.

## Як увімкнути

1. У Vercel (проєкт `uautonomy`) додати Redis від Upstash: з'являться `KV_REST_API_URL` і `KV_REST_API_TOKEN`. Безкоштовно до [500 тисяч команд на місяць](https://upstash.com/pricing/redis); одна позначка — близько десяти команд.
2. Додати `SHELTERS_SECRET` (`openssl rand -hex 32`) і `SHARED_SHELTERS=on`, викласти сайт.
3. Перевірити, що `https://uautonomy.app/api/shelters` віддає `{"v":1,"items":[]}`.
4. Внести тексти нижче в `site/privacy.html` і `site/en/privacy.html`, змінити дату редакції, запустити `python3 tools/site/build_seo.py`. Там же у «Дозволах» уточнити фразу про координати.
5. Оновити відповіді про дані в магазинах (`docs/stores.md`): точне місце, за бажанням людини, для роботи застосунку.
6. Додати `--dart-define=UAUTONOMY_SHARED_SHELTERS=true` до збірок у `ci.yml` і `store.yml`, дописати пункт у `CHANGELOG.md`.

Щоб швидко вимкнути, приберіть `SHARED_SHELTERS` і викладіть сайт ще раз.

## Текст для політики приватності

> **Спільні позначки укриттів.** Якщо ви натиснули «Поділитися з усіма» в «Моїх укриттях» або «Там зачинено» на карті, застосунок надсилає на uautonomy.app точку укриття, вашу відповідь (відчинено, зачинено або прибрати) і випадковий номер, створений на вашому пристрої. Назва, нотатки й ваше власне місце не надсилаються. Щоб не порахувати одну людину двічі, сервер перетворює цей номер та IP-адресу на код, з якого їх не відновити без нашого секретного ключа, і зберігає код разом із точкою до 180 днів. Точку бачать усі, коли її позначили троє людей. Свою позначку можна прибрати кнопкою «Більше не ділитися». Щоб показати точки на карті, застосунок час від часу завантажує їхній список з uautonomy.app. Сайт розміщено на Vercel, позначки зберігає Upstash.

> **Shared shelter marks.** If you press Share with everyone in My shelters or It is locked on the map, the app sends to uautonomy.app the shelter's point, your answer (open, locked or remove) and a random number created on your device. The name, the notes and your own location are not sent. So that one person is not counted twice, the server turns that number and the IP address into a code that cannot be reversed without our secret key, and keeps the code with the point for up to 180 days. Everyone sees the point once three people have marked it. You can remove your mark with Stop sharing. To show the points on the map, the app downloads their list from uautonomy.app from time to time. The site is hosted on Vercel, and the marks are stored by Upstash.

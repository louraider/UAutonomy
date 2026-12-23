import 'package:material_ui/material_ui.dart';

/// Вкладки застосунку в порядку нижньої панелі.
abstract final class AppTab {
  static const library = 0;
  static const chat = 1;
  static const maps = 2;
  static const packs = 3;
  static const share = 4;
}

/// Запит перейти на вкладку з будь-якого місця: з помилки каталогу, з
/// екрана відсутньої карти. Головний екран слухає і перемикає.
final appTabRequest = ValueNotifier<int?>(null);

/// «Обмін» відкривається одразу на «Отримати з іншого».
final shareReceiveRequest = ValueNotifier<bool>(false);

/// Переходить на «Обмін» → «Отримати з іншого», закривши відкриті поверх
/// вкладок екрани (наприклад, «Вітаємо»).
void openReceiveFromOther(BuildContext context) {
  shareReceiveRequest.value = true;
  appTabRequest.value = AppTab.share;
  Navigator.of(context).popUntil((r) => r.isFirst);
}

/// «Мої укриття» з головної: список на «Картах», без пошуку місця.
final myPlacesRequest = ValueNotifier<bool>(false);

void openMyShelters(BuildContext context) {
  // Спершу закрити екрани поверх вкладок: «Карти» відкривають список одразу
  // на запит, і popUntil після нього закрив би й сам список.
  Navigator.of(context).popUntil((r) => r.isFirst);
  appTabRequest.value = AppTab.maps;
  myPlacesRequest.value = true;
}

/// «Найближче укриття» з головної: «Карти» самі визначають місце.
final nearestShelterRequest = ValueNotifier<bool>(false);

void openNearestShelter(BuildContext context) {
  Navigator.of(context).popUntil((r) => r.isFirst);
  appTabRequest.value = AppTab.maps;
  nearestShelterRequest.value = true;
}

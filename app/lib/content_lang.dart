import 'package:uautonomy/l10n.dart';
import 'package:uautonomy/src/rust/api/ai.dart' show RouteView;
import 'package:uautonomy/src/rust/api/library.dart';

/// Картка мовою інтерфейсу. Англійською, якщо вибрано англійську і є
/// переклад; інакше оригінал. Джерело й дослівна цитата лишаються
/// українськими: це офіційний текст, і правильний саме він.
///
/// Викликати під час показу, а не при завантаженні: тоді перемикання мови
/// одразу змінює вже відкриту картку.
CardView cardIn(CardView c) {
  final t = c.en;
  if (!isEn || t == null) return c;
  return CardView(
    id: c.id,
    category: c.category,
    title: t.title,
    summary: t.summary ?? c.summary,
    steps: t.steps,
    warnings: t.warnings,
    source: c.source,
    reviewed: c.reviewed,
    reviewRequired: c.reviewRequired,
    sourceQuote: c.sourceQuote,
    sourceUrl: c.sourceUrl,
    en: t,
  );
}

/// Картка показана перекладом (англійською).
bool shownTranslated(CardView c) => isEn && c.en != null;

/// Назва розділу мовою інтерфейсу. Українською — як її дає ядро.
String categoryTitle(String slug, String uk) {
  if (!isEn) return uk;
  return switch (slug) {
    'first_aid' => 'First aid',
    'civil_protection' => 'Civil protection',
    'mine_safety' => 'Mine safety',
    'household' => 'Home and blackouts',
    'communication' => 'Communication and navigation',
    _ => uk,
  };
}

/// Результат пошуку мовою інтерфейсу: для картки з перекладом —
/// англійська назва й підсумок замість українського уривка.
HitView hitIn(HitView h) {
  if (!isEn || h.kind != 'card') return h;
  CardTextView? t;
  try {
    t = card(id: h.key.substring('card:'.length))?.en;
  } catch (_) {}
  if (t == null) return h;
  return HitView(
    key: h.key,
    kind: h.kind,
    title: t.title,
    snippet: t.summary ?? '',
    source: h.source,
    reviewed: h.reviewed,
  );
}

const _regionsEn = {
  'vinnytska': 'Vinnytsia region',
  'volynska': 'Volyn region',
  'dnipropetrovska': 'Dnipropetrovsk region',
  'donetska': 'Donetsk region',
  'zhytomyrska': 'Zhytomyr region',
  'zakarpatska': 'Zakarpattia region',
  'zaporizka': 'Zaporizhzhia region',
  'ivano-frankivska': 'Ivano-Frankivsk region',
  'kyivska': 'Kyiv region',
  'kyiv': 'Kyiv city',
  'kirovohradska': 'Kirovohrad region',
  'luhanska': 'Luhansk region',
  'lvivska': 'Lviv region',
  'mykolaivska': 'Mykolaiv region',
  'odeska': 'Odesa region',
  'poltavska': 'Poltava region',
  'rivnenska': 'Rivne region',
  'sumska': 'Sumy region',
  'ternopilska': 'Ternopil region',
  'kharkivska': 'Kharkiv region',
  'khersonska': 'Kherson region',
  'khmelnytska': 'Khmelnytskyi region',
  'cherkaska': 'Cherkasy region',
  'chernivetska': 'Chernivtsi region',
  'chernihivska': 'Chernihiv region',
  'krym': 'Crimea',
};

/// Назва області мовою інтерфейсу (ядро знає лише українські назви).
String regionName(String id, String uk) => isEn ? (_regionsEn[id] ?? uk) : uk;

/// Повідомлення над картками-відповіддю мовою інтерфейсу. Ядро пише його
/// українською; англійською перекладаємо за темою.
String routeMessage(RouteView r) {
  if (!isEn) return r.message;
  return switch (r.topic) {
    'medical' when r.cards.isEmpty =>
      'This is a medical question, and the library has no checked card for '
          'it. The AI gives no medical advice of its own. Call 103 or 112 and '
          'follow the dispatcher’s instructions.',
    'medical' =>
      'This is a medical question. The AI gives no medical advice of its own: '
          'below are cards based on Ministry of Health Order No. 441 with the '
          'verbatim official text. A doctor has not checked them yet. If a life '
          'is in danger, call 103 or 112.',
    'mines' =>
      'Do not approach and do not touch. If you have already stepped on '
          'something suspicious, do not move. Call 101. Below are mine safety '
          'cards; a deminer has not checked them yet.',
    'sensitive' =>
      'The library has a card for this. The AI does not retell it in its own '
          'words: the card itself is below. A specialist has not checked it '
          'yet. If a life is in danger, call 103 or 112.',
    'crisis' =>
      'I am sorry things are so hard right now. You are not alone. Call '
          'Lifeline Ukraine on 7333 (24/7, free). If there is immediate '
          'danger, call 103 or 112.',
    _ => r.message,
  };
}

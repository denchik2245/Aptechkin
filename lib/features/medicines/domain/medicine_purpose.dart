/// «Для чего» marks in the order of «Выбор / Для чего» (894:17683).
/// The enum name is persisted.
enum MedicinePurpose {
  fever('Температура', chipIcon: 'symptom/fever'),
  headache('Головная боль', chipIcon: 'symptom/headache'),
  runnyNose('Насморк', chipIcon: 'symptom/runny_nose'),
  cold('Простуда', chipIcon: 'symptom/runny_nose'),
  musclesAndJoints('Мышцы и суставы', chipIcon: 'symptom/wounds'),
  cough('Кашель', chipIcon: 'symptom/cough'),
  throat('Боль в горле', chipIcon: 'symptom/throat'),
  stomach('Живот', chipIcon: 'symptom/stomach'),
  allergy('Аллергия', chipIcon: 'symptom/allergy'),
  ear('Боль в ухе', chipIcon: 'symptom/ear'),
  wounds('Ушибы и раны', chipIcon: 'symptom/wounds'),
  pressure('Давление', chipIcon: 'symptom/pressure'),
  vitamins('Витамины', chipIcon: 'symptom/vitamins'),

  /// Older packages may carry it; the picker has no «Другое» — an own
  /// mark goes to «Свой вариант».
  other('Другое', ownIcon: 'purpose/other');

  /// Marks of the «Для чего» sheet: everything but [other].
  static const picker = [
    fever,
    headache,
    runnyNose,
    cold,
    musclesAndJoints,
    cough,
    throat,
    stomach,
    allergy,
    ear,
    wounds,
    pressure,
    vitamins,
  ];

  const MedicinePurpose(this.label, {this.chipIcon, this.ownIcon});

  /// 22 pt «icons / Purpose» icon of the «Что есть от…» rows in «Поиск»
  /// (1591:25319).
  String get listIcon => switch (this) {
    fever => 'purpose/fever',
    headache => 'purpose/headache',
    runnyNose => 'purpose/runny_nose',
    cold => 'purpose/runny_nose',
    musclesAndJoints => 'purpose/wounds',
    cough => 'purpose/cough',
    throat => 'purpose/throat',
    stomach => 'purpose/stomach',
    allergy => 'purpose/allergy',
    ear => 'purpose/ear',
    wounds => 'purpose/wounds',
    pressure => 'purpose/pressure',
    vitamins => 'purpose/vitamins',
    other => 'purpose/other',
  };
  final String label;

  /// 16 pt icon of the picker chip (in `assets/icons/figma/symptom/`).
  final String? chipIcon;

  /// An «icons / Purpose» icon for [other], which has no chip icon.
  final String? ownIcon;

  /// Icon of the «для чего» tag on the package card and of the «Для чего»
  /// fact: the chip icon, a «icons / Purpose» one or «?».
  String get tagIcon => chipIcon ?? ownIcon ?? 'purpose-unknown-24';

  static MedicinePurpose? parse(String? value) =>
      MedicinePurpose.values.where((item) => item.name == value).firstOrNull;
}

/// Icon of a «Свой вариант» mark.
const customPurposeIcon = 'purpose-unknown-24';

/// «Температура, Головная боль, Ушибы»; `null` when nothing is marked.
String? purposesLabel(List<MedicinePurpose> purposes, String? custom) {
  final labels = [
    for (final purpose in purposes) purpose.label,
    if (custom != null && custom.trim().isNotEmpty) custom.trim(),
  ];
  return labels.isEmpty ? null : labels.join(', ');
}

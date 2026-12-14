import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:xml/xml.dart';
import 'package:xml/xml_events.dart';

import '../model/food.dart';

Future<List<Food>> loadFoodCatalog() async {
  final file = await rootBundle.load('assets/data/fndds_nutrients.xlsx');
  final weights = await rootBundle.loadString(
    'assets/data/drink_grams_per_30ml.json',
  );
  return compute(_readCatalog, (Uint8List.sublistView(file), weights));
}

// The workbook gives every nutrient per 100 g, including drinks.
const _columns = {
  'E': Nutrient.energy,
  'F': Nutrient.protein,
  'G': Nutrient.carbs,
  'H': Nutrient.sugar,
  'I': Nutrient.fiber,
  'J': Nutrient.fat,
  'AT': Nutrient.sodium,
};

List<Food> _readCatalog((Uint8List, String) input) {
  final weights = jsonDecode(input.$2) as Map<String, dynamic>;
  final book = ZipDecoder().decodeBytes(input.$1);
  String read(String file) => utf8.decode(book.findFile(file)!.content);
  final strings = XmlDocument.parse(
    read('xl/sharedStrings.xml'),
  ).findAllElements('si').map((item) => item.innerText).toList();
  final foods = <Food>[];
  final sheet = read('xl/worksheets/sheet1.xml');
  final rowNumber = RegExp(r'\d');
  final cells = <String, String>{};
  String? column;
  var shared = false;
  var inValue = false;
  var headerFound = false;

  // Read one row at a time to keep memory use low on phones.
  for (final event in parseEvents(sheet)) {
    if (event is XmlStartElementEvent) {
      if (event.name == 'row') cells.clear();
      if (event.name == 'c') {
        final ref = event.attributes.firstWhere((a) => a.name == 'r').value;
        final key = ref.substring(0, ref.indexOf(rowNumber));
        column = key == 'A' || key == 'B' || _columns.containsKey(key)
            ? key
            : null;
        shared =
            column != null &&
            event.attributes.any((a) => a.name == 't' && a.value == 's');
      }
      inValue = event.name == 'v' && !event.isSelfClosing;
    } else if (event is XmlTextEvent && inValue && column != null) {
      cells[column] = shared ? strings[int.parse(event.value)] : event.value;
    } else if (event is XmlEndElementEvent) {
      inValue = false;
      if (event.name != 'row') continue;
      if (!headerFound) {
        headerFound =
            cells['A'] == 'Food code' &&
            cells['B'] == 'Main food description' &&
            cells['E'] == 'Energy (kcal)' &&
            cells['AT'] == 'Sodium (mg)';
        continue;
      }

      final code = cells['A'];
      final name = cells['B'];
      if (code == null || name == null) continue;
      // USDA FNDDS portion weights, using 30 ml for one fluid ounce.
      final grams = weights[code] as num?;
      final scale = grams == null ? 1.0 : grams / 30;
      final values = <Nutrient, double>{};
      for (final entry in _columns.entries) {
        final number = double.tryParse(cells[entry.key] ?? '');
        if (number != null) values[entry.value] = number * scale;
      }
      foods.add(
        Food(
          'fndds_$code',
          name.trim(),
          grams == null ? 'g' : 'ml',
          values,
          drink: weights.containsKey(code),
          source: grams == null
              ? 'USDA FNDDS 2021–2023 · $code'
              : 'USDA FNDDS 2021–2023 · $code\nEstimated from the drink’s portion weight.',
        ),
      );
    }
  }
  if (foods.isEmpty) throw const FormatException('Missing FNDDS food data');
  return foods;
}

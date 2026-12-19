import 'package:flutter/material.dart';

import '../../model/food.dart';
import '../../model/meal.dart';
import 'nutrition_card.dart';

const slots = ['Breakfast', 'Lunch', 'Dinner', 'Snack', 'Drink'];
String newId() => DateTime.now().microsecondsSinceEpoch.toString();

class MealEditor extends StatefulWidget {
  const MealEditor({
    super.key,
    required this.foods,
    required this.day,
    this.existing,
    this.template,
    this.initial,
    this.initialSlot,
  });
  final List<Food> foods;
  final String day;
  final Meal? existing;
  final Meal? template;
  final Food? initial;
  final String? initialSlot;

  @override
  State<MealEditor> createState() => _MealEditorState();
}

class _MealEditorState extends State<MealEditor> {
  late Food _food;
  String? _slot;
  late TextEditingController _amount;

  @override
  void initState() {
    super.initState();
    _food = widget.initial ?? widget.foods.first;
    final source = widget.existing ?? widget.template;
    _slot = source?.slot ?? widget.initialSlot;
    _amount = TextEditingController(text: '${source?.amount ?? 100}');
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final source = widget.existing ?? widget.template;
    final slot = _slot;
    final amount = double.tryParse(_amount.text);
    final valid =
        amount != null && amount.isFinite && amount > 0 && amount <= 10000;
    return AlertDialog(
      title: Text(source == null ? 'Plan food or drink' : 'Edit planned item'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButton<Food>(
              isExpanded: true,
              value: _food,
              items: widget.foods
                  .map(
                    (item) => DropdownMenuItem(
                      value: item,
                      child: Text(item.name, overflow: TextOverflow.ellipsis),
                    ),
                  )
                  .toList(),
              onChanged: (value) => setState(() => _food = value!),
            ),
            DropdownButton<String>(
              isExpanded: true,
              value: slot,
              hint: const Text('Choose a meal category'),
              items: slots
                  .map(
                    (slot) => DropdownMenuItem(value: slot, child: Text(slot)),
                  )
                  .toList(),
              onChanged: (value) => setState(() => _slot = value),
            ),
            TextField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Portion (${_food.unit})',
                errorText: valid
                    ? null
                    : 'Enter a portion between 0 and 10,000',
              ),
            ),
            if (valid)
              NutritionCard(
                values: _food.values,
                caption: 'Selected portion',
                scale: amount / 100,
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: valid && slot != null
              ? () => Navigator.pop(
                  context,
                  Meal(
                    widget.existing?.id ?? widget.template?.id ?? newId(),
                    _food,
                    source?.day ?? widget.day,
                    slot,
                    amount,
                    widget.existing?.eaten ?? false,
                  ),
                )
              : null,
          child: const Text('Save'),
        ),
      ],
    );
  }
}

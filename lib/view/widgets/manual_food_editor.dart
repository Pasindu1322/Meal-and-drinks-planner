import 'package:flutter/material.dart';

import '../../model/food.dart';
import 'meal_editor.dart';

class ManualFoodEditor extends StatefulWidget {
  const ManualFoodEditor({
    super.key,
    required this.initialName,
    this.initialUnit = 'g',
    this.initialFood,
  });

  final String initialName;
  final String initialUnit;
  final Food? initialFood;

  @override
  State<ManualFoodEditor> createState() => _ManualFoodEditorState();
}

class _ManualFoodEditorState extends State<ManualFoodEditor> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final Map<Nutrient, TextEditingController> _amounts;
  late String _unit;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialFood;
    _name = TextEditingController(text: initial?.name ?? widget.initialName);
    _unit = initial?.unit ?? widget.initialUnit;
    _amounts = {
      for (final nutrient in Nutrient.values)
        nutrient: TextEditingController(
          text: initial?.values[nutrient]?.toString() ?? '',
        ),
    };
  }

  @override
  void dispose() {
    _name.dispose();
    for (final controller in _amounts.values) {
      controller.dispose();
    }
    super.dispose();
  }

  double? _number(String value) =>
      double.tryParse(value.trim().replaceAll(',', '.'));

  void _submit(bool plan) {
    if (!_form.currentState!.validate()) return;
    final values = {
      for (final entry in _amounts.entries)
        if (_number(entry.value.text) case final double amount)
          entry.key: amount,
    };
    final initial = widget.initialFood;
    final food = Food(
      initial?.id ?? 'manual:${newId()}',
      _name.text.trim(),
      _unit,
      values,
      source: initial?.source ?? 'Entered manually',
    );
    Navigator.pop(context, (food, plan));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.initialFood == null ? 'Add food manually' : 'Edit saved food',
    ),
    scrollable: true,
    content: Form(
      key: _form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            controller: _name,
            maxLength: 120,
            decoration: const InputDecoration(labelText: 'Food or drink name'),
            validator: (text) =>
                text == null || text.trim().isEmpty ? 'Enter a name' : null,
          ),
          DropdownButtonFormField<String>(
            initialValue: _unit,
            decoration: const InputDecoration(labelText: 'Type'),
            items: const [
              DropdownMenuItem(value: 'g', child: Text('Food (g)')),
              DropdownMenuItem(value: 'ml', child: Text('Drink (ml)')),
            ],
            onChanged: (unit) => setState(() => _unit = unit!),
          ),
          const SizedBox(height: 16),
          Text('Nutrition per 100 $_unit (optional)'),
          const SizedBox(height: 10),
          for (final entry in _amounts.entries)
            Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: TextFormField(
                controller: entry.value,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: '${entry.key.label} (${entry.key.unit})',
                ),
                validator: (text) {
                  if (text == null || text.trim().isEmpty) return null;
                  final amount = _number(text);
                  if (amount == null || !amount.isFinite || amount < 0) {
                    return 'Enter a non-negative number';
                  }
                  return null;
                },
              ),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      TextButton(onPressed: () => _submit(false), child: const Text('Save')),
      FilledButton(
        onPressed: () => _submit(true),
        child: const Text('Save & add to plan'),
      ),
    ],
  );
}

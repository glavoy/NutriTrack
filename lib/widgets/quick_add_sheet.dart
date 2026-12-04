import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/models.dart';
import '../providers/providers.dart';
import '../utils/number_parser.dart';

class QuickAddSheet extends ConsumerStatefulWidget {
  const QuickAddSheet({super.key});

  @override
  ConsumerState<QuickAddSheet> createState() => _QuickAddSheetState();
}

class _QuickAddSheetState extends ConsumerState<QuickAddSheet>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The sheet height deliberately ignores the keyboard: the keyboard slides
    // over the bottom of the list instead of resizing the sheet, so the
    // header, tabs, search box and food cards never move when it opens/closes.
    final screenHeight = MediaQuery.sizeOf(context).height;
    final topPadding = MediaQuery.paddingOf(context).top;
    final sheetHeight = screenHeight - topPadding - 8;

    return Container(
      height: sheetHeight,
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: SafeArea(
        top: false,
        // Bottom inset is handled per-list so the keyboard doesn't
        // re-layout the whole sheet.
        bottom: false,
        child: Column(
          children: [
            // Handle bar
            Container(
              margin: const EdgeInsets.only(top: 8),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey[300],
                borderRadius: BorderRadius.circular(2),
              ),
            ),

            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Add Food',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 20,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            ),

            // Meal selector
            const _MealSelector(),
            const SizedBox(height: 4),

            // Tabs
            SizedBox(
              height: 42,
              child: TabBar(
                controller: _tabController,
                tabs: const [
                  Tab(text: 'Quick Add'),
                  Tab(text: 'Custom'),
                ],
              ),
            ),

            // Tab content
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: const [
                  _QuickAddTab(),
                  _CustomEntryTab(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Space hidden at the bottom of the sheet by the keyboard, or by the system
/// navigation bar when the keyboard is closed.
double _bottomInset(BuildContext context) {
  final keyboard = MediaQuery.viewInsetsOf(context).bottom;
  final systemBar = MediaQuery.viewPaddingOf(context).bottom;
  return keyboard > systemBar ? keyboard : systemBar;
}

class _MealSelector extends ConsumerWidget {
  const _MealSelector();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedMeal = ref.watch(selectedMealProvider);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: SegmentedButton<Meal>(
        showSelectedIcon: false,
        style: ButtonStyle(
          visualDensity: VisualDensity.compact,
          padding: WidgetStateProperty.all(
            const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          ),
          textStyle: WidgetStateProperty.all(
            const TextStyle(fontSize: 13),
          ),
        ),
        segments: Meal.values.map((meal) {
          return ButtonSegment(
            value: meal,
            label: Text(
              meal.displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          );
        }).toList(),
        selected: {selectedMeal},
        onSelectionChanged: (selection) {
          ref.read(selectedMealProvider.notifier).state = selection.first;
        },
      ),
    );
  }
}

class _QuickAddTab extends ConsumerStatefulWidget {
  const _QuickAddTab();

  @override
  ConsumerState<_QuickAddTab> createState() => _QuickAddTabState();
}

class _QuickAddTabState extends ConsumerState<_QuickAddTab> {
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _searchController.text = ref.read(foodSearchQueryProvider);
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final foodsAsync = ref.watch(filteredFoodsProvider);
    final searchQuery = ref.watch(foodSearchQueryProvider);
    final bottomInset = _bottomInset(context);

    if (_searchController.text != searchQuery) {
      _searchController.value = TextEditingValue(
        text: searchQuery,
        selection: TextSelection.collapsed(offset: searchQuery.length),
      );
    }

    return Column(
      children: [
        // Search bar
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
          child: TextField(
            autofocus: true,
            controller: _searchController,
            focusNode: _searchFocusNode,
            decoration: InputDecoration(
              hintText: 'Search foods...',
              prefixIcon: const Icon(Icons.search),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 12,
              ),
              suffixIcon: searchQuery.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear),
                      onPressed: () {
                        ref.read(foodSearchQueryProvider.notifier).state = '';
                        _searchFocusNode.requestFocus();
                      },
                    )
                  : null,
            ),
            onChanged: (value) {
              ref.read(foodSearchQueryProvider.notifier).state = value;
            },
          ),
        ),

        // Foods list
        Expanded(
          child: foodsAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text('Error: $e')),
            data: (foods) {
              if (foods.isEmpty) {
                return const Center(
                  child: Text('No foods found'),
                );
              }

              return ListView.builder(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                // Leave room for the keyboard (or system nav bar) so the
                // last items can still be scrolled into view, without
                // resizing anything that is visible.
                padding: EdgeInsets.only(top: 2, bottom: bottomInset + 16),
                itemCount: foods.length,
                itemBuilder: (context, index) {
                  final food = foods[index];
                  return _FoodTile(
                    key: ValueKey(food.id ?? food.name),
                    food: food,
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class _FoodTile extends ConsumerStatefulWidget {
  final Food food;

  const _FoodTile({
    super.key,
    required this.food,
  });

  @override
  ConsumerState<_FoodTile> createState() => _FoodTileState();
}

class _FoodTileState extends ConsumerState<_FoodTile> {
  late double _quantity;
  late final TextEditingController _quantityController;
  bool _expanded = false;

  @override
  void initState() {
    super.initState();
    _quantity = widget.food.defaultQty;
    _quantityController = TextEditingController(text: _formatQty(_quantity));
  }

  @override
  void didUpdateWidget(covariant _FoodTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.food.id != widget.food.id) {
      _quantity = widget.food.defaultQty;
      _quantityController.text = _formatQty(_quantity);
    }
  }

  @override
  void dispose() {
    _quantityController.dispose();
    super.dispose();
  }

  String _formatQty(double quantity) {
    if (quantity % 1 == 0) return quantity.toInt().toString();
    return double.parse(quantity.toStringAsFixed(3)).toString();
  }

  void _setQuantity(double quantity) {
    _quantity = double.parse(quantity.toStringAsFixed(3));
    _quantityController.text = _formatQty(_quantity);
  }

  void _addEntry() async {
    final selectedDate = ref.read(selectedDateProvider);
    final selectedMeal = ref.read(selectedMealProvider);
    final nutrients = widget.food.scaledNutrients(_quantity);

    final entry = Entry(
      date: selectedDate,
      meal: selectedMeal,
      foodName: widget.food.name,
      quantity: _quantity,
      unit: widget.food.unit,
      foodId: widget.food.id,
      calories: nutrients['calories']!,
      fat: nutrients['fat']!,
      saturatedFat: nutrients['saturatedFat']!,
      carbs: nutrients['carbs']!,
      fiber: nutrients['fiber']!,
      sugar: nutrients['sugar']!,
      protein: nutrients['protein']!,
      sodium: nutrients['sodium']!,
      potassium: nutrients['potassium']!,
      calcium: nutrients['calcium']!,
      iron: nutrients['iron']!,
      magnesium: nutrients['magnesium']!,
      cholesterol: nutrients['cholesterol']!,
    );

    await ref.read(entryNotifierProvider.notifier).addEntry(entry);

    if (mounted) {
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Added ${widget.food.name}'),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final nutrients = widget.food.scaledNutrients(_quantity);
    const padding = 10.0;
    const verticalGap = 8.0;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => setState(() => _expanded = !_expanded),
        child: Padding(
          padding: const EdgeInsets.all(padding),
          child: Column(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: Text(
                      widget.food.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w500,
                        fontSize: 15,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: Text(
                      '${widget.food.calories.toStringAsFixed(2)} kcal per ${widget.food.unit}\n'
                      'default ${_formatQty(widget.food.defaultQty)} ${widget.food.unit}',
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        color: Colors.grey[600],
                        fontSize: 11,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: verticalGap),
              Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.remove_circle_outline),
                    iconSize: 22,
                    visualDensity: VisualDensity.compact,
                    onPressed: _quantity > widget.food.incrementBy
                        ? () => setState(() {
                              _setQuantity(
                                _quantity - widget.food.incrementBy,
                              );
                            })
                        : null,
                  ),
                  SizedBox(
                    width: 58,
                    height: 38,
                    child: TextField(
                      textAlign: TextAlign.center,
                      textAlignVertical: TextAlignVertical.center,
                      keyboardType: TextInputType.text,
                      style: const TextStyle(fontSize: 18),
                      decoration: const InputDecoration(
                        isDense: true,
                        constraints: BoxConstraints.tightFor(height: 38),
                        contentPadding: EdgeInsets.symmetric(horizontal: 8),
                        border: OutlineInputBorder(),
                      ),
                      controller: _quantityController,
                      onTap: () => setState(() => _expanded = true),
                      onChanged: (value) {
                        final parsed = parseFlexibleDouble(value);
                        if (parsed != null && parsed > 0) {
                          setState(() => _quantity = parsed);
                        }
                      },
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.add_circle_outline),
                    iconSize: 22,
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(() {
                      _setQuantity(_quantity + widget.food.incrementBy);
                    }),
                  ),
                  const Spacer(),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(56, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: _addEntry,
                    child: const Text('Add'),
                  ),
                ],
              ),
              if (_expanded || _quantity != widget.food.defaultQty) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _NutrientChip(
                      label: 'Cal',
                      value: nutrients['calories']!.round().toString(),
                    ),
                    _NutrientChip(
                      label: 'Prot',
                      value: '${nutrients['protein']!.round()}g',
                    ),
                    _NutrientChip(
                      label: 'Carb',
                      value: '${nutrients['carbs']!.round()}g',
                    ),
                    _NutrientChip(
                      label: 'Fat',
                      value: '${nutrients['fat']!.round()}g',
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _NutrientChip extends StatelessWidget {
  final String label;
  final String value;

  const _NutrientChip({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.grey[200],
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        '$label: $value',
        style: const TextStyle(fontSize: 12),
      ),
    );
  }
}

class _CustomEntryTab extends ConsumerStatefulWidget {
  const _CustomEntryTab();

  @override
  ConsumerState<_CustomEntryTab> createState() => _CustomEntryTabState();
}

class _CustomEntryTabState extends ConsumerState<_CustomEntryTab> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _caloriesController = TextEditingController();
  final _proteinController = TextEditingController();
  final _carbsController = TextEditingController();
  final _fatController = TextEditingController();
  final _fiberController = TextEditingController();
  final _sugarController = TextEditingController();
  final _sodiumController = TextEditingController();

  bool _isSubmitting = false;

  @override
  void dispose() {
    _nameController.dispose();
    _caloriesController.dispose();
    _proteinController.dispose();
    _carbsController.dispose();
    _fatController.dispose();
    _fiberController.dispose();
    _sugarController.dispose();
    _sodiumController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSubmitting = true);

    try {
      final selectedDate = ref.read(selectedDateProvider);
      final selectedMeal = ref.read(selectedMealProvider);

      final entry = Entry(
        date: selectedDate,
        meal: selectedMeal,
        foodName: _nameController.text.trim(),
        quantity: 1,
        unit: 'serving',
        calories: parseFlexibleDouble(_caloriesController.text) ?? 0,
        protein: parseFlexibleDouble(_proteinController.text) ?? 0,
        carbs: parseFlexibleDouble(_carbsController.text) ?? 0,
        fat: parseFlexibleDouble(_fatController.text) ?? 0,
        fiber: parseFlexibleDouble(_fiberController.text) ?? 0,
        sugar: parseFlexibleDouble(_sugarController.text) ?? 0,
        sodium: parseFlexibleDouble(_sodiumController.text) ?? 0,
      );

      await ref.read(entryNotifierProvider.notifier).addEntry(entry);

      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Added ${entry.foodName}')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + _bottomInset(context)),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: 'Food name',
                hintText: 'e.g., Grilled chicken salad',
              ),
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return 'Please enter a name';
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _caloriesController,
              decoration: const InputDecoration(
                labelText: 'Calories',
                suffixText: 'kcal',
              ),
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _proteinController,
                    decoration: const InputDecoration(
                      labelText: 'Protein',
                      suffixText: 'g',
                    ),
                    keyboardType: TextInputType.number,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _carbsController,
                    decoration: const InputDecoration(
                      labelText: 'Carbs',
                      suffixText: 'g',
                    ),
                    keyboardType: TextInputType.number,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _fatController,
                    decoration: const InputDecoration(
                      labelText: 'Fat',
                      suffixText: 'g',
                    ),
                    keyboardType: TextInputType.number,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _fiberController,
                    decoration: const InputDecoration(
                      labelText: 'Fiber',
                      suffixText: 'g',
                    ),
                    keyboardType: TextInputType.number,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _sugarController,
                    decoration: const InputDecoration(
                      labelText: 'Sugar',
                      suffixText: 'g',
                    ),
                    keyboardType: TextInputType.number,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _sodiumController,
                    decoration: const InputDecoration(
                      labelText: 'Sodium',
                      suffixText: 'mg',
                    ),
                    keyboardType: TextInputType.number,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _isSubmitting ? null : _submit,
              child: _isSubmitting
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Add Entry'),
            ),
          ],
        ),
      ),
    );
  }
}

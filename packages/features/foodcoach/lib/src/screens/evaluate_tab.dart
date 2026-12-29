import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:domain/domain.dart';
import 'package:core/core.dart';
import '../providers/foodcoach_provider.dart';

class EvaluateTab extends ConsumerStatefulWidget with AppFeedback {
  const EvaluateTab({super.key});

  @override
  ConsumerState<EvaluateTab> createState() => _EvaluateTabState();
}

class _EvaluateTabState extends ConsumerState<EvaluateTab> {
  final _ingredientCtrl = TextEditingController();
  final _mealNameCtrl = TextEditingController();
  String? _photoPath;
  String? _loadedRecipeName;
  MealSlot _mealSlot = MealSlot.forHour(DateTime.now().hour);
  CookingMethod? _cookingMethod;
  double _servings = 1.0;
  String? _recipeContext;
  MealMacros? _recipeBaseMacros;
  bool _consumingPending = false;

  @override
  void dispose() {
    _ingredientCtrl.dispose();
    _mealNameCtrl.dispose();
    super.dispose();
  }

  void _consumePendingMeal(PendingMealEvaluation? pending) {
    if (pending == null || _consumingPending) return;
    _consumingPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _consumingPending = false;
      if (!mounted) return;
      final notifier = ref.read(foodCoachProvider.notifier);
      notifier.clearResult();
      notifier.clearIngredients();
      for (final ing in pending.ingredients) {
        if (ing.trim().isNotEmpty) {
          notifier.addIngredient(ing.trim());
        }
      }
      _mealNameCtrl.text = pending.recipeName;
      setState(() {
        _photoPath = null;
        _loadedRecipeName = pending.recipeName;
        _cookingMethod = pending.cookingMethod ??
            CookingMethod.inferFromText(pending.recipeName);
        _servings = pending.servings;
        _recipeContext = pending.recipeContext;
        _recipeBaseMacros = pending.baseMacros;
        _mealSlot = MealSlot.forHour(DateTime.now().hour);
      });
      ref.read(pendingMealEvaluationProvider.notifier).clear();
    });
  }

  Future<void> _pickRecipeFromCocina() async {
    final recipes = await ref.read(recipesFeedProvider)();
    if (!mounted) return;
    if (recipes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No tienes recetas guardadas en Cocina todavía.'),
        ),
      );
      return;
    }

    final chosen = await showModalBottomSheet<Recipe>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        maxChildSize: 0.85,
        builder: (_, ctrl) => Column(
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text(
                '📖 Elegir receta de tu Cocina',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
            Expanded(
              child: ListView.builder(
                controller: ctrl,
                itemCount: recipes.length,
                itemBuilder: (_, i) {
                  final r = recipes[i];
                  return ListTile(
                    leading: const Icon(Icons.restaurant_menu,
                        color: Color(0xFF00C896)),
                    title: Text(r.name),
                    subtitle: Text(
                      '${r.ingredients.length} ingredientes · ${r.durationMinutes} min'
                      '${r.caloriasAproximadas != null ? ' · ~${r.caloriasAproximadas} kcal' : ''}',
                      style: const TextStyle(fontSize: 12),
                    ),
                    onTap: () => Navigator.of(ctx).pop(r),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
    if (chosen == null || !mounted) return;

    final notifier = ref.read(foodCoachProvider.notifier);
    notifier.clearIngredients();
    for (final ing in chosen.ingredients) {
      if (ing.ingredientName.trim().isNotEmpty) {
        notifier.addIngredient(ing.ingredientName.trim());
      }
    }
    final baseServings = chosen.servings > 0 ? chosen.servings : 1;
    final perServing = chosen.ingredients
        .map((i) =>
            '${i.ingredientName} (${(i.quantity / baseServings).toStringAsFixed(1)} ${i.unit})')
        .join(', ');
    final stepsPreview = chosen.instructions.take(4).join(' ');
    MealMacros? baseMacros;
    if (chosen.nutrition != null || (chosen.caloriasAproximadas ?? 0) > 0) {
      final n = chosen.nutrition;
      baseMacros = MealMacros(
        caloriesKcal: chosen.caloriasAproximadas ??
            ((n != null)
                ? (n.proteinasG * 4 + n.carbohidratosG * 4 + n.grasasG * 9)
                    .round()
                : 0),
        proteinGrams: n?.proteinasG ?? 0,
        carbsGrams: n?.carbohidratosG ?? 0,
        fatGrams: n?.grasasG ?? 0,
        fiberGrams: n?.fibraG ?? 0,
      );
    }
    _mealNameCtrl.text = chosen.name;
    setState(() {
      _loadedRecipeName = chosen.name;
      _cookingMethod =
          CookingMethod.inferFromText('${chosen.name} $stepsPreview');
      _recipeContext =
          'Por 1 porción: $perServing.\nPreparación: $stepsPreview';
      _recipeBaseMacros = baseMacros;
      _servings = 1.0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final pending = ref.watch(pendingMealEvaluationProvider);
    _consumePendingMeal(pending);

    final state = ref.watch(foodCoachProvider);
    final canEvaluate = state.currentIngredients.isNotEmpty || _photoPath != null;

    // Mostrar resultado si hay evaluación (salvo que haya una nueva receta por cargar)
    if (state.currentEvaluation != null && pending == null) {
      return _ResultView(
        evaluation: state.currentEvaluation!,
        onReset: () {
          setState(() => _photoPath = null);
          ref.read(foodCoachProvider.notifier).clearResult();
        },
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: Theme.of(context).brightness == Brightness.dark
                    ? const [Color(0xFF152019), Color(0xFF1A2E22)]
                    : [
                        const Color(0xFF00C896).withValues(alpha: 0.12),
                        const Color(0xFF00C896).withValues(alpha: 0.05),
                      ],
              ),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFF00C896).withAlpha(40)),
            ),
            child: Row(
              children: [
                const Icon(Icons.tips_and_updates_outlined,
                    color: Color(0xFF00C896), size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Ingresa los ingredientes de tu comida y te diré si es saludable.',
                    style: TextStyle(
                        color: Theme.of(context)
                            .colorScheme
                            .onSurface
                            .withValues(alpha: 0.78),
                        fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Comidas fuera detectadas en WalletAI (1 toque para evaluar macros sin ensuciar Despensa)
          Consumer(
            builder: (ctx, cRef, _) {
              final outsideMeals = cRef.watch(pendingOutsideMealsProvider);
              if (outsideMeals.isEmpty) return const SizedBox.shrink();
              final first = outsideMeals.first;
              return Container(
                margin: const EdgeInsets.only(bottom: 16),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFF9800).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: const Color(0xFFFF9800).withValues(alpha: 0.4),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Text('🍽️', style: TextStyle(fontSize: 18)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            outsideMeals.length == 1
                                ? '¿Comiste esto hoy? (desde WalletAI)'
                                : '${outsideMeals.length} comidas fuera desde WalletAI',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFFFFB74D),
                            ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close, size: 16),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          onPressed: () => cRef
                              .read(pendingOutsideMealsProvider.notifier)
                              .dismiss(first.id),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${first.mealName}${first.price != null ? ' · S/ ${first.price!.toStringAsFixed(2)}' : ''}',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.tonalIcon(
                        onPressed: () async {
                          final notifier = cRef.read(foodCoachProvider.notifier);
                          notifier.clearResult();
                          notifier.clearIngredients();
                          notifier.addIngredient(first.mealName);
                          _mealNameCtrl.text = first.mealName;
                          setState(() {
                            _photoPath = null;
                            _loadedRecipeName = first.mealName;
                            _cookingMethod =
                                CookingMethod.inferFromText(first.mealName);
                            _servings = 1.0;
                            _recipeContext =
                                'Comida consumida fuera de casa registrada en WalletAI';
                            _recipeBaseMacros = null;
                            _mealSlot = MealSlot.forHour(DateTime.now().hour);
                          });
                          await cRef
                              .read(pendingOutsideMealsProvider.notifier)
                              .dismiss(first.id);
                        },
                        icon: const Icon(Icons.bolt, size: 16),
                        label: const Text('Cargar para evaluar calorías y macros'),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),

          // Nombre del plato + elegir receta de Cocina
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _mealNameCtrl,
                  style:
                      TextStyle(color: Theme.of(context).colorScheme.onSurface),
                  decoration: InputDecoration(
                    labelText: 'Nombre del plato (opcional)',
                    hintText: 'Ej. Pollo frito con lentejas',
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: _pickRecipeFromCocina,
                icon: const Icon(Icons.menu_book_outlined,
                    size: 16, color: Color(0xFF00C896)),
                label: const Text(
                  'Receta',
                  style: TextStyle(color: Color(0xFF00C896), fontSize: 12),
                ),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: Color(0xFF00C896)),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Horario de comida
          Text('Horario de comida',
              style: TextStyle(
                  color: Theme.of(context)
                      .colorScheme
                      .onSurface
                      .withValues(alpha: 0.6),
                  fontSize: 12,
                  fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: MealSlot.values.map((slot) {
              final selected = _mealSlot == slot;
              return ChoiceChip(
                label: Text('${slot.emoji} ${slot.label}',
                    style: const TextStyle(fontSize: 11.5)),
                selected: selected,
                visualDensity: VisualDensity.compact,
                onSelected: (_) => setState(() => _mealSlot = slot),
              );
            }).toList(),
          ),
          const SizedBox(height: 12),

          // Método de cocción + Porciones
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Método de cocción',
                  style: TextStyle(
                      color: Theme.of(context)
                          .colorScheme
                          .onSurface
                          .withValues(alpha: 0.6),
                      fontSize: 12,
                      fontWeight: FontWeight.w600)),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Porciones:',
                      style: TextStyle(
                          fontSize: 11.5,
                          color: Theme.of(context)
                              .colorScheme
                              .onSurface
                              .withValues(alpha: 0.6))),
                  const SizedBox(width: 4),
                  for (final s in const [0.5, 1.0, 1.5, 2.0])
                    Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => setState(() => _servings = s),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(
                            color: (_servings - s).abs() < 0.01
                                ? const Color(0xFF00C896)
                                : Theme.of(context)
                                    .colorScheme
                                    .onSurface
                                    .withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            s == s.roundToDouble() ? '${s.toInt()}x' : '${s}x',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: (_servings - s).abs() < 0.01
                                  ? Colors.black
                                  : Theme.of(context).colorScheme.onSurface,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: CookingMethod.values.map((m) {
              final selected = _cookingMethod == m;
              return ChoiceChip(
                label: Text('${m.emoji} ${m.label}',
                    style: const TextStyle(fontSize: 11)),
                selected: selected,
                visualDensity: VisualDensity.compact,
                onSelected: (sel) =>
                    setState(() => _cookingMethod = sel ? m : null),
              );
            }).toList(),
          ),
          const SizedBox(height: 16),

          // Foto opcional
          Text('Foto (opcional)',
              style: TextStyle(
                  color: Theme.of(context)
                      .colorScheme
                      .onSurface
                      .withValues(alpha: 0.6),
                  fontSize: 12,
                  fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          GestureDetector(
            onTap: _pickPhoto,
            child: Container(
              height: 120,
              decoration: BoxDecoration(
                color: Theme.of(context).cardColor,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                    color: Theme.of(context)
                        .colorScheme
                        .onSurface
                        .withValues(alpha: 0.12)),
              ),
              child: _photoPath != null
                  ? ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.file(File(_photoPath!),
                          fit: BoxFit.cover, width: double.infinity),
                    )
                  : Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.add_a_photo_outlined,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurface
                                  .withValues(alpha: 0.35),
                              size: 32),
                          const SizedBox(height: 6),
                          Text('Toca para añadir foto',
                              style: TextStyle(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurface
                                      .withValues(alpha: 0.4),
                                  fontSize: 12)),
                        ],
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 20),

          // Input de ingredientes
          Text('Ingredientes',
              style: TextStyle(
                  color: Theme.of(context)
                      .colorScheme
                      .onSurface
                      .withValues(alpha: 0.6),
                  fontSize: 12,
                  fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _ingredientCtrl,
                  style:
                      TextStyle(color: Theme.of(context).colorScheme.onSurface),
                  textInputAction: TextInputAction.done,
                  onSubmitted: _addIngredient,
                  decoration: InputDecoration(
                    hintText: 'ej: pollo, brócoli, arroz…',
                    hintStyle: TextStyle(
                        color: Theme.of(context)
                            .colorScheme
                            .onSurface
                            .withValues(alpha: 0.38)),
                    prefixIcon: const Icon(Icons.add_circle_outline,
                        color: Color(0xFF00C896), size: 20),
                    filled: true,
                    fillColor: Theme.of(context).cardColor,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none),
                    focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(
                            color: Color(0xFF00C896), width: 1.5)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.primary,
                  foregroundColor: Theme.of(context).colorScheme.onPrimary,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
                ),
                onPressed: () => _addIngredient(_ingredientCtrl.text),
                child: const Text('Añadir',
                    style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Chips de ingredientes
          if (state.currentIngredients.isNotEmpty) ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: state.currentIngredients.map((ing) {
                return Chip(
                  label: Text(ing,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurface,
                          fontSize: 12)),
                  backgroundColor:
                      Theme.of(context).colorScheme.surfaceContainerHighest,
                  deleteIcon: Icon(Icons.close,
                      size: 14,
                      color: Theme.of(context)
                          .colorScheme
                          .onSurface
                          .withValues(alpha: 0.45)),
                  onDeleted: () => ref
                      .read(foodCoachProvider.notifier)
                      .removeIngredient(ing),
                  padding: EdgeInsets.zero,
                );
              }).toList(),
            ),
            const SizedBox(height: 4),
            TextButton.icon(
              onPressed: () =>
                  ref.read(foodCoachProvider.notifier).clearIngredients(),
              icon: Icon(Icons.clear_all,
                  size: 16,
                  color: Theme.of(context)
                      .colorScheme
                      .onSurface
                      .withValues(alpha: 0.5)),
              label: Text('Limpiar todo',
                  style: TextStyle(
                      color: Theme.of(context)
                          .colorScheme
                          .onSurface
                          .withValues(alpha: 0.5),
                      fontSize: 12)),
            ),
          ] else
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text('Aún no hay ingredientes.',
                  style: TextStyle(
                      color: Theme.of(context)
                          .colorScheme
                          .onSurface
                          .withValues(alpha: 0.38),
                      fontSize: 13)),
            ),

          _PendingMealSyncBanner(
            recipeName: _loadedRecipeName,
            onDismiss: () => setState(() => _loadedRecipeName = null),
          ),

          // Sugerencias rápidas
          const SizedBox(height: 8),
          Text('Sugerencias rápidas',
              style: TextStyle(
                  color: Theme.of(context)
                      .colorScheme
                      .onSurface
                      .withValues(alpha: 0.6),
                  fontSize: 12,
                  fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: _quickSuggestions
                .map((s) => ActionChip(
                      label: Text(s,
                          style: TextStyle(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurface
                                  .withValues(alpha: 0.54),
                              fontSize: 11)),
                      backgroundColor: Theme.of(context).cardColor,
                      onPressed: () =>
                          ref.read(foodCoachProvider.notifier).addIngredient(s),
                      padding: EdgeInsets.zero,
                    ))
                .toList(),
          ),
          const _PantryAndRecentChips(),

          const SizedBox(height: 28),

          // Error si falló la evaluación
          if (state.error != null) ...[
            Container(
              padding: const EdgeInsets.all(12),
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: Colors.redAccent.withAlpha(25),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.redAccent.withAlpha(80)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.error_outline,
                      color: Colors.redAccent, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      state.error!,
                      style: const TextStyle(color: Colors.redAccent, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
          ],

          // Botón evaluar
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: !canEvaluate
                    ? Theme.of(context)
                        .colorScheme
                        .onSurface
                        .withValues(alpha: 0.12)
                    : const Color(0xFF00C896),
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: !canEvaluate || state.isEvaluating
                  ? null
                  : () async {
                      final selectedPhoto = _photoPath;
                      await ref.read(foodCoachProvider.notifier).evaluate(
                            photoPath: selectedPhoto,
                            mealName: _mealNameCtrl.text.trim(),
                            mealSlot: _mealSlot,
                            cookingMethod: _cookingMethod,
                            servings: _servings,
                            recipeContext: _recipeContext,
                            recipeBaseMacros: _recipeBaseMacros,
                          );
                      if (mounted &&
                          ref.read(foodCoachProvider).currentEvaluation !=
                              null) {
                        _mealNameCtrl.clear();
                        setState(() {
                          _photoPath = null;
                          _loadedRecipeName = null;
                          _recipeContext = null;
                          _recipeBaseMacros = null;
                          _cookingMethod = null;
                          _servings = 1.0;
                        });
                      }
                    },
              icon: state.isEvaluating
                  ? const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(
                          color: Colors.white, strokeWidth: 2))
                  : const Icon(Icons.analytics_outlined, color: Colors.white),
              label: Text(
                state.isEvaluating ? 'Evaluando…' : 'Evaluar comida',
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static const _quickSuggestions = [
    'pollo',
    'arroz',
    'ensalada',
    'brócoli',
    'salmón',
    'papas fritas',
    'hamburguesa',
    'pizza',
    'tomate',
    'aguacate',
    'yogur',
    'avena',
    'huevo',
    'atún',
    'quinoa',
  ];

  void _addIngredient(String text) {
    if (text.trim().isEmpty) return;
    ref.read(foodCoachProvider.notifier).addIngredient(text);
    _ingredientCtrl.clear();
  }

  Future<void> _pickPhoto() async {
    final picked = await ImagePicker()
        .pickImage(source: ImageSource.camera, imageQuality: 80);
    if (picked != null) {
      final compressedFile = await ImageCompressionUtil.compressImage(
        originalFile: File(picked.path),
        subfolder: 'meals',
        deleteOriginal: true,
      );
      if (mounted) {
        setState(() => _photoPath = compressedFile.path);
      }
    }
  }
}

// ── Resultado de evaluación ───────────────────────────────────────────────────
class _ResultView extends StatelessWidget {
  final MealEvaluation evaluation;
  final VoidCallback onReset;

  const _ResultView({required this.evaluation, required this.onReset});

  Color get _classColor {
    switch (evaluation.classification) {
      case FoodClassification.healthy:
        return const Color(0xFF4CAF50);
      case FoodClassification.balanced:
        return const Color(0xFFFFB74D);
      case FoodClassification.junk:
        return const Color(0xFFFF5252);
    }
  }

  String get _classEmoji {
    switch (evaluation.classification) {
      case FoodClassification.healthy:
        return '💚';
      case FoodClassification.balanced:
        return '💛';
      case FoodClassification.junk:
        return '🔴';
    }
  }

  String get _classLabel {
    switch (evaluation.classification) {
      case FoodClassification.healthy:
        return 'Saludable';
      case FoodClassification.balanced:
        return 'Balanceado';
      case FoodClassification.junk:
        return 'No recomendable';
    }
  }

  @override
  Widget build(BuildContext context) {
    final score = (evaluation.healthScore * 100).round();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          // Foto si existe
          if (evaluation.photoPath != null &&
              File(evaluation.photoPath!).existsSync()) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Image.file(File(evaluation.photoPath!),
                  width: double.infinity, height: 160, fit: BoxFit.cover),
            ),
            const SizedBox(height: 16),
          ],

          // Clasificación central
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [_classColor.withAlpha(40), _classColor.withAlpha(15)],
              ),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: _classColor.withAlpha(80), width: 1.5),
            ),
            child: Column(
              children: [
                Text(_classEmoji, style: const TextStyle(fontSize: 56)),
                const SizedBox(height: 8),
                Text(_classLabel,
                    style: TextStyle(
                        color: _classColor,
                        fontSize: 22,
                        fontWeight: FontWeight.w800)),
                const SizedBox(height: 12),
                // Barra de salud
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: evaluation.healthScore,
                    backgroundColor: Theme.of(context)
                        .colorScheme
                        .onSurface
                        .withValues(alpha: 0.1),
                    valueColor: AlwaysStoppedAnimation<Color>(_classColor),
                    minHeight: 10,
                  ),
                ),
                const SizedBox(height: 6),
                Text('Puntuación de salud: $score / 100',
                    style: TextStyle(
                        color: Theme.of(context)
                            .colorScheme
                            .onSurface
                            .withValues(alpha: 0.54),
                        fontSize: 12)),
                if (evaluation.mealName != null ||
                    evaluation.cookingMethod != null) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    alignment: WrapAlignment.center,
                    children: [
                      if (evaluation.mealName != null)
                        Chip(
                          label: Text(evaluation.mealName!,
                              style: const TextStyle(fontSize: 11)),
                          visualDensity: VisualDensity.compact,
                        ),
                      Chip(
                        label: Text(
                            '${evaluation.mealSlot.emoji} ${evaluation.mealSlot.label}',
                            style: const TextStyle(fontSize: 11)),
                        visualDensity: VisualDensity.compact,
                      ),
                      if (evaluation.cookingMethod != null)
                        Chip(
                          label: Text(
                              '${evaluation.cookingMethod!.emoji} ${evaluation.cookingMethod!.label}',
                              style: const TextStyle(fontSize: 11)),
                          visualDensity: VisualDensity.compact,
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Macros estimados (kcal / P / C / G / Fibra)
          if (evaluation.macros != null) ...[
            _MacrosSummaryCard(macros: evaluation.macros!),
            const SizedBox(height: 14),
          ],

          // Feedback
          _InfoCard(
            icon: Icons.chat_bubble_outline,
            title: 'Análisis',
            content: evaluation.feedback,
          ),
          const SizedBox(height: 10),

          // Factores positivos
          if (evaluation.positiveFactors.isNotEmpty)
            _InfoCard(
              icon: Icons.thumb_up_outlined,
              title: 'Lo que suma ✓',
              color: const Color(0xFF4CAF50),
              content: evaluation.positiveFactors.join(', '),
            ),
          if (evaluation.positiveFactors.isNotEmpty) const SizedBox(height: 10),

          // Factores negativos
          if (evaluation.negativeFactors.isNotEmpty)
            _InfoCard(
              icon: Icons.thumb_down_outlined,
              title: 'Lo que resta',
              color: const Color(0xFFFF5252),
              content: evaluation.negativeFactors.join(', '),
            ),
          if (evaluation.negativeFactors.isNotEmpty) const SizedBox(height: 10),

          // Recomendación
          _InfoCard(
            icon: Icons.lightbulb_outline,
            title: 'Consejo',
            color: const Color(0xFF00C896),
            content: evaluation.recommendation,
          ),
          const SizedBox(height: 16),

          // Recetas sugeridas de Cocina según despensa
          _HealthyRecipeMatchesSection(
            detectedIngredients: evaluation.detectedIngredients,
            healthScore: evaluation.healthScore,
          ),
          const SizedBox(height: 24),

          // Botón nueva evaluación
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF00C896),
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: onReset,
              icon: const Icon(Icons.refresh, color: Colors.white),
              label: const Text('Evaluar otra comida',
                  style: TextStyle(
                      color: Colors.white, fontWeight: FontWeight.w700)),
            ),
          ),
        ],
      ),
    );
  }
}

class _MacrosSummaryCard extends StatelessWidget {
  final MealMacros macros;
  const _MacrosSummaryCard({required this.macros});

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: const Color(0xFF00C896).withValues(alpha: 0.3),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.local_fire_department_rounded,
                  color: Color(0xFFFF9800), size: 18),
              const SizedBox(width: 6),
              Text(
                'Estimación nutricional (~${macros.caloriesKcal} kcal)',
                style: TextStyle(
                  color: onSurface,
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _MacroPill('Proteína', '${macros.proteinGrams}g',
                  const Color(0xFF00C896)),
              _MacroPill('Carbos', '${macros.carbsGrams}g',
                  const Color(0xFFFF9800)),
              _MacroPill('Grasas', '${macros.fatGrams}g',
                  const Color(0xFFFFB74D)),
              _MacroPill('Fibra', '${macros.fiberGrams}g',
                  const Color(0xFF00F0FF)),
            ],
          ),
        ],
      ),
    );
  }
}

class _MacroPill extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  const _MacroPill(this.label, this.value, this.color);

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          value,
          style: TextStyle(
            color: color,
            fontSize: 15,
            fontWeight: FontWeight.w800,
          ),
        ),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            color:
                Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.55),
          ),
        ),
      ],
    );
  }
}

class _InfoCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String content;
  final Color? color;

  const _InfoCard({
    required this.icon,
    required this.title,
    required this.content,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveColor =
        color ?? Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border(left: BorderSide(color: effectiveColor, width: 3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: effectiveColor, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: TextStyle(
                        color: effectiveColor,
                        fontWeight: FontWeight.w700,
                        fontSize: 12)),
                const SizedBox(height: 4),
                Text(content,
                    style: TextStyle(
                        color: Theme.of(context)
                            .colorScheme
                            .onSurface
                            .withValues(alpha: 0.7),
                        fontSize: 13)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

final _foodCoachPantryFeedProvider =
    FutureProvider.autoDispose((ref) async {
  final loader = ref.watch(pantryIngredientsFeedProvider);
  return loader();
});

final _foodCoachRecipesFeedProvider =
    FutureProvider.autoDispose((ref) async {
  final loader = ref.watch(recipesFeedProvider);
  return loader();
});

class _PendingMealSyncBanner extends StatelessWidget {
  final String? recipeName;
  final VoidCallback onDismiss;

  const _PendingMealSyncBanner({
    required this.recipeName,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    if (recipeName == null) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF00C896).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border:
            Border.all(color: const Color(0xFF00C896).withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          const Icon(Icons.restaurant_menu,
              size: 18, color: Color(0xFF00C896)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Receta cargada desde Cocina: $recipeName',
              style: const TextStyle(
                color: Color(0xFF00C896),
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
            icon: const Icon(Icons.close, size: 16, color: Color(0xFF00C896)),
            onPressed: onDismiss,
          ),
        ],
      ),
    );
  }
}

class _PantryAndRecentChips extends ConsumerWidget {
  const _PantryAndRecentChips();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pantryAsync = ref.watch(_foodCoachPantryFeedProvider);
    final recentAsync = ref.watch(recentCookedNamesProvider);
    final recipesAsync = ref.watch(_foodCoachRecipesFeedProvider);

    final pantryItems = pantryAsync.value
            ?.where((i) => i.quantity > 0)
            .take(8)
            .toList() ??
        const [];
    final recentNames = recentAsync.value?.take(4).toList() ?? const [];

    if (pantryItems.isEmpty && recentNames.isEmpty) {
      return const SizedBox.shrink();
    }

    final onSurface = Theme.of(context).colorScheme.onSurface;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (pantryItems.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            'De tu despensa',
            style: TextStyle(
              color: onSurface.withValues(alpha: 0.6),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: pantryItems
                .map((item) => ActionChip(
                      label: Text(
                        item.name,
                        style: TextStyle(
                          color: onSurface.withValues(alpha: 0.72),
                          fontSize: 11,
                        ),
                      ),
                      backgroundColor:
                          const Color(0xFF00C896).withValues(alpha: 0.1),
                      side: BorderSide(
                        color: const Color(0xFF00C896).withValues(alpha: 0.25),
                      ),
                      onPressed: () => ref
                          .read(foodCoachProvider.notifier)
                          .addIngredient(item.name),
                      padding: EdgeInsets.zero,
                    ))
                .toList(),
          ),
        ],
        if (recentNames.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            'Cocinaste recientemente',
            style: TextStyle(
              color: onSurface.withValues(alpha: 0.6),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: recentNames.map((recipeName) {
              return ActionChip(
                avatar: const Icon(Icons.history,
                    size: 14, color: Color(0xFFFF9800)),
                label: Text(
                  recipeName,
                  style: TextStyle(
                    color: onSurface.withValues(alpha: 0.78),
                    fontSize: 11,
                  ),
                ),
                backgroundColor:
                    const Color(0xFFFF9800).withValues(alpha: 0.1),
                side: BorderSide(
                  color: const Color(0xFFFF9800).withValues(alpha: 0.28),
                ),
                onPressed: () {
                  final notifier = ref.read(foodCoachProvider.notifier);
                  final recipes = recipesAsync.value ?? const [];
                  final match = recipes
                      .where((r) =>
                          r.name.toLowerCase() == recipeName.toLowerCase())
                      .firstOrNull;
                  if (match != null && match.ingredients.isNotEmpty) {
                    for (final ing in match.ingredients) {
                      notifier.addIngredient(ing.ingredientName);
                    }
                  } else {
                    notifier.addIngredient(recipeName);
                  }
                },
                padding: EdgeInsets.zero,
              );
            }).toList(),
          ),
        ],
      ],
    );
  }
}

class _HealthyRecipeMatchesSection extends ConsumerWidget {
  final List<String> detectedIngredients;
  final double healthScore;

  const _HealthyRecipeMatchesSection({
    required this.detectedIngredients,
    required this.healthScore,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recipesAsync = ref.watch(_foodCoachRecipesFeedProvider);
    final pantryAsync = ref.watch(_foodCoachPantryFeedProvider);

    final recipes = recipesAsync.value ?? const [];
    if (recipes.isEmpty) return const SizedBox.shrink();

    final pantryNames = (pantryAsync.value ?? const [])
        .where((i) => i.quantity > 0)
        .map((i) => i.name.toLowerCase())
        .toSet();
    final detectedLower =
        detectedIngredients.map((e) => e.toLowerCase()).toSet();

    final scored = recipes.map((r) {
      var pantryHits = 0;
      var mealHits = 0;
      for (final ing in r.ingredients) {
        final name = ing.ingredientName.toLowerCase();
        if (pantryNames.any((p) => p.contains(name) || name.contains(p))) {
          pantryHits++;
        }
        if (detectedLower.any((d) => d.contains(name) || name.contains(d))) {
          mealHits++;
        }
      }
      final score = (pantryHits * 2) + mealHits;
      return (recipe: r, pantryHits: pantryHits, score: score);
    }).where((entry) => entry.recipe.ingredients.isNotEmpty).toList()
      ..sort((a, b) => b.score.compareTo(a.score));

    final top = scored.take(3).toList();
    if (top.isEmpty) return const SizedBox.shrink();

    final onSurface = Theme.of(context).colorScheme.onSurface;
    final heading = healthScore < 0.65
        ? 'Alternativas caseras en tu Cocina'
        : 'Recetas de tu Cocina que combinan';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: const Color(0xFF00C896).withValues(alpha: 0.22),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.menu_book_outlined,
                  size: 16, color: Color(0xFF00C896)),
              const SizedBox(width: 6),
              Text(
                heading,
                style: const TextStyle(
                  color: Color(0xFF00C896),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ...top.map((entry) {
            final r = entry.recipe;
            return InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () {
                ref.read(pendingMealEvaluationProvider.notifier).queue(
                      recipeName: r.name,
                      ingredients:
                          r.ingredients.map((i) => i.ingredientName).toList(),
                    );
                ref.read(foodCoachProvider.notifier).clearResult();
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            r.name,
                            style: TextStyle(
                              color: onSurface,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            '${r.durationMinutes} min · ${entry.pantryHits}/${r.ingredients.length} en despensa',
                            style: TextStyle(
                              color: onSurface.withValues(alpha: 0.55),
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right,
                        size: 18, color: Color(0xFF00C896)),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}

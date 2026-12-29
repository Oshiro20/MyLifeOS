import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:domain/domain.dart';
import 'package:data/data.dart';
import 'package:uuid/uuid.dart';
import 'package:core/core.dart';
import '../providers/cocina_providers.dart';
import '../providers/prepared_meals_provider.dart';
import '../providers/user_food_preferences_provider.dart';
import 'recipes_tab.dart';
import 'widgets/poultry_breakdown_sheet.dart';
import 'widgets/recipe_cook_helper.dart';
import 'widgets/recipe_detail_sheet.dart';

class InventoryTab extends ConsumerStatefulWidget {
  const InventoryTab({super.key});

  @override
  ConsumerState<InventoryTab> createState() => _InventoryTabState();
}

class _InventoryTabState extends ConsumerState<InventoryTab> with AppFeedback {
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';

  bool _isAuditingPantry = false;

  Future<void> _runAiPantryAudit(BuildContext context) async {
    if (_isAuditingPantry) return;
    setState(() => _isAuditingPantry = true);
    try {
      final result =
          await ref.read(inventoryProvider.notifier).auditPantryWithAi();
      if (!context.mounted) return;
      if (result == null) {
        showError(
          context,
          'No se pudo conectar con la IA para auditar Despensa. Intenta de nuevo.',
        );
        return;
      }
      if (result.toRemove.isEmpty && result.toFix.isEmpty) {
        showSuccess(context, '✨ Tu Despensa está impecable según la IA.');
        return;
      }

      final apply = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('✨ Auditoría IA de Despensa'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (result.toRemove.isNotEmpty) ...[
                  const Text(
                    '🗑️ Quitar de Despensa:',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  const SizedBox(height: 4),
                  ...result.toRemove.map(
                    (e) => Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        '• ${e.item.name} — ${e.reason}',
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                if (result.toFix.isNotEmpty) ...[
                  const Text(
                    '🔧 Corregir / separar multipacks:',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  const SizedBox(height: 4),
                  ...result.toFix.map(
                    (f) => Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        '• ${f.item.name} → ${f.newName} (${f.newQuantity} ${f.newUnit} · ${f.newCategory})',
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Aplicar cambios'),
            ),
          ],
        ),
      );

      if (apply == true && context.mounted) {
        await ref.read(inventoryProvider.notifier).applyPantryAudit(
              idsToRemove: result.toRemove.map((e) => e.item.id).toList(),
              fixes: result.toFix
                  .map((f) => (
                        item: f.item,
                        newName: f.newName,
                        newQuantity: f.newQuantity,
                        newUnit: f.newUnit,
                        newCategory: f.newCategory,
                      ))
                  .toList(),
            );
        if (context.mounted) {
          showSuccess(
            context,
            '✨ Aplicado: ${result.toRemove.length} quitado(s), ${result.toFix.length} corregido(s).',
          );
        }
      }
    } finally {
      if (mounted) setState(() => _isAuditingPantry = false);
    }
  }

  Future<void> _showRescueIdeasDialog(
    BuildContext context,
    List<InventoryIngredient> focusItems,
    List<InventoryIngredient> allItems, {
    String title = 'Recetas con tu Despensa',
    String? focusNote,
  }) async {
    final goToSuggestions = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useRootNavigator: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _PantryRecipesSheet(
        title: title,
        focusItems: focusItems,
        allPantry: allItems,
        focusNote: focusNote,
      ),
    );

    if (goToSuggestions == true && mounted) {
      ref.read(cocinaTabProvider.notifier).setTab(2);
    }
  }

  Future<void> _pickIngredientsAndSuggest(
    BuildContext context,
    List<InventoryIngredient> rawPantry,
  ) async {
    if (rawPantry.isEmpty) return;
    final selectedIds = <String>{};
    final chosen = await showModalBottomSheet<List<InventoryIngredient>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final theme = Theme.of(ctx);
          final onSurface = theme.colorScheme.onSurface;
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.72,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: onSurface.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      '🍳 ¿Con qué ingredientes quieres cocinar?',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Elige 1 o más ingredientes (o continúa sin marcar para usar toda tu despensa).',
                      style: TextStyle(
                        fontSize: 12,
                        color: onSurface.withValues(alpha: 0.62),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Flexible(
                      child: SingleChildScrollView(
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final item in rawPantry)
                              FilterChip(
                                label: Text(
                                  '${item.name}${item.isExpiringSoon ? ' ⚡' : ''}',
                                  style: const TextStyle(fontSize: 12),
                                ),
                                selected: selectedIds.contains(item.id),
                                selectedColor: const Color(0xFF00C896)
                                    .withValues(alpha: 0.22),
                                checkmarkColor: const Color(0xFF00C896),
                                onSelected: (sel) => setSheetState(() {
                                  if (sel) {
                                    selectedIds.add(item.id);
                                  } else {
                                    selectedIds.remove(item.id);
                                  }
                                }),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: () {
                          final picked = selectedIds.isEmpty
                              ? rawPantry.take(8).toList()
                              : rawPantry
                                  .where((i) => selectedIds.contains(i.id))
                                  .toList();
                          Navigator.of(ctx).pop(picked);
                        },
                        icon: const Icon(Icons.auto_awesome, size: 18),
                        label: Text(
                          selectedIds.isEmpty
                              ? 'Sugerir con toda mi despensa'
                              : 'Sugerir recetas con ${selectedIds.length} ingrediente(s)',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF00C896),
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );

    if (chosen == null || !context.mounted) return;
    await _showRescueIdeasDialog(
      context,
      chosen,
      rawPantry,
      title: selectedIds.isEmpty
          ? 'Recetas con tu Despensa'
          : 'Recetas con ingredientes elegidos',
      focusNote: selectedIds.isEmpty
          ? 'Aprovecha lo que ya hay en despensa minimizando compras'
          : 'El usuario eligió específicamente estos ingredientes de su despensa',
    );
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(inventoryProvider);
    final foodPrefs = ref.watch(userFoodPreferencesProvider);
    final foodPrefsNotifier = ref.read(userFoodPreferencesProvider.notifier);

    if (state.isLoading) {
      return const Center(
          child: CircularProgressIndicator(color: Color(0xFF00C896)));
    }

    final rawPantry = state.ingredients
        .where((i) =>
            i.subCategory != 'Porción guardada' &&
            i.subCategory != 'Extra listo')
        .toList();

    final pendingAction = ref.watch(pendingUiActionProvider);
    if (pendingAction?.actionId == 'rescue_recipes' && rawPantry.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(pendingUiActionProvider.notifier).clear();
        final urgent = rawPantry
            .where((i) =>
                i.isExpiringSoon ||
                i.isExpired ||
                i.preparation.toLowerCase().contains('cocido') ||
                i.preparation.toLowerCase().contains('listo'))
            .toList();
        _showRescueIdeasDialog(
          context,
          urgent.isNotEmpty ? urgent : rawPantry.take(6).toList(),
          rawPantry,
          title: urgent.isNotEmpty
              ? 'Rescate de Despensa'
              : 'Recetas con tu Despensa',
        );
      });
    }

    // Filter ingredients by search query
    final filteredIngredients = _searchQuery.isEmpty
        ? rawPantry
        : rawPantry
            .where((i) =>
                i.name.toLowerCase().contains(_searchQuery.toLowerCase()))
            .toList();

    // Stats calculations
    final expiringCount = rawPantry.where((i) => i.isExpiringSoon).length;
    final expiredCount = rawPantry.where((i) => i.isExpired).length;

    final List<Widget> listChildren = [];
    final preparedMeals = ref.watch(preparedMealsProvider);
    final walletCandidates =
        ref.watch(walletGroceryCandidatesProvider).asData?.value ?? const [];
    final pendingPoultry = ref.watch(pendingPoultryBreakdownsProvider);

    if (_searchQuery.isEmpty && preparedMeals.isNotEmpty) {
      listChildren.add(
        Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xFF00C896).withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: const Color(0xFF00C896).withValues(alpha: 0.35),
            ),
          ),
          child: Row(
            children: [
              const Text('🥡', style: TextStyle(fontSize: 20)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '${preparedMeals.length} comida(s) lista(s) guardada(s) en refri',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => ref.read(cocinaTabProvider.notifier).setTab(2),
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFF00C896),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text(
                  'Ver / Servir →',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (_searchQuery.isEmpty && pendingPoultry.isNotEmpty) {
      final firstPoultry = pendingPoultry.first;
      listChildren.add(
        Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFFF9800).withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: const Color(0xFFFF9800).withValues(alpha: 0.45),
            ),
          ),
          child: Row(
            children: [
              const Text('🍗', style: TextStyle(fontSize: 24)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${firstPoultry.itemName}${pendingPoultry.length > 1 ? ' (+${pendingPoultry.length - 1})' : ''} desde WalletAI',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                    const Text(
                      '¿En qué presas o octavos lo dividimos?',
                      style: TextStyle(fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                onPressed: () async {
                  final ok = await PoultryBreakdownSheet.show(
                    context,
                    pending: firstPoultry,
                  );
                  if (ok == true && context.mounted) {
                    showSuccess(context, '🍗 Presas agregadas a tu Despensa');
                  }
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFFF9800),
                  foregroundColor: Colors.black,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  minimumSize: const Size(0, 32),
                ),
                child: const Text('Desglosar',
                    style:
                        TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        ),
      );
    }

    if (_searchQuery.isEmpty && walletCandidates.isNotEmpty) {
      listChildren.add(
        _WalletGroceryImportBanner(
          candidates: walletCandidates,
          onImportAll: () async {
            final added = await ref
                .read(inventoryProvider.notifier)
                .importGroceryCandidates(walletCandidates);
            if (context.mounted && added > 0) {
              showSuccess(
                  context, '$added ingredientes importados desde WalletAI');
            }
          },
          onImportOne: (c) async {
            final added = await ref
                .read(inventoryProvider.notifier)
                .importGroceryCandidates([c]);
            if (context.mounted && added > 0) {
              showSuccess(context, '${c.itemName} agregado a despensa');
            }
          },
          onDismissOne: (c) async {
            await ref
                .read(walletGroceryBridgeProvider)
                .markTxProcessed(c.transactionKey);
            ref.read(walletPendingGroceryRefreshProvider.notifier).bump();
          },
        ),
      );
    }

    // Banner de limpieza rápida si quedaron ítems no comestibles, multipacks sin separar o mal clasificados
    if (_searchQuery.isEmpty) {
      final dirtyOrMisclassified = rawPantry.where((i) {
        if (WalletPantryBridgeService.isNonPantryNoiseName(i.name)) {
          return true;
        }
        final exp = WalletPantryBridgeService.expandMultipack(
          i.name,
          quantity: i.quantity,
          unit: i.unit,
        );
        if (exp.wasExpanded) return true;

        final det = IngredientDetector.detect(i.name);
        return det.primaryCategory != null &&
            det.primaryCategory != i.primaryCategory &&
            (i.primaryCategory == 'Otros' ||
                (IngredientDetector.matchesWholeWord(i.name, 'ensalada') &&
                    i.primaryCategory == 'Proteínas animales'));
      }).toList();

      if (dirtyOrMisclassified.isNotEmpty) {
        listChildren.add(
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFFFF5252).withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: const Color(0xFFFF5252).withValues(alpha: 0.38),
              ),
            ),
            child: Row(
              children: [
                const Text('🧹', style: TextStyle(fontSize: 20)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Detectamos ${dirtyOrMisclassified.length} ítem(s) por limpiar, separar multipack o reclasificar.',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () async {
                    final res = await ref
                        .read(inventoryProvider.notifier)
                        .cleanupMisclassifiedAndNoiseItems();
                    if (!context.mounted) return;
                    final parts = <String>[
                      if (res.removedCount > 0)
                        '${res.removedCount} quitado(s)',
                      if (res.expandedCount > 0)
                        '${res.expandedCount} multipack(s) separados',
                      if (res.recategorizedCount > 0)
                        '${res.recategorizedCount} reclasificado(s)',
                    ];
                    showSuccess(
                      context,
                      parts.isEmpty
                          ? 'Despensa al día.'
                          : 'Despensa ordenada: ${parts.join(', ')}.',
                    );
                  },
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFFFF8A80),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text(
                    'Limpiar',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
        );
      }
    }

    // Stats Panel (only if not searching)
    if (_searchQuery.isEmpty) {
      final rescueItems = rawPantry
          .where((i) =>
              i.isExpiringSoon ||
              i.preparation.toLowerCase().contains('cocido') ||
              i.preparation.toLowerCase().contains('listo'))
          .toList();

      listChildren.add(
        Container(
          margin: const EdgeInsets.only(bottom: 16),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Theme.of(context).cardColor,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFF00C896).withAlpha(40)),
          ),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _StatBadge('🟢 ${rawPantry.length}', 'Total',
                      Theme.of(context).colorScheme.onSurface),
                  _StatBadge('🟡 $expiringCount', 'Por vencer',
                      const Color(0xFFFFB300)),
                  _StatBadge(
                      '🔴 $expiredCount', 'Vencidos', const Color(0xFFFF5252)),
                  _StatBadge(
                      '📂 ${rawPantry.map((i) => i.primaryCategory).toSet().length}',
                      'Categorías',
                      const Color(0xFF00F0FF)),
                ],
              ),
              if (rawPantry.isNotEmpty) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: TextButton.icon(
                    onPressed: _isAuditingPantry
                        ? null
                        : () => _runAiPantryAudit(context),
                    icon: _isAuditingPantry
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.cleaning_services_outlined,
                            size: 15, color: Color(0xFF00C896)),
                    label: Text(
                      _isAuditingPantry
                          ? 'Auditando Despensa con IA...'
                          : '✨ Auditar Despensa con IA (detectar platos fuera / multipacks)',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: Color(0xFF00C896),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(vertical: 4),
                    ),
                  ),
                ),
              ],
              if (rescueItems.isNotEmpty) ...[
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => _showRescueIdeasDialog(
                      context,
                      rescueItems,
                      rawPantry,
                      title: 'Rescate de Despensa (por vencer / listos)',
                      focusNote:
                          'Prioriza aprovechar los ingredientes por vencer o listos hoy sin desperdicio',
                    ),
                    icon: const Icon(Icons.auto_awesome,
                        size: 16, color: Color(0xFFFFB300)),
                    label: Text(
                      '⚡ ${rescueItems.length} por vencer / listos: ¿Qué preparo hoy?',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFFFFB300),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(
                          color:
                              const Color(0xFFFFB300).withValues(alpha: 0.5)),
                      padding: const EdgeInsets.symmetric(vertical: 6),
                    ),
                  ),
                ),
              ],
              if (rawPantry.isNotEmpty) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.tonalIcon(
                    onPressed: () =>
                        _pickIngredientsAndSuggest(context, rawPantry),
                    icon: const Icon(Icons.restaurant_menu,
                        size: 16, color: Color(0xFF00C896)),
                    label: const Text(
                      '🍳 ¿Qué cocino con mi despensa? (elegir ingredientes)',
                      style: TextStyle(
                        fontSize: 12,
                        color: Color(0xFF00C896),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    style: FilledButton.styleFrom(
                      backgroundColor:
                          const Color(0xFF00C896).withValues(alpha: 0.12),
                      padding: const EdgeInsets.symmetric(vertical: 8),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    // Search bar
    listChildren.add(
      Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
        ),
        child: TextField(
          controller: _searchCtrl,
          style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
          decoration: InputDecoration(
            hintText: '🔍 Buscar en tu despensa...',
            hintStyle: TextStyle(
                color: Theme.of(context)
                    .colorScheme
                    .onSurface
                    .withValues(alpha: 0.45)),
            prefixIcon: Icon(Icons.search,
                color: Theme.of(context)
                    .colorScheme
                    .onSurface
                    .withValues(alpha: 0.55)),
            suffixIcon: _searchQuery.isNotEmpty
                ? IconButton(
                    icon: Icon(Icons.clear,
                        color: Theme.of(context)
                            .colorScheme
                            .onSurface
                            .withValues(alpha: 0.55)),
                    onPressed: () {
                      setState(() {
                        _searchCtrl.clear();
                        _searchQuery = '';
                      });
                    },
                  )
                : null,
            border: InputBorder.none,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          ),
          onChanged: (value) {
            setState(() => _searchQuery = value.trim());
          },
        ),
      ),
    );

    if (_searchQuery.isNotEmpty && filteredIngredients.isEmpty) {
      listChildren.add(Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text('No se encontraron ingredientes',
              style: TextStyle(
                  color: Theme.of(context)
                      .colorScheme
                      .onSurface
                      .withValues(alpha: 0.55),
                  fontSize: 14)),
        ),
      ));
    }

    // Disliked ingredients section
    listChildren.add(Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.red.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.red.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.block, color: Colors.redAccent, size: 18),
              const SizedBox(width: 6),
              const Text(
                'Ingredientes que NO te gustan',
                style: TextStyle(
                    color: Colors.redAccent,
                    fontWeight: FontWeight.bold,
                    fontSize: 13),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: () =>
                    _showAddDislikedDialog(context, foodPrefsNotifier),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Agregar', style: TextStyle(fontSize: 12)),
                style: TextButton.styleFrom(
                  foregroundColor: Colors.redAccent,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  minimumSize: const Size(0, 0),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ],
          ),
          if (foodPrefs.dislikedIngredients.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Agrega ingredientes que no te gustan para que el Chef IA los evite.',
                style: TextStyle(
                    color: Theme.of(context)
                        .colorScheme
                        .onSurface
                        .withValues(alpha: 0.55),
                    fontSize: 11),
              ),
            )
          else
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: foodPrefs.dislikedIngredients.map((ing) {
                return Chip(
                  label: Text(ing,
                      style: const TextStyle(
                          color: Colors.redAccent, fontSize: 11)),
                  deleteIcon: const Icon(Icons.close,
                      size: 14, color: Colors.redAccent),
                  onDeleted: () =>
                      foodPrefsNotifier.removeDislikedIngredient(ing),
                  backgroundColor: Colors.red.withValues(alpha: 0.2),
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: EdgeInsets.zero,
                  labelPadding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 0),
                );
              }).toList(),
            ),
        ],
      ),
    ));

    final Set<String> categories =
        filteredIngredients.map((i) => i.primaryCategory).toSet();
    final sortedCategories = categories.toList()..sort();

    // Group by primary category
    for (final cat in sortedCategories) {
      final itemsInCat =
          filteredIngredients.where((i) => i.primaryCategory == cat).toList();
      if (itemsInCat.isEmpty) continue;

      // Sort: Expired -> Expiring Soon -> Others
      itemsInCat.sort((a, b) {
        if (a.isExpired && !b.isExpired) return -1;
        if (!a.isExpired && b.isExpired) return 1;
        if (a.isExpiringSoon && !b.isExpiringSoon) return -1;
        if (!a.isExpiringSoon && b.isExpiringSoon) return 1;
        return a.name.compareTo(b.name);
      });

      final catIcon = _IngredientTile._getCategoryIcon(cat);

      listChildren.add(Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 8),
        child: Row(
          children: [
            Text(catIcon, style: const TextStyle(fontSize: 20)),
            const SizedBox(width: 8),
            Text(
              cat.toUpperCase(),
              style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface,
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                  letterSpacing: 1.2),
            ),
            const Spacer(),
            Text('${itemsInCat.length}',
                style: TextStyle(
                    color: Theme.of(context)
                        .colorScheme
                        .onSurface
                        .withValues(alpha: 0.38),
                    fontWeight: FontWeight.bold)),
          ],
        ),
      ));

      final customEquivs = ref.watch(ingredientEquivalencesProvider);
      listChildren.addAll(itemsInCat.map((i) {
        final normKey = IngredientMatcher.normalizeText(i.name);
        final gramsPerUnit = customEquivs[normKey] ??
            _extractNetContentFromName(i.name) ??
            IngredientUnitNormalizer.defaultGramsPerUnit(i.name);
        return _IngredientTile(
            ingredient: i,
            gramsPerUnit: gramsPerUnit,
            onEdit: () => _showEditDialog(context, ref, i),
            onConsumeInFoodCoach: () async {
              final nextQty = i.quantity - 1;
              if (nextQty <= 0.01) {
                await ref.read(inventoryProvider.notifier).delete(i.id);
              } else {
                await ref
                    .read(inventoryProvider.notifier)
                    .update(i.copyWith(quantity: nextQty));
              }
              ref.read(pendingMealEvaluationProvider.notifier).queue(
                    recipeName: i.name,
                    ingredients: ['${i.name} (1 ${i.unit})'],
                    servings: 1.0,
                    recipeContext:
                        'Consumido directo desde Despensa (${i.primaryCategory})',
                  );
              if (context.mounted) {
                context.go('/foodcoach');
              }
            },
            onQuickLevel: (factor) async {
              if (factor <= 0) {
                await ref.read(inventoryProvider.notifier).delete(i.id);
                if (context.mounted) {
                  showSuccess(context, '"${i.name}" marcado como agotado.');
                }
                return;
              }
              final newQty =
                  double.parse((i.quantity * factor).toStringAsFixed(2));
              await ref.read(inventoryProvider.notifier).update(
                    i.copyWith(
                      quantity: newQty <= 0 ? 0.1 : newQty,
                      preparation: 'abierto / en uso',
                    ),
                  );
            },
            onDelete: () => _confirmDelete(context, ref, i.id, i.name));
      }));
    }

    if (filteredIngredients.isEmpty) {
      listChildren.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 16),
          child: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.kitchen_outlined,
                  size: 64,
                  color: Theme.of(context)
                      .colorScheme
                      .onSurface
                      .withValues(alpha: 0.18)),
              const SizedBox(height: 12),
              Text(
                  _searchQuery.isNotEmpty
                      ? 'No se encontraron resultados para "$_searchQuery"'
                      : 'Tu despensa está vacía',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      color: Theme.of(context)
                          .colorScheme
                          .onSurface
                          .withValues(alpha: 0.45),
                      fontSize: 17)),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: () => _showAddDialog(context, ref),
                icon: const Icon(Icons.add, color: Color(0xFF00C896)),
                label: Text(
                    _searchQuery.isNotEmpty
                        ? 'Agregar este ingrediente'
                        : 'Agregar ingrediente',
                    style: const TextStyle(color: Color(0xFF00C896))),
              ),
            ]),
          ),
        ),
      );
    }

    return Stack(
      children: [
        RefreshIndicator(
          onRefresh: () async {
            await ref.read(inventoryProvider.notifier).load();
          },
          color: const Color(0xFF00C896),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(12),
            children: listChildren,
          ),
        ),
        Positioned(
          right: 16,
          bottom: 16,
          child: FloatingActionButton(
            heroTag: 'add_ingredient',
            backgroundColor: Theme.of(context).colorScheme.primary,
            foregroundColor: Theme.of(context).colorScheme.onPrimary,
            onPressed: () => _showAddDialog(context, ref),
            child: const Icon(Icons.add),
          ),
        ),
      ],
    );
  }

  Future<void> _confirmDelete(
      BuildContext context, WidgetRef ref, String id, String name) async {
    final confirmed = await showConfirmDelete(context,
        itemName: name, subtitle: 'Se eliminará de tu despensa.');
    if (!confirmed) return;
    await ref.read(inventoryProvider.notifier).delete(id);
    if (context.mounted) {
      showSuccess(context, '"$name" eliminado de la despensa.');
    }
  }

  Future<void> _showAddDislikedDialog(
      BuildContext context, UserFoodPreferencesNotifier notifier) async {
    final controller = TextEditingController();
    await showDialog(
      context: context,
      builder: (ctx) {
        final onSurface = Theme.of(ctx).colorScheme.onSurface;
        return AlertDialog(
          backgroundColor: Theme.of(ctx).cardColor,
          title: Text('🚫 Ingrediente que NO te gusta',
              style: TextStyle(color: onSurface)),
          content: TextField(
            controller: controller,
            autofocus: true,
            style: TextStyle(color: onSurface),
            decoration: InputDecoration(
              hintText: 'Ej: cebolla, cilantro, pescado...',
              hintStyle: TextStyle(color: onSurface.withValues(alpha: 0.55)),
              border: const OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('Cancelar',
                  style: TextStyle(color: onSurface.withValues(alpha: 0.55))),
            ),
            ElevatedButton(
              onPressed: () {
                final text = controller.text.trim();
                if (text.isNotEmpty) {
                  notifier.addDislikedIngredient(text);
                  Navigator.pop(ctx);
                }
              },
              style:
                  ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
              child: const Text('Agregar'),
            ),
          ],
        );
      },
    );
  }

  void _showAddDialog(BuildContext ctx, WidgetRef ref) {
    showModalBottomSheet(
      context: ctx,
      isScrollControlled: true,
      backgroundColor: Theme.of(ctx).appBarTheme.backgroundColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _AddIngredientSheet(
        onAdd: (ings) async {
          for (final ing in ings) {
            await ref.read(inventoryProvider.notifier).add(ing);
          }
          if (ctx.mounted) {
            if (ings.length == 1) {
              showSuccess(ctx, '"${ings.first.name}" añadido a la despensa ✓');
            } else {
              showSuccess(
                  ctx, '${ings.length} productos añadidos a la despensa ✨');
            }
          }
        },
      ),
    );
  }

  void _showEditDialog(
      BuildContext ctx, WidgetRef ref, InventoryIngredient itemToEdit) {
    showModalBottomSheet(
      context: ctx,
      isScrollControlled: true,
      backgroundColor: Theme.of(ctx).appBarTheme.backgroundColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _AddIngredientSheet(
        itemToEdit: itemToEdit,
        onAdd: (ings) async {
          final updated = ings.first.copyWith(id: itemToEdit.id);
          await ref.read(inventoryProvider.notifier).update(updated);
          if (ctx.mounted) {
            showSuccess(ctx, '"${updated.name}" actualizado ✓');
          }
        },
      ),
    );
  }
}

// ── Utilidades de formato para envases y contenido neto ──────────────────────

const Set<MeasurementUnit> _kContainerUnits = {
  MeasurementUnit.lata,
  MeasurementUnit.botella,
  MeasurementUnit.paquete,
  MeasurementUnit.caja,
  MeasurementUnit.sobre,
  MeasurementUnit.bolsa,
};

bool _isContainerUnit(MeasurementUnit unit) => _kContainerUnits.contains(unit);

double? _extractNetContentFromName(String name) {
  final m = RegExp(
    r'(\d+(?:[.,]\d+)?)\s*(kg|g|gr|grs|ml|l|lt|lts)\b',
    caseSensitive: false,
  ).firstMatch(name);
  if (m == null) return null;
  final raw = double.tryParse(m.group(1)!.replaceAll(',', '.'));
  if (raw == null || raw <= 0) return null;
  final u = m.group(2)!.toLowerCase();
  if (u == 'kg' || u == 'l' || u == 'lt' || u == 'lts') {
    return raw * 1000.0;
  }
  return raw;
}

String _pluralContainerUnit(String unitLabel, int count) {
  if (count == 1) return unitLabel;
  switch (unitLabel.toLowerCase()) {
    case 'lata':
      return 'latas';
    case 'botella':
      return 'botellas';
    case 'paquete':
      return 'paquetes';
    case 'caja':
      return 'cajas';
    case 'sobre':
      return 'sobres';
    case 'bolsa':
      return 'bolsas';
    default:
      return unitLabel;
  }
}

bool _isLiquidContainerItem(String name, String unitLabel) {
  final low = name.toLowerCase();
  return unitLabel == 'botella' ||
      low.contains('aceite') ||
      low.contains('jugo') ||
      low.contains('agua') ||
      low.contains('gaseosa') ||
      low.contains('vinagre') ||
      low.contains('sillao') ||
      low.contains('yogurt') ||
      low.contains('yogur');
}

String _formatInventoryStock(
  InventoryIngredient ingredient,
  double? gramsPerUnit,
) {
  final qty = ingredient.quantity;
  final parsedUnit = MeasurementUnit.fromString(ingredient.unit);

  String fmtNum(double v) => (v - v.roundToDouble()).abs() < 0.01
      ? v.round().toString()
      : double.parse(v.toStringAsFixed(2)).toString();

  if (_isContainerUnit(parsedUnit) &&
      gramsPerUnit != null &&
      gramsPerUnit > 0) {
    final massUnit =
        _isLiquidContainerItem(ingredient.name, ingredient.unit) ? 'ml' : 'g';
    final whole = qty.floor();
    final rem = qty - whole;
    if (rem > 0.03 && rem < 0.97) {
      final openAmount = (rem * gramsPerUnit).round();
      if (whole > 0) {
        return '$whole ${_pluralContainerUnit(ingredient.unit, whole)} + 1 abierta (~$openAmount $massUnit)';
      }
      return '1 abierta (~$openAmount $massUnit de ${gramsPerUnit.round()} $massUnit)';
    }
    final rounded = qty.round();
    return '$rounded ${_pluralContainerUnit(ingredient.unit, rounded)} (${gramsPerUnit.round()} $massUnit c/u)';
  }

  return '${fmtNum(qty)} ${ingredient.unit}';
}

// ── Sub-widgets ──────────────────────────────────────────────────────────────

class _IngredientTile extends StatelessWidget {
  final InventoryIngredient ingredient;
  final double? gramsPerUnit;
  final VoidCallback onDelete;
  final VoidCallback onEdit;
  final Future<void> Function(double factor)? onQuickLevel;
  final Future<void> Function()? onConsumeInFoodCoach;
  const _IngredientTile({
    required this.ingredient,
    this.gramsPerUnit,
    required this.onDelete,
    required this.onEdit,
    this.onQuickLevel,
    this.onConsumeInFoodCoach,
  });

  static String _getCategoryIcon(String primaryCategory) {
    final lower = primaryCategory.toLowerCase();
    if (lower.contains('snack') || lower.contains('dulce')) return '🍪';
    if (lower.contains('proteína') || lower.contains('carne')) return '🥩';
    if (lower.contains('lácteo')) return '🥛';
    if (lower.contains('fruta')) return '🍎';
    if (lower.contains('verdura')) return '🥦';
    if (lower.contains('tubérculo') ||
        lower.contains('raíz') ||
        lower.contains('raices')) {
      return '🥔';
    }
    if (lower.contains('legumbre')) return '🫘';
    if (lower.contains('cereal') || lower.contains('grano')) return '🌾';
    if (lower.contains('harina') || lower.contains('pasta')) return '🥖';
    if (lower.contains('aceite') || lower.contains('grasa')) return '🫒';
    if (lower.contains('salsa')) return '🥫';
    if (lower.contains('condimento') || lower.contains('especia')) return '🌶️';
    if (lower.contains('endulzante')) return '🍯';
    if (lower.contains('frutos secos') || lower.contains('semilla')) {
      return '🥜';
    }
    return '📦';
  }

  Color _expiryColor(BuildContext context) {
    if (ingredient.isExpired) return const Color(0xFFFF4D4D);
    if (ingredient.isExpiringSoon) return const Color(0xFFFFB74D);
    return Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6);
  }

  @override
  Widget build(BuildContext context) {
    final expiryColor = _expiryColor(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Material(
        color: Theme.of(context).cardColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: ingredient.isExpiringSoon
              ? BorderSide(color: expiryColor.withAlpha(100), width: 1)
              : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          onTap: onEdit,
          leading: Text(
              _getEmojiFor(ingredient.name, ingredient.primaryCategory),
              style: const TextStyle(fontSize: 28)),
          title: Text(ingredient.displayName,
              style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface,
                  fontWeight: FontWeight.w600)),
          subtitle: Text(
            '${ingredient.subCategory != null ? "${ingredient.subCategory} • " : ""}${_formatInventoryStock(ingredient, gramsPerUnit)}'
            '${ingredient.expirationDate != null ? " · cad. ${_fmt(ingredient.expirationDate!)}" : ""}',
            style: TextStyle(color: expiryColor, fontSize: 12),
          ),
          trailing: PopupMenuButton<String>(
            icon: Icon(Icons.more_vert,
                color: Theme.of(context)
                    .colorScheme
                    .onSurface
                    .withValues(alpha: 0.55),
                size: 20),
            tooltip: 'Ajustar o eliminar',
            onSelected: (value) async {
              if (value == 'consume_fc') {
                await onConsumeInFoodCoach?.call();
              } else if (value == 'edit') {
                onEdit();
              } else if (value == 'delete') {
                onDelete();
              } else if (value == 'use_25') {
                await onQuickLevel?.call(0.75);
              } else if (value == 'use_50') {
                await onQuickLevel?.call(0.5);
              } else if (value == 'low_10') {
                await onQuickLevel?.call(0.1);
              } else if (value == 'empty') {
                await onQuickLevel?.call(0.0);
              }
            },
            itemBuilder: (ctx) => const [
              PopupMenuItem(
                value: 'consume_fc',
                child: Text('🍽️ Consumí 1 (evaluar en FoodCoach)'),
              ),
              PopupMenuDivider(),
              PopupMenuItem(
                value: 'use_25',
                child: Text('🥄 Usé un poco (-25%)'),
              ),
              PopupMenuItem(
                value: 'use_50',
                child: Text('➗ Queda la mitad (50%)'),
              ),
              PopupMenuItem(
                value: 'low_10',
                child: Text('⚠️ Queda poco (10%)'),
              ),
              PopupMenuItem(
                value: 'empty',
                child: Text('✅ Se acabó (quitar)'),
              ),
              PopupMenuDivider(),
              PopupMenuItem(
                value: 'edit',
                child: Text('✏️ Editar / ver detalle'),
              ),
              PopupMenuItem(
                value: 'delete',
                child: Text('🗑️ Eliminar',
                    style: TextStyle(color: Color(0xFFFF5252))),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _getEmojiFor(String name, String primaryCategory) {
    bool has(String word) => IngredientDetector.matchesWholeWord(name, word);

    // Ensaladas y snacks/dulces primero para evitar colisiones
    if (has('ensalada')) return '🥗';
    if (has('helado')) return '🍦';
    if (has('galleta') || has('wafer')) return '🍪';
    if (has('chocolate') || has('cacao') || has('brownie')) return '🍫';
    if (has('barrita') || has('cereal') || has('avena')) return '🥣';
    if (has('caramelo') || has('gomita') || has('turron')) return '🍬';

    // Frutas y Verduras comunes
    if (has('tomate')) return '🍅';
    if (has('limon')) return '🍋';
    if (has('cebolla')) return '🧅';
    if (has('ajo')) return '🧄';
    if (has('zanahoria')) return '🥕';
    if (has('papa') || has('patata') || has('olluco') || has('olluquito')) {
      return '🥔';
    }
    if (has('palta') || has('aguacate')) return '🥑';
    if (has('platano') || has('banana')) return '🍌';
    if (has('manzana')) return '🍎';
    if (has('naranja') || has('mandarina')) return '🍊';
    if (has('fresa') || has('frutilla')) return '🍓';
    if (has('uva') || has('pasas')) return '🍇';
    if (has('sandia')) return '🍉';
    if (has('champinon') || has('champiñon') || has('hongo')) return '🍄';
    if (has('lechuga') || has('espinaca')) return '🥬';
    if (has('maiz') || has('choclo')) return '🌽';
    if (has('pepino')) return '🥒';
    if (has('berenjena')) return '🍆';
    if (has('pimiento') || has('morron')) return '🫑';
    if (has('brocoli')) return '🥦';
    if (has('kiwi')) return '🥝';
    if (has('coco')) return '🥥';
    if (has('pina') || has('piña')) return '🍍';
    if (has('durazno') || has('melocoton')) return '🍑';
    if (has('cereza')) return '🍒';

    // Proteínas
    if (has('pollo') || has('pechuga') || has('pierna') || has('ala')) {
      return '🍗';
    }
    if (has('carne') ||
        has('bisteck') ||
        has('res') ||
        has('chancho') ||
        has('cerdo')) {
      return '🥩';
    }
    if (has('pescado') || has('atun')) return '🐟';
    if (has('camaron') || has('langostino')) return '🦐';
    if (has('huevo')) return '🥚';
    if (has('tocino') || has('panceta')) return '🥓';
    if (has('salchicha') || has('hot dog') || has('chorizo')) return '🌭';
    if (has('marisco') || has('cangrejo') || has('pulpo') || has('calamar')) {
      return '🦑';
    }

    // Lácteos
    if (has('leche')) return '🥛';
    if (has('queso')) return '🧀';
    if (has('mantequilla') || has('margarina')) return '🧈';
    if (has('yogurt') || has('yogur')) return '🥣';

    // Granos, Masas y Cereales
    if (has('arroz')) return '🍚';
    if (has('pan')) return '🍞';
    if (has('fideo') || has('pasta') || has('espagueti') || has('tallarin')) {
      return '🍝';
    }
    if (has('pizza')) return '🍕';
    if (has('harina')) return '🌾';
    if (has('lenteja') ||
        has('frijol') ||
        has('frejol') ||
        has('pallar') ||
        has('garbanzo')) {
      return '🫘';
    }

    // Condimentos, Aceites, Salsas y Repostería
    if (has('aceite')) return '🫒';
    if (has('sal') || has('pimienta') || has('comino')) return '🧂';
    if (has('azucar') || has('endulzante') || has('stevia')) return '🧊';
    if (has('aji') || has('chile') || has('rocoto')) return '🌶️';
    if (has('laurel') ||
        has('oregano') ||
        has('perejil') ||
        has('cilantro') ||
        has('culantro') ||
        has('albahaca') ||
        has('romero')) {
      return '🌿';
    }
    if (has('miel') || has('mermelada') || has('jalea') || has('compota')) {
      return '🍯';
    }
    if (has('sillao') || has('soya') || has('vinagre')) return '🧉';
    if (has('vainilla')) return '🌸';
    if (has('canela')) return '🟤';
    if (has('ketchup') || has('mayonesa') || has('mostaza')) return '🥫';
    if (has('mani') || has('almendra') || has('nuez')) return '🥜';

    // Bebidas
    if (has('agua')) return '💧';
    if (has('vino')) return '🍷';
    if (has('cerveza')) return '🍺';
    if (has('cafe')) return '☕';
    if (has('te') || has('infusion') || has('manzanilla')) return '🍵';
    if (has('jugo') || has('zumo')) return '🧃';
    if (has('gaseosa') || has('soda') || has('coca cola')) return '🥤';

    // Default fallback to category
    return _getCategoryIcon(primaryCategory);
  }

  String _fmt(DateTime d) => '${d.day}/${d.month}/${d.year}';
}

// ── Formulario con auto-detección ──────────────────────────────────────────

class _AddIngredientSheet extends ConsumerStatefulWidget {
  final Future<void> Function(List<InventoryIngredient>) onAdd;
  final InventoryIngredient? itemToEdit;
  const _AddIngredientSheet({required this.onAdd, this.itemToEdit});
  @override
  ConsumerState<_AddIngredientSheet> createState() =>
      _AddIngredientSheetState();
}

class _AddIngredientSheetState extends ConsumerState<_AddIngredientSheet> {
  static const List<String> _masterCategories = [
    'Proteínas animales',
    'Lácteos',
    'Frutas',
    'Verduras',
    'Tubérculos y raíces',
    'Legumbres',
    'Cereales y granos',
    'Harinas y derivados',
    'Aceites y grasas',
    'Salsas',
    'Condimentos y especias',
    'Endulzantes',
    'Frutos secos y semillas',
    'Preparados / Listos',
    'Otros'
  ];

  final _nameCtrl = TextEditingController();
  final _qtyCtrl = TextEditingController(text: '1');
  final _subCategoryCtrl = TextEditingController();
  final _netContentCtrl = TextEditingController();
  MeasurementUnit _unit = MeasurementUnit.unidades;
  String _primaryCategory = 'Otros';
  String _preparation =
      ''; // "entero", "licuado", "molido", "fresco", "picado", etc.
  DateTime? _expiry;
  String? _qtyError;
  String? _nameError;
  bool _saving = false;
  bool _autoDetected = false;
  double? _packageBaseQty;
  double? _selectedFraction;
  bool _opaqueContainerWarning = false;

  static const List<String> _preparations = [
    '',
    'cocido / listo',
    'abierto / en uso',
    'entero',
    'licuado',
    'molido',
    'picado',
    'fresco',
    'remojado',
    'congelado',
    'en pasta',
    'en polvo',
    'en granos',
    'en rodajas',
    'desmenuzado',
  ];

  int? _unitsPerKg;

  String _formatQtyValue(double v) {
    if ((v - v.roundToDouble()).abs() < 0.01) {
      return v.round().toString();
    }
    return double.parse(v.toStringAsFixed(2)).toString();
  }

  void _applyFraction(double factor) {
    final current =
        double.tryParse(_qtyCtrl.text.trim().replaceAll(',', '.')) ?? 1.0;
    final base = (_packageBaseQty != null && _packageBaseQty! > 0)
        ? _packageBaseQty!
        : (current > 0 ? current : 1.0);
    final scaled = base * factor;
    setState(() {
      _packageBaseQty = base;
      _selectedFraction = factor;
      _qtyCtrl.text = _formatQtyValue(scaled);
      _qtyError = null;
      if (factor < 0.99) {
        _preparation = 'abierto / en uso';
      } else if (_preparation == 'abierto / en uso') {
        _preparation = '';
      }
    });
  }

  String _storageArea = 'Alacena';
  final List<String> _storageAreas = ['Alacena', 'Refrigerador', 'Congelador'];
  int? _aiPantryLifeDays;
  int? _aiFridgeLifeDays;
  int? _aiFreezerLifeDays;
  String? _aiStorageTip;

  void _updateExpirationFromAI() {
    int? days;
    if (_storageArea == 'Alacena') days = _aiPantryLifeDays;
    if (_storageArea == 'Refrigerador') days = _aiFridgeLifeDays;
    if (_storageArea == 'Congelador') days = _aiFreezerLifeDays;

    if (days != null && days > 0) {
      _expiry = DateTime.now().add(Duration(days: days));
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.itemToEdit != null) {
      final i = widget.itemToEdit!;
      _nameCtrl.text = i.name;
      _qtyCtrl.text = _formatQtyValue(i.quantity);
      _packageBaseQty = i.quantity > 0 ? i.quantity : null;
      _primaryCategory = _masterCategories.contains(i.primaryCategory)
          ? i.primaryCategory
          : 'Otros';
      _preparation = i.preparation;
      _subCategoryCtrl.text = i.subCategory ?? '';
      _expiry = i.expirationDate;
      _storageArea = i.storageArea ?? 'Alacena';
      try {
        _unit = MeasurementUnit.values.firstWhere((u) => u.label == i.unit);
      } catch (_) {}
      final customMap = ref.read(ingredientEquivalencesProvider);
      final key = IngredientMatcher.normalizeText(i.name);
      final gPerU = customMap[key] ??
          _extractNetContentFromName(i.name) ??
          IngredientUnitNormalizer.defaultGramsPerUnit(i.name);
      if (gPerU != null && gPerU > 0) {
        _unitsPerKg = (1000.0 / gPerU).round().clamp(1, 50);
        if (_isContainerUnit(_unit)) {
          _netContentCtrl.text = gPerU.round().toString();
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 24,
        right: 24,
        top: 24,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
                child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 20),
                    decoration: BoxDecoration(
                        color: Theme.of(context)
                            .colorScheme
                            .onSurface
                            .withValues(alpha: 0.24),
                        borderRadius: BorderRadius.circular(2)))),

            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Agregar ingrediente',
                    style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurface,
                        fontSize: 18,
                        fontWeight: FontWeight.w700)),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      onPressed: _saving ? null : _aiScanSingle,
                      icon: const Icon(Icons.camera_alt,
                          color: Color(0xFF00C896)),
                      tooltip: 'Escanear un solo producto',
                    ),
                    ElevatedButton.icon(
                      onPressed: _saving ? null : _aiScan,
                      icon: const Icon(Icons.document_scanner,
                          size: 16, color: Colors.white),
                      label: const Text('IA Múltiple',
                          style: TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.bold)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF00C896),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(20)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Nombre con auto-detección
            _field(_nameCtrl, 'Nombre (ej: Sillao, Arroz, Pollo)',
                Icons.label_outline,
                errorText: _nameError, onChanged: _onNameChanged),
            if (_autoDetected) ...[
              const SizedBox(height: 4),
              const Text('✨ Categoría y unidad sugeridas automáticamente',
                  style: TextStyle(color: Color(0xFF00C896), fontSize: 11)),
            ],
            const SizedBox(height: 10),

            // Cantidad + Unidad
            Row(children: [
              Expanded(
                flex: 2,
                child: _field(_qtyCtrl, 'Cantidad', Icons.exposure,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    errorText: _qtyError, onChanged: (val) {
                  final parsed =
                      double.tryParse(val.trim().replaceAll(',', '.'));
                  setState(() {
                    _qtyError = null;
                    _selectedFraction = null;
                    if (parsed != null && parsed > 0) {
                      _packageBaseQty = parsed;
                    }
                  });
                }),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 3,
                child: DropdownButtonFormField<MeasurementUnit>(
                  key: ValueKey('unit_${_unit.name}'),
                  initialValue: _unit,
                  dropdownColor: Theme.of(context).cardColor,
                  style:
                      TextStyle(color: Theme.of(context).colorScheme.onSurface),
                  decoration: _inputDeco('Unidad', Icons.scale_outlined),
                  items: MeasurementUnit.values
                      .map((u) => DropdownMenuItem(
                          value: u,
                          child: Text(u.label,
                              style: TextStyle(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurface))))
                      .toList(),
                  onChanged: (v) => setState(() => _unit = v!),
                ),
              ),
            ]),
            const SizedBox(height: 8),
            // Nivel restante rápido para envases abiertos / usados
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_opaqueContainerWarning)
                  Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFB300).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                          color:
                              const Color(0xFFFFB300).withValues(alpha: 0.4)),
                    ),
                    child: Text(
                      '⚠️ Envase opaco detectado (${_packageBaseQty != null ? _formatQtyValue(_packageBaseQty!) : ''} ${_unit.label}). Elige cuánto te queda:',
                      style: const TextStyle(
                          fontSize: 11.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      Text(
                        'Nivel envase:',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Theme.of(context)
                              .colorScheme
                              .onSurface
                              .withValues(alpha: 0.6),
                        ),
                      ),
                      const SizedBox(width: 6),
                      for (final opt in const [
                        (1.0, 'Nuevo (100%)'),
                        (0.75, '3/4'),
                        (0.5, 'Mitad (1/2)'),
                        (0.25, '1/4'),
                        (0.1, 'Poco'),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text(opt.$2,
                                style: const TextStyle(fontSize: 11)),
                            selected: _selectedFraction == opt.$1,
                            visualDensity: VisualDensity.compact,
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                            onSelected: (_) => _applyFraction(opt.$1),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    FilterChip(
                      label: const Text('⚡ Cocido / Listo al instante',
                          style: TextStyle(fontSize: 11)),
                      selected: _preparation == 'cocido / listo',
                      selectedColor:
                          const Color(0xFF00C896).withValues(alpha: 0.2),
                      checkmarkColor: const Color(0xFF00C896),
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      onSelected: (selected) {
                        setState(() {
                          if (selected) {
                            _preparation = 'cocido / listo';
                            if (_storageArea == 'Alacena') {
                              _storageArea = 'Refrigerador';
                            }
                            _expiry ??=
                                DateTime.now().add(const Duration(days: 3));
                          } else if (_preparation == 'cocido / listo') {
                            _preparation = '';
                          }
                        });
                      },
                    ),
                    if (WalletPantryBridgeService.isPoultryBreakdownName(
                        _nameCtrl.text))
                      ActionChip(
                        avatar:
                            const Text('🍗', style: TextStyle(fontSize: 13)),
                        label: const Text('Dividir en presas (8/8)',
                            style: TextStyle(fontSize: 11)),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        onPressed: () async {
                          final rawQty = double.tryParse(
                                  _qtyCtrl.text.trim().replaceAll(',', '.')) ??
                              1.0;
                          final navigator = Navigator.of(context);
                          final ok = await PoultryBreakdownSheet.show(
                            context,
                            initialTitle: _nameCtrl.text.trim(),
                            initialWholeChickens: rawQty,
                          );
                          if (ok == true && mounted) {
                            navigator.pop();
                          }
                        },
                      ),
                  ],
                ),
                if (_isContainerUnit(_unit)) ...[
                  const SizedBox(height: 8),
                  _field(
                    _netContentCtrl,
                    'Contenido por ${_unit.label} (g o ml, ej: 390)',
                    Icons.inventory_2_outlined,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                  ),
                ],
                if (_unit == MeasurementUnit.kg ||
                    _unit == MeasurementUnit.g) ...[
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        Text(
                          '1 kg ≈',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Theme.of(context)
                                .colorScheme
                                .onSurface
                                .withValues(alpha: 0.65),
                          ),
                        ),
                        const SizedBox(width: 6),
                        for (final uCount in const [4, 5, 6, 8, 10, 12])
                          Padding(
                            padding: const EdgeInsets.only(right: 5),
                            child: ChoiceChip(
                              label: Text('$uCount u',
                                  style: const TextStyle(fontSize: 11)),
                              selected: _unitsPerKg == uCount,
                              visualDensity: VisualDensity.compact,
                              materialTapTargetSize:
                                  MaterialTapTargetSize.shrinkWrap,
                              onSelected: (sel) => setState(
                                () => _unitsPerKg = sel ? uCount : null,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),

            // Categoría
            Row(children: [
              Expanded(
                flex: 1,
                child: DropdownButtonFormField<String>(
                  key: ValueKey('cat_$_primaryCategory'),
                  initialValue: _primaryCategory,
                  dropdownColor: Theme.of(context).cardColor,
                  isExpanded: true,
                  style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurface,
                      fontSize: 13),
                  decoration: _inputDeco('Categoría', Icons.category_outlined),
                  items: _masterCategories
                      .map((c) => DropdownMenuItem(
                          value: c,
                          child: Text(c,
                              style: TextStyle(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurface))))
                      .toList(),
                  onChanged: (v) => setState(() => _primaryCategory = v!),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 1,
                child: _field(_subCategoryCtrl, 'Sub (opcional)',
                    Icons.subdirectory_arrow_right,
                    keyboardType: TextInputType.text),
              ),
            ]),
            const SizedBox(height: 10),

            // Preparación/Estado
            DropdownButtonFormField<String>(
              key: ValueKey('prep_$_preparation'),
              initialValue:
                  _preparations.contains(_preparation) ? _preparation : '',
              dropdownColor: Theme.of(context).cardColor,
              isExpanded: true,
              style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface, fontSize: 13),
              decoration:
                  _inputDeco('Preparación (opcional)', Icons.restaurant_menu),
              items: _preparations
                  .map((c) => DropdownMenuItem(
                      value: c,
                      child: Text(c.isEmpty ? 'Sin especificar' : c,
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.onSurface))))
                  .toList(),
              onChanged: (v) => setState(() => _preparation = v ?? ''),
            ),
            const SizedBox(height: 10),

            // Lugar de Guardado
            DropdownButtonFormField<String>(
              key: ValueKey('area_$_storageArea'),
              initialValue: _storageArea,
              dropdownColor: Theme.of(context).cardColor,
              isExpanded: true,
              style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface, fontSize: 13),
              decoration:
                  _inputDeco('Lugar de guardado', Icons.kitchen_outlined),
              items: _storageAreas
                  .map((c) => DropdownMenuItem(
                      value: c,
                      child: Text(c,
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.onSurface))))
                  .toList(),
              onChanged: (v) {
                setState(() {
                  _storageArea = v!;
                  _updateExpirationFromAI();
                });
              },
            ),
            const SizedBox(height: 10),

            // Tip de Almacenamiento (solo si hay IA)
            if (_aiStorageTip != null) ...[
              Container(
                padding: const EdgeInsets.all(12),
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFF00C896).withValues(alpha: 0.1),
                  border: Border.all(
                      color: const Color(0xFF00C896).withValues(alpha: 0.3)),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.tips_and_updates,
                        color: Color(0xFF00C896), size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(_aiStorageTip!,
                          style: TextStyle(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurface
                                  .withValues(alpha: 0.7),
                              fontSize: 12,
                              height: 1.3)),
                    ),
                  ],
                ),
              ),
            ],

            // Fecha de caducidad
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.today_outlined,
                  color: Theme.of(context)
                      .colorScheme
                      .onSurface
                      .withValues(alpha: 0.45)),
              title: Text(
                _expiry == null
                    ? 'Sin fecha de caducidad'
                    : 'Caduca: ${_expiry!.day}/${_expiry!.month}/${_expiry!.year}',
                style: TextStyle(
                    color: _expiry == null
                        ? Theme.of(context)
                            .colorScheme
                            .onSurface
                            .withValues(alpha: 0.45)
                        : Theme.of(context)
                            .colorScheme
                            .onSurface
                            .withValues(alpha: 0.78),
                    fontSize: 14),
              ),
              trailing: TextButton(
                onPressed: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: DateTime.now().add(const Duration(days: 7)),
                    firstDate: DateTime.now(),
                    lastDate: DateTime.now().add(const Duration(days: 730)),
                  );
                  if (picked != null) setState(() => _expiry = picked);
                },
                child: const Text('Elegir',
                    style: TextStyle(color: Color(0xFF00C896))),
              ),
            ),
            const SizedBox(height: 16),

            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF00C896),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(
                            color: Colors.white, strokeWidth: 2))
                    : const Text('Agregar',
                        style: TextStyle(
                            color: Colors.white, fontWeight: FontWeight.w700)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _onNameChanged(String val) {
    setState(() => _nameError = null);
    if (val.length < 2) {
      setState(() => _autoDetected = false);
      return;
    }

    final suggestion = IngredientDetector.detect(val);
    final customMap = ref.read(ingredientEquivalencesProvider);
    final normKey = IngredientMatcher.normalizeText(val);
    final gPerU = customMap[normKey] ??
        _extractNetContentFromName(val) ??
        IngredientUnitNormalizer.defaultGramsPerUnit(val);

    setState(() {
      if (suggestion.primaryCategory != null) {
        _primaryCategory =
            _masterCategories.contains(suggestion.primaryCategory)
                ? suggestion.primaryCategory!
                : 'Otros';
        _subCategoryCtrl.text = suggestion.subCategory ?? '';
      }
      if (suggestion.suggestedUnit != null) _unit = suggestion.suggestedUnit!;
      if (suggestion.suggestedPreparation != null) {
        _preparation = suggestion.suggestedPreparation!;
        if (_preparation == 'cocido / listo' && _storageArea == 'Alacena') {
          _storageArea = 'Refrigerador';
          _expiry ??= DateTime.now().add(const Duration(days: 3));
        }
      }
      if (gPerU != null && gPerU > 0) {
        _unitsPerKg = (1000.0 / gPerU).round().clamp(1, 50);
        if (_isContainerUnit(_unit) && _netContentCtrl.text.trim().isEmpty) {
          _netContentCtrl.text = gPerU.round().toString();
        }
      }
      _autoDetected = suggestion.primaryCategory != null ||
          suggestion.suggestedPreparation != null;
    });
  }

  Future<void> _aiScan() async {
    final picker = ImagePicker();
    final pickedFile = await picker.pickImage(
      source: ImageSource.camera,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 85,
    );
    if (pickedFile == null) return;

    setState(() => _saving = true);
    try {
      final gemini = ref.read(geminiProvider);
      final jsonResponse =
          await gemini.analyzePantryItems(photoPath: pickedFile.path);

      if (jsonResponse == null || jsonResponse.isEmpty) {
        throw Exception("No se recibió respuesta de Gemini");
      }

      final data = AiJsonParser.decodeList(jsonResponse);
      if (data == null) {
        throw const FormatException('La IA no devolvió una lista JSON válida');
      }
      final newItems = <InventoryIngredient>[];
      final basePackageQtyById = <String, double>{};
      final opaqueIds = <String>{};

      for (var item in data) {
        if (item is Map<String, dynamic>) {
          final catString = item['primaryCategory']?.toString() ?? 'Otros';
          final subCatString = item['subCategory']?.toString();
          final unitStr = item['unit']?.toString() ?? 'unidades';
          final qty = (item['quantity'] as num?)?.toDouble() ?? 1.0;
          final pkgQty = (item['packageQuantity'] as num?)?.toDouble();
          final isOpened = item['isOpened'] == true;
          final fillPct = (item['fillLevelPercent'] as num?)?.toInt();
          final isOpaque = item['opaqueContainer'] == true;

          MeasurementUnit properUnit = MeasurementUnit.unidades;
          try {
            properUnit = MeasurementUnit.values.firstWhere(
                (u) =>
                    u.label.toLowerCase() == unitStr.toLowerCase() ||
                    u.name.toLowerCase() == unitStr.toLowerCase(),
                orElse: () => MeasurementUnit.unidades);
          } catch (_) {}

          final pDays = (item['pantryLifeDays'] as num?)?.toInt();
          DateTime? exp;
          if (pDays != null && pDays > 0) {
            exp = DateTime.now().add(Duration(days: pDays));
          }

          final id = const Uuid().v4();
          final resolvedBase = (pkgQty != null && pkgQty > 0) ? pkgQty : qty;
          basePackageQtyById[id] = resolvedBase;
          if (isOpaque) opaqueIds.add(id);

          final openNote = (isOpened && fillPct != null && fillPct < 100)
              ? '~$fillPct% restante'
              : null;
          final combinedSub = [
            if (subCatString != null && subCatString.trim().isNotEmpty)
              subCatString.trim(),
            if (openNote != null) openNote,
          ].join(' · ');

          newItems.add(InventoryIngredient(
            id: id,
            name: item['name']?.toString() ?? 'Producto',
            primaryCategory:
                _masterCategories.contains(catString) ? catString : 'Otros',
            subCategory: combinedSub.isEmpty ? null : combinedSub,
            preparation: isOpened ? 'abierto / en uso' : '',
            quantity: qty,
            unit: properUnit.label,
            expirationDate: exp,
            storageArea: 'Alacena',
          ));
        }
      }

      if (newItems.isNotEmpty) {
        if (!mounted) return;
        final confirmed = await showDialog<List<InventoryIngredient>>(
          context: context,
          builder: (_) => _ReviewMultipleDialog(
            items: newItems,
            basePackageQtyById: basePackageQtyById,
            opaqueIds: opaqueIds,
          ),
        );
        if (confirmed != null && confirmed.isNotEmpty) {
          await widget.onAdd(confirmed);
          if (mounted) Navigator.pop(context);
        }
      } else {
        throw Exception("Gemini no detectó productos.");
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Error IA: $e'),
              backgroundColor: const Color(0xFFFF5252)),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _aiScanSingle() async {
    final picker = ImagePicker();
    final pickedFile = await picker.pickImage(
      source: ImageSource.camera,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 85,
    );
    if (pickedFile == null) return;

    setState(() => _saving = true);
    try {
      final gemini = ref.read(geminiProvider);
      final jsonResponse =
          await gemini.analyzeSinglePantryItem(photoPath: pickedFile.path);

      if (jsonResponse == null || jsonResponse.isEmpty) {
        throw Exception("No se recibió respuesta de Gemini");
      }

      final item = AiJsonParser.decodeMap(jsonResponse);
      if (item == null) {
        throw const FormatException('La IA no devolvió un objeto JSON válido');
      }
      final catString = item['primaryCategory']?.toString() ?? 'Otros';
      final subCatString = item['subCategory']?.toString();
      final unitStr = item['unit']?.toString() ?? 'unidades';
      final qty = (item['quantity'] as num?)?.toDouble() ?? 1.0;
      final pkgQty = (item['packageQuantity'] as num?)?.toDouble();
      final isOpened = item['isOpened'] == true;
      final fillPct = (item['fillLevelPercent'] as num?)?.toInt();
      final isOpaque = item['opaqueContainer'] == true;

      MeasurementUnit properUnit = MeasurementUnit.unidades;
      try {
        properUnit = MeasurementUnit.values.firstWhere(
            (u) =>
                u.label.toLowerCase() == unitStr.toLowerCase() ||
                u.name.toLowerCase() == unitStr.toLowerCase(),
            orElse: () => MeasurementUnit.unidades);
      } catch (_) {}

      final pDays = (item['pantryLifeDays'] as num?)?.toInt();
      final rDays = (item['fridgeLifeDays'] as num?)?.toInt();
      final cDays = (item['freezerLifeDays'] as num?)?.toInt();
      final sTip = item['storageTip']?.toString();

      if (mounted) {
        final resolvedBase = (pkgQty != null && pkgQty > 0) ? pkgQty : qty;
        final inferredFraction =
            (resolvedBase > 0 && isOpened && qty < resolvedBase)
                ? qty / resolvedBase
                : (fillPct != null && fillPct > 0 && fillPct < 100
                    ? fillPct / 100.0
                    : null);
        setState(() {
          _nameCtrl.text = item['name']?.toString() ?? 'Producto';
          _qtyCtrl.text = _formatQtyValue(qty);
          _packageBaseQty = resolvedBase;
          _selectedFraction = inferredFraction;
          _opaqueContainerWarning = isOpaque;
          _unit = properUnit;
          _primaryCategory =
              _masterCategories.contains(catString) ? catString : 'Otros';
          _subCategoryCtrl.text = subCatString ?? '';
          if (isOpened) {
            _preparation = 'abierto / en uso';
          }
          _autoDetected = true;

          _aiPantryLifeDays = pDays;
          _aiFridgeLifeDays = rDays;
          _aiFreezerLifeDays = cDays;
          _aiStorageTip = sTip;

          if (rDays != null && rDays > 0) {
            _storageArea = 'Refrigerador';
          } else {
            _storageArea = 'Alacena';
          }
          _updateExpirationFromAI();
        });
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Revisa los datos antes de agregar.',
              style: TextStyle(color: Colors.white)),
          backgroundColor: Color(0xFF00C896),
          duration: Duration(seconds: 2),
        ));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Error IA Simple: $e'),
              backgroundColor: const Color(0xFFFF5252)),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _save() async {
    final nameVal = Validator.ingredientName(_nameCtrl.text);
    final parsedQty =
        double.tryParse(_qtyCtrl.text.trim().replaceAll(',', '.'));
    final qtyVal = Validator.ingredientQuantity(parsedQty);

    if (!nameVal.isValid || !qtyVal.isValid || parsedQty == null) {
      setState(() {
        _nameError = nameVal.errorMessage;
        _qtyError = qtyVal.errorMessage;
      });
      return;
    }

    setState(() => _saving = true);
    try {
      final cleanName = _nameCtrl.text.trim();
      final parsedNet =
          double.tryParse(_netContentCtrl.text.trim().replaceAll(',', '.'));
      if (_isContainerUnit(_unit) && parsedNet != null && parsedNet > 0) {
        await ref
            .read(ingredientEquivalencesProvider.notifier)
            .setGramsPerUnit(cleanName, parsedNet);
      } else if ((_unit == MeasurementUnit.kg || _unit == MeasurementUnit.g) &&
          _unitsPerKg != null &&
          _unitsPerKg! > 0) {
        await ref
            .read(ingredientEquivalencesProvider.notifier)
            .setGramsPerUnit(cleanName, 1000.0 / _unitsPerKg!);
      }
      await widget.onAdd([
        InventoryIngredient(
          id: widget.itemToEdit?.id ?? const Uuid().v4(),
          name: cleanName,
          primaryCategory: _primaryCategory,
          subCategory: _subCategoryCtrl.text.trim().isEmpty
              ? null
              : _subCategoryCtrl.text.trim(),
          preparation: _preparation,
          quantity: parsedQty,
          unit: _unit.label,
          expirationDate: _expiry,
          imageAssetId: widget.itemToEdit?.imageAssetId,
          storageArea: _storageArea,
        )
      ]);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Error al guardar: $e'),
              backgroundColor: const Color(0xFFFF5252)),
        );
      }
    }
  }

  Widget _field(
    TextEditingController ctrl,
    String hint,
    IconData icon, {
    TextInputType keyboardType = TextInputType.text,
    String? errorText,
    void Function(String)? onChanged,
  }) =>
      TextField(
        controller: ctrl,
        keyboardType: keyboardType,
        style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
        onChanged: onChanged,
        decoration: _inputDeco(hint, icon).copyWith(
          errorText: errorText,
          errorStyle: const TextStyle(color: Color(0xFFFF5252), fontSize: 11),
        ),
      );

  InputDecoration _inputDeco(String hint, IconData icon) => InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(
            color: Theme.of(context)
                .colorScheme
                .onSurface
                .withValues(alpha: 0.38)),
        prefixIcon: Icon(icon,
            color:
                Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.45),
            size: 18),
        filled: true,
        fillColor: Theme.of(context).scaffoldBackgroundColor,
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: Color(0xFF00C896), width: 1.5)),
        errorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: Color(0xFFFF5252), width: 1.5)),
      );
}

class _ReviewMultipleDialog extends StatefulWidget {
  final List<InventoryIngredient> items;
  final Map<String, double> basePackageQtyById;
  final Set<String> opaqueIds;
  const _ReviewMultipleDialog({
    required this.items,
    this.basePackageQtyById = const {},
    this.opaqueIds = const {},
  });
  @override
  State<_ReviewMultipleDialog> createState() => _ReviewMultipleDialogState();
}

class _ReviewMultipleDialogState extends State<_ReviewMultipleDialog> {
  late List<InventoryIngredient> items;
  late List<TextEditingController> _qtyCtrls;

  @override
  void initState() {
    super.initState();
    items = List.from(widget.items);
    _qtyCtrls = items
        .map((e) => TextEditingController(text: _fmtQty(e.quantity)))
        .toList();
  }

  @override
  void dispose() {
    for (final c in _qtyCtrls) {
      c.dispose();
    }
    super.dispose();
  }

  String _fmtQty(double v) => (v - v.roundToDouble()).abs() < 0.01
      ? v.round().toString()
      : double.parse(v.toStringAsFixed(2)).toString();

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Theme.of(context).cardColor,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('🔍 Revisar Productos (IA)',
                style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontSize: 18,
                    fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: items.length,
                itemBuilder: (ctx, i) {
                  final item = items[i];
                  final base =
                      widget.basePackageQtyById[item.id] ?? item.quantity;
                  final isOpaque = widget.opaqueIds.contains(item.id);
                  return Card(
                    color: Theme.of(context).appBarTheme.backgroundColor,
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(10, 6, 4, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: TextFormField(
                                  initialValue: item.name,
                                  style: TextStyle(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurface,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600),
                                  decoration: const InputDecoration(
                                      border: InputBorder.none,
                                      isDense: true,
                                      contentPadding: EdgeInsets.zero),
                                  onChanged: (val) {
                                    items[i] = item.copyWith(name: val);
                                  },
                                ),
                              ),
                              IconButton(
                                icon: Icon(Icons.delete_outline,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurface
                                        .withValues(alpha: 0.45)),
                                onPressed: () {
                                  setState(() {
                                    items.removeAt(i);
                                    _qtyCtrls[i].dispose();
                                    _qtyCtrls.removeAt(i);
                                  });
                                },
                              ),
                            ],
                          ),
                          Row(
                            children: [
                              SizedBox(
                                width: 62,
                                child: TextField(
                                  controller: _qtyCtrls[i],
                                  style: TextStyle(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurface
                                          .withValues(alpha: 0.78),
                                      fontSize: 13),
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                          decimal: true),
                                  decoration: const InputDecoration(
                                      border: InputBorder.none,
                                      isDense: true,
                                      contentPadding: EdgeInsets.zero),
                                  onChanged: (val) {
                                    final parsed = double.tryParse(
                                        val.trim().replaceAll(',', '.'));
                                    if (parsed != null && parsed > 0) {
                                      items[i] =
                                          item.copyWith(quantity: parsed);
                                    }
                                  },
                                ),
                              ),
                              Text(item.unit,
                                  style: TextStyle(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurface
                                          .withValues(alpha: 0.7),
                                      fontSize: 13)),
                              if (item.preparation == 'abierto / en uso') ...[
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFFB300)
                                        .withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: const Text(
                                    'Abierto',
                                    style: TextStyle(
                                        fontSize: 10,
                                        color: Color(0xFFFFB300),
                                        fontWeight: FontWeight.w700),
                                  ),
                                ),
                              ],
                              if (isOpaque) ...[
                                const SizedBox(width: 6),
                                const Text(
                                  'Opaco',
                                  style: TextStyle(
                                      fontSize: 10, color: Colors.orangeAccent),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            children: [
                              for (final f in const [
                                (1.0, '100%'),
                                (0.75, '3/4'),
                                (0.5, '1/2'),
                                (0.25, '1/4'),
                              ])
                                InkWell(
                                  borderRadius: BorderRadius.circular(8),
                                  onTap: () {
                                    final newQty = base * f.$1;
                                    setState(() {
                                      _qtyCtrls[i].text = _fmtQty(newQty);
                                      items[i] = item.copyWith(
                                        quantity: newQty,
                                        preparation: f.$1 < 0.99
                                            ? 'abierto / en uso'
                                            : '',
                                      );
                                    });
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .surfaceContainerHighest,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      f.$2,
                                      style: const TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w600),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF00C896)),
                onPressed: () => Navigator.pop(context, items),
                child: const Text('Confirmar y Guardar',
                    style: TextStyle(color: Colors.white)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatBadge extends StatelessWidget {
  final String label;
  final String subtitle;
  final Color color;

  const _StatBadge(this.label, this.subtitle, this.color);

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label,
            style: TextStyle(
                color: Theme.of(context).colorScheme.onSurface,
                fontSize: 16,
                fontWeight: FontWeight.bold)),
        const SizedBox(height: 2),
        Text(subtitle, style: TextStyle(color: color, fontSize: 10)),
      ],
    );
  }
}

class _WalletGroceryImportBanner extends StatelessWidget {
  final List<WalletGroceryCandidate> candidates;
  final VoidCallback onImportAll;
  final ValueChanged<WalletGroceryCandidate> onImportOne;
  final ValueChanged<WalletGroceryCandidate> onDismissOne;

  const _WalletGroceryImportBanner({
    required this.candidates,
    required this.onImportAll,
    required this.onImportOne,
    required this.onDismissOne,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onSurface = theme.colorScheme.onSurface;
    const accent = Color(0xFF00C896);

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.account_balance_wallet_outlined,
                  size: 18, color: accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '🛒 Detectado en WalletAI (${candidates.length})',
                  style: TextStyle(
                    color: onSurface,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ),
              if (candidates.length > 1)
                TextButton(
                  onPressed: onImportAll,
                  style: TextButton.styleFrom(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text(
                    'Agregar todo',
                    style: TextStyle(
                        color: accent,
                        fontWeight: FontWeight.w700,
                        fontSize: 12),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          ...candidates.take(4).map((c) {
            final priceLabel = c.totalPrice != null
                ? ' · ${c.currency} ${c.totalPrice!.toStringAsFixed(2)}'
                : '';
            return Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${c.itemName} (${c.quantity == c.quantity.roundToDouble() ? c.quantity.toInt() : c.quantity.toStringAsFixed(1)} ${c.unit})$priceLabel',
                          style: TextStyle(
                            color: onSurface,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (c.rawDescription != c.itemName)
                          Text(
                            c.rawDescription,
                            style: TextStyle(
                              color: onSurface.withValues(alpha: 0.55),
                              fontSize: 10.5,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close,
                        size: 17, color: onSurface.withValues(alpha: 0.5)),
                    tooltip: 'Omitir',
                    onPressed: () => onDismissOne(c),
                    padding: EdgeInsets.zero,
                    constraints:
                        const BoxConstraints(minWidth: 28, minHeight: 28),
                  ),
                  const SizedBox(width: 4),
                  FilledButton(
                    onPressed: () => onImportOne(c),
                    style: FilledButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('Agregar',
                        style: TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
            );
          }),
          if (candidates.length > 4)
            Text(
              '+ ${candidates.length - 4} productos más esperando confirmación',
              style: TextStyle(
                fontSize: 11,
                color: onSurface.withValues(alpha: 0.6),
              ),
            ),
        ],
      ),
    );
  }
}

/// Hoja interactiva de sugerencias desde Despensa:
/// muestra coincidencias locales instantáneas (0s) + recetas estructuradas de Gemini,
/// con botones reales para Ver detalle, Guardar en Recetas y Cocinar ahora.
class _PantryRecipesSheet extends ConsumerStatefulWidget {
  final String title;
  final List<InventoryIngredient> focusItems;
  final List<InventoryIngredient> allPantry;
  final String? focusNote;

  const _PantryRecipesSheet({
    required this.title,
    required this.focusItems,
    required this.allPantry,
    this.focusNote,
  });

  @override
  ConsumerState<_PantryRecipesSheet> createState() =>
      _PantryRecipesSheetState();
}

class _PantryRecipesSheetState extends ConsumerState<_PantryRecipesSheet> {
  bool _loadingAi = true;
  bool _loadingLocal = true;
  List<Recipe> _aiRecipes = const [];
  List<Recipe> _localRecipes = const [];
  String? _aiError;
  final Set<String> _savedIds = {};

  @override
  void initState() {
    super.initState();
    _loadLocalMatches();
    _fetchAiRecipes();
  }

  Future<void> _loadLocalMatches() async {
    try {
      final userRecipes = ref.read(recipesProvider).recipes;
      List<Recipe> dbRecipes = const [];
      try {
        dbRecipes = await LocalRecipeDatabaseService()
            .loadRecipes()
            .timeout(const Duration(seconds: 3));
      } catch (_) {}
      final combined = <Recipe>[...userRecipes];
      final seenNames = userRecipes.map((r) => r.name.toLowerCase()).toSet();
      for (final r in dbRecipes) {
        if (seenNames.add(r.name.toLowerCase())) {
          combined.add(r);
        }
      }

      final focusNorms = widget.focusItems
          .map((i) => IngredientMatcher.normalizeText(i.name))
          .where((n) => n.isNotEmpty)
          .toList();
      final equivalences = ref.read(ingredientEquivalencesProvider);
      final learnedAliases = ref.read(learnedIngredientAliasesProvider);

      final scored = <({Recipe recipe, int focusHits, double ratio})>[];
      for (final recipe in combined) {
        final checks = IngredientMatcher.evaluateRecipe(
          recipeIngredients: recipe.ingredients,
          inventory: widget.allPantry,
          customGramsPerUnit: equivalences,
          learnedAliases: learnedAliases,
        );
        if (checks.isEmpty) continue;
        final available = checks
            .where((c) => c.availability == IngredientAvailability.available)
            .length;
        final ratio = available / checks.length;
        var focusHits = 0;
        for (final fn in focusNorms) {
          final hit = checks.any((c) {
            final reqNorm =
                IngredientMatcher.normalizeText(c.requirement.ingredientName);
            final matchNorm = c.pantryMatch != null
                ? IngredientMatcher.normalizeText(c.pantryMatch!.name)
                : '';
            return reqNorm.contains(fn) ||
                fn.contains(reqNorm) ||
                (matchNorm.isNotEmpty &&
                    (matchNorm.contains(fn) || fn.contains(matchNorm)));
          });
          if (hit) focusHits++;
        }
        if (focusHits > 0 || ratio >= 0.5) {
          scored.add((recipe: recipe, focusHits: focusHits, ratio: ratio));
        }
      }

      scored.sort((a, b) {
        final byFocus = b.focusHits.compareTo(a.focusHits);
        if (byFocus != 0) return byFocus;
        return b.ratio.compareTo(a.ratio);
      });

      if (!mounted) return;
      setState(() {
        _localRecipes = scored.take(4).map((e) => e.recipe).toList();
        _loadingLocal = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingLocal = false);
    }
  }

  Future<void> _fetchAiRecipes() async {
    setState(() {
      _loadingAi = true;
      _aiError = null;
    });
    try {
      final goal = ref.read(recipesProvider).activeGoal;
      final priorityNames = widget.focusItems
          .map((i) =>
              '${i.name} (${formatIngredientQty(i.quantity)} ${i.unit}${i.preparation.isNotEmpty ? ', ${i.preparation}' : ''})')
          .toList();
      final allNames = widget.allPantry.map((i) => i.name).toList();
      final generated =
          await ref.read(geminiProvider).suggestRescueRecipesStructuredGemini(
                priorityIngredients: priorityNames,
                allPantryNames: allNames,
                goal: goal,
                focusNote: widget.focusNote,
              );
      if (!mounted) return;
      setState(() {
        _aiRecipes = generated;
        _loadingAi = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _aiError = e.toString();
        _loadingAi = false;
      });
    }
  }

  Future<void> _saveRecipe(Recipe recipe) async {
    await RecipesTab.saveRecipeWithDuplicateCheckDialog(context, ref, recipe);
    if (!mounted) return;
    final exists = ref.read(recipesProvider).recipes.any(
          (r) =>
              r.id == recipe.id ||
              r.name.toLowerCase() == recipe.name.toLowerCase(),
        );
    if (exists) {
      setState(() => _savedIds.add(recipe.id));
    }
  }

  Future<void> _cookRecipe(Recipe recipe) async {
    final cooked = await confirmAndCookRecipe(
      context: context,
      recipe: recipe,
      scaledServings: recipe.servings > 0 ? recipe.servings : 1,
    );
    if (cooked && mounted) {
      Navigator.of(context).pop(false);
    }
  }

  void _openDetail(Recipe recipe) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => RecipeDetailSheet(recipe: recipe),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onSurface = theme.colorScheme.onSurface;
    final savedRecipes = ref.watch(recipesProvider).recipes;
    final savedNames = savedRecipes.map((r) => r.name.toLowerCase()).toSet();
    final equivalences = ref.watch(ingredientEquivalencesProvider);
    final learnedAliases = ref.watch(learnedIngredientAliasesProvider);

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.82,
      minChildSize: 0.55,
      maxChildSize: 0.95,
      builder: (ctx, scrollCtrl) => Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: onSurface.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
            child: Row(
              children: [
                const Icon(Icons.auto_awesome,
                    color: Color(0xFF00C896), size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    widget.title,
                    style: const TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: () => Navigator.of(context).pop(false),
                ),
              ],
            ),
          ),
          if (widget.focusItems.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final item in widget.focusItems.take(8))
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color:
                              const Color(0xFFFFB300).withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          item.name,
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFFFFB300),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          Expanded(
            child: ListView(
              controller: scrollCtrl,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
              children: [
                // ── Sección IA (estructurada) ───────────────────────────────
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        '✨ Sugerencias Chef IA (guardar o cocinar)',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF00C896),
                        ),
                      ),
                    ),
                    if (!_loadingAi)
                      TextButton.icon(
                        onPressed: _fetchAiRecipes,
                        icon: const Icon(Icons.refresh, size: 14),
                        label: const Text('Otras',
                            style: TextStyle(fontSize: 11.5)),
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                if (_loadingAi)
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: onSurface.withValues(alpha: 0.04),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      children: [
                        const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: Color(0xFF00C896),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Generando recetas con cantidades reales de tu despensa...',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: onSurface.withValues(alpha: 0.78),
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                else if (_aiRecipes.isNotEmpty)
                  for (final recipe in _aiRecipes)
                    _buildRecipeCard(
                      recipe: recipe,
                      isSaved: _savedIds.contains(recipe.id) ||
                          savedNames.contains(recipe.name.toLowerCase()),
                      equivalences: equivalences,
                      learnedAliases: learnedAliases,
                      badgeLabel: '✨ IA',
                    )
                else
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.orange.withValues(alpha: 0.09),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: Colors.orange.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.cloud_off,
                            size: 18, color: Colors.orange),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _aiError != null
                                ? 'Chef IA sin conexión ahora; puedes usar tus recetas compatibles abajo.'
                                : 'No llegaron ideas IA. Prueba reintentar o usa las opciones locales abajo.',
                            style: TextStyle(
                              fontSize: 12,
                              color: onSurface.withValues(alpha: 0.78),
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: _fetchAiRecipes,
                          child: const Text('Reintentar',
                              style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                  ),

                // ── Sección Recetario local / guardado (0s, offline) ───────
                const SizedBox(height: 16),
                const Text(
                  '📚 Compatibles ahora en tu recetario (0s)',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFFFF9800),
                  ),
                ),
                const SizedBox(height: 6),
                if (_loadingLocal)
                  const Padding(
                    padding: EdgeInsets.all(12),
                    child: Center(
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Color(0xFFFF9800),
                      ),
                    ),
                  )
                else if (_localRecipes.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      'No encontramos coincidencias exactas en el recetario local para estos ingredientes.',
                      style: TextStyle(
                        fontSize: 12,
                        color: onSurface.withValues(alpha: 0.6),
                      ),
                    ),
                  )
                else
                  for (final recipe in _localRecipes)
                    _buildRecipeCard(
                      recipe: recipe,
                      isSaved: _savedIds.contains(recipe.id) ||
                          savedNames.contains(recipe.name.toLowerCase()),
                      equivalences: equivalences,
                      learnedAliases: learnedAliases,
                      badgeLabel: '📚 Local',
                    ),

                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).pop(true),
                  icon: const Icon(Icons.lightbulb_outline,
                      size: 16, color: Color(0xFF00C896)),
                  label: const Text(
                    'Abrir Creador de Menú en Sugeridas',
                    style: TextStyle(color: Color(0xFF00C896)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRecipeCard({
    required Recipe recipe,
    required bool isSaved,
    required Map<String, double> equivalences,
    required Map<String, String> learnedAliases,
    required String badgeLabel,
  }) {
    final theme = Theme.of(context);
    final onSurface = theme.colorScheme.onSurface;
    final checks = IngredientMatcher.evaluateRecipe(
      recipeIngredients: recipe.ingredients,
      inventory: widget.allPantry,
      customGramsPerUnit: equivalences,
      learnedAliases: learnedAliases,
    );
    final availCount = checks
        .where((c) => c.availability == IngredientAvailability.available)
        .length;
    final pct =
        checks.isEmpty ? 100 : ((availCount / checks.length) * 100).round();
    final pctColor = pct >= 75
        ? const Color(0xFF00C896)
        : (pct >= 45 ? Colors.amber : Colors.orangeAccent);

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: onSurface.withValues(alpha: 0.08)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _openDetail(recipe),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: pctColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '$pct% listo',
                      style: TextStyle(
                        color: pctColor,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    badgeLabel,
                    style: TextStyle(
                      fontSize: 11,
                      color: onSurface.withValues(alpha: 0.58),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '⏱ ${recipe.durationMinutes} min${recipe.caloriasAproximadas != null ? ' · ~${recipe.caloriasAproximadas} kcal' : ''}',
                    style: TextStyle(
                      fontSize: 11,
                      color: onSurface.withValues(alpha: 0.6),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                recipe.name,
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (recipe.description.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  recipe.description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: onSurface.withValues(alpha: 0.68),
                  ),
                ),
              ],
              if (recipe.ingredients.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  'Ingredientes ($availCount/${recipe.ingredients.length} en despensa): ${recipe.ingredients.take(5).map((i) => i.ingredientName).join(', ')}${recipe.ingredients.length > 5 ? '...' : ''}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: onSurface.withValues(alpha: 0.58),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: () => _openDetail(recipe),
                    icon: const Icon(Icons.visibility_outlined, size: 15),
                    label: const Text('Ver', style: TextStyle(fontSize: 12)),
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                    ),
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton.icon(
                    onPressed: isSaved ? null : () => _saveRecipe(recipe),
                    icon: Icon(
                      isSaved
                          ? Icons.check_circle
                          : Icons.bookmark_add_outlined,
                      size: 15,
                      color: const Color(0xFF00C896),
                    ),
                    label: Text(
                      isSaved ? 'Guardada' : 'Guardar',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF00C896),
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(
                        color: const Color(0xFF00C896).withValues(alpha: 0.5),
                      ),
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                    ),
                  ),
                  const Spacer(),
                  FilledButton.icon(
                    onPressed: () => _cookRecipe(recipe),
                    icon: const Icon(Icons.local_fire_department_rounded,
                        size: 16),
                    label:
                        const Text('Cocinar', style: TextStyle(fontSize: 12)),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFFF9800),
                      foregroundColor: Colors.black,
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 6),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

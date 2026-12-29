import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:core/core.dart';
import 'package:data/data.dart';
import 'package:domain/domain.dart';
import 'package:uuid/uuid.dart';
import '../providers/cocina_providers.dart';

/// Clasifica un ítem de la lista de compras por pasillo de supermercado,
/// apoyándose en `IngredientDetector` para evitar ítems huérfanos en "Otros".
String classifyShoppingAisle(String name) {
  final lower = IngredientMatcher.normalizeText(name);
  const keywordAisles = {
    'pollo': '🥩 Proteínas y Carnes',
    'carne': '🥩 Proteínas y Carnes',
    'res': '🥩 Proteínas y Carnes',
    'cerdo': '🥩 Proteínas y Carnes',
    'pescado': '🥩 Proteínas y Carnes',
    'atun': '🥩 Proteínas y Carnes',
    'huevo': '🥩 Proteínas y Carnes',
    'jamon': '🥩 Proteínas y Carnes',
    'pavo': '🥩 Proteínas y Carnes',
    'leche': '🧀 Lácteos',
    'queso': '🧀 Lácteos',
    'crema': '🧀 Lácteos',
    'yogur': '🧀 Lácteos',
    'mantequilla': '🧀 Lácteos',
    'cebolla': '🥬 Verduras y Frutas',
    'ajo': '🥬 Verduras y Frutas',
    'tomate': '🥬 Verduras y Frutas',
    'papa': '🥬 Verduras y Frutas',
    'camote': '🥬 Verduras y Frutas',
    'yuca': '🥬 Verduras y Frutas',
    'zanahoria': '🥬 Verduras y Frutas',
    'limon': '🥬 Verduras y Frutas',
    'palta': '🥬 Verduras y Frutas',
    'platano': '🥬 Verduras y Frutas',
    'manzana': '🥬 Verduras y Frutas',
    'fresa': '🥬 Verduras y Frutas',
    'espinaca': '🥬 Verduras y Frutas',
    'lechuga': '🥬 Verduras y Frutas',
    'pimiento': '🥬 Verduras y Frutas',
    'brocoli': '🥬 Verduras y Frutas',
    'perejil': '🥬 Verduras y Frutas',
    'culantro': '🥬 Verduras y Frutas',
    'cilantro': '🥬 Verduras y Frutas',
    'arroz': '🌾 Granos, Menestras y Pan',
    'avena': '🌾 Granos, Menestras y Pan',
    'lenteja': '🌾 Granos, Menestras y Pan',
    'menestra': '🌾 Granos, Menestras y Pan',
    'frijol': '🌾 Granos, Menestras y Pan',
    'frejol': '🌾 Granos, Menestras y Pan',
    'garbanzo': '🌾 Granos, Menestras y Pan',
    'quinua': '🌾 Granos, Menestras y Pan',
    'harina': '🌾 Granos, Menestras y Pan',
    'fideo': '🌾 Granos, Menestras y Pan',
    'tallarin': '🌾 Granos, Menestras y Pan',
    'pasta': '🌾 Granos, Menestras y Pan',
    'pan': '🌾 Granos, Menestras y Pan',
    'azucar': '🌾 Granos, Menestras y Pan',
    'aceite': '🧂 Condimentos y Aceites',
    'sal': '🧂 Condimentos y Aceites',
    'pimienta': '🧂 Condimentos y Aceites',
    'comino': '🧂 Condimentos y Aceites',
    'oregano': '🧂 Condimentos y Aceites',
    'aji': '🧂 Condimentos y Aceites',
    'ketchup': '🥫 Salsas y Envasados',
    'mayonesa': '🥫 Salsas y Envasados',
    'mostaza': '🥫 Salsas y Envasados',
    'soya': '🥫 Salsas y Envasados',
    'sillao': '🥫 Salsas y Envasados',
    'vinagre': '🥫 Salsas y Envasados',
    'agua': '🥤 Bebidas',
    'jugo': '🥤 Bebidas',
    'gaseosa': '🥤 Bebidas',
    'refresco': '🥤 Bebidas',
  };

  for (final entry in keywordAisles.entries) {
    if (lower.contains(entry.key)) return entry.value;
  }

  final detected = IngredientDetector.detect(name).primaryCategory ?? '';
  if (detected.contains('Proteín') || detected.contains('Carne')) {
    return '🥩 Proteínas y Carnes';
  }
  if (detected.contains('Lácteo')) return '🧀 Lácteos';
  if (detected.contains('Verdura') ||
      detected.contains('Fruta') ||
      detected.contains('Tubérculo')) {
    return '🥬 Verduras y Frutas';
  }
  if (detected.contains('Cereal') ||
      detected.contains('Legumbre') ||
      detected.contains('Harina')) {
    return '🌾 Granos, Menestras y Pan';
  }
  if (detected.contains('Condimento') || detected.contains('Aceite')) {
    return '🧂 Condimentos y Aceites';
  }
  if (detected.contains('Salsa')) return '🥫 Salsas y Envasados';
  return '🛒 Otros';
}

class ShoppingTab extends ConsumerStatefulWidget {
  const ShoppingTab({super.key});

  @override
  ConsumerState<ShoppingTab> createState() => _ShoppingTabState();
}

class _ShoppingTabState extends ConsumerState<ShoppingTab> {
  bool _supermarketMode = false;
  String? _selectedAisle;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(recipesProvider);
    final items = state.shoppingList;
    final notifier = ref.read(recipesProvider.notifier);
    final catalogState = ref.watch(ingredientPriceCatalogProvider);
    final walletSummary = ref.watch(walletSummaryProvider).asData?.value;

    final pendingItems = items.where((i) => !i.bought).toList();
    final boughtItems = items.where((i) => i.bought).toList();
    final budgetEstimate = IngredientPriceService.estimateList(
      catalog: catalogState.catalog,
      items: pendingItems.map(
        (i) => (name: i.name, quantity: i.quantity, unit: i.unit),
      ),
      defaultCurrency: walletSummary?.currency ?? 'PEN',
    );
    double? monthlyFoodSpent;
    if (walletSummary != null) {
      for (final cat in walletSummary.byCategory) {
        final lower = cat.name.toLowerCase();
        if (lower.contains('aliment') ||
            lower.contains('comida') ||
            lower.contains('supermerc') ||
            lower.contains('mercado') ||
            lower.contains('despensa')) {
          monthlyFoodSpent = (monthlyFoodSpent ?? 0.0) + cat.amount;
        }
      }
    }

    // Group pending items by supermarket aisle
    final grouped = _groupByCategory(items);
    final aisles = grouped.keys.toList();
    final activeAisle =
        (_selectedAisle != null && grouped.containsKey(_selectedAisle))
            ? _selectedAisle
            : null;
    final visibleGroups = activeAisle == null
        ? grouped.entries
        : grouped.entries.where((e) => e.key == activeAisle);
    final progress = items.isEmpty ? 0.0 : boughtItems.length / items.length;

    return Stack(
      children: [
        items.isEmpty
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.shopping_cart_outlined,
                        size: 64,
                        color: Theme.of(context)
                            .colorScheme
                            .onSurface
                            .withValues(alpha: 0.18)),
                    const SizedBox(height: 12),
                    Text('Lista de compras vacía',
                        style: TextStyle(
                            color: Theme.of(context)
                                .colorScheme
                                .onSurface
                                .withValues(alpha: 0.45),
                            fontSize: 17)),
                    const SizedBox(height: 6),
                    Text(
                      'Genera una lista desde tus recetas favoritas\nen la pestaña de Sugerencias.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          color: Theme.of(context)
                              .colorScheme
                              .onSurface
                              .withValues(alpha: 0.35),
                          fontSize: 13),
                    ),
                  ],
                ),
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 280),
                children: [
                  // Summary card
                  _SummaryCard(
                    total: items.length,
                    bought: boughtItems.length,
                    estimate: budgetEstimate,
                    monthlyFoodSpent: monthlyFoodSpent,
                    onShare: () => _shareList(context, items),
                    onClearAll: () => _confirmClearAll(context, ref),
                  ),
                  const SizedBox(height: 10),
                  // Barra de Modo Supermercado + progreso en carrito
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: _supermarketMode
                          ? const Color(0xFF00C896).withValues(alpha: 0.12)
                          : Theme.of(context).cardColor,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _supermarketMode
                            ? const Color(0xFF00C896).withValues(alpha: 0.45)
                            : Theme.of(context)
                                .colorScheme
                                .onSurface
                                .withValues(alpha: 0.08),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Text('🛒', style: TextStyle(fontSize: 18)),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Modo Supermercado',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13,
                                    ),
                                  ),
                                  Text(
                                    '${boughtItems.length}/${items.length} en carrito · ${pendingItems.length} por recoger',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurface
                                          .withValues(alpha: 0.6),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Switch.adaptive(
                              value: _supermarketMode,
                              activeTrackColor: const Color(0xFF00C896),
                              onChanged: (v) => setState(() {
                                _supermarketMode = v;
                                if (!v) _selectedAisle = null;
                              }),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: LinearProgressIndicator(
                            value: progress,
                            minHeight: 6,
                            backgroundColor: Theme.of(context)
                                .colorScheme
                                .onSurface
                                .withValues(alpha: 0.1),
                            valueColor: const AlwaysStoppedAnimation(
                              Color(0xFF00C896),
                            ),
                          ),
                        ),
                        if (_supermarketMode && aisles.length > 1) ...[
                          const SizedBox(height: 8),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: ChoiceChip(
                                    label: const Text('Todos',
                                        style: TextStyle(fontSize: 11.5)),
                                    selected: activeAisle == null,
                                    visualDensity: VisualDensity.compact,
                                    onSelected: (_) =>
                                        setState(() => _selectedAisle = null),
                                  ),
                                ),
                                for (final aisle in aisles)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: ChoiceChip(
                                      label: Text(
                                        '$aisle (${grouped[aisle]!.length})',
                                        style: const TextStyle(fontSize: 11.5),
                                      ),
                                      selected: activeAisle == aisle,
                                      visualDensity: VisualDensity.compact,
                                      onSelected: (_) => setState(
                                          () => _selectedAisle = aisle),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                        if (boughtItems.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              onPressed: () => _bulkAddToPantry(context, ref),
                              icon: const Icon(Icons.kitchen, size: 17),
                              label: Text(
                                '✅ Pasar ${boughtItems.length} comprado(s) a Despensa',
                                style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700),
                              ),
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF00C896),
                                foregroundColor: Colors.black,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 9),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  // Grouped items by aisle
                  ...visibleGroups.map((entry) {
                    final category = entry.key;
                    final categoryItems = entry.value;
                    return _CategorySection(
                      category: category,
                      items: categoryItems,
                      catalog: catalogState.catalog,
                      onToggle: (item) => notifier.toggleShoppingItem(item.id),
                      onDelete: (item) => notifier.deleteShoppingItem(item.id),
                      onAddToPantry: (item) => _addToPantry(context, ref, item),
                    );
                  }),
                  // Add manual item button
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () => _showAddManualItemDialog(context, ref),
                      icon: const Icon(Icons.add, color: Color(0xFF00C896)),
                      label: const Text('Agregar item manual',
                          style: TextStyle(color: Color(0xFF00C896))),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: Color(0xFF00C896)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),
                  // Bought items section
                  if (items.where((i) => i.bought).isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Text('✅ Ya comprado',
                          style: TextStyle(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurface
                                  .withValues(alpha: 0.45),
                              fontWeight: FontWeight.w700,
                              fontSize: 13)),
                    ),
                    // Bulk add button
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: () => _bulkAddToPantry(context, ref),
                        icon: const Icon(Icons.kitchen, size: 18),
                        label: const Text('Mover comprados a despensa',
                            style: TextStyle(fontSize: 12)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFFF9800),
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    ...items.where((i) => i.bought).map((item) =>
                        _BoughtItemTile(
                          item: item,
                          onToggle: () => notifier.toggleShoppingItem(item.id),
                          onDelete: () => notifier.deleteShoppingItem(item.id),
                        )),
                  ],
                  const SizedBox(height: 100),
                ],
              ),
        // FABs
        Positioned(
          right: 16,
          bottom: 80,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (items.isNotEmpty) ...[
                FloatingActionButton(
                  heroTag: 'share_shopping',
                  backgroundColor: const Color(0xFF15803D),
                  foregroundColor: Colors.white,
                  mini: true,
                  onPressed: () => _shareList(context, items),
                  child: const Icon(Icons.share),
                ),
                const SizedBox(height: 12),
                FloatingActionButton(
                  heroTag: 'clear_shopping',
                  backgroundColor: const Color(0xFFB91C1C),
                  foregroundColor: Colors.white,
                  mini: true,
                  onPressed: () => _confirmClearAll(context, ref),
                  child: const Icon(Icons.delete_sweep),
                ),
                const SizedBox(height: 12),
              ],
              FloatingActionButton.extended(
                heroTag: 'gen_shopping',
                backgroundColor: Theme.of(context).colorScheme.primary,
                foregroundColor: Theme.of(context).colorScheme.onPrimary,
                icon: const Icon(Icons.auto_awesome),
                label: const Text('Generar lista',
                    style: TextStyle(fontWeight: FontWeight.w700)),
                onPressed: () {
                  final recipesToUse = state.suggestions.isNotEmpty
                      ? state.suggestions
                      : state.recipes;

                  if (recipesToUse.isEmpty) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                            'No hay recetas disponibles. Agrega recetas primero.'),
                        backgroundColor: Colors.orange,
                        duration: Duration(milliseconds: 1000),
                      ),
                    );
                    return;
                  }

                  notifier.generateShoppingList(recipesToUse);
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Map<String, List<ShoppingItem>> _groupByCategory(List<ShoppingItem> items) {
    final grouped = <String, List<ShoppingItem>>{};
    for (final item in items) {
      if (item.bought) continue;
      final aisle = classifyShoppingAisle(item.name);
      grouped.putIfAbsent(aisle, () => []).add(item);
    }
    return grouped;
  }

  Future<void> _shareList(
      BuildContext context, List<ShoppingItem> items) async {
    final pending = items.where((i) => !i.bought).toList();
    if (pending.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No hay items pendientes para compartir')),
      );
      return;
    }

    // Group by category for sharing
    final grouped = <String, List<ShoppingItem>>{};
    for (final item in pending) {
      final category = _guessCategory(item.name);
      if (!grouped.containsKey(category)) grouped[category] = [];
      grouped[category]!.add(item);
    }

    final buffer = StringBuffer();
    buffer.writeln('🛒 *Lista de Compras - MyLifeOS*');
    buffer.writeln('📅 ${DateTime.now().toString().split(' ')[0]}');
    buffer.writeln('');
    for (final entry in grouped.entries) {
      buffer.writeln('📦 ${entry.key.toUpperCase()}');
      for (final item in entry.value) {
        final check = item.bought ? '✅' : '☐';
        buffer.writeln('  $check ${item.name} (${item.quantity} ${item.unit})');
      }
      buffer.writeln('');
    }
    buffer.writeln('📊 Total: ${pending.length} productos');
    buffer.writeln('📱 Generado por MyLifeOS');

    final text = buffer.toString();

    // Show sharing options dialog
    if (context.mounted) {
      _showShareOptionsDialog(context, text);
    }
  }

  Future<void> _showShareOptionsDialog(
      BuildContext context, String text) async {
    await showDialog(
      context: context,
      builder: (ctx) {
        final onSurface = Theme.of(ctx).colorScheme.onSurface;
        return AlertDialog(
          backgroundColor: Theme.of(ctx).cardColor,
          title: Text('📤 Compartir lista',
              style: TextStyle(color: onSurface)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '¿Cómo quieres compartir tu lista?',
                style: TextStyle(color: onSurface.withValues(alpha: 0.72)),
              ),
              const SizedBox(height: 16),
              // WhatsApp button
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _shareToWhatsApp(context, text);
                  },
                  icon: const Icon(Icons.share, color: Colors.white),
                  label: const Text('Compartir por WhatsApp',
                      style: TextStyle(color: Colors.white)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF25D366),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              // Copy to clipboard button
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _copyToClipboard(context, text);
                  },
                  icon: const Icon(Icons.copy, color: Color(0xFF00C896)),
                  label: const Text('Copiar al portapapeles',
                      style: TextStyle(color: Color(0xFF00C896))),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: Color(0xFF00C896)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('Cancelar',
                  style: TextStyle(color: onSurface.withValues(alpha: 0.55))),
            ),
          ],
        );
      },
    );
  }

  Future<void> _shareToWhatsApp(BuildContext context, String text) async {
    // Copy to clipboard first
    await Clipboard.setData(ClipboardData(text: text));

    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            '📋 Lista copiada. Abre WhatsApp y pega la lista.',
          ),
          backgroundColor: const Color(0xFF25D366),
          duration: const Duration(milliseconds: 1000),
          action: SnackBarAction(
            label: 'OK',
            textColor: Colors.white,
            onPressed: () {},
          ),
        ),
      );
    }
  }

  Future<void> _copyToClipboard(BuildContext context, String text) async {
    await Clipboard.setData(ClipboardData(text: text));

    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('📋 Lista copiada al portapapeles'),
          backgroundColor: Color(0xFF00E676),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  Future<void> _addToPantry(
      BuildContext context, WidgetRef ref, ShoppingItem item) async {
    final pantryNotifier = ref.read(inventoryProvider.notifier);

    try {
      final detected = IngredientDetector.detect(item.name);
      final isReady = detected.suggestedPreparation == 'cocido / listo';
      await pantryNotifier.add(InventoryIngredient(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        name: item.name,
        primaryCategory: detected.primaryCategory ?? _guessCategory(item.name),
        subCategory: detected.subCategory,
        preparation: detected.suggestedPreparation ?? '',
        quantity: item.quantity,
        unit: item.unit,
        storageArea: isReady ? 'Refrigerador' : null,
        expirationDate:
            isReady ? DateTime.now().add(const Duration(days: 3)) : null,
      ));

      // Remove from shopping list
      await ref.read(recipesProvider.notifier).deleteShoppingItem(item.id);

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('✅ ${item.name} añadido a la despensa'),
            backgroundColor: const Color(0xFF00E676),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('❌ Error al añadir a despensa: $e'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    }
  }

  String _guessCategory(String name) {
    final lower = name.toLowerCase();
    if (lower.contains('pollo') ||
        lower.contains('carne') ||
        lower.contains('pescado')) {
      return 'Proteínas animales';
    }
    if (lower.contains('leche') ||
        lower.contains('queso') ||
        lower.contains('yogur')) {
      return 'Lácteos';
    }
    if (lower.contains('cebolla') ||
        lower.contains('tomate') ||
        lower.contains('papa')) {
      return 'Verduras';
    }
    if (lower.contains('arroz') ||
        lower.contains('harina') ||
        lower.contains('fideo')) {
      return 'Cereales y granos';
    }
    if (lower.contains('aceite') ||
        lower.contains('sal') ||
        lower.contains('pimienta')) {
      return 'Condimentos y especias';
    }
    return 'Otros';
  }

  Future<void> _confirmClearAll(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final onSurface = Theme.of(ctx).colorScheme.onSurface;
        return AlertDialog(
          backgroundColor: Theme.of(ctx).cardColor,
          title: Text('🗑️ Limpiar lista completa',
              style: TextStyle(color: onSurface)),
          content: Text(
            '¿Estás seguro de que quieres eliminar TODOS los items de la lista de compras?',
            style: TextStyle(color: onSurface.withValues(alpha: 0.72)),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text('Cancelar',
                  style: TextStyle(color: onSurface.withValues(alpha: 0.55))),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFFF5252)),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Eliminar todo',
                  style: TextStyle(color: Colors.white)),
            ),
          ],
        );
      },
    );

    if (confirmed == true && context.mounted) {
      await ref.read(recipesProvider.notifier).clearAllShoppingList();
    }
  }

  Future<void> _bulkAddToPantry(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final onSurface = Theme.of(ctx).colorScheme.onSurface;
        return AlertDialog(
          backgroundColor: Theme.of(ctx).cardColor,
          title: Text('🥦 Mover a despensa',
              style: TextStyle(color: onSurface)),
          content: Text(
              '¿Deseas mover todos los items comprados a tu despensa?',
              style: TextStyle(color: onSurface.withValues(alpha: 0.72))),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancelar')),
            ElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Mover')),
          ],
        );
      },
    );

    if (confirmed == true) {
      if (!context.mounted) return;
      final bought = ref
          .read(recipesProvider)
          .shoppingList
          .where((i) => i.bought)
          .toList();
      if (bought.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No hay items comprados para mover.')),
        );
        return;
      }
      try {
        await ref
            .read(inventoryProvider.notifier)
            .bulkAddBoughtToPantry(bought);
        await ref.read(recipesProvider.notifier).clearBoughtShoppingItems();
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
                content: Text('✅ Items movidos a despensa'),
                backgroundColor: Color(0xFF00E676)),
          );
          await _offerLogExpenseToWalletAI(context, ref, bought);
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
                content: Text('Error al mover items: $e'),
                backgroundColor: Colors.redAccent),
          );
        }
      }
    }
  }

  Future<void> _offerLogExpenseToWalletAI(
    BuildContext context,
    WidgetRef ref,
    List<ShoppingItem> bought,
  ) async {
    final amountCtrl = TextEditingController();
    final descCtrl = TextEditingController(
      text: 'Compra despensa (${bought.length} items)',
    );
    final itemPriceCtrls = <String, TextEditingController>{
      if (bought.length > 1 && bought.length <= 6)
        for (final item in bought) item.id: TextEditingController(),
    };

    void syncTotalFromItems() {
      if (itemPriceCtrls.isEmpty) return;
      double sum = 0.0;
      for (final ctrl in itemPriceCtrls.values) {
        sum += double.tryParse(ctrl.text.trim().replaceAll(',', '.')) ?? 0.0;
      }
      if (sum > 0) {
        amountCtrl.text = sum.toStringAsFixed(2);
      }
    }

    try {
      final signedIn = await WalletCloudService.isSignedIn();
      if (!context.mounted) return;

      final action = await showDialog<String>(
        context: context,
        builder: (ctx) {
          final onSurface = Theme.of(ctx).colorScheme.onSurface;
          return AlertDialog(
            backgroundColor: Theme.of(ctx).cardColor,
            title: Text('💸 ¿Registrar gasto en WalletAI?',
                style: TextStyle(color: onSurface, fontSize: 17)),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Moviste ${bought.length} productos a tu despensa. Ingresa el total pagado si deseas enviarlo a WalletAI:',
                    style: TextStyle(
                        color: onSurface.withValues(alpha: 0.72), fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: amountCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    style: TextStyle(color: onSurface),
                    decoration: const InputDecoration(
                      labelText: 'Monto total (PEN)',
                      hintText: 'Ej: 45.50',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: descCtrl,
                    style: TextStyle(color: onSurface),
                    decoration: const InputDecoration(
                      labelText: 'Descripción',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  if (itemPriceCtrls.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Precios por producto (opcional, mejora estimados):',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: onSurface.withValues(alpha: 0.65),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    for (final item in bought)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${item.name} (${item.quantity} ${item.unit})',
                                style: TextStyle(
                                    fontSize: 12, color: onSurface),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 8),
                            SizedBox(
                              width: 82,
                              child: TextField(
                                controller: itemPriceCtrls[item.id],
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                        decimal: true),
                                style:
                                    TextStyle(color: onSurface, fontSize: 12),
                                decoration: const InputDecoration(
                                  hintText: 'S/ 0.00',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                  contentPadding: EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 6),
                                ),
                                onChanged: (_) => syncTotalFromItems(),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, 'skip'),
                child: const Text('Omitir'),
              ),
              if (signedIn)
                ElevatedButton(
                  onPressed: () => Navigator.pop(ctx, 'cloud'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF00C896),
                    foregroundColor: Colors.black,
                  ),
                  child: const Text('Enviar en la nube'),
                )
              else
                ElevatedButton(
                  onPressed: () => Navigator.pop(ctx, 'deeplink'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF00C896),
                    foregroundColor: Colors.black,
                  ),
                  child: const Text('Abrir WalletAI'),
                ),
            ],
          );
        },
      );

      final amount =
          double.tryParse(amountCtrl.text.trim().replaceAll(',', '.')) ?? 0.0;
      final description = descCtrl.text.trim().isEmpty
          ? 'Compra despensa (${bought.length} items)'
          : descCtrl.text.trim();

      if (action == 'cloud' || action == 'deeplink') {
        final priceNotifier =
            ref.read(ingredientPriceCatalogProvider.notifier);
        if (bought.length == 1 && amount > 0) {
          final only = bought.first;
          await priceNotifier.recordPurchase(
            name: only.name,
            quantity: only.quantity,
            unit: only.unit,
            totalPrice: amount,
            source: 'shopping_list',
          );
        } else {
          for (final item in bought) {
            final ctrl = itemPriceCtrls[item.id];
            if (ctrl == null) continue;
            final p = double.tryParse(
                    ctrl.text.trim().replaceAll(',', '.')) ??
                0.0;
            if (p > 0) {
              await priceNotifier.recordPurchase(
                name: item.name,
                quantity: item.quantity,
                unit: item.unit,
                totalPrice: p,
                source: 'shopping_list',
              );
            }
          }
        }
      }

      if (action == 'cloud') {
        if (amount <= 0) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content:
                    Text('Ingresa un monto mayor a 0 para enviarlo a WalletAI'),
                backgroundColor: Colors.orangeAccent,
              ),
            );
          }
          return;
        }
        final res = await WalletCloudService.sendPendingTransaction(
          amount: amount,
          description: description,
          categoryHint: 'Alimentación',
          items: bought.map((e) {
            final ctrl = itemPriceCtrls[e.id];
            final itemPrice = ctrl != null
                ? double.tryParse(ctrl.text.trim().replaceAll(',', '.'))
                : (bought.length == 1 ? amount : null);
            return {
              'name': e.name,
              'quantity': e.quantity,
              'unit': e.unit,
              if (itemPrice != null && itemPrice > 0) 'price': itemPrice,
            };
          }).toList(),
        );
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(res.message),
              backgroundColor:
                  res.success ? const Color(0xFF00C896) : Colors.redAccent,
            ),
          );
        }
      } else if (action == 'deeplink') {
        await WalletAICommunicationService.openQuickExpense(
          amount: amount > 0 ? amount : 0,
          description: description,
        );
      }
    } finally {
      amountCtrl.dispose();
      descCtrl.dispose();
      for (final c in itemPriceCtrls.values) {
        c.dispose();
      }
    }
  }

  Future<void> _showAddManualItemDialog(
      BuildContext context, WidgetRef ref) async {
    final nameCtrl = TextEditingController();
    final qtyCtrl = TextEditingController(text: '1');
    String selectedUnit = 'unidades';

    final units = [
      'unidades',
      'paquete',
      'botella',
      'lata',
      'frasco',
      'kilos',
      'gramos',
      'litros'
    ];

    try {
      await showDialog(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDialogState) {
            final onSurface = Theme.of(ctx).colorScheme.onSurface;
            return AlertDialog(
              backgroundColor: Theme.of(ctx).cardColor,
              title: Text('🛒 Agregar item manual',
                  style: TextStyle(color: onSurface)),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtrl,
                    autofocus: true,
                    style: TextStyle(color: onSurface),
                    decoration: InputDecoration(
                      labelText: 'Nombre del producto',
                      hintText: 'Ej: Arroz, Leche, Aceite...',
                      labelStyle:
                          TextStyle(color: onSurface.withValues(alpha: 0.6)),
                      hintStyle:
                          TextStyle(color: onSurface.withValues(alpha: 0.4)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: qtyCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          style: TextStyle(color: onSurface),
                          decoration: InputDecoration(
                            labelText: 'Cantidad',
                            labelStyle: TextStyle(
                                color: onSurface.withValues(alpha: 0.6)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 3,
                        child: DropdownButtonFormField<String>(
                          initialValue: selectedUnit,
                          dropdownColor: Theme.of(ctx).cardColor,
                          items: units.map((u) {
                            return DropdownMenuItem(
                              value: u,
                              child:
                                  Text(u, style: TextStyle(color: onSurface)),
                            );
                          }).toList(),
                          onChanged: (val) {
                            if (val != null) {
                              setDialogState(() => selectedUnit = val);
                            }
                          },
                          decoration: InputDecoration(
                            labelText: 'Unidad',
                            labelStyle: TextStyle(
                                color: onSurface.withValues(alpha: 0.6)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text('Cancelar',
                      style:
                          TextStyle(color: onSurface.withValues(alpha: 0.55))),
                ),
                ElevatedButton(
                  onPressed: () {
                    final name = nameCtrl.text.trim();
                    final qty = double.tryParse(
                        qtyCtrl.text.trim().replaceAll(',', '.'));
                    if (name.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Ingresa el nombre del producto'),
                          backgroundColor: Colors.orangeAccent,
                        ),
                      );
                      return;
                    }
                    if (qty == null || qty <= 0) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('La cantidad debe ser mayor a 0'),
                          backgroundColor: Colors.orangeAccent,
                        ),
                      );
                      return;
                    }
                    ref.read(recipesProvider.notifier).addShoppingItem(
                          ShoppingItem(
                            id: const Uuid().v4(),
                            name: name,
                            quantity: qty,
                            unit: selectedUnit,
                            bought: false,
                            createdAt: DateTime.now(),
                          ),
                        );
                    Navigator.pop(ctx);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('🛒 "$name" añadido a la lista'),
                        backgroundColor: const Color(0xFF00E676),
                      ),
                    );
                  },
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF00C896)),
                  child: const Text('Agregar'),
                ),
              ],
            );
          },
        ),
      );
    } finally {
      nameCtrl.dispose();
      qtyCtrl.dispose();
    }
  }
}

// ── Summary Card ─────────────────────────────────────────────────────────────

class _SummaryCard extends StatelessWidget {
  final int total;
  final int bought;
  final GroceryBudgetEstimate estimate;
  final double? monthlyFoodSpent;
  final VoidCallback onShare;
  final VoidCallback onClearAll;

  const _SummaryCard({
    required this.total,
    required this.bought,
    required this.estimate,
    this.monthlyFoodSpent,
    required this.onShare,
    required this.onClearAll,
  });

  @override
  Widget build(BuildContext context) {
    final pending = total - bought;
    final progress = total > 0 ? bought / total : 0.0;

    final theme = Theme.of(context);
    final onSurface = theme.colorScheme.onSurface;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF00C896).withAlpha(40)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$pending por comprar',
                      style: TextStyle(
                          color: onSurface,
                          fontWeight: FontWeight.w700,
                          fontSize: 16),
                    ),
                    Text(
                      '$bought de $total comprados',
                      style: TextStyle(
                          color: onSurface.withValues(alpha: 0.58),
                          fontSize: 12),
                    ),
                  ],
                ),
              ),
              Row(
                children: [
                  IconButton(
                    onPressed: onShare,
                    icon: const Icon(Icons.share,
                        color: Color(0xFF25D366), size: 20),
                    tooltip: 'Compartir lista',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    onPressed: onClearAll,
                    icon: const Icon(Icons.delete_forever,
                        color: Color(0xFFFF5252), size: 20),
                    tooltip: 'Limpiar todo',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 8,
              backgroundColor: onSurface.withValues(alpha: 0.1),
              valueColor:
                  const AlwaysStoppedAnimation<Color>(Color(0xFF00C896)),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${(progress * 100).toInt()}% completado',
            style: TextStyle(
                color: onSurface.withValues(alpha: 0.58), fontSize: 11),
          ),
          if (estimate.pricedCount > 0 || monthlyFoodSpent != null) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFF00C896).withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (estimate.pricedCount > 0)
                    Text(
                      '💰 Presupuesto aprox. pendiente: ${estimate.currency} ${estimate.totalEstimated.toStringAsFixed(2)} (${estimate.pricedCount}/${estimate.totalCount} con precio)',
                      style: TextStyle(
                        color: onSurface,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  if (monthlyFoodSpent != null)
                    Text(
                      '📊 Gastado este mes en alimentación (WalletAI): ${estimate.currency} ${monthlyFoodSpent!.toStringAsFixed(2)}',
                      style: TextStyle(
                        color: onSurface.withValues(alpha: 0.65),
                        fontSize: 11,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ── Category Section ─────────────────────────────────────────────────────────

class _CategorySection extends StatelessWidget {
  final String category;
  final List<ShoppingItem> items;
  final Map<String, IngredientPriceEntry> catalog;
  final Function(ShoppingItem) onToggle;
  final Function(ShoppingItem) onDelete;
  final Function(ShoppingItem) onAddToPantry;

  const _CategorySection({
    required this.category,
    required this.items,
    required this.catalog,
    required this.onToggle,
    required this.onDelete,
    required this.onAddToPantry,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(
            category,
            style: const TextStyle(
                color: Color(0xFFFF9800),
                fontWeight: FontWeight.w700,
                fontSize: 13),
          ),
        ),
        ...items.map((item) => _ShoppingTile(
              item: item,
              estimate: IngredientPriceService.estimateItem(
                catalog: catalog,
                name: item.name,
                quantity: item.quantity,
                unit: item.unit,
              ),
              onToggle: () => onToggle(item),
              onDelete: () => onDelete(item),
              onAddToPantry: () => onAddToPantry(item),
            )),
      ],
    );
  }
}

// ── Shopping Tile ────────────────────────────────────────────────────────────

class _ShoppingTile extends StatelessWidget {
  final ShoppingItem item;
  final ({double estimatedPrice, String currency, IngredientPriceEntry entry})?
      estimate;
  final VoidCallback onToggle;
  final VoidCallback onDelete;
  final VoidCallback onAddToPantry;

  const _ShoppingTile({
    required this.item,
    this.estimate,
    required this.onToggle,
    required this.onDelete,
    required this.onAddToPantry,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final onSurface = theme.colorScheme.onSurface;
    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      decoration: BoxDecoration(
        color: item.bought
            ? (isDark
                ? const Color(0xFF1A2E22)
                : const Color(0xFF66BB6A).withValues(alpha: 0.1))
            : theme.cardColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: item.bought
              ? const Color(0xFF66BB6A).withAlpha(60)
              : const Color(0xFF00C896).withAlpha(40),
        ),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        leading: Checkbox(
          value: item.bought,
          onChanged: (_) => onToggle(),
          activeColor: const Color(0xFF00C896),
        ),
        title: Text(
          item.name,
          style: TextStyle(
            color: item.bought ? onSurface.withValues(alpha: 0.42) : onSurface,
            decoration: item.bought ? TextDecoration.lineThrough : null,
            fontWeight: FontWeight.w600,
            fontSize: 14,
          ),
        ),
        subtitle: Row(
          children: [
            Text(
              '${item.quantity} ${item.unit}',
              style: TextStyle(
                color: item.bought
                    ? onSurface.withValues(alpha: 0.3)
                    : onSurface.withValues(alpha: 0.6),
                fontSize: 12,
              ),
            ),
            if (estimate != null) ...[
              const SizedBox(width: 8),
              Text(
                '≈ ${estimate!.currency} ${estimate!.estimatedPrice.toStringAsFixed(2)}',
                style: const TextStyle(
                  color: Color(0xFF00C896),
                  fontWeight: FontWeight.w700,
                  fontSize: 11.5,
                ),
              ),
            ],
          ],
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              onPressed: onAddToPantry,
              icon:
                  const Icon(Icons.kitchen, size: 20, color: Color(0xFF00F0FF)),
              tooltip: 'Añadir a despensa',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
            ),
            const SizedBox(width: 4),
            IconButton(
              onPressed: onDelete,
              icon: const Icon(Icons.delete_outline,
                  size: 20, color: Color(0xFFFF5252)),
              tooltip: 'Eliminar',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
            ),
          ],
        ),
        onTap: onToggle,
      ),
    );
  }
}

// ── Bought Item Tile ─────────────────────────────────────────────────────────

class _BoughtItemTile extends StatelessWidget {
  final ShoppingItem item;
  final VoidCallback onToggle;
  final VoidCallback onDelete;

  const _BoughtItemTile({
    required this.item,
    required this.onToggle,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final onSurface = theme.colorScheme.onSurface;
    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      decoration: BoxDecoration(
        color: isDark
            ? const Color(0xFF1A2E22)
            : const Color(0xFF66BB6A).withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF66BB6A).withAlpha(30)),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        leading: Checkbox(
          value: item.bought,
          onChanged: (_) => onToggle(),
          activeColor: const Color(0xFF66BB6A),
        ),
        title: Text(
          item.name,
          style: TextStyle(
            color: onSurface.withValues(alpha: 0.45),
            decoration: TextDecoration.lineThrough,
            fontWeight: FontWeight.w600,
            fontSize: 14,
          ),
        ),
        subtitle: Text(
          '${item.quantity} ${item.unit}',
          style: TextStyle(
              color: onSurface.withValues(alpha: 0.35), fontSize: 12),
        ),
        trailing: IconButton(
          onPressed: onDelete,
          icon: const Icon(Icons.delete_outline,
              size: 20, color: Color(0xFFFF5252)),
          tooltip: 'Eliminar',
        ),
        onTap: onToggle,
      ),
    );
  }
}

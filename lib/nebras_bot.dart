import 'package:flutter/material.dart';
import 'main.dart';

class FloatingDraggableBotButton extends StatefulWidget {
  final GlobalKey<NavigatorState> navigatorKey;

  const FloatingDraggableBotButton({
    super.key,
    required this.navigatorKey,
  });

  @override
  State<FloatingDraggableBotButton> createState() =>
      _FloatingDraggableBotButtonState();
}

class _FloatingDraggableBotButtonState
    extends State<FloatingDraggableBotButton> {
  Offset? _position;

  void _openBotDialog() {
    final ctx = widget.navigatorKey.currentContext;
    if (ctx == null) return;

    showDialog<void>(
      context: ctx,
      builder: (_) => const _NebrasBotDialog(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final pos = _position ?? Offset(20, size.height - 130);

    return Positioned(
      left: pos.dx.clamp(8.0, (size.width - 66).clamp(8.0, double.infinity)),
      top: pos.dy.clamp(40.0, (size.height - 86).clamp(40.0, double.infinity)),
      child: GestureDetector(
        onPanUpdate: (details) {
          setState(() {
            final current = _position ?? pos;
            _position = Offset(
              current.dx + details.delta.dx,
              current.dy + details.delta.dy,
            );
          });
        },
        onTap: _openBotDialog,
        child: Material(
          color: Colors.transparent,
          elevation: 6,
          shape: const CircleBorder(),
          child: Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF1545B5), Color(0xFF0D9488)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 2),
            ),
            child: const Icon(
              Icons.smart_toy_rounded,
              color: Colors.white,
              size: 28,
            ),
          ),
        ),
      ),
    );
  }
}

class _NebrasBotDialog extends StatefulWidget {
  const _NebrasBotDialog();

  @override
  State<_NebrasBotDialog> createState() => _NebrasBotDialogState();
}

class _NebrasBotDialogState extends State<_NebrasBotDialog> {
  final TextEditingController _inputCtrl = TextEditingController();
  final List<({bool isUser, String text})> _messages = [
    (
      isUser: false,
      text:
          'أهلاً بك في مساعد نبراس SofT الذكي 🤖\nاختر سؤالاً سريعاً بالأسفل أو اكتب استفسارك (مثل: مبيعات اليوم، الصندوق، النواقص، الاختصارات).'
    ),
  ];

  @override
  void dispose() {
    _inputCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleQuery(String rawText) async {
    final q = rawText.trim();
    if (q.isEmpty) return;

    setState(() {
      _messages.add((isUser: true, text: q));
      _inputCtrl.clear();
    });

    final reply = await _generateSmartReply(q);
    if (!mounted) return;
    setState(() {
      _messages.add((isUser: false, text: reply));
    });
  }

  Future<String> _generateSmartReply(String q) async {
    final lower = q.toLowerCase();
    final settings = await DatabaseHelper.instance.getSettingsMap();
    final currency = (settings['currency_symbol'] ?? 'ريال').trim();
    final todayPrefix = DateTime.now().toIso8601String().split('T').first;

    if (lower.contains('مبيعات') || lower.contains('اليوم')) {
      final summary = await DatabaseHelper.instance
          .getFinancialSummary(datePrefix: todayPrefix);
      final sales = summary['salesTotal'] ?? 0.0;
      final profit = summary['netProfit'] ?? 0.0;
      return '📊 ملخص اليوم:\n• إجمالي المبيعات: ${sales.toStringAsFixed(2)} $currency\n• صافي الربح: ${profit.toStringAsFixed(2)} $currency';
    }

    if (lower.contains('صندوق') || lower.contains('رصيد') || lower.contains('كاش')) {
      final summary = await DatabaseHelper.instance.getFinancialSummary();
      final cash = summary['cashBalance'] ?? 0.0;
      return '💰 رصيد الصندوق النقدي الحالي:\n${cash.toStringAsFixed(2)} $currency';
    }

    if (lower.contains('نواقص') || lower.contains('مخزن') || lower.contains('مخزون')) {
      final products = await DatabaseHelper.instance.queryAllProducts();
      final lowItems = products.where((p) {
        final stock = (p['stock_quantity'] as num?)?.toDouble() ?? 0.0;
        final minStock = (p['min_stock'] as num?)?.toDouble() ?? 2.0;
        return stock <= minStock;
      }).toList();

      if (lowItems.isEmpty) {
        return '✅ المخزون ممتاز! لا توجد أصناف وصلت لحد التنبيه حالياً.';
      }
      final names = lowItems
          .take(5)
          .map((e) => '• ${e['name']} (المتبقي: ${e['stock_quantity']})')
          .join('\n');
      return '⚠️ يوجد ${lowItems.length} صنف في النواقص:\n$names';
    }

    if (lower.contains('ديون') || lower.contains('عملاء')) {
      final summary = await DatabaseHelper.instance.getFinancialSummary();
      final cDebt = summary['customersDebt'] ?? 0.0;
      final sDebt = summary['suppliersDebt'] ?? 0.0;
      return '📒 ملخص الديون:\n• ديون العملاء لنا: ${cDebt.toStringAsFixed(2)} $currency\n• مستحقات الموردين لهم: ${sDebt.toStringAsFixed(2)} $currency';
    }

    if (lower.contains('اختصار') || lower.contains('كيبورد') || lower.contains('حاسوب')) {
      return '⌨️ اختصارات الكاشير على الحاسوب:\n• F2: التركيز على البحث / قارئ الباركود\n• F4: إضافة خصم للفاتورة\n• F9: حفظ وطباعة الفاتورة فوراً';
    }

    return 'لم أفهم سؤالك بدقة. يمكنك سؤالي عن:\n• مبيعات اليوم\n• رصيد الصندوق\n• نواقص المخزون\n• الديون\n• اختصارات الكيبورد';
  }

  Widget _quickChip(String label) {
    return ActionChip(
      label: Text(label, style: const TextStyle(fontSize: 12)),
      onPressed: () => _handleQuery(label),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        titlePadding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
        contentPadding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
        title: Row(
          children: [
            const CircleAvatar(
              backgroundColor: Color(0xFF1545B5),
              child: Icon(Icons.smart_toy_rounded, color: Colors.white, size: 20),
            ),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                'مساعد نبراس SofT',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
        content: SizedBox(
          width: 420,
          height: 390,
          child: Column(
            children: [
              const Divider(height: 1),
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  itemCount: _messages.length,
                  itemBuilder: (_, idx) {
                    final msg = _messages[idx];
                    return Align(
                      alignment: msg.isUser
                          ? Alignment.centerRight
                          : Alignment.centerLeft,
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 9),
                        constraints: const BoxConstraints(maxWidth: 310),
                        decoration: BoxDecoration(
                          color: msg.isUser
                              ? const Color(0xFF1545B5)
                              : const Color(0xFFF3F4F6),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          msg.text,
                          style: TextStyle(
                            color: msg.isUser ? Colors.white : Colors.black87,
                            fontSize: 13.5,
                            height: 1.45,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  _quickChip('مبيعات اليوم'),
                  _quickChip('رصيد الصندوق'),
                  _quickChip('نواقص المخزون'),
                  _quickChip('الديون'),
                  _quickChip('اختصارات الكيبورد'),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _inputCtrl,
                      onSubmitted: _handleQuery,
                      decoration: InputDecoration(
                        hintText: 'اكتب سؤالك هنا...',
                        isDense: true,
                        filled: true,
                        fillColor: const Color(0xFFF3F4F6),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton.filled(
                    style: IconButton.styleFrom(
                        backgroundColor: const Color(0xFF1545B5)),
                    icon: const Icon(Icons.send_rounded, color: Colors.white),
                    onPressed: () => _handleQuery(_inputCtrl.text),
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

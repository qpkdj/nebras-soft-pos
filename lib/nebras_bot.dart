import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:url_launcher/url_launcher.dart';

import 'main.dart';
import 'role_manager.dart';
import 'role_password_service.dart';
import 'supabase_sync.dart';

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
  double _left = 16;
  double _top = 460;
  bool _initialized = false;

  void _openAssistant() {
    final navContext = widget.navigatorKey.currentContext;
    if (navContext == null) return;

    showModalBottomSheet<void>(
      context: navContext,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _NebrasBotSheet(navigatorKey: widget.navigatorKey),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    if (!_initialized && size.width > 0 && size.height > 0) {
      _left = 16;
      _top = (size.height - 150).clamp(80.0, size.height - 90.0);
      _initialized = true;
    }

    return Positioned(
      left: _left.clamp(8.0, (size.width - 66).clamp(8.0, 2000.0)),
      top: _top.clamp(48.0, (size.height - 80).clamp(48.0, 2000.0)),
      child: GestureDetector(
        onPanUpdate: (details) {
          setState(() {
            _left += details.delta.dx;
            _top += details.delta.dy;
          });
        },
        onTap: _openAssistant,
        child: Material(
          color: Colors.transparent,
          elevation: 6,
          shape: const CircleBorder(),
          child: Container(
            width: 58,
            height: 58,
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
              size: 29,
            ),
          ),
        ),
      ),
    );
  }
}

class _BotMessage {
  final String text;
  final bool isUser;
  final String? actionLabel;
  final VoidCallback? onAction;

  _BotMessage({
    required this.text,
    required this.isUser,
    this.actionLabel,
    this.onAction,
  });
}

class _NebrasBotSheet extends StatefulWidget {
  final GlobalKey<NavigatorState> navigatorKey;

  const _NebrasBotSheet({required this.navigatorKey});

  @override
  State<_NebrasBotSheet> createState() => _NebrasBotSheetState();
}

class _NebrasBotSheetState extends State<_NebrasBotSheet> {
  final TextEditingController _inputCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  final List<_BotMessage> _messages = [];
  final stt.SpeechToText _speech = stt.SpeechToText();

  bool _isListening = false;
  bool _processing = false;

  @override
  void initState() {
    super.initState();
    _addWelcomeMessage();
  }

  void _addWelcomeMessage() {
    final isCashier = RoleManager.isCashierMode.value;
    _messages.add(
      _BotMessage(
        isUser: false,
        text: isCashier
            ? 'أهلاً بك في وضع الكاشير!\n• اسألني عن أي منتج: "سعر شاحن"\n• امسح الباركود بزر الكاميرا لمعرفة السعر والمخزون\n• أو احسب أي رقم مباشرة مثل: 1500 * 3'
            : 'أهلاً بك في مساعد نبراس الذكي Ultra!\nأوامر سريعة يمكنك تجربتها الآن:\n'
                '• "تقفيل اليوم" • "تقرير الشهر" • "طرق الدفع"\n'
                '• "الأكثر مبيعاً" • "الراكدة" • "مقارنة اليوم"\n'
                '• "مصروف 500 كهرباء" • "قبض 2000 صيانة"\n'
                '• "تحصيل 5000 من أحمد" • "تذكير أحمد"\n'
                '• "منتج شاحن سعر 1500 كمية 10"',
      ),
    );
  }

  @override
  void dispose() {
    _speech.stop();
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _toggleVoice() async {
    if (!Platform.isAndroid && !Platform.isIOS) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('الأوامر الصوتية متاحة على الجوال فقط')),
      );
      return;
    }

    if (_isListening) {
      await _speech.stop();
      setState(() => _isListening = false);
      return;
    }

    final granted = await AppPermissionsService.ensureMicrophonePermission();
    if (!granted) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('يرجى السماح بإذن الميكروفون')),
      );
      return;
    }

    final available = await _speech.initialize();
    if (!available) return;

    setState(() => _isListening = true);
    await _speech.listen(
      localeId: 'ar_YE',
      onResult: (result) {
        setState(() => _inputCtrl.text = result.recognizedWords);
        if (result.finalResult && result.recognizedWords.trim().isNotEmpty) {
          setState(() => _isListening = false);
          _handleUserQuery(result.recognizedWords);
        }
      },
    );
  }

  Future<void> _scanBarcodeInBot() async {
    final code = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => const BarcodeScannerScreen(title: 'فحص منتج بالباركود'),
      ),
    );
    if (code == null || code.trim().isEmpty || !mounted) return;
    await _handleUserQuery('سعر ${code.trim()}');
  }

  void _navigateTo(Widget screen) {
    Navigator.of(context).pop();
    widget.navigatorKey.currentState?.push(
      MaterialPageRoute(builder: (_) => screen),
    );
  }

  Future<void> _handleUserQuery(String rawText) async {
    final text = rawText.trim();
    if (text.isEmpty || _processing) return;

    _inputCtrl.clear();
    setState(() {
      _messages.add(_BotMessage(text: text, isUser: true));
      _processing = true;
    });
    _scrollToBottom();

    final reply = await _generateReply(text);
    if (!mounted) return;

    setState(() {
      _messages.add(reply);
      _processing = false;
    });
    _scrollToBottom();
  }

  String? _tryQuickCalculate(String input) {
    final cleaned = input
        .replaceAll('احسب', '')
        .replaceAll('×', '*')
        .replaceAll('÷', '/')
        .replaceAll(' ', '')
        .trim();
    final match = RegExp(r'^(\d+(?:\.\d+)?)([+\-*/])(\d+(?:\.\d+)?)$').firstMatch(cleaned);
    if (match == null) return null;

    final a = double.tryParse(match.group(1) ?? '');
    final op = match.group(2);
    final b = double.tryParse(match.group(3) ?? '');
    if (a == null || b == null || op == null) return null;

    double res;
    switch (op) {
      case '+':
        res = a + b;
        break;
      case '-':
        res = a - b;
        break;
      case '*':
        res = a * b;
        break;
      case '/':
        if (b == 0) return 'لا يمكن القسمة على صفر.';
        res = a / b;
        break;
      default:
        return null;
    }
    final formatted = res == res.roundToDouble() ? res.toInt().toString() : res.toStringAsFixed(2);
    return 'النتيجة: $a $op $b = $formatted';
  }

  Future<_BotMessage> _generateReply(String query) async {
    final q = query.toLowerCase().trim();
    final isCashier = RoleManager.isCashierMode.value;
    final settings = await DatabaseHelper.instance.getSettingsMap();
    final currency = (settings['currency_symbol'] ?? 'ريال').trim();
    final storeName = (settings['store_name'] ?? 'نبراس SofT').trim();

    // 0) آلة حاسبة سريعة (متاحة للجميع)
    final calcResult = _tryQuickCalculate(q);
    if (calcResult != null) {
      return _BotMessage(isUser: false, text: calcResult);
    }

    // 1) البحث عن منتج بالاسم أو الباركود (متاح للكاشير والمدير)
    if (q.startsWith('سعر ') ||
        q.startsWith('كم ') ||
        q.startsWith('بحث ') ||
        q.contains('متوفر')) {
      final keyword = q
          .replaceAll('سعر ', '')
          .replaceAll('كم باقي من ', '')
          .replaceAll('كم ', '')
          .replaceAll('بحث ', '')
          .replaceAll('متوفر ', '')
          .trim();

      if (keyword.isEmpty) {
        return _BotMessage(
          isUser: false,
          text: 'اكتب اسم المنتج أو الباركود بعد كلمة "سعر"، مثال: سعر شاحن',
        );
      }

      final byBarcode = await DatabaseHelper.instance.findProductByBarcode(keyword);
      if (byBarcode != null) {
        final sale = (byBarcode['sale_price'] as num?)?.toDouble() ?? 0.0;
        final wholesale = (byBarcode['wholesale_price'] as num?)?.toDouble() ?? 0.0;
        final stock = (byBarcode['stock_quantity'] as num?)?.toDouble() ?? 0.0;
        return _BotMessage(
          isUser: false,
          text: 'بيانات الصنف "${byBarcode['name']}":\n'
              '• سعر البيع: ${sale.toStringAsFixed(1)} $currency\n'
              '${wholesale > 0 ? '• سعر الجملة: ${wholesale.toStringAsFixed(1)} $currency\n' : ''}'
              '• المتوفر بالمخزن: ${stock.toInt()}',
        );
      }

      final products = await DatabaseHelper.instance.queryAllProducts();
      final matches = products.where((p) {
        final name = (p['name'] ?? '').toString().toLowerCase();
        final barcode = (p['barcode'] ?? '').toString().toLowerCase();
        return name.contains(keyword) || barcode.contains(keyword);
      }).toList();

      if (matches.isEmpty) {
        return _BotMessage(
          isUser: false,
          text: 'لم أجد منتجاً يطابق "$keyword" في المخزون.',
        );
      }

      final buf = StringBuffer('نتائج البحث عن "$keyword":\n');
      for (final p in matches.take(5)) {
        final sale = (p['sale_price'] as num?)?.toDouble() ?? 0.0;
        final stock = (p['stock_quantity'] as num?)?.toDouble() ?? 0.0;
        buf.writeln(
          '• ${p['name']} — السعر: ${sale.toStringAsFixed(1)} $currency | المتوفر: ${stock.toInt()}',
        );
      }
      return _BotMessage(isUser: false, text: buf.toString().trim());
    }

    // قفل الأوامر الإدارية عن الكاشير
    if (isCashier) {
      return _BotMessage(
        isUser: false,
        text:
            'عذراً، هذا الأمر مخصص للمدير فقط في وضع الكاشير.\nيمكنك فحص الأسعار والمخزون أو استخدام الحاسبة السريعة فقط.',
      );
    }

    // 2) تقفيل اليومية ومشاركتها عبر واتساب / تليجرام
    if (q.contains('تقفيل') || q.contains('اغلاق') || q.contains('إغلاق') || q.contains('تقرير واتساب')) {
      final today = DateTime.now().toIso8601String().split('T').first;
      final summary = await DatabaseHelper.instance.getFinancialSummary(datePrefix: today);
      final products = await DatabaseHelper.instance.queryAllProducts();
      final lowCount = products.where((p) {
        final stock = (p['stock_quantity'] as num?)?.toDouble() ?? 0.0;
        final minStock = (p['min_stock'] as num?)?.toDouble() ?? 2.0;
        return stock <= minStock;
      }).length;

      final reportText = '📊 تقرير تقفيل اليومية — $storeName\n'
          '📅 التاريخ: $today\n'
          '━━━━━━━━━━━━━━\n'
          '• إجمالي المبيعات: ${(summary['salesTotal'] ?? 0.0).toStringAsFixed(2)} $currency\n'
          '• إجمالي المشتريات: ${(summary['purchasesTotal'] ?? 0.0).toStringAsFixed(2)} $currency\n'
          '• المصروفات: ${(summary['expensesTotal'] ?? 0.0).toStringAsFixed(2)} $currency\n'
          '• صافي الربح: ${(summary['netProfit'] ?? 0.0).toStringAsFixed(2)} $currency\n'
          '━━━━━━━━━━━━━━\n'
          '• رصيد الصندوق النقدي: ${(summary['cashBalance'] ?? 0.0).toStringAsFixed(2)} $currency\n'
          '• رصيد المحافظ الإلكترونية: ${(summary['walletBalance'] ?? 0.0).toStringAsFixed(2)} $currency\n'
          '• نواقص المخزون: $lowCount صنف\n'
          '— Nebras SofT Pos';

      return _BotMessage(
        isUser: false,
        text: reportText,
        actionLabel: 'مشاركة التقرير (واتساب / تليجرام)',
        onAction: () {
          SharePlus.instance.share(ShareParams(text: reportText));
        },
      );
    }

    // 3) إضافة منتج سريع بالأمر (مثال: منتج شاحن سعر 1500 كمية 10)
    final addProdMatch = RegExp(
      r'^منتج\s+(.+?)\s+سعر\s+(\d+(?:\.\d+)?)(?:\s+كمي[ةه]\s+(\d+(?:\.\d+)?))?$',
    ).firstMatch(query.trim());
    if (addProdMatch != null) {
      final prodName = (addProdMatch.group(1) ?? '').trim();
      final salePrice = double.tryParse(addProdMatch.group(2) ?? '') ?? 0.0;
      final qty = double.tryParse(addProdMatch.group(3) ?? '1') ?? 1.0;
      if (prodName.isNotEmpty && salePrice >= 0) {
        final cats = await DatabaseHelper.instance.queryAllCategories();
        final catId = cats.isNotEmpty ? cats.first['id'] as int? : null;
        await DatabaseHelper.instance.insertProduct({
          'name': prodName,
          'category_id': catId,
          'barcode': '${DateTime.now().millisecondsSinceEpoch}',
          'purchase_price': 0.0,
          'sale_price': salePrice,
          'wholesale_price': 0.0,
          'special_price': 0.0,
          'stock_quantity': qty,
          'min_stock': 2.0,
          'is_active': 1,
        });
        unawaited(SupabaseSyncService.pushInventorySnapshot());
        return _BotMessage(
          isUser: false,
          text: 'تمت إضافة المنتج ومزامنته بنجاح:\n'
              '• الاسم: $prodName\n'
              '• سعر البيع: ${salePrice.toStringAsFixed(1)} $currency\n'
              '• الكمية: ${qty.toInt()}',
          actionLabel: 'فتح المخزون',
          onAction: () => _navigateTo(const InventoryScreen()),
        );
      }
    }

    // 4) تحصيل دفعة من عميل (سند قبض سريع: تحصيل 5000 من أحمد)
    final collectMatch = RegExp(r'^تحصيل\s+(\d+(?:\.\d+)?)\s+من\s+(.+)$').firstMatch(query.trim());
    if (collectMatch != null) {
      final amount = double.tryParse(collectMatch.group(1) ?? '') ?? 0.0;
      final custQuery = (collectMatch.group(2) ?? '').trim().toLowerCase();
      if (amount > 0 && custQuery.isNotEmpty) {
        final customers = await DatabaseHelper.instance.queryContacts(type: 'customer');
        final matched = customers.where((c) => (c['name'] ?? '').toString().toLowerCase().contains(custQuery)).toList();
        if (matched.isEmpty) {
          return _BotMessage(isUser: false, text: 'لم أجد عميلاً باسم "$custQuery".');
        }
        final customer = matched.first;
        final custId = customer['id'] as int;
        final custName = (customer['name'] ?? '').toString();
        final oldBal = (customer['balance'] as num?)?.toDouble() ?? 0.0;
        final newBal = oldBal - amount;

        await DatabaseHelper.instance.recordContactPayment(
          contactId: custId,
          contactType: 'customer',
          amount: amount,
          notes: 'تحصيل سريع عبر المساعد',
        );
        unawaited(SupabaseSyncService.pushContactsSnapshot());
        unawaited(SupabaseSyncService.pushCashTransactionsSnapshot());

        return _BotMessage(
          isUser: false,
          text: 'تم تسجيل سند القبض بنجاح:\n'
              '• العميل: $custName\n'
              '• المبلغ المحصّل: ${amount.toStringAsFixed(2)} $currency\n'
              '• الرصيد المتبقي: ${newBal.toStringAsFixed(2)} $currency',
          actionLabel: 'طباعة سند القبض',
          onAction: () {
            ThermalPrintService.printVoucher(
              title: 'سند قبض عميل',
              partyLabel: 'العميل',
              partyName: custName,
              amount: amount,
              remainingBalance: newBal,
              notes: 'تحصيل سريع عبر المساعد',
            );
          },
        );
      }
    }

    // 5) تذكير عميل بالدين عبر واتساب (مثال: تذكير أحمد)
    if (q.startsWith('تذكير ')) {
      final custQuery = q.replaceFirst('تذكير ', '').trim();
      final customers = await DatabaseHelper.instance.queryContacts(type: 'customer');
      final matched = customers.where((c) => (c['name'] ?? '').toString().toLowerCase().contains(custQuery)).toList();
      if (matched.isEmpty) {
        return _BotMessage(isUser: false, text: 'لم أجد عميلاً يطابق "$custQuery".');
      }
      final customer = matched.first;
      final custName = (customer['name'] ?? '').toString();
      final phone = (customer['phone'] ?? '').toString().replaceAll(RegExp(r'[^0-9]'), '');
      final bal = (customer['balance'] as num?)?.toDouble() ?? 0.0;

      if (bal <= 0) {
        return _BotMessage(isUser: false, text: 'العميل "$custName" لا يوجد عليه أي دين حالياً (الرصيد: ${bal.toStringAsFixed(2)} $currency).');
      }
      if (phone.isEmpty) {
        return _BotMessage(isUser: false, text: 'العميل "$custName" عليه رصيد ${bal.toStringAsFixed(2)} $currency، لكن لا يوجد رقم هاتف مسجل له.');
      }

      final fullPhone = phone.startsWith('967') ? phone : '967$phone';
      final reminderMsg = 'السلام عليكم أخي $custName، نذكركم بلطف بأن الرصيد المتبقي عليكم لدى $storeName هو ${bal.toStringAsFixed(2)} $currency. شكراً لتعاملكم معنا.';

      return _BotMessage(
        isUser: false,
        text: 'تم تجهيز رسالة التذكير للعميل "$custName" (الرصيد: ${bal.toStringAsFixed(2)} $currency).',
        actionLabel: 'إرسال التذكير عبر واتساب',
        onAction: () async {
          final uri = Uri.parse('https://wa.me/$fullPhone?text=${Uri.encodeComponent(reminderMsg)}');
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        },
      );
    }

    // 6) الأصناف الراكدة (متوفرة بالمخزن ولم تُبع)
    if (q.contains('راكد') || q.contains('لم تبع') || q.contains('لم تباع')) {
      final db = await DatabaseHelper.instance.database;
      final rows = await db.rawQuery('''
        SELECT p.name, p.stock_quantity, p.sale_price
        FROM products p
        LEFT JOIN invoice_items ii ON ii.product_id = p.id
        WHERE p.is_active = 1 AND p.stock_quantity > 0
        GROUP BY p.id
        HAVING COUNT(ii.id) = 0
        ORDER BY p.stock_quantity DESC
        LIMIT 8
      ''');

      if (rows.isEmpty) {
        return _BotMessage(isUser: false, text: 'ممتاز! جميع الأصناف المتوفرة في المخزن عليها حركة بيع.');
      }

      final buf = StringBuffer('أصناف راكدة (متوفرة ولم تُبع منها أي حبة):\n');
      for (final r in rows) {
        final qty = (r['stock_quantity'] as num?)?.toDouble() ?? 0.0;
        final price = (r['sale_price'] as num?)?.toDouble() ?? 0.0;
        buf.writeln('• ${r['name']} — الكمية: ${qty.toInt()} | السعر: ${price.toStringAsFixed(1)} $currency');
      }
      return _BotMessage(isUser: false, text: buf.toString().trim());
    }

    // 7) تقرير الشهر الحالي
    if (q.contains('الشهر') || q.contains('شهري')) {
      final now = DateTime.now();
      final monthPrefix = '${now.year}-${now.month.toString().padLeft(2, '0')}';
      final summary = await DatabaseHelper.instance.getFinancialSummary(datePrefix: monthPrefix);

      return _BotMessage(
        isUser: false,
        text: 'تقرير الشهر الحالي ($monthPrefix):\n'
            '• إجمالي المبيعات: ${(summary['salesTotal'] ?? 0.0).toStringAsFixed(2)} $currency\n'
            '• إجمالي المشتريات: ${(summary['purchasesTotal'] ?? 0.0).toStringAsFixed(2)} $currency\n'
            '• مجمل الربح: ${(summary['grossProfit'] ?? 0.0).toStringAsFixed(2)} $currency\n'
            '• المصروفات: ${(summary['expensesTotal'] ?? 0.0).toStringAsFixed(2)} $currency\n'
            '• صافي الربح: ${(summary['netProfit'] ?? 0.0).toStringAsFixed(2)} $currency',
        actionLabel: 'فتح التقارير',
        onAction: () => _navigateTo(const ReportsScreen()),
      );
    }

    // 8) تفصيل طرق الدفع (نقدي / محافظ / آجل)
    if (q.contains('طرق الدفع') || q.contains('محافظ') || q.contains('كاش')) {
      final db = await DatabaseHelper.instance.database;
      final rows = await db.rawQuery('''
        SELECT payment_method, COUNT(*) AS cnt, COALESCE(SUM(total), 0) AS sum_total
        FROM invoices
        WHERE type = 'sale'
        GROUP BY payment_method
      ''');

      if (rows.isEmpty) {
        return _BotMessage(isUser: false, text: 'لا توجد فواتير مبيعات مسجلة لتحليل طرق الدفع.');
      }

      final buf = StringBuffer('إحصائية طرق الدفع للمبيعات:\n');
      for (final r in rows) {
        final method = (r['payment_method'] ?? 'cash').toString();
        final label = method == 'cash'
            ? 'نقدي (كاش)'
            : method == 'wallet'
                ? 'محافظ إلكترونية'
                : method == 'credit'
                    ? 'آجل'
                    : 'دفع جزئي';
        final cnt = r['cnt'] ?? 0;
        final total = (r['sum_total'] as num?)?.toDouble() ?? 0.0;
        buf.writeln('• $label: $cnt فاتورة — ${total.toStringAsFixed(2)} $currency');
      }
      return _BotMessage(isUser: false, text: buf.toString().trim());
    }

    // 9) تسجيل مصروف سريع (مثال: مصروف 500 كهرباء)
    final expenseMatch = RegExp(r'^(?:مصروف|صرف)\s+(\d+(?:\.\d+)?)(?:\s+(.+))?$').firstMatch(q);
    if (expenseMatch != null) {
      final amount = double.tryParse(expenseMatch.group(1) ?? '') ?? 0.0;
      final note = (expenseMatch.group(2) ?? 'مصروف سريع عبر المساعد').trim();
      if (amount > 0) {
        await DatabaseHelper.instance.insertCashTransaction({
          'type': 'expense',
          'amount': amount,
          'category': 'مصروفات عامة',
          'description': note,
          'payment_channel': 'cash',
        });
        unawaited(SupabaseSyncService.pushCashTransactionsSnapshot());
        return _BotMessage(
          isUser: false,
          text: 'تم تسجيل المصروف بنجاح ومزامنته:\n• المبلغ: ${amount.toStringAsFixed(2)} $currency\n• البيان: $note',
          actionLabel: 'عرض الصندوق',
          onAction: () => _navigateTo(const CashboxScreen()),
        );
      }
    }

    // 10) تسجيل إيراد / قبض سريع (مثال: قبض 2000 صيانة)
    final incomeMatch = RegExp(r'^(?:قبض|ايراد|إيراد)\s+(\d+(?:\.\d+)?)(?:\s+(.+))?$').firstMatch(q);
    if (incomeMatch != null) {
      final amount = double.tryParse(incomeMatch.group(1) ?? '') ?? 0.0;
      final note = (incomeMatch.group(2) ?? 'إيراد سريع عبر المساعد').trim();
      if (amount > 0) {
        await DatabaseHelper.instance.insertCashTransaction({
          'type': 'in',
          'amount': amount,
          'category': 'إيراد إضافي',
          'description': note,
          'payment_channel': 'cash',
        });
        unawaited(SupabaseSyncService.pushCashTransactionsSnapshot());
        return _BotMessage(
          isUser: false,
          text: 'تم تسجيل الإيراد بنجاح ومزامنته:\n• المبلغ: ${amount.toStringAsFixed(2)} $currency\n• البيان: $note',
          actionLabel: 'عرض الصندوق',
          onAction: () => _navigateTo(const CashboxScreen()),
        );
      }
    }

    // 11) الأكثر مبيعاً (Top 5)
    if (q.contains('اكثر') || q.contains('أكثر') || q.contains('الافضل') || q.contains('الأفضل')) {
      final db = await DatabaseHelper.instance.database;
      final rows = await db.rawQuery('''
        SELECT ii.product_name, SUM(ii.quantity) AS total_qty, SUM(ii.total) AS total_sales
        FROM invoice_items ii
        INNER JOIN invoices inv ON inv.id = ii.invoice_id
        WHERE inv.type = 'sale'
        GROUP BY ii.product_name
        ORDER BY total_qty DESC
        LIMIT 5
      ''');

      if (rows.isEmpty) {
        return _BotMessage(isUser: false, text: 'لا توجد بيانات مبيعات كافية لتحليل الأكثر مبيعاً بعد.');
      }

      final buf = StringBuffer('أكثر 5 أصناف مبيعاً:\n');
      for (int i = 0; i < rows.length; i++) {
        final r = rows[i];
        final qty = (r['total_qty'] as num?)?.toDouble() ?? 0.0;
        final total = (r['total_sales'] as num?)?.toDouble() ?? 0.0;
        buf.writeln(
          '${i + 1}. ${r['product_name']} — بيع: ${qty.toInt()} | إجمالي: ${total.toStringAsFixed(1)} $currency',
        );
      }
      return _BotMessage(isUser: false, text: buf.toString().trim());
    }

    // 12) مقارنة مبيعات اليوم بالأمس
    if (q.contains('مقارن') || q.contains('امس') || q.contains('أمس')) {
      final now = DateTime.now();
      final todayStr = now.toIso8601String().split('T').first;
      final yesterdayStr = now.subtract(const Duration(days: 1)).toIso8601String().split('T').first;

      final todaySum = await DatabaseHelper.instance.getFinancialSummary(datePrefix: todayStr);
      final yestSum = await DatabaseHelper.instance.getFinancialSummary(datePrefix: yesterdayStr);

      final todaySales = todaySum['salesTotal'] ?? 0.0;
      final yestSales = yestSum['salesTotal'] ?? 0.0;
      final diff = todaySales - yestSales;
      final trend = diff >= 0 ? 'ارتفاع' : 'انخفاض';

      return _BotMessage(
        isUser: false,
        text: 'مقارنة المبيعات:\n'
            '• اليوم ($todayStr): ${todaySales.toStringAsFixed(2)} $currency\n'
            '• أمس ($yesterdayStr): ${yestSales.toStringAsFixed(2)} $currency\n'
            '• الفرق: $trend بمقدار ${diff.abs().toStringAsFixed(2)} $currency',
      );
    }

    // 13) تقييم رأس المال والمخزون
    if (q.contains('راس المال') || q.contains('رأس المال') || q.contains('قيمة المخزون')) {
      final summary = await DatabaseHelper.instance.getFinancialSummary();
      final costVal = summary['inventoryCostValue'] ?? 0.0;
      final saleVal = summary['inventorySaleValue'] ?? 0.0;
      final expectedProfit = (saleVal - costVal).clamp(0.0, double.infinity);

      return _BotMessage(
        isUser: false,
        text: 'تقييم المخزون ورأس المال:\n'
            '• قيمة المخزون (بالتكلفة): ${costVal.toStringAsFixed(2)} $currency\n'
            '• القيمة المتوقعة (بسعر البيع): ${saleVal.toStringAsFixed(2)} $currency\n'
            '• الربح المتوقع من البضاعة الحالية: ${expectedProfit.toStringAsFixed(2)} $currency',
      );
    }

    // 14) آخر فاتورة مبيعات + طباعة حرارية فورية
    if (q.contains('اخر فاتورة') || q.contains('آخر فاتورة') || q.contains('اطبع')) {
      final sales = await DatabaseHelper.instance.queryInvoices(type: 'sale');
      if (sales.isEmpty) {
        return _BotMessage(isUser: false, text: 'لا توجد فواتير مبيعات مسجلة حتى الآن.');
      }
      final last = sales.first;
      final invId = last['id'] as int;
      final total = (last['total'] as num?)?.toDouble() ?? 0.0;
      final paid = (last['paid'] as num?)?.toDouble() ?? 0.0;
      return _BotMessage(
        isUser: false,
        text: 'آخر فاتورة مبيعات:\n'
            '• الرقم: ${last['invoice_number']}\n'
            '• العميل: ${last['contact_name'] ?? 'عميل نقدي'}\n'
            '• الإجمالي: ${total.toStringAsFixed(2)} $currency (المدفوع: ${paid.toStringAsFixed(2)})',
        actionLabel: 'طباعة الفاتورة حرارياً',
        onAction: () => ThermalPrintService.printInvoiceById(invId),
      );
    }

    // 15) المزامنة السحابية الفورية
    if (q.contains('مزامن') || q.contains('سحاب') || q.contains('تحديث السيرفر')) {
      final ok = await SupabaseSyncService.syncNow();
      return _BotMessage(
        isUser: false,
        text: ok
            ? 'تمت المزامنة الشاملة مع السحابة بنجاح!\n${SupabaseSyncService.lastSyncStatus.value}'
            : 'تعذر الاتصال بالسيرفر حالياً، تأكد من الإنترنت ومفتاح الربط في الإعدادات.',
      );
    }

    // 16) ملخص اليوم المالي
    if (q.contains('ملخص') || q.contains('اليوم') || q.contains('مبيعات') || q.contains('ارباح') || q.contains('أرباح')) {
      final today = DateTime.now().toIso8601String().split('T').first;
      final summary = await DatabaseHelper.instance.getFinancialSummary(datePrefix: today);
      return _BotMessage(
        isUser: false,
        text: 'ملخص اليوم ($today):\n'
            '• المبيعات: ${(summary['salesTotal'] ?? 0.0).toStringAsFixed(2)} $currency\n'
            '• المصروفات: ${(summary['expensesTotal'] ?? 0.0).toStringAsFixed(2)} $currency\n'
            '• صافي الربح: ${(summary['netProfit'] ?? 0.0).toStringAsFixed(2)} $currency\n'
            '• رصيد الصندوق: ${(summary['cashBalance'] ?? 0.0).toStringAsFixed(2)} $currency\n'
            '• رصيد المحافظ: ${(summary['walletBalance'] ?? 0.0).toStringAsFixed(2)} $currency',
        actionLabel: 'فتح التقارير الكاملة',
        onAction: () => _navigateTo(const ReportsScreen()),
      );
    }

    // 17) نواقص المخزون
    if (q.contains('نواقص') || q.contains('ناقص') || q.contains('مخزون') || q.contains('جرد')) {
      final products = await DatabaseHelper.instance.queryAllProducts();
      final lowItems = products.where((p) {
        final stock = (p['stock_quantity'] as num?)?.toDouble() ?? 0.0;
        final minStock = (p['min_stock'] as num?)?.toDouble() ?? 2.0;
        return stock <= minStock;
      }).toList();

      if (lowItems.isEmpty) {
        return _BotMessage(
          isUser: false,
          text: 'المخزون ممتاز! لا توجد أصناف وصلت لحد التنبيه حالياً (إجمالي الأصناف: ${products.length}).',
          actionLabel: 'فتح المخزون',
          onAction: () => _navigateTo(const InventoryScreen()),
        );
      }

      final buf = StringBuffer('تنبيه نواقص المخزون (${lowItems.length} صنف):\n');
      for (final p in lowItems.take(6)) {
        final stock = (p['stock_quantity'] as num?)?.toDouble() ?? 0.0;
        buf.writeln('• ${p['name']} (المتبقي: ${stock.toInt()})');
      }
      return _BotMessage(
        isUser: false,
        text: buf.toString().trim(),
        actionLabel: 'فتح المخزون',
        onAction: () => _navigateTo(const InventoryScreen()),
      );
    }

    // 18) الديون والعملاء والموردين
    if (q.contains('ديون') || q.contains('عملاء') || q.contains('موردين') || q.contains('رصيد')) {
      final summary = await DatabaseHelper.instance.getFinancialSummary();
      final custDebt = summary['customersDebt'] ?? 0.0;
      final suppDebt = summary['suppliersDebt'] ?? 0.0;
      final customers = await DatabaseHelper.instance.queryContacts(type: 'customer');
      final debtors = customers
          .where((c) => ((c['balance'] as num?)?.toDouble() ?? 0.0) > 0)
          .toList()
        ..sort((a, b) => ((b['balance'] as num?)?.toDouble() ?? 0.0)
            .compareTo((a['balance'] as num?)?.toDouble() ?? 0.0));

      final buf = StringBuffer(
        'ملخص الديون:\n'
        '• ديون العملاء لنا: ${custDebt.toStringAsFixed(2)} $currency\n'
        '• مستحقات الموردين لهم: ${suppDebt.toStringAsFixed(2)} $currency',
      );
      if (debtors.isNotEmpty) {
        buf.writeln('\n\nأكبر العملاء المدينين:');
        for (final c in debtors.take(3)) {
          final b = (c['balance'] as num?)?.toDouble() ?? 0.0;
          buf.writeln('• ${c['name']}: ${b.toStringAsFixed(2)} $currency');
        }
      }
      return _BotMessage(
        isUser: false,
        text: buf.toString().trim(),
        actionLabel: 'فتح العملاء والموردين',
        onAction: () => _navigateTo(const ContactsScreen()),
      );
    }

    // 19) اختصارات التنقل وإدارة كلمات المرور
    if (q.contains('اضف منتج') || q.contains('أضف منتج') || q.contains('منتج جديد')) {
      return _BotMessage(
        isUser: false,
        text: 'اضغط بالأسفل لإضافة منتج جديد مباشرة.',
        actionLabel: 'إضافة منتج الآن',
        onAction: () => _navigateTo(const InventoryScreen(openAddDialogOnStart: true)),
      );
    }

    if (q.contains('كلمة مرور') || q.contains('كلمات المرور') || q.contains('صلاحيات')) {
      return _BotMessage(
        isUser: false,
        text: 'يمكنك تعيين أو تعديل كلمات مرور الكاشير والمدير المحاسبي من هنا:',
        actionLabel: 'إدارة كلمات المرور',
        onAction: () {
          Navigator.of(context).pop();
          final ctx = widget.navigatorKey.currentContext;
          if (ctx != null) {
            RolePasswordService.showAdminSetPasswordsDialog(ctx);
          }
        },
      );
    }

    if (q.contains('اعدادات') || q.contains('إعدادات') || q.contains('نسخ')) {
      return _BotMessage(
        isUser: false,
        text: 'إليك اختصار الإعدادات والنسخ الاحتياطي:',
        actionLabel: 'فتح الإعدادات',
        onAction: () => _navigateTo(const BackupAndSettingsScreen()),
      );
    }

    // بحث تلقائي بالاسم
    final products = await DatabaseHelper.instance.queryAllProducts();
    final directMatches = products
        .where((p) => (p['name'] ?? '').toString().toLowerCase().contains(q))
        .toList();
    if (directMatches.isNotEmpty) {
      final p = directMatches.first;
      final sale = (p['sale_price'] as num?)?.toDouble() ?? 0.0;
      final stock = (p['stock_quantity'] as num?)?.toDouble() ?? 0.0;
      return _BotMessage(
        isUser: false,
        text: 'وجدت الصنف "${p['name']}":\n• سعر البيع: ${sale.toStringAsFixed(1)} $currency\n• الكمية المتوفرة: ${stock.toInt()}',
      );
    }

    return _BotMessage(
      isUser: false,
      text: 'لم أفهم الطلب تماماً. جرّب أحد الأوامر التالية:\n'
          '• تقفيل اليوم • تقرير الشهر • طرق الدفع\n'
          '• الأكثر مبيعاً • الراكدة • مقارنة اليوم\n'
          '• مصروف 500 كهرباء • تحصيل 5000 من أحمد\n'
          '• تذكير أحمد • منتج شاحن سعر 1500 كمية 10',
    );
  }

  Widget _buildQuickChip(String label, IconData icon) {
    return Padding(
      padding: const EdgeInsets.only(left: 6),
      child: ActionChip(
        avatar: Icon(icon, size: 16, color: const Color(0xFF1545B5)),
        label: Text(label, style: const TextStyle(fontSize: 12)),
        backgroundColor: const Color(0xFFEFF6FF),
        onPressed: () => _handleUserQuery(label),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isCashier = RoleManager.isCashierMode.value;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        height: MediaQuery.of(context).size.height * 0.80,
        padding: EdgeInsets.only(bottom: bottomInset),
        decoration: const BoxDecoration(
          color: Color(0xFFF3F4F6),
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: const BoxDecoration(
                color: Color(0xFF1545B5),
                borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
              ),
              child: Row(
                children: [
                  const CircleAvatar(
                    backgroundColor: Colors.white24,
                    child: Icon(Icons.smart_toy_rounded, color: Colors.white),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isCashier ? 'مساعد نبراس (وضع الكاشير)' : 'مساعد نبراس الذكي Ultra',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 15.5,
                          ),
                        ),
                        ValueListenableBuilder<String>(
                          valueListenable: SupabaseSyncService.lastSyncStatus,
                          builder: (_, status, __) => Text(
                            status,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Color(0xFFDBEAFE), fontSize: 11),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'مسح المحادثة',
                    icon: const Icon(Icons.delete_sweep_outlined, color: Colors.white70),
                    onPressed: () {
                      setState(() {
                        _messages.clear();
                        _addWelcomeMessage();
                      });
                    },
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.white),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            if (!isCashier)
              SizedBox(
                height: 46,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  children: [
                    _buildQuickChip('تقفيل اليوم', Icons.summarize_outlined),
                    _buildQuickChip('تقرير الشهر', Icons.calendar_month_outlined),
                    _buildQuickChip('طرق الدفع', Icons.payments_outlined),
                    _buildQuickChip('الأكثر مبيعاً', Icons.star_outline_rounded),
                    _buildQuickChip('الراكدة', Icons.inventory_2_outlined),
                    _buildQuickChip('مقارنة اليوم', Icons.compare_arrows_rounded),
                    _buildQuickChip('رأس المال', Icons.account_balance_outlined),
                    _buildQuickChip('آخر فاتورة', Icons.receipt_long_outlined),
                    _buildQuickChip('نواقص المخزون', Icons.warning_amber_rounded),
                    _buildQuickChip('الديون', Icons.people_outline),
                    _buildQuickChip('مزامنة الآن', Icons.cloud_sync_rounded),
                  ],
                ),
              ),
            Expanded(
              child: ListView.builder(
                controller: _scrollCtrl,
                padding: const EdgeInsets.all(12),
                itemCount: _messages.length,
                itemBuilder: (_, idx) {
                  final msg = _messages[idx];
                  return Align(
                    alignment: msg.isUser
                        ? Alignment.centerLeft
                        : Alignment.centerRight,
                    child: GestureDetector(
                      onLongPress: () {
                        Clipboard.setData(ClipboardData(text: msg.text));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            duration: Duration(milliseconds: 900),
                            content: Text('تم نسخ النص'),
                          ),
                        );
                      },
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(12),
                        constraints: BoxConstraints(
                          maxWidth: MediaQuery.of(context).size.width * 0.82,
                        ),
                        decoration: BoxDecoration(
                          color: msg.isUser
                              ? const Color(0xFF1545B5)
                              : Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x0D000000),
                              blurRadius: 4,
                              offset: Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              msg.text,
                              style: TextStyle(
                                color: msg.isUser ? Colors.white : const Color(0xFF1F2937),
                                fontSize: 13.5,
                                height: 1.5,
                              ),
                            ),
                            if (msg.actionLabel != null && msg.onAction != null) ...[
                              const SizedBox(height: 8),
                              FilledButton.tonal(
                                onPressed: msg.onAction,
                                child: Text(msg.actionLabel!),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            if (_processing)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: LinearProgressIndicator(minHeight: 2),
              ),
            Container(
              color: Colors.white,
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
              child: Row(
                children: [
                  if (Platform.isAndroid || Platform.isIOS) ...[
                    IconButton(
                      tooltip: 'فحص باركود بالكاميرا',
                      onPressed: _scanBarcodeInBot,
                      icon: const Icon(Icons.qr_code_scanner, color: Color(0xFF0D9488)),
                    ),
                    IconButton(
                      tooltip: 'تحدث بالصوت',
                      onPressed: _toggleVoice,
                      icon: Icon(
                        _isListening ? Icons.mic : Icons.mic_none_rounded,
                        color: _isListening
                            ? const Color(0xFFDC2626)
                            : const Color(0xFF1545B5),
                      ),
                    ),
                  ],
                  Expanded(
                    child: TextField(
                      controller: _inputCtrl,
                      onSubmitted: _handleUserQuery,
                      decoration: InputDecoration(
                        hintText: isCashier
                            ? 'اكتب: سعر [منتج] أو عملية حسابية...'
                            : 'مثال: تقفيل اليوم، تحصيل 5000 من أحمد...',
                        isDense: true,
                        filled: true,
                        fillColor: const Color(0xFFF3F4F6),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton.filled(
                    style: IconButton.styleFrom(
                      backgroundColor: const Color(0xFF1545B5),
                    ),
                    onPressed: () => _handleUserQuery(_inputCtrl.text),
                    icon: const Icon(Icons.send_rounded, color: Colors.white),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

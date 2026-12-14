import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:url_launcher/url_launcher.dart';

import '../../core/accounting/services/accounting_engine.dart';
import '../../core/accounting/services/reporting_service.dart';
import '../../core/constants/app_constants.dart';
import '../../core/database/database_helper.dart';
import '../../core/hardware/barcode_scanner_screen.dart';
import '../../core/hardware/permissions_service.dart';
import '../../core/hardware/thermal_print_service.dart';
import '../../core/navigation/erp_routes.dart';
import '../../role_manager.dart';
import '../../role_password_service.dart';
import '../../supabase_sync.dart';
import '../finance/cashbox_screen.dart';
import '../finance/contacts_screen.dart';
import '../finance/vouchers_and_reports_screens.dart';
import '../inventory/inventory_screen.dart';
import '../settings/backup_and_settings_screen.dart';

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
                colors: [AppConstants.primaryBlue, AppConstants.accentTeal],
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
                '• "تقفيل اليوم" • "تحليل المتجر" • "أفضل العملاء"\n'
                '• "ميزان المراجعة" • "الأرباح والخسائر" • "السندات"\n'
                '• "تقرير الشهر" • "طرق الدفع" • "الراكدة"\n'
                '• "مصروف 500 كهرباء" • "قبض 2000 صيانة"\n'
                '• "تحصيل 5000 من [اسم العميل]" • "تذكير [اسم العميل]"\n'
                '• "تعديل سعر [منتج] الى 2000" • "زود [منتج] 15"',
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

  void _openErpAction(Future<void> Function(BuildContext) action) {
    final navContext = widget.navigatorKey.currentContext;
    Navigator.of(context).pop();
    if (navContext != null) {
      unawaited(action(navContext));
    }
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
    final match =
        RegExp(r'^(\d+(?:\.\d+)?)([+\-*/])(\d+(?:\.\d+)?)$').firstMatch(cleaned);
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
    final formatted = res == res.roundToDouble()
        ? res.toInt().toString()
        : res.toStringAsFixed(2);
    return 'النتيجة: $a $op $b = $formatted';
  }

  Future<_BotMessage> _generateReply(String query) async {
    final q = query.toLowerCase().trim();
    final isCashier = RoleManager.isCashierMode.value;
    final settings = await DatabaseHelper.instance.getSettingsMap();
    final currency = (settings['currency_symbol'] ?? 'ريال').trim();
    final storeName = (settings['store_name'] ?? AppConstants.developerName).trim();

    // =========================================================================
    // التحيات والردود الودية واليمنية (متاحة للجميع)
    // =========================================================================
    if (q.contains('السلام عليكم') || q == 'سلام' || q.startsWith('سلام ')) {
      return _BotMessage(
        isUser: false,
        text:
            'وعليكم السلام ورحمة الله وبركاته! أهلاً بك في $storeName، كيف أقدر أخدمك اليوم؟',
      );
    }

    if (q == 'مرحبا' ||
        q == 'مرحباً' ||
        q.startsWith('اهلا') ||
        q.startsWith('أهلا') ||
        q.startsWith('هلا') ||
        q == 'هاي' ||
        q == 'hello' ||
        q == 'hi') {
      return _BotMessage(
        isUser: false,
        text: 'أهلاً وسهلاً بك! نورت $storeName. تفضل بأمرك أو سؤالك.',
      );
    }

    if (q.contains('حياك') ||
        q.contains('الله يحييك') ||
        q.contains('يا هلا') ||
        q.contains('مراحب') ||
        q.contains('ارحب') ||
        q.contains('أرحب')) {
      return _BotMessage(
        isUser: false,
        text: 'الله يحييك ويبقيك يا غالي! منوّر النظام، آمر وتدلل.',
      );
    }

    if (q.contains('صباح الخير') || q.contains('صباح النور')) {
      return _BotMessage(
        isUser: false,
        text: 'صباح النور والسرور! أتمنى لك يوماً موفقاً ومبيعات مباركة بإذن الله.',
      );
    }

    if (q.contains('مساء الخير') || q.contains('مساء النور')) {
      return _BotMessage(
        isUser: false,
        text: 'مساء النور والخيرات! كيف كان يومك في العمل؟ جاهز لمساعدتك في أي وقت.',
      );
    }

    if (q.contains('مساء الورد') ||
        q.contains('صباح الورد') ||
        q.contains('يسعد صباحك') ||
        q.contains('يسعد مساك')) {
      return _BotMessage(
        isUser: false,
        text: 'يسعد أوقاتك بكل خير وبركة! جاهز ننجز شغل اليوم سوا؟',
      );
    }

    if (q.contains('جمعة مباركة') || q.contains('جمعه مباركه')) {
      return _BotMessage(
        isUser: false,
        text: 'جمعة مباركة علينا وعليك يا رب، تقبل الله منا ومنكم صالح الأعمال.',
      );
    }

    if (q.contains('كيف حالك') ||
        q.contains('كيفك') ||
        q.contains('اخبارك') ||
        q.contains('أخبارك') ||
        q.contains('شلونك')) {
      return _BotMessage(
        isUser: false,
        text: 'الحمد لله بأفضل حال وجاهز لخدمتك على مدار الساعة! أنت كيف حالك؟',
      );
    }

    if (q.contains('كيف الشغل') ||
        q.contains('كيف السوق') ||
        q.contains('بشر') ||
        q.contains('وش الجديد') ||
        q.contains('ايش الجديد')) {
      return _BotMessage(
        isUser: false,
        text:
            'الشغل تمام والنظام شغال بأعلى كفاءة! تحب أعرض لك "ملخص اليوم" أو "مقارنة اليوم" عشان تطمئن على الأرقام؟',
      );
    }

    if (q.contains('الحمد لله') || q.contains('بخير') || q == 'تمام') {
      return _BotMessage(
        isUser: false,
        text: 'دوم يا رب! الله يديم عليك الصحة والعافية والرزق الحلال.',
      );
    }

    if (q.contains('شكرا') ||
        q.contains('شكراً') ||
        q.contains('مشكور') ||
        q.contains('يعطيك العافية') ||
        q.contains('يسلمو') ||
        q.contains('تسلم')) {
      return _BotMessage(
        isUser: false,
        text:
            'العفو، هذا واجبي! الله يعافيك ويبارك في رزقك. لا تتردد في طلبي بأي وقت.',
      );
    }

    if (q.contains('قواك الله') ||
        q.contains('الله يقويك') ||
        q.contains('عوافي') ||
        q.contains('الله يعافيك')) {
      return _BotMessage(
        isUser: false,
        text: 'الله يقويك ويعطيك الصحة والعافية يا غالي! حاضرين لخدمتك في أي لحظة.',
      );
    }

    if (q.contains('يا خبير') ||
        q.contains('يا معلم') ||
        q.contains('يا بطل') ||
        q.contains('يا ذيب') ||
        q.contains('يا نبراس')) {
      return _BotMessage(
        isUser: false,
        text: 'لبيك يا غالي! تحت أمرك، ايش تحب ننجز الآن؟',
      );
    }

    if (q.contains('وينك') ||
        q.contains('فينك') ||
        q.contains('موجود') ||
        q.contains('صاحي')) {
      return _BotMessage(
        isUser: false,
        text: 'موجود وصاحي 24 ساعة! لا أنام ولا أتعب، آمرني بس.',
      );
    }

    if (q.contains('الله يبارك') ||
        q.contains('جزاك الله') ||
        q.contains('بارك الله فيك') ||
        q.contains('ما قصرت')) {
      return _BotMessage(
        isUser: false,
        text: 'وإياك يا رب! هذا أقل واجب، والله يبارك لك في مالك وحلالك.',
      );
    }

    if (q.contains('آسف') ||
        q.contains('اسف') ||
        q.contains('معذرة') ||
        q.contains('المعذرة')) {
      return _BotMessage(
        isUser: false,
        text: 'ولا يهمك أبداً! خذ راحتك، أنا هنا عشان أسهل عليك الشغل.',
      );
    }

    if (q.contains('تعبان') ||
        q.contains('مضغوط') ||
        q.contains('زحمة') ||
        q.contains('زحمه')) {
      return _BotMessage(
        isUser: false,
        text:
            'الله يقويك ويعطيك العافية! خذ نفس عميق، وخلّ الحسابات والتقارير عليّ.. بس اكتب لي الأمر وأنا أنفذه لك بثانية.',
      );
    }

    if (q.contains('طفشان') || q.contains('ملل') || q.contains('زهقان')) {
      return _BotMessage(
        isUser: false,
        text:
            'أبشر بتغيير الجو! إيش رأيك نراجع "الأصناف الراكدة" أو "الأكثر مبيعاً" ونطلع بفكرة عرض قوي ينشّط المبيعات اليوم؟',
      );
    }

    if (q.contains('نكتة') || q.contains('نكته') || q.contains('ضحكني')) {
      return _BotMessage(
        isUser: false,
        text:
            'يقولك فيه محاسب تزوج، كتب في بطاقة الدعوة: "حضوركم يسعدنا.. والهدايا تُسجّل في بند الإيرادات!" 😄\nيلا نرجع للشغل عشان الأرباح تزيد!',
      );
    }

    if (q.contains('ادعي') ||
        q.contains('دعاء') ||
        q.contains('رزق') ||
        q.contains('بركة')) {
      return _BotMessage(
        isUser: false,
        text:
            'اللهم بارك في رزقنا، وافتح لنا أبواب فضلك، ويسّر لنا كل عسير، وارزقنا من حيث لا نحتسب.',
      );
    }

    if (q.contains('مبدع') ||
        q.contains('بطل') ||
        q.contains('ممتاز') ||
        q.contains('رائع') ||
        q.contains('كفو') ||
        q.contains('ذكي')) {
      return _BotMessage(
        isUser: false,
        text: 'تسلم يا غالي، هذا من ذوقك! دائماً بالخدمة لرفع مستوى شغلك.',
      );
    }

    if (q.contains('من انت') ||
        q.contains('من أنت') ||
        q.contains('مين انت') ||
        q.contains('عرفني بنفسك')) {
      return _BotMessage(
        isUser: false,
        text:
            'أنا مساعد نبراس الذكي (Nebras SofT AI Ultra)، أساعدك في إدارة مبيعاتك ومخزونك وتقاريرك اليومية بسرعة وسهولة.',
      );
    }

    if (q.contains('المطور') ||
        q.contains('من صممك') ||
        q.contains('من برمجك') ||
        q.contains('الدعم الفني') ||
        q.contains('نبراس')) {
      return _BotMessage(
        isUser: false,
        text: 'تم تصميم وتطوير نظام Nebras SofT Pos بواسطة المطور نبراس SofT.\n'
            '📞 للتواصل والدعم الفني (واتساب وتليجرام): ${AppConstants.supportPhone}',
      );
    }

    if (q.contains('مع السلامة') ||
        q.contains('مع السلامه') ||
        q.contains('باي') ||
        q.contains('وداعا') ||
        q.contains('تصبح على خير')) {
      return _BotMessage(
        isUser: false,
        text: 'في أمان الله! أتمنى لك وقتاً طيباً، وأنا هنا دائماً متى ما احتجتني.',
      );
    }

    if (q.contains('بسم الله') ||
        q.contains('توكلنا على الله') ||
        q.contains('فتحنا')) {
      return _BotMessage(
        isUser: false,
        text:
            'بسم الله توكلنا على الله! اللهم افتح لنا أبواب رزقك وبارك لنا في يومنا هذا. جاهز لتسجيل أول فاتورة!',
      );
    }

    if (q.contains('قفلنا') || q.contains('خلصنا') || q.contains('انتهينا')) {
      return _BotMessage(
        isUser: false,
        text:
            'الله يعطيكم العافية على تعب اليوم! تحب أجهّز لك تقرير "تقفيل اليوم" عشان تحفظه أو ترسله واتساب؟',
        actionLabel: isCashier ? null : 'تجهيز تقفيل اليوم',
        onAction: isCashier ? null : () => _handleUserQuery('تقفيل اليوم'),
      );
    }

    if (q.contains('نصيحة') ||
        q.contains('نصيحه') ||
        q.contains('فكرة') ||
        q.contains('فكره')) {
      final tips = [
        '💡 نصيحة اليوم: راقب "الأصناف الراكدة" واعمل عليها خصم بسيط أو عرض (اشترِ 2 واحصل على خصم) لتحويلها إلى سيولة سريعة.',
        '💡 نصيحة اليوم: تابع "نواقص المخزون" أولاً بأول حتى لا تخسر عميلاً يبحث عن صنف مطلوب ومربح.',
        '💡 نصيحة اليوم: استخدم أمر "تذكير [اسم العميل]" لمتابعة الديون بلطف؛ التحصيل المنتظم يحمي رأس مال المحل.',
        '💡 نصيحة اليوم: فعّل المزامنة السحابية يومياً عند "تقفيل اليوم" لتطمئن أن بياناتك محفوظة ومحدثة على الجوال والكمبيوتر.',
      ];
      final tip = tips[DateTime.now().second % tips.length];
      return _BotMessage(isUser: false, text: tip);
    }

    if (q.contains('كم الساعة') ||
        q.contains('كم الساعه') ||
        q.contains('الوقت') ||
        q.contains('التاريخ') ||
        q.contains('تاريخ اليوم')) {
      final now = DateTime.now();
      final dateStr =
          '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      final hour12 =
          now.hour == 0 ? 12 : (now.hour > 12 ? now.hour - 12 : now.hour);
      final period = now.hour >= 12 ? 'مساءً' : 'صباحاً';
      final timeStr = '$hour12:${now.minute.toString().padLeft(2, '0')} $period';
      return _BotMessage(
        isUser: false,
        text: '📅 التاريخ: $dateStr\n⏰ الوقت الآن: $timeStr',
      );
    }

    if (q == 'مساعدة' ||
        q == 'مساعده' ||
        q.contains('ساعدني') ||
        q.contains('الاوامر') ||
        q.contains('الأوامر') ||
        q.contains('وش تقدر') ||
        q.contains('ايش تقدر')) {
      return _BotMessage(
        isUser: false,
        text: isCashier
            ? 'الأوامر المتاحة لك في وضع الكاشير:\n'
                '• "سعر [اسم المنتج]" أو مسح الباركود بالكاميرا\n'
                '• "كم [اسم المنتج]" لمعرفة المتوفر بالمخزن\n'
                '• آلة حاسبة سريعة: اكتب مثلاً 2500 * 4'
            : 'إليك أبرز ما يمكنني فعله لك:\n'
                '📊 تقارير ومحاسبة: "ميزان المراجعة"، "الأرباح والخسائر"، "السندات"، "ملخص اليوم"، "تقفيل اليوم"، "تقرير الشهر"، "تحليل المتجر"، "أفضل العملاء"، "مقارنة اليوم"، "طرق الدفع"\n'
                '📦 مخزون: "نواقص"، "الأكثر مبيعاً"، "الراكدة"، "رأس المال"، "سعر [منتج]"، "تعديل سعر [منتج] الى [رقم]"، "زود [منتج] [كمية]"\n'
                '⚡ تنفيذ فوري: "مصروف 500 كهرباء"، "قبض 2000 صيانة"، "تحصيل 5000 من [عميل]"، "تذكير [عميل]"، "كشف [عميل]"، "عميل [اسم] [رقم]"، "منتج [اسم] سعر [رقم] كمية [رقم]"\n'
                '🧮 حاسبات: "خصم 5000 10%"، "هامش 1000 1500"، أو أي عملية حسابية\n'
                '☁️ سحابة وطباعة: "مزامنة الآن"، "آخر فاتورة"',
      );
    }

    // =========================================================================
    // آلة حاسبة سريعة والبحث عن المنتجات (متاحة للجميع)
    // =========================================================================
    final calcResult = _tryQuickCalculate(q);
    if (calcResult != null) {
      return _BotMessage(isUser: false, text: calcResult);
    }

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

      final byBarcode =
          await DatabaseHelper.instance.findProductByBarcode(keyword);
      if (byBarcode != null) {
        final sale = (byBarcode['sale_price'] as num?)?.toDouble() ?? 0.0;
        final wholesale =
            (byBarcode['wholesale_price'] as num?)?.toDouble() ?? 0.0;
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

    // قفل الأوامر الإدارية والمحاسبية عن الكاشير
    if (isCashier) {
      return _BotMessage(
        isUser: false,
        text:
            'عذراً، هذا الأمر مخصص للمدير فقط في وضع الكاشير.\nيمكنك فحص الأسعار والمخزون أو استخدام الحاسبة السريعة فقط.',
      );
    }

    // =========================================================================
    // أولاً: الأوامر التنفيذية المحددة بأرقام (تُفحص قبل الكلمات العامة!)
    // =========================================================================

    // تسجيل مصروف سريع (مثال: مصروف 500 كهرباء)
    final expenseMatch =
        RegExp(r'^(?:مصروف|صرف)\s+(\d+(?:\.\d+)?)(?:\s+(.+))?$').firstMatch(q);
    if (expenseMatch != null) {
      final amount = double.tryParse(expenseMatch.group(1) ?? '') ?? 0.0;
      final note = (expenseMatch.group(2) ?? 'مصروف سريع عبر المساعد').trim();
      if (amount > 0) {
        await AccountingEngine.instance.createAndPostVoucher(
          type: 'payment',
          partyName: 'مصروفات عامة',
          partyType: 'general',
          amount: amount,
          paymentChannel: 'cash',
          notes: note,
        );
        unawaited(SupabaseSyncService.pushCashTransactionsSnapshot());
        return _BotMessage(
          isUser: false,
          text:
              'تم تسجيل المصروف وترحيل قيده المحاسبي بنجاح:\n• المبلغ: ${amount.toStringAsFixed(2)} $currency\n• البيان: $note',
          actionLabel: 'عرض الصندوق',
          onAction: () => _navigateTo(const CashboxScreen()),
        );
      }
    }

    // تسجيل إيراد / قبض سريع (مثال: قبض 2000 صيانة)
    final incomeMatch =
        RegExp(r'^(?:قبض|ايراد|إيراد)\s+(\d+(?:\.\d+)?)(?:\s+(.+))?$')
            .firstMatch(q);
    if (incomeMatch != null) {
      final amount = double.tryParse(incomeMatch.group(1) ?? '') ?? 0.0;
      final note = (incomeMatch.group(2) ?? 'إيراد سريع عبر المساعد').trim();
      if (amount > 0) {
        await AccountingEngine.instance.createAndPostVoucher(
          type: 'receipt',
          partyName: 'إيراد إضافي',
          partyType: 'general',
          amount: amount,
          paymentChannel: 'cash',
          notes: note,
        );
        unawaited(SupabaseSyncService.pushCashTransactionsSnapshot());
        return _BotMessage(
          isUser: false,
          text:
              'تم تسجيل الإيراد وترحيل قيده المحاسبي بنجاح:\n• المبلغ: ${amount.toStringAsFixed(2)} $currency\n• البيان: $note',
          actionLabel: 'عرض الصندوق',
          onAction: () => _navigateTo(const CashboxScreen()),
        );
      }
    }

    // تحصيل دفعة من عميل (سند قبض سريع: تحصيل 5000 من محمد)
    final collectMatch = RegExp(r'^تحصيل\s+(\d+(?:\.\d+)?)\s+من\s+(.+)$')
        .firstMatch(query.trim());
    if (collectMatch != null) {
      final amount = double.tryParse(collectMatch.group(1) ?? '') ?? 0.0;
      final custQuery = (collectMatch.group(2) ?? '').trim().toLowerCase();
      if (amount > 0 && custQuery.isNotEmpty) {
        final customers =
            await DatabaseHelper.instance.queryContacts(type: 'customer');
        final matched = customers
            .where((c) =>
                (c['name'] ?? '').toString().toLowerCase().contains(custQuery))
            .toList();
        if (matched.isEmpty) {
          return _BotMessage(
              isUser: false, text: 'لم أجد عميلاً باسم "$custQuery".');
        }
        final customer = matched.first;
        final custId = customer['id'] as int;
        final custName = (customer['name'] ?? '').toString();
        final oldBal = (customer['balance'] as num?)?.toDouble() ?? 0.0;
        final newBal = oldBal - amount;

        await AccountingEngine.instance.createAndPostVoucher(
          type: 'receipt',
          partyName: custName,
          partyType: 'customer',
          partyId: custId,
          amount: amount,
          paymentChannel: 'cash',
          notes: 'تحصيل سريع عبر المساعد',
        );
        unawaited(SupabaseSyncService.pushContactsSnapshot());
        unawaited(SupabaseSyncService.pushCashTransactionsSnapshot());

        return _BotMessage(
          isUser: false,
          text: 'تم تسجيل سند القبض وترحيله محاسبياً بنجاح:\n'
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

    // =========================================================================
    // ثانياً: الأوامر المحاسبية (ميزان المراجعة، الأرباح والخسائر، السندات)
    // =========================================================================
    if (q.contains('ميزان') || q.contains('مراجعة') || q.contains('كشف حساب')) {
      final rows = await ReportingService.instance.getTrialBalance();
      double sumDebit = 0.0;
      double sumCredit = 0.0;
      for (final r in rows) {
        sumDebit += ((r['total_debit'] ?? 0.0) as num).toDouble();
        sumCredit += ((r['total_credit'] ?? 0.0) as num).toDouble();
      }
      final balanced = (sumDebit - sumCredit).abs() <= 0.01;
      return _BotMessage(
        isUser: false,
        text: '📊 ملخص ميزان المراجعة ($storeName):\n'
            '• إجمالي المدين: ${sumDebit.toStringAsFixed(2)} $currency\n'
            '• إجمالي الدائن: ${sumCredit.toStringAsFixed(2)} $currency\n'
            '• الحالة: ${balanced ? "متوازن ✅" : "يوجد فرق توازن ⚠️"}',
        actionLabel: 'فتح التقارير وكشف الحساب',
        onAction: () => _openErpAction(ErpRoutes.openReports),
      );
    }

    if (q.contains('ربح') ||
        q.contains('خسار') ||
        q.contains('إيراد') ||
        q.contains('ايراد')) {
      final pnl = await ReportingService.instance.getProfitAndLossSummary();
      final rev = pnl['total_revenue'] ?? 0.0;
      final exp = pnl['total_expense'] ?? 0.0;
      final net = pnl['net_profit'] ?? 0.0;
      return _BotMessage(
        isUser: false,
        text: '📈 ملخص الأرباح والخسائر ($storeName):\n'
            '• إجمالي الإيرادات: ${rev.toStringAsFixed(2)} $currency\n'
            '• إجمالي المصروفات والتكاليف: ${exp.toStringAsFixed(2)} $currency\n'
            '• صافي الربح / الخسارة: ${net.toStringAsFixed(2)} $currency',
        actionLabel: 'فتح التقارير المحاسبية',
        onAction: () => _openErpAction(ErpRoutes.openReports),
      );
    }

    if (q.contains('سند') || q.contains('قبض') || q.contains('صرف')) {
      return _BotMessage(
        isUser: false,
        text:
            '🧾 يمكنك إصدار سندات القبض والصرف وترحيل قيودها تلقائياً من شاشة السندات المالية.',
        actionLabel: 'فتح سندات القبض والصرف',
        onAction: () => _openErpAction(ErpRoutes.openVouchers),
      );
    }

    // =========================================================================
    // ثالثاً: بقية الأوامر التحليلية والإدارية (للمدير فقط)
    // =========================================================================
    final discountMatch =
        RegExp(r'^خصم\s+(\d+(?:\.\d+)?)\s+(\d+(?:\.\d+)?)%?$').firstMatch(q);
    if (discountMatch != null) {
      final price = double.tryParse(discountMatch.group(1) ?? '') ?? 0.0;
      final pct = double.tryParse(discountMatch.group(2) ?? '') ?? 0.0;
      final discVal = price * (pct / 100.0);
      final finalPrice = price - discVal;
      return _BotMessage(
        isUser: false,
        text: 'حسبة الخصم ($pct%):\n'
            '• المبلغ الأصلي: ${price.toStringAsFixed(2)} $currency\n'
            '• قيمة الخصم: ${discVal.toStringAsFixed(2)} $currency\n'
            '• الصافي بعد الخصم: ${finalPrice.toStringAsFixed(2)} $currency',
      );
    }

    final marginMatch =
        RegExp(r'^هامش\s+(\d+(?:\.\d+)?)\s+(\d+(?:\.\d+)?)$').firstMatch(q);
    if (marginMatch != null) {
      final cost = double.tryParse(marginMatch.group(1) ?? '') ?? 0.0;
      final sell = double.tryParse(marginMatch.group(2) ?? '') ?? 0.0;
      final profit = sell - cost;
      final pct = cost > 0 ? (profit / cost) * 100.0 : 0.0;
      return _BotMessage(
        isUser: false,
        text: 'تحليل هامش الربح:\n'
            '• التكلفة: ${cost.toStringAsFixed(1)} $currency | البيع: ${sell.toStringAsFixed(1)} $currency\n'
            '• صافي الربح للقطعة: ${profit.toStringAsFixed(1)} $currency\n'
            '• نسبة الربح: ${pct.toStringAsFixed(1)}%',
      );
    }

    final editPriceMatch = RegExp(
      r'^تعديل\s+سعر\s+(.+?)\s+(?:الى|إلى)\s+(\d+(?:\.\d+)?)$',
    ).firstMatch(query.trim());
    if (editPriceMatch != null) {
      final prodQuery = (editPriceMatch.group(1) ?? '').trim().toLowerCase();
      final newPrice = double.tryParse(editPriceMatch.group(2) ?? '') ?? 0.0;
      final products = await DatabaseHelper.instance.queryAllProducts();
      final matched = products
          .where((p) =>
              (p['name'] ?? '').toString().toLowerCase().contains(prodQuery))
          .toList();
      if (matched.isEmpty) {
        return _BotMessage(
            isUser: false, text: 'لم أجد منتجاً يطابق "$prodQuery" لتعديل سعره.');
      }
      final prod = matched.first;
      await DatabaseHelper.instance
          .updateProduct(prod['id'] as int, {'sale_price': newPrice});
      unawaited(SupabaseSyncService.pushInventorySnapshot());
      return _BotMessage(
        isUser: false,
        text: 'تم تحديث سعر "${prod['name']}" ومزامنته بنجاح!\n'
            '• السعر الجديد: ${newPrice.toStringAsFixed(1)} $currency',
      );
    }

    final addStockMatch =
        RegExp(r'^(?:زود|زيادة|اضف كمية)\s+(.+?)\s+(\d+(?:\.\d+)?)$')
            .firstMatch(query.trim());
    if (addStockMatch != null) {
      final prodQuery = (addStockMatch.group(1) ?? '').trim().toLowerCase();
      final addedQty = double.tryParse(addStockMatch.group(2) ?? '') ?? 0.0;
      if (addedQty > 0) {
        final products = await DatabaseHelper.instance.queryAllProducts();
        final matched = products
            .where((p) =>
                (p['name'] ?? '').toString().toLowerCase().contains(prodQuery))
            .toList();
        if (matched.isEmpty) {
          return _BotMessage(
              isUser: false, text: 'لم أجد منتجاً يطابق "$prodQuery".');
        }
        final prod = matched.first;
        final oldQty = (prod['stock_quantity'] as num?)?.toDouble() ?? 0.0;
        final newQty = oldQty + addedQty;
        await DatabaseHelper.instance
            .updateProduct(prod['id'] as int, {'stock_quantity': newQty});
        unawaited(SupabaseSyncService.pushInventorySnapshot());
        return _BotMessage(
          isUser: false,
          text: 'تم تزويد مخزون "${prod['name']}" بنجاح!\n'
              '• السابق: ${oldQty.toInt()} | المضاف: +${addedQty.toInt()} | الحالي: ${newQty.toInt()}',
        );
      }
    }

    final addCustMatch =
        RegExp(r'^عميل\s+([^\d]+?)(?:\s+(\d{7,15}))?$').firstMatch(query.trim());
    if (addCustMatch != null) {
      final custName = (addCustMatch.group(1) ?? '').trim();
      final custPhone = (addCustMatch.group(2) ?? '').trim();
      if (custName.length >= 2) {
        await DatabaseHelper.instance.insertContact({
          'name': custName,
          'phone': custPhone,
          'address': '',
          'type': 'customer',
          'balance': 0.0,
        });
        unawaited(SupabaseSyncService.pushContactsSnapshot());
        return _BotMessage(
          isUser: false,
          text: 'تمت إضافة العميل ومزامنته بنجاح:\n'
              '• الاسم: $custName\n'
              '• الهاتف: ${custPhone.isEmpty ? 'غير مسجل' : custPhone}',
          actionLabel: 'فتح العملاء',
          onAction: () => _navigateTo(const ContactsScreen()),
        );
      }
    }

    if (q.startsWith('كشف ')) {
      final custQuery = q.replaceFirst('كشف ', '').trim();
      final customers =
          await DatabaseHelper.instance.queryContacts(type: 'customer');
      final matched = customers
          .where((c) =>
              (c['name'] ?? '').toString().toLowerCase().contains(custQuery))
          .toList();
      if (matched.isEmpty) {
        return _BotMessage(
            isUser: false, text: 'لم أجد عميلاً يطابق "$custQuery".');
      }
      final c = matched.first;
      final name = (c['name'] ?? '').toString();
      final phone = (c['phone'] ?? '-').toString();
      final bal = (c['balance'] as num?)?.toDouble() ?? 0.0;

      final db = await DatabaseHelper.instance.database;
      final invs = await db.query(
        'invoices',
        where: 'contact_name = ? AND type = ?',
        whereArgs: [name, 'sale'],
        orderBy: 'id DESC',
        limit: 5,
      );

      final buf = StringBuffer(
        'كشف حساب العميل: $name\n'
        '• الهاتف: $phone\n'
        '• الرصيد الحالي: ${bal.toStringAsFixed(2)} $currency\n',
      );
      if (invs.isEmpty) {
        buf.writeln('• لا توجد فواتير مبيعات مسجلة باسمه.');
      } else {
        buf.writeln('\nآخر ${invs.length} فواتير:');
        for (final inv in invs) {
          final tot = (inv['total'] as num?)?.toDouble() ?? 0.0;
          final rem = (inv['remaining'] as num?)?.toDouble() ?? 0.0;
          buf.writeln(
              '• ${inv['invoice_number']} — الإجمالي: ${tot.toStringAsFixed(1)} | المتبقي: ${rem.toStringAsFixed(1)}');
        }
      }
      return _BotMessage(
        isUser: false,
        text: buf.toString().trim(),
        actionLabel: 'فتح العملاء والموردين',
        onAction: () => _navigateTo(const ContactsScreen()),
      );
    }

    if (q.contains('افضل العملاء') ||
        q.contains('أفضل العملاء') ||
        q.contains('كبار العملاء')) {
      final db = await DatabaseHelper.instance.database;
      final rows = await db.rawQuery('''
        SELECT contact_name, COUNT(*) AS inv_count, COALESCE(SUM(total), 0) AS total_spent
        FROM invoices
        WHERE type = 'sale' AND contact_name IS NOT NULL AND contact_name != 'عميل نقدي'
        GROUP BY contact_name
        ORDER BY total_spent DESC
        LIMIT 5
      ''');
      if (rows.isEmpty) {
        return _BotMessage(
            isUser: false,
            text: 'لا توجد فواتير مسجلة بأسماء عملاء محددين بعد.');
      }
      final buf = StringBuffer('🏆 أفضل 5 عملاء في $storeName:\n');
      for (int i = 0; i < rows.length; i++) {
        final r = rows[i];
        final spent = (r['total_spent'] as num?)?.toDouble() ?? 0.0;
        buf.writeln(
            '${i + 1}. ${r['contact_name']} — ${r['inv_count']} فاتورة | ${spent.toStringAsFixed(1)} $currency');
      }
      return _BotMessage(isUser: false, text: buf.toString().trim());
    }

    if (q.contains('تحليل المتجر') ||
        q.contains('تقييم المحل') ||
        q.contains('صحة المتجر')) {
      final summary = await DatabaseHelper.instance.getFinancialSummary();
      final products = await DatabaseHelper.instance.queryAllProducts();
      final sales = summary['salesTotal'] ?? 0.0;
      final net = summary['netProfit'] ?? 0.0;
      final debt = summary['customersDebt'] ?? 0.0;
      final lowCount = products.where((p) {
        final stock = (p['stock_quantity'] as num?)?.toDouble() ?? 0.0;
        final minStock = (p['min_stock'] as num?)?.toDouble() ?? 2.0;
        return stock <= minStock;
      }).length;

      final marginPct = sales > 0 ? (net / sales) * 100.0 : 0.0;
      final lowPct =
          products.isNotEmpty ? (lowCount / products.length) * 100.0 : 0.0;

      String status = 'ممتاز 🟢';
      if (lowPct > 25 || (sales > 0 && debt > sales * 0.5)) {
        status = 'يحتاج انتباه 🟡';
      }
      if (net < 0) {
        status = 'حرج 🔴';
      }

      return _BotMessage(
        isUser: false,
        text: '📈 التحليل الذكي لصحة $storeName:\n'
            '• التقييم العام: $status\n'
            '• هامش صافي الربح: ${marginPct.toStringAsFixed(1)}%\n'
            '• نسبة النواقص بالمخزن: ${lowPct.toStringAsFixed(1)}% ($lowCount من ${products.length} صنف)\n'
            '• إجمالي ديون العملاء: ${debt.toStringAsFixed(2)} $currency\n\n'
            'التوصية: ${lowCount > 0 ? 'قم بتوريد الأصناف الناقصة أولاً، ' : 'مخزونك مستقر، '}${debt > 0 ? 'وتابع تحصيل الديون بأمر "تذكير [العميل]".' : 'ولا توجد ديون متأخرة.'}',
      );
    }

    if (q.contains('تقفيل') ||
        q.contains('اغلاق') ||
        q.contains('إغلاق') ||
        q.contains('تقرير واتساب')) {
      final today = DateTime.now().toIso8601String().split('T').first;
      final summary =
          await DatabaseHelper.instance.getFinancialSummary(datePrefix: today);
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

    if (q.startsWith('تذكير ')) {
      final custQuery = q.replaceFirst('تذكير ', '').trim();
      final customers =
          await DatabaseHelper.instance.queryContacts(type: 'customer');
      final matched = customers
          .where((c) =>
              (c['name'] ?? '').toString().toLowerCase().contains(custQuery))
          .toList();
      if (matched.isEmpty) {
        return _BotMessage(
            isUser: false, text: 'لم أجد عميلاً يطابق "$custQuery".');
      }
      final customer = matched.first;
      final custName = (customer['name'] ?? '').toString();
      final phone = (customer['phone'] ?? '')
          .toString()
          .replaceAll(RegExp(r'[^0-9]'), '');
      final bal = (customer['balance'] as num?)?.toDouble() ?? 0.0;

      if (bal <= 0) {
        return _BotMessage(
            isUser: false,
            text:
                'العميل "$custName" لا يوجد عليه أي دين حالياً (الرصيد: ${bal.toStringAsFixed(2)} $currency).');
      }
      if (phone.isEmpty) {
        return _BotMessage(
            isUser: false,
            text:
                'العميل "$custName" عليه رصيد ${bal.toStringAsFixed(2)} $currency، لكن لا يوجد رقم هاتف مسجل له.');
      }

      final fullPhone = phone.startsWith('967') ? phone : '967$phone';
      final reminderMsg =
          'السلام عليكم أخي $custName، نذكركم بلطف بأن الرصيد المتبقي عليكم لدى $storeName هو ${bal.toStringAsFixed(2)} $currency. شكراً لتعاملكم معنا.';

      return _BotMessage(
        isUser: false,
        text:
            'تم تجهيز رسالة التذكير للعميل "$custName" (الرصيد: ${bal.toStringAsFixed(2)} $currency).',
        actionLabel: 'إرسال التذكير عبر واتساب',
        onAction: () async {
          final uri = Uri.parse(
              'https://wa.me/$fullPhone?text=${Uri.encodeComponent(reminderMsg)}');
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        },
      );
    }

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
        return _BotMessage(
            isUser: false,
            text: 'ممتاز! جميع الأصناف المتوفرة في المخزن عليها حركة بيع.');
      }

      final buf = StringBuffer('أصناف راكدة (متوفرة ولم تُبع منها أي حبة):\n');
      for (final r in rows) {
        final qty = (r['stock_quantity'] as num?)?.toDouble() ?? 0.0;
        final price = (r['sale_price'] as num?)?.toDouble() ?? 0.0;
        buf.writeln(
            '• ${r['name']} — الكمية: ${qty.toInt()} | السعر: ${price.toStringAsFixed(1)} $currency');
      }
      return _BotMessage(isUser: false, text: buf.toString().trim());
    }

    if (q.contains('الشهر') || q.contains('شهري')) {
      final now = DateTime.now();
      final monthPrefix =
          '${now.year}-${now.month.toString().padLeft(2, '0')}';
      final summary = await DatabaseHelper.instance
          .getFinancialSummary(datePrefix: monthPrefix);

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

    if (q.contains('طرق الدفع') || q.contains('محافظ') || q.contains('كاش')) {
      final db = await DatabaseHelper.instance.database;
      final rows = await db.rawQuery('''
        SELECT payment_method, COUNT(*) AS cnt, COALESCE(SUM(total), 0) AS sum_total
        FROM invoices
        WHERE type = 'sale'
        GROUP BY payment_method
      ''');

      if (rows.isEmpty) {
        return _BotMessage(
            isUser: false,
            text: 'لا توجد فواتير مبيعات مسجلة لتحليل طرق الدفع.');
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
        buf.writeln(
            '• $label: $cnt فاتورة — ${total.toStringAsFixed(2)} $currency');
      }
      return _BotMessage(isUser: false, text: buf.toString().trim());
    }

    if (q.contains('اكثر') ||
        q.contains('أكثر') ||
        q.contains('الافضل') ||
        q.contains('الأفضل')) {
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
        return _BotMessage(
            isUser: false,
            text: 'لا توجد بيانات مبيعات كافية لتحليل الأكثر مبيعاً بعد.');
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

    if (q.contains('مقارن') || q.contains('امس') || q.contains('أمس')) {
      final now = DateTime.now();
      final todayStr = now.toIso8601String().split('T').first;
      final yesterdayStr = now
          .subtract(const Duration(days: 1))
          .toIso8601String()
          .split('T')
          .first;

      final todaySum = await DatabaseHelper.instance
          .getFinancialSummary(datePrefix: todayStr);
      final yestSum = await DatabaseHelper.instance
          .getFinancialSummary(datePrefix: yesterdayStr);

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

    if (q.contains('راس المال') ||
        q.contains('رأس المال') ||
        q.contains('قيمة المخزون')) {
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

    if (q.contains('اخر فاتورة') ||
        q.contains('آخر فاتورة') ||
        q.contains('اطبع')) {
      final sales = await DatabaseHelper.instance.queryInvoices(type: 'sale');
      if (sales.isEmpty) {
        return _BotMessage(
            isUser: false, text: 'لا توجد فواتير مبيعات مسجلة حتى الآن.');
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

    if (q.contains('مزامن') || q.contains('سحاب') || q.contains('تحديث السيرفر')) {
      final ok = await SupabaseSyncService.syncNow();
      return _BotMessage(
        isUser: false,
        text: ok
            ? 'تمت المزامنة الشاملة مع السحابة بنجاح!\n${SupabaseSyncService.lastSyncStatus.value}'
            : 'تعذر الاتصال بالسيرفر حالياً، تأكد من الإنترنت ومفتاح الربط في الإعدادات.',
      );
    }

    if (q.contains('ملخص') ||
        q.contains('اليوم') ||
        q.contains('مبيعات') ||
        q.contains('ارباح') ||
        q.contains('أرباح')) {
      final today = DateTime.now().toIso8601String().split('T').first;
      final summary =
          await DatabaseHelper.instance.getFinancialSummary(datePrefix: today);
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

    if (q.contains('نواقص') ||
        q.contains('ناقص') ||
        q.contains('مخزون') ||
        q.contains('جرد')) {
      final products = await DatabaseHelper.instance.queryAllProducts();
      final lowItems = products.where((p) {
        final stock = (p['stock_quantity'] as num?)?.toDouble() ?? 0.0;
        final minStock = (p['min_stock'] as num?)?.toDouble() ?? 2.0;
        return stock <= minStock;
      }).toList();

      if (lowItems.isEmpty) {
        return _BotMessage(
          isUser: false,
          text:
              'المخزون ممتاز! لا توجد أصناف وصلت لحد التنبيه حالياً (إجمالي الأصناف: ${products.length}).',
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

    if (q.contains('ديون') ||
        q.contains('عملاء') ||
        q.contains('موردين') ||
        q.contains('رصيد')) {
      final summary = await DatabaseHelper.instance.getFinancialSummary();
      final custDebt = summary['customersDebt'] ?? 0.0;
      final suppDebt = summary['suppliersDebt'] ?? 0.0;
      final customers =
          await DatabaseHelper.instance.queryContacts(type: 'customer');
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

    if (q.contains('اضف منتج') ||
        q.contains('أضف منتج') ||
        q.contains('منتج جديد')) {
      return _BotMessage(
        isUser: false,
        text: 'اضغط بالأسفل لإضافة منتج جديد مباشرة.',
        actionLabel: 'إضافة منتج الآن',
        onAction: () =>
            _navigateTo(const InventoryScreen(openAddDialogOnStart: true)),
      );
    }

    if (q.contains('كلمة مرور') ||
        q.contains('كلمات المرور') ||
        q.contains('صلاحيات')) {
      return _BotMessage(
        isUser: false,
        text:
            'يمكنك تعيين أو تعديل كلمات مرور الكاشير والمدير المحاسبي من هنا:',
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
        text:
            'وجدت الصنف "${p['name']}":\n• سعر البيع: ${sale.toStringAsFixed(1)} $currency\n• الكمية المتوفرة: ${stock.toInt()}',
      );
    }

    return _BotMessage(
      isUser: false,
      text:
          'لم أفهم الطلب تماماً. اكتب "مساعدة" لعرض جميع الأوامر، أو جرّب:\n'
          '• تقفيل اليوم • ميزان المراجعة • الأرباح والخسائر\n'
          '• السندات • تحليل المتجر • أفضل العملاء\n'
          '• مصروف 500 كهرباء • تحصيل 5000 من [اسم العميل]\n'
          '• تعديل سعر [منتج] الى 2000 • زود [منتج] 15',
    );
  }

  Widget _buildQuickChip(String label, IconData icon) {
    return Padding(
      padding: const EdgeInsets.only(left: 6),
      child: ActionChip(
        avatar: Icon(icon, size: 16, color: AppConstants.primaryBlue),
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
          color: AppConstants.surfaceBg,
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: const BoxDecoration(
                color: AppConstants.primaryBlue,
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
                          isCashier
                              ? 'مساعد نبراس (وضع الكاشير)'
                              : 'مساعد نبراس الذكي Ultra',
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
                            style: const TextStyle(
                                color: Color(0xFFDBEAFE), fontSize: 11),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'مسح المحادثة',
                    icon: const Icon(Icons.delete_sweep_outlined,
                        color: Colors.white70),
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
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  children: [
                    _buildQuickChip('تقفيل اليوم', Icons.summarize_outlined),
                    _buildQuickChip('ميزان المراجعة', Icons.balance),
                    _buildQuickChip('الأرباح والخسائر', Icons.trending_up),
                    _buildQuickChip('السندات', Icons.request_quote_outlined),
                    _buildQuickChip('تحليل المتجر', Icons.analytics_outlined),
                    _buildQuickChip(
                        'أفضل العملاء', Icons.workspace_premium_outlined),
                    _buildQuickChip('تقرير الشهر', Icons.calendar_month_outlined),
                    _buildQuickChip('طرق الدفع', Icons.payments_outlined),
                    _buildQuickChip('الأكثر مبيعاً', Icons.star_outline_rounded),
                    _buildQuickChip('الراكدة', Icons.inventory_2_outlined),
                    _buildQuickChip('مقارنة اليوم', Icons.compare_arrows_rounded),
                    _buildQuickChip(
                        'رأس المال', Icons.account_balance_outlined),
                    _buildQuickChip('آخر فاتورة', Icons.receipt_long_outlined),
                    _buildQuickChip(
                        'نواقص المخزون', Icons.warning_amber_rounded),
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
                              ? AppConstants.primaryBlue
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
                                color: msg.isUser
                                    ? Colors.white
                                    : AppConstants.darkText,
                                fontSize: 13.5,
                                height: 1.5,
                              ),
                            ),
                            if (msg.actionLabel != null &&
                                msg.onAction != null) ...[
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
                      icon: const Icon(Icons.qr_code_scanner,
                          color: AppConstants.accentTeal),
                    ),
                    IconButton(
                      tooltip: 'تحدث بالصوت',
                      onPressed: _toggleVoice,
                      icon: Icon(
                        _isListening ? Icons.mic : Icons.mic_none_rounded,
                        color: _isListening
                            ? AppConstants.dangerRed
                            : AppConstants.primaryBlue,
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
                            : 'مثال: تقفيل اليوم، ميزان المراجعة، السندات...',
                        isDense: true,
                        filled: true,
                        fillColor: AppConstants.surfaceBg,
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
                      backgroundColor: AppConstants.primaryBlue,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () => _handleUserQuery(_inputCtrl.text),
                    icon: const Icon(Icons.send_rounded),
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

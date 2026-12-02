import 'dart:math';
import 'package:flutter/material.dart';

class _ChatMessage {
  final String text;
  final bool isUser;
  final DateTime time;

  const _ChatMessage({
    required this.text,
    required this.isUser,
    required this.time,
  });
}

class SmartAssistantEngine {
  final Random _random = Random();

  String _pick(List<String> options) {
    return options[_random.nextInt(options.length)];
  }

  String _normalize(String input) {
    return input
        .toLowerCase()
        .replaceAll(RegExp(r'[ًٌٍَُِّْـ]'), '')
        .replaceAll('أ', 'ا')
        .replaceAll('إ', 'ا')
        .replaceAll('آ', 'ا')
        .replaceAll('ة', 'ه')
        .replaceAll('ى', 'ي')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  bool _containsAny(String text, List<String> keywords) {
    for (final kw in keywords) {
      if (text.contains(_normalize(kw))) return true;
    }
    return false;
  }

  String reply(String userMessage, {DateTime? now}) {
    final clean = _normalize(userMessage);
    if (clean.isEmpty) {
      return _pick([
        'أهلاً بك، اكتب سؤالك أو الأمر الذي تريد تنفيذه في النظام.',
        'أنا جاهز يا غالي، كيف أقدر أساعدك اليوم؟',
      ]);
    }

    // 1. أسئلة الهوية والمصمّم
    if (_containsAny(clean, [
      'من صممك',
      'مين صممك',
      'من برمجك',
      'مين برمجك',
      'من طورك',
      'مين طورك',
      'صانعك',
      'مطورك',
    ])) {
      return 'لقد صممني المهندس أبو نبراس أحمد البدوي، لأكون مساعداً ذكياً لنظام Nebras SofT Pos وأخدمك في أعمالك اليومية.';
    }

    if (_containsAny(clean, [
      'من انت',
      'مين انت',
      'ما اسمك',
      'شو اسمك',
      'عرفني عنك',
    ])) {
      return 'أنا المساعد الذكي لنظام Nebras SofT Pos، وقد صممني المهندس أبو نبراس أحمد البدوي لمساعدتك في إدارة المبيعات والمخزون والباركود والإجابة عن استفساراتك.';
    }

    // 2. التحيات الصباحية والمسائية والسلام
    final hour = (now ?? DateTime.now()).hour;
    final timeGreeting =
        hour < 12 ? 'صباح الخير والبركة' : 'مساء الخير والسرور';

    if (_containsAny(
        clean, ['صباح الخير', 'صباح النور', 'صباح الفل', 'يسعد صباحك'])) {
      return _pick([
        'صباح النور والسرور! أهلاً بك في Nebras SofT Pos، كيف نبدأ يومنا اليوم؟',
        'صباح الخير والبركة، جعل الله صباحك مليئاً بالرزق والتوفيق. كيف أقدر أساعدك؟',
      ]);
    }

    if (_containsAny(clean, [
      'مساء الخير',
      'مساء النور',
      'مساء الفل',
      'مساء الجمال',
      'يسعد مساك',
      'مساكم الله بالخير',
    ])) {
      return _pick([
        'مساء الفل والياسمين! أهلاً بك، كيف أقدر أخدمك في النظام الآن؟',
        'مساء النور والسرور، يعطيك العافية. بأي شيء أساعدك اليوم؟',
      ]);
    }

    if (_containsAny(clean, [
      'السلام عليكم',
      'سلام عليكم',
      'وعليكم السلام',
      'مرحبا',
      'اهلا',
      'اهلين',
      'هلا',
      'هاي',
      'hello',
      'hi',
    ])) {
      return _pick([
        'وعليكم السلام ورحمة الله وبركاته! $timeGreeting، أهلاً بك في Nebras SofT Pos.',
        'أهلاً وسهلاً بك! نورت النظام، كيف أقدر أساعدك اليوم؟',
      ]);
    }

    // 3. الاطمئنان والشكر وكلمات التقدير
    if (_containsAny(clean, [
      'كيف حالك',
      'كيفك',
      'شلونك',
      'عامل ايه',
      'اخبارك',
      'كيف امورك',
    ])) {
      return _pick([
        'الحمد لله بأتم حال وجاهز لخدمتك! وأنت كيف حالك وكيف سير العمل اليوم؟',
        'بخير وعافية ما دام شغلك ماشي تمام، آمرني بما تحتاجه.',
      ]);
    }

    if (_containsAny(clean, [
      'شكرا',
      'مشكور',
      'تسلم',
      'يعطيك العافيه',
      'بارك الله فيك',
      'احسنت',
      'رائع',
      'ممتاز',
      'تمام',
    ])) {
      return _pick([
        'العفو يا غالي، هذا واجبي ودائماً في الخدمة.',
        'الله يعافيك ويسلمك، ولو احتجت أي شيء ثاني أنا موجود.',
        'على الرحب والسعة، بالتوفيق في عملك.',
      ]);
    }

    // 4. ردود تمهيدية وحشو ذكي لطلبات العمل
    if (_containsAny(clean, ['انتظر', 'لحظه', 'ثواني', 'طيب', 'حسنا'])) {
      return _pick([
        'خذ راحتك، أنا جاهز متى ما تحب نكمل.',
        'تمام، منتظرك؛ قل لي وش الخطوة الجاية.',
      ]);
    }

    // 5. ربط سياقي سريع بمزايا النظام المحاسبي
    if (_containsAny(
        clean, ['باركود', 'كرتون', 'تسلسلي', 'ماسح', 'usb'])) {
      return 'أبشر، يدعم النظام الباركود الموحّد والباركود التسلسلي للكرتون من 1 إلى العدد المطلوب، مع تتبع المتبقي وقارئ الباركود USB على الويندوز.';
    }

    if (_containsAny(clean, ['فاتوره', 'مبيعات', 'مخزون', 'منتج', 'صنف'])) {
      return 'تمام، يمكنك إدارة الأصناف والكميات والفواتير مباشرة من القوائم الرئيسية؛ حدّد العملية التي تريدها لأرشدك إليها.';
    }

    // 6. رد افتراضي لطيف يحافظ على الانسيابية
    return _pick([
      'وصلت فكرتك يا غالي؛ وضّح لي المطلوب بدقة أكثر وسأساعدك فيه مباشرة.',
      'أهلاً بك، أقدر أساعدك في أمور النظام المحاسبي، الباركود، أو الردود السريعة—ماذا تقصد بالضبط؟',
    ]);
  }
}

/// يغلّف واجهة النظام الرئيسية فقط، ولا يظهر في شاشات الدخول أو الشاشات المؤقتة.
class NebrasAssistantOverlay extends StatefulWidget {
  final Widget child;
  final bool showAssistant;
  final SmartAssistantEngine? engine;

  const NebrasAssistantOverlay({
    super.key,
    required this.child,
    required this.showAssistant,
    this.engine,
  });

  @override
  State<NebrasAssistantOverlay> createState() => _NebrasAssistantOverlayState();
}

class _NebrasAssistantOverlayState extends State<NebrasAssistantOverlay> {
  late final SmartAssistantEngine _engine;
  final TextEditingController _msgController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  bool _isOpen = false;
  Offset _botOffset = const Offset(16, 88);
  final List<_ChatMessage> _messages = [
    _ChatMessage(
      text:
          'أهلاً بك في نظام Nebras SofT Pos! أنا مساعدك الذكي على الطرف، اكتب تحيتك أو سؤالك في أي وقت.',
      isUser: false,
      time: DateTime.now(),
    ),
  ];

  @override
  void initState() {
    super.initState();
    _engine = widget.engine ?? SmartAssistantEngine();
  }

  @override
  void dispose() {
    _msgController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _sendText(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return;

    final replyText = _engine.reply(text, now: DateTime.now());
    setState(() {
      _messages
          .add(_ChatMessage(text: text, isUser: true, time: DateTime.now()));
      _messages.add(
          _ChatMessage(text: replyText, isUser: false, time: DateTime.now()));
      _msgController.clear();
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent + 120,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Widget _buildChatPanel(BuildContext context) {
    return Positioned(
      left: 16,
      bottom: 84,
      child: Material(
        elevation: 10,
        borderRadius: BorderRadius.circular(18),
        color: Colors.white,
        child: Container(
          width: 340,
          height: 410,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
                color: const Color(0xFF1545B5).withValues(alpha: 0.25)),
          ),
          child: Column(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: const BoxDecoration(
                  color: Color(0xFF1545B5),
                  borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
                ),
                child: Row(
                  children: [
                    const CircleAvatar(
                      radius: 15,
                      backgroundColor: Colors.white,
                      child: Icon(Icons.smart_toy,
                          color: Color(0xFF1545B5), size: 18),
                    ),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'مساعد نبراس الذكي',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 13.5,
                            ),
                          ),
                          Text(
                            'متصل داخل النظام',
                            style:
                                TextStyle(color: Colors.white70, fontSize: 10.5),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close,
                          color: Colors.white, size: 18),
                      onPressed: () => setState(() => _isOpen = false),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                    ),
                  ],
                ),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Row(
                  children: [
                    _QuickChip(
                        label: 'مساء الفل',
                        onTap: () => _sendText('مساء الفل')),
                    const SizedBox(width: 6),
                    _QuickChip(
                        label: 'من صممك؟',
                        onTap: () => _sendText('من صممك؟')),
                    const SizedBox(width: 6),
                    _QuickChip(
                        label: 'الباركود التسلسلي',
                        onTap: () =>
                            _sendText('كيف يعمل الباركود التسلسلي؟')),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView.builder(
                  controller: _scrollController,
                  padding: const EdgeInsets.all(10),
                  itemCount: _messages.length,
                  itemBuilder: (_, index) {
                    final m = _messages[index];
                    return Align(
                      alignment:
                          m.isUser ? Alignment.centerRight : Alignment.centerLeft,
                      child: Container(
                        margin: const EdgeInsets.symmetric(vertical: 4),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 11, vertical: 8),
                        constraints: const BoxConstraints(maxWidth: 250),
                        decoration: BoxDecoration(
                          color: m.isUser
                              ? const Color(0xFF1545B5)
                              : Colors.grey.shade100,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          m.text,
                          style: TextStyle(
                            color: m.isUser ? Colors.white : Colors.black87,
                            fontSize: 12.5,
                            height: 1.4,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.all(8),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _msgController,
                        textInputAction: TextInputAction.send,
                        onSubmitted: _sendText,
                        decoration: InputDecoration(
                          hintText: 'اكتب رسالتك هنا...',
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 9),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton.filled(
                      style: IconButton.styleFrom(
                        backgroundColor: const Color(0xFF1545B5),
                      ),
                      onPressed: () => _sendText(_msgController.text),
                      icon:
                          const Icon(Icons.send, size: 18, color: Colors.white),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.showAssistant) {
      return widget.child;
    }

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Stack(
        children: [
          widget.child,
          if (_isOpen) _buildChatPanel(context),
          Positioned(
            left: _botOffset.dx,
            bottom: _botOffset.dy,
            child: GestureDetector(
              onPanUpdate: (details) {
                setState(() {
                  final nextX =
                      (_botOffset.dx + details.delta.dx).clamp(8.0, 280.0);
                  final nextY =
                      (_botOffset.dy - details.delta.dy).clamp(16.0, 520.0);
                  _botOffset = Offset(nextX, nextY);
                });
              },
              onTap: () => setState(() => _isOpen = !_isOpen),
              child: Material(
                elevation: 8,
                shape: const CircleBorder(),
                color: const Color(0xFF1545B5),
                child: Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                  child: Icon(
                    _isOpen
                        ? Icons.keyboard_arrow_down
                        : Icons.smart_toy_rounded,
                    color: Colors.white,
                    size: 28,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickChip extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _QuickChip({
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: const Color(0xFF1545B5).withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(
          label,
          style: const TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: Color(0xFF1545B5),
          ),
        ),
      ),
    );
  }
}

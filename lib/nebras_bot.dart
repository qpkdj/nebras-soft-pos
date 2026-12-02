import 'dart:math';
import 'package:flutter/material.dart';

class _BotMessage {
  final String text;
  final bool isUser;
  const _BotMessage({required this.text, required this.isUser});
}

class NebrasSmartEngine {
  final Random _random = Random();

  String _pick(List<String> list) => list[_random.nextInt(list.length)];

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

  bool _has(String text, List<String> words) {
    for (final w in words) {
      if (text.contains(_normalize(w))) return true;
    }
    return false;
  }

  String reply(String input) {
    final clean = _normalize(input);
    if (clean.isEmpty) {
      return _pick([
        'أهلاً بك يا غالي، اكتب سؤالك أو تحيتك وأنا جاهز.',
        'تحت أمرك، كيف أقدر أساعدك في النظام اليوم؟',
      ]);
    }

    if (_has(clean, [
      'من صممك', 'مين صممك', 'من برمجك', 'مين برمجك',
      'من طورك', 'مين طورك', 'صانعك', 'مطورك',
    ])) {
      return 'لقد صممني المهندس أبو نبراس أحمد البدوي، لأكون المساعد الذكي لنظام Nebras SofT Pos وأخدمك في أعمالك اليومية.';
    }

    if (_has(clean, ['من انت', 'مين انت', 'ما اسمك', 'شو اسمك', 'عرفني عنك'])) {
      return 'أنا مساعد نبراس الذكي، صممني المهندس أبو نبراس أحمد البدوي لمساعدتك في المبيعات والمخزون والباركود والإجابة عن استفساراتك.';
    }

    final hour = DateTime.now().hour;
    final period = hour < 12 ? 'صباح الخير والبركة' : 'مساء الخير والسرور';

    if (_has(clean, ['صباح الخير', 'صباح النور', 'صباح الفل', 'يسعد صباحك'])) {
      return _pick([
        'صباح النور والسرور! أهلاً بك في Nebras SofT Pos، يومك سعيد ومليء بالرزق.',
        'صباح الفل والياسمين، كيف نبدأ شغلنا اليوم؟',
      ]);
    }

    if (_has(clean, ['مساء الخير', 'مساء النور', 'مساء الفل', 'مساء الجمال', 'يسعد مساك'])) {
      return _pick([
        'مساء الفل والياسمين! نورت النظام، كيف أقدر أخدمك الآن؟',
        'مساء النور والسرور، يعطيك العافية. آمرني بما تحتاجه.',
      ]);
    }

    if (_has(clean, ['السلام عليكم', 'سلام عليكم', 'مرحبا', 'اهلا', 'اهلين', 'هلا', 'هاي', 'hello', 'hi'])) {
      return _pick([
        'وعليكم السلام ورحمة الله وبركاته! $period، أهلاً بك في Nebras SofT Pos.',
        'أهلاً وسهلاً بك يا غالي، كيف أقدر أساعدك اليوم؟',
      ]);
    }

    if (_has(clean, ['كيف حالك', 'كيفك', 'شلونك', 'اخبارك', 'عامل ايه'])) {
      return _pick([
        'الحمد لله بأتم حال وجاهز لخدمتك! وأنت كيف حالك وكيف الشغل اليوم؟',
        'بخير وعافية ما دام شغلك ماشي تمام، كيف أساعدك؟',
      ]);
    }

    if (_has(clean, ['شكرا', 'مشكور', 'تسلم', 'يعطيك العافيه', 'بارك الله فيك', 'احسنت', 'ممتاز'])) {
      return _pick([
        'العفو يا غالي، هذا واجبي ودائماً في الخدمة.',
        'الله يعافيك ويسلمك، بالتوفيق في عملك.',
      ]);
    }

    if (_has(clean, ['باركود', 'كرتون', 'تسلسلي', 'usb', 'ماسح'])) {
      return 'أبشر! يدعم النظام الباركود الموحّد والباركود التسلسلي لكل حبة في الكرتون (1 ← العدد)، مع تنبيه تلقائي للباركود المباع وعداد المتبقي ودعم قارئ USB.';
    }

    if (_has(clean, ['فاتوره', 'مبيعات', 'مخزون', 'منتج', 'محفظه'])) {
      return 'تمام، يمكنك إدارة المبيعات والمخزون والمحافظ الإلكترونية من القائمة الرئيسية؛ حدّد ما تريده لأرشدك فوراً.';
    }

    return _pick([
      'وصلت فكرتك يا غالي، وضّح لي المطلوب أكثر وسأساعدك مباشرة.',
      'أهلاً بك، أقدر أساعدك في أمور النظام المحاسبي والباركود والردود السريعة—بماذا أخدمك؟',
    ]);
  }
}

class FloatingDraggableBotButton extends StatefulWidget {
  final GlobalKey<NavigatorState> navigatorKey;

  const FloatingDraggableBotButton({
    super.key,
    required this.navigatorKey,
  });

  @override
  State<FloatingDraggableBotButton> createState() => _FloatingDraggableBotButtonState();
}

class _FloatingDraggableBotButtonState extends State<FloatingDraggableBotButton> {
  final NebrasSmartEngine _engine = NebrasSmartEngine();
  final TextEditingController _ctrl = TextEditingController();
  final ScrollController _scroll = ScrollController();

  Offset _offset = const Offset(16, 86);
  bool _isOpen = false;
  final List<_BotMessage> _messages = [
    const _BotMessage(
      text: 'أهلاً بك في Nebras SofT Pos! أنا مساعدك الذكي، اكتب تحيتك أو سؤالك في أي وقت.',
      isUser: false,
    ),
  ];

  @override
  void dispose() {
    _ctrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _send(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return;
    final ans = _engine.reply(text);
    setState(() {
      _messages.add(_BotMessage(text: text, isUser: true));
      _messages.add(_BotMessage(text: ans, isUser: false));
      _ctrl.clear();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent + 120,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Stack(
        children: [
          if (_isOpen)
            Positioned(
              left: 16,
              bottom: 84,
              child: Material(
                elevation: 12,
                borderRadius: BorderRadius.circular(18),
                color: Colors.white,
                child: Container(
                  width: 330,
                  height: 400,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: const Color(0xFF1545B5).withAlpha(60)),
                  ),
                  child: Column(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: const BoxDecoration(
                          color: Color(0xFF1545B5),
                          borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
                        ),
                        child: Row(
                          children: [
                            const CircleAvatar(
                              radius: 15,
                              backgroundColor: Colors.white,
                              child: Icon(Icons.smart_toy, color: Color(0xFF1545B5), size: 18),
                            ),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text(
                                'مساعد نبراس الذكي',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.close, color: Colors.white, size: 18),
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(),
                              onPressed: () => setState(() => _isOpen = false),
                            ),
                          ],
                        ),
                      ),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                        child: Row(
                          children: [
                            ActionChip(label: const Text('مساء الفل', style: TextStyle(fontSize: 11.5)), onPressed: () => _send('مساء الفل')),
                            const SizedBox(width: 6),
                            ActionChip(label: const Text('من صممك؟', style: TextStyle(fontSize: 11.5)), onPressed: () => _send('من صممك؟')),
                            const SizedBox(width: 6),
                            ActionChip(label: const Text('الباركود التسلسلي', style: TextStyle(fontSize: 11.5)), onPressed: () => _send('الباركود التسلسلي')),
                          ],
                        ),
                      ),
                      const Divider(height: 1),
                      Expanded(
                        child: ListView.builder(
                          controller: _scroll,
                          padding: const EdgeInsets.all(10),
                          itemCount: _messages.length,
                          itemBuilder: (_, idx) {
                            final m = _messages[idx];
                            return Align(
                              alignment: m.isUser ? Alignment.centerRight : Alignment.centerLeft,
                              child: Container(
                                margin: const EdgeInsets.symmetric(vertical: 4),
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                constraints: const BoxConstraints(maxWidth: 245),
                                decoration: BoxDecoration(
                                  color: m.isUser ? const Color(0xFF1545B5) : const Color(0xFFF3F4F6),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  m.text,
                                  style: TextStyle(
                                    color: m.isUser ? Colors.white : Colors.black87,
                                    fontSize: 12.5,
                                    height: 1.35,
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
                                controller: _ctrl,
                                onSubmitted: _send,
                                decoration: InputDecoration(
                                  hintText: 'اكتب رسالتك...',
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            IconButton.filled(
                              style: IconButton.styleFrom(backgroundColor: const Color(0xFF1545B5)),
                              onPressed: () => _send(_ctrl.text),
                              icon: const Icon(Icons.send, size: 18, color: Colors.white),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          Positioned(
            left: _offset.dx,
            bottom: _offset.dy,
            child: GestureDetector(
              onPanUpdate: (d) {
                setState(() {
                  _offset = Offset(
                    (_offset.dx + d.delta.dx).clamp(8.0, 300.0),
                    (_offset.dy - d.delta.dy).clamp(16.0, 520.0),
                  );
                });
              },
              onTap: () => setState(() => _isOpen = !_isOpen),
              child: Material(
                elevation: 8,
                shape: const CircleBorder(),
                color: const Color(0xFF1545B5),
                child: Container(
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                  child: Icon(
                    _isOpen ? Icons.keyboard_arrow_down : Icons.smart_toy_rounded,
                    color: Colors.white,
                    size: 27,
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

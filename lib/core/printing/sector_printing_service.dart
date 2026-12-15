import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../database/database_helper.dart';
import '../database/sector_and_activation_db.dart';

class ReceiptPrintItem {
  final String name;
  final String barcode;
  final double quantity;
  final double unitPrice;
  final double lineTotal;
  final Map<String, dynamic> sectorAttributes;

  ReceiptPrintItem({
    required this.name,
    this.barcode = '',
    required this.quantity,
    required this.unitPrice,
    required this.lineTotal,
    this.sectorAttributes = const {},
  });
}

class SectorPrintingService {
  SectorPrintingService._();

  /// تحميل خط عربي متوافق مع PDF (من الأصول المحلية أو Google Fonts مع بديل أوفلاين)
  static Future> _loadArabicFonts() async {
    try {
      final regData = await rootBundle.load('assets/fonts/Cairo-Regular.ttf');
      final boldData = await rootBundle.load('assets/fonts/Cairo-Bold.ttf');
      return {
        'regular': pw.Font.ttf(regData),
        'bold': pw.Font.ttf(boldData),
      };
    } catch (_) {
      try {
        final regular = await PdfGoogleFonts.cairoRegular();
        final bold = await PdfGoogleFonts.cairoBold();
        return {'regular': regular, 'bold': bold};
      } catch (_) {
        return {
          'regular': pw.Font.helvetica(),
          'bold': pw.Font.helveticaBold(),
        };
      }
    }
  }

  /// جلب بيانات الترويسة (اسم المنشأة والهاتف) من قاعدة البيانات المحلية
  static Future> _getStoreHeaderInfo() async {
    final db = await DatabaseHelper.instance.database;
    final rows = await db.query('settings');
    final map = <String, String>{};
    for (final r in rows) {
      final k = r['key']?.toString() ?? '';
      final v = r['value']?.toString() ?? '';
      if (k.isNotEmpty) map[k] = v;
    }
    return {
      'storeName': map['registered_owner_name']?.isNotEmpty == true
          ? map['registered_owner_name']!
          : 'نبراس SofT POS',
      'storePhone': map['registered_phone'] ?? '',
      'agentName': map['activated_by_agent_name'] ?? '',
    };
  }

  /// استخراج الأسطر التفصيلية لمواصفات الصنف حسب القطاع للطباعة في الفاتورة
  static List<String> _buildItemSectorLines(
    BusinessSector sector,
    Map<String, dynamic> attrs,
  ) {
    if (attrs.isEmpty) return [];
    final lines = <String>[];

    switch (sector) {
      case BusinessSector.medical:
        final exp = attrs['expiry_date']?.toString().trim() ?? '';
        final batch = attrs['batch_number']?.toString().trim() ?? '';
        final sci = attrs['scientific_name']?.toString().trim() ?? '';
        if (exp.isNotEmpty || batch.isNotEmpty) {
          lines.add(
            [
              if (exp.isNotEmpty) 'تاريخ الانتهاء (EXP): $exp',
              if (batch.isNotEmpty) 'التشغيلة: $batch',
            ].join('  |  '),
          );
        }
        if (sci.isNotEmpty) {
          lines.add('الاسم العلمي: $sci');
        }
        break;

      case BusinessSector.spareParts:
        final oem = attrs['oem_number']?.toString().trim() ?? '';
        final cond = attrs['part_condition']?.toString().trim() ?? '';
        final model = attrs['model_number']?.toString().trim() ?? '';
        if (oem.isNotEmpty || cond.isNotEmpty) {
          lines.add(
            [
              if (oem.isNotEmpty) 'رقم القطعة (OEM): $oem',
              if (cond.isNotEmpty) 'الحالة: $cond',
            ].join('  |  '),
          );
        }
        if (model.isNotEmpty) {
          lines.add('الموديل المتوافق: $model');
        }
        break;

      case BusinessSector.homeAppliances:
        final serial = attrs['serial_imei']?.toString().trim() ?? '';
        final warranty = attrs['warranty_months']?.toString().trim() ?? '';
        final model = attrs['model_number']?.toString().trim() ?? '';
        if (serial.isNotEmpty) {
          lines.add('الرقم التسلسلي (S/N): $serial');
        }
        if (warranty.isNotEmpty || model.isNotEmpty) {
          lines.add(
            [
              if (warranty.isNotEmpty) 'مدة الضمان: $warranty شهر',
              if (model.isNotEmpty) 'الموديل: $model',
            ].join('  |  '),
          );
        }
        break;

      case BusinessSector.retail:
        final unit = attrs['unit_type']?.toString().trim() ?? '';
        if (unit.isNotEmpty) {
          lines.add('وحدة البيع: $unit');
        }
        break;
    }

    // إضافة أي حقول مخصصة أخرى مع استبعاد الحقول الداخلية مثل سعر الجملة وحد التنبيه
    const hiddenKeys = {
      'expiry_date',
      'batch_number',
      'scientific_name',
      'oem_number',
      'part_condition',
      'model_number',
      'serial_imei',
      'warranty_months',
      'unit_type',
      'wholesale_price',
      'min_stock_alert',
      'shelf_location',
    };

    for (final field in sector.customFieldsSchema) {
      final key = field['key']!;
      if (hiddenKeys.contains(key)) continue;
      final val = attrs[key]?.toString().trim() ?? '';
      if (val.isNotEmpty) {
        final label = field['label']!.split('(').first.trim();
        lines.add('$label: $val');
      }
    }

    return lines;
  }

  /// نص مختصر لمواصفات القطاع يطبع داخل ملصق الباركود الصغير (50×30 ملم)
  static String _buildCompactBarcodeMeta(
    BusinessSector sector,
    Map<String, dynamic> attrs,
  ) {
    if (attrs.isEmpty) return '';

    switch (sector) {
      case BusinessSector.medical:
        final exp = attrs['expiry_date']?.toString().trim() ?? '';
        final batch = attrs['batch_number']?.toString().trim() ?? '';
        return [
          if (exp.isNotEmpty) 'EXP: $exp',
          if (batch.isNotEmpty) 'B: $batch',
        ].join(' | ');

      case BusinessSector.spareParts:
        final oem = attrs['oem_number']?.toString().trim() ?? '';
        final cond = attrs['part_condition']?.toString().trim() ?? '';
        return [
          if (oem.isNotEmpty) 'OEM: $oem',
          if (cond.isNotEmpty) cond.split('(').first.trim(),
        ].join(' | ');

      case BusinessSector.homeAppliances:
        final sn = attrs['serial_imei']?.toString().trim() ?? '';
        final w = attrs['warranty_months']?.toString().trim() ?? '';
        return [
          if (sn.isNotEmpty) 'S/N: $sn',
          if (w.isNotEmpty) 'ضمان: $w شهر',
        ].join(' | ');

      case BusinessSector.retail:
        final unit = attrs['unit_type']?.toString().trim() ?? '';
        return unit.isNotEmpty ? 'الوحدة: $unit' : '';
    }
  }

  /// 1. توليد وطباعة فاتورة مبيعات حرارية (80mm أو 58mm) بمواصفات القطاع
  static Future<void> printThermalReceipt({
    required BuildContext context,
    required String invoiceNumber,
    required String customerName,
    required String paymentMethod,
    required bool isWholesale,
    required List<ReceiptPrintItem> items,
    required double subTotal,
    required double discount,
    required double grandTotal,
    bool is58mm = false,
  }) async {
    final pdfBytes = await buildThermalReceiptPdf(
      invoiceNumber: invoiceNumber,
      customerName: customerName,
      paymentMethod: paymentMethod,
      isWholesale: isWholesale,
      items: items,
      subTotal: subTotal,
      discount: discount,
      grandTotal: grandTotal,
      is58mm: is58mm,
    );

    await Printing.layoutPdf(
      name: 'Receipt_$invoiceNumber.pdf',
      onLayout: (_) async => pdfBytes,
    );
  }

  static Future<Uint8List> buildThermalReceiptPdf({
    required String invoiceNumber,
    required String customerName,
    required String paymentMethod,
    required bool isWholesale,
    required List<ReceiptPrintItem> items,
    required double subTotal,
    required double discount,
    required double grandTotal,
    bool is58mm = false,
  }) async {
    final fonts = await _loadArabicFonts();
    final regular = fonts['regular']!;
    final bold = fonts['bold']!;
    final store = await _getStoreHeaderInfo();
    final sector = await SectorAndActivationDb.getActiveSector();

    final now = DateTime.now();
    final dateStr =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')} '
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';

    final pageFormat = is58mm ? PdfPageFormat.roll57 : PdfPageFormat.roll80;
    final double baseFontSize = is58mm ? 7.5 : 8.5;

    final doc = pw.Document();

    doc.addPage(
      pw.Page(
        pageFormat: pageFormat,
        margin: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        build: (pw.Context ctx) {
          return pw.Directionality(
            textDirection: pw.TextDirection.rtl,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                // ترويسة المنشأة
                pw.Text(
                  store['storeName']!,
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(font: bold, fontSize: baseFontSize + 4),
                ),
                if (store['storePhone']!.isNotEmpty)
                  pw.Text(
                    'هاتف: ${store['storePhone']}',
                    textAlign: pw.TextAlign.center,
                    style: pw.TextStyle(font: regular, fontSize: baseFontSize),
                  ),
                pw.Text(
                  sector.arabicTitle,
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(font: regular, fontSize: baseFontSize - 1),
                ),
                pw.Divider(thickness: 1),

                // بيانات الفاتورة
                _receiptMetaRow('رقم الفاتورة:', invoiceNumber, regular, bold, baseFontSize),
                _receiptMetaRow('التاريخ:', dateStr, regular, bold, baseFontSize),
                _receiptMetaRow('العميل:', customerName, regular, bold, baseFontSize),
                _receiptMetaRow(
                  'الدفع / التسعير:',
                  '$paymentMethod (${isWholesale ? 'جملة' : 'تجزئة'})',
                  regular,
                  bold,
                  baseFontSize,
                ),
                pw.Divider(borderStyle: pw.BorderStyle.dashed),

                // عناوين جدول الأصناف
                pw.Row(
                  children: [
                    pw.Expanded(
                      flex: 4,
                      child: pw.Text('الصنف والمواصفات',
                          style: pw.TextStyle(font: bold, fontSize: baseFontSize)),
                    ),
                    pw.SizedBox(
                      width: 26,
                      child: pw.Text('كمية',
                          textAlign: pw.TextAlign.center,
                          style: pw.TextStyle(font: bold, fontSize: baseFontSize)),
                    ),
                    pw.SizedBox(
                      width: 44,
                      child: pw.Text('الإجمالي',
                          textAlign: pw.TextAlign.left,
                          style: pw.TextStyle(font: bold, fontSize: baseFontSize)),
                    ),
                  ],
                ),
                pw.Divider(thickness: 0.7),

                // قائمة الأصناف مع الحقول المخصصة لكل قطاع
                ...items.map((item) {
                  final sectorLines =
                      _buildItemSectorLines(sector, item.sectorAttributes);

                  return pw.Container(
                    padding: const pw.EdgeInsets.symmetric(vertical: 3),
                    decoration: const pw.BoxDecoration(
                      border: pw.Border(
                        bottom: pw.BorderSide(
                          width: 0.4,
                          color: PdfColors.grey400,
                        ),
                      ),
                    ),
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Row(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            pw.Expanded(
                              flex: 4,
                              child: pw.Text(
                                item.name,
                                style: pw.TextStyle(
                                    font: bold, fontSize: baseFontSize),
                              ),
                            ),
                            pw.SizedBox(
                              width: 26,
                              child: pw.Text(
                                item.quantity % 1 == 0
                                    ? item.quantity.toInt().toString()
                                    : item.quantity.toString(),
                                textAlign: pw.TextAlign.center,
                                style: pw.TextStyle(
                                    font: regular, fontSize: baseFontSize),
                              ),
                            ),
                            pw.SizedBox(
                              width: 44,
                              child: pw.Text(
                                item.lineTotal.toStringAsFixed(2),
                                textAlign: pw.TextAlign.left,
                                style: pw.TextStyle(
                                    font: bold, fontSize: baseFontSize),
                              ),
                            ),
                          ],
                        ),
                        pw.Text(
                          'سعر الوحدة: ${item.unitPrice.toStringAsFixed(2)}',
                          style: pw.TextStyle(
                            font: regular,
                            fontSize: baseFontSize - 1.5,
                            color: PdfColors.grey700,
                          ),
                        ),
                        // طباعة مواصفات القطاع (تاريخ الصلاحية / رقم OEM / السيريال والضمان)
                        ...sectorLines.map(
                          (metaLine) => pw.Padding(
                            padding: const pw.EdgeInsets.only(top: 1),
                            child: pw.Text(
                              '• $metaLine',
                              style: pw.TextStyle(
                                font: bold,
                                fontSize: baseFontSize - 1,
                                color: PdfColors.black,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }),

                pw.SizedBox(height: 6),

                // الإجماليات
                _receiptMetaRow(
                  'المجموع الفرعي:',
                  subTotal.toStringAsFixed(2),
                  regular,
                  bold,
                  baseFontSize,
                ),
                if (discount > 0)
                  _receiptMetaRow(
                    'الخصم:',
                    '- ${discount.toStringAsFixed(2)}',
                    regular,
                    bold,
                    baseFontSize,
                  ),
                pw.Divider(thickness: 1),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text(
                      'الإجمالي النهائي:',
                      style: pw.TextStyle(font: bold, fontSize: baseFontSize + 2),
                    ),
                    pw.Text(
                      grandTotal.toStringAsFixed(2),
                      style: pw.TextStyle(font: bold, fontSize: baseFontSize + 2.5),
                    ),
                  ],
                ),
                pw.SizedBox(height: 8),

                // ملاحظة خاصة بالقطاع (سند ضمان / تنبيه أدوية / سياسة إرجاع)
                pw.Container(
                  padding: const pw.EdgeInsets.all(5),
                  decoration: pw.BoxDecoration(
                    border: pw.Border.all(width: 0.6, color: PdfColors.grey600),
                    borderRadius: pw.BorderRadius.circular(4),
                  ),
                  child: pw.Text(
                    _sectorReceiptFooterNote(sector),
                    textAlign: pw.TextAlign.center,
                    style: pw.TextStyle(font: regular, fontSize: baseFontSize - 1),
                  ),
                ),

                pw.SizedBox(height: 8),

                // رمز QR للتحقق السريع من الفاتورة
                pw.Center(
                  child: pw.BarcodeWidget(
                    barcode: pw.Barcode.qrCode(),
                    data:
                        'INV:$invoiceNumber|STORE:${store['storeName']}|TOTAL:${grandTotal.toStringAsFixed(2)}|DATE:$dateStr',
                    width: 58,
                    height: 58,
                  ),
                ),
                pw.SizedBox(height: 4),
                pw.Text(
                  'شكراً لتعاملكم معنا - نظام نبراس SofT POS',
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(font: regular, fontSize: baseFontSize - 1.5),
                ),
              ],
            ),
          );
        },
      ),
    );

    return doc.save();
  }

  static pw.Widget _receiptMetaRow(
    String label,
    String value,
    pw.Font regular,
    pw.Font bold,
    double size,
  ) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 1),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(label, style: pw.TextStyle(font: bold, fontSize: size)),
          pw.Text(value, style: pw.TextStyle(font: regular, fontSize: size)),
        ],
      ),
    );
  }

  static String _sectorReceiptFooterNote(BusinessSector sector) {
    switch (sector) {
      case BusinessSector.homeAppliances:
        return 'تُعتبر هذه الفاتورة سند ضمان رسمي للأجهزة الموضحة أعلاه وفق الرقم التسلسلي (S/N) ومدة الضمان المحددة.';
      case BusinessSector.medical:
        return 'يرجى التأكد من تاريخ انتهاء الصلاحية وطريقة الحفظ المدونة على العبوة قبل الاستخدام.';
      case BusinessSector.spareParts:
        return 'يرجى مطابقة رقم القطعة (OEM) قبل التركيب. القطع الكهربائية لا تُستبدل بعد التركيب.';
      case BusinessSector.retail:
        return 'البضاعة المباعة تُرد أو تُستبدل خلال 3 أيام بشرط إحضار الفاتورة الأصلية وسلامة الغلاف.';
    }
  }

  /// 2. توليد وطباعة ملصقات الباركود الحرارية (50mm × 30mm) بمواصفات القطاع
  static Future<void> printProductBarcodeLabels({
    required Map<String, dynamic> product,
    int copies = 1,
  }) async {
    final fonts = await _loadArabicFonts();
    final regular = fonts['regular']!;
    final bold = fonts['bold']!;
    final store = await _getStoreHeaderInfo();
    final sector = await SectorAndActivationDb.getActiveSector();

    final name = product['name']?.toString() ?? 'صنف';
    final rawBarcode = product['barcode']?.toString().trim() ?? '';
    final barcodeValue =
        rawBarcode.isNotEmpty ? rawBarcode : 'NBR-${product['id'] ?? 1000}';
    final price = double.tryParse(
            (product['sell_price'] ?? product['price'] ?? 0).toString()) ??
        0.0;
    final attrs =
        (product['sector_attributes'] as Map<String, dynamic>?) ?? {};
    final compactMeta = _buildCompactBarcodeMeta(sector, attrs);

    // مقاس ملصق الباركود القياسي 50 ملم × 30 ملم
    const labelFormat = PdfPageFormat(
      50 * PdfPageFormat.mm,
      30 * PdfPageFormat.mm,
      marginAll: 2 * PdfPageFormat.mm,
    );

    final doc = pw.Document();
    final count = copies.clamp(1, 200);

    for (int i = 0; i < count; i++) {
      doc.addPage(
        pw.Page(
          pageFormat: labelFormat,
          build: (pw.Context ctx) {
            return pw.Directionality(
              textDirection: pw.TextDirection.rtl,
              child: pw.Column(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                crossAxisAlignment: pw.CrossAxisAlignment.center,
                children: [
                  // اسم المحل والصنف
                  pw.Text(
                    store['storeName']!,
                    maxLines: 1,
                    style: pw.TextStyle(
                      font: regular,
                      fontSize: 6.5,
                      color: PdfColors.grey700,
                    ),
                  ),
                  pw.Text(
                    name,
                    maxLines: 1,
                    textAlign: pw.TextAlign.center,
                    style: pw.TextStyle(font: bold, fontSize: 8),
                  ),

                  // شريط الباركود القابل للمسح
                  pw.BarcodeWidget(
                    barcode: pw.Barcode.code128(),
                    data: barcodeValue,
                    width: 42 * PdfPageFormat.mm,
                    height: 9.5 * PdfPageFormat.mm,
                    drawText: true,
                    textStyle: pw.TextStyle(font: regular, fontSize: 6.5),
                  ),

                  // مواصفات القطاع المختصرة (EXP / OEM / S/N / الضمان)
                  if (compactMeta.isNotEmpty)
                    pw.Text(
                      compactMeta,
                      maxLines: 1,
                      textAlign: pw.TextAlign.center,
                      style: pw.TextStyle(font: bold, fontSize: 6.5),
                    ),

                  // السعر
                  pw.Text(
                    'السعر: ${price.toStringAsFixed(2)}',
                    style: pw.TextStyle(font: bold, fontSize: 8.5),
                  ),
                ],
              ),
            );
          },
        ),
      );
    }

    await Printing.layoutPdf(
      name: 'Barcode_$barcodeValue.pdf',
      onLayout: (_) async => doc.save(),
    );
  }
}

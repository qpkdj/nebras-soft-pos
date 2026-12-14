import 'dart:typed_data';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../database/database_helper.dart';

class ThermalPrintService {
  ThermalPrintService._();

  static Future<pw.ThemeData> _loadArabicPdfTheme() async {
    try {
      final regular = await PdfGoogleFonts.cairoRegular();
      final bold = await PdfGoogleFonts.cairoBold();
      return pw.ThemeData.withFont(base: regular, bold: bold);
    } catch (_) {
      return pw.ThemeData.withFont(
        base: pw.Font.helvetica(),
        bold: pw.Font.helveticaBold(),
      );
    }
  }

  /// طباعة فاتورة مبيعات أو مشتريات حرارياً (80mm) أو عبر نافذة الطباعة / PDF
  static Future<void> printInvoiceById(int invoiceId) async {
    final data = await DatabaseHelper.instance.getInvoiceWithItems(invoiceId);
    if (data == null) return;

    final inv = data['invoice'] as Map<String, dynamic>;
    final items = (data['items'] as List).cast>();
    final settings = await DatabaseHelper.instance.getSettingsMap();

    final storeName = (settings['store_name'] ?? 'نبراس SofT').trim();
    final storePhone = (settings['store_phone'] ?? '').trim();
    final storeAddress = (settings['store_address'] ?? '').trim();
    final footer =
        (settings['receipt_footer'] ?? 'شكراً لتعاملكم معنا').trim();
    final currency = (settings['currency_symbol'] ?? 'ريال').trim();

    final isSale = (inv['type'] ?? 'sale') == 'sale';
    final invNumber = (inv['invoice_number'] ?? '#$invoiceId').toString();
    final contactName = (inv['contact_name'] ?? 'عميل نقدي').toString();
    final createdAt = (inv['created_at'] ?? '').toString().replaceFirst('T', ' ');
    final shortDate =
        createdAt.length > 16 ? createdAt.substring(0, 16) : createdAt;

    final subtotal = (inv['subtotal'] as num?)?.toDouble() ?? 0.0;
    final discount = (inv['discount'] as num?)?.toDouble() ?? 0.0;
    final total = (inv['total'] as num?)?.toDouble() ?? 0.0;
    final paid = (inv['paid'] as num?)?.toDouble() ?? 0.0;
    final remaining = (inv['remaining'] as num?)?.toDouble() ?? 0.0;

    final theme = await _loadArabicPdfTheme();
    final doc = pw.Document(theme: theme);

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.roll80,
        margin: const pw.EdgeInsets.all(8),
        build: (context) {
          return pw.Directionality(
            textDirection: pw.TextDirection.rtl,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                pw.Text(
                  storeName,
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(
                    fontSize: 15,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                if (storeAddress.isNotEmpty)
                  pw.Text(
                    storeAddress,
                    textAlign: pw.TextAlign.center,
                    style: const pw.TextStyle(fontSize: 9),
                  ),
                if (storePhone.isNotEmpty)
                  pw.Text(
                    'هاتف: $storePhone',
                    textAlign: pw.TextAlign.center,
                    style: const pw.TextStyle(fontSize: 9),
                  ),
                pw.Divider(thickness: 1),
                pw.Text(
                  isSale ? 'فاتورة مبيعات' : 'فاتورة مشتريات',
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(
                    fontSize: 12,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.SizedBox(height: 4),
                pw.Text('رقم الفاتورة: $invNumber',
                    style: const pw.TextStyle(fontSize: 9.5)),
                pw.Text('التاريخ: $shortDate',
                    style: const pw.TextStyle(fontSize: 9.5)),
                pw.Text('${isSale ? 'العميل' : 'المورد'}: $contactName',
                    style: const pw.TextStyle(fontSize: 9.5)),
                pw.Divider(thickness: 0.8),
                pw.Table(
                  border: pw.TableBorder.symmetric(
                    inside: const pw.BorderSide(
                      color: PdfColors.grey400,
                      width: 0.4,
                    ),
                  ),
                  columnWidths: {
                    0: const pw.FlexColumnWidth(1.4),
                    1: const pw.FlexColumnWidth(1.2),
                    2: const pw.FlexColumnWidth(0.9),
                    3: const pw.FlexColumnWidth(2.5),
                  },
                  children: [
                    pw.TableRow(
                      decoration:
                          const pw.BoxDecoration(color: PdfColors.grey200),
                      children: [
                        _cell('الإجمالي', bold: true),
                        _cell('السعر', bold: true),
                        _cell('الكمية', bold: true),
                        _cell('الصنف', bold: true),
                      ],
                    ),
                    ...items.map((item) {
                      final qty = (item['quantity'] as num?)?.toDouble() ?? 0.0;
                      final price =
                          (item['unit_price'] as num?)?.toDouble() ?? 0.0;
                      final lineTot =
                          (item['total'] as num?)?.toDouble() ?? 0.0;
                      return pw.TableRow(
                        children: [
                          _cell(lineTot.toStringAsFixed(1)),
                          _cell(price.toStringAsFixed(1)),
                          _cell(qty == qty.roundToDouble()
                              ? qty.toInt().toString()
                              : qty.toStringAsFixed(1)),
                          _cell((item['product_name'] ?? '').toString()),
                        ],
                      );
                    }),
                  ],
                ),
                pw.Divider(thickness: 0.8),
                if (discount > 0) ...[
                  _summaryRow('المجموع الفرعي:', '${subtotal.toStringAsFixed(2)} $currency'),
                  _summaryRow('الخصم:', '${discount.toStringAsFixed(2)} $currency'),
                ],
                _summaryRow(
                  'الإجمالي النهائي:',
                  '${total.toStringAsFixed(2)} $currency',
                  bold: true,
                ),
                _summaryRow('المدفوع:', '${paid.toStringAsFixed(2)} $currency'),
                if (remaining > 0)
                  _summaryRow(
                    'المتبقي (آجل):',
                    '${remaining.toStringAsFixed(2)} $currency',
                    bold: true,
                  ),
                pw.Divider(thickness: 0.8),
                pw.Text(
                  footer,
                  textAlign: pw.TextAlign.center,
                  style: const pw.TextStyle(fontSize: 9.5),
                ),
                pw.SizedBox(height: 6),
                pw.Center(
                  child: pw.BarcodeWidget(
                    barcode: pw.Barcode.code128(),
                    data: invNumber,
                    width: 140,
                    height: 34,
                    drawText: false,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );

    await Printing.layoutPdf(
      name: 'Invoice_$invNumber.pdf',
      onLayout: (PdfPageFormat format) async => doc.save(),
    );
  }

  /// طباعة سند قبض أو صرف حرارياً (80mm)
  static Future<void> printVoucher({
    required String title,
    required String partyLabel,
    required String partyName,
    required double amount,
    double? remainingBalance,
    String notes = '',
  }) async {
    final settings = await DatabaseHelper.instance.getSettingsMap();
    final storeName = (settings['store_name'] ?? 'نبراس SofT').trim();
    final currency = (settings['currency_symbol'] ?? 'ريال').trim();
    final nowStr =
        DateTime.now().toIso8601String().replaceFirst('T', ' ').substring(0, 16);

    final theme = await _loadArabicPdfTheme();
    final doc = pw.Document(theme: theme);

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.roll80,
        margin: const pw.EdgeInsets.all(10),
        build: (context) {
          return pw.Directionality(
            textDirection: pw.TextDirection.rtl,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                pw.Text(
                  storeName,
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(
                    fontSize: 15,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.SizedBox(height: 4),
                pw.Container(
                  padding: const pw.EdgeInsets.symmetric(vertical: 4),
                  decoration: pw.BoxDecoration(
                    border: pw.Border.all(width: 1),
                    borderRadius: pw.BorderRadius.circular(4),
                  ),
                  child: pw.Text(
                    title,
                    textAlign: pw.TextAlign.center,
                    style: pw.TextStyle(
                      fontSize: 12,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                ),
                pw.SizedBox(height: 8),
                _summaryRow('التاريخ:', nowStr),
                _summaryRow('$partyLabel:', partyName),
                pw.Divider(),
                _summaryRow(
                  'المبلغ:',
                  '${amount.toStringAsFixed(2)} $currency',
                  bold: true,
                ),
                if (remainingBalance != null)
                  _summaryRow(
                    'الرصيد المتبقي:',
                    '${remainingBalance.toStringAsFixed(2)} $currency',
                  ),
                if (notes.trim().isNotEmpty) ...[
                  pw.SizedBox(height: 6),
                  pw.Text('البيان: $notes',
                      style: const pw.TextStyle(fontSize: 9.5)),
                ],
                pw.Divider(),
                pw.Text(
                  'Nebras SofT Pos',
                  textAlign: pw.TextAlign.center,
                  style: const pw.TextStyle(fontSize: 8.5),
                ),
              ],
            ),
          );
        },
      ),
    );

    await Printing.layoutPdf(
      name: 'Voucher_${DateTime.now().millisecondsSinceEpoch}.pdf',
      onLayout: (PdfPageFormat format) async => doc.save(),
    );
  }

  /// طباعة ملصقات باركود للمنتجات (50mm × 30mm)
  static Future<void> printBarcodeLabels({
    required String productName,
    required String barcode,
    required double price,
    required int copies,
    required String currency,
  }) async {
    final settings = await DatabaseHelper.instance.getSettingsMap();
    final storeName = (settings['store_name'] ?? 'نبراس SofT').trim();
    final theme = await _loadArabicPdfTheme();
    final doc = pw.Document(theme: theme);

    const labelFormat = PdfPageFormat(
      50 * PdfPageFormat.mm,
      30 * PdfPageFormat.mm,
      marginAll: 2 * PdfPageFormat.mm,
    );

    final count = copies.clamp(1, 200);
    for (int i = 0; i < count; i++) {
      doc.addPage(
        pw.Page(
          pageFormat: labelFormat,
          build: (context) {
            return pw.Directionality(
              textDirection: pw.TextDirection.rtl,
              child: pw.Column(
                mainAxisAlignment: pw.MainAxisAlignment.center,
                crossAxisAlignment: pw.CrossAxisAlignment.center,
                children: [
                  pw.Text(
                    storeName,
                    maxLines: 1,
                    style: pw.TextStyle(
                      fontSize: 6.5,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.Text(
                    productName,
                    maxLines: 1,
                    style: const pw.TextStyle(fontSize: 7.5),
                  ),
                  pw.SizedBox(height: 2),
                  pw.BarcodeWidget(
                    barcode: pw.Barcode.code128(),
                    data: barcode.isEmpty ? '000000' : barcode,
                    width: 115,
                    height: 28,
                    drawText: true,
                    textStyle: const pw.TextStyle(fontSize: 6.5),
                  ),
                  pw.SizedBox(height: 1),
                  pw.Text(
                    'السعر: ${price.toStringAsFixed(1)} $currency',
                    style: pw.TextStyle(
                      fontSize: 7.5,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      );
    }

    await Printing.layoutPdf(
      name: 'Barcode_$barcode.pdf',
      onLayout: (PdfPageFormat format) async => doc.save(),
    );
  }

  static pw.Widget _cell(String text, {bool bold = false}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 3),
      child: pw.Text(
        text,
        textAlign: pw.TextAlign.center,
        style: pw.TextStyle(
          fontSize: 8.5,
          fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
        ),
      ),
    );
  }

  static pw.Widget _summaryRow(String label, String value, {bool bold = false}) {
    final style = pw.TextStyle(
      fontSize: bold ? 10.5 : 9.5,
      fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
    );
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(value, style: style),
          pw.Text(label, style: style),
        ],
      ),
    );
  }
}

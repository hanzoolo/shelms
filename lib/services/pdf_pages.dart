import 'package:pdfrx/pdfrx.dart';

/// Thrown when a PDF needs a password. SHELMS can't open those (known
/// limitation), so import rejects them with a clearer message than
/// "not a readable PDF".
class PasswordProtectedPdf implements Exception {}

/// Opens the PDF with pdfrx (PDFium) and returns its page count (SPEC §5
/// step 2, D15). Throws if PDFium can't open it.
///
/// This is the only pdfrx call in the import pipeline. ImportService takes it
/// as a function parameter, so unit tests can pass a fake and don't need the
/// native PDFium library.
Future<int> countPdfPages(String path) async {
  final PdfDocument doc;
  try {
    doc = await PdfDocument.openFile(path);
  } on PdfPasswordException {
    throw PasswordProtectedPdf();
  }
  try {
    return doc.pages.length;
  } finally {
    await doc.dispose();
  }
}

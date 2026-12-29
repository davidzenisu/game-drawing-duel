import 'package:file_selector/file_selector.dart';

/// Opens the phone's file picker for CSV files and reads the picked one as
/// UTF-8 text; null if none was picked.
Future<String?> pickCsvFile() async {
  final file = await openFile(
    acceptedTypeGroups: const [
      XTypeGroup(
        label: 'CSV',
        extensions: ['csv'],
        // Android goes by the type, which apps don't agree on for CSV files.
        mimeTypes: [
          'text/csv',
          'text/comma-separated-values',
          'application/csv',
          'application/vnd.ms-excel',
          'text/plain',
        ],
      ),
    ],
  );
  return file?.readAsString();
}

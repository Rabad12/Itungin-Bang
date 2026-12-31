import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../logic/dates.dart';

/// Nama bulan dengan tombol pindah, untuk judul tab.
class MonthTitle extends StatelessWidget {
  const MonthTitle({super.key, required this.services});

  final Services services;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: services,
    builder: (context, _) => Row(
      children: [
        IconButton(
          tooltip: 'Bulan sebelumnya',
          icon: const Icon(Icons.chevron_left),
          onPressed: () => services.goTo(shiftMonth(services.month, -1)),
        ),
        Flexible(child: Text(monthLabel(services.month), style: Theme.of(context).textTheme.titleMedium)),
        IconButton(
          tooltip: 'Bulan berikutnya',
          icon: const Icon(Icons.chevron_right),
          onPressed: () => services.goTo(shiftMonth(services.month, 1)),
        ),
      ],
    ),
  );
}

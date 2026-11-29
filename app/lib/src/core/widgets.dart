import 'package:material_ui/material_ui.dart' hide Text;

import 'api.dart';
import 'format.dart';
import 'i18n.dart';

/// JMR red. kBrandDark is the deep end of the header gradient.
const Color kBrand = Color(0xFFD92D20);
const Color kBrandDark = Color(0xFF9E1A12);
const Color kAccent = Color(0xFF0F9D7A);
const Color kMuted = Color(0xFF667085);

class Pill extends StatelessWidget {
  const Pill(this.tone, {super.key});
  final Tone tone;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: tone.background, borderRadius: BorderRadius.circular(20)),
      child: Text(
        tone.label,
        style: TextStyle(color: tone.color, fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.title, this.subtitle, this.actions = const <Widget>[], this.padding = const EdgeInsets.all(18)});
  final Widget child;
  final String? title;
  final String? subtitle;
  final List<Widget> actions;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE6EAF2)),
        boxShadow: const <BoxShadow>[
          BoxShadow(color: Color(0x0A101828), blurRadius: 14, offset: Offset(0, 4)),
        ],
      ),
      child: Padding(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (title != null || actions.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 8,
                  children: <Widget>[
                    if (title != null)
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(title!, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800, color: const Color(0xFF0F172A))),
                          if (subtitle != null) Text(subtitle!, style: const TextStyle(color: kMuted, fontSize: 13)),
                        ],
                      ),
                    if (actions.isNotEmpty) Wrap(spacing: 8, runSpacing: 8, children: actions),
                  ],
                ),
              ),
            child,
          ],
        ),
      ),
    );
  }
}

/// A label with its value underneath, used in detail grids.
class Field extends StatelessWidget {
  const Field(this.label, this.value, {super.key, this.width = 220});
  final String label;
  final String value;
  final double width;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 12, right: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(label.toUpperCase(), style: const TextStyle(fontSize: 11, color: kMuted, letterSpacing: 0.4)),
            const SizedBox(height: 2),
            SelectableText(value, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}

class StatCard extends StatelessWidget {
  const StatCard({super.key, required this.label, required this.value, required this.icon, this.color = kBrand, this.onTap});
  final String label;
  final String value;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 220,
      child: Card(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: Color(0xFFEAECF0)),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(8)),
                  child: Icon(icon, color: color, size: 20),
                ),
                const SizedBox(height: 12),
                Text(label, style: const TextStyle(color: kMuted)),
                const SizedBox(height: 2),
                Text(value, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState(this.message, {super.key, this.icon = Icons.inbox_outlined});
  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 32),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 40, color: const Color(0xFF98A2B3)),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: kMuted),
            ),
          ],
        ),
      ),
    );
  }
}

class Notice extends StatelessWidget {
  const Notice(this.message, {super.key, this.success = false});
  final String message;
  final bool success;

  @override
  Widget build(BuildContext context) {
    final Tone tone = success ? Tone.good(message) : Tone.bad(message);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: tone.background, borderRadius: BorderRadius.circular(8)),
      child: Text(message, style: TextStyle(color: tone.color)),
    );
  }
}

/// Loads data, shows a spinner or an error with a retry button, and supports pull-to-refresh.
/// Change [reloadKey] to force a reload from outside.
class Loader<T> extends StatefulWidget {
  const Loader({super.key, required this.load, required this.builder, this.reloadKey});
  final Future<T> Function() load;
  final Widget Function(BuildContext context, T data, Future<void> Function() reload) builder;
  final Object? reloadKey;

  @override
  State<Loader<T>> createState() => _LoaderState<T>();
}

class _LoaderState<T> extends State<Loader<T>> {
  T? _data;
  bool _hasData = false;
  String? _error;
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    _run();
  }

  @override
  void didUpdateWidget(covariant Loader<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reloadKey != widget.reloadKey) _run();
  }

  Future<void> _run() async {
    if (mounted) {
      setState(() {
        _busy = true;
        _error = null;
      });
    }
    try {
      final T data = await widget.load();
      if (!mounted) return;
      setState(() {
        _data = data;
        _hasData = true;
        _busy = false;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _busy = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = 'Something went wrong. Try again.';
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_hasData) {
      if (_busy) {
        return const Center(
          child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator()),
        );
      }
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(_error ?? 'Could not load this page.', textAlign: TextAlign.center),
              const SizedBox(height: 12),
              OutlinedButton(onPressed: _run, child: const Text('Try again')),
            ],
          ),
        ),
      );
    }
    return RefreshIndicator(onRefresh: _run, child: widget.builder(context, _data as T, _run));
  }
}

/// Scrollable page body that centres content and caps its width on wide screens.
class PageBody extends StatelessWidget {
  const PageBody({super.key, required this.children, this.maxWidth = 1100});
  final List<Widget> children;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
          ),
        ),
      ],
    );
  }
}

class PageTitle extends StatelessWidget {
  const PageTitle(this.title, {super.key, this.subtitle});
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 4,
            height: subtitle != null ? 42 : 26,
            margin: const EdgeInsets.only(top: 2, right: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(4),
              gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[Color(0xFF2563EB), kBrand],
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800, color: const Color(0xFF0F172A))),
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(subtitle!, style: const TextStyle(color: kMuted, fontSize: 13.5)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

void showMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating));
}

/// Runs an API action, shows its error (or [success]) as a snackbar, and returns whether it worked.
Future<bool> runAction(BuildContext context, Future<void> Function() action, {String? success}) async {
  try {
    await action();
    if (success != null && context.mounted) showMessage(context, success);
    return true;
  } on ApiException catch (error) {
    if (context.mounted) showMessage(context, error.message);
    return false;
  }
}

Future<bool> confirm(BuildContext context, String title, String message, {String action = 'Confirm', bool destructive = false}) async {
  final bool? result = await showDialog<bool>(
    context: context,
    builder: (BuildContext context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: <Widget>[
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
        FilledButton(
          style: destructive ? FilledButton.styleFrom(backgroundColor: const Color(0xFFB42318)) : null,
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(action),
        ),
      ],
    ),
  );
  return result == true;
}

/// Asks for one line (or several) of text. Returns null when cancelled.
Future<String?> promptText(BuildContext context, String title, {String label = '', String initial = '', int lines = 1, bool required = true}) async {
  final TextEditingController controller = TextEditingController(text: initial);
  final String? result = await showDialog<String>(
    context: context,
    builder: (BuildContext context) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 420,
        child: TextField(
          controller: controller,
          autofocus: true,
          maxLines: lines,
          decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
        ),
      ),
      actions: <Widget>[
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            if (required && controller.text.trim().isEmpty) return;
            Navigator.of(context).pop(controller.text.trim());
          },
          child: const Text('Save'),
        ),
      ],
    ),
  );
  controller.dispose();
  return result;
}

InputDecoration inputStyle(String label, {String? helper, Widget? suffix}) =>
    InputDecoration(labelText: tr(label), helperText: helper == null ? null : tr(helper), border: const OutlineInputBorder(), isDense: true, suffixIcon: suffix);

/// Validity rows with a coloured status for each document date.
class ValidityList extends StatelessWidget {
  const ValidityList({super.key, required this.vehicle, this.dense = false});
  final Json vehicle;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final String taxText = '${vehicle['tax_valid_until_text'] ?? ''}'.trim();
    final bool lifetime = taxText.toUpperCase() == 'LTT';
    // Licence dates belong to the customer's licence; list them here only when one is on the vehicle record.
    const Set<String> optional = <String>{'lmv_mcmg_valid_until', 'transport_valid_until'};
    return Column(
      children: kValidityFields.where((List<String> row) => !optional.contains(row[1]) || parseDate(vehicle[row[1]]) != null).map((List<String> row) {
        final dynamic value = vehicle[row[1]];
        final bool useTaxText = row[1] == 'tax_valid_until' && parseDate(value) == null && taxText.isNotEmpty;
        return ListTile(
          dense: true,
          visualDensity: dense ? VisualDensity.compact : null,
          contentPadding: EdgeInsets.zero,
          title: Text(row[0]),
          subtitle: Text(useTaxText ? (lifetime ? 'Lifetime tax (LTT)' : taxText) : formatDate(value)),
          trailing: Pill(useTaxText ? Tone.good(lifetime ? 'Lifetime' : 'On record') : validityOf(value)),
        );
      }).toList(),
    );
  }
}

/// A horizontally scrollable data table for management lists.
class RecordTable extends StatelessWidget {
  const RecordTable({super.key, required this.columns, required this.rows, this.onTap});
  final List<String> columns;
  final List<List<Widget>> rows;
  final void Function(int index)? onTap;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        showCheckboxColumn: false,
        headingTextStyle: const TextStyle(fontWeight: FontWeight.w700, color: kMuted, fontSize: 12),
        columns: columns.map((String c) => DataColumn(label: Text(c.toUpperCase()))).toList(),
        rows: <DataRow>[
          for (int i = 0; i < rows.length; i++)
            DataRow(onSelectChanged: onTap == null ? null : (_) => onTap!(i), cells: rows[i].map((Widget w) => DataCell(w)).toList()),
        ],
      ),
    );
  }
}

/// A labelled dropdown whose value is controlled by the parent.
class Select<T> extends StatelessWidget {
  const Select({super.key, required this.label, required this.value, required this.items, required this.onChanged});
  final String label;
  final T? value;
  final List<(T, String)> items;
  final ValueChanged<T?>? onChanged;

  @override
  Widget build(BuildContext context) {
    final bool known = items.any(((T, String) i) => i.$1 == value);
    return InputDecorator(
      decoration: inputStyle(label),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          isExpanded: true,
          isDense: true,
          value: known ? value : null,
          items: items
              .map(
                ((T, String) i) => DropdownMenuItem<T>(
                  value: i.$1,
                  child: Text(i.$2, overflow: TextOverflow.ellipsis),
                ),
              )
              .toList(),
          onChanged: onChanged,
        ),
      ),
    );
  }
}

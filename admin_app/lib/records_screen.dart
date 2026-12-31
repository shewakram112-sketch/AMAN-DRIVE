import 'package:material_ui/material_ui.dart';

import 'admin_driver_api.dart';

class RecordsScreen extends StatefulWidget {
  const RecordsScreen({
    super.key,
    required this.api,
    required this.scope,
    required this.title,
  });
  final AdminDriverApi api;
  final String scope, title;
  @override
  State<RecordsScreen> createState() => _RecordsState();
}

class _RecordsState extends State<RecordsScreen> {
  final _query = TextEditingController();
  final _rows = <Map<String, dynamic>>[];
  int? _before;
  bool _busy = false;
  String? _error;
  String _filter = '';
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _load({bool more = false}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      if (!more) {
        _filter = _query.text.trim();
        _rows.clear();
        _before = null;
      }
    });
    try {
      final page = await widget.api.records(
        widget.scope,
        _filter,
        more ? _before : null,
      );
      _rows.addAll((page['items'] as List).cast<Map<String, dynamic>>());
      _before = page['before'] as int?;
    } catch (e) {
      _error = e.toString();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _change(Map<String, dynamic> row) async {
    final block = row['blocked'] != true;
    final support = widget.scope == 'help';
    final verb = support
        ? 'Reply'
        : block
        ? 'Suspend'
        : 'Restore';
    final key = GlobalKey<FormState>();
    String reason = '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: support
            ? Text('Reply to #${row["id"]}')
            : Text('$verb ${widget.scope} #${row["id"]}?'),
        content: Form(
          key: key,
          child: TextFormField(
            decoration: InputDecoration(
              labelText: support ? 'Your reply' : 'Reason for change',
            ),
            maxLines: support ? 5 : 1,
            maxLength: support ? 1000 : 250,
            onChanged: (s) => reason = s.trim(),
            validator: (v) => support
                ? (reason.length < 2 ? 'Enter a reply' : null)
                : reason.length < 3
                ? 'Enter a reason'
                : null,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (key.currentState!.validate()) Navigator.pop(c, true);
            },
            child: Text(verb),
          ),
        ],
      ),
    );
    if (!mounted || ok != true || _busy) return;
    setState(() => _busy = true);
    try {
      if (support) {
        await widget.api.reply(row['id'] as int, reason);
        row['reply'] = reason;
        row['status'] = 'Answered';
        return;
      }
      await widget.api.changeAccess(
        widget.scope,
        row['id'] as int,
        block,
        reason,
      );
      row['blocked'] = block;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _value(String k, Object v) {
    if (k == 'message' || k == 'reply') return v.toString();
    if (k.endsWith('_paisa')) {
      return 'PKR ${((v as num) / 100).toStringAsFixed(2)}';
    }
    if (k.endsWith('_at')) {
      return DateTime.parse(v.toString()).toLocal().toString().split('.').first;
    }
    return v.toString().replaceAll('_', ' ');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.title),
      actions: [
        IconButton(
          tooltip: 'Refresh',
          onPressed: _busy ? null : () => _load(),
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              controller: _query,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _load(),
              decoration: InputDecoration(
                labelText: 'Search records',
                suffixIcon: IconButton(
                  tooltip: 'Search',
                  onPressed: _busy ? null : () => _load(),
                  icon: const Icon(Icons.search),
                ),
              ),
            ),
          ),
          if (_busy) const LinearProgressIndicator(),
          if (_error != null)
            Padding(padding: const EdgeInsets.all(12), child: Text(_error!)),
          if (!_busy && _rows.isEmpty && _error == null)
            const Text('No matching records.'),
          Expanded(
            child: ListView.builder(
              itemCount: _rows.length + (_before == null ? 0 : 1),
              itemBuilder: (context, index) {
                if (index == _rows.length) {
                  return TextButton(
                    onPressed: _busy ? null : () => _load(more: true),
                    child: const Text('Load more'),
                  );
                }
                final r = _rows[index];
                return ExpansionTile(
                  key: ValueKey(r['id']),
                  title: Text('#${r["id"]} · ${r["title"]}'),
                  subtitle: Text(
                    r['status']?.toString() ??
                        (r['blocked'] == true
                            ? 'Suspended'
                            : r['approval_status']?.toString() ?? 'Active'),
                  ),
                  children: [
                    for (final e in r.entries)
                      if (e.value != null &&
                          !const {
                            'title',
                            'id',
                            'blocked',
                            'status',
                          }.contains(e.key))
                        ListTile(
                          dense: true,
                          title: Text(e.key.replaceAll('_', ' ')),
                          subtitle: SelectableText(
                            _value(e.key, e.value as Object),
                          ),
                        ),
                    if (widget.scope == 'help' && r['reply'] == null)
                      OutlinedButton(
                        onPressed: _busy ? null : () => _change(r),
                        child: const Text('Reply'),
                      ),
                    if (const {
                      'customer',
                      'driver',
                      'vehicle',
                    }.contains(widget.scope))
                      OutlinedButton(
                        onPressed: _busy ? null : () => _change(r),
                        child: Text(
                          r['blocked'] == true
                              ? 'Restore access'
                              : 'Suspend access',
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    ),
  );
}
